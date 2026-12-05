"""Export the active scene in an editable Blender source.

blender -b IN.blend --python-exit-code 1 -P tools/blender/export_asset.py -- OUT.glb
"""

from pathlib import Path
import sys

import bpy


def output_path_from_cli():
    if not bpy.data.filepath:
        raise ValueError("Open a .blend source before running this exporter")
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) != 1 or Path(args[0]).suffix.lower() != ".glb":
        raise ValueError("Supply one output path ending in .glb after --")
    return Path(args[0]).resolve()


def export_glb(output, *, extras=False):
    result = bpy.ops.export_scene.gltf(
        filepath=str(output),
        export_format="GLB",
        export_extras=extras,
        export_yup=True,
        use_active_scene=True,
    )
    if "FINISHED" not in result:
        raise RuntimeError("GLB export did not finish")


if __name__ == "__main__":
    export_glb(output_path_from_cli())
