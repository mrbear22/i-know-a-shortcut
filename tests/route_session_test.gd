extends Node

const PORT := 24749
const SEED := 1642
const Clips := preload("res://src/route/expedition_camera.gd")
var main: Node

func _ready() -> void:
	main = get_parent()
	call_deferred("_run")

func _run() -> void:
	if "--client" in OS.get_cmdline_user_args():
		if main.start_join("127.0.0.1", PORT) != OK:
			get_tree().quit(1)
			return
		while not is_instance_valid(main.journey):
			await get_tree().process_frame
		var journey: RouteJourney = main.journey
		if journey.seed_value != SEED or not journey._peers.has(Net.my_id()):
			get_tree().quit(1)
			return
		if not journey.resources.active.has("gear/camera/0"):
			push_error("Client did not receive the physical camera in the loadout")
			get_tree().quit(1)
			return
		if not journey.walkers.get(Net.my_id(), false):
			push_error("Client did not spawn on foot")
			get_tree().quit(1)
			return
		var moved_frames := 0
		for i in 220:
			if journey.walkers.get(Net.my_id(), false) and journey._peers[Net.my_id()].position.z < -13.5:
				break
			journey._receive_input.rpc_id(1, SEED, Vector2(0.0, 1.0), 0.0)
			var previous: Vector3 = journey._peers[Net.my_id()].position
			await get_tree().physics_frame
			var distance: float = journey._peers[Net.my_id()].position.distance_to(previous)
			if distance > 0.005 and distance < 0.18:
				moved_frames += 1
		if not journey.walkers.get(Net.my_id(), false) or journey._peers[Net.my_id()].position.z >= -13.5:
			push_error("Client movement was not replicated")
			get_tree().quit(1)
			return
		if moved_frames < 6:
			push_error("Remote motion did not advance smoothly between packets")
			get_tree().quit(1)
			return
		var image := Image.create_empty(16,16,false,Image.FORMAT_RGB8)
		image.fill(Color("6f8e49"))
		var jpg := image.save_jpg_to_buffer()
		main.share_clip([jpg,jpg,jpg])
		print("Journey client: spawn, physical camera, and smoothed movement passed")
		var peer := Net.my_id()
		var saw_cargo := false
		var saw_revived := false
		var saw_limbs := false
		for frame in 420:
			if not is_instance_valid(main.journey):
				break
			var body: RigidBody3D = journey.rescue.bodies.get(peer)
			if body and body.collision_layer == RouteVehicle.CARGO_LAYER:
				saw_cargo = true
				saw_limbs = RouteRescue.ragdoll(body)._targets.size() == 14
			if saw_cargo and not journey.rescue.down(peer) and journey.walkers.get(peer, false):
				saw_revived = true
				break
			await get_tree().physics_frame
		if not saw_revived or not saw_limbs:
			push_error("Cargo and revival did not replicate")
			get_tree().quit(1)
			return
		print("Journey client: transported body and checkpoint revival passed")
		while is_instance_valid(main.journey):
			await get_tree().process_frame
		for i in 60:
			if not Game.state.get("last_report", {}).is_empty():
				break
			await get_tree().process_frame
		if not is_instance_valid(main.lobby) or Game.state.get("last_report", {}).is_empty():
			push_error("Client did not return to the camp with the route report")
			get_tree().quit(1)
			return
		print("Journey client: returned to the camp, report: %s" % TeamRules.describe(Game.state["last_report"]))
		main.quit_to_menu()
		get_tree().quit()
	else:
		if main.start_host(PORT) != OK:
			get_tree().quit(1)
			return
		await Net.peer_registered
		Game.state = TeamRules.restore({})
		main.start_journey(SEED)
		var journey: RouteJourney = main.journey
		var friend := 0
		for peer in Net.players:
			if peer != 1:
				friend = peer
		for frame in 360:
			if journey.walkers.get(friend, false) and journey._peers[friend].position.z < -13.5:
				break
			await get_tree().physics_frame
		if not journey.walkers.get(friend, false) or journey._peers[friend].position.z >= -13.5:
			push_error("Host did not receive dismount and movement")
			get_tree().quit(1)
			return
		await get_tree().create_timer(0.45).timeout
		var clips := Clips.latest()
		if clips.is_empty() or Clips.load_clip(clips[0]).size() < 3:
			push_error("Host did not receive the client's television clip")
			get_tree().quit(1)
			return
		var host: CharacterBody3D = journey._peers[1]
		var downed := journey._knock_out(friend)
		var before := downed.global_transform
		downed.position = host.position + Vector3.UP * 0.7
		RouteRescue.ragdoll(downed).move_with_root(before, downed.global_transform)
		journey.command(1, "carry")
		if journey.held.get(1) != RouteRescue.id_for(friend):
			push_error("Host could not pick up a friend")
			get_tree().quit(1)
			return
		host.position = journey.jeep.to_global(Vector3(1.9, 0, 1.5))
		journey.command(1, "place")
		journey.command(1, "seat")
		for frame in 24:
			await get_tree().physics_frame
		if journey.driver != 1 or journey.walkers.get(1, true):
			push_error("Host did not board as driver")
			get_tree().quit(1)
			return
		journey.driver = 0
		for frame in 180:
			await get_tree().physics_frame
			journey._drive(Vector2(0.35 * sin(frame * 0.021), 1), 1.0 / 60.0)
		if not journey.jeep.in_bed(downed.position) or journey.jeep.progress < 9.0:
			push_error("Unconscious transport ended at %.2f m, body at %s" % [journey.jeep.progress, journey.jeep.to_local(downed.position)])
			get_tree().quit(1)
			return
		journey.jeep.speed = 0.0
		journey.command(1, "seat")
		for frame in 24:
			await get_tree().physics_frame
		host.position = RouteRescue.station_position(journey.plan, 0)
		journey.command(1, "revive")
		if journey.rescue.down(friend):
			push_error("Checkpoint did not revive the transported friend")
			get_tree().quit(1)
			return
		await get_tree().create_timer(0.35).timeout
		var day := int(Game.state["day"])
		main.end_journey()
		var report: Dictionary = Game.state.get("last_report", {})
		if not is_instance_valid(main.lobby) or int(Game.state["day"]) != day + 1 or int(report.get("distance", 0)) < 9 or report.get("footage", 0) < 0.2:
			push_error("Route was not settled into the camp: %s" % report)
			get_tree().quit(1)
			return
		print("Journey host: transported and revived client, settled %s" % TeamRules.describe(report))
		await get_tree().create_timer(0.4).timeout
		main.quit_to_menu()
		get_tree().quit()
