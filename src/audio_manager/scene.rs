//! Main-thread translation of Godot scene data into Kokoro control calls.
use super::*;
use godot::classes::file_access::ModeFlags;
use kokoro::engine::ResamplingQuality;
use kokoro::engine::{BusRtpcBinding, BusRtpcTarget, BusSendState, MAX_REVERB_ZONES, Occlusion};
use kokoro::spatial::{
    BinauralMode, HrirBank, HrirDirection, Listener, MAX_HRIR_DIRECTIONS, MAX_HRIR_TAPS,
    MAX_LISTENERS, ReverbZone, SpatialListener,
};

fn number(d: &VarDictionary, key: &str) -> Option<f32> {
    let v = d.get(key)?;
    match v.get_type() {
        VariantType::INT => Some(v.try_to::<i64>().ok()? as f32),
        VariantType::FLOAT => Some(v.try_to::<f64>().ok()? as f32),
        _ => None,
    }
}

fn bus(c: &EngineControl, name: &str) -> Option<BusId> {
    if name.is_empty() {
        Some(BusId::MASTER)
    } else {
        c.bus_id(name)
    }
}

fn target(c: &EngineControl, d: &VarDictionary) -> Option<BusRtpcTarget> {
    let source = bus(c, &d.get("bus")?.try_to::<String>().ok()?)?;
    let index = || usize::try_from(d.get("index")?.try_to::<i64>().ok()?).ok();
    match d.get("kind")?.try_to::<String>().ok()?.as_str() {
        "frequency" => Some(BusRtpcTarget::FilterFrequency {
            bus: source,
            index: index()?,
        }),
        "q" => Some(BusRtpcTarget::FilterQ {
            bus: source,
            index: index()?,
        }),
        "send" => Some(BusRtpcTarget::SendGain {
            source,
            target: bus(c, &d.get("target")?.try_to::<String>().ok()?)?,
        }),
        _ => None,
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
fn rows<T>(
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
        report(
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
        report(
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
        self.control
            .as_ref()
            .is_some_and(|c| report("set_resampling_quality", c.set_resampling_quality(quality)))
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
            .is_some_and(|c| report("set_binaural", c.set_binaural_with_budget(mode, budget)))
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
                report(
                    "enable_adaptive_hrtf",
                    control.set_adaptive_binaural(mode, budget, floor, limit, target),
                )
            } else {
                report(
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
        report(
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
        report(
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

    #[func]
    fn bind_bus_rtpc(
        &self,
        name: GString,
        destination: VarDictionary,
        input: Vector2,
        output: Vector2,
        priority: i32,
    ) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let (Some(target), Ok(priority)) = (target(c, &destination), i16::try_from(priority))
        else {
            return false;
        };
        report(
            "bind_bus_rtpc",
            c.bind_bus_rtpc(
                BusRtpcBinding::new(
                    name.to_string(),
                    target,
                    input.x,
                    input.y,
                    output.x,
                    output.y,
                )
                .with_priority(priority),
            ),
        )
    }

    #[func]
    fn unbind_bus_rtpc(&self, name: GString, destination: VarDictionary) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let Some(target) = target(c, &destination) else {
            return false;
        };
        report(
            "unbind_bus_rtpc",
            c.unbind_bus_rtpc(&name.to_string(), target),
        )
    }

    #[func]
    fn clear_rtpc(&self, name: GString) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| report("clear_rtpc", c.clear_rtpc(&name.to_string())))
    }

    #[func]
    fn set_bus_effect_bypass(&self, name: GString, index: i64, bypass: bool, fade_ms: f32) -> bool {
        let Some(c) = &self.control else {
            return false;
        };
        let (Some(id), Ok(index)) = (bus(c, &name.to_string()), usize::try_from(index)) else {
            return false;
        };
        report(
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
        report("replace_bus_sends", c.replace_bus_sends(&edges))
    }

    #[func]
    fn set_listeners(&self, views: VarArray) -> bool {
        let Some(views) = rows(&views, MAX_LISTENERS, listener) else {
            return false;
        };
        self.control
            .as_ref()
            .is_some_and(|c| report("set_listeners", c.set_listeners(&views)))
    }

    #[func]
    pub(crate) fn set_emitter_motion(&self, id: i64, position: Vector3, velocity: Vector3) -> bool {
        let Some(id) = checked_emitter_id(id) else {
            return false;
        };
        self.control.as_ref().is_some_and(|c| {
            report(
                "set_emitter_motion",
                c.set_emitter_motion(id, position.to_array(), velocity.to_array()),
            )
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
            report(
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
        report("set_reverb_zones", c.set_reverb_zones(id, &zones))
    }
}
