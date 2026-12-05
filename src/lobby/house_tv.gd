class_name HouseTV extends Node3D
## The picture of the house TV. It shows one programme at a time: a content `channel` (an Ogg
## Theora video) or a crew recording of a level run. What plays, from where and whether it is
## paused is shared state owned by the host (`Main.tv_state`); this node only renders it.
## The origin is the centre of the picture, which faces +Z.

const Clips := preload("res://src/route/expedition_camera.gd")
const CHANNEL: String = "channel:"
const RUN: String = "run:"

var screen_size: Vector2 = Vector2(1.76, 0.99)
var _screen: StandardMaterial3D
var _caption: Label3D
var _badge: Label3D
var _speaker: AudioStreamPlayer3D
var _video: VideoStreamPlayer
var _frames: Array = []
var _cursor: int = -1
var _programme: String = ""
## What the screen says when there is no picture to show.
var _message: String = ""
## Playback position (seconds) at `_since` (ticks in msec), and whether the clock runs.
var _position: float = 0.0
var _since: int = 0
var _paused: bool = false

func _init(size: Vector2 = Vector2.ZERO) -> void:
	if size != Vector2.ZERO:
		screen_size = size

func _ready() -> void:
	var picture: MeshInstance3D = MeshInstance3D.new()
	var quad: QuadMesh = QuadMesh.new()
	quad.size = screen_size
	picture.mesh = quad
	_screen = StandardMaterial3D.new()
	_screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen.albedo_color = Color("1d2a25")
	picture.material_override = _screen
	add_child(picture)
	_caption = _label(40, Vector3(0.0, 0.0, 0.01))
	_caption.width = (screen_size.x - 0.2) / _caption.pixel_size
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_badge = _label(26, Vector3(-screen_size.x * 0.5 + 0.06, screen_size.y * 0.5 - 0.06, 0.01))
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_badge.modulate = Color(1, 1, 1, 0.8)
	_speaker = AudioStreamPlayer3D.new()
	_speaker.unit_size = 4.0
	_speaker.max_distance = 26.0
	_speaker.bus = "SFX"
	add_child(_speaker)
	# The video decoder is a Control; it lives in a tiny viewport that is never drawn, and the
	# screen samples its texture.
	var holder: SubViewport = SubViewport.new()
	holder.size = Vector2i(2, 2)
	holder.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(holder)
	_video = VideoStreamPlayer.new()
	_video.loop = true
	_video.volume = 0.0
	holder.add_child(_video)

func _label(size: int, at: Vector3) -> Label3D:
	var label: Label3D = Label3D.new()
	label.font = UIK.display()
	label.font_size = size
	label.pixel_size = 0.004
	label.outline_size = 10
	label.position = at
	label.modulate = Color("e9e2c8")
	add_child(label)
	return label

func _exit_tree() -> void:
	if _speaker:
		_speaker.stop()
	if _video:
		_video.stop()

## Every programme the TV can show, in switching order: content channels, then the crew's
## level-run recordings, newest first. Keys are the same on every peer with the same content.
static func programmes() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var channels: Array = Content.ids("channel")
	channels.sort()
	for id: String in channels:
		out.append(CHANNEL + id)
	for segments: PackedStringArray in Clips.videos():
		var folder: String = segments[0].get_base_dir()
		if folder != Clips.DIR:
			out.append(RUN + folder.get_file())
	return out

## Player-facing name of a programme.
static func title(programme: String) -> String:
	if programme.begins_with(CHANNEL):
		return str(Content.definition("channel", programme.trim_prefix(CHANNEL)).get("name", "Канал"))
	if programme.begins_with(RUN):
		var runs: PackedStringArray = PackedStringArray()
		for key: String in programmes():
			if key.begins_with(RUN):
				runs.append(key)
		var index: int = runs.find(programme)
		return "Запис експедиції %d з %d" % [index + 1, runs.size()] if index >= 0 else "Запис експедиції"
	return "Немає сигналу"

func paused() -> bool:
	return _paused

func programme() -> String:
	return _programme

## Shows the shared state: {programme, position (seconds), paused}. `age` is how long ago the
## state was taken, so the picture continues from where it is now.
func show_state(state: Dictionary, age: float = 0.0) -> void:
	var next: String = str(state.get("programme", ""))
	_paused = bool(state.get("paused", false))
	_position = maxf(float(state.get("position", 0.0)) + (0.0 if _paused else age), 0.0)
	_since = Time.get_ticks_msec()
	if next != _programme or (_frames.is_empty() and _video.stream == null):
		_load(next)
	_seek()

func _clock() -> float:
	return _position + (0.0 if _paused else (Time.get_ticks_msec() - _since) / 1000.0)

func _load(next: String) -> void:
	_programme = next
	_frames = []
	_cursor = -1
	_speaker.stop()
	_speaker.stream = null
	_video.stop()
	_video.stream = null
	_screen.albedo_texture = null
	_screen.albedo_color = Color("1d2a25")
	_message = ""
	# channels carry their own logo in the picture; recordings get a caption
	_badge.text = title(next) if next.begins_with(RUN) else ""
	if next.begins_with(CHANNEL):
		var path: String = str(Content.definition("channel", next.trim_prefix(CHANNEL)).get("video", ""))
		var stream: VideoStream
		if path.begins_with("res://") and ResourceLoader.exists(path, "VideoStream"):
			stream = load(path) as VideoStream
		elif path.begins_with("user://") and FileAccess.file_exists(path):
			var theora: VideoStreamTheora = VideoStreamTheora.new()
			theora.file = path
			stream = theora
		if not stream:
			_message = "Канал недоступний"
			return
		_video.stream = stream
		_video.play()
		_screen.albedo_texture = _video.get_video_texture()
		_screen.albedo_color = Color.WHITE
	elif next.begins_with(RUN):
		var folder: String = Clips.DIR.path_join(next.trim_prefix(RUN))
		var segments: PackedStringArray = PackedStringArray()
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".clip"):
				segments.append(folder.path_join(file))
		segments.sort()
		var clip: Dictionary = Clips.load_video(segments) if not segments.is_empty() else {}
		_frames = clip.get("frames", [])
		if _frames.is_empty():
			_message = "Запис ще не дійшов до вас.\nВін з’явиться, щойно завантажиться."
			return
		_speaker.stream = Clips.audio_stream(clip.get("audio", PackedByteArray()))
	else:
		_message = "Немає сигналу"

## Puts the decoders at the shared clock and applies the pause.
func _seek() -> void:
	var at: float = _clock()
	_caption.text = "ПАУЗА" if _paused and (_video.stream != null or not _frames.is_empty()) else _message
	if _video.stream != null:
		var length: float = _video.get_stream_length()
		if not _video.is_playing():
			_video.play()
		if length > 0.0:
			_video.stream_position = fmod(at, length)
		_video.paused = _paused
		_screen.albedo_texture = _video.get_video_texture()
	elif not _frames.is_empty():
		var length: float = _frames.size() / Clips.FRAME_RATE
		_show_frame(int(fmod(at, length) * Clips.FRAME_RATE))
		if _speaker.stream and DisplayServer.get_name() != "headless" and is_visible_in_tree():
			_speaker.play(fmod(at, length))
			_speaker.stream_paused = _paused

func _process(_delta: float) -> void:
	if _frames.is_empty() or _paused or not is_visible_in_tree():
		return
	var length: float = _frames.size() / Clips.FRAME_RATE
	var at: float = fmod(_clock(), length)
	_show_frame(int(at * Clips.FRAME_RATE))
	# the sound follows the shared clock; a stalled or late stream is put back in step
	if _speaker.playing and absf(_speaker.get_playback_position() - at) > 0.3 and at > 0.3 and at < length - 0.3:
		_speaker.seek(at)

func _show_frame(frame: int) -> void:
	frame = clampi(frame, 0, _frames.size() - 1)
	if frame == _cursor:
		return
	_cursor = frame
	var image: Image = Image.new()
	if image.load_jpg_from_buffer(_frames[frame]) == OK:
		var texture: ImageTexture = _screen.albedo_texture as ImageTexture
		if texture == null or Vector2i(texture.get_size()) != image.get_size():
			_screen.albedo_texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)
		_screen.albedo_color = Color.WHITE
