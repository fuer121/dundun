"""Re-render the saved Blender scenes without replacing any hand edits."""
from studio import bpy, ROOT, OUT, NAMES

for name in NAMES:
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / 'Art' / f'{name}.blend'))
    scene = bpy.context.scene
    (OUT / name).mkdir(exist_ok=True, parents=True)
    for i in range(scene.frame_end):
        scene.frame_set(i + 1)
        scene.render.filepath = str(OUT / name / f'{i}.png')
        bpy.ops.render.render(write_still=True)
