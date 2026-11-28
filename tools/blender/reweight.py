"""Recompute the body skin weights of a rigged generated character in place (hats untouched).

blender -b art/characters/manN_hats.blend -P tools/blender/reweight.py

All joint positions are read from the existing rig. Compared with rig_generated.py's first pass,
the armpit is handled properly: torso skin under the T-pose arm never follows the arm, so
lowering the arm no longer drags the side of the body into a web.
"""
import bpy

obj = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
B = rig.data.bones

def ss(a, b, x):
	t = max(0.0, min(1.0, (x - a) / (b - a)))
	return t * t * (3 - 2 * t)

H = B["head"].tail_local.z
NECK = B["head"].head_local.z
ARM_Z = B["upper_arm.L"].head_local.z
SH_X = abs(B["upper_arm.L"].head_local.x)
EL_X = abs(B["forearm.L"].head_local.x)
WR_X = abs(B["hand.L"].head_local.x)
HIPZ = B["thigh.L"].head_local.z
KNEEZ = B["shin.L"].head_local.z
CROTCH = HIPZ - 0.04 * H
TORSO = SH_X / 0.8
# arm radius: thickness of the arm halfway between shoulder and elbow
mid = (SH_X + EL_X) * 0.5
zs = [v.co.z for v in obj.data.vertices if abs(abs(v.co.x) - mid) < 0.02 and abs(v.co.z - ARM_Z) < 0.25 * H]
ARM_R = (max(zs) - min(zs)) * 0.5 if zs else 0.07 * H
ARM_C = (max(zs) + min(zs)) * 0.5 if zs else ARM_Z
print("H", H, "arm z", ARM_Z, "arm centre", ARM_C, "arm r", ARM_R, "shoulder x", SH_X)

for g in list(obj.vertex_groups):
	obj.vertex_groups.remove(g)
G = {b.name: obj.vertex_groups.new(name=b.name) for b in B if b.name != "root"}

for v in obj.data.vertices:
	p = v.co
	side = "L" if p.x > 0 else "R"
	ax = abs(p.x)
	w = {}
	t_sp = ss(0.30 * H, 0.38 * H, p.z)
	t_ch = ss(0.44 * H, 0.52 * H, p.z)
	w["hips"] = 1 - t_sp
	w["spine"] = t_sp * (1 - t_ch)
	w["chest"] = t_sp * t_ch
	# ---- arm
	dz = p.z - ARM_C
	a = ss(SH_X - 0.12, SH_X - 0.01, ax)          # torso -> shoulder (clavicle) zone
	s2 = ss(SH_X - 0.01, SH_X + 0.12, ax)         # shoulder -> upper arm
	near_body = 1.0 - ss(SH_X + ARM_R * 0.8, SH_X + ARM_R * 1.8, ax)   # 1 at the armpit, 0 further out
	if near_body > 0:
		below = ss(-ARM_R * 0.55, -ARM_R * 1.05, dz)    # torso side under the arm
		above = ss(ARM_R * 0.9, ARM_R * 1.5, dz)        # top of the shoulder
		a *= 1.0 - near_body * max(below, above * 0.6)
	if a > 0:
		e = ss(EL_X - 0.09, EL_X + 0.09, ax)
		h = ss(WR_X - 0.05, WR_X + 0.05, ax)
		for n in w:
			w[n] *= (1 - a)
		w["shoulder." + side] = a * (1 - s2)
		w["upper_arm." + side] = a * s2 * (1 - e)
		w["forearm." + side] = a * e * (1 - h)
		w["hand." + side] = a * h
	# ---- legs
	l = 1 - ss(CROTCH - 0.01 * H, HIPZ + 0.01 * H, p.z)
	if l > 0 and ax > 0.005:
		kn = 1 - ss(KNEEZ - 0.03 * H, KNEEZ + 0.03 * H, p.z)
		ft = 1 - ss(0.04 * H, 0.08 * H, p.z)
		for n in list(w):
			w[n] *= (1 - l)
		w["thigh." + side] = w.get("thigh." + side, 0) + l * (1 - kn)
		w["shin." + side] = l * kn * (1 - ft)
		w["foot." + side] = l * kn * ft
	# ---- head
	hd = ss(NECK - 0.03 * H, NECK + 0.03 * H, p.z)
	if hd > 0:
		for n in list(w):
			w[n] *= (1 - hd)
		w["head"] = hd
	tot = sum(w.values()) or 1.0
	for n, x in w.items():
		if x > 1e-4:
			G[n].add([v.index], x / tot, "REPLACE")

bpy.ops.wm.save_mainfile()
print("REWEIGHTED", bpy.data.filepath)
