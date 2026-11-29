class_name MapData extends RefCounted
## Deterministic procedural map: pure data, no nodes. Same seed -> same map on every peer
## (and in the documentary replay). MapBuilder turns it into a scene.
##
## Pipeline: heights -> camp -> plateau + ramp -> river + waterfall -> ponds -> POIs
## -> A* path network (bridges where it crosses water) -> vegetation zones -> spawns.
## generate() retries with a derived seed until every POI is reachable.

var seed := 0
var biome_id := "jungle"
var biome: Dictionary
var n := 120
var cell := 2.0
var half := 120.0
var wl := 0.0
var h := PackedFloat32Array()        # (n+1)^2 vertex heights
var pathv := PackedFloat32Array()    # (n+1)^2 path strength 0..1
var dens := PackedFloat32Array()     # (n+1)^2 vegetation density 0..1
var pois := []                       # [{type, pos, r, yaw}]
var decor := {}                      # "type:variant" -> [Transform3D]
var colliders := []                  # [type, Transform3D]
var bridges := []                    # [[a, b]]
var falls := {}
var spawns := {"monkey": [], "croc": [], "cassowary": []}
var shore := []                      # land points right next to water
var items := []                      # [{type, pos}] world items (side tasks)
var camp := Vector3.ZERO
var jeep := Vector3.ZERO
var radio := Vector3.ZERO
var player_spawns := []
var plateau := {}
var river_pts := []
var valid := true

# ------------------------------------------------------------------ public API
static func generate(p_seed: int, p_biome := "jungle") -> MapData:
	var m: MapData = null
	for attempt in 6:
		m = MapData.new()
		m._build(p_seed + attempt * 7919, p_biome)
		if m.valid:
			m.seed = p_seed  # keep the requested seed as identity (attempt is deterministic)
			return m
	return m

func vi(i: int, j: int) -> int:
	return j * (n + 1) + i

func vx(i: int) -> float:
	return (i - n * 0.5) * cell

func height_at(x: float, z: float) -> float:
	var fx := clampf(x / cell + n * 0.5, 0.0, n - 0.001)
	var fz := clampf(z / cell + n * 0.5, 0.0, n - 0.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(h[vi(i, j)], h[vi(i + 1, j)], tx)
	var b := lerpf(h[vi(i, j + 1)], h[vi(i + 1, j + 1)], tx)
	return lerpf(a, b, tz)

func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, height_at(p.x, p.z), p.z)

func is_water(x: float, z: float) -> bool:
	return height_at(x, z) < wl - 0.15

func slope_at(x: float, z: float) -> float:
	var e := 1.0
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector2(dx, dz).length() / (2.0 * e)

func in_bounds(x: float, z: float, margin := 0.78) -> bool:
	return absf(x) < half * margin and absf(z) < half * margin

func walkable(x: float, z: float) -> bool:
	return in_bounds(x, z) and not is_water(x, z) and slope_at(x, z) < 0.9

func path_at(x: float, z: float) -> float:
	var i := clampi(int(round(x / cell + n * 0.5)), 0, n)
	var j := clampi(int(round(z / cell + n * 0.5)), 0, n)
	return pathv[vi(i, j)]

func random_land_near(p: Vector3, r: float, rng: RandomNumberGenerator, tries := 20) -> Vector3:
	for k in tries:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * r
		var x := p.x + cos(a) * d
		var z := p.z + sin(a) * d
		if walkable(x, z):
			return Vector3(x, height_at(x, z), z)
	return ground(p)

func nearest_shore(p: Vector3) -> Vector3:
	var best := Vector3.INF
	var bd := INF
	for s in shore:
		var d: float = p.distance_squared_to(s)
		if d < bd:
			bd = d
			best = s
	return best

func poi(type: String) -> Dictionary:
	for p in pois:
		if p["type"] == type:
			return p
	return {}

func pois_of(type: String) -> Array:
	return pois.filter(func(p): return p["type"] == type)

## Water-surface point near p (for crocodiles).
func random_water_near(p: Vector3, r: float, rng: RandomNumberGenerator) -> Vector3:
	for k in 30:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * r
		var x := p.x + cos(a) * d
		var z := p.z + sin(a) * d
		if height_at(x, z) < wl - 0.9 and in_bounds(x, z, 0.9):
			return Vector3(x, wl, z)
	return Vector3(p.x, wl, p.z)

# ------------------------------------------------------------------ generation
func _build(s: int, b: String) -> void:
	biome_id = b
	biome = Content.definition("biome", b)
	if biome.is_empty():
		biome = Content.definition("biome", "jungle")
	n = int(biome["grid"])
	cell = float(biome["cell"])
	half = n * cell * 0.5
	wl = float(biome["water_level"])
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	var nz1 := FastNoiseLite.new()
	nz1.seed = s
	nz1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz1.frequency = 0.011
	nz1.fractal_octaves = 3
	var nz2 := FastNoiseLite.new()
	nz2.seed = s + 1
	nz2.frequency = 0.06
	var nz3 := FastNoiseLite.new()
	nz3.seed = s + 2
	nz3.frequency = 0.028
	var cnt := (n + 1) * (n + 1)
	h.resize(cnt)
	pathv.resize(cnt)
	dens.resize(cnt)
	var amp := float(biome["hill_amp"])
	var rim := float(biome["rim_height"])
	for j in n + 1:
		for i in n + 1:
			var x := vx(i)
			var z := vx(j)
			var hv := 2.6 + nz1.get_noise_2d(x, z) * amp + nz2.get_noise_2d(x, z) * 0.6
			hv = maxf(hv, 1.0 + nz2.get_noise_2d(z, x) * 0.3)
			var e := maxf(absf(x), absf(z)) / half
			if e > 0.8:
				hv += pow((e - 0.8) / 0.2, 2.0) * rim
			h[vi(i, j)] = hv
			dens[vi(i, j)] = clampf(nz3.get_noise_2d(x, z) * 0.75 + 0.5, 0.0, 1.0)

	# --- camp (south)
	camp = Vector3(rng.randf_range(-35, 35), 0, half * 0.68)
	_flatten(camp, 13.0, maxf(height_at(camp.x, camp.z), 1.8))
	camp.y = height_at(camp.x, camp.z)

	# --- plateau with ruins (north) + ramp toward camp
	var pc := Vector3(rng.randf_range(-45, 45), 0, -half * 0.52)
	var pr := rng.randf_range(20.0, 25.0)
	var ptop := height_at(pc.x, pc.z) + float(biome["plateau_height"])
	for j in n + 1:
		for i in n + 1:
			var x := vx(i)
			var z := vx(j)
			var d := Vector2(x - pc.x, z - pc.z).length() + nz2.get_noise_2d(x * 2.0, z * 2.0) * 3.0
			var t := smoothstep(pr + 2.5, pr - 1.0, d)
			if t > 0.0:
				h[vi(i, j)] = lerpf(h[vi(i, j)], ptop + nz2.get_noise_2d(x, z) * 0.3, t)
	var to_camp := Vector3(camp.x - pc.x, 0, camp.z - pc.z).normalized()
	var ramp_dir := to_camp.rotated(Vector3.UP, rng.randf_range(-0.5, 0.5))
	var ra := pc + ramp_dir * (pr - 3.0)
	var rb := pc + ramp_dir * (pr + 26.0)
	var rb_h := height_at(rb.x, rb.z)
	for j in n + 1:
		for i in n + 1:
			var p := Vector3(vx(i), 0, vx(j))
			var info := _seg_info(p, ra, rb)
			var d: float = info[0]
			if d < 7.0:
				var target := lerpf(ptop, rb_h, smoothstep(0.0, 1.0, info[1]))
				var w := smoothstep(7.0, 3.5, d)
				var idx := vi(i, j)
				h[idx] = lerpf(h[idx], maxf(h[idx], target) if d < 3.5 else lerpf(h[idx], target, 0.5), w)
	plateau = {"center": Vector3(pc.x, ptop, pc.z), "r": pr, "top": ptop, "ramp_dir": ramp_dir}

	# --- river from a waterfall on the plateau side, bending south then to an edge
	var side := -1.0 if pc.x > 0.0 else 1.0
	if rng.randf() < 0.3:
		side = -side
	var sdir := Vector3(side, 0, 0.25).normalized()
	if sdir.dot(ramp_dir) > 0.6:
		sdir = Vector3(-side, 0, 0.25).normalized()
		side = -side
	var fstart := pc + sdir * (pr + 1.5)
	var target_pt := Vector3(side * half * 1.15, 0, rng.randf_range(-5, 45))
	var p := fstart
	var dir := Vector3(sdir.x * 0.5, 0, 0.85).normalized()
	river_pts = [p]
	for k in 80:
		var to_t := (target_pt - p).normalized()
		var wob := nz1.get_noise_2d(p.x * 3.0, p.z * 3.0) * 0.6
		dir = (dir * 0.72 + to_t * 0.28 + Vector3(-dir.z, 0, dir.x) * wob * 0.35).normalized()
		p += dir * 6.0
		river_pts.append(p)
		if absf(p.x) > half * 1.05 or absf(p.z) > half * 1.05:
			break
	for j in n + 1:
		for i in n + 1:
			var x := vx(i)
			var z := vx(j)
			var q := Vector3(x, 0, z)
			if Vector2(x - pc.x, z - pc.z).length() < pr - 0.5:
				continue
			var d := _poly_dist(q, river_pts)
			var w := 4.2 + nz2.get_noise_2d(x * 0.5, z * 0.5) * 1.2
			_carve(i, j, d, w, 1.7, 4.5)
	var fall_top := pc + sdir * (pr - 1.5)
	falls = {"top": Vector3(fall_top.x, ptop + 0.2, fall_top.z), "bottom": Vector3(fstart.x, wl, fstart.z), "dir": sdir, "width": 5.0}

	# --- ponds
	var pond_n := rng.randi_range(biome["ponds"][0], biome["ponds"][1])
	var ponds := []
	for k in 60:
		if ponds.size() >= pond_n:
			break
		var c := Vector3(rng.randf_range(-half * 0.62, half * 0.62), 0, rng.randf_range(-half * 0.6, half * 0.62))
		if c.distance_to(camp) < 38 or Vector2(c.x - pc.x, c.z - pc.z).length() < pr + 14 or _poly_dist(c, river_pts) < 22:
			continue
		var ok := true
		for o in ponds:
			if c.distance_to(o) < 40:
				ok = false
		if not ok:
			continue
		ponds.append(c)
		var r := rng.randf_range(8.0, 12.0)
		for j in n + 1:
			for i in n + 1:
				var x := vx(i)
				var z := vx(j)
				var ang := atan2(z - c.z, x - c.x)
				var rr := r * (1.0 + 0.22 * sin(ang * 3.0 + k) + nz2.get_noise_2d(x, z) * 0.15)
				var d := Vector2(x - c.x, z - c.z).length()
				_carve(i, j, d, rr, 1.9, 4.0)
	for c in ponds:
		pois.append({"type": "pond", "pos": Vector3(c.x, wl, c.z), "r": 10.0})
	pois.append({"type": "camp", "pos": camp, "r": 14.0})
	pois.append({"type": "ruins", "pos": Vector3(pc.x, ptop, pc.z), "r": 14.0, "yaw": atan2(ramp_dir.x, ramp_dir.z)})
	pois.append({"type": "falls", "pos": (falls["top"] + falls["bottom"]) * 0.5, "r": 6.0})

	# --- POIs on land
	var place := func(type: String, min_camp: float, min_sep: float, prefer_water: bool, r: float) -> bool:
		var best := Vector3.INF
		var best_score := -INF
		for t in 50:
			var c := Vector3(rng.randf_range(-half * 0.68, half * 0.68), 0, rng.randf_range(-half * 0.66, half * 0.68))
			if not walkable(c.x, c.z) or slope_at(c.x, c.z) > 0.35:
				continue
			if c.distance_to(Vector3(camp.x, 0, camp.z)) < min_camp:
				continue
			if Vector2(c.x - pc.x, c.z - pc.z).length() < pr + 8:
				continue
			if _poly_dist(c, river_pts) < 9.0:
				continue
			var bad := false
			var mind := INF
			for o in pois:
				var dd := Vector2(c.x - o["pos"].x, c.z - o["pos"].z).length()
				mind = minf(mind, dd)
				if dd < (min_sep if o["type"] != "pond" else 14.0):
					bad = true
			if bad:
				continue
			var score := mind * 0.2 + rng.randf() * 5.0
			if prefer_water:
				var wd := INF
				for pc2 in ponds:
					wd = minf(wd, c.distance_to(pc2))
				wd = minf(wd, _poly_dist(c, river_pts))
				score -= absf(wd - 20.0) * 0.6
			if score > best_score:
				best_score = score
				best = c
		if best == Vector3.INF:
			return false
		best.y = height_at(best.x, best.z)
		pois.append({"type": type, "pos": best, "r": r, "yaw": rng.randf() * TAU})
		return true
	var groves := rng.randi_range(biome["monkey_groves"][0], biome["monkey_groves"][1])
	for k in groves:
		place.call("grove", 35.0, 38.0, true, 7.0)
	var terrs := rng.randi_range(biome["cass_territories"][0], biome["cass_territories"][1])
	for k in terrs:
		place.call("territory", 50.0, 35.0, false, 10.0)
	place.call("tower", 40.0, 30.0, false, 6.0)
	place.call("crash", 55.0, 30.0, false, 6.0)
	place.call("meadow", 35.0, 28.0, false, 8.0)
	for t in ["tower", "crash", "territory", "meadow"]:
		for pp in pois_of(t):
			_flatten(pp["pos"], pp["r"] * 0.8, pp["pos"].y)
	if pois_of("grove").is_empty() or pois_of("territory").is_empty() or ponds.is_empty():
		valid = false
		return

	# --- path network (A* on cells), bridges where it crosses the river
	_paths(rng)
	if not valid:
		return

	# --- shore points (land vertices next to water)
	for j in range(2, n - 1):
		for i in range(2, n - 1):
			var hv := h[vi(i, j)]
			if hv > wl + 0.05 and hv < wl + 0.8:
				var nearw := false
				for o in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
					if h[vi(i + o[0], j + o[1])] < wl - 0.4:
						nearw = true
				if nearw and in_bounds(vx(i), vx(j), 0.8):
					shore.append(Vector3(vx(i), hv, vx(j)))

	_vegetation(rng)
	_spawns(rng, ponds)

func _flatten(c: Vector3, r: float, target: float) -> void:
	for j in n + 1:
		for i in n + 1:
			var d := Vector2(vx(i) - c.x, vx(j) - c.z).length()
			if d < r + 5.0:
				var t := smoothstep(r + 5.0, r, d)
				h[vi(i, j)] = lerpf(h[vi(i, j)], target, t)

func _carve(i: int, j: int, d: float, w: float, depth: float, bank: float) -> void:
	var idx := vi(i, j)
	if d < w:
		var bed := wl - 0.25 - depth * (1.0 - pow(d / w, 2.0))
		h[idx] = minf(h[idx], bed)
	elif d < w + bank:
		var t := (d - w) / bank
		var target := lerpf(wl - 0.25, h[idx], smoothstep(0.0, 1.0, t))
		h[idx] = minf(h[idx], maxf(target, wl - 0.25 + t * 0.6))

func _seg_info(p: Vector3, a: Vector3, b: Vector3) -> Array:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var ap := Vector2(p.x - a.x, p.z - a.z)
	var t := clampf(ap.dot(ab) / ab.length_squared(), 0.0, 1.0)
	return [(ap - ab * t).length(), t]

func _poly_dist(p: Vector3, pts: Array) -> float:
	var best := INF
	for k in pts.size() - 1:
		var a: Vector3 = pts[k]
		var b: Vector3 = pts[k + 1]
		if absf(p.x - a.x) > 40.0 and absf(p.x - b.x) > 40.0:
			continue
		if absf(p.z - a.z) > 40.0 and absf(p.z - b.z) > 40.0:
			continue
		best = minf(best, _seg_info(p, a, b)[0])
	return best

func _cell_h(i: int, j: int) -> float:
	return (h[vi(i, j)] + h[vi(i + 1, j)] + h[vi(i, j + 1)] + h[vi(i + 1, j + 1)]) * 0.25

func _paths(rng: RandomNumberGenerator) -> void:
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, n, n)
	g.cell_size = Vector2(cell, cell)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	var nz := FastNoiseLite.new()
	nz.seed = rng.randi()
	nz.frequency = 0.15
	for j in n:
		for i in n:
			var ch := _cell_h(i, j)
			var sl := maxf(absf(h[vi(i, j)] - h[vi(i + 1, j + 1)]), absf(h[vi(i + 1, j)] - h[vi(i, j + 1)])) / (cell * 1.414)
			var x := vx(i) + cell * 0.5
			var z := vx(j) + cell * 0.5
			if not in_bounds(x, z, 0.8) or sl > 0.75:
				g.set_point_solid(Vector2i(i, j), true)
				continue
			var w := 1.0 + sl * 8.0 + (nz.get_noise_2d(x, z) + 1.0) * 0.6
			if ch < wl - 0.15:
				w += 28.0
			elif ch < wl + 0.4:
				w += 3.0
			g.set_point_weight_scale(Vector2i(i, j), w)
	var start := _cell_of(camp)
	var targets := pois.filter(func(p): return p["type"] != "camp" and p["type"] != "pond" and p["type"] != "falls")
	targets.sort_custom(func(a, b): return a["pos"].distance_to(camp) < b["pos"].distance_to(camp))
	var ruins_t: Dictionary = poi("ruins")
	for t in targets:
		var goal := _cell_of(t["pos"])
		if t["type"] == "ruins":
			goal = _cell_of(t["pos"] + plateau["ramp_dir"] * 8.0)
		if g.is_point_solid(goal):
			goal = _nearest_free(g, goal)
		var ids := g.get_id_path(start, goal)
		if ids.is_empty():
			valid = false
			return
		var water_run := []
		var last_land := Vector2i(-1, -1)
		for c in ids:
			var is_w := _cell_h(c.x, c.y) < wl - 0.15
			if is_w:
				water_run.append(c)
			else:
				if water_run.size() > 0 and last_land.x >= 0:
					_add_bridge(last_land, c)
				water_run.clear()
				last_land = c
				_stamp_path(c)
			g.set_point_weight_scale(c, 0.35 if not is_w else 0.5)
	# make sure the ruins plateau stairs connect: stamp toward the temple
	if not ruins_t.is_empty():
		var a: Vector3 = ruins_t["pos"] + plateau["ramp_dir"] * 8.0
		for k in 6:
			_stamp_path(_cell_of(a.lerp(ruins_t["pos"], k / 5.0)))
	# smooth paths a little
	var hh := h.duplicate()
	for j in range(1, n):
		for i in range(1, n):
			var idx := vi(i, j)
			if pathv[idx] > 0.3 and hh[idx] > wl:
				var avg := (hh[vi(i - 1, j)] + hh[vi(i + 1, j)] + hh[vi(i, j - 1)] + hh[vi(i, j + 1)] + hh[idx] * 2.0) / 6.0
				h[idx] = lerpf(hh[idx], avg, 0.7)

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell + n * 0.5), 0, n - 1), clampi(int(p.z / cell + n * 0.5), 0, n - 1))

func _cell_pos(c: Vector2i) -> Vector3:
	var x := vx(c.x) + cell * 0.5
	var z := vx(c.y) + cell * 0.5
	return Vector3(x, height_at(x, z), z)

func _nearest_free(g: AStarGrid2D, c: Vector2i) -> Vector2i:
	for r in range(1, 8):
		for dj in range(-r, r + 1):
			for di in range(-r, r + 1):
				var q := c + Vector2i(di, dj)
				if g.is_in_boundsv(q) and not g.is_point_solid(q):
					return q
	return c

func _stamp_path(c: Vector2i) -> void:
	for dj in range(-1, 3):
		for di in range(-1, 3):
			var i := c.x + di
			var j := c.y + dj
			if i < 0 or j < 0 or i > n or j > n:
				continue
			var d := Vector2(i - c.x - 0.5, j - c.y - 0.5).length()
			var s := clampf(1.6 - d, 0.0, 1.0)
			pathv[vi(i, j)] = maxf(pathv[vi(i, j)], s)

func _add_bridge(a: Vector2i, b: Vector2i) -> void:
	var pa := _cell_pos(a)
	var pb := _cell_pos(b)
	for br in bridges:
		if br[0].distance_to(pa) < 10.0 or br[1].distance_to(pb) < 10.0:
			return
	var dir := (pb - pa)
	dir.y = 0
	dir = dir.normalized()
	pa -= dir * 1.2
	pb += dir * 1.2
	var y := maxf(height_at(pa.x, pa.z), height_at(pb.x, pb.z)) + 0.25
	pa.y = y
	pb.y = y
	bridges.append([pa, pb])

func _near_bridge(x: float, z: float, r: float) -> bool:
	for br in bridges:
		var info := _seg_info(Vector3(x, 0, z), br[0], br[1])
		if info[0] < r:
			return true
	return false

# ------------------------------------------------------------------ vegetation
func _clear_radius(x: float, z: float) -> bool:
	for p in pois:
		var r: float = p["r"]
		if p["type"] == "pond":
			continue
		if Vector2(x - p["pos"].x, z - p["pos"].z).length() < r:
			return true
	if plateau and Vector2(x - plateau["center"].x, z - plateau["center"].z).length() < 13.0:
		return true
	if Vector2(x - falls["bottom"].x, z - falls["bottom"].z).length() < 4.0:
		return true
	return _near_bridge(x, z, 3.0)

const SMALL_DECOR := {"bush": 0.75, "fern": 0.72, "flower": 0.8}

func _add_decor(type: String, xf: Transform3D, rng: RandomNumberGenerator) -> void:
	if SMALL_DECOR.has(type):
		xf.basis = xf.basis.scaled(Vector3.ONE * SMALL_DECOR[type])
	var key := "%s:%d" % [type, rng.randi() % 3]
	if not decor.has(key):
		decor[key] = []
	decor[key].append(xf)
	if Decor.COLLIDE.has(type):
		colliders.append([type, xf])

func _pick(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return k
	return weights.keys()[0]

func _vegetation(rng: RandomNumberGenerator) -> void:
	var step := 2.7
	var cnt := int(half * 2.0 / step)
	for gj in cnt:
		for gi in cnt:
			var x := -half + (gi + rng.randf()) * step
			var z := -half + (gj + rng.randf()) * step
			var hv := height_at(x, z)
			if hv < wl + 0.12:
				continue
			var e := maxf(absf(x), absf(z)) / half
			var i := clampi(int(round(x / cell + n * 0.5)), 0, n)
			var j := clampi(int(round(z / cell + n * 0.5)), 0, n)
			var dv := dens[vi(i, j)]
			var on_path := path_at(x, z) > 0.05
			var sl := slope_at(x, z)
			var yaw := rng.randf() * TAU
			var sc := rng.randf_range(0.8, 1.25)
			var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(x, hv - 0.05, z))
			if e > 0.8:
				if rng.randf() < 0.75:
					_add_decor("tree_big" if rng.randf() < 0.7 else "palm", xf, rng)
				continue
			if _clear_radius(x, z):
				if rng.randf() < 0.08:
					_add_decor("flower" if rng.randf() < 0.5 else "fern", xf, rng)
				continue
			if on_path:
				if path_at(x, z) < 0.4 and rng.randf() < 0.25:
					_add_decor("fern", xf, rng)
				continue
			if sl > 0.7:
				if rng.randf() < 0.25:
					_add_decor("rock", xf, rng)
				continue
			var weights: Dictionary
			var chance := 0.55
			if dv > 0.62:
				weights = biome["decor_thicket"]
				chance = 0.9
			elif dv < 0.3:
				weights = biome["decor_clearing"]
				chance = 0.3
			else:
				weights = biome["decor_normal"]
			if rng.randf() > chance:
				continue
			var t := _pick(weights, rng)
			if hv < wl + 1.2 and rng.randf() < 0.5:
				t = "palm" if rng.randf() < 0.6 else "bush"
			if (t == "tree_big" or t == "palm" or t == "tree_small") and path_at(x + 2, z) + path_at(x - 2, z) + path_at(x, z + 2) + path_at(x, z - 2) > 0.1:
				t = "bush"
			_add_decor(t, xf, rng)
	# plateau rim trees + stuff around the falls
	for k in 18:
		var a := rng.randf() * TAU
		var c: Vector3 = plateau["center"]
		var r: float = plateau["r"] - rng.randf_range(2.0, 6.0)
		var x := c.x + cos(a) * r
		var z := c.z + sin(a) * r
		if _clear_radius(x, z) or path_at(x, z) > 0.05:
			continue
		_add_decor("palm" if rng.randf() < 0.5 else "tree_small", Transform3D(Basis(Vector3.UP, a), Vector3(x, height_at(x, z) - 0.05, z)), rng)
	# fruit trees at groves, flowers at meadow
	for g in pois_of("grove"):
		var c: Vector3 = g["pos"]
		for k in rng.randi_range(3, 5):
			var a := TAU * k / 4.0 + rng.randf() * 0.8
			var p := Vector3(c.x + cos(a) * rng.randf_range(4.0, 7.0), 0, c.z + sin(a) * rng.randf_range(4.0, 7.0))
			p.y = height_at(p.x, p.z) - 0.05
			_add_decor("fruit_tree", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p), rng)
	for m in pois_of("meadow"):
		for k in 22:
			var p := random_land_near(m["pos"], 8.0, rng)
			_add_decor("flower", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p), rng)

func _spawns(rng: RandomNumberGenerator, ponds: Array) -> void:
	for g in pois_of("grove"):
		var cnt := rng.randi_range(biome["monkeys_per_grove"][0], biome["monkeys_per_grove"][1])
		for k in cnt:
			spawns["monkey"].append({"pos": random_land_near(g["pos"], 6.0, rng), "home": g["pos"], "baby": k == 1})
	for t in pois_of("territory"):
		spawns["cassowary"].append({"pos": random_land_near(t["pos"], 3.0, rng), "home": t["pos"]})
	# crocs: guarantee one per pond, the rest along the river
	var croc_n := rng.randi_range(biome["croc_count"][0], biome["croc_count"][1])
	var homes := []
	for c in ponds:
		homes.append(Vector3(c.x, wl, c.z))
	var river_mid := []
	for k in range(3, river_pts.size() - 2, 4):
		var rp: Vector3 = river_pts[k]
		if in_bounds(rp.x, rp.z, 0.75) and height_at(rp.x, rp.z) < wl - 0.8:
			river_mid.append(Vector3(rp.x, wl, rp.z))
	for i in range(river_mid.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var point = river_mid[i]
		river_mid[i] = river_mid[j]
		river_mid[j] = point
	for rp in river_mid:
		if homes.size() >= croc_n:
			break
		var far := true
		for o in homes:
			if o.distance_to(rp) < 25.0:
				far = false
		if far:
			homes.append(rp)
	for hpos in homes:
		spawns["croc"].append({"pos": random_water_near(hpos, 4.0, rng), "home": hpos})
	# side-task items
	for c in pois_of("crash"):
		items.append({"type": "lost_case", "pos": random_land_near(c["pos"], 3.0, rng) + Vector3(0, 0.6, 0), "task": "lost_case"})
	for m in pois_of("meadow"):
		for k in 4:
			items.append({"type": "orchid", "pos": random_land_near(m["pos"], 7.0, rng) + Vector3(0, 0.4, 0), "task": "orchids"})
	# camp layout (matches Decor.camp offsets)
	jeep = camp + Vector3(4.5, 0, 1.5)
	radio = camp + Vector3(0.5, 0, -3.0)
	for k in 6:
		player_spawns.append(camp + Vector3(-1.5 + (k % 3) * 1.5, 0.5, 0.5 + (k / 3) * 1.5))
