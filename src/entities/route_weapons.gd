class_name RouteWeapons extends RefCounted
## Melee weapons, firearms and binoculars: held poses, hand contacts and the numbers the
## host uses for hits. Item models face -Z (blade, muzzle or lenses) and +Z is the grip end.

enum Mode { NONE, SWING, AIM, LOOK }

## damage: hit points at a full-speed swing; hands: 1 or 2; grip: metres from the +Z end.
const MELEE := {
	"knife": {"damage": 22.0, "hands": 1, "grip": 0.06},
	"hatchet": {"damage": 28.0, "hands": 2, "grip": 0.06},
	"axe": {"damage": 34.0, "hands": 2, "grip": 0.07},
	"shovel": {"damage": 26.0, "hands": 2, "grip": 0.10},
	"paddle": {"damage": 20.0, "hands": 2, "grip": 0.14},
}
## rounds: magazine size; reload: seconds to refill it.
const FIREARMS := {
	"revolver": {"damage": 55.0, "pellets": 1, "spread": 0.006, "cooldown": 0.55, "range": 90.0, "zoom": 1.35, "pistol": true, "sound": "gunshot", "kick": 0.05, "rounds": 6, "reload": 2.2},
	"flaregun": {"damage": 12.0, "pellets": 1, "spread": 0.012, "cooldown": 2.2, "range": 70.0, "zoom": 1.2, "pistol": true, "flare": true, "sound": "flare", "kick": 0.03, "rounds": 1, "reload": 1.6},
	"shotgun": {"damage": 17.0, "pellets": 8, "spread": 0.05, "cooldown": 0.95, "range": 45.0, "zoom": 1.25, "sound": "shotgun", "kick": 0.09, "rounds": 2, "reload": 2.0},
	"rifle": {"damage": 95.0, "pellets": 1, "spread": 0.0015, "cooldown": 1.3, "range": 220.0, "zoom": 4.5, "scope": true, "sound": "rifle", "kick": 0.07, "rounds": 5, "reload": 2.8},
}
## Only building materials may be turned in the hands with the right mouse button.
const BUILDING := ["plank", "log", "branch", "stone", "crate", "barrel"]
## A melee weapon at rest: raised in front, angled slightly to the right.
const SWING_REST := Vector2(0.05, -0.30)
const SWING_PITCH := Vector2(-0.48, 0.57)
const SWING_YAW := Vector2(-0.72, 0.39)
## Seconds for raising a gun or binoculars to the eyes.
const RAISE_TIME := 0.32

static func kind(item: RigidBody3D) -> String:
	return String(item.get_meta("kind", "")) if item else ""

static func mode_for(item_kind: String) -> int:
	if MELEE.has(item_kind):
		return Mode.SWING
	if FIREARMS.has(item_kind):
		return Mode.AIM
	if item_kind == "binoculars":
		return Mode.LOOK
	return Mode.NONE

static func handled(item: RigidBody3D) -> bool:
	return mode_for(kind(item)) != Mode.NONE

static func can_rotate(item: RigidBody3D, id: String) -> bool:
	return id.begins_with("jeep/") or kind(item) in BUILDING

static func clamp_swing(swing: Vector2) -> Vector2:
	return Vector2(clampf(swing.x, SWING_PITCH.x, SWING_PITCH.y), clampf(swing.y, SWING_YAW.x, SWING_YAW.y))

## The raised weapon uses the same camera-local pose on the host and in first person.
static func held_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, swing: Vector2, raise: float, melee_active: bool = false) -> Transform3D:
	var item_kind := kind(item)
	match mode_for(item_kind):
		Mode.SWING:
			var eye := Transform3D(_look_basis(look), player.origin + Vector3.UP * height)
			if melee_active:
				return eye * melee_view_pose(item, swing, 0.0, raise)
			var low: Transform3D = melee_carry_pose(player, item, height)
			return low.interpolate_with(eye * melee_view_pose(item, swing), smoothstep(0.0, 1.0, raise))
		Mode.AIM:
			return gun_pose(player, item, height, look, raise)
		Mode.LOOK:
			return binocular_pose(player, item, height, look, raise)
	return ExpeditionGrip.carry_pose(player, item)

## Carry the blade low beside the belly, edge down and tip forward.
static func melee_carry_pose(player: Transform3D, item: RigidBody3D, height: float) -> Transform3D:
	var size := ExpeditionGrip.dimensions(item)
	var spec: Dictionary = MELEE.get(kind(item), {"grip": 0.08})
	var grip := Vector3(0.0, 0.0, size.z * 0.5 - float(spec["grip"]))
	var body := player.basis.orthonormalized()
	var low_blade := body * Basis(Vector3.UP, -0.10) * Basis(Vector3.RIGHT, -0.62)
	var low_hand := player * Vector3(0.30, height * 0.50, -0.42)
	return Transform3D(low_blade, low_hand - low_blade * grip)

## Raised guns and binoculars turn with the head about the neck, which sits this far
## below the eye point, so they stay on the face when aiming up or down.
const NECK_DROP := 0.29

static func neck_pivot(player: Transform3D, height: float) -> Vector3:
	return player.origin + Vector3.UP * (height - NECK_DROP)

static func melee_view_pose(item: RigidBody3D, swing: Vector2, kick: float = 0.0, raise: float = 1.0) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var spec: Dictionary = MELEE[kind(item)]
	var pivot := Vector3(0.23 if int(spec["hands"]) == 1 else 0.16, -0.24, -0.10)
	var arc := Basis(Vector3.UP, swing.y) * Basis(Vector3.RIGHT, swing.x)
	var grip_position: Vector3 = pivot + arc * Vector3(0.0, -0.07, -0.36 + kick * 0.033)
	var blade: Basis = arc * Basis(Vector3.RIGHT, 0.57 + kick * 0.065)
	var grip := Vector3(0.0, 0.0, size.z * 0.5 - float(spec["grip"]))
	var raised := Transform3D(blade, grip_position - blade * grip)
	if raise >= 1.0:
		return raised
	var low: Transform3D = melee_carry_pose(Transform3D(Basis.IDENTITY, Vector3.DOWN * 1.45), item, 1.45)
	return low.interpolate_with(raised, smoothstep(0.0, 1.0, raise))

static func _look_basis(look: Vector2) -> Basis:
	return Basis(Vector3.UP, look.x) * Basis(Vector3.RIGHT, look.y)

## Guns are placed by their rear end (butt or grip heel, +Z in item space) so nothing
## behind the hands can sink into the round toy belly or the big head.
static func gun_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var size := ExpeditionGrip.dimensions(item)
	var pistol: bool = FIREARMS.get(kind(item), {}).get("pistol", false)
	var rear := Vector3(0.0, 0.0, size.z * 0.5)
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
	var low := Transform3D(low_basis, low_rear - low_basis * rear)
	var aim := _look_basis(look)
	# Raised: the butt rests on the right cheek below the eyes (the toy face is 0.30-0.40 m
	# in front of the eye point and the eyes about 0.08 m under it); a pistol is held out
	# past the face.
	var aim_rear := neck_pivot(player, height) + aim * ((Vector3(0.02, -0.17, -0.50) if pistol else Vector3(0.09, -0.21, -0.38)) + Vector3.UP * NECK_DROP)
	var aimed := Transform3D(aim, aim_rear - aim * rear)
	return low.interpolate_with(aimed, smoothstep(0.0, 1.0, raise))

static func binocular_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var body := player.basis.orthonormalized()
	# Low in front of the belly, then up to the eyes, which sit about 0.08 m below the eye
	# point and up to 0.40 m in front of it on the big toy head.
	var low := Transform3D(body * Basis(Vector3.RIGHT, -0.35), player * Vector3(0.0, height * 0.64, -0.56))
	var aim := _look_basis(look)
	var raised := Transform3D(aim, neck_pivot(player, height) + aim * Vector3(0.0, NECK_DROP - 0.085, -0.43 - ExpeditionGrip.dimensions(item).z * 0.5))
	return low.interpolate_with(raised, smoothstep(0.0, 1.0, raise))

## Let the body follow a raised weapon: read the aim from where the item points, so
## every client can do it from the replicated item alone. Melee follows at half strength.
static func pose_body(model: PlayerModel, player: Transform3D, item: RigidBody3D, height: float) -> void:
	var mode := mode_for(kind(item))
	if mode == Mode.NONE:
		return
	var rise := item.global_position.y - player.origin.y
	var weight := smoothstep(height * 0.56, height * 0.74, rise) if mode == Mode.SWING else smoothstep(height * 0.66, height * 0.86, rise)
	var forward := -item.global_basis.z.normalized()
	var pitch := asin(clampf(forward.y, -0.95, 0.95))
	model.pose_aim(pitch * (0.5 if mode == Mode.SWING else 1.0), weight)

## Palm contacts in world space, in the format PlayerModel.pose_grip expects.
static func contacts(item: RigidBody3D) -> Dictionary:
	var item_kind := kind(item)
	var half := ExpeditionGrip.dimensions(item) * 0.5
	var basis := item.global_basis
	var result := {}
	match mode_for(item_kind):
		Mode.SWING:
			var spec: Dictionary = MELEE[item_kind]
			var radius := minf(half.x, half.y) * 0.35 + 0.015
			var main := Vector3(0.0, 0.0, half.z - float(spec["grip"]))
			result[1] = [item.to_global(main + Vector3.RIGHT * radius), basis * Vector3.RIGHT, 0.95]
			if int(spec["hands"]) > 1:
				var support := main - Vector3(0.0, 0.0, 0.17)
				result[-1] = [item.to_global(support - Vector3.RIGHT * radius), basis * Vector3.LEFT, 0.95]
		Mode.AIM:
			var pistol: bool = FIREARMS[item_kind].get("pistol", false)
			# Grips are measured in metres from the rear end, so they stay on the handle
			# and the fore-end whatever the gun's length.
			if pistol:
				result[1] = [item.to_global(Vector3(0.02, -half.y * 0.42, half.z - 0.07)), basis * Vector3.RIGHT, 0.92]
				result[-1] = [item.to_global(Vector3(-0.025, -half.y * 0.70, half.z - 0.05)), basis * Vector3(-0.6, -0.8, 0.0).normalized(), 0.82]
			else:
				result[1] = [item.to_global(Vector3(0.025, -half.y * 0.30, half.z - minf(0.25, half.z * 0.45))), basis * Vector3.RIGHT, 0.92]
				result[-1] = [item.to_global(Vector3(-0.02, -half.y * 0.45, half.z - minf(0.55, half.z * 1.05))), basis * Vector3(-0.4, -0.9, 0.0).normalized(), 0.86]
		Mode.LOOK:
			result[1] = [item.to_global(Vector3(half.x, 0.0, half.z * 0.2)), basis * Vector3.RIGHT, 0.7]
			result[-1] = [item.to_global(Vector3(-half.x, 0.0, half.z * 0.2)), basis * Vector3.LEFT, 0.7]
	return result

## Points along a melee weapon that are swept for hits: the tip and the middle of the blade.
static func strike_points(item: RigidBody3D) -> Array:
	var half := ExpeditionGrip.dimensions(item).z * 0.5
	return [Vector3(0.0, 0.0, -half), Vector3(0.0, 0.0, -half * 0.45)]
