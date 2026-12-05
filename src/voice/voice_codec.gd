class_name VoiceCodec extends RefCounted
## Voice wire format: 16 kHz mono, 8-bit mu-law (G.711 curve), 40 ms per packet.
## Each packet decodes on its own, so a lost packet never corrupts the next one.

const RATE: int = 16000
const PACKET: int = 640
const MAX_BYTES := PACKET * 2
const _MU: float = 255.0

static var _table: PackedFloat32Array = PackedFloat32Array()

static func encode(samples: PackedFloat32Array) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(samples.size())
	var scale := 127.0 / log(1.0 + _MU)
	for i in samples.size():
		var x: float = clampf(samples[i], -1.0, 1.0)
		var y: int = roundi(log(1.0 + _MU * absf(x)) * scale)
		out[i] = (128 + y) if x >= 0.0 else (127 - y)
	return out

static func decode(bytes: PackedByteArray) -> PackedFloat32Array:
	if _table.is_empty():
		_table.resize(256)
		for b in 256:
			var y := float(b - 128) / 127.0 if b >= 128 else float(127 - b) / 127.0
			var v := (pow(1.0 + _MU, y) - 1.0) / _MU
			_table[b] = v if b >= 128 else -v
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(bytes.size())
	for i in bytes.size():
		out[i] = _table[bytes[i]]
	return out
