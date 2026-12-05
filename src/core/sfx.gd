extends Node
## Plays sounds by ID. Recorded variants come from `sound` definitions in content packs;
## the synthesised bank only covers cues without a recording (UI blips, flare, ambience).

const RATE: int = 22050
var bank: Dictionary = {}
var _ambient: AudioStreamPlayer
var _music: AudioStreamPlayer

func _ready() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	bank["ook"] = _make(0.42, func(t, d): return _tone(t, 0.0, 0.16, 520, 780) + _tone(t, 0.2, 0.18, 560, 860))
	bank["screech"] = _make(0.55, func(t, d): return (sin(TAU * (1400 + 900 * t / d) * t) * 0.6 + rng.randf_range(-0.4, 0.4)) * _env(t, d, 0.02, 0.2))
	bank["hiss"] = _make(1.1, _hiss.bind(rng))
	bank["snap"] = _make(0.22, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 60.0) + sin(TAU * 90 * t) * exp(-t * 18.0)) * 0.9)
	bank["boom"] = _make(1.3, func(t, d): return sin(TAU * (70 - 15 * t) * t) * (0.6 + 0.4 * sin(TAU * 9 * t)) * _env(t, d, 0.15, 0.4))
	bank["stomp"] = _make(0.25, func(t, d): return sin(TAU * 55 * t) * exp(-t * 16.0))
	bank["splash"] = _make(0.7, _splash.bind(rng))
	bank["pickup"] = _make(0.09, func(t, d): return sin(TAU * 880 * t) * _env(t, d, 0.005, 0.05) * 0.5)
	bank["rec_on"] = _make(0.14, func(t, d): return sin(TAU * 1320 * t) * _env(t, d, 0.005, 0.03) * 0.5)
	bank["rec_off"] = _make(0.24, func(t, d): return sin(TAU * (1100 if t < 0.1 else 700) * t) * _env(t, d, 0.005, 0.03) * 0.5)
	bank["horn"] = _make(1.0, func(t, d): return (fmod(440 * t, 1.0) * 2 - 1 + fmod(554 * t, 1.0) * 2 - 1) * 0.35 * _env(t, d, 0.02, 0.1))
	bank["cash"] = _make(0.6, func(t, d): return (sin(TAU * 1760 * t) * exp(-t * 6) + sin(TAU * 2637 * t) * exp(-max(0.0, t - 0.08) * 6) * float(t > 0.08)) * 0.4)
	bank["whoosh"] = _make(0.3, func(t, d): return rng.randf_range(-1, 1) * sin(PI * t / d) * 0.3)
	bank["tape"] = _make(0.35, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 40) + rng.randf_range(-1, 1) * exp(-abs(t - 0.22) * 60)) * 0.6)
	bank["chirp"] = _make(0.25, func(t, d): return sin(TAU * (2600 + 1200 * sin(TAU * 18 * t)) * t) * _env(t, d, 0.01, 0.08) * 0.3)
	bank["dry_fire"] = _make(0.15, func(t, d): return _click(t, 0.0, rng) * 0.9)
	bank["flare"] = _make(0.8, func(t, d): return (rng.randf_range(-1, 1) * exp(-t * 30.0) * 0.8 + rng.randf_range(-1, 1) * 0.35 * smoothstep(0.0, 0.12, t) * exp(-t * 3.0)) * 0.8)
	bank["ui_hover"] = _make(0.05, func(t, d): return sin(TAU * 1500 * t) * _env(t, d, 0.003, 0.035) * 0.35)
	bank["coin"] = _make(0.32, func(t, d): return (sin(TAU * 1975 * t) + sin(TAU * 2960 * t) * 0.5 * float(t > 0.05)) * exp(-t * 11.0) * 0.4)
	bank["tick"] = _make(0.03, func(t, d): return sin(TAU * 2400 * t) * exp(-t * 160.0) * 0.5)
	bank["gps"] = _make(0.42, func(t, d): return (sin(TAU * 988 * t) * float(t < 0.17) + sin(TAU * 1319 * t) * float(t >= 0.17)) * _env(t, d, 0.004, 0.12) * 0.32)
	bank["gps_low"] = _make(0.6, func(t, d): return (sin(TAU * 659 * t) * float(t < 0.22) + sin(TAU * 440 * t) * float(t >= 0.22)) * _env(t, d, 0.004, 0.2) * 0.34)
	bank["ambient"] = _make_ambient(rng)
	bank["theme"] = _make_theme()
	bank["toilet_flush"] = _make_toilet_flush()
	get_tree().node_added.connect(_add_ui_sounds)

## Every button, checkbox, tab and dropdown item sounds the same on hover and click, wherever
## it was created.
func _add_ui_sounds(node: Node) -> void:
	if node.has_meta("ui_sounds"):
		return
	if node is BaseButton:
		var button: BaseButton = node as BaseButton
		button.mouse_entered.connect(func() -> void:
			if not button.disabled:
				ui("ui_hover", -16.0))
		button.pressed.connect(func() -> void: ui("pickup", -10.0))
	elif node is TabBar:
		var bar: TabBar = node as TabBar
		bar.tab_hovered.connect(func(_tab: int) -> void: ui("ui_hover", -16.0))
		bar.tab_clicked.connect(func(_tab: int) -> void: ui("pickup", -10.0))
	elif node is PopupMenu:
		(node as PopupMenu).id_pressed.connect(func(_id: int) -> void: ui("pickup", -10.0))
	else:
		return
	node.set_meta("ui_sounds", true)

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
	var f: float = lerpf(f0, f1, lt / dur)
	return (sin(TAU * f * lt) + 0.3 * sin(TAU * 2.0 * f * lt)) * sin(PI * lt / dur) * 0.6

func _hiss(t: float, d: float, rng: RandomNumberGenerator) -> float:
	return rng.randf_range(-1, 1) * _env(t, d, 0.08, 0.5) * (0.5 + 0.2 * sin(TAU * 7 * t))

var _lp: float = 0.0
func _splash(t: float, d: float, rng: RandomNumberGenerator) -> float:
	_lp = lerpf(_lp, rng.randf_range(-1, 1), 0.35)
	return _lp * exp(-t * 5.0) * 1.4

func _make_toilet_flush() -> AudioStreamWAV:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 312
	var flow: Array[float] = [0.0, 0.0]
	return _make(3.35, func(t: float, duration: float) -> float:
		flow[0] = lerpf(flow[0], rng.randf_range(-1.0, 1.0), 0.24)
		flow[1] = lerpf(flow[1], flow[0], 0.038)
		var rush: float = (flow[0] - flow[1]) * _env(t, duration, 0.32, 1.37)
		var pulse: float = 0.73 + 0.27 * sin(TAU * (5.0 * t - 0.53 * t * t))
		var gulp: float = _tone(t, 1.38, 0.34, 187.0, 109.0) + _tone(t, 1.81, 0.40, 142.0, 64.0)
		return _click(t, 0.03, rng) * 0.30 + rush * pulse * 1.52 + gulp * 0.18)

## A metal click with a short ring, starting at `start` seconds.
func _click(t: float, start: float, rng: RandomNumberGenerator) -> float:
	var lt := t - start
	if lt < 0.0 or lt > 0.12:
		return 0.0
	return rng.randf_range(-1, 1) * exp(-lt * 400.0) * 0.9 + sin(TAU * 2350.0 * lt) * exp(-lt * 70.0) * 0.35 + sin(TAU * 3900.0 * lt) * exp(-lt * 110.0) * 0.2

func _make(dur: float, fn: Callable) -> AudioStreamWAV:
	var n: int = int(dur * RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v: float = clampf(float(fn.call(t, dur)), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s

func _make_ambient(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var dur: float = 8.0
	var n: int = int(dur * RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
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
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i], -1, 1) * 30000))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = n
	return s

func _make_theme() -> AudioStreamWAV:
	# Slow, "serious documentary" pad: Am - F - C - G
	var chords := [[220.0, 261.6, 329.6], [174.6, 220.0, 261.6], [130.8, 196.0, 261.6], [196.0, 246.9, 293.7]]
	var seg: float = 3.0
	var n: int = int(seg * chords.size() * RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var ci := int(t / seg) % chords.size()
		var lt := fmod(t, seg)
		var env := minf(1.0, lt / 0.8) * minf(1.0, (seg - lt) / 0.6 + 0.3)
		var v: float = 0.0
		for f in chords[ci]:
			v += sin(TAU * f * t) * 0.18 + sin(TAU * f * 2.0 * t) * 0.04
		v += sin(TAU * chords[ci][0] * 0.5 * t) * 0.12
		data.encode_s16(i * 2, int(clampf(v * env * 0.7, -1, 1) * 30000))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = n
	return s

# ---------------------------------------------------------------- playback
## A random recorded variant of a sound definition, or null when the pack has none.
func route_sample(name: String) -> AudioStream:
	var variants: Array = Content.sound(name)
	return variants.pick_random() if not variants.is_empty() else null

## A recorded variant, falling back to the synthesised bank.
func stream(name: String) -> AudioStream:
	var recorded: AudioStream = route_sample(name)
	return recorded if recorded else bank.get(name)

func play_at(sname: String, pos: Vector3, vol_db: float = 0.0, pitch: float = 1.0, parent: Node = null, reach: float = 80.0) -> void:
	var sample: AudioStream = stream(sname)
	if not sample:
		return
	if parent == null:
		parent = get_node_or_null("/root/Main/World")
	if parent == null or not parent.is_inside_tree():
		return
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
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

func ui(sname: String, vol_db: float = -4.0, pitch: float = 1.0) -> void:
	var sample: AudioStream = stream(sname)
	if not sample:
		return
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = sample
	p.volume_db = vol_db
	p.pitch_scale = pitch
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
var _bgm_name: String = ""
const MUSIC: Dictionary = {
	"lobby": ["res://assets/music/lobby_theme.mp3", -13.0],
	"journey": ["res://assets/music/Stuart Bogie - Strut Funk.mp3", -26.0],
}

func music(track: String) -> void:
	if track == _bgm_name:
		return
	_playlist = []
	var entry: Array = MUSIC.get(track, ["", 0.0])
	_start_music(track, entry[0], entry[1], true)

## A level's tracks (MP3 paths) play one after another, round and round, from the one
## `first` picks. With none, the journey theme loops.
var _playlist: Array = []
var _playlist_at: int = 0
const PLAYLIST_VOLUME: float = -26.0

func playlist(tracks: Array, first: int) -> void:
	if tracks.is_empty():
		music("journey")
		return
	var key := "playlist:" + ",".join(tracks)
	if key == _bgm_name:
		return
	_playlist = tracks.duplicate()
	_playlist_at = posmod(first, _playlist.size())
	_start_music(key, _playlist[_playlist_at], PLAYLIST_VOLUME, _playlist.size() == 1)

func _next_track() -> void:
	if _playlist.is_empty():
		return
	_playlist_at = (_playlist_at + 1) % _playlist.size()
	_start_music(_bgm_name, _playlist[_playlist_at], PLAYLIST_VOLUME, false)

func _start_music(key: String, path: String, volume: float, loop: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_bgm_name = key
	if _bgm:
		var old := _bgm
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -40.0, 0.8)
		tw.tween_callback(old.queue_free)
		_bgm = null
	if path.is_empty():
		return
	var stream: AudioStreamMP3 = AudioStreamMP3.load_from_file(path)
	if stream == null:
		return
	stream.loop = loop
	_bgm = AudioStreamPlayer.new()
	_bgm.stream = stream
	_bgm.volume_db = -30.0
	_bgm.bus = "Music"
	add_child(_bgm)
	if not loop:
		_bgm.finished.connect(_next_track)
	_bgm.play()
	create_tween().tween_property(_bgm, "volume_db", volume, 1.2)

## Narrator: plays the recorded voice for a line if there is one; text-only lines stay
## silent. Subtitles are always shown by the caller.
var _narr: AudioStreamPlayer
var _voice_cache: Dictionary = {}

func _voice_stream(text: String) -> AudioStream:
	var f: String = NarrationDB.voice_file(text)
	if f == "":
		return null
	if not _voice_cache.has(f):
		_voice_cache[f] = AudioStreamMP3.load_from_file(f)
	return _voice_cache[f]

func narrate(text: String) -> void:
	hush()
	var st: AudioStream = _voice_stream(text)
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
	var st: AudioStream = _voice_stream(text)
	if st:
		return st.get_length()
	return text.length() * 0.06 + 0.6

func hush() -> void:
	if _narr and is_instance_valid(_narr):
		_narr.queue_free()
	_narr = null
