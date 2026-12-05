extends RefCounted
## Records camera video and microphone audio in segments. Video segments of one level run
## carry the same `run` id and their start time, and play back
## as a single video stitched in recording order, across every operator of the crew.

const DIR: String = "user://expedition_clips"
const SEGMENTS := DIR + "/segments"
const FRAME_RATE: float = 10.0
const MAX_FRAMES: int = 150
const MAX_SECONDS: float = 15.0
const AUDIO_RATE: int = 24000
const MIC_RATE: int = 16000
const MAX_VIDEO_BYTES := 3 * 1024 * 1024
## Twenty-six stills plus RPC metadata fit in Steam's 512 KiB message limit.
const MAX_STILL_BYTES: int = 16 * 1024
enum StoreResult { INVALID, FAILED, ALREADY_STORED, STORED }
static var RUN_PATTERN: RegEx = RegEx.create_from_string("^[0-9]{1,20}-[0-9]{1,4}(-[a-f0-9]{32})?$")
static var AUTHOR_PATTERN: RegEx = RegEx.create_from_string("^(steam-[0-9]{1,20}|local-[a-f0-9]{32})$")
static var EPISODE_PATTERN: RegEx = RegEx.create_from_string("^[a-f0-9]{32}$")
var frames: Array[PackedByteArray] = []
var elapsed: float = 0.0
var pending: bool = false
var running: bool = false
var audio_only: bool = false
var started_at: int = 0
## Level run ID that stitches this run's video segments together.
var run: String = ""
var _author: String = ""
var _episode: String = ""
var _sequence: int = 0
var _episode_wall: float = 0.0
var _episode_ticks: int = 0
var _started_wall: float = 0.0
var _effect: AudioEffectCapture
var _mix: PackedByteArray = PackedByteArray()
var _mic: PackedFloat32Array = PackedFloat32Array()
var _phase: float = 0.0
var _generation: int = 0

func begin(sound_only: bool) -> void:
	if running:
		return
	running = true
	audio_only = sound_only
	started_at = Time.get_ticks_usec()
	if _episode.is_empty():
		_author = Net.clip_author(Net.my_id())
		_episode = Crypto.new().generate_random_bytes(16).hex_encode()
		_sequence = 0
		_episode_wall = Time.get_unix_time_from_system()
		_episode_ticks = started_at
	_started_wall = _episode_wall + float(started_at - _episode_ticks) * 0.000001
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
	var generated: int = floori((_phase + count*AUDIO_RATE)/source_rate)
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

func finish(continues: bool = false) -> Dictionary:
	if not continues and not running:
		_episode = ""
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
	var expected: int = roundi(duration*AUDIO_RATE)
	if _mix.size() % 4 == 0 and expected > 0:
		_mix.resize(expected*4)
		for sample in expected:
			var voice_index: int = floori(float(sample)*MIC_RATE/AUDIO_RATE)
			if voice_index >= _mic.size():
				break
			var voice := _mic[voice_index]*0.62
			for channel in [0,2]:
				var offset: int = sample*4+channel
				var combined := float(_mix.decode_s16(offset))/32768.0 + voice
				_mix.encode_s16(offset,roundi(clampf(combined,-1.0,1.0)*32767.0))
	var clip: Dictionary = {
		"frames": frames, "audio": _mix, "sound_only": audio_only, "at": _started_wall,
		"author": _author, "episode": _episode, "sequence": _sequence,
	}
	if not audio_only and not run.is_empty():
		clip["run"] = run
	_sequence += 1
	if not continues:
		_episode = ""
	frames = []
	_mix = PackedByteArray()
	_mic = PackedFloat32Array()
	_phase = 0.0
	return clip

static func segment_key(clip: Dictionary) -> String:
	var author: Variant = clip.get("author")
	var episode: Variant = clip.get("episode")
	var sequence: Variant = clip.get("sequence")
	if not author is String or author.length() > 38 or not AUTHOR_PATTERN.search(author):
		return ""
	if not episode is String or episode.length() != 32 or not EPISODE_PATTERN.search(episode):
		return ""
	if not sequence is int or sequence < 0 or sequence > 2147483647:
		return ""
	return ("%s/%s/%d" % [author, episode, sequence]).sha256_text()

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
		var run_id: Variant = clip["run"]
		if sound_only or not run_id is String or run_id.length() > 58 or not RUN_PATTERN.search(run_id):
			return {}
	if clip.has("run") or clip.has("author") or clip.has("episode") or clip.has("sequence"):
		var at: Variant = clip.get("at")
		if not (at is float or at is int) or not is_finite(float(at)) or float(at) < 0.0 or float(at) > 253402300799.0:
			return {}
	if (clip.has("author") or clip.has("episode") or clip.has("sequence")) and segment_key(clip).is_empty():
		return {}
	if audio.size() % 4 != 0 or audio.size() > int(MAX_SECONDS*AUDIO_RATE)*4:
		return {}
	if sound_only:
		return clip if pictures.is_empty() and audio.size() >= AUDIO_RATE else {}
	if pictures.size() < 3 or pictures.size() > MAX_FRAMES:
		return {}
	var total: int = 0
	for frame in pictures:
		if not frame is PackedByteArray or frame.size() < 4 or frame.size() > 65536:
			return {}
		total += frame.size()
		if total > MAX_VIDEO_BYTES:
			return {}
	return clip

static func segment_path(key: String) -> String:
	return SEGMENTS.path_join(key + ".clip")

static func save_clip(record: Dictionary) -> StoreResult:
	var key: String = segment_key(record)
	var clip: Dictionary = _validated(record)
	if key.is_empty() or clip.is_empty():
		return StoreResult.INVALID
	var target: String = segment_path(key)
	if FileAccess.file_exists(target):
		return StoreResult.ALREADY_STORED
	if DirAccess.make_dir_recursive_absolute(SEGMENTS) != OK:
		return StoreResult.FAILED
	var temporary: String = target + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if not file:
		return StoreResult.FAILED
	# A short header lets the library sort the clips without decoding the media.
	file.store_64(int(float(clip["at"]) * 1000.0))
	file.store_pascal_string(clip.get("run", ""))
	file.store_var({
		"author": clip["author"], "episode": clip["episode"], "sequence": clip["sequence"],
		"at": clip["at"], "frames": clip["frames"], "audio": clip["audio"], "sound_only": clip["sound_only"],
	})
	file.flush()
	var error: Error = file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(temporary, target)
	if error != OK:
		DirAccess.remove_absolute(temporary)
		return StoreResult.FAILED
	return StoreResult.STORED

## Recorded videos, newest first. Each is the list of its segment files in recording order:
## a level run is one video, and a microphone recording is one on its own.
static func videos() -> Array[PackedStringArray]:
	var found: Array[Array] = []
	var runs: Dictionary[String, Array] = {}
	var root: DirAccess = DirAccess.open(DIR)
	if not root:
		return []
	for filename: String in root.get_files():
		if filename.ends_with(".clip"):
			var stamp: int = filename.get_slice("-", 0).to_int()
			if stamp < 100000000000:
				stamp *= 1000
			found.append([stamp, PackedStringArray([DIR.path_join(filename)])])
	for folder_name: String in root.get_directories():
		if not RUN_PATTERN.search(folder_name):
			continue
		var folder: String = DIR.path_join(folder_name)
		var entries: Array[Array] = []
		for filename: String in DirAccess.get_files_at(folder):
			if filename.ends_with(".clip"):
				entries.append([filename.get_slice("-", 0).to_int(), folder.path_join(filename)])
		runs[folder_name] = entries
	for filename: String in DirAccess.get_files_at(SEGMENTS):
		if not filename.ends_with(".clip"):
			continue
		var path: String = SEGMENTS.path_join(filename)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if not file or file.get_length() < 12:
			continue
		var stamp: int = file.get_64()
		var run_id: String = _read_run(file)
		if run_id.is_empty():
			found.append([stamp, PackedStringArray([path])])
		else:
			if not runs.has(run_id):
				runs[run_id] = []
			runs[run_id].append([stamp, path])
	for entries: Array in runs.values():
		if entries.is_empty():
			continue
		entries.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1] if a[0] == b[0] else a[0] < b[0])
		var segments: PackedStringArray = PackedStringArray()
		for entry: Array in entries:
			segments.append(entry[1])
		found.append([entries[-1][0], segments])
	found.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	var out: Array[PackedStringArray] = []
	for entry: Array in found:
		out.append(entry[1])
	return out

## Joins a video's segments into one clip. Every video segment's audio lasts exactly as long
## as its frames, so the joined sound stays in step with the joined pictures.
static func load_video(segments: PackedStringArray) -> Dictionary:
	var frames_out: Array = []
	var audio_out: PackedByteArray = PackedByteArray()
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
	var file: FileAccess = FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length() > 5 * 1024 * 1024:
		return {}
	var run_id: String = ""
	if path.get_base_dir() == SEGMENTS:
		file.get_64()
		run_id = _read_run(file)
	var record: Variant = file.get_var(false)
	if not run_id.is_empty() and record is Dictionary:
		record["run"] = run_id
	return _validated(record)

static func _read_run(file: FileAccess) -> String:
	var size: int = file.get_32()
	if size > 58 or file.get_position() + size > file.get_length():
		return ""
	return file.get_buffer(size).get_string_from_utf8()

static func random_stills(limit: int) -> Array[PackedByteArray]:
	var candidates: Array[PackedByteArray] = []
	var runs: int = 0
	for segments: PackedStringArray in videos():
		var run_id: String = str(load_clip(segments[0]).get("run", ""))
		if not RUN_PATTERN.search(run_id) or run_id.get_slice("-", 1).to_int() == 0:
			continue
		var recent: PackedStringArray = segments.slice(maxi(segments.size() - 2, 0))
		for path: String in recent:
			var frames_out: Array = load_clip(path).get("frames", [])
			frames_out.shuffle()
			for index: int in mini(frames_out.size(), limit):
				var frame: PackedByteArray = frames_out[index]
				if not candidates.has(frame):
					candidates.append(frame)
		runs += 1
		if runs >= 6:
			break
	candidates.shuffle()
	var stills: Array[PackedByteArray] = []
	for frame: PackedByteArray in candidates:
		if stills.size() >= limit:
			break
		var image: Image = Image.new()
		if image.load_jpg_from_buffer(frame) != OK or image.is_empty():
			continue
		image.resize(320, 180, Image.INTERPOLATE_BILINEAR)
		var still: PackedByteArray = image.save_jpg_to_buffer(0.72)
		if not still.is_empty() and still.size() <= MAX_STILL_BYTES and not stills.has(still):
			stills.append(still)
	return stills

static func audio_stream(data: PackedByteArray) -> AudioStreamWAV:
	if data.is_empty():
		return null
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = AUDIO_RATE
	stream.stereo = true
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = int(data.size()/4.0)
	return stream
