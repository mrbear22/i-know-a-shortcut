class_name TeamRules extends RefCounted

const START_STATE := {
	"team": "Дикі Кадри",
	"money": 0,
	"fans": 0,
	"views": 0,
	"day": 1,
	"next_level": 1,
	"owned": {"camera": 1, "tape_std": 3, "binoculars": 1, "banana": 2, "medkit": 1, "knife": 1, "revolver": 1},
	"loadout": {},
	"unavailable_loadout": {},
	"contract": "",
	"offers": [],
	"research": {},
	"seen": {},
	"history": [],
	"last_report": {},
	"debug": false,
}
## The debug campaign never runs short of money, subscribers or weapons.
const DEBUG_MONEY: int = 99999
const DEBUG_FANS: int = 99999

static func restore(saved: Dictionary) -> Dictionary:
	var state := START_STATE.duplicate(true)
	state.merge(saved, true)
	for key in START_STATE:
		var expected := typeof(START_STATE[key])
		var actual := typeof(state[key])
		if expected == TYPE_INT and actual in [TYPE_INT, TYPE_FLOAT]:
			state[key] = maxi(0, int(state[key]))
		elif actual != expected:
			state[key] = START_STATE.duplicate(true)[key]
	state["next_level"] = maxi(1, state["next_level"])
	top_up_debug(state)
	var owned: Dictionary = state["owned"]
	var pending = state.get("pending_gear", {})
	if pending is Dictionary:
		for id in pending:
			owned[id] = quantity(owned.get(id)) + quantity(pending[id])
	state["pending_gear"] = {}
	var loadout: Dictionary = state["loadout"]
	var unavailable: Dictionary = state["unavailable_loadout"]
	var present := {}
	for id in owned:
		owned[id] = quantity(owned[id])
		if id is String and owned[id] > 0:
			present[ItemDB.behavior(id)] = true
	for pair in [["camera", "camera"], ["tape", "tape_std"]]:
		if not present.has(pair[0]):
			owned[pair[1]] = 1
	for id in loadout.keys():
		if not id is String or not ItemDB.is_gear(id):
			if id is String and quantity(owned.get(id)) > 0 and Content.definition("item", id).is_empty():
				unavailable[id] = mini(quantity(owned[id]), quantity(loadout[id]))
			loadout.erase(id)
	for id in unavailable.keys():
		if not id is String or quantity(owned.get(id)) == 0:
			unavailable.erase(id)
		elif ItemDB.is_gear(id):
			if not loadout.has(id):
				loadout[id] = unavailable[id]
			unavailable.erase(id)
		elif not Content.definition("item", id).is_empty():
			unavailable.erase(id)
	for id in owned:
		if id is String and ItemDB.is_gear(id):
			loadout[id] = mini(owned[id], quantity(loadout.get(id, owned[id])))
	var eligible := ContractDB.available(state["fans"])
	state["offers"] = state["offers"].filter(func(id): return id in eligible)
	if state["offers"].is_empty():
		eligible.shuffle()
		state["offers"] = eligible.slice(0, 4)
	if state["contract"] not in state["offers"]:
		state["contract"] = state["offers"][0] if not state["offers"].is_empty() else ""
	return state

## Keeps the debug campaign rich and armed after every change.
static func top_up_debug(state: Dictionary) -> void:
	if not state.get("debug", false):
		return
	state["money"] = maxi(int(state["money"]), DEBUG_MONEY)
	state["fans"] = maxi(int(state["fans"]), DEBUG_FANS)
	for id: String in Content.ids("item"):
		var item: Dictionary = Content.definition("item", id)
		if item.get("shop", false) and str(item.get("use", "")) in ["melee", "firearm"]:
			state["owned"][id] = maxi(quantity(state["owned"].get(id)), 1)

static func quantity(value: Variant) -> int:
	if value is int or value is float:
		return int(clampf(float(value), 0.0, 1000000.0)) if is_finite(float(value)) else 0
	return 0

## Returns the rejection reason, or an empty string on success.
static func apply(state: Dictionary, command: String, args: Array) -> String:
	if args.is_empty() or not args[0] is String:
		return "Невідома команда."
	var id: String = args[0]
	match command:
		"buy":
			var item := Content.definition("item", id)
			if not item.get("shop", false) or state["fans"] < item.get("fans", 0):
				return "Цей товар ще недоступний."
			var price := int(item["price"])
			if state["money"] < price:
				return "Недостатньо грошей."
			if quantity(state["owned"].get(id)) >= 1000000:
				return "Склад переповнений."
			state["money"] -= price
			state["owned"][id] = quantity(state["owned"].get(id)) + 1
			if ItemDB.is_gear(id):
				state["loadout"][id] = quantity(state["loadout"].get(id)) + 1
		"loadout":
			if args.size() != 2 or not args[1] is int or not ItemDB.is_gear(id):
				return "Неправильна кількість спорядження."
			state["loadout"][id] = mini(quantity(args[1]), quantity(state["owned"].get(id)))
		"contract":
			if id not in state["offers"]:
				return "Це завдання зараз недоступне."
			state["contract"] = id
		"team":
			id = id.strip_edges().left(28)
			if id.is_empty():
				return "Назва каналу не може бути порожньою."
			state["team"] = id
		_:
			return "Невідома команда."
	return ""

## Settles a finished expedition: pays every filmed moment and the chosen task if the route
## report meets it, moves to the next day and offers fresh tasks. Returns the report stored as state["last_report"].
static func finish_route(state: Dictionary, route: Dictionary) -> Dictionary:
	var id: String = state.get("contract", "")
	var task := Content.definition("contract", id) if not id.is_empty() else {}
	var done := not task.is_empty() and ContractDB.met(task.get("need", {}), route)
	var report := {
		"day": int(state["day"]),
		"level": int(route.get("level", state["next_level"])),
		"contract": id,
		"name": str(task.get("name", "")),
		"done": done,
		"reward": int(task.get("reward", 0)) if done else 0,
		"fans": int(task.get("fans", 0)) if done else 0,
		"finished": bool(route.get("finish", false)),
		"distance": roundi(float(route.get("distance", 0.0))),
		"camps": int(route.get("camps", 0)),
		"footage": snappedf(float(route.get("footage", 0.0)), 0.1),
		"intact": bool(route.get("intact", false)),
	}
	var moments: Array = []
	var filmed_money: int = 0
	var filmed_fans: int = 0
	var counts: Variant = route.get("moments", {})
	for kind: String in Content.ids("moment"):
		var moment: Dictionary = Content.definition("moment", kind)
		var count: int = mini(quantity(counts.get(kind) if counts is Dictionary else 0), int(moment["limit"]))
		if count > 0:
			moments.append({"id": kind, "name": str(moment["name"]), "count": count, "money": count * int(moment["money"]), "fans": count * int(moment["fans"])})
			filmed_money += count * int(moment["money"])
			filmed_fans += count * int(moment["fans"])
	report["moments"] = moments
	report["filmed_money"] = filmed_money
	report["filmed_fans"] = filmed_fans
	state["money"] = int(state["money"]) + report["reward"] + filmed_money
	state["fans"] = int(state["fans"]) + report["fans"] + filmed_fans
	state["day"] = int(state["day"]) + 1
	if report["finished"]:
		state["next_level"] = maxi(int(state["next_level"]), int(report["level"]) + 1)
	state["history"] = (state["history"] as Array).slice(-19) + [report]
	state["last_report"] = report
	if done:
		state["offers"] = []
		state["contract"] = ""
		var fresh := restore(state)
		state["offers"] = fresh["offers"]
		state["contract"] = fresh["contract"]
	return report

## One-line summary of a route report for notices.
static func describe(report: Dictionary) -> String:
	if report.is_empty():
		return ""
	var head := "Фінішу досягнуто" if report.get("finished", false) else "Експедиція повернулася"
	var stats := "%d м · таборів: %d · відео: %d с" % [int(report.get("distance", 0)), int(report.get("camps", 0)), int(report.get("footage", 0))]
	if str(report.get("name", "")).is_empty():
		return "%s. %s." % [head, stats]
	if report.get("done", false):
		return "%s. Завдання «%s» виконано: +%s, +%d підписників. %s." % [head, report["name"], UIK.money(int(report["reward"])), int(report["fans"]), stats]
	return "%s. Завдання «%s» не виконано. %s." % [head, report["name"], stats]
