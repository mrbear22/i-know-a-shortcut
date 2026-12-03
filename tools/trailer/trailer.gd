extends Node
## Scripted comedy trailer. Runs a real route with bot "players" driven through the
## same host commands as people, plus a director camera, captions and post effects.
## Render: Godot --path . --write-movie OUT.avi --fixed-fps 30 res://tools/trailer/trailer.tscn

const FPS: float = 30.0
const PREROLL: float = 2.0
## Soundtrack: Topher Mohr and Alex Elena - Proctor (about 137 BPM), mixed from its start at the
## end of the preroll. ORIGIN is a downbeat in trailer time.
const BEAT: float = 0.438
const ORIGIN: float = 0.226
const BAR: float = BEAT * 4.0
const LENGTH_BARS: int = 29
const SEED: int = 4242
const A: int = -2
const B: int = -3
const C: int = -4
const D: int = -5
const CREW: Array[int] = [A, B, C, D]
const NAMES: Dictionary = {A: "Bob_KnowsTheWay", B: "xX_Tolik_Xx", C: "MomSaidItsOk", D: "slap_pro"}
const LOOKS: Dictionary = {
	A: {"body": "man1", "hat": "pith", "bandana": "red", "shirt": "khaki", "pants": "khaki_cargo", "glasses": "none", "skin": "s0"},
	B: {"body": "man3", "hat": "cap", "bandana": "skull", "shirt": "hawaii", "pants": "green_shorts", "glasses": "sun", "skin": "s1"},
	C: {"body": "man4", "hat": "bucket", "bandana": "orange", "shirt": "raincoat", "pants": "brown_shorts", "glasses": "round", "skin": "s2"},
	D: {"body": "man5", "hat": "ranger", "bandana": "blue", "shirt": "hoodie", "pants": "dark", "glasses": "none", "skin": "s3"},
}
const LOADOUT: Dictionary = {"shotgun": 1, "revolver": 1, "hatchet": 1, "binoculars": 1, "camera": 1, "banana": 2, "meat": 1, "airhorn": 1, "medkit": 3}

var journey: RouteJourney
var cam: Camera3D
var fx: ShaderMaterial
var caption: Label
var title_root: Control
var title_lines: Array[Label] = []
var letterbox: Array[ColorRect] = []
var now: float = -PREROLL
var frame: int = 0
var shots: Array[Dictionary] = []
var shot: Dictionary = {}
var shot_start: float = 0.0
var cues: Array = []
## Planks laid as a ramp, with where they lay before: [plank, transform, freeze].
var _ramp: Array = []
var bots: Dictionary = {}
var trauma: float = 0.0
var aberration: float = 0.0
var flash: float = 0.0
var caption_at: float = -99.0
var caption_until: float = -99.0
var title_at: Array[float] = [999.0, 999.0, 999.0, 999.0]
var noise: FastNoiseLite = FastNoiseLite.new()
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_basis: Basis = Basis.IDENTITY
var _smooth_pos: Vector3 = Vector3.INF
var _smooth_look: Vector3 = Vector3.INF
var _slowmo: Array = []
var _near: float = 0.05
var rec_until: float = -1.0
var rec: Control
var rec_label: Label
var _hidden_hats: Array[Node3D] = []
var _headless: Array[PlayerModel] = []
var _rim: float = 4.4
## The item currently in flight, for cameras that chase it.
var flying: RigidBody3D

func end_journey() -> void:
	pass

func share_clip(_clip: Variant) -> void:
	pass

func _ready() -> void:
	process_physics_priority = -100
	process_priority = 100
	rng.seed = 77
	noise.frequency = 1.6
	Net.host(24991)
	journey = RouteJourney.new()
	journey.name = "Journey"
	add_child(journey)
	journey.setup((load("res://src/route/jungle_shortcut.tscn") as PackedScene).instantiate() as Node3D, SEED, LOADOUT, 1)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for label: Node in journey.find_children("Marker", "Label3D", true, false):
		(label as Label3D).visible = false
	for child: Node in journey.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
	# The host's own explorer sits out; the crew below is all bots.
	journey.walkers[1] = false
	(journey._peers[1] as Node3D).position = Vector3(0.0, -40.0, 80.0)
	for index: int in CREW.size():
		var peer: int = CREW[index]
		journey._spawn_walker(peer, CosmeticDB.sanitize(LOOKS[peer]), journey._spawn_position(index))
		var tag: Node3D = journey._player_tags.get(peer)
		if tag:
			var nickname: Label3D = tag.get_node("Nickname")
			nickname.text = NAMES[peer]
			nickname.pixel_size = 0.0024
		bots[peer] = _fresh_state(0.0)
	cam = Camera3D.new()
	cam.far = 300.0
	add_child(cam)
	cam.current = true
	_build_overlay()
	_build_shots()

func _fresh_state(yaw: float) -> Dictionary:
	return {"mode": "idle", "target": Vector3.ZERO, "yaw": yaw, "sprint": false, "crouch": false, "aim": 0, "pitch": 0.0,
		"swing": RouteWeapons.SWING_REST, "next": 0.0, "tap": Vector2.ZERO, "tap_until": -1.0, "crouch_until": -1.0,
		"rate": 5.0, "face": Vector3.INF, "follow": 0, "fidget": true}

# --- Overlay ---------------------------------------------------------------

func _build_overlay() -> void:
	var post := CanvasLayer.new()
	post.layer = 50
	add_child(post)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx = ShaderMaterial.new()
	fx.shader = load("res://tools/trailer/trailer_fx.gdshader")
	rect.material = fx
	post.add_child(rect)
	var ui := CanvasLayer.new()
	ui.layer = 60
	add_child(ui)
	for top: bool in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 1.0
		bar.anchor_bottom = 0.0 if top else 1.0
		ui.add_child(bar)
		letterbox.append(bar)
	var font: Font = UIK.display()
	caption = Label.new()
	caption.add_theme_font_override("font", font)
	caption.add_theme_font_size_override("font_size", 84)
	caption.add_theme_color_override("font_color", Color("ffd84a"))
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 22)
	caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	caption.add_theme_constant_override("shadow_offset_y", 7)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.anchor_left = 0.0
	caption.anchor_right = 1.0
	caption.anchor_top = 0.70
	caption.anchor_bottom = 0.86
	ui.add_child(caption)
	rec = Control.new()
	rec.set_anchors_preset(Control.PRESET_FULL_RECT)
	rec.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rec.visible = false
	ui.add_child(rec)
	var frame_rect := ReferenceRect.new()
	frame_rect.editor_only = false
	frame_rect.border_color = Color(1, 1, 1, 0.85)
	frame_rect.border_width = 4.0
	frame_rect.anchor_left = 0.04
	frame_rect.anchor_right = 0.96
	frame_rect.anchor_top = 0.15
	frame_rect.anchor_bottom = 0.85
	rec.add_child(frame_rect)
	rec_label = Label.new()
	rec_label.add_theme_font_override("font", font)
	rec_label.add_theme_font_size_override("font_size", 44)
	rec_label.add_theme_color_override("font_color", Color("ff3b30"))
	rec_label.add_theme_color_override("font_outline_color", Color.BLACK)
	rec_label.add_theme_constant_override("outline_size", 10)
	rec_label.anchor_left = 0.065
	rec_label.anchor_top = 0.17
	rec.add_child(rec_label)
	title_root = Control.new()
	title_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(title_root)
	var specs: Array = [["I KNOW A", 120, UIK.ORANGE, 0.20, 0.38], ["SHORTCUT!", 168, UIK.CREAM, 0.33, 0.58],
		["Play with friends. Or against them.", 46, Color.WHITE, 0.62, 0.70], ["COMING SOON", 64, Color("ffd84a"), 0.74, 0.86]]
	for spec: Array in specs:
		var line := Label.new()
		line.text = spec[0]
		line.add_theme_font_override("font", font)
		line.add_theme_font_size_override("font_size", spec[1])
		line.add_theme_color_override("font_color", spec[2])
		line.add_theme_color_override("font_outline_color", Color("1d140c"))
		line.add_theme_constant_override("outline_size", 26 if int(spec[1]) > 100 else 14)
		line.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
		line.add_theme_constant_override("shadow_offset_y", 9)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.anchor_right = 1.0
		line.anchor_top = spec[3]
		line.anchor_bottom = spec[4]
		line.visible = false
		title_root.add_child(line)
		title_lines.append(line)

func say(text: String, hold: float = 3.0) -> void:
	caption.text = text
	caption_at = now
	caption_until = now + hold

func kick(amount: float, flash_amount: float = 0.0) -> void:
	trauma = minf(trauma + amount, 1.0)
	aberration = maxf(aberration, amount * 2.2)
	flash = maxf(flash, flash_amount)

# --- Timeline helpers ------------------------------------------------------

static func bar(index: float) -> float:
	return ORIGIN + index * BAR

static func beat(index: float) -> float:
	return ORIGIN + index * BEAT

func at(time: float, action: Callable) -> void:
	cues.append([time, action])
	cues.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))

func slowmo(from: float, to: float, scale: float) -> void:
	_slowmo.append([from, to, scale])

func shot_add(from_bar: float, to_bar: float, setup: Callable, view: Callable, extra: Dictionary = {}) -> void:
	var entry: Dictionary = {"from": bar(from_bar), "to": bar(to_bar), "setup": setup, "view": view, "smooth": 0.0, "box": 0.105}
	entry.merge(extra, true)
	shots.append(entry)

# --- World helpers ---------------------------------------------------------

func body(peer: int) -> CharacterBody3D:
	return journey._peers[peer]

func down(peer: int) -> bool:
	return journey.rescue.down(peer)

func ground(x: float, z: float) -> Vector3:
	var space: PhysicsDirectSpaceState3D = journey.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 40.0, z), Vector3(x, -30.0, z), 1))
	return Vector3(x, 0.0, z) if hit.is_empty() else (hit["position"] as Vector3) + Vector3.UP * 0.06

func segment(peer: int, part: String) -> Vector3:
	var downed: RigidBody3D = journey.rescue.bodies.get(peer)
	if downed:
		var limb: RigidBody3D = RouteRescue.ragdoll(downed).drag_segment(part)
		return (limb if limb else downed).global_position
	return body(peer).global_position + Vector3.UP * (1.55 if part == "head" else 1.1)

func chest(peer: int) -> Vector3:
	return segment(peer, "chest")

func head(peer: int) -> Vector3:
	return segment(peer, "head")

static func yaw_to(from: Vector3, to: Vector3) -> float:
	var d: Vector3 = to - from
	return atan2(-d.x, -d.z)

func stage(peer: int, where: Vector3, yaw: float, exact: bool = false) -> void:
	journey._drop(peer)
	journey._release_handhold(peer)
	for table: Dictionary in [journey._prop_actions, journey._slaps, journey._field_rescues, journey._catch_requests, journey._stunned, journey._drags]:
		table.erase(peer)
	var spot: Vector3 = where if exact else ground(where.x, where.z)
	if down(peer) or not journey.walkers.get(peer, false):
		journey._revive_at(peer, spot, RouteJourney.MAX_HEALTH)
	var player: CharacterBody3D = body(peer)
	player.rotation = Vector3(0.0, yaw, 0.0)
	journey._restore_walking_pose(player, spot)
	journey._movement[peer] = ExpeditionMovement.new()
	journey.health[peer] = RouteJourney.MAX_HEALTH
	bots[peer] = _fresh_state(yaw)

func mode(peer: int, name: String, extra: Dictionary = {}) -> void:
	var state: Dictionary = bots[peer]
	state["mode"] = name
	state.merge(extra, true)

func give(peer: int, kind: String) -> void:
	var id: String = "gear/%s/0" % kind
	for unit: int in 5:
		var key: String = "gear/%s/%d" % [kind, unit]
		if journey.resources.active.has(key) and not journey.resources.equipment_spent(key) and journey.held.find_key(key) == null:
			id = key
			break
	var item: RigidBody3D = journey.resources.active.get(id)
	if not item:
		push_warning("trailer: no item " + id)
		return
	var holder: Variant = journey.held.find_key(id)
	if holder != null:
		journey._drop(int(holder))
	journey._drop(peer)
	item.global_position = body(peer).global_position + Vector3.UP * 1.0
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.freeze = true
	item.collision_layer = 0
	journey.held[peer] = id

func knock(peer: int, force: Vector3) -> void:
	if not down(peer):
		journey._knock_out(peer, force)

## Flies right behind a thrown item into the face it hits, then hangs over the fall.
func chase_throw(victim: int) -> Array:
	if is_instance_valid(flying) and not down(victim) and flying.linear_velocity.length() > 2.0:
		var heading: Vector3 = flying.linear_velocity.normalized()
		var behind: Vector3 = flying.global_position - heading * 1.1 + Vector3.UP * 0.3
		bots[victim]["chase_eye"] = behind
		return [behind, flying.global_position + heading * 2.0, 58.0]
	var c: Vector3 = chest(victim)
	return [bots[victim].get("chase_eye", c + Vector3(-1.5, 1.0, 1.5)), c, 50.0]

## Rides alongside a thrown item, then settles on the person it hits.
func follow_throw(victim: int, u: float) -> Array:
	var target: Vector3 = chest(victim)
	var where: Vector3 = flying.global_position if is_instance_valid(flying) and not down(victim) else target
	var mid: Vector3 = where.lerp(target, 0.5)
	# Stay on the open side of the clearing, clear of the gear stall.
	var eye: Vector3 = mid + Vector3(-0.8, 1.2, 3.0)
	eye.x = minf(eye.x, 1.6)
	return [eye, mid, 48.0]

## Calls the strike the moment the thrown friend has bowled over a pin.
func strike(pins: Array) -> void:
	for pin: int in pins:
		if down(pin) and not bool(bots[pin].get("struck", false)):
			for other: int in pins:
				bots[other]["struck"] = true
			print("trailer: strike at ", snappedf(now, 0.01))
			say("STRIKE!", BAR)
			kick(0.5, 0.2)
			slowmo(now, now + 0.8, 0.35)
			return

## Keeps offering a hand from the rim until the jumping friend is caught.
func pull_up(helper: int, climber: int) -> void:
	if journey._pulling.has(helper) or not journey.walkers.get(climber, false) or journey._peers[helper].position.y - journey._peers[climber].position.y < 0.42:
		return
	journey.command(helper, "carry", RouteJourney.ALLY_TARGET + str(climber))
	if journey._pulling.has(helper):
		print("trailer: pull-up caught at ", snappedf(now, 0.01))
		mode(climber, "idle")

## Lays the course's planks side by side as a ramp from `tip` (in the water) up the bank.
## Returns the thickness of a plank.
func lay_ramp(tip: Vector3, toward: Vector3) -> float:
	var along: Vector3 = (toward - tip).normalized()
	var side: Vector3 = along.cross(Vector3.UP).normalized()
	var thickness: float = 0.15
	var laid: int = 0
	for key: Variant in journey.resources.active.keys():
		var plank: RigidBody3D = journey.resources.active[key]
		if laid >= 2 or String(plank.get_meta("kind", "")) != "plank" or journey.held.find_key(key) != null:
			continue
		var size: Vector3 = plank.get_meta("grip_dimensions", Vector3(0.93, 0.15, 6.0))
		var center: Vector3 = tip + along * size.z * 0.5 + side * (laid - 0.5) * size.x + Vector3.UP * size.y * 0.5
		_ramp.append([plank, plank.global_transform, plank.freeze])
		plank.global_transform = Transform3D(Basis.looking_at(along, Vector3.UP), center)
		plank.linear_velocity = Vector3.ZERO
		plank.angular_velocity = Vector3.ZERO
		plank.freeze = true
		thickness = size.y
		laid += 1
	return thickness

## Puts the ramp's planks back where the course had them.
func clear_ramp() -> void:
	for entry: Array in _ramp:
		var plank: RigidBody3D = entry[0]
		if is_instance_valid(plank):
			plank.global_transform = entry[1]
			plank.freeze = entry[2]
	_ramp.clear()

## Slaps the friend just hauled over the rim as soon as they are back on their feet.
func wake_up_slap(attacker: int, victim: int) -> void:
	var getting_up: Array = journey._prop_actions.get(victim, [""])
	if bool(bots[victim].get("woken", false)) or not journey.walkers.get(victim, false) or journey._slaps.has(attacker) or getting_up[0] == "get_up":
		return
	slap(attacker, victim)
	print("trailer: wake-up slap at ", snappedf(now, 0.01))
	bots[victim]["face"] = head(attacker)
	if journey._slaps.has(attacker):
		bots[victim]["woken"] = true
		at(now + 0.23, func() -> void: kick(0.45, 0.15))
		slowmo(now + 0.15, now + 0.75, 0.4)

func slap(attacker: int, victim: int) -> void:
	journey.command(attacker, "slap", str(victim))

func toss_grab(thrower: int, victim: int) -> void:
	journey.command(thrower, "carry", RouteJourney.ALLY_TARGET + str(victim))

func toss_release(thrower: int, yaw: float) -> void:
	var target: Vector3 = body(thrower).global_position - Basis(Vector3.UP, yaw).z * 6.0
	journey.command(thrower, "throw_release", "%f|%f,%f,%f" % [yaw, target.x, target.y, target.z])

func throw_item(thrower: int, target: Vector3) -> void:
	var yaw: float = yaw_to(body(thrower).global_position, target)
	bots[thrower]["yaw"] = yaw
	body(thrower).rotation.y = yaw
	journey.command(thrower, "throw_release", "%f|%f,%f,%f" % [yaw, target.x, target.y, target.z])

func aim_at(peer: int, target: Vector3) -> void:
	var eye: Vector3 = body(peer).global_position + Vector3.UP * journey._eye_height(peer)
	var d: Vector3 = target - eye
	bots[peer]["yaw"] = atan2(-d.x, -d.z)
	bots[peer]["pitch"] = atan2(d.y, Vector2(d.x, d.z).length())

func shoot(peer: int, victim: int) -> void:
	aim_at(peer, chest(victim))
	var state: Dictionary = bots[peer]
	journey._raises[peer] = 1.0
	journey.command(peer, "shoot", "%f,%f" % [state["yaw"], state["pitch"]])
	kick(0.55, 0.35)

# --- Bots ------------------------------------------------------------------

func _drive_bots(delta: float) -> void:
	for peer: int in bots:
		if not journey.walkers.get(peer, false):
			continue
		var state: Dictionary = bots[peer]
		var player: CharacterBody3D = body(peer)
		var motion := Vector2.ZERO
		var yaw: float = state["yaw"]
		var crouch: bool = bool(state["crouch"]) or now < float(state["crouch_until"])
		match String(state["mode"]):
			"goto", "follow":
				var target: Vector3 = state["target"]
				var stop: float = 0.4
				if state["mode"] == "follow":
					target = body(int(state["follow"])).global_position
					stop = 1.4
				var flat: Vector3 = (target - player.global_position) * Vector3(1, 0, 1)
				if flat.length() > stop:
					yaw = atan2(-flat.x, -flat.z)
					motion = Vector2(0.0, 1.0)
				elif state["mode"] == "goto":
					state["mode"] = "idle"
			"spin":
				yaw += float(state["rate"]) * delta
				motion = Vector2(0.0, 1.0)
			"adspam":
				motion = Vector2(signf(sin((now - ORIGIN) / BEAT * PI) + 0.001), 0.0)
			"jumpspam":
				if now >= float(state["next"]):
					journey.command(peer, "jump")
					state["next"] = now + rng.randf_range(0.42, 0.62)
			"idle":
				if bool(state["fidget"]) and now >= float(state["next"]):
					state["next"] = now + rng.randf_range(0.45, 1.5)
					match rng.randi_range(0, 5):
						0, 1:
							var turn: float = rng.randf_range(-2.2, 2.2)
							state["tap"] = Vector2(0.0, 1.0)
							state["tap_yaw"] = yaw + turn
							state["tap_until"] = now + 0.10
						2, 3:
							journey.command(peer, "jump")
						4:
							state["tap"] = Vector2(rng.randf_range(-1, 1), 0.0).normalized()
							state["tap_yaw"] = yaw
							state["tap_until"] = now + 0.25
				if now < float(state["tap_until"]):
					motion = state["tap"]
					yaw = float(state.get("tap_yaw", yaw))
		var face: Vector3 = state["face"]
		if face.is_finite() and motion == Vector2.ZERO:
			var want: float = yaw_to(player.global_position, face)
			player.rotation.y = lerp_angle(player.rotation.y, want, 1.0 - exp(-delta * 9.0))
			yaw = want
		state["yaw"] = yaw
		journey._inputs[peer] = [motion, wrapf(yaw, -PI, PI), journey._physics_clock, bool(state["sprint"]), Vector3.ZERO, "", crouch, 0,
			int(state["aim"]), clampf(float(state["pitch"]), -1.1, 0.6), state["swing"], 0.0]

# --- Frame loop ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var real_delta: float = delta / maxf(Engine.time_scale, 0.001)
	if now < 0.0:
		for peer: int in bots:
			journey._inputs[peer] = [Vector2.ZERO, 0.0, journey._physics_clock, false, Vector3.ZERO, "", false, 0, 0, 0.0, RouteWeapons.SWING_REST, 0.0]
	var index: int = -1
	for i: int in shots.size():
		if now >= float(shots[i]["from"]) - 0.0001:
			index = i
	if index >= 0 and shots[index] != shot:
		shot = shots[index]
		shot_start = float(shot["from"])
		_smooth_pos = Vector3.INF
		(shot["setup"] as Callable).call()
	while not cues.is_empty() and float(cues[0][0]) <= now:
		var cue: Array = cues.pop_front()
		(cue[1] as Callable).call()
	_drive_bots(real_delta)

func _process(delta: float) -> void:
	frame += 1
	for peer: int in CREW:
		if down(peer) != bool(bots[peer].get("was_down", false)):
			bots[peer]["was_down"] = down(peer)
			print("trailer: %s %s at %.2f" % [NAMES[peer], "down" if down(peer) else "up", now])
	now = float(frame) / FPS - PREROLL
	var step: float = 1.0 / FPS
	var scale: float = 1.0
	for window: Array in _slowmo:
		if now >= float(window[0]) and now < float(window[1]):
			scale = float(window[2])
	Engine.time_scale = scale
	if now >= bar(LENGTH_BARS) + 2.6:
		get_tree().quit()
		return
	_update_camera(step)
	_update_overlay(step)

func _update_camera(step: float) -> void:
	if "--map" in OS.get_cmdline_user_args() and frame == 5:
		var rows: PackedStringArray = []
		for zi: int in range(14, -18, -1):
			var row: String = "%4d " % zi
			for xi: int in range(-7, 8):
				var space: PhysicsDirectSpaceState3D = journey.get_world_3d().direct_space_state
				var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(xi, 12.0, zi), Vector3(xi, -30.0, zi), 1))
				row += ("%5.1f" % (hit["position"] as Vector3).y) if not hit.is_empty() else "   --"
			rows.append(row)
		print("\n".join(rows))
	if "--map" in OS.get_cmdline_user_args():
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 40.0
		cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI * 0.5, 0, 0)), Vector3(0, 40, 0))
		if now > 0.5:
			get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[1])
			get_tree().quit()
		return
	if shot.is_empty():
		cam.global_position = Vector3(0, 6, 20)
		cam.look_at(Vector3(0, 1, 0))
		return
	var u: float = now - shot_start
	_near = 0.05
	for hat: Node3D in _hidden_hats:
		if is_instance_valid(hat):
			hat.visible = true
	_hidden_hats.clear()
	for model: PlayerModel in _headless:
		model.set_headless(false)
	_headless.clear()
	var view: Array = (shot["view"] as Callable).call(u)
	var pos: Vector3 = view[0]
	var look: Vector3 = view[1]
	var fov: float = view[2] if view.size() > 2 else 55.0
	var roll: float = view[3] if view.size() > 3 else 0.0
	var smooth: float = float(shot["smooth"])
	if smooth > 0.0 and _smooth_pos.is_finite():
		var k: float = 1.0 - exp(-step * smooth)
		_smooth_pos = _smooth_pos.lerp(pos, k)
		_smooth_look = _smooth_look.lerp(look, k)
	else:
		_smooth_pos = pos
		_smooth_look = look
	if _near < 0.1:
		_smooth_pos = _keep_clear(_smooth_pos, float(shot.get("clearance", 2.2)))
	cam.fov = fov
	cam.near = _near
	cam.global_position = _smooth_pos
	if not _smooth_pos.is_equal_approx(_smooth_look):
		cam.look_at(_smooth_look, Vector3.UP)
	cam.rotate_object_local(Vector3.FORWARD, roll)
	# Handheld drift plus impact shake.
	var hand: float = float(shot.get("handheld", 0.25))
	var shake: float = trauma * trauma
	var t: float = now * 2.0
	cam.rotate_object_local(Vector3.RIGHT, noise.get_noise_2d(t, 10.0) * (0.012 * hand + 0.11 * shake))
	cam.rotate_object_local(Vector3.UP, noise.get_noise_2d(t, 40.0) * (0.014 * hand + 0.11 * shake))
	cam.rotate_object_local(Vector3.FORWARD, noise.get_noise_2d(t, 70.0) * 0.09 * shake)
	cam.global_position += cam.global_basis * Vector3(noise.get_noise_2d(t * 3.0, 90.0), noise.get_noise_2d(t * 3.0, 120.0), 0.0) * 0.18 * shake
	trauma = maxf(0.0, trauma - step * 1.7)
	# Motion blur from the camera's own turn: whip pans smear on their own.
	var turn: Basis = _last_basis.inverse() * cam.global_basis
	var euler: Vector3 = turn.get_euler()
	_last_basis = cam.global_basis
	var blur := Vector2(-euler.y, euler.x) * 0.55
	if blur.length() > 0.12 or (frame <= 2):
		blur = Vector2.ZERO
	fx.set_shader_parameter("blur_dir", blur)
	# Name tags read like a real lobby from afar but would fill a close-up.
	for peer: int in journey._player_tags:
		var tag: Node3D = journey._player_tags[peer]
		if tag.visible and (_near > 0.1 or tag.global_position.distance_to(cam.global_position) < 4.2):
			tag.visible = false

func _update_overlay(step: float) -> void:
	aberration = move_toward(aberration, 0.0, step * 4.0)
	flash = move_toward(flash, 0.0, step * 3.2)
	fx.set_shader_parameter("aberration", aberration)
	fx.set_shader_parameter("flash", flash)
	var fade: float = 1.0
	if now >= 0.0:
		fade = 1.0 - smoothstep(0.0, ORIGIN + 0.05, now)
	fade = maxf(fade, smoothstep(bar(LENGTH_BARS) + 0.4, bar(LENGTH_BARS) + 2.2, now))
	fx.set_shader_parameter("fade", fade)
	fx.set_shader_parameter("zoom_blur", float(shot.get("zoom_blur", 0.0)) if not shot.is_empty() else 0.0)
	var height: float = caption.get_viewport_rect().size.y
	var box: float = float(shot.get("box", 0.105)) if not shot.is_empty() else 0.105
	letterbox[0].offset_bottom = height * box
	letterbox[1].offset_top = -height * box
	rec.visible = now < rec_until
	if rec.visible:
		rec_label.text = ("●" if fmod(now, 0.9) < 0.6 else "  ") + " REC  00:0%d" % int(fmod(now, 10.0))
	var u: float = now - caption_at
	caption.visible = now >= caption_at and now < caption_until
	if caption.visible:
		caption.pivot_offset = caption.size * 0.5
		var grow: float = smoothstep(0.0, 0.07, u)
		var wobble: float = exp(-u * 7.0) * cos(u * 30.0)
		caption.scale = Vector2.ONE * (grow * (1.0 + 0.32 * wobble))
		caption.rotation = deg_to_rad(-2.0 + 3.5 * exp(-u * 5.0) * sin(u * 24.0))
		caption.modulate.a = 1.0 - smoothstep(caption_until - 0.15, caption_until, now)
	for i: int in title_lines.size():
		var line: Label = title_lines[i]
		var v: float = now - title_at[i]
		line.visible = v >= 0.0
		if line.visible:
			line.pivot_offset = line.size * 0.5
			var pop: float = smoothstep(0.0, 0.09, v) * (1.0 + 0.4 * exp(-v * 6.0) * cos(v * 26.0))
			line.scale = Vector2.ONE * pop
			line.rotation = deg_to_rad((-3.0 if i % 2 == 0 else 2.0) * (1.0 + 2.0 * exp(-v * 4.0)))

# --- Cameras ---------------------------------------------------------------

## Third-person cameras never come close enough for cloth seams to show.
func _keep_clear(pos: Vector3, clearance: float) -> Vector3:
	for peer: int in CREW:
		var from: Vector3 = body(peer).global_position + Vector3.UP * 0.3
		var to: Vector3 = body(peer).global_position + Vector3.UP * 1.6
		if down(peer):
			from = segment(peer, "chest")
			to = head(peer)
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(pos, from, to)
		var away: Vector3 = pos - closest
		if away.length() < clearance:
			pos = closest + (away.normalized() if away.length() > 0.01 else Vector3.UP) * clearance
	return pos

## The viewer's own hat brim would cover a first-person frame.
func hide_hats(peer: int) -> void:
	var models: Array[Node] = [body(peer).get_meta("visual", null)]
	var downed: RigidBody3D = journey.rescue.bodies.get(peer)
	if downed:
		models.append(RouteRescue.ragdoll(downed)._model)
	for model: Node in models:
		if not model:
			continue
		for hat: Node in model.find_children("Hat*", "Node3D", true, false):
			if (hat as Node3D).visible:
				(hat as Node3D).visible = false
				_hidden_hats.append(hat)

## The game's own first-person view: camera at the eyes, own head collapsed, hands in frame.
func first_person(peer: int) -> Array:
	var state: Dictionary = bots[peer]
	var player: CharacterBody3D = body(peer)
	var yaw: float = float(state["yaw"]) if int(state["aim"]) != 0 else player.rotation.y
	var eye: Vector3 = player.global_position + Vector3.UP * journey._eye_height(peer)
	var forward: Vector3 = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, float(state["pitch"])) * Vector3.FORWARD
	var model: PlayerModel = player.get_meta("visual", null)
	if model:
		model.set_headless(true)
		_headless.append(model)
	return [eye, eye + forward * 4.0, 68.0]

func tumble_eye(peer: int, watching: Vector3) -> Array:
	var pos: Vector3 = head(peer)
	var downed: RigidBody3D = journey.rescue.bodies.get(peer)
	var roll: float = 0.0
	if downed:
		roll = downed.global_basis.get_euler().z * 0.8
	_near = 0.3
	hide_hats(peer)
	return [pos, watching, 88.0, roll]

func orbit(center: Vector3, radius: float, height: float, angle: float) -> Vector3:
	return center + Vector3(sin(angle) * radius, height, cos(angle) * radius)

static func ramp(u: float, length: float) -> float:
	return smoothstep(0.0, 1.0, clampf(u / length, 0.0, 1.0))

func lift(where: Vector3, height: float) -> Vector3:
	return ground(where.x, where.z) + Vector3.UP * height

# --- Shots -----------------------------------------------------------------
# Layout: flat start clearing z 5..14 (y 0), a 2.5 m ledge at z 4.5, a plateau to
# z -4, the deep marsh z -5..-10, then the far bank.

func _build_shots() -> void:
	# 0: the expedition crew in all its glory.
	shot_add(0, 2, func() -> void:
		var row: Array[float] = [-2.2, -1.15, -0.1, 0.95]
		for i: int in CREW.size():
			stage(CREW[i], Vector3(row[i], 0, 10.6), 0.0)
		mode(B, "idle")
		mode(D, "jumpspam")
		bots[A]["fidget"] = false
		bots[A]["face"] = Vector3(-0.6, 1, 5.5)
		say("FOUR (IN)EXPERIENCED\nEXPLORERS", BAR - 0.05)
		at(bar(1), func() -> void: say("ONE BRILLIANT PLAN", BAR - 0.05); kick(0.25))
		at(bar(1) - 0.3, func() -> void:
			stage(C, Vector3(-0.1, 0, 10.6), 0.0)
			mode(D, "idle")
			bots[C]["face"] = Vector3(-0.6, 1, 5.5)),
		func(u: float) -> Array:
			var k: float = ramp(u, BAR)
			var pos: Vector3 = Vector3(-0.6, 1.45 - 0.2 * k, lerpf(6.6, 7.9, k))
			var look: Vector3 = Vector3(-0.6, 1.15, 10.6)
			if u > BAR:
				# Crash zoom onto the leader for the big idea.
				var z: float = ramp(u - BAR, 0.14)
				return [pos, look.lerp(head(A), z), lerpf(48.0, 25.0, z)]
			return [pos, look, lerpf(60.0, 50.0, k)]
	, {"handheld": 0.5})
	# 1: "I know a shortcut!" The leader is already up the 2.5 m wall and hauls a friend after him.
	shot_add(2, 4.5, func() -> void:
		var rim: float = 3.0
		while ground(-0.4, rim + 0.05).y > 2.0 and rim < 7.0:
			rim += 0.05
		stage(A, Vector3(-0.4, 0, rim - 0.3), PI)
		stage(B, Vector3(-0.4, 0, rim + 0.8), 0.0)
		_rim = rim
		stage(C, Vector3(-2.3, 0, rim + 0.9), 0.0)
		stage(D, Vector3(-3.3, 0, rim + 1.3), 0.0)
		for peer: int in CREW:
			bots[peer]["fidget"] = false
		say('"I KNOW A SHORTCUT!"', BAR - 0.05)
		kick(0.45, 0.15)
		mode(B, "jumpspam")
		mode(C, "jumpspam")
		mode(D, "jumpspam")
		at(bar(3), func() -> void: say("MUTUAL AID", BAR - 0.05))
		for n: int in 40:
			at(bar(3) + 0.05 + n * 0.05, func() -> void: wake_up_slap(A, B))
		for n: int in 60:
			at(bar(2) + 0.05 + n * 0.05, func() -> void: pull_up(A, B))
		at(bar(3) + 1.0, func() -> void: mode(C, "spin", {"rate": 7.0})),
		func(u: float) -> Array:
			if u > BAR + 0.45:
				# Close-up on the thank-you slap.
				var mid: Vector3 = (head(A) + head(B)) * 0.5
				var across: Vector3 = (head(A) - head(B)) * Vector3(1, 0, 1)
				var side: Vector3 = Vector3.UP.cross(across).normalized()
				if side.x < 0.0:
					side = -side
				return [mid + side * 2.4 + Vector3.UP * 0.2, mid - Vector3.UP * 0.15, lerpf(44.0, 38.0, ramp(u - BAR - 0.45, 1.0))]
			var rim: Vector3 = Vector3(-0.4, 2.0, _rim)
			var k: float = ramp(u, BAR * 2.0)
			return [rim + Vector3(lerpf(3.4, 2.6, k), lerpf(-0.4, -0.2, k), lerpf(4.6, 3.6, k)), rim + Vector3(0, 0.1, 0.3), 48.0]
	, {"handheld": 0.6, "smooth": 5.0})
	# 2: teamwork: a slap circle on the beat.
	shot_add(4.5, 6, func() -> void:
		var center := Vector3(-1.0, 0, 9.8)
		var ring: Array[Vector3] = [center + Vector3(-0.7, 0, -0.7), center + Vector3(0.7, 0, -0.7), center + Vector3(0.7, 0, 0.7), center + Vector3(-0.7, 0, 0.7)]
		for i: int in CREW.size():
			stage(CREW[i], ring[i], yaw_to(ring[i], center))
			bots[CREW[i]]["fidget"] = false
		say("TEAMWORK", BAR * 1.5 - 0.1)
		var order: Array = [[A, B], [B, C], [C, D], [D, A], [B, A], [C, D]]
		for n: int in order.size():
			var pair: Array = order[n]
			at(beat(18 + n) - 0.2, func() -> void: slap(int(pair[0]), int(pair[1]))),
		func(u: float) -> Array:
			var center: Vector3 = Vector3(-1.0, 1.2, 9.8)
			if u < BAR:
				return [orbit(center, 3.6, 0.3, -0.5 + u * 0.4), center, 46.0]
			return [orbit(center, 3.8, 0.9, 2.4 + (u - BAR) * 0.5), center, 44.0]
	, {"handheld": 0.7})
	# 3: caring for friends: one friend thrown like a bowling ball into the other two.
	shot_add(6, 8, func() -> void:
		stage(A, Vector3(-2.6, 0, 10.2), 0.0)
		stage(B, Vector3(-2.6, 0, 9.15), 0.0)
		# Side by side where the throw comes down, so it takes both.
		stage(C, Vector3(2.0, 0, 9.5), -PI * 0.5)
		stage(D, Vector3(2.1, 0, 10.3), -PI * 0.5)
		for peer: int in CREW:
			bots[peer]["fidget"] = false
		say("CARING FOR FRIENDS", BAR - 0.05)
		at(bar(6) + 0.1, func() -> void: toss_grab(A, B))
		bots[A]["pitch"] = -0.45
		at(bar(6) + 0.95, func() -> void: toss_release(A, -PI * 0.5))
		for n: int in 50:
			at(bar(6) + 1.1 + n * 0.05, func() -> void: strike([C, D]))
		at(bar(8) - 0.5, func() -> void: kick(0.6, 0.1)),
		func(u: float) -> Array:
			var k: float = ramp(u, BAR * 2.0)
			var ball: Vector3 = chest(B)
			var look: Vector3 = Vector3(lerpf(-1.2, 1.0, k), 1.4, 9.6).lerp(ball, 0.3)
			return [Vector3(lerpf(-1.6, -0.8, k), 3.2, 15.2), look, lerpf(60.0, 52.0, k)]
	, {"handheld": 0.5, "smooth": 5.0})
	# 4: a friendly boost, slightly off course: straight into the river.
	shot_add(8, 10, func() -> void:
		stage(A, Vector3(-0.2, 0, 0.9), 0.0)
		stage(B, Vector3(-0.2, 0, -0.15), 0.0)
		stage(C, Vector3(-2.4, 0, 1.6), 0.0)
		stage(D, Vector3(1.4, 0, 2.6), 0.0)
		give(D, "camera")
		bots[A]["fidget"] = false
		bots[B]["fidget"] = false
		bots[D]["face"] = Vector3(-0.2, 1, -3.0)
		say("A FRIENDLY BOOST", 1.2)
		at(bar(8) + 1.3, func() -> void: say("...SLIGHTLY OFF COURSE", BAR * 2.0 - 1.35))
		mode(C, "jumpspam")
		at(bar(8) + 0.1, func() -> void: toss_grab(A, B))
		bots[A]["pitch"] = 0.0
		at(bar(8) + 0.8, func() -> void: toss_release(A, 0.1))
		slowmo(bar(8) + 1.3, bar(8) + 1.9, 0.45)
		at(bar(10) - 0.45, func() -> void: kick(0.55, 0.05)),
		func(u: float) -> Array:
			var h: Vector3 = chest(B)
			if u < 1.0:
				var center: Vector3 = lift(Vector3(-0.2, 0, 0.4), 1.0)
				return [center + Vector3(3.6, 0.5, 0.6), center, 44.0]
			return [h + Vector3(4.6, 0.6, 1.6).lerp(Vector3(3.0, 1.6, -2.6), ramp(u - 1.0, BAR * 2.0 - 1.0)), h, 50.0]
	, {"smooth": 7.0, "handheld": 0.4})
	# 5: documentary filmmaking: he surfaces, flails and drowns, one films.
	shot_add(10, 13, func() -> void:
		var splash: Vector3 = chest(B)
		print("trailer: splashdown ", splash)
		stage(B, Vector3(splash.x, 0, clampf(splash.z, -8.0, -6.6)), PI)
		mode(B, "spin", {"rate": 3.0})
		stage(D, Vector3(0.6, 0, -3.5), 0.0)
		stage(C, Vector3(-1.0, 0, -3.3), 0.0)
		stage(A, Vector3(1.8, 0, -3.1), 0.0)
		give(D, "camera")
		bots[D]["fidget"] = false
		bots[D]["face"] = Vector3.INF
		bots[C]["face"] = Vector3.INF
		say("DOCUMENTARY FILMMAKING", BAR * 1.5 - 0.05)
		at(bar(11.5), func() -> void: say("(WE DO NOT INTERVENE)", BAR * 1.5 - 0.05); rec_until = bar(13)),
		func(u: float) -> Array:
			bots[C]["face"] = head(B)
			if u < BAR * 1.5:
				bots[D]["face"] = head(B)
				var h: Vector3 = head(B)
				return [h + Vector3(3.4, 1.2, -1.6), h - Vector3.UP * 0.2, 46.0]
			bots[D]["aim"] = RouteWeapons.Mode.LOOK
			aim_at(D, head(B))
			var fp: Array = first_person(D)
			return [fp[0], fp[1], 52.0]
	, {"smooth": 4.0, "handheld": 0.6})
	# 6: ...then they fish him out up a ramp of planks.
	var hook: float = bar(13) + BEAT * 1.5
	shot_add(13, 14, func() -> void:
		# He is still floating where he gave up.
		var float_at: Vector3 = chest(B)
		# The planks run from just short of him, under the surface, up onto the bank.
		var tip := Vector3(float_at.x, float_at.y - 0.15, float_at.z + 0.55)
		var up_bank: Vector3 = ground(float_at.x, tip.z + 6.0)
		var thickness: float = lay_ramp(tip, up_bank)
		var footing: Vector3 = tip + (up_bank - tip).normalized() * 0.7 + Vector3.UP * (thickness + 0.02)
		stage(C, footing, PI, true)
		bots[C]["fidget"] = false
		bots[C]["face"] = float_at
		bots[C]["crouch"] = true
		stage(D, Vector3(float_at.x - 1.9, 0, -2.6), PI)
		stage(A, Vector3(float_at.x - 2.6, 0, -0.4), PI * 0.8)
		give(D, "camera")
		bots[D]["face"] = float_at
		mode(A, "jumpspam")
		say("GOT HIM!", BAR - 0.05)
		for n: int in 14:
			at(hook + n * 0.05, func() -> void:
				for limb: String in ["hand.R", "hand.L", "forearm.R", "forearm.L", "head", "chest"]:
					if not journey._drags.has(C):
						journey.command(C, "carry", RouteRescue.id_for(B) + "|" + limb))
		at(hook + 0.75, func() -> void:
			bots[C]["face"] = Vector3.INF
			bots[C]["crouch"] = false
			mode(C, "goto", {"target": Vector3(float_at.x, 0, 1.2), "sprint": true})),
		func(u: float) -> Array:
			# Over the water beside the ramp, the rescuer reaching down for him.
			var c: Vector3 = chest(B)
			return [c + Vector3(2.0, 1.3, 0.1), c.lerp(chest(C), 0.4), 46.0, -0.05]
	, {"smooth": 6.0, "handheld": 0.6})
	shot_add(14, 15, func() -> void:
		say("CASUALTY EVACUATION", BAR - 0.05)
		mode(D, "follow", {"follow": C, "face": Vector3.INF}),
		func(u: float) -> Array:
			# From the bank: he is hauled up the planks towards the lens.
			var c: Vector3 = chest(B)
			return [Vector3(c.x + 1.5, 3.9, 0.9), c, lerpf(42.0, 50.0, ramp(u, BAR)), 0.04]
	, {"smooth": 5.0, "handheld": 0.7})
	# 7: the legendary field resuscitation, and a full recovery.
	shot_add(15, 17, func() -> void:
		clear_ramp()
		stage(B, Vector3(0.3, 0, 0.8), -PI * 0.5)
		journey._knock_out(B, Vector3(-0.6, 0.2, 0.0))
		stage(C, Vector3(1.45, 0, 0.8), PI * 0.5)
		stage(A, Vector3(-1.6, 0, -1.6), 0.0)
		stage(D, Vector3(2.4, 0, -1.2), 0.0)
		give(C, "medkit")
		give(D, "camera")
		bots[C]["fidget"] = false
		bots[A]["face"] = Vector3(0.3, 0.5, 0.8)
		bots[D]["face"] = Vector3(0.3, 0.5, 0.8)
		say("FIRST AID", BAR + BEAT * 3.0)
		at(bar(15) + 0.45, func() -> void: journey.command(C, "rescue_start"))
		at(bar(16) + BEAT * 3.6, func() -> void: say("FULL RECOVERY!", BAR); kick(0.3, 0.2)),
		func(u: float) -> Array:
			var c: Vector3 = (chest(B) + chest(C)) * 0.5 - Vector3.UP * 0.3
			var k: float = ramp(u, BAR * 2.0)
			return [c + Vector3(lerpf(-2.9, -2.4, k), lerpf(2.7, 2.2, k), lerpf(2.6, 2.1, k)), c + Vector3(0.0, 0.3, 0), 42.0]
	, {"handheld": 0.5})
	# 8: safety training: over the shooter's shoulder, then a slow-motion cut onto each victim.
	var blast_a: float = bar(17) + BEAT * 3.0
	var blast_c: float = bar(18) + BEAT * 3.0
	shot_add(17, (blast_a - ORIGIN) / BAR, func() -> void:
		stage(D, Vector3(1.7, 0, 10.0), PI * 0.5)
		stage(A, Vector3(-1.4, 0, 8.9), -PI * 0.5)
		stage(C, Vector3(-1.4, 0, 11.3), -PI * 0.5)
		stage(B, Vector3(-3.6, 0, 13.0), -PI * 0.5)
		for peer: int in CREW:
			bots[peer]["fidget"] = false
		mode(B, "adspam")
		give(D, "shotgun")
		bots[D]["aim"] = RouteWeapons.Mode.AIM
		aim_at(D, chest(A))
		say("SAFETY TRAINING", BAR * 2.0 - 0.1)
		at(blast_a, func() -> void: shoot(D, A); slowmo(now + 0.03, now + 1.0, 0.3))
		at(blast_c - BEAT, func() -> void: aim_at(D, chest(C)))
		at(blast_c, func() -> void: shoot(D, C); slowmo(now + 0.03, now + 1.0, 0.3)),
		func(u: float) -> Array:
			# Low over the right shoulder, creeping in on the barrel.
			var k: float = ramp(u, blast_a - bar(17))
			return [Vector3(4.4 - 0.5 * k, 1.0, 8.4 + 0.2 * k), Vector3(-1.4, 1.0, 10.1), 44.0 - 5.0 * k, -0.04]
	, {"handheld": 0.5})
	shot_add((blast_a - ORIGIN) / BAR, (blast_c - BEAT - ORIGIN) / BAR, func() -> void: pass,
		func(u: float) -> Array:
			var c: Vector3 = chest(A)
			return [c + Vector3(sin(PI + 0.6 + u * 0.9) * 2.4, 1.0, cos(PI + 0.6 + u * 0.9) * 2.4), c, 44.0]
	, {"smooth": 9.0, "handheld": 0.7})
	shot_add((blast_c - BEAT - ORIGIN) / BAR, (blast_c - ORIGIN) / BAR, func() -> void: pass,
		func(u: float) -> Array:
			# The shooter turns: a dutch angle from the hip.
			return [Vector3(3.6, 0.55, 12.6), Vector3(0.2, 1.2, 10.6), 46.0, 0.12]
	, {"handheld": 0.5})
	shot_add((blast_c - ORIGIN) / BAR, 19, func() -> void: pass,
		func(u: float) -> Array:
			var c: Vector3 = chest(C)
			return [c + Vector3(sin(0.5 + u * 0.9) * 3.0, 0.6, cos(0.5 + u * 0.9) * 3.0), c, 44.0]
	, {"smooth": 9.0, "handheld": 0.7})
	# 7: self defence: a hero shot from the grass, one chop, and the slow fall.
	var chop: float = bar(19) + BEAT * 2.0
	shot_add(19, (chop - ORIGIN) / BAR, func() -> void:
		stage(C, Vector3(0.0, 0, 10.0), 0.0)
		stage(D, Vector3(0.0, 0, 8.95), PI)
		stage(A, Vector3(2.4, 0, 12.4), PI * 0.75)
		stage(B, Vector3(-2.6, 0, 11.8), -PI * 0.7)
		for peer: int in CREW:
			bots[peer]["fidget"] = false
		give(C, "hatchet")
		bots[C]["aim"] = RouteWeapons.Mode.SWING
		bots[C]["yaw"] = 0.0
		bots[C]["pitch"] = -0.15
		say("SELF DEFENSE", BAR * 2.0 - 0.1)
		at(chop - 0.32, func() -> void: bots[C]["swing"] = Vector2(0.85, -0.25); bots[C]["pitch"] = 0.05)
		at(chop - 0.08, func() -> void: bots[C]["swing"] = Vector2(-0.55, -0.40); bots[C]["pitch"] = -0.45)
		at(chop, func() -> void: kick(0.5, 0.15); slowmo(now, now + 1.1, 0.3))
		at(bar(20) + BEAT, func() -> void:
			bots[C]["aim"] = 0
			mode(C, "jumpspam")
			mode(A, "goto", {"target": Vector3(5.0, 0, 15.0), "sprint": true})
			mode(B, "goto", {"target": Vector3(-5.0, 0, 15.0), "sprint": true})),
		func(u: float) -> Array:
			# From the grass behind the victim, looking up at the axe.
			var k: float = ramp(u, chop - bar(19))
			return [Vector3(-2.5 + 0.3 * k, 0.4, 8.6 + 0.2 * k), Vector3(0.0, 1.4, 9.6), 46.0 - 6.0 * k, 0.06]
	, {"handheld": 0.4})
	shot_add((chop - ORIGIN) / BAR, 20 + BEAT / BAR, func() -> void: pass,
		func(u: float) -> Array:
			var c: Vector3 = chest(D)
			return [c + Vector3(-2.6 + u * 0.8, 0.5 + u * 0.4, -1.2), c, 42.0]
	, {"smooth": 9.0, "handheld": 0.6})
	shot_add(20 + BEAT / BAR, 21, func() -> void: pass,
		func(u: float) -> Array:
			# Crane up as the witnesses scatter.
			var k: float = ramp(u, BAR - BEAT)
			return [Vector3(0.6, 1.4 + 4.5 * k, 6.2 - 1.0 * k), Vector3(0.0, 0.6, 10.6), 48.0 + 8.0 * k]
	, {"handheld": 0.3})
	# 8: healthy eating: each throw followed through the air into a face.
	var banana_out: float = bar(21) + 1.15
	var meat_out: float = bar(22) + 0.95
	shot_add(21, (banana_out - ORIGIN) / BAR, func() -> void:
		stage(B, Vector3(-2.0, 0, 9.0), -PI * 0.5)
		stage(A, Vector3(1.6, 0, 9.0), PI * 0.5)
		stage(D, Vector3(-2.0, 0, 11.6), -PI * 0.5)
		stage(C, Vector3(1.6, 0, 11.6), PI * 0.5)
		for peer: int in CREW:
			bots[peer]["fidget"] = false
		give(B, "banana")
		give(D, "meat")
		say("HEALTHY EATING", BAR * 2.0 - 0.1)
		at(bar(21) + 0.1, func() -> void: journey.command(B, "throw"))
		at(banana_out, func() -> void: flying = journey._held_item(String(journey.held.get(B, ""))); throw_item(B, head(A) + Vector3.UP * 0.5))
		at(bar(22) - 0.1, func() -> void: journey.command(D, "throw"))
		at(meat_out, func() -> void: flying = journey._held_item(String(journey.held.get(D, ""))); throw_item(D, head(C) + Vector3.UP * 0.5)),
		func(u: float) -> Array:
			# The pitcher's wind-up, low and close.
			var k: float = ramp(u, banana_out - bar(21))
			return [Vector3(-0.5 - 0.3 * k, 0.8, 6.5 + 0.2 * k), Vector3(-2.0, 1.35, 9.0), 42.0 - 6.0 * k, -0.08]
	, {"handheld": 0.4})
	shot_add((banana_out - ORIGIN) / BAR, 22, func() -> void: pass,
		func(u: float) -> Array:
			return follow_throw(A, u)
	, {"smooth": 10.0, "handheld": 0.5})
	shot_add(22, (meat_out - ORIGIN) / BAR, func() -> void: pass,
		func(u: float) -> Array:
			var k: float = ramp(u, meat_out - bar(22))
			return [Vector3(-0.5 - 0.3 * k, 0.8, 14.1 - 0.2 * k), Vector3(-2.0, 1.35, 11.6), 42.0 - 6.0 * k, 0.08]
	, {"handheld": 0.4})
	shot_add((meat_out - ORIGIN) / BAR, 23, func() -> void: pass,
		func(u: float) -> Array:
			return chase_throw(C)
	, {"smooth": 20.0, "handheld": 0.5, "clearance": 0.9})
	# 9: group therapy montage, a cut every two beats.
	shot_add(23, 23.5, func() -> void:
		stage(A, Vector3(0, 0, 9.5), 0.0)
		knock(A, Vector3(0.4, 0.6, 2.4))
		stage(B, Vector3(0.0, 0, 8.85), 0.0)
		mode(B, "jumpspam")
		stage(C, Vector3(4, 0, 12), 0.0)
		stage(D, Vector3(-4, 0, 12), 0.0)
		say("GROUP THERAPY", BAR * 2.0 - 0.1),
		func(u: float) -> Array:
			var h: Vector3 = head(A)
			return [h + Vector3(2.3, 0.9, -0.3), h + Vector3(0, 0.45, -0.3), 50.0, 0.12]
	, {"handheld": 0.8})
	shot_add(23.5, 24, func() -> void:
		var center := Vector3(-1.0, 0, 9.0)
		var ring: Array[Vector3] = [center + Vector3(-1.3, 0, 0), center + Vector3(1.3, 0, 0), center + Vector3(0, 0, -1.3), center + Vector3(0, 0, 1.3)]
		for i: int in CREW.size():
			stage(CREW[i], ring[i], yaw_to(ring[i], center))
			mode(CREW[i], "jumpspam"),
		func(u: float) -> Array:
			var c := Vector3(-1.0, 1.0, 9.0)
			return [Vector3(-1.0 + u * 0.8, 2.3, 13.2), c, 52.0, 0.08]
	, {"handheld": 0.3})
	shot_add(24, 24.5, func() -> void:
		stage(D, Vector3(-0.8, 0, 11.8), 0.0)
		give(D, "binoculars")
		bots[D]["aim"] = RouteWeapons.Mode.LOOK
		bots[D]["fidget"] = false
		aim_at(D, Vector3(-0.8, 1.5, 7.0)),
		func(u: float) -> Array:
			var h: Vector3 = head(D)
			return [h + Vector3(0.4, 0.1, -lerpf(3.4, 2.6, ramp(u, 0.8))), h, 52.0]
	, {"handheld": 0.2})
	shot_add(24.5, 25, func() -> void:
		stage(B, Vector3(-0.5, 0, 10.0), 0.0)
		give(B, "revolver")
		bots[B]["aim"] = RouteWeapons.Mode.AIM
		bots[B]["pitch"] = 0.5
		bots[B]["fidget"] = false
		for n: int in 2:
			at(bar(24.5) + 0.12 + n * 0.58, func() -> void:
				bots[B]["yaw"] = float(bots[B]["yaw"]) + 0.3
				journey._raises[B] = 1.0
				journey.command(B, "shoot", "%f,%f" % [bots[B]["yaw"], 0.5])
				kick(0.45, 0.3)),
		func(u: float) -> Array:
			# Hero shot from the grass: two celebratory rounds into the sky.
			var h: Vector3 = head(B)
			var k: float = ramp(u, BAR * 0.5)
			return [h + Vector3(lerpf(0.9, 0.6, k), -1.25, lerpf(-1.9, -1.5, k)), h + Vector3(0, 0.35, 0), lerpf(44.0, 38.0, k), 0.1]
	, {"handheld": 0.8})
	# 11: title over the aftermath.
	shot_add(25, LENGTH_BARS, func() -> void:
		at(bar(25), func() -> void: title_at[0] = now; kick(0.55, 0.5))
		at(bar(25) + BEAT * 2.0, func() -> void: title_at[1] = now; kick(0.7, 0.3))
		at(bar(27), func() -> void: title_at[2] = now)
		at(bar(28), func() -> void: title_at[3] = now; kick(0.3))
		mode(A, "jumpspam")
		mode(C, "idle"),
		func(u: float) -> Array:
			var k: float = ramp(u, BAR * 4.0)
			return [Vector3(0.4 - 1.0 * k, 6.0 + 2.5 * k, 0.5 + 2.0 * k), Vector3(0.2, 1.4, -7.5), 58.0]
	, {"smooth": 3.0, "handheld": 0.3, "box": 0.0})
