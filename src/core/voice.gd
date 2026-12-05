extends Node
## Voice chat: microphone capture -> VoiceFilter -> mu-law packets broadcast to the session.
## Peers relay through the host (SceneMultiplayer server relay). Each remote speaker plays
## through a generator on the "Voice" bus; RouteJourney anchors it to the speaker's body so
## voices come from the characters during an expedition. Settings are local, like Profile.

signal recording_input(samples: PackedFloat32Array, audible: bool)

signal speaking_changed(peer: int, speaking: bool)
signal settings_changed
signal packet_received(peer: int)

const PATH: String = "user://voice.json"
const BUS: String = "Voice"
const PTT_KEY := KEY_V
const SILENCE_TIMEOUT: float = 0.3
const PREBUFFER: float = 0.08
const MODES := ["open", "ptt"]

var settings: Dictionary = {
	"mode": "open",
	"filter": true,
	"sensitivity": 0.5,
	"volume": 1.0,
	"device": "Default",
	"mic_muted": false,
}
var filter := VoiceFilter.new()
var transmitting: bool = false

var _resampler: VoiceResampler
var _capturing: bool = false
var _monitors: int = 0
var _pcm: PackedFloat32Array = PackedFloat32Array()
var _outgoing: PackedFloat32Array = PackedFloat32Array()
var _speakers: Dictionary = {}   # peer -> {player, last}
var _talking: Dictionary = {}    # peer -> true, includes this peer while transmitting
var _muted: Dictionary = {}      # peer -> true for this session only: peer ids change on every join
var _retry_at: float = 0.0

func _ready() -> void:
	var saved: Dictionary = JsonStore.read(PATH)
	for key in settings:
		if saved.has(key) and typeof(saved[key]) == typeof(settings[key]):
			settings[key] = saved[key]
	if settings["mode"] not in MODES:
		settings["mode"] = "open"
	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, BUS)
	AudioServer.set_bus_send(bus, "Master")
	apply()
	Net.players_changed.connect(_prune)
	Net.disconnected.connect(_prune)

func _exit_tree() -> void:
	for peer in _speakers:
		var player: Node = _speakers[peer]["player"]
		if is_instance_valid(player):
			player.stop()
	_speakers.clear()
	AudioServer.set_input_device_active(false)

func save() -> void:
	apply()
	var error: Error = JsonStore.write(PATH, settings)
	if error != OK:
		push_warning("Voice settings save failed: " + error_string(error))
	settings_changed.emit()

func set_option(key: String, value: Variant) -> void:
	settings[key] = value
	save()

func is_speaking(peer: int) -> bool:
	return _talking.has(peer)

func peer_muted(peer: int) -> bool:
	return _muted.has(peer)

func set_peer_muted(peer: int, muted: bool) -> void:
	if muted:
		_muted[peer] = true
	else:
		_muted.erase(peer)
	settings_changed.emit()

## Keeps the microphone open outside a session, e.g. for the level meter in settings.
func monitor(on: bool) -> void:
	_monitors = maxi(0, _monitors + (1 if on else -1))

func input_devices() -> PackedStringArray:
	return AudioServer.get_input_device_list()

## Feeds 16 kHz mono samples as if they came from the microphone (headless tests).
func inject(samples: PackedFloat32Array) -> void:
	_pcm.append_array(samples)

func apply() -> void:
	filter.enabled = bool(settings["filter"])
	filter.sensitivity = clampf(float(settings["sensitivity"]), 0.0, 1.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS), linear_to_db(clampf(float(settings["volume"]), 0.0, 2.0)))
	var device: String = str(settings["device"])
	if device in AudioServer.get_input_device_list() and AudioServer.get_input_device() != device:
		AudioServer.set_input_device(device)
		_resampler = null

func _process(_delta: float) -> void:
	_update_capture()
	if _capturing:
		if _resampler == null:
			_resampler = VoiceResampler.new(AudioServer.get_input_mix_rate())
		var available := AudioServer.get_input_frames_available()
		if available > 0:
			_resampler.push(AudioServer.get_input_frames(available), _pcm)
	while _pcm.size() >= VoiceFilter.BLOCK:
		var block := _pcm.slice(0, VoiceFilter.BLOCK)
		_pcm = _pcm.slice(VoiceFilter.BLOCK)
		_send(filter.process(block))
	if not Net.online() and (transmitting or not _talking.is_empty()):
		_prune()
	_expire()

func _update_capture() -> void:
	var want := (Net.online() or _monitors > 0) and DisplayServer.get_name() != "headless"
	var now := Time.get_ticks_msec() / 1000.0
	if want == _capturing or (want and now < _retry_at):
		return
	_capturing = want and AudioServer.set_input_device_active(true) == OK
	if want and not _capturing:
		_retry_at = now + 3.0
		push_warning("Microphone is unavailable")
	if not want:
		AudioServer.set_input_device_active(false)
		_pcm.clear()
	_resampler = null

func _wants_to_talk() -> bool:
	if settings["mic_muted"] or not Net.online():
		return false
	if settings["mode"] == "ptt":
		var focus := get_viewport().gui_get_focus_owner()
		return Input.is_physical_key_pressed(PTT_KEY) and not (focus is LineEdit or focus is TextEdit)
	return true

func _send(block: PackedFloat32Array) -> void:
	var talk := _wants_to_talk() and filter.active
	if recording_input.has_connections():
		recording_input.emit(block,talk)
	if talk:
		_outgoing.append_array(block)
	if _outgoing.size() >= VoiceCodec.PACKET or (not talk and not _outgoing.is_empty()):
		if Net.online() and Net.players.size() > 1:
			_voice.rpc(VoiceCodec.encode(_outgoing))
		_outgoing.clear()
	if talk != transmitting:
		transmitting = talk
		_set_talking(Net.my_id(), talk)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _voice(data: PackedByteArray) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not Net.players.has(peer) or data.is_empty() or data.size() > VoiceCodec.MAX_BYTES:
		return
	packet_received.emit(peer)
	if peer_muted(peer):
		return
	var speaker: Dictionary = _speaker(peer)
	var player: Node = speaker["player"]
	var frames: PackedVector2Array = PackedVector2Array()
	if not player.playing:
		# every phrase starts on a fresh generator with a little silence to absorb jitter
		player.play()
		frames.resize(int(PREBUFFER * VoiceCodec.RATE))
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	speaker["last"] = Time.get_ticks_msec() / 1000.0
	for s in VoiceCodec.decode(data):
		frames.append(Vector2(s, s))
	# a backlog beyond the generator buffer means the listener fell behind: drop, don't queue
	if playback.get_frames_available() >= frames.size():
		playback.push_buffer(frames)
	_set_talking(peer, true)

func _expire() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for peer in _speakers:
		var speaker: Dictionary = _speakers[peer]
		if now - float(speaker["last"]) > SILENCE_TIMEOUT + 0.5 and speaker["player"].playing:
			speaker["player"].stop()
		if _talking.has(peer) and now - float(speaker["last"]) > SILENCE_TIMEOUT:
			_set_talking(peer, false)

func _set_talking(peer: int, talking: bool) -> void:
	if talking == _talking.has(peer):
		return
	if talking:
		_talking[peer] = true
	else:
		_talking.erase(peer)
	speaking_changed.emit(peer, talking)

## Plays `peer`'s voice from `anchor` (3D) until the anchor leaves the tree, then flat again.
func anchor(peer: int, node: Node3D) -> void:
	if peer == Net.my_id():
		return
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.unit_size = 7.0
	player.max_distance = 70.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.position.y = float(node.get_meta("eye_height", 1.5))
	node.add_child(player)
	_attach(peer, player)
	player.tree_exiting.connect(_detach.bind(peer, player))

func _detach(peer: int, player: Node) -> void:
	player.stop()
	if _speakers.has(peer) and _speakers[peer]["player"] == player:
		_speakers.erase(peer)
		_set_talking(peer, false)

func _speaker(peer: int) -> Dictionary:
	if not _speakers.has(peer):
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(player)
		_attach(peer, player)
	return _speakers[peer]

func _attach(peer: int, player: Node) -> void:
	if _speakers.has(peer):
		var old: Node = _speakers[peer]["player"]
		if is_instance_valid(old) and old != player and old.get_parent() == self:
			old.queue_free()
	var stream: AudioStreamGenerator = AudioStreamGenerator.new()
	stream.mix_rate = VoiceCodec.RATE
	stream.buffer_length = 0.5
	player.stream = stream
	player.bus = BUS
	_speakers[peer] = {"player": player, "last": -1.0}

func _prune() -> void:
	for peer in _speakers.keys():
		if not Net.players.has(peer):
			var player: Node = _speakers[peer]["player"]
			if is_instance_valid(player) and player.get_parent() == self:
				player.queue_free()
			_speakers.erase(peer)
	for peer in _muted.keys():
		if not Net.players.has(peer):
			_muted.erase(peer)
	for peer in _talking.keys():
		if not Net.players.has(peer) or not Net.online():
			_set_talking(peer, false)
	if not Net.online():
		_outgoing.clear()
		transmitting = false
