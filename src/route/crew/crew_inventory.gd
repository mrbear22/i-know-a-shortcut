extends RefCounted
## The crew's three-slot inventories: what each walker carries in its pockets and which slot
## its hands hold.
##
## State: `pockets` maps peer -> three item ids (the active slot's entry is empty while the
## item is in hand) and `active_slots` maps peer -> slot index. The host owns both and sends
## them in the route snapshot; every peer hides pocketed items locally.
## Lifetime: one per world. A leaving peer drops its pockets back into the world.
## Dependencies: the world owns hands (`held`) and items; this module swaps them.

var pockets: Dictionary = {}
var active_slots: Dictionary = {}
## Items hidden by the last visibility sync.
var _hidden: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

## Host: returns a leaving peer's pocketed items to the world beside it.
func empty_pockets(peer: int, at: Vector3) -> void:
	for id in pockets.get(peer,[]):
		_world._carry.anchors.erase(id)
		var item: RigidBody3D = _world._held_item(id)
		if item:
			item.show()
			item.position = at
			item.collision_layer = 2
			item.freeze = not _world.resources.authoritative
	pockets.erase(peer)
	active_slots.erase(peer)

## The active slot of a peer.
func active(peer: int) -> int:
	return int(active_slots.get(peer, 0))

## Host: swaps the item in hand with inventory slot `index`.
func select(peer: int, index: int) -> void:
	var selected: int = int(active_slots.get(peer,0))
	var current: String = _world.held.get(peer,"")
	if selected == index or current.begins_with(RouteRescue.PREFIX) or current.begins_with("course/"):
		return
	_world._actions.actions.erase(peer)
	var slots: Array = pockets.get(peer,["","",""])
	slots[selected] = current
	var next: String = slots[index]
	slots[index] = ""
	pockets[peer] = slots
	active_slots[peer] = index
	if next.is_empty() or not _world._held_item(next):
		_world.held.erase(peer)
	else:
		_world.held[peer] = next
		var item: RigidBody3D = _world._held_item(next)
		item.freeze = true
		item.collision_layer = 0
	sync_visibility()

## Items in hands or pockets, which the course must not recover.
func protected_items() -> Dictionary:
	var protected := _world.held.duplicate()
	for peer in pockets:
		for id in pockets[peer]:
			if not String(id).is_empty():
				protected[id] = id
	return protected

## Hides pocketed items and the medkits in use by a field rescue; shows the rest again.
func sync_visibility() -> void:
	var hidden: Dictionary = {}
	for slots in pockets.values():
		for id in slots:
			if not String(id).is_empty():
				hidden[id] = true
	for attempt: Array in _world._field_rescue.attempts.values():
		hidden[attempt[2]] = true
	for id in _hidden:
		if id not in hidden and _world.resources.active.has(id) and not _world.resources.equipment_spent(id):
			_world.resources.active[id].show()
	for id in hidden:
		if _world.resources.active.has(id):
			_world.resources.active[id].hide()
	_hidden = hidden

## Item kinds a player has stowed in the inventory slots they are not holding.
func stowed_kinds(peer: int) -> Array:
	var kinds: Array = []
	var slots: Array = pockets.get(peer, [])
	var active: int = int(active_slots.get(peer, 0))
	for index in slots.size():
		var id: String = slots[index]
		if index == active or id.is_empty() or id.begins_with(RouteRescue.PREFIX):
			continue
		var item: RigidBody3D = _world._held_item(id)
		if item:
			kinds.append(RouteWeapons.kind(item))
	return kinds

## Item kinds in the three slots, the active one being whatever is in the hands.
func kinds(peer: int) -> PackedStringArray:
	var kinds: PackedStringArray = PackedStringArray(["", "", ""])
	var slots: Array = pockets.get(peer, ["", "", ""])
	for index in kinds.size():
		var id: String = _world.held.get(peer, "") if index == int(active_slots.get(peer, 0)) else slots[index]
		var item := _world._held_item(id) if not id.is_empty() and not id.begins_with(RouteRescue.PREFIX) else null
		kinds[index] = RouteWeapons.kind(item) if item else ""
	return kinds

func names(peer: int) -> PackedStringArray:
	var labels: PackedStringArray = PackedStringArray(["","",""])
	var slots: Array = pockets.get(peer,["","",""])
	for index in labels.size():
		var id: String = _world.held.get(peer,"") if index == int(active_slots.get(peer,0)) else slots[index]
		labels[index] = "Напарник" if id.begins_with(RouteRescue.PREFIX) else _world.resources.item_name(id)
	return labels
