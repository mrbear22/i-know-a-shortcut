class_name VoiceFilter extends RefCounted
## Microphone noise filter at VoiceCodec.RATE, run on 20 ms blocks:
## 1. 2nd-order high-pass at 100 Hz removes DC, desk rumble, wind and mains hum.
## 2. Adaptive noise gate: the noise floor follows the quietest blocks (fast down, slow up),
##    the gate opens a margin above it and holds through short pauses between words.
##    Speech level jumps between syllables; a level that stays flat while the gate is open
##    (a fan, traffic, a running engine) is learned as the new floor within a few seconds.
##    One block of lookahead lets the fade-in start before the first syllable.
## 3. Slow automatic gain while the gate is open, then a soft limiter.
## With `enabled = false` the samples pass through and `active` is always true.

const BLOCK: int = 320
const _DT := float(BLOCK) / VoiceCodec.RATE
const HOLD: float = 0.35
const ATTACK: float = 0.004
const RELEASE: float = 0.10
const FLOOR_MIN: float = -75.0
const FLOOR_MAX: float = -25.0
const HYSTERESIS: float = 5.0
const TARGET_DB: float = -20.0

var enabled: bool = true
## 0 = opens only for loud speech, 1 = opens for quiet speech.
var sensitivity: float = 0.5

var level_db: float = -100.0
var floor_db: float = -55.0
var threshold_db: float = -40.0
var open: bool = false
## True when the block returned by the last process() carries voice worth sending.
var active: bool = false

var _b: PackedFloat32Array = PackedFloat32Array()
var _a: PackedFloat32Array = PackedFloat32Array()
var _x1: float = 0.0
var _x2: float = 0.0
var _y1: float = 0.0
var _y2: float = 0.0
var _hold: float = 0.0
var _gain: float = 0.0
var _agc: float = 1.0
var _blocks: int = 0
var _mean_db: float = -55.0
var _spread_db: float = 0.0
var _pending: PackedFloat32Array = PackedFloat32Array()

func _init() -> void:
	var w := TAU * 100.0 / VoiceCodec.RATE
	var alpha := sin(w) / (2.0 * sqrt(0.5))
	var a0 := 1.0 + alpha
	var c: float = cos(w)
	_b = PackedFloat32Array([(1.0 + c) * 0.5 / a0, -(1.0 + c) / a0, (1.0 + c) * 0.5 / a0])
	_a = PackedFloat32Array([-2.0 * c / a0, (1.0 - alpha) / a0])
	_pending.resize(BLOCK)

## Takes BLOCK samples, returns the previous BLOCK samples filtered (one block of delay).
func process(block: PackedFloat32Array) -> PackedFloat32Array:
	var cur := block.duplicate()
	var energy: float = 0.0
	for i in cur.size():
		var x := cur[i]
		var y := _b[0] * x + _b[1] * _x1 + _b[2] * _x2 - _a[0] * _y1 - _a[1] * _y2
		_x2 = _x1
		_x1 = x
		_y2 = _y1
		_y1 = y
		cur[i] = y
		energy += y * y
	level_db = linear_to_db(sqrt(energy / maxf(1.0, cur.size())) + 1e-7)
	# digital silence (a device starting up, a muted input) says nothing about room noise
	var learn := level_db > -100.0
	if learn:
		_blocks += 1
	_track(level_db, learn)
	var out := _pending
	_pending = cur
	if not enabled:
		active = true
		return _limit(out, 1.0)
	var target := 1.0 if open else 0.0
	var up := 1.0 / (ATTACK * VoiceCodec.RATE)
	var down := 1.0 / (RELEASE * VoiceCodec.RATE)
	active = _gain > 0.0 or open
	for i in out.size():
		_gain = minf(1.0, _gain + up) if target > _gain else maxf(0.0, _gain - down)
		out[i] *= _gain
	if open:
		var speech := linear_to_db(_agc) + level_db
		_agc = clampf(_agc * db_to_linear(clampf(TARGET_DB - speech, -1.0, 1.0) * 0.05), 0.7, 4.0)
	return _limit(out, _agc)

func _track(db: float, learn: bool) -> void:
	var warmup := _blocks < 25
	if learn and db < floor_db:
		floor_db += (db - floor_db) * (0.5 if warmup else 0.2)
	elif learn:
		var rise: float = 0.15
		if not warmup and _spread_db < 2.0:
			rise = 1.0 - exp(-_DT / 1.0)
		elif not warmup:
			rise = (1.0 - exp(-_DT / 4.0)) * (0.1 if open else 1.0)
		floor_db += minf(db - floor_db, 6.0) * rise
	if learn:
		_mean_db = lerpf(_mean_db, db, 0.1)
		_spread_db = lerpf(_spread_db, absf(db - _mean_db), 0.1)
	floor_db = clampf(floor_db, FLOOR_MIN, FLOOR_MAX)
	var margin: float = lerpf(18.0, 7.0, sensitivity)
	threshold_db = maxf(floor_db + margin, lerpf(-38.0, -58.0, sensitivity))
	if warmup:
		open = false
	elif db >= threshold_db:
		open = true
		_hold = HOLD
	elif open and db >= threshold_db - HYSTERESIS:
		_hold = HOLD
	elif open:
		_hold -= _DT
		open = _hold > 0.0

func _limit(samples: PackedFloat32Array, gain: float) -> PackedFloat32Array:
	for i in samples.size():
		var x := samples[i] * gain
		var m: float = absf(x)
		samples[i] = signf(x) * (0.6 + 0.4 * tanh((m - 0.6) / 0.4)) if m > 0.6 else x
	return samples
