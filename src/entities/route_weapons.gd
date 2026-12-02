class_name RouteWeapons extends RefCounted
## Melee weapons, firearms and binoculars: held poses, hand contacts and the numbers the
## host uses for hits. Item models face -Z (blade, muzzle or lenses) and +Z is the grip end.

enum Mode { NONE, SWING, AIM, LOOK }

## damage: hit points at a full-speed swing; hands: 1 or 2; grip: metres from the +Z end.
const MELEE := {
	"knife": {"damage": 22.0, "hands": 1, "grip": 0.06},
	"hatchet": {"damage": 28.0, "hands": 1, "grip": 0.06},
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
			if melee_active:
				var eye := Transform3D(_look_basis(look), player.origin + Vector3.UP * height)
				return eye * melee_view_pose(item, swing)
			return melee_pose(player, item, height, SWING_REST)
		Mode.AIM:
			return gun_pose(player, item, height, look, raise)
		Mode.LOOK:
			return binocular_pose(player, item, height, look, raise)
	return ExpeditionGrip.carry_pose(player, item)

static func melee_pose(player: Transform3D, item: RigidBody3D, height: float, swing: Vector2) -> Transform3D:
	var size := ExpeditionGrip.dimensions(item)
	var spec: Dictionary = MELEE.get(kind(item), {"grip": 0.08})
	var shoulder := player * Vector3(0.20, height * 0.80, -0.04)
	var aim := player.basis.orthonormalized() * Basis(Vector3.UP, swing.y) * Basis(Vector3.RIGHT, swing.x)
	# The forearm reaches out from the shoulder; the blade is cocked up from the forearm
	# the way a wrist holds it, so a level arm still shows the edge forward and up.
	var hand := shoulder + aim * Vector3(0.0, -0.16, -0.36)
	var blade := aim * Basis(Vector3.RIGHT, 0.55)
	var grip := Vector3(0.0, 0.0, size.z * 0.5 - float(spec["grip"]))
	return Transform3D(blade, hand - blade * grip)

static func melee_view_pose(item: RigidBody3D, swing: Vector2, kick: float = 0.0) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var spec: Dictionary = MELEE[kind(item)]
	var pivot := Vector3(0.23 if int(spec["hands"]) == 1 else 0.16, -0.24, -0.10)
	var arc := Basis(Vector3.UP, swing.y) * Basis(Vector3.RIGHT, swing.x)
	var grip_position: Vector3 = pivot + arc * Vector3(0.0, -0.07, -0.36 + kick * 0.033)
	var blade: Basis = arc * Basis(Vector3.RIGHT, 0.57 + kick * 0.065)
	var grip := Vector3(0.0, 0.0, size.z * 0.5 - float(spec["grip"]))
	return Transform3D(blade, grip_position - blade * grip)

static func _look_basis(look: Vector2) -> Basis:
	return Basis(Vector3.UP, look.x) * Basis(Vector3.RIGHT, look.y)

static func gun_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var size := ExpeditionGrip.dimensions(item)
	var pistol: bool = FIREARMS.get(kind(item), {}).get("pistol", false)
	var body := player.basis.orthonormalized()
	var low: Transform3D
	if pistol:
		low = Transform3D(body * Basis(Vector3.RIGHT, -0.55), player * Vector3(0.14, height * 0.60, -0.40))
	else:
		# Across the chest, muzzle forward-left and down, clear of the torso.
		low = Transform3D(body * Basis(Vector3.UP, 0.35) * Basis(Vector3.RIGHT, -0.32), player * Vector3(0.02, height * 0.64, -0.52))
	var aim := _look_basis(look)
	var eye := player.origin + Vector3.UP * height
	var sight := Vector3(0.0, size.y * 0.32, size.z * (0.30 if pistol else 0.16))
	# A long gun's butt rests just in front of the face rather than inside the big toy head.
	var target := eye + aim * Vector3(0.0, -0.035, -(0.44 if pistol else 0.40))
	var aimed := Transform3D(aim, target - aim * sight)
	return low.interpolate_with(aimed, smoothstep(0.0, 1.0, raise))

static func binocular_pose(player: Transform3D, item: RigidBody3D, height: float, look: Vector2, raise: float) -> Transform3D:
	var body := player.basis.orthonormalized()
	var low := Transform3D(body * Basis(Vector3.RIGHT, -0.35), player * Vector3(0.0, height * 0.66, -0.30))
	var aim := _look_basis(look)
	var eye := player.origin + Vector3.UP * height
	var raised := Transform3D(aim, eye + aim * Vector3(0.0, -0.012, -0.10 - ExpeditionGrip.dimensions(item).z * 0.5))
	return low.interpolate_with(raised, smoothstep(0.0, 1.0, raise))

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
			if pistol:
				result[1] = [item.to_global(Vector3(0.025, -half.y * 0.55, half.z * 0.55)), basis * Vector3.RIGHT, 0.9]
				result[-1] = [item.to_global(Vector3(-0.03, -half.y * 0.70, half.z * 0.42)), basis * Vector3(-0.6, -0.8, 0.0).normalized(), 0.75]
			else:
				result[1] = [item.to_global(Vector3(0.03, -half.y * 0.40, half.z * 0.42)), basis * Vector3.RIGHT, 0.9]
				result[-1] = [item.to_global(Vector3(-0.02, -half.y * 0.55, -half.z * 0.22)), basis * Vector3(-0.4, -0.9, 0.0).normalized(), 0.8]
		Mode.LOOK:
			result[1] = [item.to_global(Vector3(half.x, 0.0, half.z * 0.2)), basis * Vector3.RIGHT, 0.7]
			result[-1] = [item.to_global(Vector3(-half.x, 0.0, half.z * 0.2)), basis * Vector3.LEFT, 0.7]
	return result

## Points along a melee weapon that are swept for hits: the tip and the middle of the blade.
static func strike_points(item: RigidBody3D) -> Array:
	var half := ExpeditionGrip.dimensions(item).z * 0.5
	return [Vector3(0.0, 0.0, -half), Vector3(0.0, 0.0, -half * 0.45)]
