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
		await get_tree().process_frame
		if not is_instance_valid(main.lobby) or main.lobby.walker(Net.my_id()) == null or main.lobby.walker(1) == null:
			push_error("Client did not arrive in the camp lobby with the host")
			get_tree().quit(1)
			return
		for panel in ["board", "gear", "mirror", "shop", "tv"]:
			main.lobby.interact(panel)
			await get_tree().process_frame
		main.close_panel()
		var me: CharacterBody3D = main.lobby.walker(Net.my_id())
		for i in 60:
			main.lobby.walk(me, Vector3(0, 0, -1), false, 1.0 / 60.0)
			await get_tree().physics_frame
		var offers: Array = Game.state["offers"]
		var pick: String = offers[offers.size() - 1]
		Game.request("contract", [pick])
		await Game.state_changed
		if Game.state["contract"] != pick:
			push_error("Task choice was not replicated")
			get_tree().quit(1)
			return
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
		var friend_id: int = await Net.peer_registered
		await get_tree().process_frame
		var spawn: Vector3 = main.lobby.walker(friend_id).position if main.lobby.walker(friend_id) else Vector3.ZERO
		# the client leaves early, so follow its walker while it is in camp
		var walked := {"m": 0.0}  # lambdas capture locals by value
		var watch := func():
			var w = main.lobby.walker(friend_id) if is_instance_valid(main.lobby) else null
			if w:
				walked["m"] = maxf(walked["m"], w.position.distance_to(spawn))
		get_tree().process_frame.connect(watch)
		var voice := {}
		Voice.packet_received.connect(func(peer): voice[peer] = voice.get(peer, 0) + 1)
		Voice.speaking_changed.connect(func(peer, on): if on: voice["speaking"] = peer)
		await get_tree().create_timer(7).timeout
		get_tree().process_frame.disconnect(watch)
		if walked["m"] < 1.0:
			push_error("Host did not see the client walk in the camp (%.2f m)" % walked["m"])
			get_tree().quit(1)
			return
		print("Host saw the client walk %.1f m in the camp" % walked["m"])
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
