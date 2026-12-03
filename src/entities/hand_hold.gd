class_name HandHold extends RefCounted
## One hand closed around part of an item, the way a hand holds a handle: the part runs
## through the fist, the palm rests on it, the fingers wrap it from one side and the thumb
## closes over them from the other. PlayerModel places the hand from this and closes every
## finger joint on the item's real shape (GripField).

## World space of the item model, in which `origin`, `thumb` and `back` are given and the
## field is measured.
var space: Transform3D
## A point on the line the hand closes around, such as the middle of a handle.
var origin: Vector3
## Along that line, toward the side where the index finger and thumb come out of the fist.
var thumb: Vector3
## Across it, toward the back of the hand: the palm meets the item from this side.
var back: Vector3
var field: GripField
## How far the fingers may close when nothing stops them, 0..1.
var closure: float = 1.0
## Where the hand may slide along the item, in item space, when the arm cannot reach
## `origin`; equal to `origin` when it may not.
var slide_to: Vector3
## How far from the wrist the part crosses the palm, in palm lengths: deep in the palm for a
## handle the fingers wrap, near the knuckles for a pistol grip held high under the frame.
var seat: float = 0.62
## Place the palm this far off the surface: a hand laid over another hand rather than the item.
var lift: float = 0.0

static func around(item_space: Transform3D, shape: GripField, at: Vector3, thumb_side: Vector3, back_side: Vector3) -> HandHold:
	var hold: HandHold = HandHold.new()
	hold.space = item_space
	hold.field = shape
	hold.origin = at
	hold.slide_to = at
	hold.thumb = thumb_side.normalized()
	hold.back = (back_side - hold.thumb * back_side.dot(hold.thumb)).normalized()
	return hold

## Moves the hold onto the middle of the part of the item nearest to it, in the section across
## `thumb`: a handle that runs off the model's axis is still held round its middle.
func centre() -> HandHold:
	if not field:
		return self
	var across: Vector3 = thumb.cross(back)
	var inside: Array[Vector3] = []
	for i: int in range(-15, 16):
		for j: int in range(-15, 16):
			var point: Vector3 = origin + back * (i * 0.01) + across * (j * 0.01)
			if field.distance_at(point) <= 0.0:
				inside.append(point)
	if inside.is_empty():
		return self
	var nearest: Vector3 = inside[0]
	for point: Vector3 in inside:
		if point.distance_squared_to(origin) < nearest.distance_squared_to(origin):
			nearest = point
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0
	for point: Vector3 in inside:
		if point.distance_to(nearest) <= 0.035:
			sum += point
			count += 1
	var shift: Vector3 = sum / count - origin
	origin += shift
	slide_to += shift
	return self

## The hold moved `fraction` of the way toward `slide_to`.
func slid(fraction: float) -> HandHold:
	var moved: HandHold = HandHold.around(space, field, origin.lerp(slide_to, fraction), thumb, back)
	moved.closure = closure
	moved.seat = seat
	moved.lift = lift
	return moved

## The hold's frame in world space: x toward the thumb, z toward the back of the hand.
func frame() -> Basis:
	var world_thumb: Vector3 = (space.basis * thumb).normalized()
	var world_back: Vector3 = (space.basis * back).normalized()
	world_back = (world_back - world_thumb * world_back.dot(world_thumb)).normalized()
	return Basis(world_thumb, world_back.cross(world_thumb), world_back)

## Where the palm meets the item, in world space: the first surface met coming in from the
## back of the hand toward `origin`. Without a shape it is `origin` itself.
func palm_point() -> Vector3:
	if field:
		var start: Vector3 = origin + back * 0.16
		var hit: float = field.surface_along(start, -back, 0.24)
		if hit >= 0.0:
			return space * (start - back * (hit - lift))
	return space * (origin + back * lift)

## Distance from a world point to the item's surface.
func gap(point: Vector3) -> float:
	return field.distance_at(space.affine_inverse() * point) if field else GripField.FAR
