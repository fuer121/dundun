"""Render reduced motion proofs directly from the editable timelines."""

import sys
from pathlib import Path

import bpy

root = Path(__file__).resolve().parent
for code in sys.argv[1:]:
    bpy.ops.wm.open_mainfile(filepath=str(root / (code + ".blend")))
    s = bpy.context.scene
    s.render.resolution_x = 240
    s.render.resolution_y = 320
    s.cycles.samples = 4
    s.render.use_persistent_data = True
    for f in range(1, 73, 2):
        s.frame_set(f)
        s.render.filepath = str(Path(".build/lab", code, f"{f:02d}.png").resolve())
        bpy.ops.render.render(write_still=True)
