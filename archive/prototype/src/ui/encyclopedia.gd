extends Control
## Research encyclopedia: species and their behaviour aspects. An aspect unlocks only
## when it was documented on footage (or sound) that made it back to base.

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var research: Dictionary = Game.state.get("research", {})
	var total := SpeciesDB.all_aspect_keys().size()
	var m := UIK.modal("Дослідницька енциклопедія", Vector2(1100, 720), "Досліджено аспектів: %d / %d" % [research.size(), total])
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	for sp in SpeciesDB.DEFS:
		var d: Dictionary = SpeciesDB.DEFS[sp]
		var seen: bool = Game.state.get("seen", {}).has(sp)
		var page := UIK.vbox(8)
		page.name = d["name"] if seen else "???"
		var head := UIK.vbox(2)
		head.add_child(UIK.label(d["name"] if seen else "Невідомий вид", 26, UIK.INK, true))
		head.add_child(UIK.label(d["latin"] if seen else "Позначте біноклем або зніміть на камеру", 16, UIK.MUTED))
		if seen:
			head.add_child(UIK.label(d["desc"], 16, UIK.INK))
		page.add_child(head)
		var n := 0
		for a in d["aspects"]:
			var key := "%s.%s" % [sp, a]
			var ad: Dictionary = d["aspects"][a]
			var done := research.has(key)
			if done:
				n += 1
			var card := UIK.card(Color("e7f2d8") if done else Color("ece4d2"))
			var cv := UIK.vbox(2)
			card.add_child(cv)
			var top := UIK.hbox(8)
			var nl := UIK.label(("✔ " if done else "🔒 ") + ad["name"] + ("  🎙" if ad.get("sound", false) else ""), 18, UIK.INK if done else UIK.MUTED, true)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			top.add_child(nl)
			top.add_child(UIK.label("рідкісність %d" % int(ad["rarity"]), 14, UIK.MUTED))
			if done:
				top.add_child(UIK.label("найкраща якість %d%%" % int(float(research[key]) * 100), 14, UIK.GREEN, true))
			cv.add_child(top)
			cv.add_child(UIK.label(ad["desc"] if done or seen else "Поведінка ще не задокументована.", 15, UIK.INK if done else UIK.MUTED))
			page.add_child(card)
		page.add_child(UIK.label("Прогрес виду: %d / %d" % [n, d["aspects"].size()], 16, UIK.INK, true))
		tabs.add_child(UIK.scroll(page))
		tabs.set_tab_title(tabs.get_tab_count() - 1, d["name"] if seen else "???")
