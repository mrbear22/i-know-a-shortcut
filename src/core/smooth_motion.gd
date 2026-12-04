class_name SmoothMotion extends RefCounted
## Bodies, props and vehicles move on the fixed physics tick. While a 3D scene is open,
## physics interpolation draws them between ticks, so motion stays smooth on displays
## faster than the tick rate. Anything posed or placed every rendered frame (character
## models, cameras, HUDs) opts out with PHYSICS_INTERPOLATION_MODE_OFF.

## How many open scenes want interpolation: a closing route must not turn it off under
## the camp that replaces it.
static var _users: int = 0

static func enable(tree: SceneTree) -> void:
	_users += 1
	tree.physics_interpolation = true
	Engine.physics_jitter_fix = 0.0
	if not tree.node_added.is_connected(_settle_new_node):
		tree.node_added.connect(_settle_new_node)

static func disable(tree: SceneTree) -> void:
	_users = maxi(0, _users - 1)
	if _users > 0:
		return
	if tree.node_added.is_connected(_settle_new_node):
		tree.node_added.disconnect(_settle_new_node)
	tree.physics_interpolation = bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))
	Engine.physics_jitter_fix = float(ProjectSettings.get_setting("physics/common/physics_jitter_fix", 0.5))

## A node spawned during play is placed after it enters the tree; start its interpolation
## from where it ends up this frame, or it is drawn sliding in from the world origin.
static func _settle_new_node(node: Node) -> void:
	if node is Node3D:
		_reset.call_deferred(node)

static func _reset(node: Node) -> void:
	if is_instance_valid(node) and node.is_inside_tree():
		node.reset_physics_interpolation()
