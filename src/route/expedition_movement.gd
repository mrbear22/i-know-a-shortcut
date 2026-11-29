class_name ExpeditionMovement extends RefCounted

const WALK := 4.9
const RUN := 7.8
const JUMP_SPEED := 5.1
const GRAVITY := 16.0
const JUMP_COST := 0.18

var stamina := 1.0
var exhausted := false
var running := false
var recovery := 0.0
var queued_jump := 0.0

func step(body: CharacterBody3D, input: Vector3, sprint: bool, flow: float, delta: float) -> void:
	var flooded := flow > 0.0
	var grounded := body.is_on_floor()
	var moving := input.length_squared() > 0.04
	if exhausted and stamina >= 0.26:
		exhausted = false
	running = sprint and moving and not exhausted and not flooded and grounded
	if running:
		spend(0.22 * delta)
	elif recovery <= 0.0 and grounded:
		stamina = minf(1.0, stamina + (0.11 if moving else 0.16) * delta)
	recovery = maxf(0.0, recovery - delta)
	var velocity := input * (RUN if running else WALK)
	if flooded:
		velocity = velocity * 0.75 + Vector3.LEFT * flow
	var acceleration := 29.0 if grounded else 9.0
	body.velocity.x = move_toward(body.velocity.x, velocity.x, acceleration * delta)
	body.velocity.z = move_toward(body.velocity.z, velocity.z, acceleration * delta)
	body.velocity.y = body.velocity.y - GRAVITY * delta if not grounded else -0.4
	if queued_jump > 0.0 and grounded and not flooded and stamina >= JUMP_COST:
		body.velocity.y = JUMP_SPEED
		spend(JUMP_COST)
		queued_jump = 0.0
	queued_jump = maxf(0.0, queued_jump - delta)

func spend(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	recovery = 0.78
	exhausted = exhausted or stamina <= 0.0

func snapshot(body: CharacterBody3D) -> Array:
	return [snappedf(stamina, 0.01), running, body.velocity, body.is_on_floor()]

func receive(data: Array, body: CharacterBody3D) -> void:
	stamina = data[0]
	running = data[1]
	body.velocity = data[2]
