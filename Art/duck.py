"""A swimmer whose very serious eyebrows belie a permanently upturned bill."""
from math import cos, pi, sin

import studio as a
from cast import expression


def bill(head):
    amber = a.matte('Amber bill', 'F49C2D', .47, 65)
    gold = a.matte('Burnt honey', 'D67422', .52, 80)
    seam = a.matte('Bill seam', '83421F', .53)
    beak = a.node('Whistle', head, (0, -.628, -.414), (1, 0, -2))
    expression(beak, 'rotation_euler', (a.rad(10), 0, a.rad(2)))
    # Horizontal cross sections: wide under the eyes, narrow over the bridge,
    # then flare up at the tip. A soft ridge runs from the cheeks to the tip.
    sections = [(.082,.304,.027,.101),(.03,.497,.038,.141),(-.089,.513,.022,.145),
                (-.191,.445,-.006,.123),(-.338,.438,-.023,.090),(-.463,.446,-.009,.075),
                (-.544,.366,.012,.055),(-.59,.197,.032,.033),(-.599,.042,.041,.012)]
    for name,w,dz,r,m in [('Lower mandible',.95,-.047,.76,gold), ('Smile',.993,.004,.28,seam),
                          ('Upper mandible',1,.071,1,amber)]:
        verts = []
        for y,width,z,h in sections:
            for j in range(36):
                t = 2*pi*j/36
                curl = (.091+.112*y)*cos(t)**2
                verts.append((w*width*cos(t), y, z+curl+dz*(.11+h*7.8)+r*h*sin(t)))
        a.mesh(name,beak,verts,36,m)
    for side in (-1,1):
        a.egg('Nostril',beak,(side*.153,-.24,.182),(.027,.047,.014),seam,(15,0,side*20))


def goggles(head):
    frame = a.matte('Pool enamel', '178794', .4, 62)
    gasket = a.matte('Goggle seal', '173E50', .52)
    optic = a.matte('Malachite lens', '105668', .21)
    glint = a.matte('Pool glint', '80E1CF', .32)
    rig = a.node('Swim goggles',head,(0,0,.413),(-4,2,-4))
    a.cord('Swim band',rig,[(.811*cos(i*pi/20),.759*sin(i*pi/20),-.081-.113*sin(i*pi/20))
                             for i in range(40)],.064,gasket,True)
    a.cord('Bridge',rig,[(-.153,-.762,.048),(0,-.794,.092),(.153,-.762,.048)],.045,frame)
    for side in (-1,1):
        rim = a.node('Lens',rig,(side*.36,-.669,.044),(-26,side*3,side*28))
        for name,y,rx,rz,depth,mat in [('Sealing lip', .014, .37,.252,.104,gasket),
                                        ('Housing',-.04,.354,.234,.104,frame),
                                        ('Inset',-.091,.309,.191,.079,optic)]:
            a.egg(name,rim,(0,y,0),(rx,depth,rz),mat)
        a.cord('Lens rim',rim,[(.298*cos(i*pi/16),-.113,.183*sin(i*pi/16))
                               for i in range(32)],.021,a.lining,True)
        for dx,w in [(0,.019),(.057,.009)]:
            a.cord('Refraction',rim,[(-.174+dx,-.155,-.047,.2),(-.111+dx,-.163,.049),(-.045+dx,-.147,.12,.2)],w,glint)
        a.egg('Fastener',rig,(side*.74,-.366,-.007),(.052,.103,.074),frame,(0,0,side*35))


def build(head,spine,skin):
    head.delta_location.z=.155
    a.egg('Neck',spine,(0,0,1.072),(.367,.359,.421),skin)
    a.loft('Marshmallow',head,[(-.807,.146,.154),(-.749,.454,.475,0,-.071),
        (-.591,.768,.665,0,-.072),(-.302,.92,.782,0,-.024),(-.073,.891,.811),
        (.275,.819,.781),(.582,.703,.683),(.798,.439,.427),(.862,.117,.131)],skin)
    feather = a.node('Cowlick',head,(0,-.054,.747),(0,-7,0))
    expression(feather,'rotation_euler',(a.rad(16),a.rad(12),0))
    for j in range(3):
        a.egg('Feather',feather,(-.167+j*.13,.031,.089-j*.016),(.104,.142,.299-j*.023),skin,(-23,-42+j*3,4))
    brow = a.matte('Coffee bean', '55342C', .59)
    for s in (-1,1):
        socket = a.node('Eye',head,(s*.362,-.73,-.044),(0,0,s*24))
        pupil = a.node('Gaze',socket,(-.012-s*.017,-.061,-.003))
        a.egg('Eye white',socket,(0,0,.002),(.155,.084,.154),a.snow)
        a.egg('Iris',pupil,(0,0,0),(.1,.039,.123),a.glass)
        a.egg('Catchlight',pupil,(-.026,-.036,.04),(.016,.007,.017),a.snow)
        expression(pupil,'location',(-s*.023,-.066,-.024))
        lid = a.egg('Lid',socket,(0,-.039,.126),(.166,.065,.063),skin,(0,-s*3,0))
        expression(lid,'location',(0,-.065,.091))
        arch=a.node('Brow',socket,(0,-.031,.184+s*.015),(0,-s*8,0))
        expression(arch,'rotation_euler',(0,-s*a.rad(20),0))
        expression(arch,'location',(0,-.05,.132))
        a.cord('Arch',arch,[(s*x,y,z,w) for x,y,z,w in [(-.129,-.02,-.014,.28),(-.064,-.026,.005,1),
              (.056,-.04,.031,.94),(.146,-.018,.018,.14)]],.032,brow)
    bill(head)
    goggles(head)
