extends Node
## Voice DSP: resampling, mu-law round trip and the noise filter's gate decisions.

var failed := false

func _ready() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func _run() -> void:
	_resampler()
	_codec()
	_filter()
	print("Voice test ", "failed" if failed else "passed")
	get_tree().quit(1 if failed else 0)

func _tone(seconds: float, freq: float, amp: float, rate := float(VoiceCodec.RATE)) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(seconds * rate):
		out.append(sin(TAU * freq * i / rate) * amp)
	return out

func _noise(seconds: float, amp: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(seconds * VoiceCodec.RATE):
		out.append(rng.randf_range(-1.0, 1.0) * amp)
	return out

func _rms_db(samples: PackedFloat32Array) -> float:
	var e := 0.0
	for s in samples:
		e += s * s
	return linear_to_db(sqrt(e / maxf(1.0, samples.size())) + 1e-9)

func _resampler() -> void:
	for rate in [96000.0, 48000.0, 44100.0, 8000.0]:
		var frames := PackedVector2Array()
		for s in _tone(1.0, 440.0, 0.5, rate):
			frames.append(Vector2(s, s))
		var out := PackedFloat32Array()
		var r := VoiceResampler.new(rate)
		for i in range(0, frames.size(), 997):
			r.push(frames.slice(i, i + 997), out)
		check(absi(out.size() - VoiceCodec.RATE) <= 2, "Resampler from %d produced %d samples" % [rate, out.size()])
		check(absf(_rms_db(out.slice(800)) - linear_to_db(0.5 / sqrt(2.0))) < 1.0, "Resampler from %d changed the level" % rate)

func _codec() -> void:
	var speech := _tone(0.04, 300.0, 0.3)
	var bytes := VoiceCodec.encode(speech)
	check(bytes.size() == speech.size(), "One byte per sample")
	var back := VoiceCodec.decode(bytes)
	var err := PackedFloat32Array()
	for i in speech.size():
		err.append(back[i] - speech[i])
	check(_rms_db(speech) - _rms_db(err) > 30.0, "mu-law SNR below 30 dB")
	check(VoiceCodec.decode(VoiceCodec.encode(PackedFloat32Array([0.0, 1.0, -1.0]))) == PackedFloat32Array([0.0, 1.0, -1.0]), "mu-law endpoints")

func _run_filter(f: VoiceFilter, samples: PackedFloat32Array) -> Array:
	var opened := []
	for i in range(0, samples.size() - VoiceFilter.BLOCK + 1, VoiceFilter.BLOCK):
		f.process(samples.slice(i, i + VoiceFilter.BLOCK))
		opened.append(f.active)
	return opened

func _filter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var f := VoiceFilter.new()
	var noise := _run_filter(f, _noise(3.0, 0.01, rng))
	check(not noise.slice(30).has(true), "Gate opened on steady background noise")
	check(absf(f.floor_db - (linear_to_db(0.01 / sqrt(3.0)))) < 4.0, "Noise floor %.1f dB was not learned" % f.floor_db)
	# 220 Hz voice whose loudness rises and falls with ~4 syllables per second
	var speech := _tone(0.6, 220.0, 0.2)
	var noisy := _noise(0.6, 0.01, rng)
	for i in speech.size():
		speech[i] = speech[i] * (0.55 + 0.45 * sin(TAU * 4.0 * i / VoiceCodec.RATE)) + noisy[i]
	var talk := _run_filter(f, speech)
	check(talk.find(true) >= 0 and talk.find(true) <= 2, "Gate did not open within 40 ms of speech")
	check(talk.slice(3).count(true) == talk.size() - 3, "Gate dropped speech")
	var after := _run_filter(f, _noise(1.0, 0.01, rng))
	check(after[12], "Gate closed inside the hold time")
	check(not after.slice(30).has(true), "Gate stayed open after speech ended")
	# rumble and hum below 100 Hz are cut
	var hum := VoiceFilter.new()
	hum.enabled = false
	var out := PackedFloat32Array()
	var tone := _tone(1.0, 30.0, 0.5)
	for i in range(0, tone.size(), VoiceFilter.BLOCK):
		out.append_array(hum.process(tone.slice(i, i + VoiceFilter.BLOCK)))
	check(_rms_db(out.slice(4000)) < _rms_db(tone) - 15.0, "High-pass kept 30 Hz rumble")
	# a fan switching on is learned as noise instead of holding the gate open
	var fan := VoiceFilter.new()
	_run_filter(fan, _noise(1.0, 0.002, rng))
	var loud := _run_filter(fan, _noise(30.0, 0.02, rng))
	check(not loud.slice(loud.size() - 25).has(true), "Gate never adapted to a louder steady noise")
	# a device that starts with digital silence, then a loud noisy room (-31 dB, as measured
	# on a real headset): the silence must not be learned as the floor
	var start := VoiceFilter.new()
	var room := PackedFloat32Array()
	room.resize(VoiceCodec.RATE / 2)
	room.append_array(_noise(3.0, 0.05, rng))
	var opened := _run_filter(start, room)
	check(not opened.slice(25 + 40).has(true), "Startup silence made a loud room open the gate")
