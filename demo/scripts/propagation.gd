extends RefCounted

var gain := Vector3.ONE
var apparent := Vector3.ZERO
var excess_seconds := 0.0

## Collect collider materials during a physics tick. An empty packed array
## represents a clear ray. Kokoro combines the paths and submits the result.
func update(manager: KokoroAudioManager, space: PhysicsDirectSpaceState3D,
		id: int, slot: int, ear: Vector3, source: Vector3, mask: int, radius := 0.15,
		portals := [], ear_room := 0, source_room := 0) -> int:
	var frame := manager.audio_sample_position()
	var direction := ear.direction_to(source)
	var axis := Vector3.RIGHT if absf(direction.y) > 0.95 else Vector3.UP
	var right := direction.cross(axis).normalized() * radius
	var up := right.cross(direction)
	var rays := []
	for offset: Vector3 in [Vector3.ZERO, right, -right, up, -up]:
		var layers := PackedVector3Array()
		if ear != source:
			var ray := PhysicsRayQueryParameters3D.create(ear,source+offset,mask)
			ray.hit_from_inside = true
			var crossed: Array[RID] = []
			for i in KokoroAudioManager.MAX_PROPAGATION_LAYERS:
				var hit := space.intersect_ray(ray)
				if hit.is_empty():
					break
				var material: Variant = hit.collider.get_meta("transmission",Vector3.ZERO)
				if not material is Vector3:
					return -1
				layers.append(material)
				crossed.append(hit.rid)
				ray.exclude = crossed
		rays.append(layers)
	var result := manager.update_emitter_propagation(id,slot,frame,int(AudioServer.get_mix_rate()*0.2),
		portals,rays,ear_room,ear,source_room,source)
	if result.is_empty():
		return -1
	gain = result.gain
	apparent = result.apparent
	excess_seconds = result.excess_seconds
	return result.hits
