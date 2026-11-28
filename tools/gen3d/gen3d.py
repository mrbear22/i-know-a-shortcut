"""Submit an image to the local ComfyUI using pixal-studio's Pixal3D graph and wait for the GLB.

python tools/gen3d/gen3d.py IMAGE [--preset detail|preview] [--seed 42] [--job name]
Prints the produced GLB paths (relative to ComfyUI output).
"""
import json, os, sys, time, uuid, urllib.request, shutil, argparse
from pathlib import Path

PIXAL = Path(os.environ.get("PIXAL_STUDIO", Path.home() / "Desktop/pixal-studio"))
sys.path.insert(0, str(PIXAL))
from pixal_pipeline.graph import build_graph, STAGES  # noqa: E402

COMFY = "http://127.0.0.1:8188"
COMFY_ROOT = Path(os.environ.get("COMFY_ROOT", r"D:/ComfyUI/ComfyUI_windows_portable/ComfyUI"))

ap = argparse.ArgumentParser()
ap.add_argument("image")
ap.add_argument("--preset", default="detail")
ap.add_argument("--seed", type=int, default=42)
ap.add_argument("--job", default="explorer")
ap.add_argument("--res", type=int, default=0, help="override sparse-structure resolution (lower = less VRAM)")
a = ap.parse_args()

src = Path(a.image)
dst = COMFY_ROOT / "input" / src.name
dst.parent.mkdir(parents=True, exist_ok=True)
shutil.copyfile(src, dst)
graph = build_graph(src.name, a.preset, a.seed, a.job)
if a.res:
	graph["34"]["inputs"]["target_resolution"] = a.res
	if "52" in graph:
		graph["52"]["inputs"]["target_face_count"] = 200000
cid = str(uuid.uuid4())
req = urllib.request.Request(COMFY + "/prompt", data=json.dumps({"prompt": graph, "client_id": cid}).encode(), headers={"Content-Type": "application/json"})
pid = json.loads(urllib.request.urlopen(req).read())["prompt_id"]
print("queued", pid, flush=True)
t0 = time.time()
while True:
    time.sleep(5)
    h = json.loads(urllib.request.urlopen(COMFY + "/history/" + pid).read())
    if pid in h:
        st = h[pid].get("status", {})
        if st.get("status_str") == "error" or not st.get("completed", True):
            print("ERROR", json.dumps(st)[:3000])
            sys.exit(1)
        outs = h[pid]["outputs"]
        print("done in %.0fs" % (time.time() - t0))
        print(json.dumps(outs)[:3000])
        break
    print("... %.0fs" % (time.time() - t0), flush=True)
