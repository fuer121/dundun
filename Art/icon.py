"""Frame a square bust for the picker and a tighter crop for the brand icon."""
from studio import bpy, ROOT, OUT, V, NAMES

for name in NAMES:
    bpy.ops.wm.open_mainfile(filepath=str(ROOT/'Art'/f'{name}.blend'))
    scene = bpy.context.scene
    scene.frame_set(1)
    # Crop the original camera; keep the face in register with the full-body view.
    cam = scene.camera
    origin, scale = cam.location.copy(), cam.data.ortho_scale
    up = cam.rotation_euler.to_matrix() @ V((0,1,0))
    scene.cycles.samples = 20
    scene.cycles.device = 'CPU'
    # A cropped tail would appear as a detached patch beside the bust.
    tails = {'momo': ('Curl', 'Tip'), 'tabby': ('Ringtail',), 'shiba': ('Cinnamon roll', 'White tip')}
    for label in tails.get(name, ()):
        scene.objects[label].hide_render = True
    for icon in ([True,False] if name == 'momo' else [False]):
        side = 2.66 if icon else scale * .619
        cam.location = origin + up * ((scale - side)/2 - (.032 if icon else 0))
        if icon: cam.location -= cam.rotation_euler.to_matrix() @ V((.08,0,0))
        cam.data.ortho_scale = side
        scene.render.resolution_x = scene.render.resolution_y = 1024 if icon else 660
        scene.render.filepath = str(OUT/('icon.png' if icon else f'portrait-{name}.png'))
        bpy.ops.render.render(write_still=True)
