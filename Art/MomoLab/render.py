import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector as V

root = Path(__file__).resolve().parent
code, size, spp, *views = sys.argv[1:]
size = int(size)
old = code == "Old"
out = Path(os.getenv("OUT", "docs/MomoLab")) / code
out.mkdir(parents=True, exist_ok=True)
if old or os.getenv("LOAD"):
    bpy.ops.wm.open_mainfile(
        filepath=str(root.parent / "momo.blend" if old else root / (code + ".blend"))
    )
else:
    from sculpt import build

    build(code)
s = bpy.context.scene
c = s.camera
r = s.render
p = bpy.context.preferences.addons["cycles"].preferences
if os.getenv("GPU"):
    p.compute_device_type = "METAL"
    p.refresh_devices()
    for d in p.devices:
        d.use = d.type == "METAL"
    s.cycles.device = "GPU"
s.cycles.samples = int(spp)
r.use_persistent_data = True
for view in views:
    face = view.startswith("face")
    angle = {
        "front": 0,
        "turn": 45,
        "side": 90,
        "face": 9,
        "clay": 25,
        "low": 25,
        "hero": 25,
        "release": 25,
        "profile": 90,
    }.get(view, 25)
    s.frame_set(
        (17 if old else 32)
        if view in ("low", "profile", "faceLow")
        else (20 if old else 60)
        if view == "release"
        else 1
    )
    a = math.radians(angle)
    target = V((0, -0.16, 3.63) if face else (0, 0, 2.32))
    c.location = target + V(
        (16 * math.sin(a), -16 * math.cos(a), 0.5 if face else 1.55)
    )
    c.rotation_euler = (target - c.location).to_track_quat("-Z", "Y").to_euler()
    c.data.ortho_scale = 2.78 if face else 5.04
    h = size if view in ("face", "hero") else min(1024, size)
    s.cycles.samples = int(spp) if h == size else 12
    r.resolution_x = h if face else h * 3 // 4
    r.resolution_y = h
    r.resolution_percentage = 100
    if view == "clay":
        m = bpy.data.materials.new("Porcelain")
        m.use_nodes = True
        m.node_tree.nodes.get("Principled BSDF").inputs[0].default_value = (
            0.48,
            0.49,
            0.52,
            1,
        )
        s.view_layers[0].material_override = m
    else:
        s.view_layers[0].material_override = None
    r.filepath = str((out / (view + ".png")).resolve())
    bpy.ops.render.render(write_still=True)
