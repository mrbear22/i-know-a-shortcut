"""Build the editable phone and export the same asset for Godot."""

from math import pi
from pathlib import Path

import bpy
from mathutils import Matrix


ROOT = Path(__file__).resolve().parents[2]


def material(name, color, roughness):
	mat = bpy.data.materials.new(name)
	mat.diffuse_color = (*color, 1.0)
	mat.use_nodes = True
	shader = mat.node_tree.nodes.get("Principled BSDF")
	shader.inputs["Base Color"].default_value = mat.diffuse_color
	shader.inputs["Roughness"].default_value = roughness
	return mat


def slab(name, at, size, bevel, mat):
	bpy.ops.mesh.primitive_cube_add(size=1.0, location=at)
	obj = bpy.context.object
	obj.name = name
	obj.dimensions = size
	bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
	edge = obj.modifiers.new("Rounded edges", "BEVEL")
	edge.width = bevel
	edge.segments = 3
	obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
	obj.data.materials.append(mat)
	return obj


def lens(name, at, radius, depth, mat):
	bpy.ops.mesh.primitive_cylinder_add(
		vertices=24, radius=radius, depth=depth, location=at, rotation=(pi * 0.5, 0.0, 0.0)
	)
	obj = bpy.context.object
	obj.name = name
	obj.data.materials.append(mat)


bpy.ops.wm.read_factory_settings(use_empty=True)
case = material("Olive polymer case", (0.20, 0.27, 0.15), 0.55)
frame = material("Graphite bezel", (0.037, 0.048, 0.051), 0.42)
screen = material("Dark blue screen", (0.060, 0.113, 0.153), 0.23)
glass = material("Camera glass", (0.026, 0.080, 0.115), 0.15)
flash = material("Flash diffuser", (0.84, 0.80, 0.60), 0.32)

# Landscape orientation. +Y in Blender becomes the forward face (-Z) in Godot.
slab("Case", (0, 0, 0), (0.248, 0.027, 0.124), 0.011, case)
slab("Screen bezel", (0, -0.014, 0), (0.236, 0.004, 0.115), 0.002, frame)
slab("Display", (-0.003, -0.0168, 0), (0.217, 0.002, 0.103), 0.001, screen)
slab("Camera module", (-0.087, 0.016, 0.028), (0.055, 0.008, 0.049), 0.004, frame)
for z in (0.018, 0.039):
	lens("Lens ring", (-0.096, 0.021, z), 0.010, 0.005, frame)
	lens("Lens glass", (-0.096, 0.024, z), 0.0072, 0.002, glass)
lens("Flash", (-0.076, 0.020, 0.034), 0.0041, 0.002, flash)
slab("Volume rocker", (0.065, 0, 0.062), (0.032, 0.009, 0.004), 0.001, frame)
slab("Power button", (-0.033, 0, 0.062), (0.015, 0.009, 0.004), 0.001, frame)

# Filmed upright in the right hand: the item definition turns the phone so the lenses (-X)
# face up. The palm cups the back of the lower half, the fingers reach across the back to the
# far edge and the thumb lies along the near edge, clear of the lenses and the screen.
# Axes of the socket: X across the palm, Z the finger direction, -Y out of the palm toward the
# case, which glTF turns into Godot's palm normal (+Z) and finger direction (-Y).
grip = bpy.data.objects.new("GripRight", None)
bpy.context.collection.objects.link(grip)
grip.location = (0.053, 0.0135, 0.0225)
grip.matrix_world = Matrix.Translation(grip.location) @ Matrix((
	(-0.857, 0.0, 0.515),
	(0.0, -1.0, 0.0),
	(0.515, 0.0, 0.857),
)).to_4x4()

bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "art/items/phone.blend"))
bpy.ops.export_scene.gltf(filepath=str(ROOT / "assets/items/phone.glb"), export_format="GLB")
