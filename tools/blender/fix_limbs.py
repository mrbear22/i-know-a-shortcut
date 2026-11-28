"""Put knees, ankles, elbows and wrists where the mesh really bends, and re-blend only the leg
and elbow/wrist weights. Geometry, hats, shoulders and armpits are not touched.
blender -b art/characters/manN_hats.blend -P tools/blender/fix_limbs.py"""
import bpy
from mathutils import Vector

obj = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
vs = [v.co.copy() for v in obj.data.vertices]


def ss(a, b, x):
	t = max(0.0, min(1.0, (x - a) / (b - a)))
	return t * t * (3 - 2 * t)


crotch = max(k * 0.005 for k in range(5, 120) if not obj.ray_cast(Vector((0, -3, k * 0.005)), Vector((0, 1, 0)))[0])
HIP, ANK = crotch + 0.07, 0.085
KNEE = (HIP + ANK) * 0.5
sl = [p for p in vs if abs(p.z - 0.16) < 0.015 and p.x > 0.02]
LX = (min(p.x for p in sl) + max(p.x for p in sl)) * 0.5
LY = (min(p.y for p in sl) + max(p.y for p in sl)) * 0.5


def arm_c(x):
	q = [p for p in vs if abs(abs(p.x) - x) < 0.02 and p.z > 0.45]
	return (min(p.y for p in q) + max(p.y for p in q)) * 0.5, (min(p.z for p in q) + max(p.z for p in q)) * 0.5


b = rig.data.bones
SH, EL, WR = (abs(b[n].head_local.x) for n in ("upper_arm.L", "forearm.L", "hand.L"))
TIP = abs(b["hand.L"].tail_local.x)
ay = {x: arm_c(x) for x in (EL, WR)}
sy = arm_c(SH + 0.12)[0]
shz = b["upper_arm.L"].head_local.z
bpy.context.view_layer.objects.active = rig
rig.hide_set(False)
bpy.ops.object.mode_set(mode="EDIT")
e = rig.data.edit_bones
for s, k in (("L", 1), ("R", -1)):
	th, sn, ft = e["thigh." + s], e["shin." + s], e["foot." + s]
	th.head = (k * LX, LY, HIP)
	th.tail = (k * LX, LY - 0.005, KNEE)
	sn.head = th.tail
	sn.tail = (k * LX, LY, ANK)
	ft.head = sn.tail
	ft.tail = (k * LX, LY - 0.14, 0.03)
	up, fo, ha = e["upper_arm." + s], e["forearm." + s], e["hand." + s]
	e["shoulder." + s].tail = (k * SH, sy, shz)
	up.head = (k * SH, sy, shz)
	up.tail = (k * EL, *ay[EL])
	fo.head = up.tail
	fo.tail = (k * WR, *ay[WR])
	ha.head = fo.tail
	ha.tail = (k * TIP, *ay[WR])
bpy.ops.object.mode_set(mode="OBJECT")

names = {g.index: g.name for g in obj.vertex_groups}
for bn in rig.data.bones:
	if bn.name not in obj.vertex_groups and bn.name != "root":
		obj.vertex_groups.new(name=bn.name)
G = {g.name: g for g in obj.vertex_groups}
for v in obj.data.vertices:
	p, ax, s = v.co, abs(v.co.x), "L" if v.co.x > 0 else "R"
	old = {names[g.group]: g.weight for g in v.groups}
	w = dict(old)
	arm = sum(old.get(n + s, 0.0) for n in ("upper_arm.", "forearm.", "hand."))
	if arm > 0:
		el, wr = ss(EL - 0.09, EL + 0.09, ax), ss(WR - 0.05, WR + 0.05, ax)
		w["upper_arm." + s] = arm * (1 - el)
		w["forearm." + s] = arm * el * (1 - wr)
		w["hand." + s] = arm * el * wr
	if p.z < crotch + 0.09 and arm < 0.01:
		mid = ss(0.0, 0.05, ax)   # left/right blend across the crotch
		l = (1 - ss(crotch - 0.03, crotch + 0.09, p.z)) * (mid if p.z > crotch - 0.03 else 1.0)
		kn = 1 - ss(KNEE - 0.06, KNEE + 0.06, p.z)
		# everything low, plus the toes sticking out in front of the shin, belongs to the foot
		toes = ss(0.10, 0.14, LY - p.y) * (1 - ss(0.16, 0.19, p.z))
		f = max(1 - ss(0.07, 0.14, p.z), toes)
		kn = max(kn, f)
		w = {"hips": 1 - l, "thigh." + s: l * (1 - kn), "shin." + s: l * kn * (1 - f), "foot." + s: l * kn * f}
	tot = sum(w.values()) or 1.0
	for n in set(old) | set(w):
		x = w.get(n, 0.0) / tot
		if x > 1e-4:
			G[n].add([v.index], x, "REPLACE")
		elif n in old:
			G[n].remove([v.index])
print("LIMBS crotch %.3f hip %.3f knee %.3f ankle %.3f leg x %.3f y %.3f arm y %.3f" % (crotch, HIP, KNEE, ANK, LX, LY, sy))
bpy.ops.wm.save_mainfile()
