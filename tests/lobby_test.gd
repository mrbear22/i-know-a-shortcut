extends Node
## Camp lobby: host spawns in camp, camp objects open their panels, a failed route sends the
## crew back to camp by itself and the chosen task is settled from the route report.

var failed := false

func _ready() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> bool:
	if not condition:
		failed = true
		push_error(message)
	return condition

func _run() -> void:
	_task_rules()
	var main := get_parent()
	if not check(main.start_host(24761) == OK, "Host did not start"):
		get_tree().quit(1)
		return
	await get_tree().process_frame
	check(is_instance_valid(main.lobby) and main.lobby.walker(1) != null, "Host did not spawn in the camp")
	var opened := []
	for spot in ["board", "gear", "shop", "mirror", "depart"]:
		main.lobby.interact(spot)
		await get_tree().process_frame
		opened.append(is_instance_valid(main.panel))
	main.close_panel()
	check(not opened.has(false), "Camp objects did not open their panels: %s" % [opened])
	var me: CharacterBody3D = main.lobby.walker(1)
	var start := me.position
	for i in 90:
		main.lobby.walk(me, Vector3(1, 0, 0), true, 1.0 / 60.0)
		await get_tree().physics_frame
	check(me.position.distance_to(start) > 2.0, "Walker did not move in the camp")
	for i in 400:
		main.lobby.walk(me, Vector3(1, 0, 0), true, 1.0 / 60.0)
	check(Vector2(me.position.x, me.position.z).length() <= main.lobby.RADIUS + 0.01, "Walker left the clearing")

	Game.state = TeamRules.restore({})
	check("t_scout" in Game.state["offers"], "Starter tasks were not offered: %s" % [Game.state["offers"]])
	Game.request("contract", ["t_scout"])
	var money := int(Game.state["money"])
	main.start_journey(77)
	await get_tree().process_frame
	check(is_instance_valid(main.journey) and not is_instance_valid(main.lobby), "Journey did not replace the camp")
	var journey: RouteJourney = main.journey
	journey.jeep.progress = 1700.0
	journey.failed = true
	var waited := 0.0
	while is_instance_valid(main.journey) and waited < RouteJourney.RETURN_DELAY + 4.0:
		await get_tree().physics_frame
		waited += 1.0 / 60.0
	await get_tree().process_frame
	check(not is_instance_valid(main.journey) and is_instance_valid(main.lobby), "Failed route did not return the crew to the camp")
	var report: Dictionary = Game.state.get("last_report", {})
	check(report.get("done", false) and int(Game.state["money"]) == money + 200, "Scouting task was not paid: %s" % report)
	check(int(Game.state["day"]) == 2, "Day did not advance")
	print("Lobby test ", "failed" if failed else "passed", ": ", TeamRules.describe(report))
	main.quit_to_menu()
	get_tree().quit(1 if failed else 0)

func _task_rules() -> void:
	check(ContractDB.met({"finish": true}, {"finish": true}), "finish")
	check(not ContractDB.met({"finish": true}, {"finish": false, "distance": 3000}), "finish without arriving")
	check(ContractDB.met({"distance": 1600}, {"distance": 1650.0}), "distance")
	check(not ContractDB.met({"camps": 3}, {"camps": 2}), "camps")
	check(ContractDB.met({"finish": true, "max_camps": 1}, {"finish": true, "camps": 1}), "max camps")
	check(not ContractDB.met({"footage": 30}, {"footage": 12.0}), "footage")
	check(not ContractDB.met({"intact": true, "finish": true}, {"finish": true, "intact": false}), "intact")
	check(not ContractDB.met({"unknown": 1}, {}), "unknown condition must not pass")
	for id in ContractDB.DEFS:
		check(not ContractDB.summary(ContractDB.DEFS[id]["need"]).is_empty(), "Task %s has no summary" % id)
