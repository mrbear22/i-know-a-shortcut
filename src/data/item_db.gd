class_name ItemDB extends RefCounted
## Physical items. "shop": sold in the HQ store. "fans": channel subscribers needed to unlock.
## Behaviour is keyed by "use" (camera, mic, binoculars, melee, firearm, bait, horn, medkit, tape);
## weapons and binoculars are driven by RouteWeapons.

## Items that are gear (kept in team storage and lost if abandoned in the jungle).
static func is_gear(t: String) -> bool:
	var item: Dictionary = Content.definition("item", t)
	return item.get("shop", false) and item.get("loadout", true)

static func iname(t: String) -> String:
	return Content.definition("item", t).get("name", t)

static func behavior(id: String) -> String:
	return Content.item_behavior(id)
