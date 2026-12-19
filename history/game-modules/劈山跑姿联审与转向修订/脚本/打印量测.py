import json
import sys
from pathlib import Path

path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(r"inputs/图集量测.json")
r = json.loads(path.read_text(encoding="utf8"))
print("heights", r["study"]["heights"])
for way in ("right", "left"):
    print("==", way, "world/px", round(r["world_per_px"][way], 5))
    print(" k anchor             sole  clr clrW   h_px  hW    contact_x      c_rel torso_rel face_h faceW  feet(low_cx,low_y)  edges")
    for k, c in enumerate(r["cells"][way]):
        edges = "".join(n[0] for n, v in c["touches_cell_edge"].items() if v)
        feet = [(f["low_cx"], f["low_y"]) for f in c["feet"]]
        face_h = c["face"]["h"] if c["face"] else None
        print(f" {k} {str(c['anchor']):18s} {c['sole_y']:4d} {c['clearance_px']:4d} {c['clearance_world']:5.2f} {c['height_px']:4d} {c['height_world']:5.1f} {str(c['contact_x']):13s} {c['contact_rel_px']:6.1f} {c['torso_rel_px']:6.1f}   {face_h}  {c.get('face_h_world')}  {feet} {edges}")
        print(f"     interior_lt128={c['interior_alpha_lt128']} / {c['interior_px']}  bright_rim={c['bright_rim_px']} / rim={c['rim_px']}  face_rel_world={c.get('face_rel_world')}")
orig = r["original"]
W = 72.0 / 410.0
for clip in ("idle", "walk", "run"):
    hs = [round(m["height_px"] * W, 1) for m in orig[clip]]
    fh = [round(m["face"]["h"] * W, 2) if m["face"] else None for m in orig[clip]]
    sole_vs_bottom = [m["sole_y"] - m["bottom"] for m in orig[clip]]
    print(clip, "heightW", hs)
    print("   faceW", fh)
    print("   sole-bottom", sole_vs_bottom)
    print("   contact_rel_px(vs 256)", [round(m["contact_cx"] - 256, 1) for m in orig[clip]])
    print("   torso_rel_px(vs 256)", [round(m["torso_cx"] - 256, 1) for m in orig[clip]])
