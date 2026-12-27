"""A capybara balancing a mandarin. The fruit is hinged where it meets the head."""
from math import cos, pi, sin

import studio as a
from studio import cord, egg, matte, node, rad


def cushion(label, parent, rows, clay):
    # Broad, softly squared sections let the bridge run into both cheekbones.
    def rounded(v):
        return (1 if v >= 0 else -1) * abs(v) ** .78

    ring = [(rounded(cos(i*pi/24)), rounded(sin(i*pi/24))) for i in range(48)]
    return a.mesh(label, parent, [(x*w, offset+y*d, z) for z,w,d,offset in rows
                                  for x,y in ring], 48, clay)


def mandarin(head):
    fruit = node('Balancing act', head, (-.068,-.072,.652))
    zest = matte('Citrus peel', 'F98323', .66, 38)
    green = matte('Kumquat leaf', '397852', .57, 70)
    sprout = matte('Leaf vein', '86A959', .58)
    # Two pinched poles with a shallow dimple under the stem.
    a.loft('Mandarin', fruit, [(-.033,.072,.07),(-.023,.174,.166),(.035,.232,.224),
                               (.151,.28,.261),(.265,.256,.24),(.337,.218,.201),
                               (.396,.127,.12),(.392,.057,.057),(.372,.025,.025)], zest)
    cord('Stem', fruit, [(0,0,.356),(.007,0,.415),(.042,.016,.455,.65)], .025, green)
    egg('Leaf',fruit,(.144,-.009,.452),(.161,.068,.035),green,(40,-16,5))
    cord('Vein',fruit,[(.023,-.035,.42),(.119,-.05,.455),(.279,-.014,.493,.12)],.009,sprout)
    for i, angle in [(1,0),(5,-6),(12,11),(16,7),(17,5)]:
        fruit.rotation_euler = (rad(-angle*.45),rad(angle),rad(angle*.23))
        a.key(fruit,i,('rotation_euler',))


def build(head, spine, skin):
    head.delta_location.z = .10
    head.delta_rotation_euler.z = rad(-8)
    head.delta_rotation_euler.y = rad(5)
    chocolate = matte('Toasted cocoa', '7C4832', .7, 64)
    nose = matte('Coffee milk', '86513B', .65, 55)
    cinnamon = matte('Inner ear', 'A56248', .79, 80)
    dark = matte('Bean', '402529', .54)
    straw = matte('Oat', 'DAA06B', .81, 69)
    egg('Neck',spine,(0,-.014,1.04),(.41,.38,.356),skin)
    cushion('Soft square head',head,[(-.724,.202,.19,-.139),(-.68,.53,.56,-.132),
                                     (-.56,.75,.736,-.117),(-.248,.873,.857,-.109),
                                     (.032,.849,.86,-.063),(.365,.78,.783,-.009),
                                     (.538,.679,.64,.024),(.664,.411,.454,.021),
                                     (.683,.148,.118,.012)],skin)
    mandarin(head)
    snout = node('Muzzle',head,(0,-.67,-.255))
    cushion('Coffee muzzle',snout,[(-.438,.114,.125,-.313),(-.388,.325,.29,-.35),
                                   (-.274,.48,.412,-.373),(-.102,.533,.428,-.405),
                                   (.162,.481,.425,-.401),(.305,.373,.341,-.323),
                                   (.379,.169,.229,-.244)],nose)
    cord('Philtrum',snout,[(0,-.821,.019,.72),(0,-.835,-.102),(0,-.824,-.176)],.017,dark)
    for s in (-1,1):
        ear = node('Ear',head,(s*.624,.178,.46),(1,s*29,s*9))
        egg('Ear edge',ear,(0,0,.026),(.188,.128,.206),chocolate)
        egg('Ear bowl',ear,(0,-.066,.028),(.127,.077,.142),cinnamon)
        cord('Ear ridge',ear,[(-s*.079,-.117,.046,.1),(s*.014,-.148,.072),
                              (s*.08,-.117,.029,.15)],.024,skin)
        eye = node('Sleepy gaze', head, (s*.511,-.764,.09),(0,0,s*25))
        # The two lids meet during the effort, then return to a languid squint.
        egg('Sloe',eye,(0,-.011,-.016),(.074,.044,.052),a.glass)
        egg('Glint',eye,(-.022,-.053,-.019),(.011,.008,.011),a.snow)
        cord('Heavy eyelid',eye,[(s*x,y,z,r) for x,y,z,r in [(-.121,-.025,.015,.18),
             (-.055,-.057,.011,1),(.035,-.063,.007,1),(.142,-.01,.026,.14)]],.022,dark)
        cord('Brow',eye,[(s*x,y,z,r) for x,y,z,r in [(-.073,-.015,.11,.18),
             (-.026,-.023,.134,1),(.067,-.012,.126,.85),(.119,.009,.107,.1)]],.023,straw)
        for i,v in [(1,0),(9,.3),(17,1)]:
            eye.scale.z = 1-.67*v
            eye.rotation_euler.y = rad(s*(3-9*v))
            a.key(eye,i,('scale','rotation_euler'))
        egg('Nostril',snout,(s*.264,-.747,.076),(.054,.036,.083),dark,(18,s*34,s*18))
        cord('Lazy smile',snout,[(0,-.824,-.174), (s*.121,-.816,-.216),
             (s*.22,-.799,-.215),(s*.32,-.769,-.192,.18)],.019,dark)
        for x,y,z in [(.346,-.762,-.064),(.404,-.713,-.101),(.426,-.695,-.032)]:
            egg('Whisker pit',snout,(s*x,y,z),(.016,.019,.015),chocolate)
        for i in range(2):
            cord('Whisker',snout,[(s*.434,-.68,-.065-i*.064,.4),
                 (s*.551,-.605,-.059-i*.074),(s*(.67-.036*i),-.508,-.037-i*.102,.1)],.009,straw)
