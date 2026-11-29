extends RefCounted

const DIR := "user://expedition_clips"
const FRAME_RATE := 10.0
const MAX_FRAMES := 150
const MAX_SECONDS := 15.0
const AUDIO_RATE := 24000
const MIC_RATE := 16000
const MAX_VIDEO_BYTES := 3 * 1024 * 1024
var frames: Array[PackedByteArray] = []
var elapsed := 0.0
var pending := false
var running := false
var audio_only := false
var started_at := 0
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
