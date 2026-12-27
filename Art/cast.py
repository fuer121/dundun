"""Detail pass for the three supporting athletes in the shared Blender studio."""
from math import cos, exp, pi, sin, sqrt

import bpy
import studio as a


def expression(obj, attribute, at_bottom):
    """The rest pose is a relaxed smile; briefly focus as the knees bend."""
    rest = tuple(getattr(obj, attribute))
    obj.keyframe_insert(attribute, frame=1)
    setattr(obj, attribute, at_bottom)
    obj.keyframe_insert(attribute, frame=a.COUNT)
    setattr(obj, attribute, rest)


def remove_parts(names):
    for obj in list(bpy.data.objects):
        if obj.name.split('.')[0] in names:
            bpy.data.objects.remove(obj, do_unlink=True)


def beanie(cap):
    # Knit in two gauges: wide rib at the hem, shallow fluting over the dome.
    cap.location.z -= .058
    cap.scale = (.966, .994, .885)
    cap.location.x = .032
    knit = a.matte('Merino', '52B5CD', .88, 78)
    for name in ('Fold', 'Beanie'):
        bpy.data.objects[name].data.materials[0] = knit
    hem = [(.945,.90,.013,.44),(.997,.932,.086,.98),(1.01,.946,.203,1),
           (.989,.918,.318,.98),(.966,.897,.36,.52)]
    crown = [(.911,.855,.32,.94),(.859,.811,.509,1),(.705,.66,.737,.95),
             (.492,.457,.878,.74),(.201,.193,1.007,.38),(.045,.041,1.04,.04)]
    for j in range(44):
        angle = 2*pi*j/44
        for part, section, width in [('Rib',hem,.047),('Knit',crown,.018)]:
            a.cord(part,cap,[(x*cos(angle),y*sin(angle),z,w) for x,y,z,w in section],width,knit)


def gaze(head, name, skin, side):
    bunny, sunny = name == 'bunny', name == 'sunny'
    x, y, z = (.376,-.771,-.089) if bunny else (.31,-.758,-.149)
    eye = a.node('Gaze',head,(side*x,y,z),(0,side,side*23))
    if bunny:
        eye.scale = (.78,.89,.82)
    elif sunny:
        eye.scale = (.96,1,1.08)
    a.egg('Sclera',eye,(0,0,0),(.171,.088,.137),a.snow)
    dx = (.012 if sunny else .003)-side*.023
    pupil = a.node('Look',eye,(dx,-.071,.005))
    expression(pupil,'location',(dx-.016,-.071,-.02))
    a.egg('Iris',pupil,(0,0,0),(.111 if bunny else .096,.033,.107),a.glass)
    a.egg('Glint',pupil,(-.024,-.032,.033),(.015,.007,.015),a.snow)
    for upper in (True,False):
        arc = []
        for j in range(15):
            u = (j-7)/7
            r = sqrt(max(.001,1-u*u))
            v = (.023+.095*r) if upper else -(.059+.04*r)
            depth = .011-.087*sqrt(max(0,1-(u*.163/.171)**2-(v/.137)**2))
            arc.append((u*.163,depth,v,r**.45))
        lid = a.cord('Lid',eye,arc,.028 if upper else .029,skin)
        if upper:
            expression(lid,'location',(0,-.022,-.038))
    brow_height = .208 + side*(.038 if sunny else .009)
    brow = a.node('Brow',eye,(0,.013,brow_height),(0,side*(-10 if sunny and side>0 else 2),0))
    expression(brow,'location',(0,.003,brow_height-.04))
    expression(brow,'rotation_euler',(0,a.rad(-side*13),0))
    points = [(-.154,-.051,-.012,.14),(-.098,-.039,.013,.89),(.012,-.023,.021,1.04),
              (.12,-.024,.002,.9),(.18,-.021,-.022,.09)]
    colour = bpy.data.materials['Cocoa' if bunny else 'Roast']
    a.cord('Arch',brow,[(side*x,y,z,w) for x,y,z,w in points],.036 if bunny else .052,colour)


def grin(head):
    # Cross sections trace the curve of both cheeks. Shape keys close the lips
    # from the corners inward, so Kai can stop grinning while he exerts himself.
    for part,w,h,y,mat in [
        ('Lip',.362,.097,-.781,a.matte('Vermilion','783834')),
        ('Smile',.339,.083,-.805,a.matte('Depth','421D1B')),
        ('Teeth',.287,.056,-.823,a.matte('Enamel','EDE2C9')),
    ]:
        verts, focused = [], []
        for j in range(39):
            t = -cos(pi*(j+.04)/38.08)
            thick = sqrt(max(0,1-abs(t)**3.1))
            for k in range(20):
                p = k*2*pi/20
                z = -.521+.099*t*t+.01*t
                depth = y+.093*t*t+.047*thick*cos(p)
                verts.append((t*w,depth,z+h*thick*sin(p)))
                compressed = -.492+.036*t*t+.008*t+h*.285*thick*sin(p)
                focused.append((t*w*.74,depth-.031*t*t+(.052 if part=='Teeth' else 0),compressed))
        obj = a.mesh(part,head,verts,20,mat,1)
        obj.shape_key_add(name='Rest')
        key = obj.shape_key_add(name='Settle')
        for vertex, pos in zip(key.data, focused):
            vertex.co = pos
        key.keyframe_insert('value',frame=1)
        key.value = 1
        key.keyframe_insert('value',frame=a.COUNT)


def human(name, head, skin):
    sunny = name == 'sunny'
    hair = bpy.data.materials['Roast']
    tint = a.matte('Fired clay','BA6750' if sunny else '834131')
    head.delta_location.z = .175 if sunny else .183
    head.scale.x = .871 if sunny else .897
    # Recess the orbit and bring the cheeks forward without seams at the nose.
    for v in bpy.data.objects['Jaw'].data.vertices:
        x,y,z = v.co
        v.co.x *= 1 - (.174 if sunny else .094)*exp(-((z+.7)/.27)**2)
        if y < 0:
            v.co.y += .064*exp(-((abs(x)-.28)/.21)**2-((z+.13)/.16)**2)
            v.co.y -= .104*exp(-((abs(x)-.412)/.26)**2-((z+.37)/.16)**2)
    for side in (-1,1):
        ear = a.node('Pinna',head,(side*.806,-.038,-.263),(3,side*10,side*17))
        a.egg('Lobe',ear,(0,0,0),(.21,.138,.225),skin)
        a.egg('Ear well',ear,(.039*side,-.104,-.019),(.119,.045,.128),tint)
        arc = [(-.012,.029,.3),(.049,.109,1),(.134,.079,.94),(.156,-.015,.75),(.111,-.107,.1)]
        a.cord('Helix',ear,[(side*x,-.117,z,w) for x,z,w in arc],.035,skin)
        a.egg('Sideburn',head,(side*.756,-.306,.032),(.11,.121,.229),hair,(1,side*16,0))
        a.egg('Nostril',head,(side*.078,-.921,-.336),(.025,.021,.015),tint)
    a.loft('Nose',head,[(-.367,.039,.026,0,-.86),(-.359,.106,.077,0,-.854),
                         (-.298,.137,.129,0,-.842),(-.229,.111,.126,0,-.818),
                         (-.16,.076,.087,0,-.767),(-.111,.06,.044,0,-.749)],skin)
    if sunny:
        cap = bpy.data.objects['Hat']
        cap.location.z += .038
        cap.scale.z = .875
        grin_line = a.cord('Grin',head,[(-.224,-.794,-.497,.22),(-.092,-.814,-.53),
                                       (.13,-.819,-.522),(.265,-.79,-.437,.16)],.023,hair)
        expression(grin_line,'scale',(.79,1,.94))
    else:
        beanie(bpy.data.objects['Hat'])
        grin(head)


def refine(name, head, spine):
    if name == 'momo':
        return
    if name == 'bunny':
        remove_parts({'Eye','Pin light','Brow'})
        head.delta_location.z = .115
        head.scale = (.927,1,.945)
        skin = a.cream
        for obj in head.children:
            if obj.name.startswith('Smile'):
                expression(obj,'scale',(.75,1,.943))
    else:
        remove_parts({'Sclera','Iris','Glint','Arch','Smile','Teeth','Nose','Ear','Shell',
                      'Temple','Cable','Rib'})
        skin = bpy.data.materials['Clay']
        human(name,head,skin)
    a.egg('Neck',spine,(0,-.006,1.048),(.35,.368,.414),skin)
    for side in (-1,1):
        gaze(head,name,skin,side)
