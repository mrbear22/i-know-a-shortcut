extends Node

func _ready() -> void:
	call_deferred("_run")

## Half a second of room noise, then a second of syllable-modulated tone at 16 kHz.
func _voice_sample() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	var out := PackedFloat32Array()
	for i in VoiceCodec.RATE * 3 / 2:
		var t := float(i) / VoiceCodec.RATE
		var tone := sin(TAU * 220.0 * t) * 0.2 * (0.55 + 0.45 * sin(TAU * 4.0 * t)) if t > 0.6 else 0.0
		out.append(tone + rng.randf_range(-0.01, 0.01))
	return out

func _run() -> void:
	var main := get_parent()
	var client := "--client" in OS.get_cmdline_user_args()
	if client:
		var error: int = main.start_join("127.0.0.1", 24739)
		if error != OK:
			get_tree().quit(1)
			return
		await Net.joined
		main.open_panel(load("res://src/ui/board.gd").new())
		main.open_panel(load("res://src/ui/wardrobe.gd").new())
		await get_tree().process_frame
		await get_tree().process_frame
		var previous: int = Game.state["owned"].get("tape_std", 0)
		Game.request("buy", ["tape_std"])
		await Game.state_changed
		if Game.state["owned"]["tape_std"] != previous + 1:
			get_tree().quit(1)
			return
		print("Client roster, wardrobe and replicated purchase passed")
		Voice.inject(_voice_sample())
		var spoke := false
		for i in 120:
			await get_tree().process_frame
			spoke = spoke or Voice.transmitting
			if spoke and not Voice.transmitting:
				break
		if not spoke:
			push_error("Client never transmitted the injected voice")
			get_tree().quit(1)
			return
		await get_tree().create_timer(0.5).timeout
		main.quit_to_menu()
		get_tree().quit()
	else:
		var error: int = main.start_host(24739)
		if error != OK:
			get_tree().quit(1)
			return
		var start := int(Game.state["money"])
		var voice := {}
		Voice.packet_received.connect(func(peer): voice[peer] = voice.get(peer, 0) + 1)
		Voice.speaking_changed.connect(func(peer, on): if on: voice["speaking"] = peer)
		await get_tree().create_timer(7).timeout
		var talker: int = voice.get("speaking", 0)
		if talker <= 1 or voice.get(talker, 0) < 10:
			push_error("Host did not receive the client's voice: %s" % voice)
			get_tree().quit(1)
			return
		print("Host received %d voice packets" % voice[talker])
		var saved := JsonStore.read(Game.SAVE_PATH)
		if saved.get("money") != start - 40:
			push_error("Host did not persist the purchase")
			get_tree().quit(1)
			return
		print("Host saved the purchase")
		main.quit_to_menu()
		get_tree().quit()
