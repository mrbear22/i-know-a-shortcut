class_name RouteWeapons extends RefCounted
## Melee weapons, firearms and binoculars: held poses, hand contacts and the numbers the
## host uses for hits. Item models face -Z (blade, muzzle or lenses) and +Z is the grip end.

enum Mode { NONE, SWING, AIM, LOOK }

## Weapon numbers live in the item definitions of content packs: `use: "melee"` items carry
## damage (hit points at a full-speed swing), hands (1 or 2), grip (metres from the +Z end) and
## optional shaft_x, axial and hit_sound; `use: "firearm"` items carry damage, pellets, spread,
## cooldown, range, zoom, sound, reload_sound, kick, rounds (magazine size), reload (seconds)
## and optional pistol, scope and flare flags.
## A melee weapon at rest: raised in front, angled slightly to the right.
const SWING_REST: Vector2 = Vector2(0.05, -0.30)
const SWING_PITCH: Vector2 = Vector2(-0.58, 0.85)
const SWING_YAW: Vector2 = Vector2(-0.96, 0.65)
## Where a shaft held across the body has its middle, in eye space.
const GUARD_CHEST: Vector3 = Vector3(-0.04, -0.46, -0.38)
## Seconds for raising a gun or binoculars to the eyes.
const RAISE_TIME: float = 0.32

static func kind(item: RigidBody3D) -> String:
	return String(item.get_meta("kind", "")) if item else ""

static func mode_for(item_kind: String) -> int:
	match Content.item_behavior(item_kind):
		"melee":
			return Mode.SWING
		"firearm":
			return Mode.AIM
		"binoculars":
			return Mode.LOOK
	return Mode.NONE

## The melee definition of an item, or an empty dictionary when it is not a melee weapon.
static func melee(item_kind: String) -> Dictionary:
	return Content.definition("item", item_kind) if Content.item_behavior(item_kind) == "melee" else {}

## The firearm definition of an item, or an empty dictionary when it is not a firearm.
static func firearm(item_kind: String) -> Dictionary:
	return Content.definition("item", item_kind) if Content.item_behavior(item_kind) == "firearm" else {}

static func handled(item: RigidBody3D) -> bool:
	return mode_for(kind(item)) != Mode.NONE

static func can_rotate(item: RigidBody3D, id: String) -> bool:
	return id.begins_with("jeep/") or ExpeditionGrip.placeable(item)

static func clamp_swing(swing: Vector2) -> Vector2:
	return Vector2(clampf(swing.x, SWING_PITCH.x, SWING_PITCH.y), clampf(swing.y, SWING_YAW.x, SWING_YAW.y))

## The raised weapon uses the same camera-local pose on the host and in first person.
static func held_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, swing: Vector2, raise: float) -> Transform3D:
	var item_kind: String = kind(item)
	match mode_for(item_kind):
		Mode.SWING:
			var eye: Transform3D = Transform3D(_look_basis(look), player.origin + Vector3.UP * height)
			var low: Transform3D = melee_carry_pose(player, item, height)
			return low.interpolate_with(eye * melee_view_pose(item, swing), smoothstep(0.0, 1.0, raise))
		Mode.AIM:
			return gun_pose(player, item, height, look, raise)
		Mode.LOOK:
			return binocular_pose(player, item, height, look, raise)
	return ExpeditionGrip.carry_pose(player, item)

## Carry a short blade at the side. A two-handed shaft crosses the body so the
## hands can stay in front of their own shoulders.
static func melee_carry_pose(player: Transform3D, item: RigidBody3D, height: float) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var spec: Dictionary = melee(kind(item))
	if spec.is_empty():
		spec = {"grip": 0.08}
	var grip: Vector3 = Vector3(float(spec.get("shaft_x", 0.0)), 0.0, size.z * 0.5 - float(spec["grip"]))
	var body := player.basis.orthonormalized()
	# The forearm runs forward and down to a hand in front of the belly; a hammer grip holds
	# the blade across it, so the point rises forward instead of following the forearm.
	var low_blade := body * Basis(Vector3.UP, -0.10) * Basis(Vector3.RIGHT, 0.95)
	var low_hand := player * Vector3(0.30, height * 0.50, -0.42)
	if int(spec.get("hands", 1)) == 2:
		var shaft := Basis(Vector3.UP, 1.27) * Basis(Vector3.RIGHT, 0.55)
		var edge: String = spec.get("cutting_edge", "")
		low_blade = body * _orient_cutting_edge(shaft, edge, Vector3.DOWN) if not edge.is_empty() else body * shaft
		var spacing: float = _support_spacing(spec, size.z * 0.5)
		low_hand = player * Vector3(spacing * 0.48 + 0.045, height * 0.51, -0.46)
	return Transform3D(low_blade, low_hand - low_blade * grip)

## Raised guns and binoculars turn with the head about the neck, which sits this far
## below the eye point, so they stay on the face when aiming up or down.
const NECK_DROP: float = 0.29
## How far a shouldered long gun turns the chest to the right, in radians.
const LONG_GUN_STANCE: float = 0.45

static func neck_pivot(player: Transform3D, height: float) -> Vector3:
	return player.origin + Vector3.UP * (height - NECK_DROP)

static func melee_view_pose(item: RigidBody3D, swing: Vector2, kick: float = 0.0) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var spec: Dictionary = melee(kind(item))
	var side: float = SWING_REST.y - swing.y
	var lift: float = swing.x - SWING_REST.x
	var two_handed: bool = int(spec["hands"]) == 2
	var neutral_x: float = 0.12
	var reach_x: float = clampf(side * 0.36, -0.20, 0.20) if two_handed else side * 0.54
	# One hand raises its blade upright beside the head, the fist above the elbow so the
	# forearm stands under it; two hands hold the shaft out before the chest.
	var rest := Vector3(neutral_x, -0.25, -0.54) if two_handed else Vector3(0.30, -0.16, -0.34)
	var grip_position: Vector3 = Vector3(rest.x + reach_x, clampf(rest.y + lift * 0.43, rest.y - 0.18, 0.13), rest.z + kick * 0.030 + 0.045 * absf(side))
	var guard_yaw: float = deg_to_rad(float(spec.get("swing_yaw", 0.0)))
	var yaw: float = guard_yaw - side * 0.75 if two_handed else -side * 1.16 - 0.10
	var neutral_pitch: float = _neutral_pitch(spec)
	if two_handed and guard_yaw > 0.0:
		# A shaft turned across the body rests with its middle before the chest: the main
		# hand drops toward the right hip and the support hand rises toward the left shoulder.
		var guard: Vector3 = Basis(Vector3.UP, guard_yaw) * Basis(Vector3.RIGHT, neutral_pitch) * Vector3.FORWARD
		grip_position += GUARD_CHEST - guard * _support_spacing(spec, size.z * 0.5) * 0.5 - rest
	var pitch: float = neutral_pitch + lift * 1.20 + kick * 0.06
	if two_handed:
		pitch = clampf(pitch, -0.65, 1.18)
	var roll: float = -0.24 - side * 0.48
	var edge: String = spec.get("cutting_edge", "")
	var blade := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	if not edge.is_empty():
		# The shaft follows the swing. Roll the cutting edge around it toward the gesture.
		blade = _orient_cutting_edge(blade, edge, Vector3(side, -0.14 - absf(lift), 0.0))
	else:
		blade *= Basis(Vector3.FORWARD, roll)
	var grip: Vector3 = Vector3(float(spec.get("shaft_x", 0.0)), 0.0, size.z * 0.5 - float(spec["grip"]))
	return Transform3D(blade, grip_position - blade * grip)

## Where a melee item points for the body's swing, as if it rested a little above level and
## straight ahead: a blade held upright or a shaft raised across the body to a guard is a
## ready stance, not a wind-up.
static func swing_direction(item: RigidBody3D, pose: Transform3D) -> Vector3:
	var spec: Dictionary = melee(kind(item))
	var guard: Basis = Basis(Vector3.UP, -deg_to_rad(float(spec.get("swing_yaw", 0.0))))
	return pose.basis.orthonormalized() * Basis(Vector3.RIGHT, -_neutral_pitch(spec)) * guard * Basis(Vector3.RIGHT, deg_to_rad(20.0)) * Vector3.FORWARD

## The raised pitch a melee item rests at before the mouse lifts or lowers it.
static func _neutral_pitch(spec: Dictionary) -> float:
	if spec.has("swing_pitch"):
		return deg_to_rad(float(spec["swing_pitch"]))
	if int(spec["hands"]) == 2:
		return deg_to_rad(20.0)
	return 0.69

static func _orient_cutting_edge(shaft: Basis, edge: String, desired: Vector3) -> Basis:
	var local_direction: Vector3 = (shaft.inverse() * desired).slide(Vector3.FORWARD)
	if local_direction.is_zero_approx():
		return shaft
	var local_edge: Vector3 = Vector3.LEFT if edge == "left" else Vector3.RIGHT
	return shaft * Basis(Vector3.FORWARD, local_edge.signed_angle_to(local_direction, Vector3.FORWARD))

static func _support_spacing(spec: Dictionary, half_length: float) -> float:
	if spec.has("support_grip"):
		return float(spec["support_grip"]) - float(spec["grip"])
	return clampf(half_length * 0.75, 0.14, 0.42)

static func _look_basis(look: Vector2) -> Basis:
	return Basis(Vector3.UP, look.x) * Basis(Vector3.RIGHT, look.y)

## Guns are placed by their rear end (butt or grip heel, +Z in item space) so nothing
## behind the hands can sink into the round toy belly or the big head.
static func gun_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var pistol: bool = firearm(kind(item)).get("pistol", false)
	var rear: Vector3 = Vector3(0.0, 0.0, size.z * 0.5)
	var body := player.basis.orthonormalized()
	var low_basis: Basis
	var low_rear: Vector3
	if pistol:
		# Held out in front of the belly, muzzle down and slightly inward.
		low_basis = body * Basis(Vector3.UP, 0.12) * Basis(Vector3.RIGHT, -0.52)
		low_rear = player * Vector3(0.16, height * 0.56, -0.47)
	else:
		# Low ready: butt beside the right of the chest, muzzle forward-left and down.
		low_basis = body * Basis(Vector3.UP, 0.26) * Basis(Vector3.RIGHT, -0.22)
		low_rear = player * Vector3(0.31, height * 0.60, -0.13)
	var low: Transform3D = Transform3D(low_basis, low_rear - low_basis * rear)
	var aim: Basis = _look_basis(look)
	# Raised: the butt rests on the right cheek below the eyes (the toy face is 0.30-0.40 m
	# in front of the eye point and the eyes about 0.08 m under it); a pistol is held out
	# past the face.
	var aim_rear := neck_pivot(player, height) + aim * ((Vector3(0.02, -0.17, -0.50) if pistol else Vector3(0.10, -0.32, -0.24)) + Vector3.UP * NECK_DROP)
	var aimed: Transform3D = Transform3D(aim, aim_rear - aim * rear)
	return low.interpolate_with(aimed, smoothstep(0.0, 1.0, raise))

static func binocular_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var body := player.basis.orthonormalized()
	# Low in front of the belly, then up to the eyes, close enough that the fists keep
	# their elbows bent below them.
	var low: Transform3D = Transform3D(body * Basis(Vector3.RIGHT, -0.35), player * Vector3(0.0, height * 0.64, -0.56))
	var aim: Basis = _look_basis(look)
	var raised: Transform3D = Transform3D(aim, neck_pivot(player, height) + aim * Vector3(0.0, NECK_DROP - 0.30, -0.36 - ExpeditionGrip.dimensions(item).z * 0.5))
	return low.interpolate_with(raised, smoothstep(0.0, 1.0, raise))

## Let the body follow a raised weapon: read the aim from where the item points, so
## every client can do it from the replicated item alone. Melee follows at half strength.
static func pose_body(model: PlayerModel, player: Transform3D, item: RigidBody3D, height: float) -> void:
	var mode: int = mode_for(kind(item))
	if mode == Mode.NONE:
		return
	var rise := item.global_position.y - player.origin.y
	var weight := smoothstep(height * 0.56, height * 0.74, rise) if mode == Mode.SWING else smoothstep(height * 0.66, height * 0.86, rise)
	var forward := -item.global_basis.z.normalized()
	var pitch := asin(clampf(forward.y, -0.95, 0.95))
	model.pose_aim(pitch * (0.5 if mode == Mode.SWING else 1.0), weight)
	if mode == Mode.AIM:
		var local_forward: Vector3 = player.basis.inverse() * forward
		var turn: float = atan2(-local_forward.x, -local_forward.z)
		# A long gun is shouldered side-on: the chest turns right so the left arm reaches
		# along the fore-end, as a rifleman stands.
		var bladed: float = 0.0 if firearm(kind(item)).get("pistol", false) else LONG_GUN_STANCE
		model.twist_upper_body(clampf(turn - bladed, -0.65 - bladed, 0.65) * weight)

## How the hands hold a blade, a gun or binoculars, as HandHolds for PlayerModel.pose_grip.
## Every hold is a fist around part of the item: `thumb` runs through the fist toward the
## index finger and thumb, `back` toward the back of the hand. The fingers then close on the
## model's real shape.
static func contacts(item: RigidBody3D, holder: Basis, rendered_pose: Variant = null) -> Dictionary:
	var item_kind: String = kind(item)
	var half := ExpeditionGrip.dimensions(item) * 0.5
	var pose: Transform3D = rendered_pose if rendered_pose is Transform3D else item.global_transform
	var shape: GripField = GripField.of(item.get_node_or_null("Visual") as Node3D, item_kind)
	var result: Dictionary = {}
	match mode_for(item_kind):
		Mode.SWING:
			# A hammer grip: the head or blade leaves the fist past the thumb, the back of the
			# hand faces outward and the fingers wrap under. A second hand holds further up
			# the handle the same way, toward the head.
			var spec: Dictionary = melee(item_kind)
			var main: Vector3 = Vector3(float(spec.get("shaft_x", 0.0)), 0.0, half.z - float(spec["grip"]))
			var right_back: Vector3 = Vector3(1.0, 0.25, 0.0)
			var left_back: Vector3 = Vector3(-0.5, 0.25, -0.85)
			if int(spec["hands"]) == 2:
				# Both hands meet the shaft from the holder's sides as the head turns.
				var to_handle: Basis = pose.basis.inverse() * holder
				right_back = to_handle * right_back
				left_back = to_handle * left_back
			result[1] = HandHold.around(pose, shape, main, Vector3.FORWARD, right_back).centre()
			if int(spec["hands"]) > 1:
				var spacing: float = _support_spacing(spec, half.z)
				# Short arms slide the support hand down the shaft until it reaches, at most to a
				# fist's width from the main hand.
				var slide: float = minf(spacing, 0.20)
				var support: HandHold = HandHold.around(pose, shape, main + Vector3.FORWARD * spacing, Vector3.FORWARD, left_back)
				support.slide_to = main + Vector3.FORWARD * slide
				result[-1] = support.centre()
		Mode.AIM:
			if firearm(item_kind).get("pistol", false):
				# The firing hand high on the raked grip, thumb up and forward. The support hand
				# cups it from below and the left: its palm under the butt and the firing hand's
				# fingers, which stop it, its thumb forward along the frame below the gun.
				var grip: Vector3 = Vector3(0.0, -half.y * 0.45, half.z - 0.06)
				for side: int in [1, -1]:
					var hand := HandHold.around(pose, shape, grip, Vector3(0.0, 0.92, -0.38), Vector3.RIGHT) if side > 0 else HandHold.around(pose, shape, grip + Vector3.DOWN * half.y * 0.4, Vector3(0.0, 0.3, -0.95), Vector3(-0.6, -0.8, 0.0))
					hand.seat = 0.86
					result[side] = hand
			else:
				# The firing hand round the grip behind the trigger. The support hand cradles the
				# fore-end from below: back of the hand down, fingers up the right side, thumb
				# along the left toward the muzzle.
				var hold := half.z - minf(0.25, half.z * 0.45)
				var fore_end := half.z - minf(0.62, half.z * 1.1)
				result[1] = HandHold.around(pose, shape, Vector3(0.0, -half.y * 0.32, hold), Vector3(0.0, 0.85, -0.53), Vector3.RIGHT)
				var support: HandHold = HandHold.around(pose, shape, Vector3(0.0, -half.y * 0.2, fore_end), Vector3.FORWARD, Vector3(-0.35, -0.94, 0.0))
				support.slide_to = Vector3(0.0, -half.y * 0.2, maxf(fore_end, hold - 0.10))
				result[-1] = support
		Mode.LOOK:
			# Each fist wraps its barrel from the outside: the forearm comes up from below, the
			# back of the hand faces out, the fingers close over the top and the thumb runs
			# under the barrel toward the eyepiece.
			for side: int in [1, -1]:
				var barrel: Vector3 = Vector3(side * (half.x - half.y), 0.0, half.z * 0.1)
				var hold: HandHold = HandHold.around(pose, shape, barrel, Vector3.BACK, Vector3(side, -0.2, 0.0))
				hold.closure = 0.85
				result[side] = hold
	return result

## The direction a raised gun or binoculars may not be pulled in to fit short arms: back
## toward the face. Zero for a blade, which is free to come closer.
static func face_side(item: RigidBody3D, pose: Transform3D) -> Vector3:
	return pose.basis.z.normalized() if mode_for(kind(item)) in [Mode.AIM, Mode.LOOK] else Vector3.ZERO

## Points along a melee weapon that are swept for hits: the tip and the middle of the blade.
static func strike_points(item: RigidBody3D) -> Array:
	var half := ExpeditionGrip.dimensions(item).z * 0.5
	return [Vector3(0.0, 0.0, -half), Vector3(0.0, 0.0, -half * 0.45)]
