class_name CosmeticDB extends RefCounted
## Cosmetic slots. "fans" = subscribers needed to unlock. Models are built in PlayerModel.gd by "style".

const SLOTS := ["body", "hat", "bandana", "shirt", "pants", "glasses", "skin"]
const SLOT_NAMES := {"body": "Персонаж", "hat": "Капелюх", "bandana": "Хустка", "shirt": "Одяг", "pants": "Штани й взуття", "glasses": "Окуляри", "skin": "Тон шкіри"}

const DEFS := {
	# generated + rigged characters (assets/characters/<id>.glb, see README)
	"body": {
		"man1": {"name": "Пухкий блондин", "glb": "res://assets/characters/man1.glb", "fans": 0, "clavicle": true},
		"man3": {"name": "Брюнет", "glb": "res://assets/characters/man3.glb", "fans": 0},
		"man4": {"name": "Кучерявий", "glb": "res://assets/characters/man4.glb", "fans": 0},
		"man5": {"name": "Високий дослідник", "glb": "res://assets/characters/man5.glb", "capsule_height": 2.02, "fans": 0},
	},
	"hat": {
		"none": {"name": "Без капелюха", "style": "none", "color": Color("dcc58c"), "band": Color("6b4a2b"), "fans": 0},
		"pith": {"name": "Пробковий шолом", "style": "pith", "color": Color("dcc58c"), "band": Color("6b4a2b"), "fans": 0},
		"ranger": {"name": "Капелюх рейнджера", "style": "ranger", "color": Color("8a5a3b"), "band": Color("3d2a1c"), "fans": 0},
		"bucket": {"name": "Панама", "style": "bucket", "color": Color("6e7d45"), "band": Color("4d5a2e"), "fans": 0},
		"pith_goggles": {"name": "Корковий шолом з окулярами", "style": "pith_goggles", "color": Color("dcc58c"), "band": Color("6b4a2b"), "fans": 0},
		"navy": {"name": "Темно-синя панама", "style": "navy", "color": Color("494f65"), "band": Color("363947"), "fans": 0},
		"cap": {"name": "Кепка «Ялинка»", "style": "cap", "color": Color("d9393b"), "band": Color("f4f0e6"), "fans": 0},
	},
	"bandana": {
		"red": {"name": "Червона", "color": Color("c8322e"), "dots": Color("e98a7f"), "fans": 0},
		"blue": {"name": "Синя", "color": Color("2c5fc4"), "dots": Color("a9c1ee"), "fans": 0},
		"green": {"name": "Зелена", "color": Color("4b7a3a"), "dots": Color("8fb56f"), "fans": 0},
		"white": {"name": "Біла", "color": Color("ece6d8"), "dots": Color("cfc7b4"), "fans": 0},
		"orange": {"name": "Помаранчева", "color": Color("f0952a"), "dots": Color("f7cf63"), "fans": 40},
		"skull": {"name": "Фіолетова з черепом", "color": Color("6c3fb0"), "dots": Color("e8ddf7"), "fans": 200},
	},
	"shirt": {
		"khaki": {"name": "Сорочка сафарі", "color": Color("d4c2a0"), "trim": Color("7b6a4c"), "vest": false, "fans": 0},
		"field_safari": {"name": "Польова сорочка", "color": Color("c5b69d"), "trim": Color("57555b"), "vest": false, "fans": 0},
		"vest": {"name": "Жилет із кишенями", "color": Color("d5c6ad"), "trim": Color("4d4231"), "vest": true, "fans": 0},
		"yellow": {"name": "Жовта футболка «Ялинка»", "color": Color("e4b943"), "trim": Color("566845"), "vest": false, "fans": 0},
		"hawaii": {"name": "Гавайська сорочка", "color": Color("d84a3a"), "trim": Color("f7efe0"), "vest": false, "fans": 50},
		"raincoat": {"name": "Жовта куртка", "color": Color("e8b230"), "trim": Color("b07c12"), "vest": false, "fans": 120},
		"hoodie": {"name": "Темне худі", "color": Color("3a3f52"), "trim": Color("23262f"), "vest": false, "fans": 220},
	},
	"pants": {
		"green_shorts": {"name": "Оливкові шорти", "color": Color("5f7340"), "boots": Color("5b3a22"), "footwear": "field", "shorts": true, "fans": 0},
		"brown_shorts": {"name": "Коричневі шорти", "color": Color("796047"), "boots": Color("785b42"), "footwear": "hiker", "shorts": true, "fans": 0},
		"khaki_cargo": {"name": "Карго хакі", "color": Color("c9b07c"), "boots": Color("c8aa78"), "footwear": "hiker", "shorts": false, "fans": 0},
		"dark": {"name": "Темні штани", "color": Color("34394a"), "boots": Color("4a3222"), "footwear": "field", "shorts": false, "fans": 0},
		"navy_boots": {"name": "Шорти й сині кеди", "color": Color("6b5a40"), "boots": Color("2e3a66"), "footwear": "sneaker", "shorts": true, "fans": 90},
	},
	"glasses": {
		"none": {"name": "Без окулярів", "style": "none", "fans": 0},
		"round": {"name": "Жовті круглі", "style": "round", "color": Color("f2c21b"), "fans": 0},
		"sun": {"name": "Сонцезахисні", "style": "sun", "color": Color("15151a"), "fans": 100},
	},
	"skin": {
		"s0": {"name": "Світлий", "color": Color("f3c9a0"), "fans": 0},
		"s1": {"name": "Пісочний", "color": Color("e2ad7e"), "fans": 0},
		"s2": {"name": "Смаглявий", "color": Color("bd8358"), "fans": 0},
		"s3": {"name": "Темний", "color": Color("8a5a3b"), "fans": 0},
	},
}

const DEFAULT_LOOK := {"body": "man1", "hat": "pith", "bandana": "red", "shirt": "khaki", "pants": "green_shorts", "glasses": "none", "skin": "s0"}

const CONCEPT_LOOKS := [
	{"body":"man1", "hat":"pith", "bandana":"red", "shirt":"khaki", "pants":"green_shorts", "glasses":"none"},
	{"body":"man5", "hat":"ranger", "bandana":"green", "shirt":"field_safari", "pants":"dark", "glasses":"none"},
	{"body":"man3", "hat":"pith_goggles", "bandana":"blue", "shirt":"vest", "pants":"green_shorts", "glasses":"none"},
	{"body":"man4", "hat":"bucket", "bandana":"white", "shirt":"yellow", "pants":"brown_shorts", "glasses":"round"},
]

static func ids(slot: String) -> Array:
	return Content.ids(slot)

static func get_def(slot: String, id: String) -> Dictionary:
	var value := Content.definition(slot, id)
	return value if not value.is_empty() else Content.definition(slot, DEFAULT_LOOK.get(slot, ""))

static func sanitize(look: Dictionary) -> Dictionary:
	var out := DEFAULT_LOOK.duplicate()
	for slot in SLOTS:
		var id = look.get(slot)
		if id is String and not Content.definition(slot, id).is_empty():
			out[slot] = id
	return out
