extends RefCounted

## Call during a physics tick. The mask should contain acoustic barriers only.
## Return the number of obstructed rays, or -1 if submission failed.
static func update(manager: KokoroAudioManager, space: PhysicsDirectSpaceState3D,
		id: int, slot: int, ear: Vector3, source: Vector3, mask: int, radius := 0.15, diffraction := Vector3.ZERO) -> int:
	var clock := manager.stats()
	var direction := ear.direction_to(source)
	var axis := Vector3.RIGHT if absf(direction.y) > 0.95 else Vector3.UP
	var right := direction.cross(axis).normalized() * radius
	var up := right.cross(direction)
	var hits := 0
	var sum := Vector3.ZERO
	for offset: Vector3 in [Vector3.ZERO, right, -right, up, -up]:
		if ear == source:
			break
		var ray := PhysicsRayQueryParameters3D.create(ear, source + offset, mask)
		ray.hit_from_inside = true
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			continue
		var material: Variant = hit.collider.get_meta("transmission", Vector3.ZERO)
		if not material is Vector3 or not material.is_finite() or material != material.clamp(Vector3.ZERO, Vector3.ONE):
			return -1
		sum += material
		hits += 1
	# Use the stronger path in each band. Do not add two copies of the source.
	var bands := (sum / maxf(hits, 1)).max(diffraction)
	if not manager.set_emitter_propagation(id, slot, clock.sample_position,
			int(clock.sample_rate / 5.0), hits / 5.0, bands):
		return -1
	return hits
