class_name ItemDB extends RefCounted
## Physical items. "shop": sold in the HQ store. "fans": channel subscribers needed to unlock.
## Behaviour is keyed by "use" (camera, mic, binoculars, melee, firearm, bait, horn, medkit, tape);
## weapons and binoculars are driven by RouteWeapons.

const DEFS := {
	"camera": {"name": "Камера", "desc": "Базова відеокамера. Зум до 4x. ПКМ — видошукач, ЛКМ — запис.", "price": 350, "shop": true, "fans": 0, "use": "camera", "mass": 1.2, "zoom_max": 4.0, "stab": 0.0},
	"camera_pro": {"name": "Камера PRO", "desc": "Зум до 10x і стабілізатор: удвічі менше тремтіння з рук.", "price": 900, "shop": true, "fans": 250, "use": "camera", "mass": 1.4, "zoom_max": 10.0, "stab": 0.5},
	"tape_std": {"name": "Касета 150 с", "desc": "Запасна касета. Візьміть у руки й натисніть E на камері.", "price": 40, "shop": true, "fans": 0, "use": "tape", "mass": 0.2, "tape": 150.0},
	"tape_long": {"name": "Касета 300 с", "desc": "Довга касета для терплячих операторів.", "price": 110, "shop": true, "fans": 80, "use": "tape", "mass": 0.2, "tape": 300.0},
	"tripod": {"name": "Штатив", "desc": "Ідеальна стабільність. Поставте, підійдіть із камерою, E — закріпити.", "price": 120, "shop": true, "fans": 0, "use": "tripod", "mass": 2.5},
	"mic": {"name": "Мікрофон-вудка", "desc": "ЛКМ — запис звуку. Записує голоси тварин зблизька, +25% до якості кадрів зі звуком.", "price": 180, "shop": true, "fans": 0, "use": "mic", "mass": 1.0},
	"binoculars": {"name": "Бінокль", "desc": "Утримуйте ЛКМ, щоб дивитися. Коліщатко миші — зум до 10x.", "price": 90, "shop": true, "fans": 0, "use": "binoculars", "mass": 0.6, "zoom_max": 10.0},
	# --- weapons: hold LMB with a blade and swing with the mouse; RMB aims a gun, LMB fires ---
	"knife": {"name": "Ніж", "desc": "Утримуйте ЛКМ — вигляд від першої особи. Замах мишею вгору, вниз, вліво чи вправо.", "price": 60, "shop": true, "fans": 0, "use": "melee", "mass": 0.4},
	"hatchet": {"name": "Сокирка", "desc": "Важчий удар за ніж. ЛКМ — від першої особи, замах мишею.", "price": 90, "shop": true, "fans": 0, "use": "melee", "mass": 1.1},
	"revolver": {"name": "Револьвер", "desc": "ПКМ — прицілитися, ЛКМ — постріл.", "price": 300, "shop": true, "fans": 0, "use": "firearm", "mass": 1.1},
	"flaregun": {"name": "Ракетниця", "desc": "ПКМ — прицілитися, ЛКМ — сигнальна ракета, що світить 10 с.", "price": 140, "shop": true, "fans": 0, "use": "firearm", "mass": 0.9},
	"shotgun": {"name": "Рушниця", "desc": "Шріт на близькій відстані. ПКМ — прицілитися, ЛКМ — постріл.", "price": 480, "shop": true, "fans": 60, "use": "firearm", "mass": 3.2},
	"rifle": {"name": "Мисливська гвинтівка", "desc": "Оптичний приціл 4.5x. ПКМ — приціл, ЛКМ — постріл.", "price": 750, "shop": true, "fans": 150, "use": "firearm", "mass": 4.0},
	"banana": {"name": "Банани", "desc": "Приманка для мавп і казуарів. Киньте (Q) або покладіть (G).", "price": 25, "shop": true, "fans": 0, "use": "bait", "mass": 0.4, "bait": ["monkey", "cassowary"]},
	"meat": {"name": "Шматок м'яса", "desc": "Приманка для крокодилів. Киньте біля води.", "price": 35, "shop": true, "fans": 40, "use": "bait", "mass": 0.6, "bait": ["croc"]},
	"airhorn": {"name": "Повітряний гудок", "desc": "ЛКМ — відлякує тварин навколо. 3 заряди. Мавпа впустить крадене.", "price": 70, "shop": true, "fans": 0, "use": "horn", "mass": 0.5, "charges": 3},
	"medkit": {"name": "Аптечка", "desc": "ЛКМ — повне здоров'я собі або миттєво підняти товариша поруч.", "price": 60, "shop": true, "fans": 0, "use": "medkit", "mass": 0.7},
	# --- not sold ---
	"tape_rec": {"name": "Записана касета", "desc": "Містить відзняті кадри. Не загубіть!", "shop": false, "use": "", "mass": 0.2},
	"lost_case": {"name": "Загублений кейс", "desc": "Кейс попередньої експедиції.", "shop": false, "use": "", "mass": 3.0},
	"orchid": {"name": "Рідкісна орхідея", "desc": "Зразок для ботаніків.", "shop": false, "use": "", "mass": 0.2},
	"fruit": {"name": "Плід", "desc": "Стиглий тропічний плід.", "shop": false, "use": "", "mass": 0.3},
	"ball": {"name": "М'яч", "desc": "Для перерв між експедиціями.", "shop": false, "use": "", "mass": 0.4},
}

## Items that are gear (kept in team storage and lost if abandoned in the jungle).
static func is_gear(t: String) -> bool:
	return Content.definition("item", t).get("shop", false)

static func iname(t: String) -> String:
	return Content.definition("item", t).get("name", t)

static func behavior(id: String) -> String:
	return Content.item_behavior(id)
