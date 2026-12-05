"""Bake quiet, tileable color washes for the house's authored materials."""
from functools import lru_cache
from pathlib import Path

import bpy
import numpy as np

CONTRAST = {
    "route paint": 0.32,
    "wood": 0.37,
    "woven": 0.29,
    "leather": 0.34,
    "brick": 0.34,
    "plaster": 0.22,
}


@lru_cache(maxsize=1)
def brush_mask():
    path = Path(__file__).resolve().parents[2] / "assets/route/ground_brush_masks.png"
    image = bpy.data.images.load(str(path), check_existing=True)
    image.colorspace_settings.name = "Non-Color"
    image.alpha_mode = "CHANNEL_PACKED"
    width, height = image.size
    pixels = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    return pixels.reshape(height, width, 4)


@lru_cache(maxsize=8)
def surface_pattern(kind):
    size = 256
    rng = np.random.default_rng(sum(map(ord, kind)))
    y, x = np.mgrid[:size, :size] / size

    def noise(columns, rows):
        grid = rng.random((rows, columns))
        u, v = x * columns, y * rows
        i, j = u.astype(int), v.astype(int)
        a, b = u - i, v - j
        a, b = a * a * (3 - 2 * a), b * b * (3 - 2 * b)
        first = grid[j, i] * (1 - a) + grid[j, (i + 1) % columns] * a
        second = grid[(j + 1) % rows, i] * (1 - a) + grid[(j + 1) % rows, (i + 1) % columns] * a
        return first * (1 - b) + second * b

    pixels = brush_mask()
    height, width = pixels.shape[:2]
    u, v = (x * width).astype(int), (y * height).astype(int)
    broad = pixels[v, u, 0]
    broken = pixels[(v + height // 3) % height, (u + width // 5) % width, 1]

    if kind == "route paint":
        paint = 0.68 * np.clip((broad - 0.11) / 0.56, 0, 1) + 0.32 * broken
    elif kind == "wood":
        across = ((x * 2 + 0.11 * np.sin(y * 2 * np.pi)) % 1 * width).astype(int)
        paint = 0.60 * pixels[v, across, 3] + 0.40 * noise(4, 2)
    elif kind in ("woven", "leather"):
        paint = 0.57 * broken + 0.43 * noise(3, 4)
    else:
        paint = 0.66 * broad + 0.34 * noise(3, 3)
    for axis in (0, 1):
        paint = (2 * paint + np.roll(paint, 2, axis) + np.roll(paint, -2, axis)) / 4
    return paint - paint.mean()


def embedded_image(name, pixels):
    image = bpy.data.images.new(name, width=pixels.shape[1], height=pixels.shape[0], alpha=False)
    image.colorspace_settings.name = "sRGB"
    rgba = np.ones((*pixels.shape[:2], 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(pixels, 0, 1)
    image.pixels.foreach_set(rgba.ravel())
    image.update()
    image.pack()
    return image


def textured(material, kind, tile_size):
    material["lodge_surface"] = kind
    material["lodge_uv_meters"] = tile_size
    material["lodge_uv_grain"] = kind == "wood"
    tree = material.node_tree
    shader = next(node for node in tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = max(
        shader.inputs["Roughness"].default_value, 0.79 if kind == "wood" else 0.90)
    shader.inputs["Specular IOR Level"].default_value = 0.30 if kind == "wood" else 0.21
    base = np.array(tuple(shader.inputs["Base Color"].default_value)[:3])
    variation = surface_pattern(kind)
    pigment = np.array((1.10, 0.98, 0.84))
    rgb = np.maximum(base[None, None, :] * (1 + CONTRAST[kind] * variation[:, :, None] * pigment), 0)
    srgb = np.where(rgb <= 0.0031308, 12.92 * rgb, 1.055 * rgb ** (1 / 2.4) - 0.055)
    albedo = tree.nodes.new("ShaderNodeTexImage")
    albedo.label = "Baked surface color"
    albedo.image = embedded_image(material.name + " color", srgb)
    tree.links.new(albedo.outputs["Color"], shader.inputs["Base Color"])
    return material
