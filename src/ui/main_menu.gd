extends Control
## Title screen: name, host / join, quick help.

var name_e: LineEdit
var ip_e: LineEdit
var port_e: LineEdit
var status_l: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	var bg := ColorRect.new()
	bg.color = Color("2f5a2e")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var deco := Control.new()
	deco.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	deco.draw.connect(_draw_deco.bind(deco))
	add_child(deco)
	var pc := PanelContainer.new()
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pc.custom_minimum_size = Vector2(620, 0)
	UIK.at(pc, Vector2(-310, -300), pc.custom_minimum_size)
	add_child(pc)
	var v := UIK.vbox(12)
	pc.add_child(v)
	var logo := UIK.label("WILD CREW", 64, UIK.ORANGE, true)
	logo.add_theme_font_override("font", UIK.display())
	v.add_child(logo)
	v.add_child(UIK.label("Кооперативні зйомки дикої природи. Що може піти не так?", 18, UIK.MUTED))
	v.add_child(UIK.label("Ваше ім'я", 16, UIK.MUTED))
	name_e = LineEdit.new()
	name_e.text = Profile.player_name
	name_e.max_length = 20
	v.add_child(name_e)
	var hb := UIK.hbox(10)
	var host_b := UIK.button("Створити гру (хост)", _host, 280)
	host_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(host_b)
	port_e = LineEdit.new()
	port_e.text = str(Net.DEFAULT_PORT)
	port_e.custom_minimum_size = Vector2(110, 0)
	port_e.tooltip_text = "Порт"
	hb.add_child(port_e)
	v.add_child(hb)
	var jb := UIK.hbox(10)
	ip_e = LineEdit.new()
	ip_e.placeholder_text = "IP хоста, напр. 192.168.0.12"
	ip_e.text = "127.0.0.1"
	ip_e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jb.add_child(ip_e)
	jb.add_child(UIK.button("Приєднатися", _join, 200))
	v.add_child(jb)
	status_l = UIK.label("", 16, UIK.RED)
	v.add_child(status_l)
	v.add_child(UIK.label("Керування: WASD, Shift — біг, Space — стрибок, E — взяти/взаємодія, G — покласти, Q — кинути, ЛКМ — використати, ПКМ — видошукач, коліщатко — зум, F — позначка, 1 — помахати, M — мапа, J — енциклопедія, Tab — цілі.", 14, UIK.MUTED))
	v.add_child(UIK.label("Гра через інтернет: хост відкриває UDP-порт %d (або використовуйте Radmin VPN / ZeroTier / Tailscale)." % Net.DEFAULT_PORT, 14, UIK.MUTED))
	v.add_child(UIK.button("Голосовий чат", func(): get_node("/root/Main").open_panel(preload("res://src/ui/voice_panel.gd").new()), 0))
	var qb := UIK.button("Вийти", func(): get_tree().quit(), 0)
	v.add_child(qb)
	Net.join_failed.connect(_on_join_failed)

func _draw_deco(deco: Control) -> void:
	var s := deco.size
	for k in 18:
		var x := fmod(k * 173.0, s.x)
		deco.draw_circle(Vector2(x, s.y + 40), 180 + (k % 5) * 40, Color("3f7a33").lerp(Color("5e9a3a"), (k % 3) / 3.0))
	deco.draw_rect(Rect2(0, 0, s.x, 6), Color("e8792e"))

func set_status(t: String) -> void:
	if status_l:
		status_l.text = t

func _save_name() -> void:
	var n := name_e.text.strip_edges()
	if n != "":
		Profile.player_name = n
		Profile.save()

func _host() -> void:
	_save_name()
	var err: int = get_node("/root/Main").start_host(int(port_e.text))
	if err != OK:
		set_status("Не вдалося відкрити порт %s (помилка %d)" % [port_e.text, err])

func _join() -> void:
	_save_name()
	set_status("Підключення…")
	var err: int = get_node("/root/Main").start_join(ip_e.text.strip_edges(), int(port_e.text))
	if err != OK:
		set_status("Помилка підключення (%d)" % err)

func _on_join_failed(content_mismatch: bool) -> void:
	set_status("?????? ??? ??? ??????? ????? ?????????????." if content_mismatch else "?? ??????? ???????????.")
