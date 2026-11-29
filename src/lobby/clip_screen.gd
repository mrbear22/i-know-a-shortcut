class_name ClipScreen extends Node3D
## Camp TV on a wooden stand that loops the latest expedition recordings (newest first).
## The origin is on the ground under the stand; the screen faces +Z.

const Clips := preload("res://src/route/expedition_camera.gd")
const SCREEN_SIZE := Vector2(2.06, 1.15)

var _screen: StandardMaterial3D
var _screen_texture: ImageTexture
var _caption: Label3D
var _frames: Array = []
var _index := -1
var _cursor := -1
var _time := 0.0
var _count := 0

func _ready() -> void:
	MK.part(self, MK.box(Vector3(2.65, 0.14, 0.9)), Color("725336"), Vector3(0.03, 0.69, -0.02))
	for x in [-1.03, 1.09]:
		MK.part(self, MK.box(Vector3(0.20, 0.68, 0.72)), Color("514230"), Vector3(x, 0.30, -0.02))
	MK.part(self, MK.box(Vector3(2.35, 1.43, 0.34)), Color("242823"), Vector3(0.0, 1.48, 0.0))
	var picture := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SCREEN_SIZE
	picture.mesh = quad
	picture.position = Vector3(0.0, 1.50, 0.18)
	_screen = StandardMaterial3D.new()
	_screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen.albedo_color = Color("263d34")
	picture.material_override = _screen
	add_child(picture)
	_caption = Label3D.new()
	_caption.font_size = 40
	_caption.pixel_size = 0.004
	_caption.outline_size = 10
	_caption.position = Vector3(0.0, 1.5, 0.19)
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.width = (SCREEN_SIZE.x - 0.2) / _caption.pixel_size
	_caption.modulate = Color("e9e2c8")
	add_child(_caption)
	next_clip()

## Rescans the recordings, e.g. after a teammate shared a new one, and starts the newest.
func refresh() -> void:
	_index = -1
	next_clip()

func next_clip() -> void:
	var paths := Clips.latest()
	_count = paths.size()
	if paths.is_empty():
		_frames = []
		_caption.text = "Записів ще немає.\nЛКМ у експедиції — запис камерою."
		return
	_index = (_index + 1) % paths.size()
	_frames = Clips.load_clip(paths[_index])
	_cursor = -1
	_time = 0.0
	_caption.text = ""

func clip_label() -> String:
	return "Запис %d з %d" % [_index + 1, _count] if _count > 0 else "Записів немає"

func _process(delta: float) -> void:
	if _frames.is_empty() or not is_visible_in_tree():
		return
	_time += delta
	var frame := int(_time * Clips.FRAME_RATE) % _frames.size()
	if frame == _cursor:
		return
	_cursor = frame
	var image := Image.new()
	if image.load_jpg_from_buffer(_frames[frame]) == OK:
		if _screen_texture == null or Vector2i(_screen_texture.get_size()) != image.get_size():
			_screen_texture = ImageTexture.create_from_image(image)
			_screen.albedo_texture = _screen_texture
			_screen.albedo_color = Color.WHITE
		else:
			_screen_texture.update(image)
