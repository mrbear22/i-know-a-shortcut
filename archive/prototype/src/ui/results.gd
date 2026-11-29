extends Control
## Post-expedition results: money breakdown, channel growth, discoveries, unlocks,
## and the button that premieres the documentary on the lobby TV.

var r := {}

func init(results: Dictionary) -> Control:
	r = results
	return self

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title := "Експедицію завершено" if not r.get("wiped", false) else "Евакуація"
	var m := UIK.modal(title, Vector2(900, 720), r.get("title", ""))
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var list := UIK.vbox(4)
	for line in r.get("lines", []):
		var h := UIK.hbox(8)
		var l := UIK.label(line[0], 17, UIK.INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		if int(line[1]) != 0:
			h.add_child(UIK.label(("+" if int(line[1]) > 0 else "") + UIK.money(int(line[1])), 17, UIK.GREEN if int(line[1]) > 0 else UIK.RED, true))
		list.add_child(h)
	var sc := UIK.scroll(list)
	sc.custom_minimum_size = Vector2(0, 300)
	v.add_child(sc)
	var tot := UIK.hbox(20)
	tot.add_child(UIK.label("Разом: %s" % UIK.money(int(r.get("money", 0))), 24, UIK.GREEN, true))
	tot.add_child(UIK.label("Перегляди: %d" % int(r.get("views", 0)), 20, UIK.INK, true))
	tot.add_child(UIK.label("+%d підписників" % int(r.get("subs", 0)), 20, UIK.ORANGE, true))
	v.add_child(tot)
	for u in r.get("unlocked", []):
		v.add_child(UIK.label("🔓 Відкрито — " + u, 16, UIK.ORANGE, true))
	if r.get("new_research", []).size() > 0:
		v.add_child(UIK.label("Нові записи в енциклопедії: " + ", ".join(r["new_research"].map(func(k): return SpeciesDB.aspect_name(k))), 15, UIK.INK))
	var b := UIK.button("📺  Прем'єра сюжету на телевізорі", _premiere)
	b.custom_minimum_size = Vector2(0, 56)
	v.add_child(b)
	Sfx.ui("cash", -6)

func _premiere() -> void:
	var main := get_node("/root/Main")
	main.close_panel()
	main.level_req("tv", ["docu:-1"])
	main.open_panel(preload("res://src/ui/tv_panel.gd").new())
