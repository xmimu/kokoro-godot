//! Control-side queries; no physics locks or Godot values enter the audio thread.
use super::*;
use kokoro::spatial::rooms::{MAX_PORTALS, Portal, PortalPath, RoomBake};

fn portal(v: Variant) -> Option<Portal> {
    let d = v.try_to::<VarDictionary>().ok()?;
    let room = |key: &str| u32::try_from(d.get(key)?.try_to::<i64>().ok()?).ok();
    Some(Portal {
        rooms: [room("a")?, room("b")?],
        center: d.get("center")?.try_to::<Vector3>().ok()?.to_array(),
        extent: d.get("extent")?.try_to::<Vector3>().ok()?.to_array(),
        open: d.get("open")?.try_to::<f64>().ok()? as f32,
    })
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
            .map(portal)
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
