extends Node3D
## Renders a built-in TV channel: a slow camera flight over a level from its start to its
## finish, with the channel's logo in a corner. Run it through Godot's Movie Maker:
##
## Godot --path . --write-movie content/packs/core/channels/jungle.ogv --fixed-fps 24 \
##     --quit-after 480 res://tools/video/render_channel.tscn -- res://src/route/jungle_shortcut.tscn "КАНАЛ «ДЖУНГЛІ»"
##
## The movie length follows --quit-after; the flight spans that many frames and loops back.

var _from: Vector3
var _to: Vector3
var _frames: int = 480
var _frame: int = 0
var _camera: Camera3D

func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var scene_path: String = args[0] if args.size() > 0 else "res://src/route/jungle_shortcut.tscn"
	var logo: String = args[1] if args.size() > 1 else ""
	var quit_after: int = OS.get_cmdline_args().find("--quit-after")
	if quit_after >= 0:
		_frames = maxi(OS.get_cmdline_args()[quit_after + 1].to_int(), 24)
	SmoothMotion.enable(get_tree())
	var course: Node3D = (load(scene_path) as PackedScene).instantiate() as Node3D
	add_child(course)
	var start: Vector3 = (course.get_node("Start") as Marker3D).position
	var finish: Vector3 = (course.get_node("Finish") as Node3D).position
	var plan: RoutePlan = RoutePlan.new(1642, start.y)
	plan.rest_position = (course.get_node("Rest") as Marker3D).position
	var terrain: RouteTerrain = RouteTerrain.new(plan, 0.0)
	add_child(terrain)
	terrain.dress_authored(course.get_node("Jungle") as Node3D, true)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1642
	for slot: Node in course.get_node("CourseModules").get_children():
		var variants: Array[Node] = slot.get_children()
		if not variants.is_empty():
			terrain.dress_authored(variants[rng.randi_range(0, variants.size() - 1)] as Node3D, true)
	_from = start + Vector3(0.0, 13.0, 10.0)
	_to = finish + Vector3(0.0, 13.0, 8.0)
	_camera = Camera3D.new()
	_camera.fov = 62.0
	_camera.far = 400.0
	_camera.current = true
	add_child(_camera)
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var badge: Label = Label.new()
	badge.text = logo
	badge.add_theme_font_override("font", UIK.display())
	badge.add_theme_font_size_override("font_size", 26)
	badge.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	badge.add_theme_constant_override("outline_size", 6)
	badge.position = Vector2(20, 14)
	layer.add_child(badge)
	_place(0.0)

func _process(_delta: float) -> void:
	_frame += 1
	_place(float(_frame) / float(_frames))

func _place(t: float) -> void:
	# There and back, eased, so the looping channel has no jump.
	var k: float = 0.5 - 0.5 * cos(t * TAU)
	var at: Vector3 = _from.lerp(_to, k) + Vector3(sin(t * TAU * 2.0) * 3.0, sin(t * TAU) * 1.5, 0.0)
	_camera.position = at
	var ahead: Vector3 = _from.lerp(_to, clampf(k + 0.18, 0.0, 1.0)) - Vector3(0.0, 11.0, 0.0)
	if ahead.distance_to(at) < 4.0:
		ahead = _to - Vector3(0.0, 6.0, 12.0)
	_camera.look_at(ahead)
