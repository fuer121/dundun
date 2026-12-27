"""A red Shiba with two sesame eyebrows and a tongue that tucks in on the way down."""
from math import cos, exp, pi, sin

import studio as a
from studio import cord, egg, loft, matte, node, rad


def ear(head, side, coat, peach, vanilla):
    pivot = node('Pricked ear',head,(side*.532,.053,.352),(2,0,side*16))
    def tapered(name, sections, clay):
        loft(name,pivot,[(z,w,d,x*side,y) for z,w,d,x,y in sections],clay)
    tapered('Russet rim',[(-.178,.357,.28,0,0),(.126,.35,.225,.013,0),
                          (.384,.248,.174,.075,0),(.616,.149,.116,.122,.028),
                          (.714,.075,.068,.158,.056),(.745,.027,.023,.166,.065)],coat)
    tapered('Biscuit lining',[(.024,.201,.064,.001,-.184),(.191,.245,.054,.04,-.171),
                               (.41,.173,.041,.082,-.136),(.601,.071,.029,.123,-.077),
                               (.627,.022,.016,.136,-.068)],vanilla)
    tapered('Velvet ear',[(.09,.141,.034,.018,-.221),(.204,.19,.038,.052,-.20),
                           (.389,.111,.035,.08,-.164),(.56,.027,.02,.119,-.11)],peach)
    for i,v in [(1,0),(8,.42),(17,1)]:
        pivot.rotation_euler = (rad(-6+v*14),rad(side*(8+side*6+v*(11-side*4))),rad(side*16))
        a.key(pivot,i,('rotation_euler',))


def cheeks(head, vanilla):
    # Urajiro: the cream undercoat climbs to the nose, then sweeps out to the ears.
    # Bend the top and outer lip of this single sculpted patch back into the skull.
    rings = [(-.753,.155,-.383,.233),(-.698,.466,-.419,.361),(-.557,.737,-.416,.54),
             (-.412,.941,-.285,.73),(-.295,.963,-.212,.763),(-.26,.966,-.201,.742),
             (-.214,.97,-.172,.702),(-.176,.918,-.168,.658),(-.15,.839,-.151,.621)]
    verts = []
    for j,(z,w,cy,d) in enumerate(rings):
        for k in range(64):
            x, y = w*cos(k*pi/32), sin(k*pi/32)
            sweep = exp(-((abs(x)-.74)/.28)**2)
            tip = exp(-(x/.364)**2)
            front = max(0,-y)
            reach = max(0,1-((z+.35)/.39)**2)
            depth = cy+y*d - front*(.182*tip+.122*sweep)*reach
            lift = (j/8)**3*(.144*tip+.084*sweep-.073*exp(-((abs(x)-.385)/.158)**2))
            verts.append((x,depth,z+lift))
    a.mesh('Cream cheeks',head,verts,64,vanilla)


def smile(head, dark):
    berry = matte('Watermelon', 'E47379', .5, 74)
    crease = matte('Berry crease','A5414F', .65)
    loft('Nose leather',head,[(-.322,.043,.039,0,-1.167),(-.286,.098,.081,0,-1.158),
                               (-.218,.179,.108,0,-1.126),(-.148,.178,.095,0,-1.1),
                               (-.114,.083,.056,0,-1.082)],dark)
    cord('Philtrum',head,[(0,-1.182,-.279),(0,-1.161,-.381)],.018,dark)
    mouth = node('Cheeky grin',head,(0,-1.14,-.412))
    egg('Smile',mouth,(.016,.012,-.028),(.171,.038,.087),dark,(0,-4,0))
    tongue = node('Pant',mouth,(.063,-.03,-.01),(-11,-13,0))
    egg('Tongue tip',tongue,(0,0,-.092),(.096,.047,.122),berry)
    cord('Fold',tongue,[(0,-.048,-.051,.83),(0,-.047,-.122),(0,-.04,-.179,.05)],.009,crease)
    for s in (-1,1):
        cord('Dimple',mouth,[(0,-.019,.05), (s*.102,-.012,.004), (s*.231,.045,.006),
                              (s*.335,.115,.078+s*.02,.16)],.021,dark)
    for i,v in [(1,0),(7,.29),(15,1),(17,1)]:
        tongue.scale.z = 1-.97*v
        tongue.location.y = -.03+.078*v
        tongue.rotation_euler.y = rad(-13+v*27)
        mouth.scale.z = 1-v*.6
        a.key(tongue,i,('scale','location','rotation_euler'))
        a.key(mouth,i,('scale',))


def build(head, spine, skin):
    head.delta_location.z = .128
    vanilla = matte('Rice milk','F9E5BC',.72,73)
    peach = matte('Peach velvet','DD896A',.81,58)
    dark = matte('Charred sesame','34232A',.42,72)
    egg('Neck',spine,(0,-.024,1.058),(.361,.37,.365),vanilla)
    loft('Shiba',head,[(-.708,.161,.142,0,-.211),(-.616,.501,.532,0,-.162),
                       (-.415,.83,.73,0,-.054),(-.168,1.008,.831,0,-.032),(.097,.964,.818),
                       (.354,.827,.736),(.564,.683,.611),(.727,.334,.358),(.764,.041,.032)],skin)
    cheeks(head,vanilla)
    smile(head,dark)
    for s in (-1,1):
        ear(head,s,skin,peach,vanilla)
        gaze = node('Almond',head,(s*.41,-.733,.047),(0,-s*9,s*24))
        egg('Eye',gaze,(0,-.011,0),(.114,.056,.088),a.glass)
        egg('Glint',gaze,(-.027,-.063,.032),(.02,.008,.018),a.snow)
        cord('Outer lid',gaze,[(-s*.122,-.015,-.008,.11),(-s*.023,-.034,.068,.9),
               (s*.075,-.026,.056),(s*.166,.003,.057,.08)],.019,dark)
        brow = egg('Sesame',head,(s*.343,-.707,.262+s*.047),(.132,.064,.072),
                   vanilla,(0,s*19,s*20))
        for i,v in [(1,0),(10,.5),(17,1)]:
            gaze.scale.z = 1-v*.73
            brow.rotation_euler.y = rad(s*((-6+10*s)*(1-v)-24*v))
            brow.location.z = .262+s*.047-(.061+s*.038)*v
            brow.location.y = -.707-.051*v
            a.key(gaze,i,('scale',))
            a.key(brow,i)
    tail = node('Tail',spine,(0,.335,-.066))
    cord('Cinnamon roll',tail,[(0,0,0,.46),(.155,.473,-.213,.68),(.49,.864,-.175),
          (.74,.995,.13),(.629,.912,.416,.83),(.424,.775,.421,.57)],.188,skin)
    cord('White tip',tail,[(.549,.853,.453,.66),(.393,.763,.407),(.329,.749,.258,.63),
                           (.379,.813,.142,.07)],.133,vanilla)
    for i,angle in [(1,-8),(8,9),(17,-11)]:
        tail.rotation_euler.x = rad(angle)
        a.key(tail,i,('rotation_euler',))
