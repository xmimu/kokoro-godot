//! Control-side queries; no physics locks or Godot values enter the audio thread.
use super::*;
use kokoro::engine::Propagation;
use kokoro::spatial::rooms::{
    AcousticSolution, MAX_LAYERS, MAX_PORTALS, MAX_RAYS, Portal, PortalPath, RoomBake, SlidingPanel,
};

fn vector(d: &VarDictionary, key: &str) -> Option<[f32; 3]> {
    let v = d.get(key)?;
    if v.get_type() != VariantType::VECTOR3 {
        return None;
    }
    Some(v.try_to::<Vector3>().ok()?.to_array())
}

fn portal(d: &VarDictionary) -> Option<Portal> {
    let room = |key: &str| {
        let v = d.get(key)?;
        if v.get_type() != VariantType::INT {
            return None;
        }
        u32::try_from(v.try_to::<i64>().ok()?).ok()
    };
    Some(Portal {
        rooms: [room("a")?, room("b")?],
        center: vector(d, "center")?,
        extent: vector(d, "extent")?,
        open: scene::number(d, "open")?,
    })
}

// Translate engine objects on the control thread. Each packed vector array
// describes one physical ray, including empty arrays for unobstructed rays.
fn solve(
    entries: &VarArray,
    rays: &VarArray,
    ear_room: i64,
    ear: Vector3,
    source_room: i64,
    source: Vector3,
) -> Option<AcousticSolution> {
    if entries.len() > MAX_PORTALS || !(1..=MAX_RAYS).contains(&rays.len()) {
        return None;
    }
    let mut frames = [Portal {
        rooms: [0; 2],
        center: [0.; 3],
        extent: [0.; 3],
        open: 0.,
    }; MAX_PORTALS];
    let mut panels = [SlidingPanel::default(); MAX_PORTALS];
    let mut count = 0;
    for (i, v) in entries.iter_shared().enumerate() {
        let d = v.try_to::<VarDictionary>().ok()?;
        frames[i] = portal(&d)?;
        if d.contains_key("panel_offset") || d.contains_key("panel_transmission") {
            panels[count] = SlidingPanel {
                portal_index: i,
                offset: vector(&d, "panel_offset")?,
                transmission: vector(&d, "panel_transmission")?,
            };
            count += 1;
        }
    }
    let mut storage = [[[0.; 3]; MAX_LAYERS]; MAX_RAYS];
    let mut layers: [&[[f32; 3]]; MAX_RAYS] = [&[]; MAX_RAYS];
    for ((dst, slot), v) in storage.iter_mut().zip(&mut layers).zip(rays.iter_shared()) {
        // A coercing Variant conversion can turn unrelated values into
        // empty arrays, which would falsely mark an obstructed ray clear.
        if v.get_type() != VariantType::PACKED_VECTOR3_ARRAY {
            return None;
        }
        let hits = v.try_to::<PackedVector3Array>().ok()?;
        let dst = dst.get_mut(..hits.len())?;
        for (material, value) in dst.iter_mut().zip(hits.as_slice()) {
            *material = value.to_array();
        }
        *slot = dst;
    }
    AcousticSolution::solve(
        &frames[..entries.len()],
        &panels[..count],
        &layers[..rays.len()],
        ear_room.try_into().ok()?,
        ear.to_array(),
        source_room.try_into().ok()?,
        source.to_array(),
    )
}

#[godot_api(secondary)]
impl KokoroAudioManager {
    #[func]
    fn portal_path(
        &self,
        entries: VarArray,
        ear_room: i64,
        ear: Vector3,
        source_room: i64,
        source: Vector3,
    ) -> VarDictionary {
        let mut out = VarDictionary::new();
        if entries.len() > MAX_PORTALS {
            return out;
        }
        let (Ok(a), Ok(b)) = (u32::try_from(ear_room), u32::try_from(source_room)) else {
            return out;
        };
        let Some(plan) = entries
            .iter_shared()
            .map(|v| {
                let d = v.try_to::<VarDictionary>().ok()?;
                // This low-level query only describes unpartitioned openings.
                if d.contains_key("panel_offset") || d.contains_key("panel_transmission") {
                    return None;
                }
                portal(&d)
            })
            .collect::<Option<Vec<_>>>()
        else {
            return out;
        };
        if let Some(p) = PortalPath::find(&plan, a, ear.to_array(), b, source.to_array()) {
            out.set("hops", p.hops as i64);
            out.set("distance", p.distance);
            out.set("apparent", Vector3::from_array(p.apparent));
            out.set("bands", Vector3::from_array(p.bands));
            out.set("excess_seconds", p.excess_seconds);
        }
        out
    }

    /// Capture the engine clock before sampling physics, without polling the statistics dictionary.
    #[func]
    fn audio_sample_position(&self) -> i64 {
        self.control
            .as_ref()
            .map_or(0, |c| c.sample_position() as i64)
    }

    /// Solve and publish one measurement. Errors leave the previous target intact.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn update_emitter_propagation(
        &self,
        id: i64,
        slot: i32,
        frame: i64,
        lifetime: i64,
        entries: VarArray,
        rays: VarArray,
        ear_room: i64,
        ear: Vector3,
        source_room: i64,
        source: Vector3,
    ) -> VarDictionary {
        let mut out = VarDictionary::new();
        let (Some(c), Some(id), Ok(slot), Ok(frame), Ok(lifetime)) = (
            self.control.as_ref(),
            checked_emitter_id(id),
            usize::try_from(slot),
            u64::try_from(frame),
            u32::try_from(lifetime),
        ) else {
            return out;
        };
        let Some(s) = solve(&entries, &rays, ear_room, ear, source_room, source) else {
            return out;
        };
        if c.set_emitter_propagation(id, slot, Propagation::from_solution(frame, lifetime, &s))
            .is_err()
        {
            return out;
        }
        out.set("hits", s.hits as i64);
        out.set("blocked", s.blocked);
        out.set("transmission", Vector3::from_array(s.transmission));
        out.set("gain", Vector3::from_array(s.gain));
        out.set("apparent", Vector3::from_array(s.apparent));
        out.set("excess_seconds", s.excess_seconds);
        out
    }

    #[func]
    fn bake_room(
        &self,
        size: Vector3,
        source: Vector3,
        ear: Vector3,
        surfaces: PackedFloat32Array,
        order: i64,
        rate: i64,
    ) -> PackedFloat32Array {
        let (Ok(surfaces), Ok(order), Ok(rate)) = (
            surfaces.as_slice().try_into(),
            u32::try_from(order),
            u32::try_from(rate),
        ) else {
            return PackedFloat32Array::new();
        };
        let bake = RoomBake {
            size: size.to_array(),
            source: source.to_array(),
            ear: ear.to_array(),
            surfaces,
            order,
            rate,
        };
        bake.bake().map_or_else(PackedFloat32Array::new, |ir| {
            PackedFloat32Array::from(ir.as_slice())
        })
    }
}
