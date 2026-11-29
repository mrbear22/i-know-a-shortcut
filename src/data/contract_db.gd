class_name ContractDB extends RefCounted
## Contracts = a SITUATION the crew has to provoke and get on tape. No quality thresholds.
## "need" uses one of three generic conditions, all checked against real recorded footage
## (Footage.gd), so new contracts are just new data:
##   {"event": [types]}                       a listed event happened in front of a recording camera
##   {"near": {species, count, dist, secs, anim?, state?}}
##                                            a crew member (not the camera holder) is in frame with
##                                            >= count animals of species within dist m, for secs seconds
##                                            (optional: crew member's anim, animal's behaviour state)
##   {"pov": "monkey", "secs": n}             the camera was recording in a monkey's paws for n seconds
## Event types: camera_stolen, monkey_steal, knocked_croc, knocked_cassowary, cass_charge,
## croc_lunge, croc_hunt, fruit_hit, fell_water, downed, shove, shove_animal, airhorn.

const DEFS := {
	"c_thief": {"name": "Злодії джунглів", "client": "Страхова компанія «Банан»", "reward": 400, "fans": 40, "req_fans": 0,
		"desc": "Мавпа має щось поцупити в команди — і це має бути на плівці.",
		"need": {"event": ["camera_stolen", "monkey_steal"]}},
	"c_fruit": {"name": "Фруктовий обстріл", "client": "Шоу «Найгірший день»", "reward": 350, "fans": 35, "req_fans": 0,
		"desc": "Зніміть, як мавпа влучає фруктом у когось із команди.",
		"need": {"event": ["fruit_hit"]}},
	"c_party": {"name": "Свій серед чужих", "client": "Інститут приматології", "reward": 380, "fans": 35, "req_fans": 0,
		"desc": "Хтось із команди має опинитися посеред зграї мавп. У кадрі.",
		"need": {"near": {"species": "monkey", "count": 3, "dist": 4.0, "secs": 3.0}}},
	"c_swim": {"name": "Вечірнє купання", "client": "Журнал «Рептилії сьогодні»", "reward": 450, "fans": 45, "req_fans": 0,
		"desc": "Хтось із команди плаває, а поруч крокодил. Знімайте з берега.",
		"need": {"near": {"species": "croc", "count": 1, "dist": 8.0, "secs": 2.0, "anim": "swim"}}},
	"c_chase": {"name": "Біжи, оператор, біжи", "client": "Орнітологічне товариство", "reward": 500, "fans": 55, "req_fans": 0,
		"desc": "Казуар має погнатися за кимось із команди. Хтось має це зняти.",
		"need": {"event": ["cass_charge", "knocked_cassowary"]}},
	"c_bite": {"name": "Близьке знайомство", "client": "Канал «Дикі щелепи»", "reward": 600, "fans": 70, "req_fans": 80,
		"desc": "Крокодил кидається на когось із команди. Бажано, щоб усі вижили.",
		"need": {"event": ["knocked_croc"]}},
	"c_monkeycam": {"name": "Мавпа-оператор", "client": "Фестиваль артхаусного кіно", "reward": 650, "fans": 80, "req_fans": 80,
		"desc": "Нехай мавпа сама познімає: камера має писати в її лапах хоча б 5 секунд.",
		"need": {"pov": "monkey", "secs": 5.0}},
	"c_kick": {"name": "Ніжний копняк", "client": "Студія каскадерів", "reward": 700, "fans": 90, "req_fans": 150,
		"desc": "Казуар має копнути когось із команди. На камеру, звісно.",
		"need": {"event": ["knocked_cassowary"]}},
	"c_bait": {"name": "Живець", "client": "Канал «Дикі щелепи»", "reward": 650, "fans": 80, "req_fans": 150,
		"desc": "Хтось стоїть біля самої води, а крокодил готується до кидка. У кадрі.",
		"need": {"near": {"species": "croc", "count": 1, "dist": 5.0, "secs": 1.5, "state": ["stalk", "lunge", "threat", "attack"]}}},
	"c_brawl": {"name": "Командний дух", "client": "Психолог команди", "reward": 300, "fans": 30, "req_fans": 0,
		"desc": "Зніміть, як хтось із команди штовхає товариша просто посеред експедиції.",
		"need": {"event": ["shove"]}},
}

static func available(fans: int) -> Array:
	var out := []
	for id in Content.ids("contract"):
		if fans >= int(Content.definition("contract", id)["req_fans"]):
			out.append(id)
	return out
