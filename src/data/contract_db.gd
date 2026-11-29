class_name ContractDB extends RefCounted
## Expedition tasks on the camp board. The host checks "need" against the route report that
## RouteJourney.report() produces when the crew returns to camp, so new tasks are just data.
## Conditions (all listed ones must hold):
##   "finish": true        the jeep reached the end of the route
##   "distance": metres    the jeep travelled at least this far, even if the route failed
##   "camps": n            at least n camps were activated on the way (the start camp not counted)
##   "max_camps": n        at most n camps were activated
##   "footage": seconds    the crew recorded at least this much video together
##   "intact": true        nobody was lost or left without health at the end

const DEFS := {
	"t_arrive": {"name": "Дістатися цивілізації", "client": "Туристична агенція «Глушина»", "reward": 300, "fans": 30, "req_fans": 0,
		"desc": "Проведіть джип до кінця маршруту.",
		"need": {"finish": true}},
	"t_scout": {"name": "Розвідка маршруту", "client": "Географічне товариство", "reward": 200, "fans": 20, "req_fans": 0,
		"desc": "Проїдьте щонайменше 1600 м, навіть якщо далі не вийде.",
		"need": {"distance": 1600}},
	"t_camps": {"name": "Мережа таборів", "client": "Служба порятунку", "reward": 250, "fans": 25, "req_fans": 0,
		"desc": "Активуйте по дорозі щонайменше три табори.",
		"need": {"camps": 3}},
	"t_footage": {"name": "Перші кадри", "client": "Канал «Дикі кадри»", "reward": 220, "fans": 30, "req_fans": 0,
		"desc": "Зніміть разом щонайменше 10 секунд відео.",
		"need": {"footage": 10}},
	"t_documentary": {"name": "Документалка", "client": "Фестиваль «Зелений екран»", "reward": 450, "fans": 60, "req_fans": 50,
		"desc": "Дістаньтеся кінця маршруту й зніміть по дорозі щонайменше 30 секунд відео.",
		"need": {"finish": true, "footage": 30}},
	"t_intact": {"name": "Усі живі", "client": "Страхова компанія «Банан»", "reward": 500, "fans": 50, "req_fans": 50,
		"desc": "Дійдіть до кінця, не втративши нікого з команди.",
		"need": {"finish": true, "intact": true}},
	"t_long_take": {"name": "Довгий план", "client": "Кіностудія «Ліана»", "reward": 400, "fans": 55, "req_fans": 100,
		"desc": "Зніміть за одну експедицію щонайменше 60 секунд відео.",
		"need": {"footage": 60}},
	"t_rally": {"name": "Без зупинок", "client": "Ралі «Джунглі-3240»", "reward": 600, "fans": 80, "req_fans": 100,
		"desc": "Дійдіть до кінця, активувавши не більше одного табору.",
		"need": {"finish": true, "max_camps": 1}},
}

static func available(fans: int) -> Array:
	var out := []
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
	var parts := PackedStringArray()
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
