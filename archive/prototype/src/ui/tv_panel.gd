extends Control
## TV: watch documentaries of past expeditions and raw clips of the last one.
## "Play" starts it on the lobby TV for everybody; this panel shows it full size.

var screen: TextureRect
var overlay: Control
var sub_l: Label
var list: VBoxContainer
var seg := {}
var clip_t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := UIK.modal("Телевізор", Vector2(1400, 800))
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var h := UIK.hbox(14)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	var left := UIK.vbox(6)
	h.add_child(left)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIK.sb(Color("15151a"), 12, Color("2a2a30"), 4, 6))
	left.add_child(frame)
	var box := Control.new()
	box.custom_minimum_size = Vector2(960, 540)
	frame.add_child(box)
	screen = TextureRect.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(screen)
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	box.add_child(overlay)
	sub_l = UIK.label("", 22, Color("fffbe8"), false)
	sub_l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	sub_l.offset_left = 40
	sub_l.offset_right = -40
	sub_l.offset_top = -110
	sub_l.offset_bottom = -14
	sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sub_l.add_theme_color_override("font_shadow_color", Color.BLACK)
	sub_l.add_theme_constant_override("outline_size", 8)
	sub_l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	box.add_child(sub_l)
	var ctl := UIK.hbox(10)
	ctl.add_child(UIK.button("■ Зупинити", func(): get_node("/root/Main").level_req("tv", ["stop"])))
	ctl.add_child(UIK.label("Відтворення синхронізоване: його бачать усі на телевізорі в лоббі.", 14, UIK.MUTED))
	left.add_child(ctl)
	list = UIK.vbox(8)
	var sc := UIK.scroll(list)
	sc.custom_minimum_size = Vector2(360, 0)
	h.add_child(sc)
	_fill()
	var lv = get_node("/root/Main").level
	if lv and "tv" in lv and lv.tv:
		screen.texture = lv.tv.texture()
		lv.tv.info.connect(_on_info)
		sub_l.text = lv.tv_sub.text

func on_close() -> void:
	var lv = get_node("/root/Main").level
	if lv and "tv" in lv and lv.tv and lv.tv.info.is_connected(_on_info):
		lv.tv.info.disconnect(_on_info)

func on_subtitle(t: String) -> void:
	sub_l.text = t

func on_docu_started(_d: Dictionary) -> void:
	pass

func _on_info(s: Dictionary, t: float) -> void:
	seg = s
	clip_t = t
	overlay.queue_redraw()

func _play(what: String) -> void:
	get_node("/root/Main").level_req("tv", [what])

func _fill() -> void:
	for c in list.get_children():
		c.queue_free()
	var hist: Array = Game.state.get("history", [])
	list.add_child(UIK.label("Випуски каналу", 20, UIK.INK, true))
	if hist.is_empty():
		list.add_child(UIK.label("Ще немає жодного випуску. Вирушайте в експедицію з дошки праворуч від входу!", 15, UIK.MUTED))
	for i in range(hist.size() - 1, -1, -1):
		var hh: Dictionary = hist[i]
		var card := UIK.card()
		var cv := UIK.vbox(4)
		card.add_child(cv)
		cv.add_child(UIK.label(hh.get("title", "Випуск"), 17, UIK.INK, true))
		cv.add_child(UIK.label("%d переглядів · +%d підп. · %s" % [int(hh.get("views", 0)), int(hh.get("subs", 0)), "ціль ✔" if hh.get("ok", false) else "ціль ✘"], 14, UIK.MUTED))
		for hl in hh.get("highlights", []).slice(0, 3):
			cv.add_child(UIK.label("• " + hl, 14, UIK.INK))
		var di := int(hh.get("docu", -1))
		if di >= 0:
			cv.add_child(UIK.button("▶ Дивитися сюжет", _play.bind("docu:%d" % di)))
		list.add_child(card)
	if hist.size() > 0:
		var clips: Array = hist[-1].get("clip_info", [])
		if clips.size() > 0:
			list.add_child(UIK.label("Сирі кадри останньої експедиції", 20, UIK.INK, true))
			for k in clips.size():
				var ci: Dictionary = clips[k]
				var row := UIK.hbox(6)
				var l := UIK.label(ci.get("label", "Кліп"), 14, UIK.INK)
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(l)
				row.add_child(UIK.button("▶", _play.bind("clip:%d" % k), 50))
				list.add_child(row)

func _draw_overlay() -> void:
	if seg.is_empty():
		return
	var s := overlay.size
	var f := UIK.font(true)
	if seg.get("type", "") == "title":
		overlay.draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.05, 0.04))
		var lines: PackedStringArray = String(seg.get("text", "")).split("\n")
		for i in lines.size():
			overlay.draw_string(f, Vector2(0, s.y * 0.42 + i * 44), lines[i], HORIZONTAL_ALIGNMENT_CENTER, s.x, 36 if i == 0 else 26, Color("f3e9d2"))
		return
	if seg.get("type", "") == "clip":
		# raw camcorder look
		overlay.draw_string(f, Vector2(24, 40), "● REC  %02d:%02d" % [int(clip_t) / 60, int(clip_t) % 60], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ff3b30"))
		var who := "ОПЕРАТОР: МАВПА" if seg.get("pov", "") == "monkey" else ("ОПЕРАТОР: " + String(seg.get("operator", "")).to_upper() if seg.get("operator", "") != "" else "")
		overlay.draw_string(f, Vector2(s.x - 424, 40), who, HORIZONTAL_ALIGNMENT_RIGHT, 400, 18, Color.WHITE)
		for c in [Vector2(14, 14), Vector2(s.x - 14, 14), Vector2(14, s.y - 14), Vector2(s.x - 14, s.y - 14)]:
			var dx := 34.0 if c.x < s.x * 0.5 else -34.0
			var dy := 34.0 if c.y < s.y * 0.5 else -34.0
			overlay.draw_line(c, c + Vector2(dx, 0), Color(1, 1, 1, 0.7), 2)
			overlay.draw_line(c, c + Vector2(0, dy), Color(1, 1, 1, 0.7), 2)
	else:
		overlay.draw_string(f, Vector2(24, 40), "WILD CREW", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.75))
