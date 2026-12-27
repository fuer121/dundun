"""DunDun / offline Blender 4.5 studio. All dimensions are in sculpture space."""
import sys
import importlib
from pathlib import Path
from math import pi, sin, cos, sqrt, radians as rad
import bpy
from mathutils import Vector, Matrix

sys.modules.setdefault('studio', sys.modules[__name__])
sys.path.insert(0, str(Path(__file__).resolve().parent))
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / '.build' / 'poses'
COUNT = 17
V = Vector
ANIMALS = {
    'capy': ('267E78','155752','B47B51'),
    'shiba': ('4358A1','293875','D98642'),
    'duck': ('13779C','095372','F2E6C9'),
    'panda': ('8978BC','55498F','302F3A'),
    'tabby': ('E9A339','BA6423','8294AC'),
}
NAMES = ('momo', 'bunny', *ANIMALS, 'kai', 'sunny')

def linear(h):
    v = [int(h[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(c/12.92 if c<.04045 else ((c+.055)/1.055)**2.4 for c in v)+(1,)


def matte(name, color, rough=.66, grain=0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = linear(color)
    m.use_nodes = True
    tree = m.node_tree
    shader = tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = m.diffuse_color
    shader.inputs['Roughness'].default_value = rough
    shader.inputs['Specular IOR Level'].default_value = .36
    textile = name in ('French terry','Rib knit','Ink jersey','Wool','Merino','Band')
    if textile:
        shader.inputs['Sheen Weight'].default_value = .18
        shader.inputs['Sheen Roughness'].default_value = .64
    elif rough <= .42:
        shader.inputs['Coat Weight'].default_value = .24
        shader.inputs['Coat Roughness'].default_value = .19
    # Generated coordinates stick to the mesh as it moves. Vary both pigment
    # and surface relief so the grain survives denoising at portrait scale.
    if grain or rough >= .55:
        noise = tree.nodes.new('ShaderNodeTexNoise'); noise.location = (-800, -80)
        noise.inputs['Scale'].default_value = (grain or 84) * (.76 if textile else .67)
        noise.inputs['Detail'].default_value = 2.5
        ramp = tree.nodes.new('ShaderNodeValToRGB'); ramp.location = (-485, 220)
        ramp.label = 'Yarn dye' if textile else 'Mineral pigment'
        spread = .18 if textile else .066
        for i, stop in enumerate(ramp.color_ramp.elements):
            stop.position = .23 + .54*i
            stop.color = tuple(c * (1 + (2*i-1)*spread) for c in m.diffuse_color[:3]) + (1,)
        tree.links.new(noise.outputs['Fac'], ramp.inputs['Fac'])
        tree.links.new(ramp.outputs['Color'], shader.inputs['Base Color'])
        bump = tree.nodes.new('ShaderNodeBump'); bump.location = (-410, -130)
        bump.inputs['Distance'].default_value = .014 if textile else .009
        bump.inputs['Strength'].default_value = .35 if textile else .18
        tree.links.new(noise.outputs['Fac'], bump.inputs['Height'])
        tree.links.new(bump.outputs['Normal'], shader.inputs['Normal'])
    return m


def attach(o, name, parent, pos, mat=None, rot=(0,0,0)):
    o.name = name
    o.parent = parent
    o.location = pos
    o.rotation_euler = tuple(map(rad, rot))
    if mat:
        o.data.materials.append(mat)
    return o


def node(name, parent=None, pos=(0,0,0), rot=(0,0,0)):
    o = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(o)
    o.empty_display_type = 'PLAIN_AXES'; o.empty_display_size = .1
    return attach(o, name, parent, pos, rot=rot)


def egg(name, parent, pos, size, mat, rot=(0,0,0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=36, ring_count=24)
    o = attach(bpy.context.object,name,parent,pos,mat,rot)
    o.scale = size
    for p in o.data.polygons: p.use_smooth=True
    return o


def cord(name, parent, pts, radius, mat, cyclic=False):
    c = bpy.data.curves.new(name, 'CURVE'); c.dimensions='3D'
    c.bevel_depth=radius; c.bevel_resolution=3; c.resolution_u=8; c.use_fill_caps=True
    spline=c.splines.new('BEZIER'); spline.bezier_points.add(len(pts)-1)
    for p,xyz in zip(spline.bezier_points,pts):
        p.co=xyz[:3]; p.handle_left_type='AUTO'; p.handle_right_type='AUTO'
        if len(xyz)==4: p.radius=xyz[3]
    spline.use_cyclic_u=cyclic
    o=bpy.data.objects.new(name,c); bpy.context.collection.objects.link(o)
    return attach(o,name,parent,(0,0,0),mat)


def mesh(name,parent,verts,n,mat,sub=2):
    # join adjacent elliptical rings, including the two end caps
    faces=[tuple(reversed(range(n)))]
    for a in range(0,len(verts)-n,n):
        for j in range(n):
            u=a+j; v=a+(j+1)%n
            faces.append((u,v,v+n,u+n))
    faces.append(tuple(range(len(verts)-n,len(verts))))
    data=bpy.data.meshes.new(name); data.from_pydata(verts,[],faces); data.update()
    for p in data.polygons: p.use_smooth=True
    o=bpy.data.objects.new(name,data); bpy.context.collection.objects.link(o)
    if sub:
        mod=o.modifiers.new('Soft silhouette','SUBSURF'); mod.levels=sub; mod.render_levels=sub
    return attach(o,name,parent,(0,0,0),mat)


def loft(name,parent,rings,mat,n=36,sub=2):
    # Each row specifies z, x radius, y radius, optionally shifted x/y centres.
    verts=[]
    for row in rings:
        z,rx,ry,x,y=(*row,0,0)[:5]
        for j in range(n):
            a=2*pi*j/n
            verts.append((x+rx*cos(a),y+ry*sin(a),z))
    return mesh(name,parent,verts,n,mat,sub)


def band(name, parent, pos, radius, depth, mat, rot=(0,0,0), bevel=.025):
    bpy.ops.mesh.primitive_cylinder_add(vertices=48,radius=radius,depth=depth)
    o=attach(bpy.context.object,name,parent,pos,mat,rot)
    mod=o.modifiers.new('Round edge','BEVEL'); mod.width=bevel; mod.segments=4; mod.harden_normals=True
    for p in o.data.polygons: p.use_smooth=True
    o.modifiers.new('Weighted normals','WEIGHTED_NORMAL')
    return o


def init(name, height, samples):
    global scene, camera, ink, rubber, cream, snow, mint, glass, pants, metal, lining
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene; scene.name='DunDun • '+name
    scene.render.engine='CYCLES'; scene.cycles.samples=samples
    prefs=bpy.context.preferences.addons['cycles'].preferences
    if sys.platform=='darwin' and '--metal' in sys.argv:
        prefs.compute_device_type='METAL'; prefs.refresh_devices()
        for device in prefs.devices: device.use=(device.type=='METAL')
        if any(d.use for d in prefs.devices): scene.cycles.device='GPU'
    scene.cycles.use_denoising=True; scene.cycles.max_bounces=3
    scene.cycles.diffuse_bounces=2; scene.cycles.glossy_bounces=1
    scene.cycles.use_animated_seed=False
    scene.render.film_transparent=True; scene.render.use_persistent_data=True
    scene.render.resolution_x=height*3//4; scene.render.resolution_y=height
    scene.render.resolution_percentage=100; scene.render.image_settings.color_mode='RGBA'
    scene.render.image_settings.file_format='PNG'; scene.render.fps=32
    scene.view_settings.view_transform='Khronos PBR Neutral'; scene.view_settings.exposure=-.51
    scene.frame_start=1; scene.frame_end=COUNT
    scene.world=bpy.data.worlds.new('Cool bounce'); scene.world.use_nodes=True
    bg=scene.world.node_tree.nodes['Background']; bg.inputs[0].default_value=(.76,.85,1,1); bg.inputs[1].default_value=.33
    focus=V((0,0,2.59 if name=='bunny' else 2.32))
    bpy.ops.object.camera_add(location=focus+V((8.4,-13,1.88)))
    camera=bpy.context.object; camera.rotation_euler=(focus-camera.location).to_track_quat('-Z','Y').to_euler()
    camera.data.type='ORTHO'; camera.data.ortho_scale=5.57 if name=='bunny' else 5.04
    scene.camera=camera
    for label,power,size,pos,col in [('Softbox',820,4.3,(-2,-4.8,8.6),(1,.91,.8)),('Sky',230,5.2,(5.4,-4.1,4),(.75,.89,1)),('Rim',990,2.8,(2.6,3.5,7.4),(.79,.9,1)),('Bounce',65,3.6,(0,-3,.48),(1,.71,.54))]:
        bpy.ops.object.light_add(type='AREA',location=pos)
        l=bpy.context.object; l.name=label; l.data.energy=power; l.data.color=col; l.data.size=size; l.data.shape='DISK'
        l.rotation_euler=(focus-l.location).to_track_quat('-Z','Y').to_euler()
    ink=matte('Midnight','172D41',.48); rubber=matte('Soft graphite','18212A')
    cream=matte('Vanilla slip','F0E2C9',.63,100); snow=matte('Porcelain','FBF7EE')
    mint=matte('Pistachio','A5F8CE'); glass=matte('Obsidian','241A1D',.2)
    pants=matte('Ink jersey','253859',.72,85); metal=matte('Slate','415A70',.39)
    lining=matte('Sea glass','54D9BF',.53)


def rabbit(head):
    peach=matte('Inside ear','EDAA98',.74,90)
    taupe=matte('Cocoa','664439'); rose=matte('Terracotta','B96353')
    loft('Cheeks',head,[(-.774,.24,.24,0,-.08),(-.72,.565,.526,0,-.066),(-.56,.82,.742,0,-.044),(-.295,.991,.854,0,-.02),(.08,.961,.868),(.42,.827,.788),(.697,.621,.604),(.842,.33,.328),(.881,.065,.062)],cream)
    ears=[]
    for s in [-1,1]:
        pivot=node('Ear',head,(s*.37,.06,.56)); ears.append(pivot)
        tip=.89 if s==1 else 1
        def ear(r):
            return [(z*tip,w,d,x*s,y) for z,w,d,x,y in r]
        loft('Bent ear',pivot,ear([(-.18,.113,.1,0,0),(.09,.181,.156,0,0),(.48,.219,.16,.016,0),(.91,.223,.157,.055,.031),(1.14,.164,.12,.109,.05),(1.26,.085,.075,.182,.045),(1.28,.016,.016,.212,.04)]),cream)
        loft('Inset',pivot,ear([(.17,.039,.02,0,-.149),(.36,.11,.048,.01,-.134),(.76,.128,.049,.045,-.122),(1.016,.096,.04,.085,-.091),(1.134,.032,.02,.131,-.064)]),peach)
        # The two cups share a bent spring tucked behind the ears.
        band('Cushion',head,(s*.936,.046,-.058),.392,.229,rubber,(0,90,0),.086)
        band('Headphone',head,(s*1.071,.046,-.058),.361,.179,ink,(0,90,0),.074)
        band('Dial',head,(s*1.156,.046,-.058),.268,.061,metal,(0,90,0),.026)
        band('Centre',head,(s*1.186,.046,-.058),.197,.012,ink,(0,90,0),.005)
        for j in [-1,1]:
            egg('Beat',head,(s*1.196,.046+j*.041,-.052+j*.02),(.011,.024,.067+j*.019),mint,(-15,0,0))
        # Dark lids around a smoky brown glass pupil; a single warm glint.
        egg('Eye',head,(s*.402,-.781,-.104),(.082,.06,.116),glass,(0,s*3,s*24))
        egg('Pin light',head,(s*.402-.009,-.841,-.066),(.019,.011,.022),snow)
        cord('Brow',head,[(s*.302,-.799,.143,.12),(s*.404,-.75,.177,1),(s*.502,-.689,.173,.19)],.029,taupe)
    cord('Headband',head,[(-1.04,.10,.02),(-.885,.12,.593),(-.52,.14,.895),(0,.14,.993),(.52,.14,.895),(.885,.12,.593),(1.04,.10,.02)],.095,ink)
    # A soft off-white muzzle with a small, rounded triangular nose.
    egg('Muzzle',head,(0,-.738,-.324),(.39,.211,.244),snow)
    loft('Nose',head,[(-.286,.027,.023,0,-.964),(-.253,.081,.056,0,-.969),(-.184,.111,.064,0,-.951),(-.155,.082,.05,0,-.949),(-.142,.026,.023,0,-.943)],taupe)
    cord('Philtrum',head,[(0,-.955,-.236),(0,-.952,-.342)],.015,taupe)
    for s in [-1,1]:
        cord('Smile',head,[(0,-.954,-.34),(s*.065,-.947,-.377),(s*.132,-.938,-.368),(s*.168,-.931,-.34,.16)],.016,taupe)
        for dx,dz in [(.219,-.279),(.259,-.311),(.202,-.333)]:
            egg('Speck',head,(s*dx,-.739-.212*sqrt(1-(dx/.39)**2-((dz+.324)/.244)**2),dz),(.011,.008,.01),rose)
    return ears


def shoes(root,s,accent):
    foot=node('Planted foot',root,(s*.46,0,0),(0,0,s*13))
    loft('Outsole',foot,[(.012,.22,.357,0,-.156),(.018,.297,.502,0,-.157),(.075,.311,.535,0,-.168),(.128,.315,.54,0,-.171),(.172,.286,.504,0,-.163)],snow)
    loft('Upper',foot,[(.124,.292,.517,0,-.17),(.197,.306,.524,0,-.179),(.246,.28,.497,0,-.165),(.287,.261,.398,0,-.112),(.39,.229,.25,0,0),(.388,.138,.116,0,0)],cream)
    egg('Toe panel',foot,(0,-.466,.208),(.26,.223,.073),snow)
    for i in range(3):
        y=-.424+i*.072; z=.267+i*.019
        cord('Lace',foot,[(-.139,y,z-.027),(0,y-.019,z+.012),(.139,y,z-.027)],.018,snow)
    for side in [-1,1]:
        cord('Side stripe',foot,[(side*.27,-.335,.18,.25),(side*.284,-.169,.211),(side*.251,.051,.287),(side*.2,.176,.273,.3)],.03,accent)
    egg('Heel tab',foot,(0,.247,.316),(.087,.042,.114),accent,(-21,0,0))


def jacket(spine,main,edge):
    loft('Hoodie',spine,[(-.156,.49,.343),(-.056,.67,.481),(.147,.717,.51),(.52,.635,.472),(.82,.633,.423),(1,.477,.387),(1.098,.249,.229)],main)
    loft('Ribbed hem',spine,[(-.17,.533,.41),(-.162,.631,.457),(-.098,.674,.475),(-.01,.657,.462)],edge)
    egg('Hood',spine,(0,.168,.886),(.761,.587,.354),main,(13,0,0))
    for s in [-1,1]:
        cord('Collar',spine,[(0,-.409,.835,.64),(s*.248,-.422,.88),(s*.52,-.224,1.032),(s*.51,.237,1.099)],.131,main)
        cord('Hood binding',spine,[(s*.188,-.471,.962,.45),(s*.461,-.311,1.097),(s*.536,.121,1.216)],.019,edge)
        # Recessed metal eyelets, one slightly longer drawcord and a stitched hood seam.
        band('Grommet',spine,(s*.198,-.546,.863),.049,.026,metal,(90,0,0),.01)
        band('Eyelet',spine,(s*.198,-.56,.863),.033,.013,ink,(90,0,0),.005)
        cord('Drawstring',spine,[(s*.198,-.559,.864),(s*.202,-.582,.805),(s*.196,-.562,.65),(s*.215,-.532,.493+s*.04)],.019,snow)
        cord('Hood welt',spine,[(s*.408,-.383,.865,.3),(s*.554,-.276,.884),(s*.694,-.099,.941),(s*.745,.217,.975,.28)],.015,edge)
        band('Aglet',spine,(s*.215,-.535,.46+s*.04),.026,.097,metal)
        cord('Pocket',spine,[(s*.291,-.433,.309,.48),(s*.407,-.41,.175),(s*.475,-.377,.123,.38)],.022,edge)


def segment(name,parent,profile,mat):
    return loft(name,parent,[(t,r,r) for t,r in profile],mat,n=24)


def limb(root,s,shirt,edge,skin):
    shoes(root,s,edge)
    thigh=segment('Thigh',root,[(-.22,.083),(-.138,.228),(.137,.291),(.47,.299),(.876,.231),(1.099,.187),(1.21,.05)],pants)
    calf=node('Shin',root)
    segment('Trousers',calf,[(.19,.13),(.201,.194),(.294,.193),(.56,.236),(.873,.243),(1.056,.211),(1.16,.135),(1.209,.046)],pants)
    band('Sock',calf,(0,0,.11),.181,.298,snow)
    band('Sock piping',calf,(0,0,.158),.185,.049,edge)
    cord('Outer seam',thigh,[(s*.259,0,.26,.2),(s*.284,-.01,.42),(s*.255,-.025,.713),(s*.214,-.032,.928,.1)],.017,metal)
    arm=segment('Drop shoulder',root,[(-.215,.041),(-.17,.166),(.01,.234),(.316,.257),(.63,.242),(.92,.213),(1.12,.19),(1.23,.064)],shirt)
    for j in range(2):
        cord('Sleeve mark',arm,[(s*.239,-.073,.28+.1*j),(s*.252,0,.32+.1*j),(s*.228,.081,.36+.1*j)],.021,mint)
    fore=node('Forearm',root)
    segment('Sleeve',fore,[(-.231,.044),(-.146,.172),(.058,.21),(.353,.229),(.643,.211),(.766,.17),(.78,.136)],shirt)
    band('Cuff',fore,(0,0,.724),.176,.127,edge)
    band('Wrist',fore,(0,0,.824),.133,.178,skin)
    egg('Fist',fore,(0,0,1),(.17,.175,.20),skin)
    egg('Thumb',fore,(-.11*s,-.102,.96),(.083,.093,.143),skin,(0,s*26,0))
    for n in (-1,0,1):
        egg('Knuckle',fore,(.076*s*n,-.067,1.105-.018*n*n),(.071,.086,.082),skin)
    if s==1:
        band('Strap',fore,(0,0,.827),.151,.116,ink)
        # local -Y points out along the wrist
        band('Bezel',fore,(0,-.152,.817),.124,.057,metal,(90,0,0))
        band('Display',fore,(0,-.186,.817),.107,.024,rubber,(90,0,0))
        cord('Ring',fore,[(.069*cos(k*.47),-.2,.817+.069*sin(k*.47)) for k in range(11)],.011,mint)
    return thigh,calf,arm,fore


def key(o,i,attrs=('location','rotation_euler')):
    for attr in attrs: o.keyframe_insert(data_path=attr,frame=i)


def pose_limb(part,a,b,i):
    d=b-a; part.location=a
    part.rotation_mode='QUATERNION'
    # Keep the cuff facing forwards as the hand travels towards the sternum.
    z=d.normalized(); x=V((0,1,0)).cross(z).normalized(); y=z.cross(x)
    q=Matrix([x,y,z]).transposed().to_quaternion()
    if i>1: q.make_compatible(part.rotation_quaternion)
    part.rotation_quaternion=q; part.scale=(1,1,d.length)
    key(part,i,('location','rotation_quaternion','scale'))


def hat(name,head,hair):
    cap=node('Hat',head,(0,.038,.22),(-4,0,4))
    wool=matte('Wool',{'kai':'47B2ED','momo':'E9A629','sunny':'00866F'}[name],.85,81)
    if name=='sunny':
        egg('Cap',cap,(0,.04,.161),(.947,.888,.712),wool)
        egg('Peak',cap,(.213,.834,.053),(.856,.732,.083),wool,(-4,0,-15))
        egg('Snap',cap,(0,0,.864),(.082,.08,.043),wool)
        egg('Notch',cap,(0,-.806,.148),(.324,.096,.163),hair)
        cord('Adjustable strap',cap,[(-.326,-.789,.077),(0,-.909,.067),(.326,-.789,.077)],.054,wool)
        for i in range(5):
            egg('Eyelet',cap,((i-2)*.07,-.96+.012*(i-2)**2,.066),(.015,.01,.016),rubber)
        for s in [-1,1]:
            egg('Curl',head,(s*.604,-.545,.173),(.177,.197,.213),hair)
        return
    loft('Beanie',cap,[(.051,.897,.855),(.432,.953,.901),(.723,.762,.721),(.916,.497,.466),(1.046,.14,.126),(1.047,.013,.011)],wool)
    loft('Fold',cap,[(-.011,.887,.845),(.002,.978,.919),(.124,1.022,.959),(.338,1.016,.956),(.383,.94,.855)],wool)
    for j in range(56):
        a=j*pi/28
        cord('Rib',cap,[(x*cos(a),y*sin(a),z,r) for x,y,z,r in [(.951,.89,.026,.7),(.997,.936,.199,1),(.961,.891,.36,.7)]],.035,wool)
        if j%2==0:
            cord('Cable',cap,[(x*cos(a),y*sin(a),z,r) for x,y,z,r in [(.915,.855,.351,.9),(.804,.762,.60,1),(.538,.501,.845,.85),(.123,.113,1.015,.15)]],.022,wool)
    patch=node('Patch',cap,(.608,-.787,.164),(0,0,36))
    band('Badge',patch,(0,0,0),.135,.052,ink,(90,0,0))
    for j in [-1,1]:
        egg('Beat',patch,(j*.033,-.034,.01*j),(.018,.01,.052+j*.009),mint,(0,11,0))

def friends(name,head,skin):
    monkey=name=='momo'
    hair=matte('Roast',{'momo':'83472E','kai':'2B191B','sunny':'573029'}[name],.74,66)
    inner=matte('Ear tint','CA7557' if name=='sunny' else '7E4134')
    muzzle=matte('Almond','F1BC87')
    brow=matte('Brow','42272A')
    loft('Jaw',head,[(-.812,.216,.248,0,-.066),(-.734,.579,.614,0,-.067),(-.501,.802,.726,0,-.057),(-.29,.879,.827,0,-.023),(.179,.86,.835),(.612,.726,.704),(.82,.47,.446),(.89,.091,.088)],hair if monkey else skin)
    hat(name,head,hair)
    for s in [-1,1]:
        ex=.945 if monkey else .824
        egg('Ear',head,(s*ex,.006,-.21),(.297 if monkey else .202,.182,.323 if monkey else .24),skin)
        egg('Shell',head,(s*(ex+.057),-.123,-.214),(.181 if monkey else .105,.073,.206 if monkey else .142),inner,(0,0,17*s))
        if monkey:
            egg('Mask',head,(s*.308,-.623,-.133),(.401,.21,.419),muzzle,(0,0,21*s))
        else:
            egg('Temple',head,(s*.74,-.267,.072),(.135,.201,.233),hair)
        y=-.817 if monkey else -.77
        egg('Sclera',head,(s*.299,y,-.135),(.133,.064,.156),snow,(0,0,20*s))
        egg('Iris',head,(s*.299-.006,y-.048,-.133),(.089,.045,.116),glass,(0,0,20*s))
        egg('Glint',head,(s*.299-.026,y-.091,-.094),(.021,.011,.022),snow)
        cord('Arch',head,[(s*.131,y-.052,.077,.36),(s*.274,y-.014,.118+s*.015),(s*.41,y+.06,.119), (s*.489,y+.118,.077,.26)],.052,brow)
    if monkey:
        egg('Muzzle',head,(0,-.785,-.474),(.522,.27,.351),muzzle)
        egg('Nose',head,(0,-.991,-.306),(.16,.09,.098),hair)
        for s in [-1,1]: egg('Nostril',head,(s*.056,-1.073,-.309),(.03,.019,.021),glass)
        cord('Smile',head,[(-.214,-1.027,-.516,.15),(-.078,-1.04,-.56),(.114,-1.033,-.577),(.27,-1.009,-.511,.2)],.02,brow)
    else:
        egg('Nose',head,(0,-.829,-.257),(.132,.149,.133),inner if name=='sunny' else skin)
        if name=='kai':
            egg('Smile',head,(0,-.8,-.488),(.248,.047,.093),brow,(-17,-5,0))
            egg('Teeth',head,(0,-.833,-.469),(.204,.026,.045),snow,(-17,-5,0))
        else:
            cord('Smile',head,[(-.175,-.793,-.482,.2),(-.057,-.806,-.507),(.115,-.803,-.492),(.219,-.783,-.427,.31)],.022,brow)
            for s in [-1,1]:
                for x,y,z in [(.427,-.712,-.363),(.476,-.674,-.406),(.528,-.636,-.342)]: egg('Freckle',head,(s*x,y,z),(.017,.015,.017),inner)
    return []


def character(name, style='jade'):
    root=node(name)
    palette={'bunny':('008D8C','006B70','F0E2C9'),'momo':{'amber':('374566','273551','B37550'),'jade':('184965','102F49','BE7751'),'cocoa':('008D8C','006B70','B37550')}[style],
             'kai':('3D70D9','244FAA','9B513B'),'sunny':('F4783D','C94727','EBA073'), **ANIMALS}
    col,trim,complexion=palette[name]
    main=matte('French terry',col,.78,94); edge=matte('Rib knit',trim,.81,88)
    skin=cream if name=='bunny' else matte('Clay',complexion,.62,80)
    spine=node('Spine',root); jacket(spine,main,edge)
    head=node('Head',spine,(0,-.057,1.713))
    if name=='momo':
        import monkey
        monkey.build(head,spine,style); ears=[]
    elif name in ANIMALS:
        importlib.import_module(name).build(head,spine,skin)
        ears=[]
    else:
        ears=rabbit(head) if name=='bunny' else friends(name,head,skin)
    limbs={s:limb(root,s,main,edge,skin) for s in [-1,1]}
    for i in range(1,COUNT+1):
        t=(i-1)/(COUNT-1); phase=sin(t*pi)
        pelvis=V((0,.025+.54*t+.054*phase,1.755-.736*t))
        spine.location=pelvis; spine.rotation_euler=(rad(3+26*t+2*phase),0,0); key(spine,i)
        head.rotation_euler=(rad(-7-19*t+2*phase),rad(-7+9*t),rad(13-12*t)); key(head,i)
        for s,ear in zip([-1,1],ears):
            ear.rotation_euler=(rad(-6-s*6-10*phase+13*t),rad(s*(11+s*4+8*t)),rad(12*s))
            key(ear,i,('rotation_euler',))
        for s,(thigh,calf,arm,fore) in limbs.items():
            ankle=V((s*.46,0,.293)); hip=pelvis+V((s*.317,0,0))
            # Two-bone solve keeps the foot still and the knee in line with the toe.
            axis=(hip-ankle).normalized(); front=V((s*.31,-1,0)); bend=(front-axis*front.dot(axis)).normalized()
            knee=(hip+ankle)/2 + bend*sqrt(max(0,.749**2-((hip-ankle).length/2)**2))
            pose_limb(thigh,hip,knee,i); pose_limb(calf,ankle,knee,i)
            def along(x,y,z): return pelvis+spine.rotation_euler.to_matrix()@V((s*x,y,z))
            shoulder=along(.556,-.015,.804)
            elbow=along(.734+.054*phase,-.31-.11*t,.16+.306*t+.034*s*(1-t))
            hand=along(.293-.139*t-.04*phase,-.708-.109*t,.502+.273*t+.063*phase+.048*s*(1-t))
            pose_limb(arm,shoulder,elbow,i); pose_limb(fore,elbow,hand,i)
    if name=='momo':
        monkey.recovery(scene)
    elif name not in ANIMALS:
        import cast
        cast.refine(name,head,spine)


def render(name, frames, height=640, samples=12, save=True):
    init(name,height,samples); character(name)
    (OUT/name).mkdir(exist_ok=True,parents=True)
    scene.frame_set(1)
    if save:
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.object.select_all(action='DESELECT')
        bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'Art'/f'{name}.blend'),compress=True)
    for i in frames:
        scene.frame_set(i+1); scene.render.filepath=str(OUT/name/f'{i}.png')
        bpy.ops.render.render(write_still=True)


if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument('names', nargs='*',default=NAMES)
    parser.add_argument('--test',action='store_true')
    parser.add_argument('--metal',action='store_true')
    parser.add_argument('--samples',type=int,default=8)
    parser.add_argument('--height',type=int,default=512)
    args=parser.parse_args()
    for name in args.names:
        render(name,[0,16,8] if args.test else range(20 if name=='momo' else COUNT),args.height,args.samples,not args.test)
