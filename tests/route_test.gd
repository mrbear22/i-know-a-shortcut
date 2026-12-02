extends Node

var failed := false

func _ready() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> bool:
	if not condition:
		failed = true
		push_error(message)
	return condition

func _run() -> void:
	check(RoutePlan.new(0).segments != RoutePlan.new(1).segments, "Changing the seed did not change the route")
	for seed_value in range(-64, 64):
		var plan := RoutePlan.new(seed_value)
		if not check(plan.segments == RoutePlan.new(seed_value).segments, "Seed changed the plan"):
			break
		if not check(not plan.segments.is_empty(), "Seed produced no route"):
			break
		for boundary in range(1, plan.segments.size()):
			var at := float(plan.segments[boundary]["start"])
			for x in [-32.0, -3.3, 0.0, 3.3, 32.0]:
				check(absf(plan.height(at - 0.001, x) - plan.height(at + 0.001, x)) < 0.02, "Terrain seam")
			for s in range(roundi(at) - 18, roundi(at) + 18):
				check(absf(plan.grade(s + 1) - plan.grade(s)) <= 0.28, "Excessive road grade")
	if not failed:
		print("Route generation contract passed")
	get_tree().quit(1 if failed else 0)
