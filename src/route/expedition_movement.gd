class_name ExpeditionMovement extends RefCounted

const WALK: float = 4.9
const RUN: float = 7.8
const CROUCH: float = 2.4
## A jump peaks at JUMP_SPEED² / (2 * GRAVITY) ≈ 0.86 m after ~0.30 s, then falls back
## under FALL_GRAVITY in ~0.23 s: a quick, snappy hop instead of a slow float.
const JUMP_SPEED: float = 5.9
const GRAVITY: float = 20.0
const FALL_GRAVITY: float = 31.0
const MAX_FALL_SPEED: float = 24.0
## Grace after walking off an edge in which a jump still counts as from the ground.
const COYOTE_TIME: float = 0.1
const GROUND_ACCELERATION: float = 42.0
const AIR_ACCELERATION: float = 15.0

var stamina: float = 1.0
var exhausted: bool = false
var running: bool = false
var recovery: float = 0.0
var queued_jump: float = 0.0
var crouching: bool = false
var air_time: float = 0.0
var _prop_lift_serial: int = 0

static func is_supported(body: CharacterBody3D) -> bool:
	return body.is_on_floor() and body.velocity.y <= 0.0

func step(body: CharacterBody3D, input: Vector3, sprint: bool, flow: float, delta: float, crouch: bool = false, footing: float = 1.0, can_jump: bool = true) -> void:
	var flooded := flow > 0.0
	var grounded: bool = is_supported(body)
	var moving := input.length_squared() > 0.04
	if exhausted and stamina >= 0.26:
		exhausted = false
	crouching = crouch and not flooded
	running = sprint and moving and not exhausted and not flooded and grounded and not crouching and is_equal_approx(footing, 1.0)
	if running:
		spend(0.22 * delta)
	elif recovery <= 0.0 and grounded:
		stamina = minf(1.0, stamina + (0.11 if moving else 0.16) * delta)
	recovery = maxf(0.0, recovery - delta)
	var velocity := input * (RUN if running else (CROUCH if crouching else WALK)) * footing
	if flooded:
		velocity = velocity * 0.75 + Vector3.LEFT * flow
	var acceleration := GROUND_ACCELERATION if grounded else AIR_ACCELERATION
	body.velocity.x = move_toward(body.velocity.x, velocity.x, acceleration * delta)
	body.velocity.z = move_toward(body.velocity.z, velocity.z, acceleration * delta)
	air_time = 0.0 if grounded else air_time + delta
	if grounded:
		body.velocity.y = -0.4
	else:
		body.velocity.y = maxf(body.velocity.y - (GRAVITY if body.velocity.y > 0.0 else FALL_GRAVITY) * delta, -MAX_FALL_SPEED)
	if can_jump and queued_jump > 0.0 and air_time < COYOTE_TIME and not flooded and not crouching:
		body.velocity.y = JUMP_SPEED
		queued_jump = 0.0
		air_time = COYOTE_TIME
	queued_jump = maxf(0.0, queued_jump - delta)

## CharacterBody3D moves kinematically, so the host supplies its weight and normal contact impulse.
func resolve_prop_footing(walker: CharacterBody3D, item: RigidBody3D, contact: KinematicCollision3D, approach: Vector3, mass: float) -> void:
	var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(item.get_rid())
	if state == null:
		return
	var normal: Vector3 = contact.get_normal()
	var offset: Vector3 = contact.get_position() - item.global_position
	var arm: Vector3 = offset - state.center_of_mass
	var surface: Vector3 = state.linear_velocity + state.angular_velocity.cross(arm)
	var approach_speed: float = approach.dot(normal)
	var closing_speed: float = surface.dot(normal) - approach_speed
	if closing_speed > 0.0:
		var rotation: Vector3 = arm.cross(normal)
		var inverse_mass: float = 1.0 / mass + state.inverse_mass + rotation.dot(state.inverse_inertia_tensor * rotation)
		var impulse: float = closing_speed / inverse_mass
		item.apply_impulse(-normal * impulse, offset)
		var lift: float = (approach_speed + impulse / mass) * normal.y
		if lift > 0.0:
			if walker.velocity.y <= 0.0:
				_prop_lift_serial += 1
			walker.velocity.y = maxf(walker.velocity.y, lift)
			return
	var gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	item.apply_force(-normal * mass * gravity * normal.y, offset)

func spend(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	recovery = 0.78
	exhausted = exhausted or stamina <= 0.0

func snapshot(body: CharacterBody3D) -> Array:
	return [snappedf(stamina, 0.01), running, body.velocity, is_supported(body), crouching, _prop_lift_serial]

func receive_prop_lift(data: Array, body: CharacterBody3D) -> void:
	var serial: int = int(data[5])
	if serial > _prop_lift_serial:
		_prop_lift_serial = serial
		var velocity: Vector3 = data[2]
		if velocity.y > body.velocity.y and velocity.y > 0.0:
			body.velocity.y = velocity.y

func receive(data: Array, body: CharacterBody3D) -> void:
	stamina = data[0]
	running = data[1]
	body.velocity = data[2]
	crouching = data.size() > 4 and bool(data[4])
	_prop_lift_serial = maxi(_prop_lift_serial, int(data[5]))
