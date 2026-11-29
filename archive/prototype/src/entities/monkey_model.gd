class_name MonkeyModel extends Node3D
## Cartoon capuchin. Faces -Z. Procedural animation by state.

enum A { SIT, WALK, RUN, EAT, GROOM, CARRY, THROW, SCREECH, CURIOUS, PLAY, DRINK }

var body: Node3D
var head: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var tail: Array = []
var hand_r: Node3D
var jaw: Node3D
var baby: Node3D
var _ph := 0.0
var _t := 0.0

const FUR := Color("6b4428")
const FACE := Color("e8c49a")
const DARK := Color("3d2716")

func _init(with_baby := false, small := false) -> void:
	body = MK.pivot(self, Vector3(0, 0.42, 0), "Body")
	MK.part(body, MK.sphere(0.26), FUR, Vector3(0, 0.08, 0), Vector3(-25, 0, 0), Vector3(1.0, 1.25, 0.95))
	MK.part(body, MK.sphere(0.2), FACE, Vector3(0, 0.05, -0.12), Vector3(-25, 0, 0), Vector3(0.9, 1.1, 0.6))
	head = MK.pivot(body, Vector3(0, 0.4, -0.1), "Head")
	MK.part(head, MK.sphere(0.2), FUR, Vector3.ZERO)
	MK.part(head, MK.sphere(0.18), DARK, Vector3(0, 0.08, 0.02), Vector3.ZERO, Vector3(1.05, 0.7, 1.0))
	MK.part(head, MK.sphere(0.16), FACE, Vector3(0, -0.02, -0.08), Vector3.ZERO, Vector3(1.0, 0.95, 0.75))
	for s in [-1, 1]:
		MK.part(head, MK.sphere(0.08), FACE, Vector3(0.2 * s, 0.03, 0.0), Vector3.ZERO, Vector3(0.6, 1, 1))
		var e := MK.part(head, MK.sphere(0.04), Color("141414"), Vector3(0.065 * s, 0.03, -0.2))
		MK.part(e, MK.sphere(0.012), Color.WHITE, Vector3(0.01, 0.015, -0.03))
	jaw = MK.pivot(head, Vector3(0, -0.08, -0.12), "Jaw")
	MK.part(jaw, MK.sphere(0.09), FACE.darkened(0.05), Vector3(0, -0.02, -0.05), Vector3.ZERO, Vector3(1.2, 0.7, 1.0))
	MK.part(head, MK.sphere(0.03), DARK, Vector3(0, -0.02, -0.235))
	for s in [-1, 1]:
		var arm := MK.pivot(body, Vector3(0.2 * s, 0.25, -0.05))
		MK.part(arm, MK.capsule(0.06, 0.42), FUR, Vector3(0, -0.18, 0))
		var hand := MK.pivot(arm, Vector3(0, -0.4, 0))
		MK.part(hand, MK.sphere(0.06), DARK, Vector3.ZERO)
		var leg := MK.pivot(body, Vector3(0.13 * s, -0.12, 0.05))
		MK.part(leg, MK.capsule(0.07, 0.32), FUR, Vector3(0, -0.12, 0))
		MK.part(leg, MK.sphere(0.07), DARK, Vector3(0, -0.28, -0.05), Vector3.ZERO, Vector3(1, 0.6, 1.4))
		if s < 0:
			arm_l = arm
			leg_l = leg
		else:
			arm_r = arm
			leg_r = leg
			hand_r = MK.pivot(hand, Vector3(0, -0.04, 0), "Hand")
	var prev := MK.pivot(body, Vector3(0, -0.1, 0.22))
	for k in 7:
		var seg := MK.pivot(prev, Vector3(0, 0.0, 0.12) if k > 0 else Vector3.ZERO)
		MK.part(seg, MK.sphere(0.05 - k * 0.004), FUR, Vector3.ZERO)
		tail.append(seg)
		prev = seg
	if with_baby:
		baby = Node3D.new()
		var bm := MonkeyModel.new(false, true)
		bm.scale = Vector3.ONE * 0.45
		baby.add_child(bm)
		baby.position = Vector3(0, 0.3, 0.2)
		baby.rotation_degrees = Vector3(-30, 180, 0)
		body.add_child(baby)
	if small:
		set_meta("small", true)

func get_hand() -> Node3D:
	return hand_r

func animate(anim: int, a0: float, a1: float, dt: float) -> void:
	_t += dt
	var k := 1.0 - exp(-dt * 12.0)
	var by := 0.42
	var bx := -0.4
	var hx := 0.3
	var al := Vector3(-0.2, 0, -0.2)
	var ar := Vector3(-0.2, 0, 0.2)
	var ll := -0.6
	var lr := -0.6
	var jaw_o := 0.0
	var head_y := 0.0
	var head_z := 0.0
	match anim:
		A.SIT:
			by = 0.32
			bx = -0.05
			hx = 0.05
			ll = -1.3
			lr = -1.3
			head_y = sin(_t * 0.7) * 0.5
		A.WALK, A.RUN:
			var run := anim == A.RUN
			_ph += dt * (9.0 if not run else 15.0)
			var hop := absf(sin(_ph))
			by = 0.36 + hop * (0.1 if not run else 0.22)
			bx = -1.0
			hx = 0.9
			al = Vector3(-1.2 + sin(_ph) * 0.9, 0, -0.1)
			ar = Vector3(-1.2 + sin(_ph) * 0.9, 0, 0.1)
			ll = -0.3 - sin(_ph) * 0.9
			lr = -0.3 - sin(_ph) * 0.9
		A.EAT:
			by = 0.32
			bx = -0.05
			ll = -1.3
			lr = -1.3
			ar = Vector3(-2.3 + sin(_t * 8.0) * 0.25, 0, 0.6)
			jaw_o = absf(sin(_t * 10.0)) * 0.5
		A.GROOM:
			by = 0.32
			bx = -0.35
			hx = 0.4
			ll = -1.3
			lr = -1.3
			al = Vector3(-1.4 + sin(_t * 7.0) * 0.3, 0, 0.1)
			ar = Vector3(-1.4 + cos(_t * 7.0) * 0.3, 0, -0.1)
		A.CARRY:
			_ph += dt * 14.0
			by = 0.4 + absf(sin(_ph)) * 0.2
			bx = -0.6
			hx = 0.5
			ar = Vector3(-2.9, 0, 0.2)
			al = Vector3(-1.0 + sin(_ph) * 0.9, 0, -0.1)
			ll = -0.3 - sin(_ph) * 0.9
			lr = -0.3 + sin(_ph) * 0.9
			jaw_o = 0.4
		A.THROW:
			by = 0.5
			bx = 0.1
			var w := fmod(_t * 2.5, 1.0)
			ar = Vector3(-3.0 + w * 3.5, 0, 0.3)
			jaw_o = 0.6
		A.SCREECH:
			by = 0.45 + absf(sin(_t * 14.0)) * 0.15
			bx = 0.0
			al = Vector3(0, 0, -2.6)
			ar = Vector3(0, 0, 2.6)
			jaw_o = 1.0
		A.CURIOUS:
			by = 0.36
			bx = -0.5
			hx = 0.3
			head_z = sin(_t * 1.5) * 0.4
			ll = -1.0
			lr = -1.0
			ar = Vector3(-1.2, 0, 0.1)
		A.PLAY:
			_ph += dt * 12.0
			by = 0.4 + absf(sin(_ph)) * 0.35
			bx = -0.6
			al = Vector3(-2.5, 0, -0.5)
			ar = Vector3(-2.5, 0, 0.5)
			jaw_o = 0.6
		A.DRINK:
			by = 0.3
			bx = -1.3
			hx = 1.0
			al = Vector3(-1.4, 0, 0)
			ar = Vector3(-1.4, 0, 0)
			jaw_o = absf(sin(_t * 6.0)) * 0.3
	body.position.y = lerpf(body.position.y, by, k)
	body.rotation.x = lerpf(body.rotation.x, bx, k)
	head.rotation.x = lerpf(head.rotation.x, hx, k)
	head.rotation.y = lerpf(head.rotation.y, head_y, k * 0.3)
	head.rotation.z = lerpf(head.rotation.z, head_z, k)
	arm_l.rotation = arm_l.rotation.lerp(al, k)
	arm_r.rotation = arm_r.rotation.lerp(ar, k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, ll, k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, lr, k)
	jaw.rotation.x = lerpf(jaw.rotation.x, jaw_o * 0.6, k)
	for i in tail.size():
		var seg: Node3D = tail[i]
		seg.rotation.x = 0.35 + sin(_t * 2.5 + i * 0.6) * 0.15
		seg.rotation.y = sin(_t * 1.7 + i * 0.5) * 0.2
	if baby:
		var bm: MonkeyModel = baby.get_child(0)
		bm.animate(A.SIT if anim != A.GROOM else A.EAT, 0, 0, dt)
