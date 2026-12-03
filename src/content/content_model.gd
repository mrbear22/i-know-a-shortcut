class_name ContentModel extends RefCounted
## Loads self-contained glTF binary assets from the package directory.

const MAX_BYTES: int = 32 * 1024 * 1024
const GLB_MAGIC: int = 0x46546c67
const JSON_CHUNK: int = 0x4e4f534a

static func read(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < 20 or file.get_length() > MAX_BYTES:
		return {}
	var data: PackedByteArray = file.get_buffer(file.get_length())
	if data.size() < 20 or data.decode_u32(0) != GLB_MAGIC or data.decode_u32(4) != 2 or data.decode_u32(8) != data.size():
		return {}
	var json_length: int = data.decode_u32(12)
	if data.decode_u32(16) != JSON_CHUNK or json_length > data.size() - 20:
		return {}
	var description: Variant = JSON.parse_string(data.slice(20, 20 + json_length).get_string_from_utf8().strip_edges())
	if not description is Dictionary or _has_uri(description):
		return {}
	var document: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	if document.append_from_buffer(data, "", state) != OK:
		return {}
	var model: Node3D = document.generate_scene(state) as Node3D
	if model == null:
		return {}
	if model.find_children("*", "MeshInstance3D", true, false).is_empty():
		model.free()
		return {}
	var scene: PackedScene = PackedScene.new()
	var packed: Error = scene.pack(model)
	model.free()
	if packed != OK:
		return {}
	var hash: HashingContext = HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return {"scene": scene, "digest": hash.finish().hex_encode()}

static func _has_uri(value: Variant) -> bool:
	if value is Dictionary:
		if value.has("uri"):
			return true
		for nested: Variant in value.values():
			if _has_uri(nested):
				return true
	elif value is Array:
		for nested: Variant in value:
			if _has_uri(nested):
				return true
	return false
