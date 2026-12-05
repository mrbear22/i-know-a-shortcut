class_name VoiceResampler extends RefCounted
## Stereo microphone frames at any device rate -> mono at VoiceCodec.RATE.
## Downsampling averages each output period (box filter), which also removes most of the
## content above the voice band before it can alias. Rates below 16 kHz are held.

var _step: float = 1.0
var _phase: float = 0.0
var _acc: float = 0.0

func _init(in_rate: float, out_rate := float(VoiceCodec.RATE)) -> void:
	_step = in_rate / out_rate if in_rate > 0.0 else 1.0

func push(frames: PackedVector2Array, out: PackedFloat32Array) -> void:
	if _step < 1.0:
		for f in frames:
			var s := (f.x + f.y) * 0.5
			_phase += 1.0 / _step
			while _phase >= 1.0:
				out.append(s)
				_phase -= 1.0
		return
	for f in frames:
		var s := (f.x + f.y) * 0.5
		var room := _step - _phase
		if room > 1.0:
			_acc += s
			_phase += 1.0
		else:
			out.append((_acc + s * room) / _step)
			_phase = 1.0 - room
			_acc = s * _phase
