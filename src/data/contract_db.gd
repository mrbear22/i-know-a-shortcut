class_name ContractDB extends RefCounted
## Expedition tasks on the camp board. The host checks "need" against the route report that
## RouteJourney.report() produces when the crew returns to camp, so new tasks are just data.
## Conditions (all listed ones must hold):
##   "finish": true        someone reached the end of the course
##   "distance": metres    the furthest progress from the start, even on an unfinished run
##   "camps": n            at least n camps were activated on the way (the start camp not counted)
##   "max_camps": n        at most n camps were activated
##   "footage": seconds    the crew recorded at least this much video together
##   "intact": true        nobody was lost or left without health at the end

static func available(fans: int) -> Array:
	var out: Array = []
	for id in Content.ids("contract"):
		if fans >= int(Content.definition("contract", id)["req_fans"]):
			out.append(id)
	return out

## True when the route report satisfies every condition of the task.
static func met(need: Dictionary, report: Dictionary) -> bool:
	for key in need:
		match key:
			"finish", "intact":
				if bool(need[key]) and not bool(report.get(key, false)):
					return false
			"distance":
				if float(report.get("distance", 0.0)) < float(need[key]):
					return false
			"camps":
				if int(report.get("camps", 0)) < int(need[key]):
					return false
			"max_camps":
				if int(report.get("camps", 0)) > int(need[key]):
					return false
			"footage":
				if float(report.get("footage", 0.0)) < float(need[key]):
					return false
			_:
				return false
	return true

## Short line listing what the task asks for, for the board.
static func summary(need: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if need.get("finish", false):
		parts.append("до кінця маршруту")
	if need.has("distance"):
		parts.append("%d м" % int(need["distance"]))
	if need.has("camps"):
		parts.append("табори: від %d" % int(need["camps"]))
	if need.has("max_camps"):
		parts.append("табори: не більше %d" % int(need["max_camps"]))
	if need.has("footage"):
		parts.append("відео: %d с" % int(need["footage"]))
	if need.get("intact", false):
		parts.append("без втрат")
	return " · ".join(parts)
