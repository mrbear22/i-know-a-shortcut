class_name NarrationDB extends RefCounted
## Narrator lines. The documentary builder picks lines by key; tokens:
## {player} — involved crew member, {team} — channel name, {count} — a number, {species} — species name.
## Add lines freely; add new keys for new species/aspects/events ("aspect.<species>.<aspect>", "event.<type>.setup/after").

const LINES := {
	"intro": [
		"Тропічні джунглі. Місце, де кожен звук — це історія, а кожна історія — це звук.",
		"Тут, серед вічної зелені, життя триває так само, як і мільйони років тому. Спокійно. Розмірено. Поки що.",
		"Джунглі зустрічають гостей тишею. Це обманлива тиша.",
	],
	"intro_cutscene": [
		"Наша команда прибуває в серце тропічного лісу. Досвідчені професіонали, готові до будь-яких несподіванок.",
		"Кожна експедиція починається з ретельної підготовки. Цього разу — теж почалася.",
		"Знімальна група «{team}» обережно входить у світ, де людина — лише гість.",
	],
	"cutscene_water": ["Вода в цих краях тепла й прозора. Деякі учасники експедиції вирішують переконатися в цьому особисто."],
	"cutscene_chase": ["Казуари вкрай рідко нападають на людей. Здебільшого вони просто дуже швидко біжать у їхньому напрямку."],
	"cutscene_trip": ["Табір облаштовано. Обладнання перевірено. Рівновагу — майже."],
	"cutscene_monkey": ["Місцеві мешканці виявляють щирий інтерес до прибульців. І до їхніх речей."],

	# --- species / aspect setups (calm, serious) ---
	"aspect.monkey.group": ["Капуцини — соціальні тварини. Зграя — це родина, школа і система безпеки водночас."],
	"aspect.monkey.forage": ["Щодня капуцин проводить кілька годин у пошуках їжі. Вибагливість — не його вада, а стратегія."],
	"aspect.monkey.social": ["Грумінг — не лише гігієна. Це мова дружби, довіри та дрібних політичних інтриг."],
	"aspect.monkey.curious": ["Мавпи цього регіону відомі своєю допитливістю. Вони уважно вивчають незнайомі предмети, перш ніж повернутися до звичних справ."],
	"aspect.monkey.steal": ["Капуцини швидко вчаться. Особливо тому, що погано лежить. І тому, що лежить добре."],
	"aspect.monkey.throw": ["Коли зграя відчуває загрозу, вона вдається до переконливих аргументів. Зазвичай — фруктових."],
	"aspect.monkey.baby": ["Перші місяці життя малюк проводить на спині матері, звідки світ здається безпечним і дуже високим."],
	"aspect.monkey.sound": ["Капуцини спілкуються десятками звуків. Наш звукорежисер записав принаймні один із них."],
	"aspect.croc.bask": ["Крокодили — холоднокровні тварини. Ранкове сонце для них — і сніданок, і кава."],
	"aspect.croc.swim": ["У воді крокодил рухається майже беззвучно. Лише легкі хвилі видають його присутність."],
	"aspect.croc.lurk": ["Крокодили здатні годинами залишатися нерухомими, очікуючи на слушний момент для полювання."],
	"aspect.croc.hunt": ["Мільйони років еволюції вклалися в одну частку секунди."],
	"aspect.croc.threat": ["Перш ніж напасти, крокодил чесно попереджає. Шипіння означає: «Ще крок — і ми познайомимось ближче»."],
	"aspect.croc.sound": ["Звук, який видає крокодил, неможливо сплутати ні з чим. Хіба що зі звуком спущеного колеса, але ненадовго."],
	"aspect.cassowary.wander": ["Казуар неквапливо обходить свої володіння. Кожен кущ тут записаний на його ім'я."],
	"aspect.cassowary.forage": ["Казуари — садівники джунглів. Вони ковтають плоди цілими і розносять насіння на кілометри."],
	"aspect.cassowary.display": ["Розпушене пір'я, низьке гудіння, важкий тупіт. Казуар пояснює правила своєї території. Двічі не пояснює."],
	"aspect.cassowary.charge": ["Казуар розвиває швидкість до п'ятдесяти кілометрів на годину. Оператор — значно меншу."],
	"aspect.cassowary.nest": ["Гніздо охороняє самець. Він висиджує яйця п'ятдесят днів і не має жодного бажання знайомитися."],
	"aspect.cassowary.sound": ["Гудіння казуара таке низьке, що людина радше відчуває його, ніж чує. Зазвичай — колінами."],

	# --- chaos events: calm setup BEFORE the clip and an oblivious remark AFTER it ---
	"event.camera_stolen.setup": [
		"Мавпи цього регіону відомі своєю допитливістю. Вони часто досліджують незнайомі предмети, перш ніж повернутися до звичних справ.",
		"Капуцини мають надзвичайно розвинену моторику. Вони вміють користуватися знаряддями праці.",
	],
	"event.camera_stolen.after": [
		"Ці кадри знято самою мавпою. Деякі критики вважають їх найкращими в нашій кар'єрі.",
		"Обладнання тимчасово перейшло у власність місцевої громади.",
		"{player} продовжує спостереження. Тепер — бігом.",
	],
	"event.monkey_steal.setup": ["Для капуцина не існує поняття «чуже». Існує лише «ще не моє»."],
	"event.monkey_steal.after": ["{player} обирає тактику переговорів. Мавпа обирає тактику втечі."],
	"event.knocked_croc.setup": [
		"Крокодили здатні годинами залишатися нерухомими, очікуючи на слушний момент.",
		"{player} обережно наближається до рептилії, щоб записати її характерні звуки.",
	],
	"event.knocked_croc.after": ["Слушний момент настав.", "Звук записано. Звукорежисера — майже."],
	"event.knocked_cassowary.setup": ["Казуари уникають конфліктів. Як правило.", "{player} вирішує підійти трохи ближче для кращого ракурсу."],
	"event.knocked_cassowary.after": ["Це був виняток із правила.", "Ракурс справді став кращим. Ненадовго."],
	"event.fruit_hit.setup": ["Капуцини щедро діляться їжею з гостями."],
	"event.fruit_hit.after": ["Влучно.", "{player} отримує свою частку. Прямо в голову."],
	"event.fell_water.setup": ["Береги тропічних водойм слизькі й підступні.", "{player} досліджує береговий ландшафт."],
	"event.fell_water.after": ["Тепер — і підводний ландшафт.", "Температура води, за попередніми даними, комфортна."],
	"event.shove.setup": ["Співпраця в польових умовах вимагає довіри між членами команди."],
	"event.shove.after": ["Довіру втрачено.", "{player} отримує цінний урок командної роботи."],
	"event.shove_animal.setup": ["Наша команда дотримується принципу невтручання в дику природу."],
	"event.shove_animal.after": ["Майже завжди.", "Природа відповіла взаємністю."],
	"event.downed.setup": ["Джунглі не прощають помилок."],
	"event.downed.after": ["{player} приймає рішення трохи полежати й обміркувати свої дії."],
	"event.revive.after": ["Взаємодопомога — ключ до виживання. І до зарплати."],
	"event.airhorn.after": ["Сучасні методи безконтактного спостереження в дії."],

	"filler": [
		"Кожна хвилина в джунглях — це урок терпіння.",
		"Тим часом життя в лісі йде своїм ходом.",
		"Природа не терпить поспіху. Наша команда — не терпить природи.",
	],
	"outro_good": [
		"Експедиція повертається з цінними кадрами. Наука вдячна. Глядачі — у захваті.",
		"Джунглі відкрили нам ще кілька своїх таємниць. І забрали трохи нашого обладнання.",
	],
	"outro_chaos": [
		"Чи дізналися ми щось нове про дику природу? Безумовно. Здебільшого — про власну.",
		"Ця експедиція увійде в історію. Можливо, як навчальний приклад.",
	],
	"outro_fail": [
		"Іноді найважливіший результат експедиції — повернутися з неї.",
		"Ми повернемося. Коли загоїться.",
	],
	"no_footage": ["На жаль, жодна касета не повернулася з джунглів. Але ми пам'ятаємо, що там було. Здебільшого — крики."],
}


## Recorded narrator lines (assets/voice/nXX.mp3). VOICED_USE lists the LINES keys each one is
## used for; when a key has voiced lines, they are preferred over text-only ones.
const VOICED := {
	"res://assets/voice/n01.mp3": "Джунглі — це місце, де кожен має свою роль. На жаль, наша команда досі не визначилася зі своєю.",
	"res://assets/voice/n02.mp3": "У дикій природі терпіння — одна з найважливіших якостей. Особливо коли ти вже двадцять хвилин чекаєш, поки хтось перестане шуміти.",
	"res://assets/voice/n03.mp3": "Дослідники обережно наближаються до невідомого. Принаймні, так було заплановано.",
	"res://assets/voice/n04.mp3": "Природа не поспішає. Вона нікуди не запізнюється. На відміну від нашого оператора.",
	"res://assets/voice/n05.mp3": "Кожна експедиція приносить нові відкриття. Деякі з них команда воліла б не робити.",
	"res://assets/voice/n06.mp3": "У цьому регіоні виживання залежить від здатності швидко адаптуватися. Або дуже швидко бігати.",
	"res://assets/voice/n07.mp3": "Мавпи відомі своїм інтелектом та допитливістю. Особливо їх цікавлять предмети, які належать іншим.",
	"res://assets/voice/n08.mp3": "Молоді особини часто граються з незнайомими об'єктами. Іноді ці об'єкти коштують дорожче за всю їхню зграю.",
	"res://assets/voice/n09.mp3": "Для мавп крадіжка — не злочин. Це просто альтернативний спосіб отримання ресурсів.",
	"res://assets/voice/n10.mp3": "Крокодил може залишатися нерухомим годинами. Його терпіння справді вражає. Наш оператор, схоже, вирішив перевірити його особисто.",
	"res://assets/voice/n11.mp3": "Вода приховує безліч таємниць. Деякі з них мають дуже великі зуби.",
	"res://assets/voice/n12.mp3": "Наближатися до крокодила рекомендується з особливою обережністю. Наша команда, очевидно, отримала інші рекомендації.",
	"res://assets/voice/n13.mp3": "Наукові дослідження рідко проходять за планом. Саме тому науковці ведуть записи.",
	"res://assets/voice/n14.mp3": "Іноді найцінніші відкриття трапляються випадково. Наприклад, коли оператор падає у воду разом із камерою.",
	"res://assets/voice/n15.mp3": "Попри численні труднощі, команда продовжує свою роботу. Переважно тому, що дорога назад поки що невідома.",
	"res://assets/voice/n16.mp3": "Цей рідкісний момент поведінки тварини вдалося зафіксувати на камеру. Разом із криком нашого звукорежисера.",
	"res://assets/voice/n17.mp3": "Вперше зафіксовано випадок, коли мавпа самостійно провела відеозйомку. Результати перевершили очікування дослідників.",
	"res://assets/voice/n18.mp3": "Казуар вважається одним із найнебезпечніших птахів планети. Сьогодні він, здається, особливо зацікавлений у нашій знімальній групі.",
	"res://assets/voice/n19.mp3": "Ми стали свідками рідкісного явища — командної роботи. Щоправда, усі учасники команди працювали над втечею.",
	"res://assets/voice/n20.mp3": "Експедиція добігає кінця. Наукова цінність отриманих матеріалів ще оцінюється. Моральний стан команди — ні.",
}
const VOICED_USE := {
	"res://assets/voice/n01.mp3": ["intro"],
	"res://assets/voice/n02.mp3": ["filler"],
	"res://assets/voice/n03.mp3": ["intro", "event.fell_water.setup"],
	"res://assets/voice/n04.mp3": ["filler"],
	"res://assets/voice/n05.mp3": ["filler", "outro_chaos"],
	"res://assets/voice/n06.mp3": ["intro", "event.cass_charge.setup"],
	"res://assets/voice/n07.mp3": ["aspect.monkey.curious", "event.camera_stolen.setup", "event.monkey_steal.setup"],
	"res://assets/voice/n08.mp3": ["aspect.monkey.social", "event.camera_stolen.setup"],
	"res://assets/voice/n09.mp3": ["aspect.monkey.steal", "event.monkey_steal.setup"],
	"res://assets/voice/n10.mp3": ["aspect.croc.lurk", "event.knocked_croc.setup"],
	"res://assets/voice/n11.mp3": ["aspect.croc.swim", "aspect.croc.hunt"],
	"res://assets/voice/n12.mp3": ["aspect.croc.threat", "event.knocked_croc.setup"],
	"res://assets/voice/n13.mp3": ["outro_fail"],
	"res://assets/voice/n14.mp3": ["event.fell_water.after"],
	"res://assets/voice/n15.mp3": ["outro_fail", "event.downed.after"],
	"res://assets/voice/n16.mp3": ["event.knocked_croc.after", "event.knocked_cassowary.after", "event.fruit_hit.after"],
	"res://assets/voice/n17.mp3": ["event.camera_stolen.after"],
	"res://assets/voice/n18.mp3": ["aspect.cassowary.display", "aspect.cassowary.charge", "event.knocked_cassowary.setup"],
	"res://assets/voice/n19.mp3": ["outro_chaos", "event.revive.after"],
	"res://assets/voice/n20.mp3": ["outro_good", "outro_chaos"],
}

static var _voiced_by_key := {}
static var _file_by_text := {}

static func _index() -> void:
	if not _file_by_text.is_empty():
		return
	for f in VOICED:
		_file_by_text[VOICED[f]] = f
		for k in VOICED_USE[f]:
			if not _voiced_by_key.has(k):
				_voiced_by_key[k] = []
			_voiced_by_key[k].append(VOICED[f])

static func has_key(key: String) -> bool:
	_index()
	return LINES.has(key) or _voiced_by_key.has(key)

## Audio file for a narrator line, or "" if it is text-only.
static func voice_file(text: String) -> String:
	_index()
	return _file_by_text.get(text, "")

static func pick(key: String, rng: RandomNumberGenerator, tokens := {}) -> String:
	_index()
	var arr: Array = _voiced_by_key.get(key, [])
	if arr.is_empty() or rng.randf() < 0.15 and not LINES.get(key, []).is_empty():
		arr = LINES.get(key, [])
	if arr.is_empty():
		arr = _voiced_by_key.get(key, [])
	if arr.is_empty():
		return ""
	var s: String = arr[rng.randi() % arr.size()]
	for k in tokens:
		s = s.replace("{%s}" % k, str(tokens[k]))
	return s
