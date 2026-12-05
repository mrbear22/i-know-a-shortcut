class_name SettingsRow extends HBoxContainer
## One settings line: caption on the left, control on the right.

const CAPTION_WIDTH: float = 280.0

## Slider with its value printed next to it; read `slider` to connect signals.
class ValueSlider extends HBoxContainer:
	var slider := HSlider.new()
	var value_label: Label
	var _format: Callable

	func _init(lo: float, hi: float, step: float, value: float, format: Callable) -> void:
		_format = format
		add_theme_constant_override("separation", 12)
		slider.min_value = lo
		slider.max_value = hi
		slider.step = step
		slider.value = value
		slider.custom_minimum_size = Vector2(0, 28)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(slider)
		value_label = UIK.label(format.call(value), 16, UIK.INK, true)
		value_label.custom_minimum_size.x = 64
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(value_label)
		slider.value_changed.connect(func(v): value_label.text = _format.call(v))

func _init(caption: String, control: Control, hint := "") -> void:
	add_theme_constant_override("separation", 16)
	var label: Label = UIK.label(caption, 18, UIK.INK, true)
	label.custom_minimum_size.x = CAPTION_WIDTH
	label.tooltip_text = hint
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.tooltip_text = hint
	add_child(control)

static func slider(lo: float, hi: float, step: float, value: float, format: Callable) -> ValueSlider:
	return ValueSlider.new(lo, hi, step, value, format)

static func options(items: Array, selected: int) -> OptionButton:
	var o: OptionButton = OptionButton.new()
	for item in items:
		o.add_item(str(item))
	o.select(clampi(selected, 0, items.size() - 1))
	return o
