class_name Station extends StaticBody3D
## Interactable fixture (shop, TV, wardrobe, radio...). The local player aims at it and presses E.

var prompt_text := ""
var action: Callable

static func make(parent: Node3D, pos: Vector3, size: Vector3, p_prompt: String, p_action: Callable) -> Station:
	var s := Station.new()
	s.prompt_text = p_prompt
	s.action = p_action
	s.collision_layer = 1
	s.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	s.add_child(cs)
	s.add_to_group("station")
	parent.add_child(s)
	s.global_position = pos
	return s

func prompt() -> String:
	return prompt_text

func interact(player: Node) -> void:
	if action.is_valid():
		action.call(player)
