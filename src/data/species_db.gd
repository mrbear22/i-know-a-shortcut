class_name SpeciesDB extends RefCounted
## Species and their researchable behaviour aspects.
## Add a new species: a new entry here + an Animal subclass + a model (see EntityFactory).
## Aspect key format used everywhere: "<species>.<aspect>".
## rarity  = research points (drives money and channel value)
## min     = seconds of decent footage needed in ONE clip to document it
## sound   = documented with the microphone instead of the camera

const DEFS := {
	"monkey": {
		"name": "Капуцин-хуліган",
		"latin": "Cebus chaoticus",
		"size": 0.8,
		"desc": "Дрібні, кмітливі й абсолютно безсоромні. Живуть зграями біля фруктових дерев.",
		"aspects": {
			"group": {"name": "Зграя", "desc": "Три й більше мавп в одному кадрі.", "rarity": 8, "min": 3.0},
			"forage": {"name": "Пошук їжі", "desc": "Мавпа зриває та їсть плоди.", "rarity": 10, "min": 3.0},
			"social": {"name": "Взаємодія у зграї", "desc": "Грумінг та ігри-наздоганялки.", "rarity": 16, "min": 3.0},
			"curious": {"name": "Допитливість", "desc": "Мавпа вивчає людей і їхні речі.", "rarity": 12, "min": 2.0},
			"steal": {"name": "Крадіжка", "desc": "Мавпа хапає чужий предмет і тікає.", "rarity": 30, "min": 1.0},
			"throw": {"name": "Метання", "desc": "Агресивна мавпа жбурляє плоди в чужинців.", "rarity": 22, "min": 1.0},
			"baby": {"name": "Турбота про малюка", "desc": "Самка носить і доглядає дитинча.", "rarity": 26, "min": 3.0},
			"sound": {"name": "Голос зграї", "desc": "Тривожні вигуки та «ук-ук».", "rarity": 12, "min": 0.0, "sound": true},
		},
	},
	"croc": {
		"name": "Болотяний крокодил",
		"latin": "Crocodylus patientissimus",
		"size": 1.1,
		"desc": "Терплячий хижак річок і ставків. Годинами лежить нерухомо — а потім ні.",
		"aspects": {
			"bask": {"name": "Сонячні ванни", "desc": "Гріється на березі з відкритою пащею.", "rarity": 8, "min": 3.0},
			"swim": {"name": "Плавання", "desc": "Повільно ковзає водою.", "rarity": 10, "min": 3.0},
			"lurk": {"name": "Засідка", "desc": "Над водою видно лише очі.", "rarity": 18, "min": 3.0},
			"hunt": {"name": "Полювання", "desc": "Блискавичний кидок на здобич біля води.", "rarity": 34, "min": 1.0},
			"threat": {"name": "Погроза", "desc": "Шипить і роззявляє пащу на непроханих гостей.", "rarity": 16, "min": 1.5},
			"sound": {"name": "Шипіння", "desc": "Низьке загрозливе шипіння.", "rarity": 18, "min": 0.0, "sound": true},
		},
	},
	"cassowary": {
		"name": "Казуар-вартовий",
		"latin": "Casuarius furiosus",
		"size": 1.6,
		"desc": "Найнебезпечніший птах джунглів. Ходить своєю територією і дуже її любить.",
		"aspects": {
			"wander": {"name": "Патрулювання", "desc": "Неквапливий обхід території.", "rarity": 8, "min": 3.0},
			"forage": {"name": "Харчування", "desc": "Клює плоди з землі.", "rarity": 10, "min": 3.0},
			"display": {"name": "Захист території", "desc": "Розпушує пір'я, тупотить і гуде.", "rarity": 20, "min": 2.0},
			"charge": {"name": "Переслідування", "desc": "Женеться за порушником.", "rarity": 28, "min": 1.5},
			"nest": {"name": "Охорона гнізда", "desc": "Самець висиджує яйця.", "rarity": 24, "min": 3.0},
			"sound": {"name": "Гудіння", "desc": "Низьке «бу-у-ум», яке відчуваєш животом.", "rarity": 16, "min": 0.0, "sound": true},
		},
	},
}

static func aspect(key: String) -> Dictionary:
	var p := key.split(".")
	if p.size() != 2 or not DEFS.has(p[0]):
		return {}
	return DEFS[p[0]]["aspects"].get(p[1], {})

static func aspect_name(key: String) -> String:
	var p := key.split(".")
	if p.size() != 2 or not DEFS.has(p[0]):
		return key
	return "%s — %s" % [DEFS[p[0]]["name"], aspect(key).get("name", p[1])]

static func all_aspect_keys() -> Array:
	var out := []
	for s in DEFS:
		for a in DEFS[s]["aspects"]:
			out.append("%s.%s" % [s, a])
	return out
