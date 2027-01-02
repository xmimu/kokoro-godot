extends RefCounted

const MAX_BARRIERS := 4
## Effective low, mid and high pressure gains from the last successful submission.
var gain := Vector3.ONE

## Call during a physics tick. The mask should contain acoustic barriers only.
## Return the number of obstructed rays, or -1 if submission failed.
func update(manager: KokoroAudioManager, space: PhysicsDirectSpaceState3D,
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
		# A transmitting panel can hide another wall. Count each body once,
		# and keep the number of physics queries per ray bounded.
		var crossed: Array[RID] = []
		var transmission := Vector3.ONE
		while not hit.is_empty():
			var material: Variant = hit.collider.get_meta("transmission", Vector3.ZERO)
			if not material is Vector3 or not material.is_finite() or material != material.clamp(Vector3.ZERO, Vector3.ONE):
				return -1
			transmission *= material
			crossed.append(hit.rid)
			if crossed.size() == MAX_BARRIERS or transmission.max(diffraction) == diffraction:
				break
			ray.exclude = crossed
			hit = space.intersect_ray(ray)
		# Later barriers can only reduce the straight path. Once diffraction
		# dominates all three bands there is no need for another query.
		sum += transmission.max(diffraction)
		hits += 1
	var bands := sum / maxf(hits, 1)
	var blocked := hits / 5.0
	if not manager.set_emitter_propagation(id, slot, clock.sample_position,
			int(clock.sample_rate / 5.0), blocked, bands):
		return -1
	gain = Vector3.ONE.lerp(bands,blocked)
	return hits
