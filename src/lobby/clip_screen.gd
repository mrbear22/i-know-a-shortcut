class_name ClipScreen extends Node3D
## Camp TV on a wooden stand that loops the latest expedition recordings (newest first),
## with their sound; each level run plays as one video stitched from all its segments.
## Sound-only microphone recordings show a title card instead of pictures. The origin is on the
## ground under the stand; the screen faces +Z. In the walkable camp the sound comes from the TV
## itself (`positional`); the menu diorama shows pictures only and stays silent.

const Clips := preload("res://src/route/expedition_camera.gd")
const SCREEN_SIZE: Vector2 = Vector2(2.06, 1.15)

var positional: bool = false
var _screen: StandardMaterial3D
var _screen_texture: ImageTexture
var _caption: Label3D
var _speaker: Node
var _frames: Array = []
var _index: int = -1
var _cursor: int = -1
var _time: float = 0.0
var _count: int = 0

func _init(sound_from_screen: bool = false) -> void:
	positional = sound_from_screen

func _ready() -> void:
	MK.part(self, MK.box(Vector3(2.65, 0.14, 0.9)), Color("725336"), Vector3(0.03, 0.69, -0.02))
	for x in [-1.03, 1.09]:
		MK.part(self, MK.box(Vector3(0.20, 0.68, 0.72)), Color("514230"), Vector3(x, 0.30, -0.02))
	MK.part(self, MK.box(Vector3(2.35, 1.43, 0.34)), Color("242823"), Vector3(0.0, 1.48, 0.0))
	var picture: MeshInstance3D = MeshInstance3D.new()
	var quad: QuadMesh = QuadMesh.new()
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
	if positional:
		var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		speaker.position = Vector3(0.0, 1.5, 0.2)
		speaker.unit_size = 4.0
		speaker.max_distance = 30.0
		_speaker = speaker
	else:
		var speaker: AudioStreamPlayer = AudioStreamPlayer.new()
		speaker.volume_db = -3.0
		_speaker = speaker
	_speaker.bus = "SFX"
	add_child(_speaker)
	visibility_changed.connect(_sync_audio)
	next_clip()

func _exit_tree() -> void:
	if _speaker:
		_speaker.stop()

## Rescans the recordings, e.g. after a teammate shared a new one, and starts the newest.
func refresh() -> void:
	_index = -1
	next_clip()

func next_clip() -> void:
	var videos := Clips.videos()
	_count = videos.size()
	_speaker.stop()
	_speaker.stream = null
	if videos.is_empty():
		_frames = []
		_caption.text = "Записів ще немає.\nЛКМ у експедиції — запис камерою."
		return
	_index = (_index + 1) % videos.size()
	var clip := Clips.load_video(videos[_index])
	_frames = clip.get("frames", [])
	_speaker.stream = Clips.audio_stream(clip.get("audio", PackedByteArray()))
	var sound_only: bool = clip.get("sound_only", false)
	_caption.text = "ЗАПИС МІКРОФОНА" if sound_only else ""
	if sound_only or _screen_texture == null:
		_screen.albedo_texture = null
		_screen.albedo_color = Color("263d34")
	else:
		_screen.albedo_texture = _screen_texture
		_screen.albedo_color = Color.WHITE
	_cursor = -1
	_time = 0.0
	_sync_audio()

func clip_label() -> String:
	return "Запис %d з %d" % [_index + 1, _count] if _count > 0 else "Записів немає"

func _sync_audio() -> void:
	# headless servers and tests have no audio output; a stream still playing at exit leaks
	if positional and is_visible_in_tree() and _speaker.stream and DisplayServer.get_name() != "headless":
		if not _speaker.playing:
			_speaker.play()
	else:
		_speaker.stop()

func _process(delta: float) -> void:
	if _frames.is_empty() or not is_visible_in_tree():
		return
	_time += delta
	# pictures follow the sound when there is any, so lips and footsteps stay in sync
	var clock: float = _speaker.get_playback_position() if _speaker.playing else _time
	var frame := int(clock * Clips.FRAME_RATE) % _frames.size()
	if frame == _cursor:
		return
	_cursor = frame
	var image: Image = Image.new()
	if image.load_jpg_from_buffer(_frames[frame]) == OK:
		if _screen_texture == null or Vector2i(_screen_texture.get_size()) != image.get_size():
			_screen_texture = ImageTexture.create_from_image(image)
			_screen.albedo_texture = _screen_texture
			_screen.albedo_color = Color.WHITE
		else:
			_screen_texture.update(image)
