class_name GearRack extends StaticBody3D
## The expedition's gear stall at the start of a level: a two-sided plank table with a
## raised middle shelf under a striped awning. Every item the team brings lies on it,
## laid lengthwise along the rows, long guns and tools on the middle shelf.

const DECK := 0.80
const SHELF := 1.10
const DEPTH := 1.40
const GAP := 0.14
const MIN_LENGTH := 2.4
const MAX_LENGTH := 5.2
const WOOD := Color("9a6a3e")
const WOOD_DARK := Color("6a4528")
const CANVAS := Color("e6d8b4")
const CANVAS_STRIPE := Color("5f7343")

var length := MIN_LENGTH

## `sizes` are the items' box sizes (x, y, z with z the long side). Returns one rack-local
## pose per item, in the same order. Items that do not fit lie on the ground in front.
func arrange(sizes: Array, flat: Array) -> Array:
	var total := 0.0
	var longest := 0.0
	for extent: Vector3 in sizes:
		var run := _run(extent)
		total += run + GAP
		longest = maxf(longest, run)
	length = clampf(maxf(ceilf(total / 3.0 * 10.0) / 10.0, longest + 0.3), MIN_LENGTH, MAX_LENGTH)
	_build()
	# Rows: the middle shelf, then the deck on each side of it.
	var rows := [[SHELF, 0.0], [DECK, -0.44], [DECK, 0.44], [0.0, -1.15]]
	var cursors := [0.0, 0.0, 0.0, 0.0]
	var order: Array = range(sizes.size())
	order.sort_custom(func(a: int, b: int) -> bool: return _run(sizes[a]) > _run(sizes[b]))
	var poses: Array = []
	poses.resize(sizes.size())
	for index: int in order:
		var extent: Vector3 = sizes[index]
		var run := _run(extent)
		# Long things take the middle shelf first; short ones fill the deck, then the shelf.
		var row := 3
		for candidate: int in ([0, 1, 2] if run >= 0.75 else [1, 2, 0]):
			if cursors[candidate] + run <= length:
				row = candidate
				break
		# Lengthwise along the rack; weapons lie on their side, gear stands upright and a
		# tall bundle such as a tripod lies down.
		var basis := Basis(Vector3.UP, PI * 0.5)
		var height := extent.y
		if extent.y > maxf(extent.x, extent.z) * 2.0:
			basis = Basis(Vector3.BACK, PI * 0.5)
			height = extent.x
		elif flat[index]:
			basis = basis * Basis(Vector3.BACK, PI * 0.5)
			height = extent.x
		var along: float = -length * 0.5 + cursors[row] + run * 0.5
		cursors[row] += run + GAP
		poses[index] = Transform3D(basis, Vector3(along, float(rows[row][0]) + height * 0.5 + 0.012, float(rows[row][1])))
	return poses

## How much rack length an item takes: its long side.
static func _run(extent: Vector3) -> float:
	return extent.y if extent.y > maxf(extent.x, extent.z) * 2.0 else extent.z

func _build() -> void:
	collision_layer = 1
	collision_mask = 0
	var half := length * 0.5
	# Table top with plank seams, stretcher shelf and legs.
	_solid(Vector3(length + 0.24, 0.06, DEPTH), Vector3(0, DECK - 0.03, 0), WOOD)
	for seam in range(-2, 3):
		MK.part(self, MK.box(Vector3(length + 0.25, 0.062, 0.012)), WOOD_DARK, Vector3(0, DECK - 0.03, seam * 0.28))
	MK.part(self, MK.box(Vector3(length, 0.04, DEPTH - 0.3)), WOOD_DARK, Vector3(0, 0.24, 0))
	var legs := maxi(2, ceili(length / 1.4) + 1)
	for i in legs:
		var x := lerpf(-half, half, float(i) / float(legs - 1))
		for z in [-DEPTH * 0.5 + 0.08, DEPTH * 0.5 - 0.08]:
			MK.part(self, MK.box(Vector3(0.09, DECK - 0.06, 0.09)), WOOD_DARK, Vector3(x, (DECK - 0.06) * 0.5, z))
		# Middle shelf posts.
		MK.part(self, MK.box(Vector3(0.06, SHELF - DECK, 0.06)), WOOD_DARK, Vector3(x, (SHELF + DECK) * 0.5 - 0.02, 0))
	_solid(Vector3(length, 0.05, 0.40), Vector3(0, SHELF - 0.025, 0), WOOD.lightened(0.08))
	# Lips along the shelf edges so nothing looks as if it could roll off.
	for z in [-0.205, 0.205]:
		MK.part(self, MK.box(Vector3(length, 0.035, 0.02)), WOOD_DARK, Vector3(0, SHELF + 0.012, z))
	# Awning on four poles.
	var roof := 2.35
	for x in [-half - 0.08, half + 0.08]:
		for z in [-DEPTH * 0.5 - 0.12, DEPTH * 0.5 + 0.12]:
			MK.part(self, MK.cyl(0.035, 0.045, roof), WOOD_DARK, Vector3(x, roof * 0.5, z))
	var stripes := maxi(3, roundi((length + 0.5) / 0.32))
	var stripe_width := (length + 0.5) / stripes
	for i in stripes:
		var x := -(length + 0.5) * 0.5 + stripe_width * (i + 0.5)
		var tint := CANVAS if i % 2 == 0 else CANVAS_STRIPE
		for side in [-1.0, 1.0]:
			# Two pitched halves meeting over the middle.
			MK.part(self, MK.box(Vector3(stripe_width, 0.025, DEPTH * 0.5 + 0.34)), tint,
				Vector3(x, roof + 0.13, side * (DEPTH * 0.25 + 0.17)), Vector3(side * 14.0, 0, 0))
			# Scalloped valance.
			MK.part(self, MK.box(Vector3(stripe_width * 0.96, 0.16, 0.02)), tint, Vector3(x, roof - 0.04, side * (DEPTH * 0.5 + 0.48)))
	for side in [-1.0, 1.0]:
		var title := Label3D.new()
		title.text = "СПОРЯДЖЕННЯ"
		title.font_size = 72
		title.pixel_size = 0.0045
		title.outline_size = 14
		title.modulate = Color("fff4dc")
		title.outline_modulate = Color("3b2a1a")
		title.double_sided = false
		title.position = Vector3(0, roof + 0.32, side * (DEPTH * 0.5 + 0.31))
		title.rotation.y = 0.0 if side > 0.0 else PI
		MK.part(self, MK.box(Vector3(2.15, 0.30, 0.04)), WOOD_DARK, Vector3(0, roof + 0.32, side * (DEPTH * 0.5 + 0.28)))
		add_child(title)

func _solid(extent: Vector3, at: Vector3, tint: Color) -> void:
	MK.part(self, MK.box(extent), tint, at)
	var shape := BoxShape3D.new()
	shape.size = extent
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	add_child(collision)
