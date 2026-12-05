extends RefCounted
## Authored rest points of one course: campfires that warm and revive the crew, and the
## checkpoints where explorers rest.
##
## State: the course's `Campfires` and `Checkpoints` marker groups (either may be absent).
## Every peer reads them; the markers carry their radius, warmth and revival values.
## Lifetime: set once when the course is loaded and kept for the world's lifetime.
## Authority: the host applies warmth to the crew's health; the world owns that health.

var campfires: Node3D
var checkpoints: Node3D

## The campfire whose warmth reaches `at`, or null.
func campfire_at(at: Vector3) -> Marker3D:
	if not campfires:
		return null
	for fire: Node in campfires.get_children():
		if fire is Marker3D and at.distance_to((fire as Marker3D).global_position) <= float(fire.get_meta("radius", 2.6)):
			return fire
	return null

## Host: the health of a walker standing by a campfire after `delta` seconds of warmth.
func warmed(current: float, at: Vector3, max_health: float, delta: float) -> float:
	var fire: Marker3D = campfire_at(at)
	return minf(max_health, current + float(fire.get_meta("heal_per_second", 0.0)) * delta) if fire else current

## The rest station at `at`, -1 when none. A course without authored checkpoints falls back
## to the generated plan's stations, when it has one.
func station_at(at: Vector3, plan: RoutePlan) -> int:
	if not checkpoints:
		return RouteRescue.nearest_station(plan, at) if plan else -1
	for marker: Marker3D in checkpoints.get_children():
		if at.distance_to(marker.global_position) <= float(marker.get_meta("radius", 2.2)):
			return marker.get_index()
	return -1
