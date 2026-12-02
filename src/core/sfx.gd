extends Node
## Procedurally synthesised sound bank (no audio assets needed for v1) + recorded narrator lines.

const RATE := 22050
const ROUTE_SAMPLES := {
	"door": ["door"], "engine": ["engine"], "heartbeat": ["heartbeat"],
	"metal_hit": ["metal_hit"], "slap": ["slap"], "plank_snap": ["plank_snap"],
	"step_hard": ["step_hard"],
	"step_dirt": ["step_dirt_1", "step_dirt_2", "step_dirt_3", "step_dirt_4", "step_dirt_5"],
	"wood_hit": ["wood_hit_1", "wood_hit_2", "wood_hit_3"],
}
var _route_samples := {}
var bank := {}
var _ambient: AudioStreamPlayer
var _music: AudioStreamPlayer

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	bank["ook"] = _make(0.42, func(t, d): return _tone(t, 0.0, 0.16, 520, 780) + _tone(t, 0.2, 0.18, 560, 860))
	bank["screech"] = _make(0.55, func(t, d): return (sin(TAU * (1400 + 900 * t / d) * t) * 0.6 + rng.randf_range(-0.4, 0.4)) * _env(t, d, 0.02, 0.2))
	bank["hiss"] = _make(1.1, _hiss.bind(rng))
	bank["snap"] = _make(0.22, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 60.0) + sin(TAU * 90 * t) * exp(-t * 18.0)) * 0.9)
	bank["boom"] = _make(1.3, func(t, d): return sin(TAU * (70 - 15 * t) * t) * (0.6 + 0.4 * sin(TAU * 9 * t)) * _env(t, d, 0.15, 0.4))
	bank["stomp"] = _make(0.25, func(t, d): return sin(TAU * 55 * t) * exp(-t * 16.0))
	bank["splash"] = _make(0.7, _splash.bind(rng))
	bank["hit"] = _make(0.35, func(t, d): return sin(TAU * 80 * t) * exp(-t * 25.0) + sin(TAU * (300 + 500 * t) * t) * 0.35 * exp(-t * 8.0))
	bank["pickup"] = _make(0.09, func(t, d): return sin(TAU * 880 * t) * _env(t, d, 0.005, 0.05) * 0.5)
	bank["rec_on"] = _make(0.14, func(t, d): return sin(TAU * 1320 * t) * _env(t, d, 0.005, 0.03) * 0.5)
	bank["rec_off"] = _make(0.24, func(t, d): return sin(TAU * (1100 if t < 0.1 else 700) * t) * _env(t, d, 0.005, 0.03) * 0.5)
	bank["horn"] = _make(1.0, func(t, d): return (fmod(440 * t, 1.0) * 2 - 1 + fmod(554 * t, 1.0) * 2 - 1) * 0.35 * _env(t, d, 0.02, 0.1))
	bank["cash"] = _make(0.6, func(t, d): return (sin(TAU * 1760 * t) * exp(-t * 6) + sin(TAU * 2637 * t) * exp(-max(0.0, t - 0.08) * 6) * float(t > 0.08)) * 0.4)
	bank["whoosh"] = _make(0.3, func(t, d): return rng.randf_range(-1, 1) * sin(PI * t / d) * 0.3)
	bank["tape"] = _make(0.35, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 40) + rng.randf_range(-1, 1) * exp(-abs(t - 0.22) * 60)) * 0.6)
	bank["chirp"] = _make(0.25, func(t, d): return sin(TAU * (2600 + 1200 * sin(TAU * 18 * t)) * t) * _env(t, d, 0.01, 0.08) * 0.3)
	# Gunfire: a supersonic crack, a muzzle blast with a falling thump, a jungle echo tail.
	bank["gunshot"] = _make_shot(rng, 1.3, 150.0, 48.0, 4.6, 0.55, 2.4)
	bank["rifle"] = _make_shot(rng, 1.7, 115.0, 36.0, 3.4, 0.72, 2.8)
	bank["shotgun"] = _make_shot(rng, 1.6, 78.0, 24.0, 3.0, 0.38, 3.0)
	bank["reload"] = _make(0.85, func(t, d): return _click(t, 0.02, rng) * 0.8 + _click(t, 0.38, rng) + _click(t, 0.62, rng) * 1.1)
	bank["dry_fire"] = _make(0.15, func(t, d): return _click(t, 0.0, rng) * 0.9)
	bank["flare"] = _make(0.8, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 30.0) * 0.8 + rng.randf_range(-1, 1) * 0.35 * smoothstep(0.0, 0.12, t) * exp(-t * 3.0)) * 0.8)
	bank["ambient"] = _make_ambient(rng)
	bank["theme"] = _make_theme()

# ---------------------------------------------------------------- synthesis helpers
func _env(t: float, d: float, a: float, r: float) -> float:
	if t < a:
		return t / a
	if t > d - r:
		return max(0.0, (d - t) / r)
	return 1.0

func _tone(t: float, start: float, dur: float, f0: float, f1: float) -> float:
	var lt := t - start
	if lt < 0.0 or lt > dur:
		return 0.0
	var f := lerpf(f0, f1, lt / dur)
	return (sin(TAU * f * lt) + 0.3 * sin(TAU * 2.0 * f * lt)) * sin(PI * lt / dur) * 0.6

func _hiss(t: float, d: float, rng: RandomNumberGenerator) -> float:
	return rng.randf_range(-1, 1) * _env(t, d, 0.08, 0.5) * (0.5 + 0.2 * sin(TAU * 7 * t))

var _lp := 0.0
func _splash(t: float, d: float, rng: RandomNumberGenerator) -> float:
	_lp = lerpf(_lp, rng.randf_range(-1, 1), 0.35)
	return _lp * exp(-t * 5.0) * 1.4

## A metal click with a short ring, starting at `start` seconds.
func _click(t: float, start: float, rng: RandomNumberGenerator) -> float:
	var lt := t - start
	if lt < 0.0 or lt > 0.12:
		return 0.0
	return rng.randf_range(-1, 1) * exp(-lt * 400.0) * 0.9 + sin(TAU * 2350.0 * lt) * exp(-lt * 70.0) * 0.35 + sin(TAU * 3900.0 * lt) * exp(-lt * 110.0) * 0.2

## A gunshot: `thump` Hz body, `blast` decay of the muzzle blast, `tail` decay of the echo,
## `bright` 0..1 how sharp the blast noise is, `drive` soft-clip gain for punch.
func _make_shot(rng: RandomNumberGenerator, dur: float, thump: float, blast: float, tail: float, bright: float, drive: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var dry := PackedFloat32Array()
	dry.resize(n)
	var blast_noise := 0.0
	var tail_noise := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1, 1)
		blast_noise = lerpf(blast_noise, noise, bright)
		tail_noise = lerpf(tail_noise, noise, 0.05)
		phase += TAU * thump * (1.0 + 1.2 * exp(-t * 35.0)) / RATE
		var crack := noise * exp(-t * 1100.0) * 1.8
		var muzzle := blast_noise * exp(-t * blast) * 1.6
		var body := sin(phase) * exp(-t * 13.0) * 1.3
		var roll := tail_noise * 5.0 * exp(-t * tail) * smoothstep(0.0, 0.03, t)
		dry[i] = crack + muzzle + body + roll
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var wet := dry[i]
		# Two soft reflections off the trees.
		for echo: Vector2 in [Vector2(0.13, 0.32), Vector2(0.31, 0.18)]:
			var back := i - int(echo.x * RATE)
			if back >= 0:
				wet += dry[back] * echo.y
		data.encode_s16(i * 2, int(tanh(wet * drive * 0.45) * 30000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s

func _make(dur: float, fn: Callable) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v := clampf(float(fn.call(t, dur)), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s

func _make_ambient(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var dur := 8.0
	var n := int(dur * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	for i in n:
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.04)
		var t := float(i) / RATE
		var insects := rng.randf_range(-1, 1) * 0.04 * (0.6 + 0.4 * sin(TAU * 31 * t)) * (0.5 + 0.5 * sin(TAU * 0.25 * t))
		buf[i] = lp * 0.5 + insects
	for k in 14:  # bird calls
		var st := rng.randf_range(0.0, dur - 0.6)
		var f := rng.randf_range(1800, 3600)
		var cd := rng.randf_range(0.08, 0.25)
		for rep in rng.randi_range(1, 3):
			var s0 := st + rep * (cd + 0.06)
			for j in int(cd * RATE):
				var idx := int(s0 * RATE) + j
				if idx >= n:
					break
				var lt := float(j) / RATE
				buf[idx] += sin(TAU * (f + 600 * sin(TAU * 12 * lt)) * lt) * sin(PI * lt / cd) * 0.12
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i], -1, 1) * 30000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = n
	return s

func _make_theme() -> AudioStreamWAV:
	# Slow, "serious documentary" pad: Am - F - C - G
	var chords := [[220.0, 261.6, 329.6], [174.6, 220.0, 261.6], [130.8, 196.0, 261.6], [196.0, 246.9, 293.7]]
	var seg := 3.0
	var n := int(seg * chords.size() * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var ci := int(t / seg) % chords.size()
		var lt := fmod(t, seg)
		var env := minf(1.0, lt / 0.8) * minf(1.0, (seg - lt) / 0.6 + 0.3)
		var v := 0.0
		for f in chords[ci]:
			v += sin(TAU * f * t) * 0.18 + sin(TAU * f * 2.0 * t) * 0.04
		v += sin(TAU * chords[ci][0] * 0.5 * t) * 0.12
		data.encode_s16(i * 2, int(clampf(v * env * 0.7, -1, 1) * 30000))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = n
	return s

# ---------------------------------------------------------------- playback
func route_sample(name: String) -> AudioStreamWAV:
	if not _route_samples.has(name):
		var clips: Array[AudioStreamWAV] = []
		for stem in ROUTE_SAMPLES.get(name, []):
			var path := "res://assets/sounds/gameplay/%s.wav" % stem
			var clip := load(path) as AudioStreamWAV
			if clip:
				if name in ["engine", "heartbeat"]:
					clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
					clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
				clips.append(clip)
		_route_samples[name] = clips
	var variants: Array = _route_samples[name]
	return variants.pick_random() if not variants.is_empty() else null

func play_at(sname: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, parent: Node = null, reach := 80.0) -> void:
	var sample: AudioStream = route_sample(sname) if ROUTE_SAMPLES.has(sname) else bank.get(sname)
	if not sample:
		return
	if parent == null:
		parent = get_node_or_null("/root/Main/World")
	if parent == null or not parent.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = sample
	p.volume_db = vol_db
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	p.unit_size = minf(8.0, reach * 0.28)
	p.max_distance = reach
	p.bus = "SFX"
	parent.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)

func ui(sname: String, vol_db := -4.0) -> void:
	if not bank.has(sname):
		return
	var p := AudioStreamPlayer.new()
	p.stream = bank[sname]
	p.volume_db = vol_db
	p.bus = "SFX"
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func ambient(on: bool) -> void:
	if on and _ambient == null:
		_ambient = AudioStreamPlayer.new()
		_ambient.stream = bank["ambient"]
		_ambient.volume_db = -10
		_ambient.bus = "SFX"
		add_child(_ambient)
		_ambient.play()
	elif not on and _ambient:
		_ambient.queue_free()
		_ambient = null

func theme(on: bool) -> void:
	if on and _music == null:
		_music = AudioStreamPlayer.new()
		_music.stream = bank["theme"]
		_music.volume_db = -14
		_music.bus = "Music"
		add_child(_music)
		_music.play()
	elif not on and _music:
		_music.queue_free()
		_music = null

## Background music track for menu/lobby. Loaded straight from the file so it works
## without an editor import step. Pass "" to stop.
var _bgm: AudioStreamPlayer
var _bgm_name := ""
const MUSIC := {
	"lobby": ["res://assets/music/lobby_theme.mp3", -13.0],
	"journey": ["res://assets/music/Stuart Bogie - Strut Funk.mp3", -26.0],
}

func music(track: String) -> void:
	if DisplayServer.get_name() == "headless" or track == _bgm_name:
		return
	_bgm_name = track
	if _bgm:
		var old := _bgm
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -40.0, 0.8)
		tw.tween_callback(old.queue_free)
		_bgm = null
	if track == "" or not MUSIC.has(track):
		return
	var stream: AudioStreamMP3 = AudioStreamMP3.load_from_file(MUSIC[track][0])
	if stream == null:
		return
	stream.loop = true
	_bgm = AudioStreamPlayer.new()
	_bgm.stream = stream
	_bgm.volume_db = -30.0
	_bgm.bus = "Music"
	add_child(_bgm)
	_bgm.play()
	create_tween().tween_property(_bgm, "volume_db", MUSIC[track][1], 1.2)

## Narrator: plays the recorded voice for a line if there is one; text-only lines stay
## silent. Subtitles are always shown by the caller.
var _narr: AudioStreamPlayer
var _voice_cache := {}

func _voice_stream(text: String) -> AudioStream:
	var f := NarrationDB.voice_file(text)
	if f == "":
		return null
	if not _voice_cache.has(f):
		_voice_cache[f] = AudioStreamMP3.load_from_file(f)
	return _voice_cache[f]

func narrate(text: String) -> void:
	hush()
	var st := _voice_stream(text)
	if st == null:
		return
	_narr = AudioStreamPlayer.new()
	_narr.stream = st
	_narr.volume_db = 0.0
	_narr.bus = "Narration"
	add_child(_narr)
	_narr.play()
	_narr.finished.connect(_narr.queue_free)

## Seconds the narrator needs for a line (recorded length, or an estimate).
func narr_len(text: String) -> float:
	if text == "":
		return 0.0
	var st := _voice_stream(text)
	if st:
		return st.get_length()
	return text.length() * 0.06 + 0.6

func hush() -> void:
	if _narr and is_instance_valid(_narr):
		_narr.queue_free()
	_narr = null
