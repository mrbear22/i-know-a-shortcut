"""Render the built-in TV channels into content/packs/core/channels/ with Godot's Movie Maker.

python tools/video/render_channels.py

Each channel is a camera flight over a level (tools/video/render_channel.tscn). A temporary
override.cfg shrinks the window and the Theora quality so each loop stays small; it is
removed afterwards. Godot runs with a throwaway APPDATA so no user settings are touched.
"""
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GODOT = ROOT / "tools/godot/Godot_v4.7.2-stable_win64_console.exe"
FPS = 20
FRAMES = 320
CHANNELS = (
    ("jungle", "res://src/route/jungle_shortcut.tscn", "КАНАЛ «ДЖУНГЛІ»"),
    ("desert", "res://src/route/desert_shortcut.tscn", "КАНАЛ «ПУСТЕЛЯ»"),
    ("winter", "res://src/route/winter_shortcut.tscn", "КАНАЛ «ЗИМА»"),
)
OVERRIDE = """[display]
window/size/viewport_width=640
window/size/viewport_height=360
window/size/window_width_override=640
window/size/window_height_override=360

[editor]
movie_writer/video_quality=0.35
movie_writer/ogv/keyframe_interval=96
"""


def main():
    override = ROOT / "override.cfg"
    override.write_text(OVERRIDE, encoding="ascii")
    appdata = tempfile.mkdtemp(prefix="channel_render_")
    env = dict(os.environ, APPDATA=appdata)
    out = ROOT / "content/packs/core/channels"
    out.mkdir(parents=True, exist_ok=True)
    try:
        for channel_id, scene, logo in CHANNELS:
            subprocess.run([str(GODOT), "--path", str(ROOT), "--write-movie", str(out / f"{channel_id}.ogv"),
                            "--fixed-fps", str(FPS), "--quit-after", str(FRAMES),
                            "res://tools/video/render_channel.tscn", "--", scene, logo], check=True, env=env)
    finally:
        override.unlink()
        shutil.rmtree(appdata, ignore_errors=True)


if __name__ == "__main__":
    main()
