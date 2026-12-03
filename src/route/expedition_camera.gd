extends RefCounted
## Records camera video and microphone audio in segments. Video segments of one level run
## carry the same `run` id and their start time, are saved in one folder per run and play back
## as a single video stitched in recording order, across every operator of the crew.

const DIR := "user://expedition_clips"
const FRAME_RATE := 10.0
const MAX_FRAMES := 150
const MAX_SECONDS := 15.0
const AUDIO_RATE := 24000
const MIC_RATE := 16000
const MAX_VIDEO_BYTES := 3 * 1024 * 1024
static var RUN_PATTERN: RegEx = RegEx.create_from_string("^[0-9]{1,20}-[0-9]{1,4}$")
var frames: Array[PackedByteArray] = []
var elapsed := 0.0
var pending := false
var running := false
var audio_only := false
var started_at := 0
## Level run id ("<seed>-<level>") that stitches this run's video segments together.
var run: String = ""
var _started_wall: float = 0.0
var _effect: AudioEffectCapture
var _mix := PackedByteArray()
var _mic := PackedFloat32Array()
var _phase := 0.0
var _generation := 0

func begin(sound_only: bool) -> void:
	if running:
		return
	running = true
	audio_only = sound_only
	started_at = Time.get_ticks_usec()
	_started_wall = Time.get_unix_time_from_system()
	_effect = AudioEffectCapture.new()
	_effect.buffer_length = 0.6
	AudioServer.add_bus_effect(0,_effect)
	Voice.recording_input.connect(_receive_mic)

func limit_reached() -> bool:
	return running and (frames.size() >= MAX_FRAMES or (Time.get_ticks_usec()-started_at)*0.000001 >= MAX_SECONDS)

func tick(viewport: Viewport, delta: float) -> void:
	if not running:
		begin(false)
	_drain_audio()
	if audio_only:
		return
	elapsed += delta
	if pending or elapsed < 1.0 / FRAME_RATE or frames.size() >= MAX_FRAMES:
		return
	elapsed = fmod(elapsed, 1.0 / FRAME_RATE)
	pending = true
	var generation := _generation
	await RenderingServer.frame_post_draw
	if not is_instance_valid(viewport) or not pending or generation != _generation:
		return
	pending = false
	var image := viewport.get_texture().get_image()
	if image.is_empty():
		return
	image.resize(480,270,Image.INTERPOLATE_BILINEAR)
	frames.append(image.save_jpg_to_buffer(0.69))

func _receive_mic(samples: PackedFloat32Array, audible: bool) -> void:
	if _mic.size() >= int(MAX_SECONDS*MIC_RATE):
		return
	if audible:
		_mic.append_array(samples)
	else:
		_mic.resize(_mic.size()+samples.size())

func _drain_audio() -> void:
	if not _effect:
		return
	var count := _effect.get_frames_available()
	if count <= 0:
		return
	var source_rate := AudioServer.get_mix_rate()
	var offset := _mix.size()
	var generated := floori((_phase + count*AUDIO_RATE)/source_rate)
	_mix.resize(mini(int(MAX_SECONDS*AUDIO_RATE)*4,offset+generated*4))
	for stereo in _effect.get_buffer(count):
		_phase += AUDIO_RATE
		if _phase < source_rate:
			continue
		_phase -= source_rate
		if offset >= _mix.size():
			break
		_mix.encode_s16(offset,roundi(clampf(stereo.x,-1.0,1.0)*32767.0))
		_mix.encode_s16(offset+2,roundi(clampf(stereo.y,-1.0,1.0)*32767.0))
		offset += 4

func finish() -> Dictionary:
	if not running:
		return {}
	pending = false
	running = false
	_generation += 1
	elapsed = 0.0
	_drain_audio()
	Voice.recording_input.disconnect(_receive_mic)
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0,index) == _effect:
			AudioServer.remove_bus_effect(0,index)
			break
	_effect = null
	var duration := minf(MAX_SECONDS,float(Time.get_ticks_usec()-started_at)*0.000001) if audio_only else frames.size()/FRAME_RATE
	var expected := roundi(duration*AUDIO_RATE)
	if _mix.size() % 4 == 0 and expected > 0:
		_mix.resize(expected*4)
		for sample in expected:
			var voice_index := floori(float(sample)*MIC_RATE/AUDIO_RATE)
			if voice_index >= _mic.size():
				break
			var voice := _mic[voice_index]*0.62
			for channel in [0,2]:
				var offset: int = sample*4+channel
				var combined := float(_mix.decode_s16(offset))/32768.0 + voice
				_mix.encode_s16(offset,roundi(clampf(combined,-1.0,1.0)*32767.0))
	var clip := {"frames":frames,"audio":_mix,"sound_only":audio_only}
	if not audio_only and not run.is_empty():
		clip["run"] = run
		clip["at"] = _started_wall
	frames = []
	_mix = PackedByteArray()
	_mic = PackedFloat32Array()
	_phase = 0.0
	return clip if save_clip(clip) else {}

static func _validated(record: Variant) -> Dictionary:
	var clip: Dictionary
	if record is Array:
		clip = {"frames":record,"audio":PackedByteArray(),"sound_only":false}
	elif record is Dictionary:
		clip = record
	else:
		return {}
	var pictures: Variant = clip.get("frames")
	var audio: Variant = clip.get("audio")
	var sound_only: Variant = clip.get("sound_only",false)
	if not pictures is Array or not audio is PackedByteArray or not sound_only is bool:
		return {}
	if clip.has("run"):
		var at: Variant = clip.get("at")
		if sound_only or not clip["run"] is String or not RUN_PATTERN.search(clip["run"]) or not (at is float or at is int) or not is_finite(float(at)) or float(at) < 0.0:
			return {}
	if audio.size() % 4 != 0 or audio.size() > int(MAX_SECONDS*AUDIO_RATE)*4:
		return {}
	if sound_only:
		return clip if pictures.is_empty() and audio.size() >= AUDIO_RATE else {}
	if pictures.size() < 3 or pictures.size() > MAX_FRAMES:
		return {}
	var total := 0
	for frame in pictures:
		if not frame is PackedByteArray or frame.size() < 4 or frame.size() > 65536:
			return {}
		total += frame.size()
		if total > MAX_VIDEO_BYTES:
			return {}
	return clip

static func save_clip(record: Variant) -> bool:
	var clip := _validated(record)
	if clip.is_empty():
		return false
	var folder: String = DIR.path_join(clip["run"]) if clip.has("run") else DIR
	var stamp: int = int(float(clip["at"]) * 1000.0) if clip.has("run") else int(Time.get_unix_time_from_system()) * 1000
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open("%s/%d-%d-%d.clip" % [folder,stamp,Time.get_ticks_msec(),randi()],FileAccess.WRITE)
	if not file:
		return false
	file.store_var(clip)
	return file.get_error() == OK

## Recorded videos, newest first. Each is the list of its segment files in recording order:
## a level run's folder is one video, a loose file (a microphone recording) is one on its own.
static func videos() -> Array[PackedStringArray]:
	var found: Array = []
	var root := DirAccess.open(DIR)
	if not root:
		return []
	for filename in root.get_files():
		if filename.ends_with(".clip"):
			# loose files are named in seconds; run segments in milliseconds
			found.append([filename.get_slice("-", 0).to_int() * 1000, PackedStringArray([DIR.path_join(filename)])])
	for folder_name in root.get_directories():
		var folder: String = DIR.path_join(folder_name)
		var segments := PackedStringArray()
		for filename in DirAccess.get_files_at(folder):
			if filename.ends_with(".clip"):
				segments.append(folder.path_join(filename))
		if segments.is_empty():
			continue
		segments.sort()
		found.append([segments[-1].get_file().get_slice("-", 0).to_int(), segments])
	found.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	var out: Array[PackedStringArray] = []
	for entry: Array in found:
		out.append(entry[1])
	return out

## Joins a video's segments into one clip. Every video segment's audio lasts exactly as long
## as its frames, so the joined sound stays in step with the joined pictures.
static func load_video(segments: PackedStringArray) -> Dictionary:
	var frames_out: Array = []
	var audio_out := PackedByteArray()
	for path in segments:
		var clip := load_clip(path)
		if clip.is_empty():
			continue
		if clip.get("sound_only", false):
			return clip if segments.size() == 1 else {}
		frames_out.append_array(clip["frames"])
		var audio: PackedByteArray = clip["audio"]
		audio.resize(roundi(clip["frames"].size() / FRAME_RATE * AUDIO_RATE) * 4)
		audio_out.append_array(audio)
	if frames_out.is_empty():
		return {}
	return {"frames": frames_out, "audio": audio_out, "sound_only": false}

static func load_clip(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if file and file.get_length() <= 5 * 1024 * 1024:
		return _validated(file.get_var(false))
	return {}

static func audio_stream(data: PackedByteArray) -> AudioStreamWAV:
	if data.is_empty():
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = AUDIO_RATE
	stream.stereo = true
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = int(data.size()/4.0)
	return stream
