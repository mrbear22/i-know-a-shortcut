class_name Docu extends RefCounted
## Builds the post-expedition documentary from REAL recorded clips and events:
## 1. find candidate moments (chaos events seen on camera, documented behaviours),
## 2. rank by value with variety, keep chronological order,
## 3. pair each with a calm narrator setup line (and an oblivious remark after chaos),
## 4. trim each clip to a short window and pack only those frames.
## Output: {segments:[...], clips:{id: trimmed clip}, map:{seed,biome}, highlights:[...]}

const WINDOW := 7.0

static func build(report: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(report["seed"]) + 7
	var clips: Array = report["clips"].filter(func(c): return not c.get("audio_only", false))
	var moments := []
	for c in clips:
		var dur: float = c["dur"]
		for e in c["events"]:
			var key := "event.%s.setup" % e["type"]
			if NarrationDB.has_key(key) or NarrationDB.has_key("event.%s.after" % e["type"]):
				moments.append({"clip": c, "t": float(e["t"]), "value": 30.0 + float(e.get("value", 0)) * 1.5, "kind": "event", "type": e["type"], "who": e["data"].get("name", ""), "species": e["data"].get("species", "")})
		for key in c["aspects"]:
			var a: Dictionary = c["aspects"][key]
			if a["done"]:
				var rar := float(SpeciesDB.aspect(key).get("rarity", 5))
				moments.append({"clip": c, "t": float(a.get("at", 0.0)) + 0.5, "value": rar * (0.5 + a["q"]), "kind": "aspect", "type": key, "who": c.get("operator", ""), "species": key.split(".")[0]})
		if c["pov"] == "monkey" and dur > 3.0:
			moments.append({"clip": c, "t": 1.0, "value": 55.0, "kind": "event", "type": "camera_stolen", "who": c.get("operator", ""), "species": "monkey"})
	# rank with variety: one moment per (clip, type), diminishing per type
	moments.sort_custom(func(a, b): return a["value"] > b["value"])
	var chosen := []
	var used_types := {}
	var used_windows := []
	for m in moments:
		if chosen.size() >= 6:
			break
		var tkey: String = m["type"]
		if used_types.get(tkey, 0) >= 1 and m["kind"] == "aspect":
			continue
		if used_types.get(tkey, 0) >= 2:
			continue
		var overlap := false
		for w in used_windows:
			if w[0] == m["clip"]["id"] and absf(w[1] - m["t"]) < WINDOW:
				overlap = true
		if overlap:
			continue
		used_types[tkey] = used_types.get(tkey, 0) + 1
		used_windows.append([m["clip"]["id"], m["t"]])
		chosen.append(m)
	chosen.sort_custom(func(a, b): return a["clip"]["start"] + a["t"] < b["clip"]["start"] + b["t"])

	var segments := []
	var out_clips := {}
	var highlights := []
	segments.append({"type": "title", "text": "ДИКА ПРИРОДА\nз командою «%s»" % report.get("team", ""), "dur": 3.0})
	segments.append({"type": "aerial", "line": NarrationDB.pick("intro", rng), "dur": 5.5})
	if chosen.is_empty():
		segments.append({"type": "aerial", "line": NarrationDB.pick("no_footage", rng), "dur": 6.0})
	var chaos_n := 0
	for m in chosen:
		var c: Dictionary = m["clip"]
		var t0 := maxf(0.0, m["t"] - (2.0 if m["kind"] == "event" else 1.0))
		var t1 := minf(float(c["dur"]), t0 + WINDOW)
		t0 = maxf(0.0, t1 - WINDOW)
		var tokens := {"player": m["who"] if m["who"] != "" else "Наш оператор", "team": report.get("team", "")}
		var setup := ""
		var after := ""
		if m["kind"] == "event":
			chaos_n += 1
			setup = NarrationDB.pick("event.%s.setup" % m["type"], rng, tokens)
			after = NarrationDB.pick("event.%s.after" % m["type"], rng, tokens)
			highlights.append(_highlight(m))
		else:
			setup = NarrationDB.pick("aspect." + m["type"], rng, tokens)
			highlights.append("Знято: " + SpeciesDB.aspect_name(m["type"]))
		if setup == "":
			setup = NarrationDB.pick("filler", rng, tokens)
		var cid: int = c["id"]
		if not out_clips.has(cid):
			out_clips[cid] = c
		segments.append({"type": "clip", "clip": cid, "t0": t0, "t1": t1, "line": setup, "after": after, "pov": c["pov"], "operator": c.get("operator", "")})
	var outro_key := "outro_good"
	if report.get("wiped", false) or not report.get("contract_done", false):
		outro_key = "outro_fail" if report.get("wiped", false) else "outro_chaos"
	elif chaos_n >= 2:
		outro_key = "outro_chaos"
	segments.append({"type": "aerial", "line": NarrationDB.pick(outro_key, rng), "dur": 5.0})
	segments.append({"type": "title", "text": "Знімальна група:\n" + "\n".join(report.get("players", [])), "dur": 3.5})
	# trim clips to the windows actually used (keeps the library small)
	var trimmed := {}
	for cid in out_clips:
		var wins := []
		for s in segments:
			if s["type"] == "clip" and s["clip"] == cid:
				wins.append([s["t0"], s["t1"]])
		trimmed[cid] = trim(out_clips[cid], wins)
	return {"segments": segments, "clips": trimmed, "map": report["map"], "highlights": highlights}

static func _highlight(m: Dictionary) -> String:
	var who: String = m["who"] if m["who"] != "" else "Хтось"
	match m["type"]:
		"camera_stolen": return "Мавпа вкрала камеру (%s)" % who
		"monkey_steal": return "Мавпа поцупила спорядження у %s" % who
		"knocked_croc": return "%s познайомився з крокодилом" % who
		"knocked_cassowary": return "%s отримав копняка від казуара" % who
		"fruit_hit": return "%s отримав фруктом" % who
		"fell_water": return "%s скупався" % who
		"downed": return "%s відключився" % who
	return m["type"]

## Keep only frames inside the given [t0, t1] windows.
static func trim(c: Dictionary, wins: Array) -> Dictionary:
	var frames: PackedFloat32Array = c["frames"]
	var offs: PackedInt32Array = c["offsets"]
	var nf := PackedFloat32Array()
	var no := PackedInt32Array()
	for i in offs.size():
		var o := offs[i]
		var ft := frames[o]
		var keep := false
		for w in wins:
			if ft >= w[0] - 0.2 and ft <= w[1] + 0.2:
				keep = true
		if not keep:
			continue
		var end := offs[i + 1] if i + 1 < offs.size() else frames.size()
		no.append(nf.size())
		nf.append_array(frames.slice(o, end))
	var out := c.duplicate()
	out["frames"] = nf
	out["offsets"] = no
	out.erase("interest")
	return out

## One raw clip wrapped as a documentary (TV archive).
static func single_clip_docu(c: Dictionary, map: Dictionary) -> Dictionary:
	var title := "Кліп: %d с" % int(c.get("dur", 0.0))
	if c.get("operator", "") != "":
		title += " — оператор " + c["operator"]
	if c.get("pov", "") == "monkey":
		title += " (знято мавпою)"
	return {"title": title, "map": map, "clips": {c["id"]: c},
		"segments": [{"type": "clip", "clip": c["id"], "t0": 0.0, "t1": float(c.get("dur", 0.0)), "line": "", "after": "", "pov": c.get("pov", ""), "operator": c.get("operator", "")}]}
