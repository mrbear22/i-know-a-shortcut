class_name CrocModel extends Node3D
## Chunky cartoon crocodile, ~3.2 m. Faces -Z. a1 = jaw opening 0..1.

enum A { BASK, WALK, SWIM, LURK, LUNGE, HISS }

var root: Node3D
var head: Node3D
var jaw: Node3D
var segs: Array = []
var legs: Array = []
var _t := 0.0
const GREEN := Color("5d7a36")
const DARK := Color("3f5a24")
const BELLY := Color("d1c48a")

func _init() -> void:
	root = MK.pivot(self, Vector3(0, 0.3, 0), "Root")
	MK.part(root, MK.sphere(0.5), GREEN, Vector3(0, 0, 0), Vector3.ZERO, Vector3(1.0, 0.55, 1.5))
	MK.part(root, MK.sphere(0.48), BELLY, Vector3(0, -0.07, 0), Vector3.ZERO, Vector3(0.95, 0.45, 1.45))
	for k in 5:
		for s in [-1, 1]:
			MK.part(root, MK.box(Vector3(0.12, 0.1, 0.16)), DARK, Vector3(0.14 * s, 0.26, -0.5 + k * 0.25))
	head = MK.pivot(root, Vector3(0, 0.05, -0.72), "Head")
	MK.part(head, MK.sphere(0.32), GREEN, Vector3(0, 0.02, -0.1), Vector3.ZERO, Vector3(1.0, 0.6, 1.0))
	MK.part(head, MK.box(Vector3(0.42, 0.16, 0.75)), GREEN, Vector3(0, 0.02, -0.5))
	MK.part(head, MK.sphere(0.2), GREEN, Vector3(0, 0.03, -0.85), Vector3.ZERO, Vector3(1.05, 0.45, 0.6))
	for s in [-1, 1]:
		MK.part(head, MK.sphere(0.03), DARK, Vector3(0.06 * s, 0.11, -0.95))
		var eye := MK.pivot(head, Vector3(0.13 * s, 0.2, -0.12))
		MK.part(eye, MK.sphere(0.1), GREEN, Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.8, 1))
		MK.part(eye, MK.sphere(0.07), Color("e8d24a"), Vector3(0, 0.03, -0.05), Vector3.ZERO, Vector3(1, 1, 0.7))
		MK.part(eye, MK.box(Vector3(0.015, 0.08, 0.02)), Color("111111"), Vector3(0, 0.03, -0.1))
		MK.part(eye, MK.box(Vector3(0.14, 0.035, 0.12)), DARK, Vector3(0, 0.1, -0.03), Vector3(-15, 0, 0))
		for t in 5:  # upper teeth
			MK.part(head, MK.prism(Vector3(0.04, 0.07, 0.04)), Color("f4f0e6"), Vector3(0.19 * s, -0.08, -0.25 - t * 0.14), Vector3(180, 0, 0))
	jaw = MK.pivot(head, Vector3(0, -0.06, -0.05), "Jaw")
	MK.part(jaw, MK.box(Vector3(0.4, 0.1, 0.85)), BELLY.darkened(0.05), Vector3(0, -0.05, -0.45))
	MK.part(jaw, MK.box(Vector3(0.3, 0.04, 0.7)), Color("d0605a"), Vector3(0, 0.0, -0.42))
	for s in [-1, 1]:
		for t in 4:
			MK.part(jaw, MK.prism(Vector3(0.04, 0.06, 0.04)), Color("f4f0e6"), Vector3(0.17 * s, 0.03, -0.3 - t * 0.15))
	var prev := MK.pivot(root, Vector3(0, -0.02, 0.7))
	for k in 5:
		var seg := MK.pivot(prev, Vector3(0, 0, 0.34) if k > 0 else Vector3.ZERO)
		var r := 0.32 - k * 0.055
		MK.part(seg, MK.sphere(r), GREEN, Vector3(0, 0, 0.17), Vector3.ZERO, Vector3(1.0, 0.65, 1.3))
		MK.part(seg, MK.box(Vector3(0.06, 0.12, 0.14)), DARK, Vector3(0, r * 0.65, 0.17))
		segs.append(seg)
		prev = seg
	for p in [Vector3(-0.42, -0.1, -0.45), Vector3(0.42, -0.1, -0.45), Vector3(-0.42, -0.1, 0.45), Vector3(0.42, -0.1, 0.45)]:
		var leg := MK.pivot(root, p)
		MK.part(leg, MK.capsule(0.09, 0.32), GREEN, Vector3(0, -0.1, 0), Vector3(0, 0, 30 * signf(p.x)))
		MK.part(leg, MK.sphere(0.1), DARK, Vector3(0.08 * signf(p.x), -0.24, -0.04), Vector3.ZERO, Vector3(1.2, 0.5, 1.4))
		legs.append(leg)

func animate(anim: int, a0: float, a1: float, dt: float) -> void:
	_t += dt
	var k := 1.0 - exp(-dt * 10.0)
	var wave := 0.0
	var speed := 2.0
	var head_up := 0.0
	var leg_amp := 0.0
	var tuck := 0.0
	match anim:
		A.BASK:
			wave = 0.05
			speed = 0.6
		A.WALK:
			wave = 0.3
			speed = 6.0
			leg_amp = 0.6
		A.SWIM:
			wave = 0.5
			speed = 4.0
			tuck = 1.0
		A.LURK:
			wave = 0.08
			speed = 1.0
			tuck = 1.0
		A.LUNGE:
			wave = 0.7
			speed = 14.0
			head_up = 0.35
			tuck = 0.5
		A.HISS:
			wave = 0.15
			speed = 3.0
			head_up = 0.4
	head.rotation.x = lerpf(head.rotation.x, head_up, k)
	jaw.rotation.x = lerpf(jaw.rotation.x, clampf(a1, 0.0, 1.0) * 0.75, 1.0 - exp(-dt * 18.0))
	for i in segs.size():
		segs[i].rotation.y = sin(_t * speed - i * 0.8) * wave * (0.4 + i * 0.25)
	root.rotation.y = sin(_t * speed) * wave * 0.15
	for i in legs.size():
		var l: Node3D = legs[i]
		l.rotation.x = sin(_t * speed + (i % 2) * PI + (i / 2) * PI) * leg_amp
		l.rotation.z = lerpf(l.rotation.z, signf(l.position.x) * tuck * 1.0, k)
