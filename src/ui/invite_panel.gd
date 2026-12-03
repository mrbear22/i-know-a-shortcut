extends Control
## In-game friend picker for a game started outside Steam, where the Steam overlay and its
## invite dialog do not exist. Each invite is a Steam lobby invite sent through Net.

var _list: VBoxContainer
var _status: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Запросити друзів", Vector2(720, 600), "Запрошення прийде другові в чат Steam і на сторінку «Приєднатися» в грі.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	_list = UIK.vbox(8)
	v.add_child(UIK.scroll(_list))
	var row: HBoxContainer = UIK.hbox(12)
	_status = UIK.label("", 16, UIK.MUTED)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_status)
	row.add_child(UIK.button("Оновити", _fill, 150))
	v.add_child(row)
	_fill()

func _fill() -> void:
	for child: Node in _list.get_children():
		child.queue_free()
	var friends: Array[Dictionary] = Net.online_friends()
	if friends.is_empty():
		var hint: Label = UIK.label("Ніхто з друзів у Steam зараз не в мережі." if Net.can_invite() else Net.steam_error, 17, UIK.MUTED)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(hint)
		return
	for friend: Dictionary in friends:
		_list.add_child(_row(friend))

func _row(friend: Dictionary) -> Control:
	var card: PanelContainer = UIK.card(UIK.DARK)
	var line: HBoxContainer = UIK.hbox(12)
	card.add_child(line)
	var text: VBoxContainer = UIK.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	var who: Label = UIK.label(str(friend["name"]), 20, UIK.IVORY, true)
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(who)
	if friend["member"]:
		text.add_child(UIK.label("Уже в команді", 15, UIK.GOLD, true))
	elif friend["playing"]:
		text.add_child(UIK.label("Грає в цю гру", 15, UIK.GREEN, true))
	line.add_child(text)
	if not friend["member"]:
		var id: int = int(friend["id"])
		var name: String = str(friend["name"])
		var invite: Button = Button.new()
		invite.text = "Запросити"
		invite.custom_minimum_size = Vector2(150, 44)
		invite.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		invite.pressed.connect(func() -> void: _invite(invite, id, name))
		line.add_child(invite)
	return card

func _invite(button: Button, id: int, name: String) -> void:
	if not Net.invite_friend(id):
		_status.text = "Не вдалося надіслати запрошення: %s." % name
		return
	button.text = "Надіслано"
	button.disabled = true
	_status.text = "%s отримає запрошення в чаті Steam." % name
