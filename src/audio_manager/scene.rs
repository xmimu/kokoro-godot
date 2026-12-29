//! Main-thread translation of Godot scene data into Kokoro control calls.
use super::*;
use kokoro::engine::{BusRtpcBinding, BusRtpcTarget, BusSendState, MAX_REVERB_ZONES, Occlusion};
use kokoro::spatial::{Listener, MAX_LISTENERS, ReverbZone, SpatialListener};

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

#[godot_api(secondary)]
impl KokoroAudioManager {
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
                c.set_emitter_occlusion(
                    id,
                    slot,
                    Occlusion {
                        sample_frame,
                        amount,
                    },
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
