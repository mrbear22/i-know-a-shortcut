"""Cut the recorded sources in assets/sounds/{guns,objects} into short gameplay clips.

Run from the repository root:  python tools/audio/cut_sounds.py
Requires ffmpeg on PATH. Clips are written to assets/sounds/gameplay/ as mono 16-bit WAV peaking at -1 dBFS.
Playback volume is set by the sound definitions in the pack manifest.
Edit CUTS to change a range; ranges are seconds in the source file.
"""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOUNDS = ROOT / "assets" / "sounds"
OUTPUT = SOUNDS / "gameplay"

# output stem: (source relative to assets/sounds, start, end)
CUTS = {
	"gunshot": ("guns/single-pistol-gunshot.mp3", 0.0, 1.2),
	"shotgun": ("guns/shotgun-blast.mp3", 0.30, 1.95),
	"rifle": ("guns/sniper-rifle-cocking-and-shot.mp3", 2.00, 3.80),
	"rifle_bolt": ("guns/sniper-rifle-cocking-and-shot.mp3", 0.38, 1.70),
	"revolver_cock": ("guns/cocking-a-revolver.mp3", 0.63, 1.10),
	"shotgun_pump": ("guns/pumping-shotgun.mp3", 0.0, 0.58),
	"swing": ("objects/axe_swing.mp3", 0.0, 0.52),
	"chop": ("objects/hitting-stalactites-with-axe.mp3", 0.0, 0.85),
	"body_fall": ("objects/body-fall.mp3", 0.0, 0.40),
	"cpr": ("objects/cpr-comression-sound.mp3", 0.0, 0.40),
	"face_slap_1": ("objects/face-slap.mp3", 0.56, 0.95),
	"face_slap_2": ("objects/face-slap.mp3", 2.14, 2.53),
	"face_slap_3": ("objects/face-slap.mp3", 3.68, 4.05),
	"face_slap_4": ("objects/face-slap.mp3", 5.45, 5.84),
	"face_slap_5": ("objects/face-slap.mp3", 7.10, 7.45),
	"grab_1": ("objects/grab-clothes.mp3", 0.12, 0.58),
	"grab_2": ("objects/grab-clothes.mp3", 0.78, 1.50),
	"heavy_fall": ("objects/heavy-object-falling.mp3", 0.0, 2.90),
	"thud_1": ("objects/impact-thud.mp3", 0.0, 0.52),
	"thud_2": ("objects/thud-impact-sound.mp3", 0.0, 0.36),
	"flesh_hit_1": ("objects/three-flesh-impacts(object hits a flesh).mp3", 0.96, 1.30),
	"flesh_hit_2": ("objects/three-flesh-impacts(object hits a flesh).mp3", 2.62, 2.95),
	"flesh_hit_3": ("objects/three-flesh-impacts(object hits a flesh).mp3", 4.18, 4.60),
	"zoom_1": ("objects/camera-spyglass-zoom-sound.mp3", 0.19, 0.45),
	"zoom_2": ("objects/camera-spyglass-zoom-sound.mp3", 0.66, 0.84),
	"zoom_3": ("objects/camera-spyglass-zoom-sound.mp3", 1.19, 1.45),
	"zoom_4": ("objects/camera-spyglass-zoom-sound.mp3", 1.71, 1.92),
	"place_1": ("objects/place-item.mp3", 0.03, 0.30),
	"place_2": ("objects/put_item.mp3", 0.12, 0.45),
	"plank_place_1": ("objects/wooden-planks.mp3", 0.10, 0.45),
	"plank_place_2": ("objects/wooden-planks.mp3", 0.54, 0.85),
	"plank_place_3": ("objects/wooden-planks.mp3", 0.94, 1.30),
	"plank_place_4": ("objects/wooden-planks.mp3", 1.40, 1.75),
	"plank_place_5": ("objects/wooden-planks.mp3", 1.82, 2.20),
}

PEAK_DB = -1.0

def _peak(source: str, start: float, length: float) -> float:
	command = ["ffmpeg", "-hide_banner", "-nostats", "-ss", f"{start:.3f}", "-t", f"{length:.3f}",
		"-i", str(SOUNDS / source), "-ac", "1", "-af", "volumedetect", "-f", "null", "-"]
	log = subprocess.run(command, check=True, capture_output=True, text=True).stderr
	match = re.search(r"max_volume: (-?[0-9.]+) dB", log)
	if not match:
		raise RuntimeError("could not measure the peak level")
	return float(match.group(1))

def cut(stem: str, source: str, start: float, end: float) -> None:
	length = end - start
	fade = min(0.06, length * 0.25)
	gain = PEAK_DB - _peak(source, start, length)
	filters = f"volume={gain:.2f}dB,afade=t=in:d=0.004,afade=t=out:st={length - fade:.3f}:d={fade:.3f}"
	command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", f"{start:.3f}", "-t", f"{length:.3f}",
		"-i", str(SOUNDS / source), "-ac", "1", "-af", filters, "-c:a", "pcm_s16le", str(OUTPUT / f"{stem}.wav")]
	subprocess.run(command, check=True)

def main() -> int:
	OUTPUT.mkdir(exist_ok=True)
	failed = []
	for stem, (source, start, end) in CUTS.items():
		if not (SOUNDS / source).is_file():
			failed.append(f"{stem}: missing source {source}")
			continue
		try:
			cut(stem, source, start, end)
		except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
			failed.append(f"{stem}: {error}")
	for line in failed:
		print(line, file=sys.stderr)
	return 1 if failed else 0

if __name__ == "__main__":
	sys.exit(main())
