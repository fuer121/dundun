"""Portrait studies. These renders stay out of the app bundles."""
import studio as a
from studio import bpy, ROOT, V
import sys

out=ROOT/'.build'/'monkey'
out.mkdir(exist_ok=True,parents=True)
for style in sys.argv[1:] or ['jade','amber','cocoa']:
    a.init('momo',512,9);a.character('momo',style)
    s=a.scene;s.frame_set(1)
    s.camera.location+=V((-.066,-.046,1.182))
    s.camera.data.ortho_scale=3.02 if style!='amber' else 3.23
    s.render.resolution_x=512
    s.render.filepath=str(out/f'{style}.png');bpy.ops.render.render(write_still=True)
