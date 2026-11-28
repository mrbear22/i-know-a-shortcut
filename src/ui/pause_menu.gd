extends Control

func _ready() -> void:
	var m := UIK.modal("Пауза", Vector2(560, 420), "Гра триває для інших гравців.")
	var root: Control = m[0]
	var v: VBoxContainer = m[1]
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	v.add_child(UIK.button("Продовжити", func(): get_node("/root/Main").close_panel()))
	var lv = get_node("/root/Main").level
	if lv and "map" in lv and lv.map:
		v.add_child(UIK.label("Застрягли? Кнопка нижче поверне вас у табір.", 15, UIK.MUTED))
		v.add_child(UIK.button("Повернутися в табір", _unstuck))
	v.add_child(UIK.button("Вийти в головне меню", func(): get_node("/root/Main").quit_to_menu()))
	v.add_child(UIK.button("Вийти з гри", func(): get_tree().quit()))

func _unstuck() -> void:
	var lv = get_node("/root/Main").level
	var me = Sync.local_player()
	if me and lv:
		me.teleport(lv.respawn_point(), me.look_yaw)
	get_node("/root/Main").close_panel()
