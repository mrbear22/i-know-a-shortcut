extends Control
## The drive between camp and a level, seen from the jeep's seat: an old dashboard GPS keeps
## rerouting while the crew takes its shortcut, a stream chat comments, and a "before" polaroid
## hangs on the windscreen. Everything is drawn from `elapsed`, so a late joiner sees the same
## moment as the rest of the crew.

signal completed

const INK: Color = Color("#2c4128")
const LCD: Color = Color("#c9d9a6")
const LCD_DIM: Color = Color("#b3c690")
const JUNGLE: Color = Color("#9bb27c")
const ACCENT: Color = Color("#df843f")
const NIGHT: Color = Color("#0c120f")
const SKY: Color = Color("#a9c3a0")
const DASH: Color = Color("#1b241f")
## The long road on the GPS map, in screen-relative coordinates; the camp is at its start.
const ROAD: Array[Vector2] = [Vector2(0.07, 0.86), Vector2(0.26, 0.88), Vector2(0.36, 0.74), Vector2(0.30, 0.52), Vector2(0.42, 0.30), Vector2(0.66, 0.24), Vector2(0.78, 0.40), Vector2(0.93, 0.20)]
const GOAL: Vector2 = Vector2(0.93, 0.20)
const VEER_AT: float = 0.22

## Per kind: GPS lines [time, top line, arrival line], chat [time, author, text], how long the
## drive lasts and when the jeep leaves the road (negative: it never does).
const SCRIPTS: Dictionary = {
	"outbound": {
		"duration": 7.4,
		"veer": 1.7,
		"gps": [
			[0.4, "Їдьте прямо 4 км, потім праворуч", "Прибуття: 4 год 20 хв"],
			[1.95, "Перебудова маршруту…", "Прибуття: 5 год 10 хв"],
			[2.85, "Перебудова маршруту… (2)", "Прибуття: 7 год"],
			[3.75, "Поверніться на дорогу. Будь ласка.", "Прибуття: ???"],
			[4.6, "", ""],
		],
		"chat": [
			[0.5, "оператор_тремор", "поїхали!"],
			[1.9, "банан_без_шкірки", "ой ні. вони знову"],
			[2.8, "мапа_в_руках", "ставлю на болото"],
			[3.7, "тітка_люба", "а хто за кермом?"],
			[4.7, "гпс_фан", "GPS здався"],
			[5.55, "друзі_джипа", "ЛЕГЕНДИ"],
		],
		"sticker": 5.3,
	},
	"return": {
		"duration": 5.2,
		"veer": -1.0,
		"gps": [
			[0.4, "Маршрут додому. Без коротких шляхів.", "Прибуття: 40 хв"],
			[2.4, "Ліворуч табір. Ви вижили.", "Прибуття: зараз"],
		],
		"chat": [
			[0.6, "оператор_тремор", "вони вижили?!"],
			[1.7, "мапа_в_руках", "лайк за падіння"],
			[2.9, "тітка_люба", "поїжте там нормально"],
		],
		"sticker": -1.0,
	},
	"retry": {
		"duration": 5.2,
		"veer": -1.0,
		"gps": [
			[0.4, "Перебудова маршруту… з самого початку", "Прибуття: знову"],
			[2.6, "Цього разу дорогою?", "Прибуття: побачимо"],
		],
		"chat": [
			[0.6, "банан_без_шкірки", "F"],
			[1.6, "мапа_в_руках", "ще раз, але обережніше"],
			[2.7, "гпс_фан", "не буде обережніше"],
		],
		"sticker": -1.0,
	},
}

var kind: String = "outbound"
var elapsed: float = 0.0
var _done: bool = false
var _script: Dictionary
var _heard: float = -1.0
var _viewers: int = 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	mouse_filter = Control.MOUSE_FILTER_STOP
	_script = SCRIPTS.get(kind, SCRIPTS["outbound"])
	_viewers = 900 + randi() % 700
	_heard = elapsed

func _exit_tree() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func duration() -> float:
	return float(SCRIPTS.get(kind, SCRIPTS["outbound"])["duration"])

func _process(delta: float) -> void:
	var before: float = elapsed
	elapsed += delta
	_sounds(before, elapsed)
	queue_redraw()
	if not _done and elapsed >= duration():
		_done = true
		completed.emit()

## Cues crossed during this frame: GPS chimes, chat pops and the sticker slap.
func _sounds(from: float, to: float) -> void:
	if from < _heard:
		return
	for line: Array in _script["gps"]:
		if _crossed(float(line[0]), from, to):
			Sfx.ui("gps_low" if str(line[1]).is_empty() else "gps", -8.0)
	for message: Array in _script["chat"]:
		if _crossed(float(message[0]), from, to):
			Sfx.ui("tick", -12.0, 1.3)
	if _crossed(float(_script["sticker"]), from, to):
		Sfx.ui("slap", -6.0)

static func _crossed(moment: float, from: float, to: float) -> bool:
	return moment >= 0.0 and from < moment and to >= moment

# ---------------------------------------------------------------- drawing
func _draw() -> void:
	var unit: float = minf(size.x / 1920.0, size.y / 1080.0)
	var veer: float = float(_script["veer"])
	var off_road: float = smoothstep(veer, veer + 0.6, elapsed) if veer >= 0.0 else 0.0
	_draw_windscreen(unit, off_road)
	_draw_polaroid(unit)
	_draw_dashboard(unit)
	_draw_gps(unit, veer)
	_draw_chat(unit)
	var fade: float = maxf(1.0 - smoothstep(0.0, 0.3, elapsed), smoothstep(duration() - 0.45, duration(), elapsed))
	if fade > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(NIGHT, fade))

## Jungle through the glass. The road drifts away once the jeep turns off it, and leaves
## start slapping the windscreen.
func _draw_windscreen(unit: float, off_road: float) -> void:
	var w: float = size.x
	var horizon: float = size.y * 0.42
	var bump: float = sin(elapsed * 13.0) * 2.0 * unit + off_road * (sin(elapsed * 31.0) * 5.0 + sin(elapsed * 17.0) * 4.0) * unit
	draw_rect(Rect2(Vector2.ZERO, size), SKY)
	# far canopy: two jagged bands sliding slowly sideways
	for layer: int in 2:
		var tint: Color = Color("#7f9d72") if layer == 0 else Color("#5f7f55")
		var top: float = horizon - (70.0 - layer * 30.0) * unit + bump * 0.3
		var drift: float = fmod(elapsed * (18.0 + layer * 22.0) * unit + off_road * 600.0 * unit * (layer + 1), 160.0 * unit)
		var band: PackedVector2Array = PackedVector2Array([Vector2(0, size.y)])
		var x: float = -drift
		var index: int = 0
		while x < w + 160.0 * unit:
			band.append(Vector2(x, top - (28.0 + float((index * 37 + layer * 11) % 41)) * unit))
			band.append(Vector2(x + 40.0 * unit, top + float((index * 23) % 19) * unit))
			x += 80.0 * unit
			index += 1
		band.append(Vector2(w, size.y))
		draw_colored_polygon(band, tint)
	draw_rect(Rect2(0, horizon + bump, w, size.y - horizon), Color("#6d8a52"))
	# the road, which slides off to the side when the jeep leaves it
	var shift: float = -off_road * w * 0.9
	var centre: float = w * 0.5 + shift
	var road: PackedVector2Array = PackedVector2Array([
		Vector2(centre - 30.0 * unit, horizon + bump), Vector2(centre + 30.0 * unit, horizon + bump),
		Vector2(centre + w * 0.42, size.y), Vector2(centre - w * 0.42, size.y)])
	draw_colored_polygon(road, Color("#c9a873"))
	for stripe: int in 6:
		var phase: float = fmod(elapsed * 1.6 + stripe / 6.0, 1.0)
		var near: float = phase * phase
		var y: float = horizon + bump + (size.y - horizon) * near
		var half: float = (3.0 + 16.0 * near) * unit
		draw_rect(Rect2(centre - half, y, half * 2.0, (8.0 + 50.0 * near) * unit), Color("#efe2c0"))
	# trunks rushing past on both sides; denser once off the road
	var trunks: int = 3 + int(off_road * 4.0)
	for index: int in trunks:
		var phase: float = fmod(elapsed * (0.55 + off_road * 0.5) + index / float(trunks), 1.0)
		var side: float = -1.0 if index % 2 == 0 else 1.0
		var spread: float = (0.08 + phase * phase * 0.62) * w
		var x: float = w * 0.5 + side * spread + shift * (1.0 - off_road)
		var width: float = (6.0 + phase * phase * 120.0) * unit
		var foot: float = horizon + bump + (size.y - horizon) * phase * phase * 0.7
		var bark: Color = Color("#4d3a2a").lerp(Color("#2f2419"), phase)
		draw_colored_polygon(PackedVector2Array([Vector2(x - width * 0.35, 0), Vector2(x + width * 0.35, 0), Vector2(x + width * 0.5, foot), Vector2(x - width * 0.5, foot)]), bark)
		# a frond of the canopy hanging over each trunk
		var frond: float = (20.0 + phase * phase * 260.0) * unit
		var crown: Vector2 = Vector2(x, horizon * 0.25 * (1.0 - phase))
		draw_colored_polygon(PackedVector2Array([crown + Vector2(-frond, 0), crown + Vector2(0, -frond * 0.35), crown + Vector2(frond, 0), crown + Vector2(frond * 0.4, frond * 0.45), crown + Vector2(-frond * 0.4, frond * 0.45)]), Color("#4f7444").lerp(Color("#36552f"), phase))
	# leaves smacking the glass
	if off_road > 0.0:
		for hit: int in 3:
			var start: float = float(_script["veer"]) + 0.5 + hit * 0.95
			var t: float = clampf((elapsed - start) / 0.7, 0.0, 1.0)
			if t <= 0.0 or t >= 1.0:
				continue
			var from_left: bool = hit % 2 == 0
			var base: Vector2 = Vector2(w * (0.0 if from_left else 1.0), size.y * (0.18 + hit * 0.1))
			var reach: float = sin(PI * t) * w * 0.38
			var tip: Vector2 = base + Vector2(reach if from_left else -reach, 40.0 * unit * sin(PI * t))
			var along: Vector2 = tip - base
			var across: Vector2 = Vector2(-along.y, along.x).normalized() * 120.0 * unit
			draw_colored_polygon(PackedVector2Array([base, base + along * 0.3 + across, base + along * 0.75 + across * 0.7, tip, base + along * 0.75 - across * 0.7, base + along * 0.3 - across]), Color("#3f6b35"))
			draw_line(base, tip, Color("#2c4d26"), 4.0 * unit)
			for vein: int in 3:
				var on: Vector2 = base + along * (0.3 + vein * 0.18)
				draw_line(on, on + along * 0.12 + across * 0.45, Color("#2c4d26"), 2.0 * unit)
				draw_line(on, on + along * 0.12 - across * 0.45, Color("#2c4d26"), 2.0 * unit)
	# the windscreen frame
	draw_rect(Rect2(0, 0, w, 26.0 * unit), DASH)
	draw_rect(Rect2(0, 0, 22.0 * unit, size.y), DASH)
	draw_rect(Rect2(w - 22.0 * unit, 0, 22.0 * unit, size.y), DASH)

## The "before" photo taped to the glass.
func _draw_polaroid(unit: float) -> void:
	var swing: float = sin(elapsed * 2.3) * 0.03
	draw_set_transform(Vector2(70.0, 60.0) * unit, -0.12 + swing, Vector2.ONE * unit)
	draw_rect(Rect2(6, 8, 240, 290), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(0, 0, 240, 290), Color("#f3efe4"))
	var photo: Rect2 = Rect2(14, 14, 212, 196)
	draw_rect(photo, SKY)
	draw_rect(Rect2(14, 150, 212, 60), Color("#6d8a52"))
	# the jeep and four very confident faces
	draw_rect(Rect2(46, 118, 150, 46), Color("#c98a3e"))
	draw_rect(Rect2(96, 92, 70, 30), Color("#b07434"))
	for wheel: float in [74.0, 168.0]:
		draw_circle(Vector2(wheel, 166), 17.0, Color("#262626"))
	var skins: Array[Color] = [Color("#e7b48f"), Color("#c68863"), Color("#f0c9a5"), Color("#a86d4b")]
	for face: int in 4:
		var at: Vector2 = Vector2(66 + face * 34, 100 - (face % 2) * 6)
		draw_circle(at, 13.0, skins[face])
		draw_colored_polygon(PackedVector2Array([at + Vector2(-17, -6), at + Vector2(17, -6), at + Vector2(10, -19), at + Vector2(-10, -19)]), Color("#e8c76f"))
		draw_arc(at + Vector2(0, 3), 6.0, 0.3, PI - 0.3, 8, INK, 2.0)
	var font: Font = UIK.display()
	draw_string(font, Vector2(16, 244), "Перед виїздом.", HORIZONTAL_ALIGNMENT_LEFT, 210, 24, INK)
	draw_string(font, Vector2(16, 272), "Ще всі цілі.", HORIZONTAL_ALIGNMENT_LEFT, 210, 24, INK)
	draw_rect(Rect2(80, -14, 84, 30), Color(1, 1, 0.85, 0.55))
	draw_set_transform(Vector2.ZERO)

## The dashboard and a bit of the steering wheel.
func _draw_dashboard(unit: float) -> void:
	var top: float = size.y * 0.66
	var slab: PackedVector2Array = ShardStyle.outline(Rect2(-30.0 * unit, top, size.x + 60.0 * unit, size.y - top + 60.0 * unit), 11, 40.0 * unit)
	ShardStyle.paint(get_canvas_item(), slab, DASH, true)
	draw_rect(Rect2(0, top + 6.0 * unit, size.x, 5.0 * unit), Color("#2a3730"))
	var wheel: Vector2 = Vector2(size.x * 0.2, size.y * 1.08)
	draw_arc(wheel, size.y * 0.36, PI * 1.08, PI * 1.92, 40, Color("#0f1412"), 34.0 * unit)
	draw_arc(wheel, size.y * 0.36, PI * 1.1, PI * 1.9, 40, Color("#222b26"), 8.0 * unit)

## The GPS unit: bezel, map, instructions, and eventually a sticky note with an opinion.
func _draw_gps(unit: float, veer: float) -> void:
	var bob: float = sin(elapsed * 13.0 + 1.0) * 1.5 * unit
	var body: Rect2 = Rect2(size.x * 0.5 - 330.0 * unit, size.y * 0.47 + bob, 660.0 * unit, 430.0 * unit)
	var bezel: PackedVector2Array = ShardStyle.outline(body, 5, 26.0 * unit)
	var shadow: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in bezel:
		shadow.append(point + Vector2(8, 10) * unit)
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.4))
	ShardStyle.paint(get_canvas_item(), bezel, Color("#151a18"), true)
	ShardStyle.trace(get_canvas_item(), bezel, Color(UIK.IVORY, 0.18), 2.0 * unit)
	var screen: Rect2 = body.grow(-28.0 * unit)
	screen.size.y -= 22.0 * unit
	var font: Font = UIK.display()
	var lines: Array = _gps_line()
	var lost: bool = lines.size() > 0 and str(lines[1]).is_empty()
	draw_rect(screen, LCD)
	var map: Rect2 = Rect2(screen.position + Vector2(0, 62.0 * unit), screen.size - Vector2(0, 112.0 * unit))
	if lost:
		draw_rect(map, LCD_DIM)
		if fmod(elapsed, 0.8) < 0.55 or float(_script["sticker"]) <= elapsed:
			draw_string(font, _no_road_origin(map, unit), "Дороги немає", HORIZONTAL_ALIGNMENT_LEFT, -1, int(60.0 * unit), INK)
	else:
		_draw_map(map, unit, veer)
	# instruction bar and arrival bar
	draw_rect(Rect2(screen.position, Vector2(screen.size.x, 58.0 * unit)), INK)
	draw_rect(Rect2(screen.position + Vector2(0, screen.size.y - 48.0 * unit), Vector2(screen.size.x, 48.0 * unit)), LCD_DIM)
	if lines.size() > 0:
		var top_line: String = str(lines[1])
		var rerouting: bool = top_line.begins_with("Перебудова")
		if not rerouting or fmod(elapsed, 0.5) < 0.36:
			draw_string(font, screen.position + Vector2(18.0 * unit, 41.0 * unit), top_line if not lost else "Сигнал втрачено", HORIZONTAL_ALIGNMENT_LEFT, screen.size.x - 36.0 * unit, int(30.0 * unit), LCD)
		draw_string(UIK.font(true), screen.position + Vector2(18.0 * unit, screen.size.y - 15.0 * unit), str(lines[2]) if not lost else "Прибуття: колись", HORIZONTAL_ALIGNMENT_LEFT, -1, int(22.0 * unit), INK)
	draw_string(UIK.font(true), Vector2(body.position.x + 30.0 * unit, body.end.y - 14.0 * unit), "ШТУРМАН-2000", HORIZONTAL_ALIGNMENT_LEFT, -1, int(15.0 * unit), Color(UIK.IVORY, 0.35))
	var sticker_at: float = float(_script["sticker"])
	if sticker_at >= 0.0 and elapsed >= sticker_at:
		var t: float = clampf((elapsed - sticker_at) / 0.16, 0.0, 1.0)
		var scale_now: float = lerpf(1.6, 1.0, t * t)
		# right over the word "немає"
		var origin: Vector2 = _no_road_origin(map, unit)
		var lead: float = font.get_string_size("Дороги ", HORIZONTAL_ALIGNMENT_LEFT, -1, int(60.0 * unit)).x
		var word: float = font.get_string_size("немає", HORIZONTAL_ALIGNMENT_LEFT, -1, int(60.0 * unit)).x
		var at: Vector2 = origin + Vector2(lead + word * 0.5 + 8.0 * unit, -12.0 * unit)
		draw_set_transform(at, -0.16, Vector2.ONE * unit * scale_now)
		draw_rect(Rect2(-92, -80, 184, 170), Color(0, 0, 0, 0.3))
		draw_rect(Rect2(-100, -92, 184, 170), Color("#f2cf4f"))
		draw_rect(Rect2(-100, -92, 184, 26), Color("#e6bd3a"))
		draw_string(font, Vector2(-8, 40), "є", HORIZONTAL_ALIGNMENT_CENTER, -1, 120, INK)
		draw_string(UIK.font(true), Vector2(-90, 66), "— хост", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, INK)
		draw_set_transform(Vector2.ZERO)

func _no_road_origin(map: Rect2, unit: float) -> Vector2:
	var width: float = UIK.display().get_string_size("Дороги немає", HORIZONTAL_ALIGNMENT_LEFT, -1, int(60.0 * unit)).x
	return Vector2(map.get_center().x - width * 0.5, map.get_center().y + 20.0 * unit)

func _gps_line() -> Array:
	var current: Array = []
	for line: Array in _script["gps"]:
		if elapsed >= float(line[0]):
			current = line
	return current

## The map: the long road, the jungle in between, the jeep and the route the GPS insists on.
func _draw_map(map: Rect2, unit: float, veer: float) -> void:
	var to_screen: Callable = func(point: Vector2) -> Vector2: return map.position + point * map.size
	var jungle: PackedVector2Array = PackedVector2Array()
	for index: int in 14:
		var angle: float = index * TAU / 14.0
		var radius: float = 0.2 + 0.04 * sin(index * 2.3)
		jungle.append(to_screen.call(Vector2(0.6, 0.6) + Vector2(cos(angle) * radius * 1.25, sin(angle) * radius)))
	draw_colored_polygon(jungle, JUNGLE)
	for tuft: int in 9:
		var spot: Vector2 = to_screen.call(Vector2(0.46 + (tuft % 3) * 0.12, 0.5 + float(tuft / 3) * 0.1))
		draw_line(spot + Vector2(-8, 6) * unit, spot, INK, 2.0 * unit)
		draw_line(spot + Vector2(8, 6) * unit, spot, INK, 2.0 * unit)
	var road: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in ROAD:
		road.append(to_screen.call(point))
	draw_polyline(road, INK, 10.0 * unit, true)
	draw_polyline(road, LCD, 4.0 * unit, true)
	var goal: Vector2 = to_screen.call(GOAL)
	draw_line(goal, goal + Vector2(0, -38) * unit, INK, 3.0 * unit)
	draw_colored_polygon(PackedVector2Array([goal + Vector2(0, -38) * unit, goal + Vector2(26, -30) * unit, goal + Vector2(0, -22) * unit]), ACCENT)
	# where the jeep is, and which way it points
	var at: Vector2
	var heading: Vector2
	if kind == "return":
		var u: float = 1.0 - smoothstep(0.3, duration() - 0.6, elapsed)
		at = _along(u)
		heading = _along(u - 0.01) - at
	elif veer < 0.0:
		at = _along(0.0) + Vector2(0.0, sin(elapsed * 9.0) * 0.004)
		heading = Vector2.RIGHT
	else:
		var u: float = smoothstep(0.4, veer, elapsed) * VEER_AT
		at = _along(u)
		heading = _along(u + 0.01) - at
		if elapsed > veer:
			var wild: float = (elapsed - veer) * 0.09
			var straight: Vector2 = (GOAL - _along(VEER_AT)).normalized()
			heading = straight.rotated(sin(elapsed * 5.0) * 0.35)
			at = _along(VEER_AT) + straight * wild + Vector2(-straight.y, straight.x) * sin(elapsed * 4.0) * 0.02
			# the GPS keeps begging to go back to the road
			var back: Vector2 = to_screen.call(_along(VEER_AT + 0.02))
			var from: Vector2 = to_screen.call(at)
			var dashes: int = 7
			for dash: int in dashes:
				if dash % 2 == 0:
					draw_line(from.lerp(back, dash / float(dashes)), from.lerp(back, (dash + 1) / float(dashes)), ACCENT, 4.0 * unit)
	var car: Vector2 = to_screen.call(at)
	var forward: Vector2 = (heading * map.size).normalized() if heading.length() > 0.0001 else Vector2.RIGHT
	var side: Vector2 = Vector2(-forward.y, forward.x)
	draw_colored_polygon(PackedVector2Array([car + forward * 20.0 * unit, car - forward * 12.0 * unit + side * 13.0 * unit, car - forward * 5.0 * unit, car - forward * 12.0 * unit - side * 13.0 * unit]), ACCENT)

## A point along the road, `u` from the camp (0) to the goal (1) by length.
func _along(u: float) -> Vector2:
	var total: float = 0.0
	for index: int in ROAD.size() - 1:
		total += ROAD[index].distance_to(ROAD[index + 1])
	var left: float = clampf(u, 0.0, 1.0) * total
	for index: int in ROAD.size() - 1:
		var piece: float = ROAD[index].distance_to(ROAD[index + 1])
		if left <= piece:
			return ROAD[index].lerp(ROAD[index + 1], left / maxf(piece, 0.0001))
		left -= piece
	return ROAD[-1]

## The stream chat: newest at the bottom, the five latest messages on screen.
func _draw_chat(unit: float) -> void:
	var panel: Rect2 = Rect2(size.x - 470.0 * unit, 70.0 * unit, 420.0 * unit, 560.0 * unit)
	var back: PackedVector2Array = ShardStyle.outline(panel, 3, 16.0 * unit)
	ShardStyle.paint(get_canvas_item(), back, Color(UIK.DARK, 0.82), true)
	ShardStyle.trace(get_canvas_item(), back, Color(UIK.IVORY, 0.2), 1.5 * unit)
	var bold: Font = UIK.font(true)
	draw_circle(panel.position + Vector2(28, 34) * unit, 7.0 * unit, Color("#ed7869") if fmod(elapsed, 1.0) < 0.6 else Color("#ed7869", 0.35))
	draw_string(bold, panel.position + Vector2(44, 41) * unit, "НАЖИВО · %d глядачів" % (_viewers + int(elapsed * 23.0)), HORIZONTAL_ALIGNMENT_LEFT, panel.size.x - 60.0 * unit, int(18.0 * unit), UIK.IVORY)
	var shown: Array = []
	for message: Array in _script["chat"]:
		if elapsed >= float(message[0]):
			shown.append(message)
	shown = shown.slice(maxi(0, shown.size() - 5))
	var y: float = panel.end.y - 20.0 * unit
	var font: Font = UIK.font()
	for index: int in range(shown.size() - 1, -1, -1):
		var message: Array = shown[index]
		var text: String = str(message[2])
		var width: float = panel.size.x - 48.0 * unit
		var height: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, int(22.0 * unit)).y
		var appear: float = clampf((elapsed - float(message[0])) / 0.18, 0.0, 1.0)
		var block: float = height + 34.0 * unit
		y -= block
		var left: Vector2 = Vector2(panel.position.x + 24.0 * unit + (1.0 - appear) * 30.0 * unit, y)
		draw_string(bold, left + Vector2(0, 20.0 * unit), str(message[1]), HORIZONTAL_ALIGNMENT_LEFT, width, int(17.0 * unit), Color(UIK.GOLD, appear))
		draw_multiline_string(font, left + Vector2(0, 46.0 * unit), text, HORIZONTAL_ALIGNMENT_LEFT, width, int(22.0 * unit), -1, Color(UIK.IVORY, appear))
		y -= 10.0 * unit
		if y < panel.position.y + 70.0 * unit:
			break
