extends Node
## Persistent team progression (host-authoritative, mirrored to clients):
## money, channel popularity, owned gear, research encyclopedia, contract offers, history
## and the footage library (documentaries + last expedition clips).

signal state_changed
signal results_ready(results: Dictionary)
signal docu_received(index: int, docu: Dictionary)

const SAVE_PATH := "user://team_save.json"
const LIB_PATH := "user://footage_library.bin"
const MAX_DOCUS := 12

const START_STATE := {
	"team": "Дикі Кадри",
	"money": 300,
	"fans": 0,
	"views": 0,
	"day": 1,
	"owned": {"camera": 1, "tape_std": 3, "tripod": 1, "binoculars": 1, "banana": 2, "medkit": 1},
	"loadout": {},
	"contract": "",
	"biome": "jungle",
	"offers": [],
	"research": {},
	"seen": {},
	"history": [],
}

var state := {}
var library := {"docus": [], "last_clips": []}   # host only; clients fetch on demand
var last_results := {}

func _ready() -> void:
	state = START_STATE.duplicate(true)

# ------------------------------------------------------------------ host persistence
func host_load() -> void:
	state = START_STATE.duplicate(true)
	if FileAccess.file_exists(SAVE_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if d is Dictionary:
			for k in d:
				state[k] = d[k]
	_fix_types()
	if state["biome"] not in Content.ids("biome"):
		state["biome"] = "jungle"
	# an expedition that never finished (host quit/crashed): give the gear back
	var pend: Dictionary = state.get("pending_gear", {})
	for t in pend:
		state["owned"][t] = int(state["owned"].get(t, 0)) + int(pend[t])
	state["pending_gear"] = {}
	var available := ContractDB.available(int(state["fans"]))
	state["offers"] = state.get("offers", []).filter(func(id): return id in available)
	if state["offers"].is_empty() or state.get("contract", "") not in state["offers"]:
		roll_offers()
	if FileAccess.file_exists(LIB_PATH):
		var f := FileAccess.open(LIB_PATH, FileAccess.READ)
		var lib = f.get_var()
		if lib is Dictionary:
			library = lib
	_default_loadout()

func _fix_types() -> void:
	# JSON turns ints into floats; normalise.
	for k in ["money", "fans", "views", "day"]:
		state[k] = int(state[k])
	for dk in ["owned", "loadout"]:
		var d: Dictionary = state[dk]
		for t in d.keys():
			d[t] = int(d[t])

func host_save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(state, "  "))
	var lf := FileAccess.open(LIB_PATH, FileAccess.WRITE)
	if lf:
		lf.store_var(library)

func broadcast() -> void:
	if Net.is_server():
		_c_state.rpc(state)
		state_changed.emit()

@rpc("authority", "reliable")
func _c_state(s: Dictionary) -> void:
	state = s
	state_changed.emit()

func roll_offers() -> void:
	var avail := ContractDB.available(int(state["fans"]))
	avail.shuffle()
	state["offers"] = avail.slice(0, 4)
	state["contract"] = state["offers"][0] if state["offers"].size() > 0 else ""

## The team always has something to film with, whatever happened on the last trip.
func _ensure_basics() -> void:
	var o: Dictionary = state["owned"]
	var present := {}
	for id in o:
		if int(o[id]) > 0:
			present[ItemDB.behavior(id)] = true
	if not present.has("camera"):
		o["camera"] = 1
	if not present.has("tape"):
		o["tape_std"] = 1


func _default_loadout() -> void:
	_ensure_basics()
	var lo := {}
	for t in state["owned"]:
		if ItemDB.is_gear(t):
			lo[t] = int(state["owned"][t])
	state["loadout"] = lo

# ------------------------------------------------------------------ requests (any peer -> host)
func request(action: String, args: Array = []) -> void:
	if Net.is_server():
		_handle(1, action, args)
	else:
		_req.rpc_id(1, action, args)

@rpc("any_peer", "reliable")
func _req(action: String, args: Array) -> void:
	if Net.is_server():
		_handle(multiplayer.get_remote_sender_id(), action, args)

func _handle(peer: int, action: String, args: Array) -> void:
	var main := get_node("/root/Main")
	if not Net.players.has(peer):
		return
	match action:
		"buy":
			var t: String = args[0]
			var d: Dictionary = Content.definition("item", t)
			if not d.get("shop", false) or int(state["fans"]) < int(d.get("fans", 0)):
				return
			if int(state["money"]) < int(d["price"]):
				main.toast_to(peer, "Недостатньо грошей")
				return
			state["money"] = int(state["money"]) - int(d["price"])
			state["owned"][t] = int(state["owned"].get(t, 0)) + 1
			state["loadout"][t] = int(state["loadout"].get(t, 0)) + 1
			main.toast_all("%s купує: %s" % [Net.pname(peer), d["name"]])
			main.fx_all("cash", Vector3.ZERO, true)
		"biome":
			if main.level_kind != "lobby" or args.size() != 1 or args[0] not in Content.ids("biome"):
				return
			state["biome"] = args[0]
		"contract":
			if main.level_kind == "lobby" and args.size() == 1 and args[0] in state["offers"]:
				state["contract"] = args[0]
		"loadout":
			var t: String = args[0]
			if not ItemDB.is_gear(t):
				return
			var n := clampi(int(args[1]), 0, int(state["owned"].get(t, 0)))
			state["loadout"][t] = n
		"team":
			state["team"] = str(args[0]).strip_edges().left(28)
		"depart":
			if main.level_kind != "lobby" or state["contract"] == "":
				return
			main.server_start_expedition()
			return
		"get_docu":
			_send_docu(peer, int(args[0]))
			return
		"get_clip":
			_send_clip(peer, int(args[0]))
			return
		"reset_save":
			state = START_STATE.duplicate(true)
			library = {"docus": [], "last_clips": []}
			roll_offers()
			_default_loadout()
	host_save()
	broadcast()

# ------------------------------------------------------------------ footage library transfer
func _pack(v) -> Dictionary:
	var raw := var_to_bytes(v)
	return {"size": raw.size(), "data": raw.compress(FileAccess.COMPRESSION_ZSTD)}

func _unpack(p: Dictionary):
	return bytes_to_var(PackedByteArray(p["data"]).decompress(int(p["size"]), FileAccess.COMPRESSION_ZSTD))

func _send_docu(peer: int, index: int) -> void:
	var docus: Array = library["docus"]
	if index < 0:
		index = docus.size() - 1
	if index < 0 or index >= docus.size():
		return
	if peer == 1:
		docu_received.emit(index, docus[index])
	else:
		_c_docu.rpc_id(peer, index, _pack(docus[index]))

@rpc("authority", "reliable")
func _c_docu(index: int, packed: Dictionary) -> void:
	docu_received.emit(index, _unpack(packed))

## A raw clip from the last expedition, wrapped into a one-segment docu for the TV.
func _send_clip(peer: int, index: int) -> void:
	var clips: Array = library["last_clips"]
	if index < 0 or index >= clips.size():
		return
	var c: Dictionary = clips[index]
	var lt := Docu.single_clip_docu(c, library.get("last_map", {}))
	if peer == 1:
		docu_received.emit(-100 - index, lt)
	else:
		_c_docu.rpc_id(peer, -100 - index, _pack(lt))

# ------------------------------------------------------------------ expedition start/finish (host)
func take_loadout() -> Dictionary:
	var taken := {}
	for t in state["loadout"]:
		var n := mini(int(state["loadout"][t]), int(state["owned"].get(t, 0)))
		if n > 0:
			taken[t] = n
			state["owned"][t] = int(state["owned"][t]) - n
	state["pending_gear"] = taken.duplicate()
	host_save()
	return taken

## report: built by Expedition.finish(). Returns the results shown to everybody.
func finish_expedition(report: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(report.get("seed", 0)) + 99
	var lines := []
	var money := 0
	var new_research := []

	state["pending_gear"] = {}
	# 1. Gear that came back.
	for t in report["returned"]:
		state["owned"][t] = int(state["owned"].get(t, 0)) + int(report["returned"][t])
	if report["lost"].size() > 0:
		var parts := []
		for t in report["lost"]:
			parts.append("%s ×%d" % [ItemDB.iname(t), report["lost"][t]])
		lines.append(["Втрачено в джунглях: " + ", ".join(parts), 0])

	# 2. Encyclopedia fills in silently from whatever was filmed (no money attached).
	var clips: Array = report["clips"]
	for c in clips:
		for key in c["aspects"]:
			var a: Dictionary = c["aspects"][key]
			if not a.get("done", false):
				continue
			state["seen"][key.split(".")[0]] = true
			if not state["research"].has(key):
				new_research.append(key)
			state["research"][key] = maxf(float(state["research"].get(key, 0.0)), float(a["q"]))

	# 3. Contract: the situation had to be on a tape that made it back.
	var cdef: Dictionary = ContractDB.DEFS.get(report.get("contract", ""), {})
	var met: bool = report.get("contract_done", false)
	var subs := 0
	if met:
		money += int(cdef["reward"])
		subs += int(cdef["fans"])
		lines.append(["Контракт «%s» виконано" % cdef.get("name", ""), int(cdef["reward"])])
	elif not cdef.is_empty():
		lines.append(["Контракт «%s» провалено" % cdef.get("name", ""), 0])
	# 4. Views: chaos with people on tape. Bigger channel = more people watch.
	var raw := int(report.get("views", 0))
	var views := int(raw * (1.0 + float(state["fans"]) / 800.0) * rng.randf_range(0.9, 1.25))
	var ad := int(views * 0.1)
	money += ad
	subs += int(views / 40.0)
	lines.append(["Перегляди: %d" % views, ad])
	if new_research.size() > 0:
		lines.append(["Нові записи в енциклопедії: %d" % new_research.size(), 0])

	if report.get("wiped", false):
		money -= 100
		lines.append(["Рахунок за евакуацію і пластирі", -100])

	var old_fans := int(state["fans"])
	state["money"] = maxi(0, int(state["money"]) + money)
	state["fans"] = old_fans + subs
	state["views"] = int(state["views"]) + views
	state["day"] = int(state["day"]) + 1

	# 6. Library: documentary + raw clips of this expedition.
	var docu: Dictionary = report["docu"]
	docu["title"] = "Випуск %d: %s" % [int(state["day"]) - 1, cdef.get("name", "Експедиція")]
	library["docus"].append(docu)
	while library["docus"].size() > MAX_DOCUS:
		library["docus"].pop_front()
	var video := clips.filter(func(c): return not c.get("audio_only", false))
	library["last_clips"] = video
	library["last_map"] = report["map"]
	var clip_info := []
	for c in video:
		var lbl := "%d с" % int(c["dur"])
		if c["pov"] == "monkey":
			lbl += " · знято мавпою"
		elif c.get("operator", "") != "":
			lbl += " · " + c["operator"]
		var asp := []
		for k in c["aspects"]:
			if c["aspects"][k]["done"]:
				asp.append(SpeciesDB.aspect(k).get("name", k))
		if asp.size() > 0:
			lbl += " · " + ", ".join(asp)
		clip_info.append({"label": lbl})

	var unlocked := []
	for t in Content.ids("item"):
		var rf := int(Content.definition("item", t).get("fans", 0))
		if Content.definition("item", t).get("shop", false) and rf > old_fans and rf <= int(state["fans"]):
			unlocked.append("Магазин: " + Content.definition("item", t)["name"])

	var hist := {
		"day": int(state["day"]) - 1, "ok": met, "money": money, "views": views, "subs": subs,
		"clips": clips.size(), "docu": library["docus"].size() - 1, "title": docu["title"],
		"highlights": report.get("highlights", []), "clip_info": clip_info,
	}
	state["history"].append(hist)
	while state["history"].size() > 30:
		state["history"].pop_front()
	roll_offers()
	_default_loadout()
	host_save()
	broadcast()
	var results := {"lines": lines, "money": money, "views": views, "subs": subs, "new_research": new_research,
		"unlocked": unlocked, "contract_ok": met, "title": docu["title"], "wiped": report.get("wiped", false)}
	last_results = results
	return results

func unlocked(fans_req: int) -> bool:
	return int(state["fans"]) >= fans_req
