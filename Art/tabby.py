"""A blue British Shorthair who pretends this was all terribly easy."""
from math import cos, sin, sqrt, pi, radians as rad
from studio import egg, node, loft, cord, matte, V
import studio as a


def ear(head, s, coat, pink):
    pivot = node('Fold' if s==1 else 'Prick',head,(s*.62,.01,.422),(3,0,21*s))
    def rings(profile):
        return [(z,w,d,s*x,y) for z,w,d,x,y in profile]
    profile=[(-.2,.323,.19,0,0),(.09,.36,.214,0,0),(.31,.273,.169,.027,.015),
             (.52,.136,.119,.103,.019),(.615,.077,.09,.151,.013),(.636,.021,.024,.157,0)]
    if s==1:
        profile[3:]=[(.46,.208,.174,.092,-.072),(.517,.15,.151,.12,-.117),(.549,.04,.04,.126,-.126)]
        loft('Flop',pivot,[(.182,.024,.014,.192,-.282),(.201,.061,.039,.192,-.294),
            (.279,.111,.061,.159,-.299),(.389,.156,.089,.117,-.265),
            (.482,.155,.114,.115,-.179),(.536,.083,.069,.103,-.128),(.546,.025,.019,.106,-.117)],coat)
    loft('Shell',pivot,rings(profile),coat)
    loft('Velvet',pivot,rings([(.027,.092,.046,-.018,-.124),(.092,.239,.072,-.012,-.155),
          (.222,.196,.086,.016,-.137),(.388,.093,.069,.084,-.104),(.503,.012,.023,.13,-.091)]),pink)
    for i,t in [(1,0),(8,.68),(17,1)]:
        pivot.rotation_euler.y=rad(s*(4+t*(17 if s==1 else 23)))
        pivot.rotation_euler.x=rad(3+14*t)
        a.key(pivot,i,('rotation_euler',))


def eye(head,s,coat,ink,amber):
    orbit = node('Almond',head,(s*.386,-.759,-.064),(0,-3*s,24*s))
    egg('Kohl',orbit,(0,0,0),(.213,.085,.167),ink)
    egg('Citrine',orbit,(0,-.02,.004),(.194,.081,.151),amber)
    look = node('Deadpan',orbit,(-.037-.016*s,-.083,-.003))
    egg('Jet',look,(0,0,0),(.065,.032,.122),a.glass)
    egg('Softbox',look,(-.017,-.031,.011),(.014,.006,.016),a.snow)
    lid = node('Heavy lid',orbit,(0,0,.018))
    egg('Lid',lid,(0,-.057,.119),(.239,.086,.119),coat)
    cord('Lid crease',lid,[(t*.205,-.125+.066*t*t,.022+.023*t*t,.08+.95*(1-t*t)**.55)
                           for t in (-1,-.87,-.65,-.4,0,.4,.65,.87,1)],.021,ink)
    for i,v in ((1,0),(7,.2),(17,1)):
        lid.location.z=.016+.013*s-.024*v
        lid.rotation_euler.y=rad(s*(5-19*v))
        look.location.x=-.034-.017*s+.031*v
        a.key(lid,i); a.key(look,i,('location',))


def tail(spine,coat,stripe):
    """One tapered mesh, alternating material slots keep each ring flush."""
    root=node('Question mark',spine,(.15,.28,-.05))
    control=[V(p) for p in [(-.07,-.12,.15),(0,0,0),(.24,.287,-.317),(.599,.496,-.394),
             (.866,.606,-.146),(.884,.623,.222),(.803,.598,.43),(.671,.541,.543),(.594,.521,.562)]]
    rings=[]
    for p,q,r,s in zip(control,control[1:],control[2:],control[3:]):
        for step in range(10):
            t=step/10
            rings.append(q + .5*t*((r-p)+t*(2*p-5*q+4*r-s+t*(3*(q-r)+s-p))))
    vertices=[]
    n=20
    for i,point in enumerate(rings):
        axis=(rings[min(len(rings)-1,i+1)]-rings[max(i-1,0)]).normalized()
        x=axis.cross(V((0,1,0))).normalized(); y=axis.cross(x)
        radius=.126-.00044*i
        if i>=53: radius*=sqrt(max(.001,1-((i-53)/6.03)**2))
        for k in range(n):
            theta=2*pi*k/n
            vertices.append(point+radius*(x*cos(theta)+y*sin(theta)))
    mesh=a.mesh('Ringtail',root,vertices,n,coat,1).data
    mesh.materials.append(stripe)
    for f in mesh.polygons:
        j=(f.index-1)//n
        if 14<=j<17 or 22<=j<25 or 30<=j<34 or 39<=j<44 or j>=50:
            f.material_index=1
    for i,v in ((1,0),(9,.45),(17,1)):
        root.rotation_euler.x=rad(3-46*v)
        root.rotation_euler.z=rad(5+11*v)
        a.key(root,i,('rotation_euler',))


def build(head,spine,skin):
    coat=skin
    cheek=matte('Cloud grey','D8DCE1',.71,82)
    stripe=matte('Slate blue','445774',.75,74)
    pink=matte('Suede','D38D88',.68,91)
    nose=matte('Rosewood','BD6E74',.48,80)
    ink=matte('Charcoal','283144',.45)
    amber=matte('Citrine','D7D667',.28)
    egg('Scruff',spine,(0,-.007,1.073),(.38,.401,.485),coat)
    head.delta_location.z=.177
    loft('Blue shorthair',head,[(-.816,.128,.152,0,-.06),(-.774,.461,.463,0,-.064),
         (-.582,.921,.729,0,-.044),(-.327,1.067,.854,0,-.018),(-.07,1.008,.839),
         (.183,.935,.832),(.47,.796,.749),(.683,.58,.561),(.77,.326,.34),(.8,.057,.064)],coat)
    for s in (-1,1):
        ear(head,s,coat,pink)
        eye(head,s,coat,ink,amber)
        brow=node('Sceptical brow',head,(s*.377,-.737,.203),(0,0,s*22))
        cord('Brow',brow,[(s*x,-.035+.8*x*x,z,w) for x,z,w in
             [(-.137,0,.11),(-.067,.018,.98),(.043,.015,.86),(.116,-.008,.09)]],.029,stripe)
        for i,t in ((1,0),(17,1)):
            brow.rotation_euler.y=rad(s*(8-27*t)); brow.location.z=.207-.052*t+.023*s
            a.key(brow,i)
        # Painted bars wrap from the cheek into the temple.
        for j in range(2):
            cord('Mackerel',head,[(s*x,y,z-j*.164,r) for x,y,z,r in [(.683,-.622,-.223,.02),
                 (.781,-.553,-.184,.64),(.931,-.348,-.126,1.02),(.977,-.16,-.104,.12)]],.045,stripe)
        pad=node('Whisker pad',head,(s*.194,-.815,-.34),(0,0,s*14))
        egg('Milk',pad,(0,0,0),(.346,.19,.224),cheek)
        for x,z in [(.092,-.004),(.175,.033),(.156,-.055)]:
            y=-.19*sqrt(1-(x/.346)**2-(z/.224)**2)
            egg('Follicle',pad,(s*x,y,z),(.013,.009,.013),stripe)
        for j in range(2):
            cord('Whisker',head,[(s*x,y,z+j*dz,w) for x,y,z,dz,w in
                 [(.425,-.876,-.32,-.071,.19),(.606,-.88,-.297,-.112,1),(.829,-.84,-.258,-.164,.79),
                  (1.076-j*.045,-.729,-.221,-.217,.035)]],.012,ink)
        grin=cord('Pout',head,[(s*x,y,z,w) for x,y,z,w in [(0,-1.023,-.348,.81),
              (.067,-1.018,-.404,1),(.145,-1.008,-.413,.91),(.215,-.999,-.39,.06)]],.017,ink)
        for i,t in ((1,0),(17,1)):
            grin.scale=(1-.37*t,1,1+.078*t);a.key(grin,i,('scale',))
    for j in (-1,0,1):
        cord('Forehead blaze',head,[(x*j,y+j*j*zoff,z+abs(j)*.083,r) for x,y,z,zoff,r in
             [(.147,-.815,.194,.049,.04),(.175,-.788,.312,.063,.63),(.212,-.727,.459,.093,1),
              (.239,-.618,.581,.122,.84),(.221,-.465,.697,.158,.27)]],.064,stripe)
    cord('Cleft',head,[(0,-1.019,-.256),(0,-1.023,-.353)],.013,ink)
    loft('Nose',head,[(-.324,.026,.035,0,-.959),(-.29,.066,.071,0,-.962),
         (-.215,.14,.092,0,-.951),(-.173,.084,.058,0,-.94),(-.165,.021,.031,0,-.936)],nose)
    tail(spine,coat,stripe)
