class_name TeamRules extends RefCounted

const START_STATE := {
	"team": "Дикі Кадри",
	"money": 300,
	"fans": 0,
	"views": 0,
	"day": 1,
	"owned": {"camera": 1, "tape_std": 3, "tripod": 1, "binoculars": 1, "banana": 2, "medkit": 1},
	"loadout": {},
	"contract": "",
	"offers": [],
	"research": {},
	"seen": {},
	"history": [],
}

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
	var owned: Dictionary = state["owned"]
	var pending = state.get("pending_gear", {})
	if pending is Dictionary:
		for id in pending:
			owned[id] = quantity(owned.get(id)) + quantity(pending[id])
	state["pending_gear"] = {}
	var loadout: Dictionary = state["loadout"]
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
			loadout.erase(id)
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

static func quantity(value: Variant) -> int:
	if value is int or value is float:
		return int(clampf(float(value), 0.0, 1000000.0)) if is_finite(float(value)) else 0
	return 0

## Returns the rejection reason, or an empty string on success.
static func apply(state: Dictionary, command: String, args: Array) -> String:
	if args.is_empty() or not args[0] is String:
		return "?????????? ???????."
	var id: String = args[0]
	match command:
		"buy":
			var item := Content.definition("item", id)
			if not item.get("shop", false) or state["fans"] < item.get("fans", 0):
				return "?? ??????????? ??????????."
			var price := int(item["price"])
			if state["money"] < price:
				return "??????????? ??????."
			if quantity(state["owned"].get(id)) >= 1000000:
				return "????? ??????????."
			state["money"] -= price
			state["owned"][id] = quantity(state["owned"].get(id)) + 1
			state["loadout"][id] = quantity(state["loadout"].get(id)) + 1
		"loadout":
			if args.size() != 2 or not args[1] is int or not ItemDB.is_gear(id):
				return "?????????? ???????????."
			state["loadout"][id] = mini(quantity(args[1]), quantity(state["owned"].get(id)))
		"contract":
			if id not in state["offers"]:
				return "???????? ???????????."
			state["contract"] = id
		"team":
			id = id.strip_edges().left(28)
			if id.is_empty():
				return "??????? ????? ???????."
			state["team"] = id
		_:
			return "???????? ???????."
	return ""
