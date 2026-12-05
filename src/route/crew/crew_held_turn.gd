extends RefCounted
## The local player's hold on the item in their hands: how it is turned and how far it is
## held out. The mouse buttons turn it, the wheel moves it nearer or farther, the middle
## button straightens it.
##
## State: `item` is the held id the hold belongs to; `angles` and `reach` are sent with every
## input; `_remainder` is mouse travel not yet turned into a 15° step while Ctrl snaps.
## Lifetime: one per world. It resets whenever the local hands change item (`sync`).
## Dependencies: reads `CrewWorld.held`, the held body and carry anchors.
## Authority: local input only. The host applies `angles` and `reach` from the input it receives.

var item: String = ""
var angles: Vector3 = Vector3.ZERO
var reach: float = 0.0
var _remainder: Vector3 = Vector3.ZERO
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

## Reset the hold when the peer's hands no longer carry the item it was set for.
func sync(peer: int) -> void:
	var current: String = _world.held.get(peer, "")
	if current == item:
		return
	if not Net.is_server() and not item.is_empty():
		var previous: RigidBody3D = _world._held_item(item)
		if previous:
			previous.remove_meta(ExpeditionGrip.CLEAR_CARRY)
			previous.remove_meta(ExpeditionGrip.PLACEMENT_CARRY)
	item = current
	angles = Vector3.ZERO
	reach = 0.0
	_remainder = Vector3.ZERO

func can_turn(peer: int) -> bool:
	if item.is_empty() or _world._holds_camera(peer):
		return false
	return RouteWeapons.can_rotate(_world._held_item(item), item)

static func turning() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

func straighten() -> void:
	angles = Vector3.ZERO
	_remainder = Vector3.ZERO

## The wheel always moves the item away (up) or closer (down), even while turning it.
func extend(direction: float) -> void:
	var body: RigidBody3D = _world._held_item(item)
	if ExpeditionGrip.placeable(body):
		var anchor: Variant = _world._carry.anchors.get(item)
		var span: float = ExpeditionGrip.overhead_span(body, anchor) if anchor is Transform3D else 0.0
		reach = ExpeditionGrip.held_reach(reach + direction * 0.09, span)
	else:
		reach = clampf(reach + direction * 0.18, CrewWorld.MIN_CARRY_REACH, CrewWorld.MAX_CARRY_REACH)

## Turn around the hold point about the player's axes, however the item lies: up for
## turning, right for tipping toward or away. Ctrl turns in 15° steps.
func turn(by: Vector3) -> void:
	var snapping: bool = Input.is_physical_key_pressed(KEY_CTRL)
	if snapping:
		var step: float = deg_to_rad(15.0)
		_remainder += by
		# Whole steps only, toward zero, so a slow drag still advances one step at a time.
		by = Vector3(float(int(_remainder.x / step)), float(int(_remainder.y / step)), float(int(_remainder.z / step))) * step
		_remainder -= by
	else:
		_remainder = Vector3.ZERO
	# The held pose is facing * angles * grip, so a turn applied before the angles is in the
	# player's frame.
	var turned: Basis = Basis(Vector3.UP, by.y) * Basis(Vector3.RIGHT, by.x)
	angles = (turned * Basis.from_euler(angles)).orthonormalized().get_euler()
