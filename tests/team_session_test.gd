extends Node

func _ready() -> void:
	call_deferred("_run")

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
		main.quit_to_menu()
		get_tree().quit()
	else:
		var error: int = main.start_host(24739)
		if error != OK:
			get_tree().quit(1)
			return
		var start := int(Game.state["money"])
		await get_tree().create_timer(7).timeout
		var saved := JsonStore.read(Game.SAVE_PATH)
		if saved.get("money") != start - 40:
			push_error("Host did not persist the purchase")
			get_tree().quit(1)
			return
		print("Host saved the purchase")
		main.quit_to_menu()
		get_tree().quit()
