extends RefCounted

const DIR := "user://expedition_clips"
const FRAME_RATE := 10.0
const MAX_FRAMES := 150
var frames: Array[PackedByteArray] = []
var elapsed := 0.0
var pending := false

func tick(viewport: Viewport, delta: float) -> void:
	elapsed += delta
	if pending or elapsed < 1.0 / FRAME_RATE or frames.size() >= MAX_FRAMES:
		return
	elapsed = fmod(elapsed, 1.0 / FRAME_RATE)
	pending = true
	await RenderingServer.frame_post_draw
	if not is_instance_valid(viewport) or not pending:
		return
	pending = false
	var image := viewport.get_texture().get_image()
	if image.is_empty():
		return
	image.resize(480,270,Image.INTERPOLATE_BILINEAR)
	frames.append(image.save_jpg_to_buffer(0.69))

func finish() -> Array[PackedByteArray]:
	pending = false
	elapsed = 0.0
	var clip := frames
	frames = []
	if save_clip(clip):
		return clip
	return []

static func save_clip(clip: Array) -> bool:
	if clip.size() < 3 or clip.size() > MAX_FRAMES:
		return false
	var total := 0
	for frame in clip:
		if not frame is PackedByteArray or frame.size() < 4 or frame.size() > 65536:
			return false
		total += frame.size()
		if total > 3 * 1024 * 1024:
			return false
	DirAccess.make_dir_recursive_absolute(DIR)
	var file := FileAccess.open("%s/%d-%d-%d.clip" % [DIR,int(Time.get_unix_time_from_system()),Time.get_ticks_msec(),randi()],FileAccess.WRITE)
	if not file:
		return false
	file.store_var(clip)
	return file.get_error() == OK

static func latest() -> PackedStringArray:
	var clips := PackedStringArray()
	var folder := DirAccess.open(DIR)
	if folder:
		for filename in folder.get_files():
			if filename.ends_with(".clip"):
				clips.append(DIR.path_join(filename))
	clips.sort()
	clips.reverse()
	return clips

static func load_clip(path: String) -> Array:
	var file := FileAccess.open(path,FileAccess.READ)
	if file and file.get_length() <= 18 * 1024 * 1024:
		var frames: Variant = file.get_var(false)
		if frames is Array and frames.size() <= MAX_FRAMES:
			return frames
	return []
