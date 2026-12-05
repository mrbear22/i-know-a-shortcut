class_name CharacterRig extends RefCounted
## Logical bones shared by locomotion, grip IK and ragdoll.
const MAX_MOTION_BYTES: int = 4 * 1024 * 1024
const DEFAULT_BODY_MASS: float = 70.0
const REQUIRED: Array[String] = [
	"hips", "spine", "chest", "head",
	"upper_arm.L", "forearm.L", "hand.L", "thigh.L", "shin.L", "foot.L",
	"upper_arm.R", "forearm.R", "hand.R", "thigh.R", "shin.R", "foot.R",
]
const ROLES: Array[String] = ["walk", "idle", "hit", "slap", "throw"]

static func valid_body(scene: PackedScene, body: Dictionary, rig: Dictionary) -> bool:
	if not scene or not _number(body.get("scale"), 0.1, 10.0) or not _number(body.get("yaw"), -360.0, 360.0) or not _number(body.get("capsule_height"), 0.62, 5.0) or not _number(body.get("mass", DEFAULT_BODY_MASS), 20.0, 250.0) or not body.get("clavicle") is bool:
		return false
	var instance: Node = scene.instantiate()
	var skeletons: Array[Node] = instance.find_children("*", "Skeleton3D", true, false)
	var valid: bool = instance is Node3D and skeletons.size() == 1
	if valid:
		var skeleton: Skeleton3D = skeletons[0] as Skeleton3D
		var names: Dictionary = rig.get("bones", {})
		for role in REQUIRED:
			if skeleton.find_bone(names.get(role, role)) < 0:
				valid = false
				break
		if body["clavicle"]:
			valid = valid and skeleton.find_bone(names.get("shoulder.L", "shoulder.L")) >= 0 and skeleton.find_bone(names.get("shoulder.R", "shoulder.R")) >= 0
		var skinned: bool = false
		for node in instance.find_children("*", "MeshInstance3D", true, false):
			var mesh: MeshInstance3D = node as MeshInstance3D
			if mesh.mesh and mesh.skin and mesh.get_node_or_null(mesh.skeleton) == skeleton:
				skinned = true
				break
		valid = valid and skinned
	instance.free()
	return valid

static func body_mass(definition: Dictionary) -> float:
	return float(definition.get("mass", DEFAULT_BODY_MASS))

static func valid_motion(source: Variant, config: Dictionary) -> bool:
	var clips: Variant = config.get("clips")
	var bones: Variant = config.get("bones", {})
	if not source is Dictionary or not clips is Dictionary or not bones is Dictionary:
		return false
	var mapped: Dictionary = {}
	for role in REQUIRED:
		var name: Variant = bones.get(role, role)
		if not name is String or name.is_empty() or mapped.has(name):
			return false
		mapped[name] = true
	for role in bones:
		if not role is String or not bones[role] is String or bones[role].is_empty():
			return false
		if role not in REQUIRED:
			if mapped.has(bones[role]):
				return false
			mapped[bones[role]] = true
	for role in ROLES:
		var binding: Variant = clips.get(role)
		if not binding is Dictionary or not binding.get("clip") is String or not binding.get("bones") is Array or not binding.get("offset") is Array or binding["offset"].size() != 3:
			return false
		for axis in binding["offset"]:
			if not _number(axis, -10.0, 10.0):
				return false
		var clip: Variant = source.get(binding["clip"])
		if not clip is Dictionary or not _number(clip.get("count"), 2, 7200) or int(clip["count"]) != clip["count"] or not clip.get("tracks") is Dictionary:
			return false
		var tracks: Dictionary = clip["tracks"]
		var count: int = int(clip["count"])
		for bone in binding["bones"]:
			if bone not in REQUIRED or not _valid_track(tracks.get(bone), count * 4):
				return false
		if role == "walk" and (not _valid_track(tracks.get("thigh.L"), count * 4) or not _valid_track(tracks.get("thigh.R"), count * 4)):
			return false
		if tracks.has("offset") and not _valid_track(tracks["offset"], count * 3):
			return false
	return true

static func _valid_track(track: Variant, size: int) -> bool:
	if not track is Array or track.size() != size:
		return false
	for value in track:
		if not _number(value, -1000.0, 1000.0):
			return false
	return true

static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum

