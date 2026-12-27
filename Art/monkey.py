"""DunDun: the face, expression rig and three wardrobe studies for the lead."""
from math import cos, sin, pi, exp, sqrt, radians
import studio as a
from studio import cord, egg, loft, node, matte, bpy


def patch(label, parent, rows, material):
    """Grid facing the lens. Rows run from the chin to the forehead."""
    n = len(rows[0])
    data = bpy.data.meshes.new(label)
    data.from_pydata([v for row in rows for v in row], [],
                     [(j, j+1, j+n+1, j+n) for j in range((len(rows)-1)*n) if (j+1)%n])
    data.update()
    for p in data.polygons: p.use_smooth = True
    o = bpy.data.objects.new(label, data)
    bpy.context.collection.objects.link(o)
    mod = o.modifiers.new('Clay finish', 'SUBSURF'); mod.levels = mod.render_levels = 1
    return a.attach(o, label, parent, (0,0,0), material)


def morph(obj, name, rows, curve):
    if not obj.data.shape_keys: obj.shape_key_add(name='Basis')
    key = obj.shape_key_add(name=name, from_mix=False)
    for pt, co in zip(key.data, (v for row in rows for v in row)): pt.co = co
    for i, value in curve:
        key.value = value
        key.keyframe_insert(data_path='value', frame=i)


PRESS = [(1,0),(6,.2),(13,.85),(17,1)]


def surface(x,z):
    """The bridge, cheeks, eye sockets and muzzle share one continuous front."""
    def mound(u,v,w,h): return exp(-((abs(x)-u)/w)**2 - ((z-v)/h)**2)
    return (-.844 + .66*x*x + .58*z*z + .065*mound(.29,-.031,.162,.133)
            - .32*mound(0,-.51,.53,.346) - .102*mound(.37,-.41,.245,.277)
            - .075*mound(0,-.18,.104,.152) - .028*mound(.29,.177,.18,.12))


def mask(head, skin):
    # Outline is a heart at the brow, narrowing at the temples before the muzzle.
    rows=[]
    for z,w in [(-.805,.019),(-.796,.146),(-.74,.342),(-.673,.43),(-.58,.497),
                (-.49,.528),(-.374,.5),(-.321,.5),(-.205,.598),(-.119,.657),
                (.02,.669),(.154,.652),(.26,.602),(.343,.453),(.377,.317)]:
        row=[]
        for j in range(45):
            u=j/22-1; x=w*u
            v=z-max(0,(z-.116)/.253)**2*(.123*exp(-(x/.157)**2)+.032*u*u)
            y=surface(x,v)+.022*abs(u)**10
            row.append((x,y,v))
        rows.append(row)
    face=patch('Caramel • heart & muzzle',head,rows,skin)
    thick=face.modifiers.new('Tucked edge','SOLIDIFY'); thick.thickness=.128
    bevel=face.modifiers.new('Soft rim','BEVEL'); bevel.width=.038; bevel.segments=4
    morph(face,'Cheek tension', [[(x,y-.023*exp(-((abs(x)-.32)/.135)**2-((z+.36)/.16)**2),z)
                                  for x,y,z in row] for row in rows], PRESS)


def gaze(head,side,skin,brow,style):
    eye=node('Eye socket',head,(side*.282,-.788,-.042),(0,0,side*19))
    egg('Warm white',eye,(0,0,0),(.168,.098,.164),a.snow)
    pupil=node('Focus',eye,(-.009-side*.016,-.082,-.021))
    egg('Iris',pupil,(0,0,0),(.094,.030,.097),a.glass)
    egg('Catchlight',pupil,(-.026,-.032,.028),(.014,.005,.014),a.snow)
    for frame,v in [(1,0),(6,.4),(17,1)]:
        pupil.location.z=.006+.009*v; pupil.location.x=-.005-side*.021+.014*v
        a.key(pupil,frame,('location',))
    def lid(amount):
        rows=[]
        for j in range(10):
            u=j/9
            row=[]
            for k in range(27):
                t=k/13-1; x=t*.184
                edge=amount-.066*t*t+.011*t*side
                z=edge+(.183-edge)*u
                # The outside corner sinks into the socket, rather than ending
                # in a square flap at the temple.
                y=-.128*sqrt(max(.008,1-(x/.182)**2-(z/.19)**2))-.014*(1-u)+.025*u**4
                y+=.064*abs(t)**6+.042*u**3
                row.append((x,y,z))
            rows.append(row)
        return rows
    height={'amber':.075,'jade':.096,'cocoa':.019}[style]+side*.009
    o=patch('Upper lid',eye,lid(height),skin)
    morph(o,'Concentrate',lid(.058+side*.005),PRESS)
    morph(o,'Blink',lid(-.161),[(1,0),(17,0),(18,.5),(19,1),(20,.44),(21,0)])
    m=o.modifiers.new('Lid thickness','SOLIDIFY');m.thickness=.027
    b=o.modifiers.new('Lid bevel','BEVEL');b.width=.012;b.segments=3
    crease=cord('Closed eye',eye,[(t*.14,-.145+.064*t*t,-.034+.031*t*t,.12+.88*(1-t*t))
               for t in (-1,-.75,-.35,0,.35,.75,1)],.015,brow)
    for i,v in ((1,.001),(17,.001),(18,.001),(19,1),(20,.001)):
        crease.scale=(v,v,v); a.key(crease,i,('scale',))
    arc=node('Brow lift',eye,(0,0,.209+side*.021))
    cord('Brow',arc,[(side*x,-.018,z,w) for x,z,w in [(-.141,.001,.19),(-.08,.017,.94),(.02,.026,1.03),(.109,.014,.81),(.161,-.009,.08)]],.039,brow)
    for i,v in PRESS:
        arc.location.z=.201+side*.021-v*.03;arc.rotation_euler.y=radians(side*(4-17*v))
        a.key(arc,i)


def ears(head,fur,skin):
    pink=matte('Ear • burnt peach','D37759',.68)
    for side in (-1,1):
        ear=node('Ear shell',head,(side*.872,-.052,-.142),(6,side*6,side*19))
        egg('Outer ear',ear,(0,0,0),(.309,.152,.327),fur)
        egg('Concha',ear,(0,-.105,0),(.244,.071,.251),pink)
        cord('Rim',ear,[(.24*cos(j*pi/8),-.151,.25*sin(j*pi/8)) for j in range(16)],.056,skin,True)
        cord('Inner ear',ear,[(side*x,-.175,z,w) for x,z,w in [(-.114,-.072,.24),(-.09,.031,.91),(-.007,.079,.9),(.089,.03,.25)]],.046,skin)
        for i,v in PRESS:
            ear.rotation_euler.z=radians(side*(19-12*v));a.key(ear,i,('rotation_euler',))


def mouth(head,brow):
    def lips(v):
        rows=[]
        for k in range(6):
            row=[]
            for i in range(31):
                t=i/15-1; x=t*(.243-.115*v)
                z=-.554+(.053-.047*v)*t*t+.029*t*(1-v)+(k/5-.5)*(.031+.019*v)*sqrt(max(.002,1-t*t))
                row.append((x,surface(x,z)-.007-.006*sin(pi*k/5),z))
            rows.append(row)
        return rows
    lip=patch('Half smile',head,lips(0),brow)
    morph(lip,'Breathe out',lips(1),PRESS)
    nose=matte('Cinnamon','AF5E47',.51,88)
    loft('Nose bridge',head,[(-.348,.066,.031,0,-1.067),(-.327,.128,.092,0,-1.072),
         (-.251,.139,.124,0,-1.045),(-.195,.093,.073,0,-.994),(-.142,.044,.044,0,-.906)],nose)
    for side in [-1,1]:
        egg('Nostril',head,(side*.057,-1.151,-.298),(.031,.017,.021),brow,(0,-13*side,0))
    freckles=matte('Nutmeg','BB7358',.7)
    for side in [-1,1]:
        for x,z,r in [(.327,-.292,.013),(.402,-.321,.009),(.351,-.357,.01)]:
            egg('Nutmeg fleck',head,(side*x,surface(x,z)-.002,z),(r,.009,r*.86),freckles)


def wardrobe(head,style,fur):
    hair=node('Crown',head,(0,0,.006))
    for j in range(3):
        egg('Quiff',hair,(-.193+j*.129,-.15,.788),(.106,.18,.327-j*.068),fur,(-29,-55+j*14,16))
    if style=='cocoa':return
    cap=node('Crown band',head,(0,.004,.361),(-5,0,-2))
    wool=matte('Band','F2B33C' if style=='amber' else '008579',.89,104)
    if style=='amber':
        loft('Cap',cap,[(.02,.82,.81),(.233,.877,.823),(.552,.692,.642),(.714,.432,.423),(.796,.15,.15),(.806,.03,.03)],wool)
        for j in range(32):
            r=j*pi/16
            cord('Knit',cap,[(x*cos(r),y*sin(r),z,w) for x,y,z,w in [(.854,.794,.121,.6),(.78,.728,.361,.91),(.622,.584,.557,.8),(.35,.344,.731,.63),(.074,.074,.792,.12)]],.023,wool)
    loft('Sweatband',cap,[(-.076,.82,.743),(-.056,.874,.845),(.029,.891,.854),(.168,.889,.851),(.215,.846,.814),(.2,.771,.713)],wool)
    for z in [-.014,.151]:
        cord('Piping',cap,[(.883*cos(j*pi/16),.843*sin(j*pi/16),z) for j in range(32)],.008,a.lining if style=='jade' else wool,True)
    # Individual elastic ribs catch the rim light; leave the embroidered mark clear.
    for i in range(108):
        t=i*pi/54
        if abs(t-5.32)<.16:continue
        cord('Fine elastic',cap,[(x*cos(t),y*sin(t),z,r) for x,y,z,r in
             [(.878,.842,-.004,.3),(.888,.852,.07,1),(.885,.848,.144,.3)]],.0085,wool)
    patch=node('Two beats',cap,(.51,-.709,.065),(0,0,37))
    for j in [-1,1]:
        egg('Beat',patch,(j*.036,-.014,.015*j),(.022,.016,.053+j*.013),a.mint if style=='jade' else a.ink,(0,14,0))


def build(head,spine,style):
    fur=matte('Chestnut','80412A',.76,107)
    skin=matte('Biscuit','F2B88B',.66,102)
    brow=matte('Espresso','432329')
    head.delta_location.z=.209
    head.scale.x=.952
    egg('Neck',spine,(0,-.011,1.058),(.34,.37,.394),fur)
    loft('Head',head,[(-.827,.094,.159,0,-.21),(-.764,.426,.458,0,-.138),(-.554,.663,.661,0,-.081),
                      (-.114,.871,.747),(.309,.839,.799),(.666,.661,.659),(.81,.364,.39),(.854,.052,.06)],fur)
    ears(head,fur,matte('Ear peach','DD9071',.68))
    mask(head,skin)
    for side in [-1,1]: gaze(head,side,skin,brow,style)
    mouth(head,brow);wardrobe(head,style,fur)
    tail=node('Tail pivot',spine,(0,.26,-.027))
    cord('Curl',tail,[(0,0,0),(.21,.406,-.107),(.558,.671,-.41),(.84,.693,-.226),(.811,.679,.049),(.62,.635,.089,.86)],.088,fur)
    egg('Tip',tail,(.62,.635,.089),(.078,.078,.078),fur)
    for i,v in PRESS:
        tail.rotation_euler.x=radians(8-13*v);tail.rotation_euler.z=radians(8-12*v);a.key(tail,i,('rotation_euler',))


def recovery(scene):
    """Three extra phone-only frames: hold the planted pose and blink on release."""
    scene.frame_end=20
    for action in bpy.data.actions:
        for f in action.fcurves:
            if 'Blink' in f.data_path: continue
            f.keyframe_points.insert(18,f.evaluate(1))
    scene.frame_set(1)
    for o in scene.objects:
        if o.name.startswith(('Iris','Catchlight','Warm white')):
            base=o.scale.copy()
            for frame,scale in [(1,1),(17,1),(18,.91),(19,.01),(20,.93)]:
                o.scale=(base.x,base.y,base.z*scale);a.key(o,frame,('scale',))
    scene.frame_set(1)
    head=bpy.data.objects['Head']
    for frame,amount in [(18,1.5),(19,2.8),(20,1.4)]:
        head.rotation_euler.x=radians(-7+amount);a.key(head,frame,('rotation_euler',))
    scene.frame_set(1)
