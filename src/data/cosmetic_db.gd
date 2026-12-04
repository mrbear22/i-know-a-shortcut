class_name CosmeticDB extends RefCounted
## Cosmetic slots. "fans" = subscribers needed to unlock. Models are built in PlayerModel.gd by "style".

const SLOTS := ["body", "hat", "bandana", "shirt", "pants", "glasses", "skin"]
const SLOT_NAMES := {"body": "Персонаж", "hat": "Капелюх", "bandana": "Хустка", "shirt": "Одяг", "pants": "Штани й взуття", "glasses": "Окуляри", "skin": "Тон шкіри"}

const DEFAULT_LOOK := {"body": "man1", "hat": "pith", "bandana": "red", "shirt": "khaki", "pants": "green_shorts", "glasses": "none", "skin": "s0"}

const CONCEPT_LOOKS := [
	{"body":"man1", "hat":"pith", "bandana":"red", "shirt":"khaki", "pants":"green_shorts", "glasses":"none"},
	{"body":"man1_fitted", "hat":"none", "bandana":"none", "shirt":"tank", "pants":"bare_shorts", "glasses":"none"},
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
