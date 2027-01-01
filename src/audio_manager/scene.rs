//! Main-thread translation of Godot scene data into Kokoro control calls.
use super::*;
use crate::KokoroBusAutomation;
use godot::classes::file_access::ModeFlags;
use kokoro::engine::{
    BusParameterMapping, BusParameterTarget, BusSendState, MAX_REVERB_ZONES, Occlusion,
};
use kokoro::engine::{ParameterCurve, ParameterOperation, ResamplingQuality};
use kokoro::spatial::{
    BinauralMode, HrirBank, HrirDirection, Listener, MAX_HRIR_DIRECTIONS, MAX_HRIR_TAPS,
    MAX_LISTENERS, ReverbZone, SpatialListener,
};

pub(super) fn number(d: &VarDictionary, key: &str) -> Option<f32> {
    let v = d.get(key)?;
    match v.get_type() {
        VariantType::INT => Some(v.try_to::<i64>().ok()? as f32),
        VariantType::FLOAT => Some(v.try_to::<f64>().ok()? as f32),
        _ => None,
    }
}

fn mapping_shape(
    curve: i64,
    steps: i64,
    exponent: f32,
    slopes: Vector2,
    mode: i64,
) -> Option<(ParameterCurve, ParameterOperation)> {
    use KokoroBusAutomation as Shape;
    let curve = match curve {
        Shape::LINEAR => ParameterCurve::Linear,
        Shape::DECIBELS => ParameterCurve::Decibels,
        Shape::LOGARITHMIC => ParameterCurve::Logarithmic,
        Shape::STEPPED => ParameterCurve::Stepped {
            steps: steps.try_into().ok()?,
        },
        Shape::POWER => ParameterCurve::Power { exponent },
        Shape::HERMITE => ParameterCurve::Hermite {
            start_slope: slopes.x,
            end_slope: slopes.y,
        },
        _ => return None,
    };
    let mode = match mode {
        Shape::OVERRIDE => ParameterOperation::Override,
        Shape::ADD => ParameterOperation::Add,
        Shape::MULTIPLY => ParameterOperation::Multiply,
        _ => return None,
    };
    Some((curve, mode))
}

impl crate::KokoroParameterMapping {
    pub(super) fn mapping(&self) -> Option<ParameterMapping> {
        let target = match self.target {
            Self::GAIN => VoiceParameterTarget::Gain,
            Self::PITCH => VoiceParameterTarget::Pitch,
            Self::PAN => VoiceParameterTarget::Pan,
            _ => return None,
        };
        let (curve, mode) = mapping_shape(
            self.curve,
            self.steps,
            self.exponent,
            self.slopes,
            self.mode,
        )?;
        Some(
            ParameterMapping::new(
                self.parameter.to_string(),
                target,
                self.input_range.x,
                self.input_range.y,
                self.output_range.x,
                self.output_range.y,
            )
            .with_curve(curve)
            .with_mode(mode)
            .with_priority(self.priority.try_into().ok()?)
            .with_smoothing_ms(self.smoothing_ms),
        )
    }
}

fn bus(c: &EngineControl, name: &str) -> Option<BusId> {
    if name.is_empty() {
        Some(BusId::MASTER)
    } else {
        c.bus_id(name)
    }
}

impl KokoroBusAutomation {
    fn destination(&self, control: &EngineControl) -> Option<BusParameterTarget> {
        let source = bus(control, &self.bus.to_string())?;
        match self.target {
            Self::FILTER_FREQUENCY => Some(BusParameterTarget::FilterFrequency {
                bus: source,
                index: usize::try_from(self.effect_index).ok()?,
            }),
            Self::FILTER_Q => Some(BusParameterTarget::FilterQ {
                bus: source,
                index: usize::try_from(self.effect_index).ok()?,
            }),
            Self::SEND_GAIN => Some(BusParameterTarget::SendGain {
                source,
                target: bus(control, &self.send_to.to_string())?,
            }),
            Self::VOLUME => Some(BusParameterTarget::Volume { bus: source }),
            _ => None,
        }
    }

    fn binding(&self, control: &EngineControl) -> Option<BusParameterMapping> {
        let (curve, mode) = mapping_shape(
            self.curve,
            self.steps,
            self.exponent,
            self.slopes,
            self.mode,
        )?;
        Some(
            BusParameterMapping::new(
                self.parameter.to_string(),
                self.destination(control)?,
                self.input_range.x,
                self.input_range.y,
                self.output_range.x,
                self.output_range.y,
            )
            .with_priority(i16::try_from(self.priority).ok()?)
            .with_curve(curve)
            .with_mode(mode)
            .with_smoothing_ms(self.smoothing_ms),
        )
    }
}

fn listener(d: &VarDictionary) -> Option<SpatialListener> {
    let pose = d.get("camera")?.try_to::<Transform3D>().ok()?;
    let anchor = d
        .get("anchor")
        .map(|v| v.try_to::<Vector3>())
        .transpose()
        .ok()?;
    let velocity = d
        .get("velocity")
        .map(|v| v.try_to::<Vector3>())
        .transpose()
        .ok()?
        .unwrap_or_default();
    Some(SpatialListener {
        camera: Listener {
            position: pose.origin.to_array(),
            forward: (-pose.basis.col_c()).to_array(),
            up: pose.basis.col_b().to_array(),
        },
        attenuation_position: anchor.map(|p| p.to_array()),
        velocity: velocity.to_array(),
        weight: if d.contains_key("weight") {
            number(d, "weight")?
        } else {
            1.
        },
    })
}

// Parse the whole batch before enqueueing any change. An invalid element must
// never silently turn a replacement into a partial update or clear.
pub(super) fn rows<T>(
    array: &VarArray,
    limit: usize,
    parse: impl Fn(&VarDictionary) -> Option<T>,
) -> Option<Vec<T>> {
    if array.len() > limit {
        return None;
    }
    array
        .iter_shared()
        .map(|v| parse(&v.try_to::<VarDictionary>().ok()?))
        .collect()
}

#[cfg(all(test, feature = "builtin-hrtf"))]
#[test]
fn builtin_hrtf_matches_addon() {
    let notice = include_str!("../../addons/kokoro/THIRD_PARTY_NOTICES.txt");
    assert_eq!(
        notice.replace("\r\n", "\n"),
        kokoro_hrtf::BUILTIN_NOTICE.replace("\r\n", "\n")
    );
    assert!(notice.contains("10.5281/zenodo.4160401"));
    assert!(notice.contains("https://creativecommons.org/licenses/by/4.0/"));
    for (rate, taps) in [(44100, 166), (48000, 128)] {
        let BinauralMode::Hrir(mut bank) = kokoro_hrtf::builtin_mode(rate).unwrap() else {
            panic!("missing Viking T measurements at {rate} Hz");
        };
        assert_eq!(bank.sample_rate(), rate);
        assert_eq!(bank.directions(), 1513);
        assert!(bank.measurements().all(|(_, ir)| ir.len() == taps));
        // The ring index should already have been prepared in builtin_mode.
        let bytes = bank.resident_bytes();
        bank.enable_bilinear_interpolation().unwrap();
        assert_eq!(bank.resident_bytes(), bytes);
    }
    assert!(matches!(
        kokoro_hrtf::builtin_mode(96000).unwrap(),
        BinauralMode::Parametric
    ));
}

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// Explicit parent selection for mix groups. Existing buses cannot be reparented.
    #[func]
    fn create_bus(&self, name: GString, parent: GString) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let Some(parent) = bus(c, &parent.to_string()) else {
            return false;
        };
        self.report(
            "create_bus",
            c.create_bus(&name.to_string(), Some(parent)).map(|_| ()),
        )
    }

    #[func]
    fn set_bus_latency_compensation(&self, name: GString, max_frames: i64) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let (Some(id), Ok(frames)) = (bus(c, &name.to_string()), usize::try_from(max_frames))
        else {
            return false;
        };
        self.report(
            "set_bus_latency_compensation",
            c.set_bus_latency_compensation(id, frames),
        )
    }

    #[func]
    fn set_resampling_quality(&self, quality: i32) -> bool {
        let quality = match quality {
            0 => ResamplingQuality::Linear,
            1 => ResamplingQuality::Balanced,
            2 => ResamplingQuality::High,
            _ => return false,
        };
        self.control.as_ref().is_some_and(|c| {
            self.report("set_resampling_quality", c.set_resampling_quality(quality))
        })
    }

    #[func]
    fn set_binaural(&self, enabled: bool, tap_budget: i64) -> bool {
        let Ok(budget) = usize::try_from(tap_budget) else {
            return false;
        };
        let mode = if enabled {
            BinauralMode::Parametric
        } else {
            BinauralMode::Off
        };
        self.control
            .as_ref()
            .is_some_and(|c| self.report("set_binaural", c.set_binaural_with_budget(mode, budget)))
    }

    /// Full credits for the bundled measurements, even if the mode is off.
    /// Returns an empty string when built without the embedded data.
    #[func]
    fn builtin_hrtf_notice(&self) -> GString {
        #[cfg(feature = "builtin-hrtf")]
        {
            GString::from(kokoro_hrtf::BUILTIN_NOTICE)
        }
        #[cfg(not(feature = "builtin-hrtf"))]
        {
            GString::default()
        }
    }

    /// Prepare the embedded Viking v2 T bank on the main thread, or use the
    /// parametric model at other rates. False disables all headphone modes.
    #[func]
    fn enable_hrtf(&self, enabled: bool, #[opt(default = 128)] voice_limit: i64) -> bool {
        if !enabled {
            return self.set_binaural(false, 0);
        }
        if !(1..=128).contains(&voice_limit) {
            return false;
        }
        self.install_hrtf(voice_limit as usize, None)
    }

    /// Adjust the number of headphone voices to measured mixer time.
    /// Turn off with enable_hrtf(false). Fixed limits never read the clock.
    #[func]
    fn enable_adaptive_hrtf(
        &self,
        #[opt(default = 8)] min_voices: i64,
        #[opt(default = 128)] max_voices: i64,
        #[opt(default = 60)] target_percent: i64,
    ) -> bool {
        if !(1..=128).contains(&max_voices)
            || !(1..=max_voices).contains(&min_voices)
            || !(10..=90).contains(&target_percent)
        {
            return false;
        }
        self.install_hrtf(
            max_voices as usize,
            Some((min_voices as usize, target_percent as u8)),
        )
    }

    fn install_hrtf(&self, limit: usize, adaptive: Option<(usize, u8)>) -> bool {
        #[cfg(not(feature = "builtin-hrtf"))]
        {
            let _ = (limit, adaptive);
            false
        }
        #[cfg(feature = "builtin-hrtf")]
        {
            let Some(control) = &self.control else {
                return false;
            };
            let Ok(mode) = kokoro_hrtf::builtin_mode(control.audio_config().sample_rate) else {
                return false;
            };
            let budget = kokoro::engine::DEFAULT_BINAURAL_TAP_BUDGET;
            if let Some((floor, target)) = adaptive {
                self.report(
                    "enable_adaptive_hrtf",
                    control.set_adaptive_binaural(mode, budget, floor, limit, target),
                )
            } else {
                self.report(
                    "enable_hrtf",
                    control.set_binaural_with_voice_limit(mode, budget, limit),
                )
            }
        }
    }

    /// Read an offline-compiled .khrtf via Godot's virtual filesystem, including PCKs.
    #[func]
    fn load_hrtf_bank(
        &self,
        path: GString,
        tap_budget: i64,
        #[opt(default = false)] bilinear: bool,
    ) -> bool {
        if self.control.is_none() || tap_budget <= 0 || !FileAccess::file_exists(&path) {
            return false;
        }
        let Some(mut file) = FileAccess::open(&path, ModeFlags::READ) else {
            return false;
        };
        let length = file.get_length();
        if !(1..=kokoro_hrtf::MAX_BYTES as u64).contains(&length) {
            return false;
        }
        let bytes = file.get_buffer(length as i64);
        bytes.len() == length as usize && self.set_hrtf_bank(bytes, tap_budget, bilinear)
    }

    /// Validate before publication. Neither the input bytes nor the file are retained.
    #[func]
    fn set_hrtf_bank(
        &self,
        bytes: PackedByteArray,
        tap_budget: i64,
        #[opt(default = false)] bilinear: bool,
    ) -> bool {
        let (Some(c), Ok(budget)) = (&self.control, usize::try_from(tap_budget)) else {
            return false;
        };
        let Ok(mut compiled) = kokoro_hrtf::CompiledHrtf::from_bytes(bytes.as_slice()) else {
            return false;
        };
        if compiled.bank.sample_rate() != c.audio_config().sample_rate {
            return false;
        }
        if bilinear && compiled.bank.enable_bilinear_interpolation().is_err() {
            return false;
        }
        self.report(
            "set_hrtf_bank",
            c.set_binaural_with_budget(BinauralMode::Hrir(compiled.bank), budget),
        )
    }

    /// Each dictionary contains a listener-local Vector3 and two PackedFloat32Arrays.
    #[func]
    fn set_hrir(&self, sample_rate: i64, points: VarArray, tap_budget: i64) -> bool {
        let (Some(c), Ok(budget)) = (&self.control, usize::try_from(tap_budget)) else {
            return false;
        };
        if sample_rate != i64::from(c.audio_config().sample_rate) {
            return false;
        }
        let Some(responses) = rows(&points, MAX_HRIR_DIRECTIONS, |d| {
            let direction = d.get("direction")?.try_to::<Vector3>().ok()?.to_array();
            let left = d.get("left")?.try_to::<PackedFloat32Array>().ok()?;
            let right = d.get("right")?.try_to::<PackedFloat32Array>().ok()?;
            (left.len() == right.len() && (1..=MAX_HRIR_TAPS).contains(&left.len()))
                .then_some((direction, left, right))
        }) else {
            return false;
        };
        let views: Vec<_> = responses
            .iter()
            .map(|(direction, left, right)| HrirDirection {
                direction: *direction,
                left: left.as_slice(),
                right: right.as_slice(),
            })
            .collect();
        let Ok(bank) = HrirBank::new(c.audio_config().sample_rate, &views) else {
            return false;
        };
        self.report(
            "set_hrir",
            c.set_binaural_with_budget(BinauralMode::Hrir(bank), budget),
        )
    }

    #[func]
    fn set_emitter_occlusion_filtered(
        &self,
        id: i64,
        slot: i32,
        sample_frame: i64,
        amount: f32,
        cutoff_hz: f32,
    ) -> bool {
        self.occlusion(id, slot, sample_frame, amount, Some(cutoff_hz))
    }

    /// Capture this resource's settings now. Later edits require rebinding.
    #[func]
    fn set_parameters(&self, scope: i32, id: Variant, values: VarDictionary) -> bool {
        use kokoro::engine::ParameterScope::*;
        let Some(c) = &self.control else { return false };
        let numeric = || u64::try_from(id.try_to::<i64>().ok()?).ok();
        let Some(target) = (match scope {
            0 => id
                .try_to::<GString>()
                .ok()
                .and_then(|s| c.event_id(&s.to_string()))
                .map(Event),
            1 => numeric().map(|i| Object(AudioObjectId(i))),
            2 => numeric().map(|i| Instance(EventInstanceId(i))),
            _ => None,
        }) else {
            return false;
        };
        let mut entries = Vec::new();
        for (k, v) in values.iter_shared() {
            let Ok(name) = k.try_to::<GString>() else {
                return false;
            };
            let name = name.to_string();
            let value = if v.is_nil() {
                None
            } else {
                let Some(x) = number(&values, &name) else {
                    return false;
                };
                Some(x)
            };
            entries.push((name, value));
        }
        c.set_parameters(
            target,
            &entries
                .iter()
                .map(|(n, v)| (n.as_str(), *v))
                .collect::<Vec<_>>(),
        )
        .is_ok()
    }
    /// One slot for all bands. Return the stable effect index, or -1 on rejection.
    #[func]
    fn add_eq_effect(&self, name: GString, bands: VarArray) -> i64 {
        use kokoro::dsp::{EqBand, EqKind, MAX_EQ_BANDS, ParametricEq};
        let Some(c) = &self.control else { return -1 };
        let Some(id) = bus(c, &name.to_string()) else {
            return -1;
        };
        let Some(bands) = rows(&bands, MAX_EQ_BANDS, |d| {
            let kind = match d
                .get("kind")?
                .try_to::<GString>()
                .ok()?
                .to_string()
                .as_str()
            {
                "peak" => EqKind::Peak,
                "low_shelf" => EqKind::LowShelf,
                "high_shelf" => EqKind::HighShelf,
                _ => return None,
            };
            Some(EqBand {
                kind,
                frequency: number(d, "frequency")?,
                q: number(d, "q")?,
                gain_db: number(d, "gain_db")?,
            })
        }) else {
            return -1;
        };
        let Some(eq) = ParametricEq::new(&bands) else {
            return -1;
        };
        c.add_bus_effect_with_id(id, Box::new(eq))
            .map_or(-1, |i| i as i64)
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_sidechain(
        &self,
        target: GString,
        source: GString,
        threshold_db: f32,
        ratio_or_depth_db: f32,
        duck: bool,
        rms_ms: f32,
        times_ms: Vector3,
    ) -> bool {
        use kokoro::engine::{Detector, Dynamics, Sidechain};
        let Some(c) = &self.control else { return false };
        let Some(target) = bus(c, &target.to_string()) else {
            return false;
        };
        if source.is_empty() {
            return c.set_sidechain(target, None).is_ok();
        }
        let Some(source) = bus(c, &source.to_string()) else {
            return false;
        };
        let detector = if rms_ms == 0. {
            Detector::Peak
        } else {
            Detector::Rms { window_ms: rms_ms }
        };
        let dynamics = if duck {
            Dynamics::Duck {
                depth_db: ratio_or_depth_db,
            }
        } else {
            Dynamics::Compress {
                ratio: ratio_or_depth_db,
            }
        };
        c.set_sidechain(
            target,
            Some(Sidechain {
                source,
                detector,
                dynamics,
                threshold_db,
                attack_ms: times_ms.x,
                hold_ms: times_ms.y,
                release_ms: times_ms.z,
            }),
        )
        .is_ok()
    }
    #[func]
    fn bind_bus_parameter(&self, mapping: Option<Gd<KokoroBusAutomation>>) -> bool {
        let (Some(control), Some(mapping)) = (&self.control, mapping) else {
            return false;
        };
        mapping
            .bind()
            .binding(control)
            .is_some_and(|binding| control.bind_bus_parameter(binding).is_ok())
    }

    /// Parse the complete batch first, then publish all bindings in one command.
    #[func]
    fn bind_bus_parameters(&self, mappings: Array<Option<Gd<KokoroBusAutomation>>>) -> bool {
        let Some(control) = &self.control else {
            return false;
        };
        let bindings: Option<Vec<_>> = mappings
            .iter_shared()
            .map(|mapping| mapping?.bind().binding(control))
            .collect();
        bindings.is_some_and(|bindings| control.bind_bus_parameters(&bindings).is_ok())
    }

    #[func]
    fn unbind_bus_parameter(&self, mapping: Option<Gd<KokoroBusAutomation>>) -> bool {
        let (Some(control), Some(mapping)) = (&self.control, mapping) else {
            return false;
        };
        let mapping = mapping.bind();
        mapping.destination(control).is_some_and(|target| {
            control
                .unbind_bus_parameter(&mapping.parameter.to_string(), target)
                .is_ok()
        })
    }

    #[func]
    fn clear_parameter(&self, name: GString) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| self.report("clear_parameter", c.clear_parameter(&name.to_string())))
    }

    #[func]
    fn set_bus_effect_bypass(&self, name: GString, index: i64, bypass: bool, fade_ms: f32) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let (Some(id), Ok(index)) = (bus(c, &name.to_string()), usize::try_from(index)) else {
            return false;
        };
        self.report(
            "set_bus_effect_bypass",
            c.set_bus_effect_bypass(id, index, bypass, fade_ms),
        )
    }

    #[func]
    fn replace_bus_sends(&self, sends: VarArray) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let limit = (c.config().max_buses - 1).saturating_mul(c.config().max_sends_per_bus);
        let Some(edges) = rows(&sends, limit, |d| {
            Some(BusSendState {
                source: bus(c, &d.get("source")?.try_to::<String>().ok()?)?,
                target: bus(c, &d.get("target")?.try_to::<String>().ok()?)?,
                gain: number(d, "gain")?,
            })
        }) else {
            return false;
        };
        self.report("replace_bus_sends", c.replace_bus_sends(&edges))
    }

    #[func]
    fn set_listeners(&self, views: VarArray) -> bool {
        let Some(views) = rows(&views, MAX_LISTENERS, listener) else {
            return false;
        };
        self.control
            .as_ref()
            .is_some_and(|c| self.report("set_listeners", c.set_listeners(&views)))
    }

    #[func]
    pub(crate) fn set_emitter_motion(&self, id: i64, position: Vector3, velocity: Vector3) -> bool {
        let Some(id) = checked_emitter_id(id) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_emitter_motion",
                c.set_emitter_motion(id, position.to_array(), velocity.to_array()),
            )
        })
    }

    /// Half angles in degrees. The source axis is supplied in world space.
    #[func]
    fn set_emitter_directivity(
        &self,
        id: i64,
        forward: Vector3,
        inner_degrees: f32,
        outer_degrees: f32,
        outer_gain: f32,
    ) -> bool {
        let Some(id) = checked_emitter_id(id) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            c.set_emitter_directivity(
                id,
                Some(kokoro::engine::Directivity {
                    forward: forward.to_array(),
                    inner_degrees,
                    outer_degrees,
                    outer_gain,
                }),
            )
            .is_ok()
        })
    }
    #[func]
    fn clear_emitter_directivity(&self, id: i64) -> bool {
        let Some(id) = checked_emitter_id(id) else {
            return false;
        };
        self.control
            .as_ref()
            .is_some_and(|c| c.set_emitter_directivity(id, None).is_ok())
    }
    /// Low, mid and high losses in dB per metre. Vector3.ZERO disables all bands.
    #[func]
    fn set_emitter_air_absorption(&self, id: i64, loss_db_per_m: Vector3) -> bool {
        let Some(id) = checked_emitter_id(id) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            c.set_emitter_air_absorption(id, loss_db_per_m.to_array())
                .is_ok()
        })
    }

    #[func]
    fn set_emitter_propagation(
        &self,
        id: i64,
        slot: i32,
        frame: i64,
        lifetime: i64,
        blocked: f32,
        transmission: Vector3,
    ) -> bool {
        let (Some(id), Ok(slot), Ok(sample_frame), Ok(valid_frames)) = (
            checked_emitter_id(id),
            usize::try_from(slot),
            u64::try_from(frame),
            u32::try_from(lifetime),
        ) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            c.set_emitter_propagation(
                id,
                slot,
                kokoro::engine::Propagation {
                    sample_frame,
                    valid_frames,
                    blocked,
                    transmission: transmission.to_array(),
                },
            )
            .is_ok()
        })
    }
    #[func]
    fn set_emitter_occlusion(&self, id: i64, slot: i32, sample_frame: i64, amount: f32) -> bool {
        self.occlusion(id, slot, sample_frame, amount, None)
    }

    fn occlusion(
        &self,
        id: i64,
        slot: i32,
        sample_frame: i64,
        amount: f32,
        cutoff_hz: Option<f32>,
    ) -> bool {
        let (Some(id), Ok(slot), Ok(sample_frame)) = (
            checked_emitter_id(id),
            usize::try_from(slot),
            u64::try_from(sample_frame),
        ) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            self.report(
                "set_emitter_occlusion",
                c.set_emitter_occlusion_filtered(
                    id,
                    slot,
                    Occlusion {
                        sample_frame,
                        amount,
                    },
                    cutoff_hz,
                ),
            )
        })
    }

    #[func]
    fn add_room_reverb(
        &self,
        name: GString,
        first_ms: f32,
        rt60: f32,
        damping: f32,
        early: f32,
        late: f32,
    ) -> bool {
        let Some(c) = &self.control else { return false };
        let (Some(id), Some(effect)) = (
            bus(c, &name.to_string()),
            kokoro::dsp::RoomReverb::new(first_ms, rt60, damping, early, late),
        ) else {
            return false;
        };
        self.report("add_room_reverb", c.add_bus_effect(id, Box::new(effect)))
    }

    #[func]
    fn set_environments(&self, zones: VarArray) -> bool {
        let Some(c) = &self.control else { return false };
        let Some(plan) = rows(&zones, MAX_REVERB_ZONES, |d| {
            Some(kokoro::engine::EnvironmentZone {
                bus: bus(c, &d.get("bus")?.try_to::<GString>().ok()?.to_string())?,
                center: d.get("center")?.try_to::<Vector3>().ok()?.to_array(),
                extent: d.get("extent")?.try_to::<Vector3>().ok()?.to_array(),
                blend: number(d, "blend")?,
                send: number(d, "send")?,
                priority: d.get("priority")?.try_to::<i64>().ok()?.try_into().ok()?,
            })
        }) else {
            return false;
        };
        self.report("set_environments", c.set_environments(&plan))
    }

    #[func]
    fn set_reverb_zones(&self, return_bus: GString, zones: VarArray) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let Some(id) = bus(c, &return_bus.to_string()) else {
            return false;
        };
        let Some(zones) = rows(&zones, MAX_REVERB_ZONES, |d| {
            Some(ReverbZone {
                center: d.get("center")?.try_to::<Vector3>().ok()?.to_array(),
                inner_radius: number(d, "inner_radius")?,
                outer_radius: number(d, "outer_radius")?,
                send: number(d, "send")?,
            })
        }) else {
            return false;
        };
        self.report("set_reverb_zones", c.set_reverb_zones(id, &zones))
    }
}
