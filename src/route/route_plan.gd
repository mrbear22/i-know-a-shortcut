class_name RoutePlan extends RefCounted
## Coordinates: longitudinal metres from camp; lateral metres from the road center.
const LENGTH: float = 3240.0
const SEGMENT: float = 324.0
const WIDTH: float = 36.0
const ROAD_HALF: float = 2.25
const FALLS_X: float = 24.9
const FALLS_HEIGHT: float = 5.35
const RIVER_SURFACE: float = 0.15
const RIVER_HALF_WIDTH: float = 6.1
const THEMES: Dictionary = {
	"arrival": {"challenge": "bridge", "jungle_cover": 0.9, "title": "Стартовий табір", "edge": 2.0, "palette": ["567343", "aa855a"], "plants": ["CommonTree_2", "Bush_1", "Grass_2"]},
	"canopy": {"jungle_cover": 1.4, "title": "Густі джунглі", "edge": 7.5, "palette": ["42653b", "996b45"], "plants": ["PalmTree_1", "CommonTree_4", "Plant_2", "Plant_4"], "challenge": "debris"},
	"bog": {"jungle_cover": 0.93, "title": "Торф'яна низина", "edge": 1.5, "palette": ["535641", "725243"], "plants": ["Willow_2", "Lilypad", "Grass_2", "Rock_Moss_4", "WoodLog_Moss", "Plant_3"], "challenge": "traction", "wet": true},
	"rapids": {"jungle_cover": 0.96, "title": "Річкова переправа", "edge": 3.0, "palette": ["457854", "ae9567"], "plants": ["PalmTree_3", "Grass_2", "Rock_Moss_4", "Plant_2"], "challenge": "ford", "wet": true},
	"ravine": {"jungle_cover": 0.73, "title": "Розлам і старий міст", "edge": 10.0, "palette": ["567150", "b19370"], "plants": ["Rock_3", "CommonTree_2", "Bush_1", "Grass_2"], "challenge": "bridge"},
	"ridge": {"jungle_cover": 0.58, "title": "Кам'яний перевал", "edge": 13.0, "palette": ["63715b", "a28d79"], "plants": ["Rock_3", "Rock_Moss_4", "Rock_5", "Rock_7", "Grass_2", "TreeStump_Moss"], "challenge": "grade"},
	"ruins": {"jungle_cover": 0.96, "title": "Покинуте поселення", "edge": 4.0, "palette": ["65844b", "a68963"], "plants": ["CommonTree_4", "BushBerries_2", "WoodLog", "WoodLog_Moss", "Plant_4"], "challenge": "debris"},
	"grove": {"jungle_cover": 1.32, "title": "Папоротевий гай", "edge": 3.0, "palette": ["48733d", "966b49"], "plants": ["PalmTree_3", "Plant_4", "Plant_2", "BushBerries_2"], "challenge": "narrows"},
	"bluffs": {"jungle_cover": 0.54, "title": "Відкриті уступи", "edge": 8.0, "palette": ["748650", "bc9e73"], "plants": ["Rock_3", "Grass_2", "CommonTree_2", "Bush_1"], "challenge": "grade"},
	"exit": {"jungle_cover": 0.64, "title": "Дорога до цивілізації", "edge": 2.0, "palette": ["789455", "b59866"], "plants": ["CommonTree_2", "Grass_2", "Bush_1"]},
}

var seed_value: int
var flat_y: float = NAN
var rest_position: Vector3 = Vector3.INF
var segments: Array[Dictionary] = []
var _phase: float
var _noise := FastNoiseLite.new()

func _init(run_seed: int, floor_height: float = NAN) -> void:
	seed_value = run_seed
	flat_y = floor_height
	if is_finite(flat_y):
		segments.append({"id": "", "start": 0.0, "challenge": "", "obstacle_at": INF, "branch_at": INF, "side": 1.0, "seed": run_seed})
		return
	_noise.seed = run_seed
	_noise.frequency = 0.041
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = run_seed
	_phase = rng.randf_range(0.0, TAU)
	var pool := ["canopy", "bog", "rapids", "ravine", "ridge", "ruins", "grove", "bluffs"]
	_append("arrival", rng)
	while not pool.is_empty():
		var pending_wet := pool.filter(func(id): return THEMES[id].get("wet", false)).size()
		var choices := pool.filter(func(id):
			var uses_last_separator: bool = pool.size() == 3 and pending_wet == 2 and not THEMES[id].get("wet", false)
			return not uses_last_separator and _compatible(segments.back()["id"], id))
		var id: String
		var candidates: Array = choices if not choices.is_empty() else pool
		id = candidates[rng.randi_range(0, candidates.size() - 1)]
		_append(id, rng)
		pool.erase(id)
	_append("exit", rng)

func _compatible(previous: String, next: String) -> bool:
	return not (THEMES[previous].get("wet", false) and THEMES[next].get("wet", false))

func _append(id: String, rng: RandomNumberGenerator) -> void:
	var start := segments.size() * SEGMENT
	segments.append({
		"id": id, "start": start, "challenge": THEMES[id].get("challenge", ""),
		"obstacle_at": start + rng.randf_range(125.0, 194.0),
		"branch_at": start + rng.randf_range(226.0, 266.0),
		"side": -1.0 if rng.randf() < 0.5 else 1.0,
		"seed": rng.randi(),
	})

func index_at(s: float) -> int:
	return clampi(floori(s / SEGMENT), 0, segments.size() - 1)

func center_x(s: float) -> float:
	if is_finite(flat_y):
		return 0.0
	var meander := sin(s * 0.032 + _phase) * 12.5 + sin(s * 0.012 - _phase) * 16.0
	var section := segments[index_at(s)]
	var distance := s - float(section["obstacle_at"])
	# Keep the tightest bends away from repair sockets and the ford.
	var open_crossing: bool = section["challenge"] in ["bridge", "traction", "ford"]
	var bend_weight := smoothstep(9.0, 28.0, absf(distance)) if open_crossing else 1.0
	return meander + sin(s * 0.076 + _phase * 1.6) * 6.5 * bend_weight

func grade(s: float) -> float:
	if is_finite(flat_y):
		return flat_y
	var elevation := sin(s * 0.013 + _phase) * 7.2 + sin(s * 0.037 - _phase) * 2.35
	var section := segments[index_at(s)]
	var distance := s - float(section["obstacle_at"])
	var working_crossing: bool = section["challenge"] in ["bridge", "traction", "ford"]
	var rough_edge := smoothstep(16.0, 35.0, absf(distance)) if working_crossing else 1.0
	elevation += sin(s * 0.095 + _phase * 0.6) * 0.62 * rough_edge
	if section["challenge"] == "grade":
		elevation += 4.2 * (1.0 - smoothstep(0.0, 1.0, absf(distance) / 52.0))
	return elevation

func branch_width(s: float, section: Dictionary) -> float:
	return 23.0 * (1.0 - smoothstep(0.0, 32.0, absf(s - float(section["branch_at"]))))

func side_gap(section: Dictionary) -> float:
	match section["id"]:
		"arrival", "ruins": return 1.55
		"ridge", "bluffs": return 1.15
		_: return 0.0

func height(s: float, lateral: float) -> float:
	if is_finite(flat_y):
		return flat_y
	var index: int = index_at(s)
	var section := segments[index]
	var theme: Dictionary = THEMES[section["id"]]
	var edge: float = float(theme["edge"])
	var local := s - float(section["start"])
	if local < 32.0 and index > 0:
		edge = lerpf(float(THEMES[segments[index - 1]["id"]]["edge"]), edge, smoothstep(-32.0, 32.0, local))
	elif local > SEGMENT - 32.0 and index + 1 < segments.size():
		edge = lerpf(edge, float(THEMES[segments[index + 1]["id"]]["edge"]), smoothstep(-32.0, 32.0, local - SEGMENT))
	var distance := s - float(section["obstacle_at"])
	var d: float = absf(distance)
	var river_worksite: bool = section["challenge"] in ["bridge", "traction", "ford"]
	var outside_worksite := smoothstep(9.0, 29.0, d) if river_worksite else 1.0
	var shoulder: float = smoothstep(ROAD_HALF, 8.0, absf(lateral))
	var flank: float = smoothstep(ROAD_HALF, 33.0, absf(lateral))
	var shelf := sin(s * 0.019 + _phase) + 0.55 * sin(s * 0.044 - _phase)
	var bias: float = clampf(shelf * signf(lateral), -1.0, 1.0)
	var world_x := center_x(s) + lateral
	var crags := _noise.get_noise_2d(world_x * 1.6, s * 1.4)
	var ridges := sin(world_x * 0.39 + s * 0.075) * 1.3
	var wall_height := (4.6 + edge * 0.38) * bias + crags * 3.65 + ridges
	var forest_floor := flank * (edge + 4.0 * _noise.get_noise_2d(world_x, s))
	var terrain_relief := shoulder * wall_height * outside_worksite + forest_floor
	# Each side of the wheel corridor follows the hillside at a restrained crossfall.
	var camber := clampf(lateral / ROAD_HALF, -1.0, 1.0) * 0.22 * sin(s * 0.059 + _phase) * outside_worksite
	var central_bumps := _noise.get_noise_2d(lateral * 6.2, s * 3.1) * 0.14 * outside_worksite
	var h := grade(s) + terrain_relief + camber + central_bumps
	var track := 1.0 - smoothstep(0.1, 0.43, absf(absf(lateral) - 0.87))
	h -= track * (0.04 + 0.025 * sin(s * 0.6))
	var branch := branch_width(s, section) * float(section["side"])
	if absf(branch) > ROAD_HALF:
		var branch_shelf := grade(s) + sin(s * 0.14 + _phase) * 0.37 + absf(branch) * 0.036
		h = lerpf(h, branch_shelf, 1.0 - smoothstep(1.2, 4.2, absf(lateral - branch)))
	if section["id"] in ["ridge", "bluffs", "ravine"]:
		var lookout_distance: float = absf(s - float(section["branch_at"]))
		var outward := lateral * float(section["side"])
		var overlook := (1.0 - smoothstep(4.0, 24.0, lookout_distance)) * smoothstep(9.0, 23.0, outward)
		var ledge := grade(s) + 4.2 - 0.17 * maxf(0.0, outward - 24.0)
		h = lerpf(h, ledge, overlook)
	var gap: float = side_gap(section)
	if gap > 0.0:
		var along: float = absf(s - float(section["branch_at"]))
		var across: float = absf(lateral - branch)
		h -= 2.10 * (1.0-smoothstep(gap,gap+0.65,along)) * (1.0-smoothstep(2.25,4.5,across))

	# A small campsite terrace belongs to the slope. The jeep corridor is outside its blend.
	if section["id"] != "exit":
		var camp_distance: float = absf(local - (SEGMENT - 37.0) - 2.0)
		if section["id"] == "arrival" and local < 26.0:
			camp_distance = absf(local - 16.0)
		if camp_distance < 11.0:
			var side := 1.0 if section["id"] == "arrival" and local < 26.0 else float(section["side"])
			var outward := lateral * side
			var pad := (1.0 - smoothstep(5.6, 11.0, camp_distance)) * smoothstep(3.8, 8.0, outward) * (1.0 - smoothstep(14.0, 19.0, outward))
			h = lerpf(h, grade(s) + 0.28 + (outward - 10.0) * 0.045, pad)
	match section["challenge"]:
		"bridge":
			h -= 4.1 * (1.0 - smoothstep(2.25, 2.7, d)) * (1.0 - smoothstep(7.0, 17.0, absf(lateral)))
		"traction":
			var bank: float = smoothstep(3.1, 6.2, absf(lateral))
			var islands := 0.53 * sin(lateral * 0.83 + distance * 0.48) + 0.31 * cos(lateral * 0.57 - distance * 0.91)
			var pools := (1.0 - smoothstep(6.8, 10.8, d)) * (1.0 - smoothstep(10.0, 18.0, absf(lateral)))
			h -= 0.55 * (1.0 - smoothstep(3.5, 8.0, d)) * (1.0 - smoothstep(3.0, 14.0, absf(lateral)))
			h += bank * islands * pools
		"ford":
			h -= 0.65 * (1.0 - smoothstep(2.0, 8.5, d)) * (1.0 - smoothstep(6.0, 25.0, absf(lateral)))
			var gorge := (1.0-smoothstep(3.4, 9.6, d)) * smoothstep(9.0, 15.0, lateral)
			if gorge > 0.0:
				var rim: float = smoothstep(FALLS_X - 0.48, FALLS_X + 0.17, lateral)
				var riverbed := grade(float(section["obstacle_at"])) + lerpf(-0.91, FALLS_HEIGHT - 0.14, rim)
				riverbed += smoothstep(2.14, 5.8, d) * (0.37 + absf(crags) * 1.4)
				h = lerpf(h, riverbed, gorge)
			var bank_band := smoothstep(4.8, 6.5, d) * (1.0 - smoothstep(8.0, 12.0, d))
			bank_band *= smoothstep(3.1, 6.4, absf(lateral)) * (1.0 - smoothstep(19.0, 24.1, absf(lateral)))
			h = lerpf(h, maxf(h, grade(float(section["obstacle_at"])) + 0.43), bank_band)

	return h

func point(s: float, lateral: float = 0.0) -> Vector3:
	return Vector3(center_x(s) + lateral, height(s, lateral), -s)

func falls_lip(at: float) -> Vector3:
	return Vector3(center_x(at) + FALLS_X, grade(at) + FALLS_HEIGHT, -at)

func current_at(world: Vector3) -> float:
	var s := -world.z
	var section := segments[index_at(s)]
	if section["challenge"] != "ford":
		return 0.0
	var at: float = float(section["obstacle_at"])
	var distance: float = absf(s - at)
	var lateral := world.x - center_x(s)
	var level: float = grade(at)
	if lateral >= FALLS_X and lateral < 34.2 and distance < 2.15 and absf(world.y - level - FALLS_HEIGHT) < 0.45:
		return 3.4
	if distance >= 4.1 or absf(lateral) > FALLS_X or world.y > level + RIVER_SURFACE - 0.11 or world.y < level - 1.6:
		return 0.0
	if height(s, lateral) >= level + RIVER_SURFACE:
		return 0.0
	return 1.2 + smoothstep(7.0, 22.0, lateral) * 1.62

func heading(s: float) -> float:
	return atan2(center_x(s - 0.5) - center_x(s + 0.5), 1.0)

func wetness(s: float, lateral: float) -> float:
	var section := segments[index_at(s)]
	if section["challenge"] not in ["traction", "ford", "bridge"]:
		return 0.0
	var distance: float = absf(s - float(section["obstacle_at"]))
	return (1.0 - smoothstep(2.0, 11.0, distance)) * (1.0 - smoothstep(18.0, 35.0, absf(lateral)))

func color(s: float, x: float) -> Color:
	var i: int = index_at(s)
	var main: Color = _theme_color(i, s, x)
	var local := s - float(segments[i]["start"])
	if local < 24.0 and i > 0:
		main = _theme_color(i - 1, s, x).lerp(main, smoothstep(-24.0, 24.0, local))
	elif local > SEGMENT - 24.0 and i + 1 < segments.size():
		main = main.lerp(_theme_color(i + 1, s, x), smoothstep(-24.0, 24.0, local - SEGMENT))
	return main.lightened(_noise.get_noise_2d(x * 2.0, s * 2.0) * 0.16)

func _theme_color(index: int, s: float, x: float) -> Color:
	var section := segments[index]
	var palette: Array = THEMES[section["id"]]["palette"]
	var ground: Color = Color(palette[0])
	var dirt := Color(palette[1]).lerp(ground, 0.48)
	var shift := _noise.get_noise_2d(s * 2.3, 9.1) * 0.36
	var tire_track := 1.0 - smoothstep(0.08, 0.36, absf(absf(x + shift) - 0.86))
	var damp_patch: float = smoothstep(-0.54, 0.31, _noise.get_noise_2d(x * 4.0, s * 2.7))
	var trace := tire_track * (0.26 + damp_patch * 0.64)
	var worn_ground := (1.0 - smoothstep(1.3, 2.15, absf(x + shift))) * damp_patch * 0.21
	var branch := branch_width(s, section) * float(section["side"])
	var footpath: float = 0.0
	if absf(branch) > ROAD_HALF:
		footpath = (1.0 - smoothstep(0.22, 1.06, absf(x - branch))) * (0.21 + damp_patch * 0.34)
	var color_value := ground.lerp(dirt, maxf(trace, maxf(worn_ground, footpath)))
	var at: float = float(section["obstacle_at"])
	if section["challenge"] in ["bridge", "ford", "traction"]:
		var wetness := (1.0 - smoothstep(3.0, 10.0, absf(s - at))) * (1.0 - smoothstep(7.0, 19.0, absf(x)))
		color_value = color_value.lerp(Color("554c3a") if section["challenge"] == "traction" else Color("536763"), wetness * 0.86)
	return color_value
