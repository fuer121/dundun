"""A sleepy panda holding one bamboo leaf at the corner of its mouth."""
from math import cos, pi, sin, sqrt

import studio as a
from cast import expression


def face(x,z):
    # Sample the same rounded cheek as the head mesh, including the broad jaw.
    k = 1-.153*z
    return -.84*k*sqrt(max(.001, 1-(x/(1.013*k))**2-(z/.855)**2))


def mask(head,s,fur):
    # A low-relief pressed-in patch: narrow at the inside corner, fuller below.
    points = []
    for r, depth in [(.04,.032),(.38,.031),(.79,.028),(.97,.021),(1,.009),(1,-.018)]:
        for i in range(40):
            t = 2*pi*i/40
            u,v = .235*r*cos(t)*(1-.16*sin(t)),.317*r*sin(t)
            x,z = s*(.389+.88*u-.48*v),-.127+.48*u+.88*v
            points.append((x,face(x,z)-depth,z))
    a.mesh('Inlaid eye patch',head,points,40,fur,1)


def leaf(head):
    bamboo = a.matte('Bamboo', '529A46', .69, 32)
    midrib = a.matte('Lime rib', 'BBCC63', .61)
    twig = a.node('Bamboo stem',head,(.157,-.951,-.437),(-3,8,5))
    expression(twig,'rotation_euler',(a.rad(-11),a.rad(-12),a.rad(2)))
    a.cord('Stalk',twig,[(0,0,0),(.217,-.016,.02),(.376,-.014,.081,.51)],.017,bamboo)
    blade = a.node('Bamboo leaf',twig,(.22,-.016,.021),(-10,0,0))
    verts,vein = [],[]
    for j in range(19):
        t = j/18
        x,z = .579*t,.156*sin(t*pi*.86)-.068*t
        width = (.015+.085*sin(t*pi)**.82)*(1-.61*t**3)
        vein.append((x,-.017,z,1-t*.97))
        for i in range(16):
            p = i*pi/8
            verts.append((x,.015*cos(p)+.027*sin(p)**2,z+width*sin(p)))
    a.mesh('Folded blade',blade,verts,16,bamboo,1)
    a.cord('Midrib',blade,vein,.008,midrib)


def build(head,spine,skin):
    head.delta_location.z=.134
    pale = a.matte('Milk clay', 'F4EBDC', .71, 74)
    detail = a.matte('Umber', '635354', .71, 86)
    a.egg('Neck',spine,(0,0,1.061),(.367,.359,.442),skin)
    rings = []
    for i in range(33):
        t = -pi*.499+i*pi*.998/32
        z = .855*sin(t)
        r = cos(t)*(1-.153*z)
        rings.append((z,1.013*r,.84*r))
    a.loft('Pear cheeks',head,rings,pale,n=64,sub=1)
    for s in (-1,1):
        ear = a.node('Button ear',head,(s*.708,.008,.54),(0,s*6,s*17))
        expression(ear,'rotation_euler',(a.rad(-19),s*a.rad(16),s*a.rad(32)))
        a.egg('Ear',ear,(0,0,.043),(.302,.184,.312),skin)
        a.egg('Felt well',ear,(0,-.137,.056),(.195,.077,.203),detail)
        a.cord('Inner fold',ear,[(s*.18*cos(t*pi/8),-.173,.061+.18*sin(t*pi/8),.48+.52*sin(t*pi/8))
                               for t in range(9)],.025,skin)
        mask(head,s,skin)
        x,z = s*.354,-.073
        eye = a.node('Sleepy eye',head,(x,face(x,z)-.022,z),(0,0,s*19))
        a.egg('Pearl',eye,(0,-.011,0),(.137,.069,.119),a.snow)
        pupil = a.node('Gaze',eye,(-.011-s*.012,-.066,-.003))
        a.egg('Iris',pupil,(0,0,0),(.083,.038,.093),a.glass)
        a.egg('Reflection',pupil,(-.025,-.035,.025),(.014,.007,.014),a.snow)
        expression(pupil,'location',(-s*.016,-.071,-.017))
        lid = a.egg('Heavy lid',eye,(0,-.053,.082),(.161,.067,.06),skin,(0,s*3,0))
        expression(lid,'location',(0,-.061,.057))
        brow = a.node('Brow',eye,(0,.064,.295+.033*s),(0,s*6,0))
        expression(brow,'rotation_euler',(0,a.rad(-s*22),0))
        expression(brow,'location',(0,.036,.246+.012*s))
        a.cord('Arch',brow,[(s*x,y,h,w) for x,y,h,w in [(-.117,-.048,-.002,.23),(-.066,-.043,.017,.94),
                (.025,-.038,.021,1),(.134,-.021,-.012,.19)]],.037,skin)
    a.egg('Soft snout',head,(0,-.751,-.329),(.359,.197,.235),a.snow)
    a.loft('Nose',head,[(-.315,.024,.024,0,-.945),(-.282,.089,.061,0,-.945),
                 (-.206,.147,.079,0,-.933),(-.168,.097,.047,0,-.914),(-.157,.027,.012,0,-.91)],skin)
    a.cord('Dimple',head,[(0,-.945,-.296),(0,-.948,-.403)],.013,skin)
    a.cord('Smile',head,[(-.125,-.933,-.41,.2),(-.067,-.946,-.429),(0,-.948,-.395),
                   (.089,-.93,-.451),(.179,-.911,-.431,.22)],.016,skin)
    leaf(head)
