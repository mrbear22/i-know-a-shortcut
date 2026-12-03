extends Node

const PORT := 24739
const ITEM := "tape_std"

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	get_tree().create_timer(20.0).timeout.connect(func(): _finish(false, "Session timed out"))
	var main := get_parent()
	if "--client" in OS.get_cmdline_user_args():
		var client: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
		if client.create_client("127.0.0.1", PORT) != OK or main.start_session(client, false) != OK:
			_finish(false, "Client could not join")
			return
		await Net.joined
		var before := _quantity(Game.state)
		Game.request("buy", [ITEM])
		while _quantity(Game.state) == before:
			await Game.state_changed
		_finish(_quantity(Game.state) == before + 1, "Client did not receive exactly one purchase")
	else:
		var server: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
		if server.create_server(PORT, Net.MAX_PLAYERS) != OK or main.start_session(server, true) != OK:
			_finish(false, "Host could not start")
			return
		# campaigns start without money; fund the team so the client's purchase can succeed
		Game.state["money"] = 1000
		var before := _quantity(Game.state)
		var friend_id: int = await Net.peer_registered
		while Net.players.has(friend_id):
			await Net.players_changed
		var saved := JsonStore.read(Game.save_path)
		_finish(_quantity(Game.state) == before + 1 and _quantity(saved) == before + 1,
			"Host did not apply and persist exactly one purchase")

func _quantity(state: Dictionary) -> int:
	return int(state.get("owned", {}).get(ITEM, 0))

func _finish(ok: bool, error: String) -> void:
	if ok:
		print("Team session contract passed")
	else:
		push_error(error)
	get_parent().quit_to_menu()
	get_tree().quit(0 if ok else 1)
