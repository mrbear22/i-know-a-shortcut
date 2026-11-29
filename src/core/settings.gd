extends Node
## Local game settings: display, audio buses and controls. Stored on this machine in
## user://settings.json and applied on start. Voice chat keeps its own file (Voice).

signal changed

const PATH := "user://settings.json"
const WINDOW_MODES := ["windowed", "fullscreen", "exclusive"]
const VSYNC_MODES := ["on", "adaptive", "off"]
const FPS_LIMITS := [0, 30, 60, 75, 120, 144, 165, 240]
const RESOLUTIONS := [
	Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160),
]
## Audio buses this autoload creates; every player in the game picks one of them.
const BUSES := {"music": "Music", "sfx": "SFX", "narration": "Narration"}

var data := {
	"window_mode": "windowed",
	"resolution": "1600x900",
	"render_scale": 1.0,
	"vsync": "on",
	"max_fps": 0,
	"master": 1.0,
	"music": 0.8,
	"sfx": 1.0,
	"narration": 1.0,
	"mouse_sensitivity": 1.0,
	"invert_y": false,
	"last_address": "127.0.0.1",
	"last_port": 24680,
}

func _ready() -> void:
	var saved := JsonStore.read(PATH)
	for key in data:
		if saved.has(key) and _same_kind(saved[key], data[key]):
			data[key] = saved[key]
	if data["window_mode"] not in WINDOW_MODES:
		data["window_mode"] = "windowed"
	if data["vsync"] not in VSYNC_MODES:
		data["vsync"] = "on"
	for key in BUSES:
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, BUSES[key])
		AudioServer.set_bus_send(index, "Master")
	apply_audio()
	# the window exists only after the first frame on some platforms
	apply_display.call_deferred()

func _same_kind(a: Variant, b: Variant) -> bool:
	var numbers := [TYPE_INT, TYPE_FLOAT]
	return typeof(a) == typeof(b) or (typeof(a) in numbers and typeof(b) in numbers)

func get_value(key: String) -> Variant:
	return data[key]

## Changes one setting, applies it right away and saves.
func set_value(key: String, value: Variant) -> void:
	data[key] = value
	if key in ["master", "music", "sfx", "narration"]:
		apply_audio()
	elif key in ["window_mode", "resolution", "render_scale", "vsync", "max_fps"]:
		apply_display()
	save()
	changed.emit()

func save() -> void:
	var error := JsonStore.write(PATH, data)
	if error != OK:
		push_warning("Settings save failed: " + error_string(error))

static func parse_resolution(text: String) -> Vector2i:
	var parts := text.split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i(1600, 900)
	return Vector2i(parts[0].to_int(), parts[1].to_int())

## Window sizes that fit the current screen (always at least the smallest preset).
func resolutions() -> Array:
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var fit := RESOLUTIONS.filter(func(r): return r.x <= screen.x and r.y <= screen.y)
	if not screen in fit and screen.x > 0:
		fit.append(screen)
	return fit if not fit.is_empty() else [RESOLUTIONS[0]]

func fullscreen() -> bool:
	return data["window_mode"] != "windowed"

func apply_display() -> void:
	Engine.max_fps = maxi(0, int(data["max_fps"]))
	if DisplayServer.get_name() == "headless":
		return
	var vsync := {
		"on": DisplayServer.VSYNC_ENABLED,
		"adaptive": DisplayServer.VSYNC_ADAPTIVE,
		"off": DisplayServer.VSYNC_DISABLED,
	}
	DisplayServer.window_set_vsync_mode(vsync[data["vsync"]])
	var mode := {
		"windowed": DisplayServer.WINDOW_MODE_WINDOWED,
		"fullscreen": DisplayServer.WINDOW_MODE_FULLSCREEN,
		"exclusive": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
	}
	if DisplayServer.window_get_mode() != mode[data["window_mode"]]:
		DisplayServer.window_set_mode(mode[data["window_mode"]])
	if not fullscreen():
		var screen := DisplayServer.window_get_current_screen()
		var size := parse_resolution(str(data["resolution"]))
		var usable := DisplayServer.screen_get_usable_rect(screen)
		size = Vector2i(mini(size.x, usable.size.x), mini(size.y, usable.size.y))
		DisplayServer.window_set_size(size)
		DisplayServer.window_set_position(usable.position + (usable.size - size) / 2)
	var viewport := get_viewport()
	var scale := clampf(float(data["render_scale"]), 0.5, 1.0)
	viewport.scaling_3d_scale = scale
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR

func apply_audio() -> void:
	_bus_volume("Master", float(data["master"]))
	for key in BUSES:
		_bus_volume(BUSES[key], float(data[key]))

func _bus_volume(bus: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	linear = clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(index, linear <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.001)))

## Text-to-speech bypasses the mixer, so the narrator volume is applied to it directly.
func tts_volume(base: int) -> int:
	return roundi(base * clampf(float(data["master"]), 0.0, 1.0) * clampf(float(data["narration"]), 0.0, 1.0))
