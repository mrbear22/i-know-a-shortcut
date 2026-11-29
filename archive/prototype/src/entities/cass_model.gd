class_name CassModel extends Node3D
## Cartoon cassowary, ~1.7 m. Faces -Z. a1 = feather puff 0..1.

enum A { IDLE, WALK, RUN, PECK, DISPLAY, KICK, SIT, DRINK }

var body: Node3D
var fluff: Node3D
var neck: Node3D
var head: Node3D
var leg_l: Node3D
var leg_r: Node3D
var _t := 0.0
var _ph := 0.0

func _init() -> void:
	body = MK.pivot(self, Vector3(0, 1.0, 0), "Body")
	fluff = MK.pivot(body, Vector3.ZERO, "Fluff")
	MK.part(fluff, MK.sphere(0.48), Color("1b1b22"), Vector3(0, 0.05, 0.05), Vector3.ZERO, Vector3(0.9, 0.85, 1.25))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 16:
		var a := rng.randf_range(-PI, PI)
		var y := rng.randf_range(-0.2, 0.35)
		MK.part(fluff, MK.capsule(0.07, 0.4), Color("23232c").lerp(Color("0f0f14"), rng.randf()), Vector3(cos(a) * 0.38, y, sin(a) * 0.5 + 0.1), Vector3(rng.randf_range(40, 80), rad_to_deg(a), 0))
	neck = MK.pivot(body, Vector3(0, 0.3, -0.38), "Neck")
	MK.part(neck, MK.cyl(0.08, 0.13, 0.62), Color("2f7fd6"), Vector3(0, 0.3, 0), Vector3(-12, 0, 0))
	MK.part(neck, MK.sphere(0.1), Color("7a3fc0"), Vector3(0, 0.35, 0.02), Vector3.ZERO, Vector3(1.2, 1.4, 1))
	for s in [-1, 1]:
		MK.part(neck, MK.sphere(0.07), Color("d9302c"), Vector3(0.05 * s, 0.05, -0.08), Vector3.ZERO, Vector3(0.8, 1.6, 0.8))
	head = MK.pivot(neck, Vector3(0, 0.66, -0.06), "Head")
	MK.part(head, MK.sphere(0.12), Color("3a8fe0"), Vector3.ZERO, Vector3.ZERO, Vector3(0.9, 1.0, 1.15))
	MK.part(head, MK.cyl(0.02, 0.06, 0.24), Color("d9c27a"), Vector3(0, 0.0, -0.18), Vector3(-95, 0, 0))
	MK.part(head, MK.sphere(0.09), Color("b5793a"), Vector3(0, 0.15, -0.02), Vector3.ZERO, Vector3(0.55, 1.6, 1.3))
	for s in [-1, 1]:
		var e := MK.part(head, MK.sphere(0.03), Color("f2c21b"), Vector3(0.09 * s, 0.03, -0.05))
		MK.part(e, MK.sphere(0.016), Color("111111"), Vector3(0.012 * s, 0, -0.018))
	for s in [-1, 1]:
		var leg := MK.pivot(body, Vector3(0.18 * s, -0.25, 0.08))
		MK.part(leg, MK.capsule(0.11, 0.45), Color("2a2a30"), Vector3(0, -0.15, 0))
		MK.part(leg, MK.capsule(0.06, 0.5), Color("9a8a4a"), Vector3(0, -0.52, 0.04))
		for t in 3:
			MK.part(leg, MK.capsule(0.035, 0.22), Color("8a7a3a"), Vector3((t - 1) * 0.06, -0.76, -0.08), Vector3(80, (t - 1) * 25.0, 0))
		if s < 0:
			leg_l = leg
		else:
			leg_r = leg

func animate(anim: int, a0: float, a1: float, dt: float) -> void:
	_t += dt
	var k := 1.0 - exp(-dt * 10.0)
	var by := 1.0
	var bx := 0.0
	var nx := 0.0
	var hx := 0.0
	var ll := 0.0
	var lr := 0.0
	var puff := 1.0 + clampf(a1, 0.0, 1.0) * 0.45
	match anim:
		A.IDLE:
			nx = sin(_t * 0.8) * 0.1
			head.rotation.y = sin(_t * 0.5) * 0.6
		A.WALK, A.RUN:
			var run := anim == A.RUN
			_ph += dt * (7.0 if not run else 13.0)
			ll = sin(_ph) * (0.6 if not run else 1.1)
			lr = -ll
			by = 1.0 + absf(sin(_ph)) * (0.05 if not run else 0.12)
			bx = 0.0 if not run else 0.25
			nx = sin(_ph * 2.0) * 0.12 + (0.6 if run else 0.0)
		A.PECK, A.DRINK:
			nx = 1.6 + sin(_t * (9.0 if anim == A.PECK else 4.0)) * 0.15
			bx = 0.2
		A.DISPLAY:
			_ph += dt * 6.0
			ll = maxf(0.0, sin(_ph)) * 0.5
			lr = maxf(0.0, -sin(_ph)) * 0.5
			nx = -0.35
			hx = 0.3
			by = 1.05 + absf(sin(_ph)) * 0.08
		A.KICK:
			var w := fmod(_t * 3.0, 1.0)
			ll = -1.6 * sin(w * PI)
			bx = -0.25
			nx = -0.2
			by = 1.1
		A.SIT:
			by = 0.55
			nx = 0.15
			ll = -1.2
			lr = -1.2
	body.position.y = lerpf(body.position.y, by, k)
	body.rotation.x = lerpf(body.rotation.x, bx, k)
	neck.rotation.x = lerpf(neck.rotation.x, nx, k)
	head.rotation.x = lerpf(head.rotation.x, hx, k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, ll, k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, lr, k)
	fluff.scale = fluff.scale.lerp(Vector3(puff, puff, puff), k)
