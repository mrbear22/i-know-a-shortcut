extends RefCounted
## Structural contract used by the authored prototype worlds.

const REQUIRED_NODES: Dictionary[String, StringName] = {
	"Start": &"Marker3D",
	"Recovery": &"Marker3D",
	"Rest": &"Marker3D",
	"Finish/Volume": &"CollisionShape3D",
	"WetGround": &"Node3D",
	"Jungle": &"Node3D",
	"CourseModules": &"Node3D",
	"Supplies": &"Node3D",
	"Equipment": &"Node3D",
}

static func validate(scene: PackedScene, reference_exists: Callable) -> String:
	if scene == null:
		return "Could not load level scene"
	var state: SceneState = scene.get_state()
	if state.get_node_count() == 0 or not ClassDB.is_parent_class(_node_type(state, 0), &"Node3D"):
		return "Level scene root must be a Node3D"
	var missing: Dictionary[String, StringName] = REQUIRED_NODES.duplicate()
	for index: int in state.get_node_count():
		var path: String = String(state.get_node_path(index)).trim_prefix("./")
		var parts: PackedStringArray = path.split("/")
		var type: StringName = _node_type(state, index)
		if missing.has(path):
			if not ClassDB.is_parent_class(type, missing[path]):
				return "%s must be a %s" % [path, missing[path]]
			missing.erase(path)
		var error: String = _node_error(state, index, parts, type, reference_exists)
		if not error.is_empty():
			return "%s: %s" % [path, error]
	if not missing.is_empty():
		return "Level scene is missing required nodes: " + ", ".join(missing.keys())
	return ""

static func _node_type(state: SceneState, index: int) -> StringName:
	var type: StringName = state.get_node_type(index)
	if not type.is_empty():
		return type
	var instance: PackedScene = state.get_node_instance(index)
	if instance:
		var instance_state: SceneState = instance.get_state()
		if instance_state.get_node_count() > 0:
			return instance_state.get_node_type(0)
	return &""

static func _node_error(state: SceneState, index: int, path: PackedStringArray, type: StringName, reference_exists: Callable) -> String:
	var depth: int = path.size()
	match path[0]:
		"Finish":
			if depth == 2 and path[1] == "Volume":
				var finish: Variant = _properties(state, index).get("shape")
				if not finish is BoxShape3D or not _positive_size(finish.size):
					return "expected a box with finite positive dimensions"
		"WetGround":
			if depth == 2:
				if not ClassDB.is_parent_class(type, &"Marker3D"):
					return "expected a water marker"
				return _water_error(_properties(state, index))
		"Supplies":
			if depth in [2, 3] and not ClassDB.is_parent_class(type, &"Node3D"):
				return "expected a 3D supply site or layout"
			if depth == 4:
				if not ClassDB.is_parent_class(type, &"Marker3D"):
					return "expected a loose prop marker"
				return _supply_error(_properties(state, index), reference_exists)
		"Equipment":
			if depth == 3 and not ClassDB.is_parent_class(type, &"Marker3D"):
				return "expected an equipment slot marker"
		"CourseModules":
			if depth in [2, 3, 4] and not ClassDB.is_parent_class(type, &"Node3D"):
				return "expected a 3D module or placement"
			if depth == 4:
				return _dressing_error(_properties(state, index))
		"Jungle":
			if depth == 2:
				if not ClassDB.is_parent_class(type, &"Node3D"):
					return "expected a 3D dressing placement"
				return _dressing_error(_properties(state, index))
		"Checkpoints":
			if depth == 1 and not ClassDB.is_parent_class(type, &"Node3D"):
				return "expected a 3D checkpoint container"
			if depth == 2:
				if not ClassDB.is_parent_class(type, &"Marker3D"):
					return "expected a checkpoint marker"
				return _nonnegative_fields(_properties(state, index), ["radius"])
			if depth == 3:
				var fields: Dictionary = _properties(state, index)
				if fields.has("metadata/item") and (not ClassDB.is_parent_class(type, &"Marker3D") or not _known(fields["metadata/item"], "item", reference_exists)):
					return "expected a marker with a registered checkpoint item"
		"Campfires":
			if depth == 1 and not ClassDB.is_parent_class(type, &"Node3D"):
				return "expected a 3D campfire container"
			if depth == 2 and ClassDB.is_parent_class(type, &"Marker3D"):
				return _nonnegative_fields(_properties(state, index), ["radius", "heal_per_second", "revive_distance", "revive_health"])
		"VehicleSpawn":
			if depth == 1:
				if not ClassDB.is_parent_class(type, &"Marker3D"):
					return "expected a vehicle spawn marker"
				var fields: Dictionary = _properties(state, index)
				var item: Variant = fields.get("metadata/vehicle_item", "")
				if item != "" and not _known(item, "item", reference_exists):
					return "expected a registered vehicle item"
				var level: Variant = fields.get("metadata/vehicle_level", 1)
				if not _number(level) or level < 1 or level != floorf(level):
					return "vehicle_level must be a positive campaign stage"
	return ""

static func _properties(state: SceneState, index: int) -> Dictionary:
	var fields: Dictionary = {}
	for property: int in state.get_node_property_count(index):
		fields[String(state.get_node_property_name(index, property))] = state.get_node_property_value(index, property)
	return fields

static func _water_error(fields: Dictionary) -> String:
	var extent: Variant = fields.get("metadata/half_extents", fields.get("metadata/radii"))
	if not extent is Vector2 or not extent.is_finite() or extent.x <= 0.0 or extent.y <= 0.0:
		return "half_extents or radii must have finite positive axes"
	if not fields.has("metadata/footing"):
		return "missing footing"
	return _nonnegative_fields(fields, ["footing", "wading_depth", "viscous_depth", "breath_seconds", "mud_depth"])

static func _supply_error(fields: Dictionary, reference_exists: Callable) -> String:
	var kind: Variant = fields.get("metadata/kind")
	if not _known(kind, "loose_prop", reference_exists):
		return "unknown loose prop kind: " + str(kind)
	if not _positive_size(fields.get("metadata/dimensions")):
		return "dimensions must be a finite positive Vector3"
	var mass: Variant = fields.get("metadata/mass")
	if not _number(mass) or mass <= 0.0:
		return "mass must be finite and positive"
	if not fields.get("metadata/material") is PhysicsMaterial:
		return "material must be a PhysicsMaterial"
	if not fields.get("metadata/shape") is Shape3D:
		return "shape must be a Shape3D"
	var rotation: Variant = fields.get("metadata/shape_rotation", Vector3.ZERO)
	if not rotation is Vector3 or not rotation.is_finite():
		return "shape_rotation must be a finite Vector3"
	if not fields.get("metadata/model", "") is String:
		return "model must be a string"
	return _nonnegative_fields(fields, ["mud_bearing", "water_displacement"])

static func _dressing_error(fields: Dictionary) -> String:
	if not fields.get("metadata/model", "") is String:
		return "model must be a string"
	if fields.get("metadata/collision", "") not in ["", "solid", "trunk"]:
		return "collision must be solid or trunk"
	return ""

static func _nonnegative_fields(fields: Dictionary, names: Array[String]) -> String:
	for name: String in names:
		var value: Variant = fields.get("metadata/" + name, 0.0)
		if not _number(value) or value < 0.0:
			return name + " must be finite and nonnegative"
	return ""

static func _known(id: Variant, kind: String, reference_exists: Callable) -> bool:
	return id is String and not id.is_empty() and reference_exists.call(kind, id)

static func _positive_size(value: Variant) -> bool:
	return value is Vector3 and value.is_finite() and value.x > 0.0 and value.y > 0.0 and value.z > 0.0

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
