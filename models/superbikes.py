"""Blender 4.5: blender -b -t 4 -P models/superbikes.py [-- preview].
Dimensions in metres. Construction coordinates are forward, left, up.
"""
import bpy, bmesh, sys
from pathlib import Path
from math import sin,cos,pi,tau
from mathutils import Vector as V
ROOT=Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.render.engine='CYCLES'
scene.cycles.samples=3
scene.cycles.use_denoising=True
scene.render.resolution_x=1080
scene.render.resolution_y=760
scene.render.resolution_percentage=100
scene.world=bpy.data.worlds.new('Studio')
scene.world.color=(.3,.34,.4)
def xyz(v):return V((v[1],-v[0],v[2]))
def material(name,h,met=0,rough=.32,light=0):
 m=bpy.data.materials.new(name)
 m.use_nodes=True
 p=m.node_tree.nodes.get('Principled BSDF')
 col=tuple((int(h[i:i+2],16)/255)**2.2 for i in (0,2,4))+(1,)
 m.diffuse_color=col
 for k,v in [('Base Color',col),('Metallic',met),('Roughness',rough),('Emission Color',col),('Emission Strength',light)]:
  p.inputs[k].default_value=v
 return m
rub=material('Corsa rubber','202128',0,.69)
dark=material('Graphite','323642',.64)
carbon=material('Black weave','141621',.22)
alloy=material('Alloy','bcc6d1',.84,.22)
gold=material('TiN','e5a541',.65,.19)
bronze=material('Engine','907367',.68)
seat=material('Saddle','191924',0,.64)
visor=material('Iridium','135374',.73,.105)
glass=material('Smoke','253749',.54,.09)
red=material('Caliper','e92c23',.27)
white=material('Ivory','f4f7ff',.2)
led=material('Daylight','cdfeff',.1,.14,3)
tail=material('Taillight','ff1124',0,.24,3)
def start():
 global verts,faces,mats,smooth
 verts=[];faces=[];mats=[];smooth=[]
def face(indices,m,s=False):
 faces.append(indices);mats.append(m);smooth.append(s)
def skin(rows,m,s=False,loop=False,caps=True):
 off=len(verts); n=len(rows[0])
 for row in rows:verts.extend(row)
 for i in range(len(rows)-int(not loop)):
  for j in range(n):
   a=off+i*n;b=off+((i+1)%len(rows))*n;k=(j+1)%n
   face((a+j,a+k,b+k,b+j),m,s)
 if caps and not loop:
  face(tuple(range(off,off+n)),m);face(tuple(range(len(verts)-n,len(verts))),m)
def finish(name,origin=(0,0,0)):
 mesh=bpy.data.meshes.new(name)
 mesh.from_pydata([xyz(p)-xyz(origin) for p in verts],[],faces)
 table=list(dict.fromkeys(mats))
 for m in table:mesh.materials.append(m)
 for p,m,s in zip(mesh.polygons,mats,smooth):p.material_index=table.index(m);p.use_smooth=s
 bm=bmesh.new();bm.from_mesh(mesh);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(mesh);bm.free()
 obj=bpy.data.objects.new(name,mesh);collection.objects.link(obj)
 obj.location=xyz(origin);obj.parent=root
 start()
 return obj
def tube(a,b,r,m,r2=None,n=10):
 d=(V(b)-V(a)).normalized();u=d.orthogonal().normalized();v=d.cross(u)
 skin([[V(p)+(cos(t*tau/n)*u+sin(t*tau/n)*v)*w for t in range(n)] for p,w in [(a,r),(b,r if r2 is None else r2)]],m,True)
def line(pts,r,m):
 for a,b in zip(pts,pts[1:]):tube(a,b,r,m,n=7)
def ball(p,size,m,n=16):
 skin([[(p[0]+size[0]*cos(t*tau/n)*sin(q),p[1]+size[1]*sin(t*tau/n)*sin(q),p[2]+size[2]*cos(q)) for t in range(n)] for q in [.015+(pi-.03)*i/(n//2) for i in range(n//2+1)]],m,True)
def panel(points,y,m,w=.014):
 skin([[(x,y+dy,z) for x,z in points] for dy in (-w,w)],m)
def shell(sections,m,soft=False):
 # nose-to-tail stations, width, bottom and crown
 skin([[(x,w*u,lo+(hi-lo)*v) for u,v in [(0,0),(.68,.05),(1,.44),(.91,.73),(.56,.96),(0,1),(-.56,.96),(-.91,.73),(-1,.44),(-.68,.05)]] for x,w,lo,hi in sections],m,soft)
def ring(x,y,z,r,profile,m,N=48):
 skin([[(x+(r+dr)*cos(i*tau/N),y+a,z+(r+dr)*sin(i*tau/N)) for a,dr in profile] for i in range(N)],m,True,True)
def wheel(x,front):
 R=.304 if front else .324
 w=.061 if front else .098
 ring(x,0,R,R,[(-w,.224-R),(-w,-.042),(-.74*w,-.016),(-.35*w,-.003),(0,0),(.35*w,-.003),(.74*w,-.016),(w,-.042),(w,.224-R)],rub,64)
 ring(x,0,R,.216,[(-w,-.012),(-w,.011),(w,.011),(w,-.012)],dark)
 tube((x,-w,R),(x,w,R),.044,alloy,n=20)
 for i in range(spokes):
  t=i*tau/spokes
  for k in [-1,1]:
   tube((x+.035*cos(t),0,R+.035*sin(t)),(x+.213*cos(t+.14*k+.15),k*.023,R+.213*sin(t+.14*k+.15)),.016,rim,.009,7)
 for s in [-1,1]:
  ring(x,s*w,R,.221,[(-.003,-.004),(-.003,.004),(.003,.004),(.003,-.004)],accent)
  if front or s<0:
   y=s*(w+.005); rr=.155 if front else .115
   ring(x,y,R,rr,[(-.003,-.04),(-.003,0),(.003,0),(.003,-.04)],alloy)
   for i in range(24):
    t=tau*i/24
    if i%4==0:
     tube((x,y,R),(x+(rr-.03)*cos(t),y,R+(rr-.03)*sin(t)),.011,dark,.016,6)
    a=x+(rr-.014)*cos(t);b=R+(rr-.014)*sin(t)
    tube((a,y,b),(a,y+s*.004,b),.005,carbon,n=6)
  else:
   ring(x,s*(w+.005),R,.124,[(-.004,-.025),(-.004,0),(.004,0),(.004,-.025)],bronze)
 finish('RotorFront' if front else 'RotorRear',(x,0,R))
black=material('Satin ABS','0a0e14',.18,.45)
pearl=material('Backlit markings','eafaff',0,.34,.46)
hot=material('Vermilion','ff3428',0,.36,1.1)
acrylic=material('Optical acrylic','97c3db',.16,.16)
acrylic.node_tree.nodes.get('Principled BSDF').inputs['Alpha'].default_value=.14
acrylic.diffuse_color=(.25,.55,.78,.14)
def stamp(text,p,size,m):
 # Form the markings as actual strokes in the plane of the dial.
 curve=bpy.data.curves.new('Scale lettering','FONT')
 curve.body=text;curve.align_x='CENTER';curve.align_y='CENTER'
 curve.size=size;curve.resolution_u=2;curve.offset=.00012
 obj=bpy.data.objects.new('Graduations',curve);collection.objects.link(obj)
 mesh=bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
 first=len(verts)
 for q in mesh.vertices:verts.append(p+right*q.co.x+vertical*q.co.y)
 for poly in mesh.polygons:face(tuple(first+i for i in poly.vertices),m)
 bpy.data.objects.remove(obj,do_unlink=True);bpy.data.meshes.remove(mesh);bpy.data.curves.remove(curve)
specs=[('h2r','454d57','51f115',.728,5),('s1000rr','f4f7ff','1b76f5',.72,7),('panigale','eb101b','ffb221',.735,3),('hayabusa','252433','f38335',.756,6)]
for k,(code,hue,trim,F,spokes) in enumerate(specs):
 collection=bpy.data.collections.new(code);scene.collection.children.link(collection)
 root=bpy.data.objects.new(code,None);collection.objects.link(root)
 paint=material('Mat_Paint',hue,.48,.18);accent=material('Race trim',trim,.34,.22)
 rim=gold if k==2 else dark
 start();wheel(F,True);wheel(-F,False)
 # Fairing geometry, fuel tank and subframe
 long=k==3
 shell([(-.43,.096,.28,.54),(-.23,.17,.155,.65),(.23,.195,.155,.76),(.43,.14,.33,.82)],carbon)
 shell([(-.25,.095,.71,.79),(-.12,.16,.66,.91),(.04,.207,.64,.99),(.19,.19,.74,1.00),(.34,.104,.8,.93)],paint,True)
 # Recessed filler cap and longitudinal paint stripes run over the tank.
 for z,r,h,m in [(.991,.072,.011,black),(1.002,.067,.003,alloy),(1.005,.05,.002,rub),(1.007,.046,.003,dark),(1.010,.035,.002,black)]:
  tube((.103,0,z),(.103,0,z+h),r,m,n=48)
 for i in range(8):
  a=i*pi/4
  x=.103+.058*cos(a);y=.058*sin(a)
  tube((x,y,1.005),(x,y,1.006),.0045,carbon,n=6)
  tube((x,y,1.006),(x,y,1.007),.002,alloy,n=6)
 skin([[(x,y,z) for x,y in [(.083,-.016),(.128,-.016),(.136,-.009),(.136,.009),(.128,.016),(.083,.016)]] for z in [1.012,1.017]],alloy)
 line([(.095,0,1.017),(.114,0,1.017)],.002,black)
 for side in [-1,1]:
  for off,width,m in [(0,.015,accent),(.021,.005,white)]:
   skin([[(x,side*(w+off+t),z-2*t*.1+d) for t,d in [(0,0),(width,0),(width,.002),(0,.002)]] for x,w,z in [(-.047,.072,.944),(.04,.083,.986),(.112,.085,.993),(.191,.075,.993),(.29,.052,.957)]],m)
 finish('FuelCap')
 shell([(-.64,.14,.817,.86),(-.51,.156,.727,.827),(-.33,.137,.70,.789),(-.14,.087,.735,.794)],seat,True)
 tip=[-.97,-.93,-.88,-1.045][k]
 H=[.977,.956,.951,.891][k]
 shell([(tip,.055,H-.044,H),(tip+.16,.158,H-.128,H+(.066 if long else .01)),(-.59,.142,.731,.883),(-.34,.106,.66,.752)],paint,long)
 shell([(tip+.025,.056,H-.071,H-.042),(-.68,.12,.743,.8),(-.38,.083,.643,.74)],carbon)
 for s in (-1,1):
  line([(tip-.005,s*.01,H-.025),(tip,s*.054,H-.012),(tip+.125,s*.144,H-.047)],.013,tail)
 finish('Tail')
 # Engine cases and trellis
 for s in (-1,1):
  for x,z,r in [(-.107,.431,.121),(.046,.36,.083),(-.226,.504,.054)]:
   tube((x,0,z),(x,s*.173,z),r,dark,n=24)
   tube((x,s*.174,z),(x,s*.188,z),r*.83,bronze,n=24)
   tube((x,s*.189,z),(x,s*.193,z),r*.56,dark,n=20)
   for j in range(8):
    a=x+r*.75*cos(j*pi/4);b=z+r*.75*sin(j*pi/4)
    tube((a,s*.184,b),(a,s*.194,b),.006,alloy,n=6)
  y=s*.153
  line([(-.69,y*.66,.821),(-.32,y,.533),(-.107,y,.69),(.102,y,.528),(.255,y,.817),(-.32,y,.533),(-.49,y*.8,.73)],.017,accent if k==0 else dark)
  line([(-.32,y,.533),(-.243,y,.39),(-.072,y,.674)],.023,dark)
  panel([(-F-.037,.29),(-F-.028,.363),(-.26,.515),(-.19,.415)],s*.125,dark,.022)
  line([(-F,s*.145,.327),(-.32,s*.145,.439)],.009,alloy)
  tube((-F,s*.15,.324),(-F,s*.163,.324),.027,alloy,n=6)
  tube((-.32,s*.12,.351),(-.32,s*.241,.351),.014,alloy)
  # inverted forks, calipers, brake lines, controls
  a=(F,s*.093,.304);b=(F-.155,s*.093,.686);c=(F-.274,s*.093,.966)
  tube(a,b,.022,alloy);tube(b,c,.029,gold);tube(a,(F-.039,s*.093,.408),.031,dark)
  tube((F,s*.097,.304),(F,s*.132,.304),.019,alloy,n=8)
  line([(F-.118,s*.109,.36),(F-.19,s*.117,.59),(.365,s*.15,.91)],.005,carbon)
  panel([(F-.16,.32),(F-.124,.31),(F-.075,.413),(F-.128,.443)],s*.081,red if k!=3 else gold,.025)
  # recessed exhausts
  if k==3 or s<0:
   e=-.525 if k==2 else -.81
   line([(.225,s*.109,.238),(.035,s*.141,.15),(-.267,s*.169,.202)],.04,bronze)
   tube((-.275,s*.168,.202),(e,s*.211,.43),.055,alloy if k in (0,3) else dark,.083,12)
   tube((e,s*.211,.43),(e-.05,s*.211,.451),.078,carbon,.059,12)
   tube((e-.049,s*.211,.451),(e-.054,s*.211,.454),.05,alloy,n=16)
   tube((e-.054,s*.211,.454),(e-.058,s*.211,.456),.039,carbon,n=16)
 line([(-F,.112,.446),(-.224,.112,.477),(-.224,.112,.367),(-F,.112,.204)],.009,bronze)
 finish('Chassis')
 # Sculpted side ducts and swept belly pan
 nose=[.959,.933,.977,1.006][k]; peak=[.96,.963,.923,.897][k]
 shell([(-.34,.081,.185,.22),(-.11,.177,.134,.305),(.271,.197,.143,.443),(.372,.139,.316,.552)],paint)
 # Frontal bodywork. Project the lens contours onto a swept nose.
 finish('LowerCowl')
 N=[.943,.914,.946,1.016][k]
 rake=[.89,.64,.85,.72][k]
 def lip(u,z,d=0):
  return (N-rake*abs(u)**1.16+(.92-z)*.19+d,u,z)
 def plate(contour,m,d=0,th=.012):
  skin([[lip(u,z,dep) for u,z in contour] for dep in [d-th,d]],m)
 def strip(contour,m,d,r):
  path=[lip(u,z,d) for u,z in contour]
  line(path,r,m)
  for pt in path:ball(pt,(r,r,r),m,8)
 def projector(y,z,r):
  a=V(lip(y,z,.011))
  v=V((1,y*2.3,-.05)).normalized()
  for i,j,w,m in [(-.012,.014,1.16,carbon),(.014,.02,1,alloy),(.02,.024,.86,glass),(.024,.028,.64,led)]:
   tube(a+i*v,a+j*v,r*w,m,n=24)
  ball(a+.029*v,(r*.32,r*.46,r*.46),white,16)
 shell([(.18,.146,.458,.686),(.337,.229,.376,.83),(.514,.264,.573,.963),(.648,.257,.676,.989),(.76,.187,.712 if k==3 else .766,.981),(N-.008,.029,.806,.951)],paint,long)
 shell([(.416,.204,.545,.687),(.66,.232,.662,.817),(.838,.135,.744,.819),(N,.036,.799,.833)],carbon)
 for s in [-1,1]:
  def cheek(pts,m,d=.01,t=.019):
   plate([(s*y,z) for y,z in pts],m,d,t)
  def light(pts,m=led,d=.041,r=.007):
   strip([(s*y,z) for y,z in pts],m,d,r)
  cheek([(0,.815),(.157,.731),(.253,.814),(.242,.963),(.132,1.013),(0,.962)],paint,.003,.061)
  cheek([(.105,.766),(.245,.804),(.211,.711),(.138,.746),(.06,.819)],carbon,.012)
  # Chiselled upper brow and lower air scoop
  cheek([(.038,.931),(.214,.959),(.15,1.012),(.055,.983)],paint,.018)
  if k==0:
   cheek([(.047,.835),(.094,.943),(.251,.965),(.21,.831),(.13,.787)],carbon,.024)
   cheek([(.082,.864),(.192,.924),(.214,.911),(.14,.827)],dark,.029)
   light([(.071,.849),(.132,.898),(.222,.941)],accent,.038,.009)
   light([(.101,.852),(.169,.879)],led,.04,.005)
   for j in range(3):
    light([(.145+j*.022,.814+j*.01),(.189+j*.019,.839+j*.01)],alloy,.033,.003)
  elif k==1:
   cheek([(.044,.86),(.102,.921),(.234,.952),(.219,.849),(.183,.821),(.068,.819)],carbon,.024)
   projector(s*.146,.875,.038)
   light([(.062,.871),(.083,.834),(.173,.834),(.209,.861),(.219,.908)])
   light([(.067,.903),(.172,.928),(.222,.953)],white,.045,.004)
   cheek([(.158,.993),(.219,.969),(.216,.95),(.154,.979)],accent,.032)
   cheek([(.16,.969),(.223,.945),(.22,.932),(.156,.958)],red,.034)
  elif k==2:
   cheek([(.016,.852),(.097,.919),(.234,.956),(.2,.829),(.094,.806)],carbon,.024)
   projector(s*.126,.854,.025)
   light([(.03,.864),(.086,.909),(.189,.93),(.225,.951)],led,.043,.009)
   light([(.038,.849),(.087,.886),(.152,.904)],white,.042,.004)
   cheek([(.008,.858),(.089,.811),(.166,.813),(.101,.782)],paint,.038)
  else:
   cheek([(.102,.799),(.124,.946),(.205,.97),(.227,.903),(.193,.822),(.154,.781)],carbon,.026)
   light([(.139,.805),(.18,.837),(.204,.904),(.196,.95)],led,.043,.008)
   light([(.131,.83),(.163,.87),(.173,.921)],accent,.041,.005)
   for j in range(4):
    light([(.123,.847+j*.019),(.147,.861+j*.019)],dark,.04,.005)
  # Side chines continue the mask into the shoulders
  skin([[lip(s*.224,.935),lip(s*.244,.886),lip(s*.213,.76)],
        [(.598,s*.244,.983),(.568,s*.272,.864),(.481,s*.234,.636)],
        [(.304,s*.182,.847),(.301,s*.244,.782),(.22,s*.217,.584)]],paint,long)
  line([(.30,s*.19,.831),(.568,s*.26,.946),lip(s*.225,.951,.015)],.006,accent if k!=2 else dark)
  line([(.436,s*.242,.66),(.562,s*.265,.753),lip(s*.239,.835,.018)],.008,carbon)
  # Fender strakes and axle caps
  panel([(F-.112,.54),(F-.06,.387),(F-.033,.369),(F+.024,.618),(F-.103,.617)],s*.078,paint,.006)
  line([(F-.087,s*.086,.543),(F-.051,s*.087,.422)],.005,accent)
  tube((F,s*.119,.304),(F,s*.14,.304),.011,gold,n=8)
 if k==0:
  plate([(-.081,.929),(0,.948),(.081,.929),(.056,.838),(0,.788),(-.056,.838)],carbon,.035)
  projector(0,.869,.05)
  strip([(-.072,.929),(0,.95),(.072,.929)],alloy,.048,.005)
 elif k==1:
  plate([(-.072,.962),(.072,.962),(.049,.886),(0,.846),(-.049,.886)],carbon,.034)
  for j in range(-3,4):strip([(j*.016,.946),(j*.011,.89)],dark,.043,.003)
 elif k==2:
  plate([(-.079,.927),(0,.951),(.079,.927),(0,.83)],paint,.039)
  plate([(-.025,.927),(.025,.927),(0,.894)],white,.046)
 else:
  plate([(-.082,.961),(0,1.017),(.082,.961),(.075,.852),(0,.755),(-.075,.852)],carbon,.033)
  projector(0,.918,.058);projector(0,.815,.028)
  for s in [-1,1]:strip([(s*.061,.961),(s*.079,.915),(s*.057,.853),(0,.76)],alloy,.051,.005)
 finish('Mask')
 # Moulded acrylic double bubble: a single curved optical surface and a separate rubber lip.
 crest=[1.271,1.262,1.249,1.292][k]
 w=[.225,.220,.217,.239][k]
 arc=[(.328,w,crest),(.354,w+.001,crest-.003),(.414,w,crest-.028),(.548,w-.012,1.181),(.673,.18,1.108),(.777,.147,1.042),(N-.05,.099,.994)]
 def bubble(x,b,h,t):
  return V((x+.045*t*t,b*t,.98+(h-.98)*(1-t*t)**.60))
 for x,b,h in arc:
  verts.extend([bubble(x,b,h,j/24) for j in range(-24,25)])
 for j in range(len(arc)-1):
  for i in range(48):
   a=j*49+i
   face((a,a+1,a+50,a+49),acrylic,True)
 finish('Windscreen')
 edge=[bubble(*arc[0],i/32) for i in range(-32,33)]
 line(edge,.0031,rub)
 line([p+V((-.001,0,.0024)) for p in edge],.0009,alloy)
 for s in [-1,1]:
  # Stepped return around inner fairing and screen mounting bosses.
  skin([[(x+.042,s*(b-.018),.932),(x+.043,s*(b-.014),.998),(x+.037,s*(b+.016),1.015),(x+.04,s*(b+.052),.964),(x+.04,s*(b+.041),.882)] for x,b,h in arc[:-1]],paint)
  line([bubble(x,b,h,s*.997) for x,b,h in arc[:-1]],.008,carbon)
  for x,b,h in arc[:5]:
   p=bubble(x,b,h,s*.987)
   tube(p,p+V((-.008,s*.007,.009)),.009,dark,n=14)
   tube(p+V((-.008,s*.007,.009)),p+V((-.009,s*.008,.01)),.005,alloy,n=6)
  # Inner baffles close the space below the gauges.
  skin([[(x,s*b,z) for b,z in row] for x,row in [
   (.381,[(.144,.912),(.177,.989),(.21,.998),(.213,.912)]),
   (.413,[(.125,.915),(.173,1.06),(.205,1.017),(.245,.895)]),
   (.574,[(.085,.928),(.151,1.103),(.209,1.011),(.233,.915)]),
   (.72,[(.033,.92),(.116,1.023),(.172,.998),(.18,.90)])]],carbon)
  for j in range(5):
   line([(.388+j*.014,s*.2,1.012+j*.004),(.397+j*.014,s*.181,1.011+j*.009)],.003,dark)
  line([(.554,s*.207,.985),(.498,s*.308,1.094),(.453,s*.389,1.141)],.019,carbon)
  tube((.49,s*.302,1.083),(.46,s*.37,1.132),.014,dark)
  ball((.543,s*.215,1.00),(.051,.032,.025),rub)
  ball((.459,s*.43,1.149),(.044,.111,.057),dark,24)
  ball((.424,s*.43,1.149),(.025,.095,.044),visor,24)
  line([(.482,s*.499,1.144),(.488,s*.443,1.122),(.476,s*.375,1.121)],.006,accent)
 for s in (-1,1):
  y=s*.212
  if long:
   panel([(-.147,.245),(-.09,.633),(.236,.821),(.467,.74),(.389,.417),(.244,.231)],y,paint,.019)
   for i in range(3):
    x=.135+i*.078
    panel([(x,.67),(x+.053,.685),(x-.036,.366),(x-.024,.523)],s*.258,carbon)
   panel([(-.2,.247),(.237,.194),(.363,.374),(.105,.292)],s*.242,accent)
  elif k==2:
   panel([(-.17,.29),(.133,.695),(.45,.803),(.296,.41),(.215,.216)],y,paint,.025)
   panel([(-.077,.366),(.253,.648),(.178,.472)],s*.248,carbon)
   panel([(.106,.65),(.342,.791),(.288,.679)],s*.255,carbon)
   panel([(-.205,.207),(.153,.201),(.264,.285)],s*.212,white)
  elif k==1:
   panel([(-.1,.633),(.436,.83),(.244,.448),(.026,.296),(.129,.549)],y,paint,.023)
   panel([(-.182,.21),(.172,.234),(.401,.698),(.066,.336)],s*.236,accent)
   panel([(-.125,.19),(.168,.217),(.231,.322)],s*.25,red)
   for i in range(3):
    x=.053*i
    panel([(x,.578),(x+.057,.599),(x+.177,.723)],s*.246,dark)
  else:
   panel([(-.12,.366),(.12,.593),(.462,.745),(.247,.271),(.077,.228),(.224,.533)],y,paint,.024)
   panel([(-.18,.195),(.203,.21),(.341,.423),(.129,.259)],s*.224,accent)
   panel([(.025,.653),(.452,.811),(.224,.647)],s*.239,accent)
  if not long:
   for i in range([2,1,2][k]):
    w=[.395,.318,.361][k];z=.82-i*.093
    skin([[(.531,s*.189,z-.021),(.812,s*.124,z+.03),(.802,s*.132,z+.046),(.522,s*.191,z+.008)],[(.437,s*w,z+.012),(.593,s*w,z+.034),(.609,s*w,z+.041),(.441,s*w,z+.027)]],carbon)
    line([(.437,s*w,z+.012),(.593,s*w,z+.034),(.59,s*w,z+.068)],.007,accent if k==0 else dark)
 # Front fender
 skin([[(F+r*cos(t),y,.304+r*sin(t)) for y,r in [(-.082,.317),(-.052,.344),(0,.348),(.052,.344),(.082,.317),(.075,.311),(0,.327),(-.075,.311)]] for t in [.57+i*.125 for i in range(17)]],paint,True)
 finish('Fairings')

 # Local instrument axes. The actual LCD surface is UV mapped here, including garage and exterior views.
 normal=V((-.9063078,0,.4226183));vertical=V((.4226183,0,.9063078));right=V((0,-1,0))
 ref=V((.429,0,1.062))
 def on(u,v,d=0):return ref+u*right+v*vertical+d*normal
 def slab(u,v,d,width,height,depth,m,cut=.008):
  w=width/2;h=height/2
  skin([[on(u+a,v+b,d+t) for a,b in [(-w+cut,-h),(w-cut,-h),(w,-h+cut),(w,h-cut),(w-cut,h),(-w+cut,h),(-w,h-cut),(-w,-h+cut)]] for t in (-depth/2,depth/2)],m)
 def stud(u,v,d):
  tube(on(u,v,d),on(u,v,d+.003),.0042,alloy,n=12)
  tube(on(u,v,d+.003),on(u,v,d+.0036),.002,carbon,n=6)
 def rim(u,v,r,start,end,m):
  skin([[on(u+sin(j*tau/64)*rr,v+cos(j*tau/64)*rr,d) for rr,d in [(r-.002,start),(r,start),(r,end),(r-.002,end)]] for j in range(64)],m,True,True)
 def gauge(u,v,r,rev):
  tube(on(u,v,-.059),on(u,v,.003),r+.008,carbon,n=64)
  tube(on(u,v,.002),on(u,v,.007),r+.004,dark,n=64)
  tube(on(u,v,.007),on(u,v,.009),r,black,n=64)
  rim(u,v,r+.003,.006,.018,alloy)
  rim(u,v,r+.005,.004,.015,carbon)
  rim(u,v,r-.001,.009,.012,accent)
  for j in range(81):
   a=(-.75+j*1.5/80)*pi
   t=sin(a);b=cos(a);x=r*(.76 if j%10==0 else .828 if j%5==0 else .88)
   tube(on(u+t*x,v+b*x,.010),on(u+t*r*.94,v+b*r*.94,.010),.0013 if j%10==0 else .00059,hot if rev and j>=68 else pearl,n=5)
   if j%10==0:
    label=str(j//5 if rev else j*4)
    stamp(label,on(u+t*r*.635,v+b*r*.635,.011),.0135 if rev else .011,pearl)
  stamp('x1000' if rev else 'km/h',on(u,v-r*.38,.011),.009,pearl)
  tube(on(u,v,.01),on(u,v,.021),.009,alloy,n=20)
  tube(on(u,v,.021),on(u,v,.022),.006,rub,n=20)
  finish('TachCase' if rev else 'SpeedCase')
  p=on(u,v,.016)
  tube(p-vertical*.015,p+vertical*(r*.87),.0031,hot,.0009,8)
  finish('TachNeedle' if rev else 'SpeedNeedle',p)
 # Distinct cowl and bezels for each rider position.
 u,v,W,H=[(.082,0,.148,.103),(0,.003,.262,.128),(0,.003,.243,.119),(0,-.008,.106,.086)][k]
 slab(0,-.007,-.041,.341 if k in [0,3] else W+.055,.166 if k!=2 else .153,.061,carbon,.029)
 slab(u,v,-.007,W+.025,H+.024,.022,dark,.012)
 slab(u,v,.005,W+.012,H+.012,.008,black,.006)
 slab(u,v,.0095,W+.004,H+.004,.002,alloy,.002)
 for s in [-1,1]:
  for sign in [-1,1]:stud(u+s*(W/2+.008),v+sign*(H/2-.007),.005)
  tube(on(.1*s,-.066,-.032),(.341,.102*s,.932),.012,dark)
 if k!=3:
  for j in range(11):
   a=u+(j-5)*min(.018,W/12)
   tube(on(a,v+H/2+.015,-.017),on(a,v+H/2+.015,.002),.004,hot if j>=9 else accent,n=10)
 if k in [1,2]:
  slab(0,v+H/2+.023,.002,W+.031,.006,.035,carbon,.002)
  stamp('S  1000  RR' if k==1 else 'PANIGALE   V4',on(0,v-H/2-.008,.012),.008,pearl)
 finish('Instruments')
 verts.extend([on(u+W*a,v+H*b,.012) for a,b in [(-.5,-.5),(.5,-.5),(.5,.5),(-.5,.5)]])
 face((0,1,2,3),black)
 screen=finish('LCD')
 uv=screen.data.uv_layers.new(name='Display')
 for loop in screen.data.loops:
  uv.data[loop.index].uv=[(0,0),(1,0),(1,1),(0,1)][loop.vertex_index]
 if k==0:gauge(-.081,.004,.078,True)
 if k==3:
  gauge(-.123,.007,.061,True);gauge(.123,.007,.061,False)
  for i in range(5):
   tube(on((i-2)*.017,.049,-.016),on((i-2)*.017,.049,.004),.004,accent,n=12)
  finish('PilotLights')
 # Forged upper bridge, clip-on mounts, preload adjusters and ignition.
 def cap(x,y,z,r,h,m,n=32):
  tube((x,y,z),(x,y,z+h),r,m,n=n)
 def bolt(x,y,z,r=.006):
  cap(x,y,z,r,.0035,alloy,12)
  cap(x,y,z+.0035,r*.54,.0006,black,6)
 def bridge(path,z,h,m):
  skin([[(x,y,a) for x,y in path] for a in (z,z+h)],m)
 for s in [-1,1]:
  for z,h,m,shrink in [(.936,.026,dark,0),(.962,.004,alloy,.001),(.966,.002,carbon,.003)]:
   bridge([(x,s*y) for x,y in [(.277+shrink,0),(.252+shrink,.089),(.263,.134-shrink),(.295,.151-shrink),(.36-shrink,.125),(.37-shrink,.077),(.343-shrink,.034),(.343-shrink,0)]],z,h,m)
  bridge([(x,s*y) for x,y in [(.28,.042),(.276,.077),(.292,.068),(.32,.045)]],.968,.001,black)
  line([(.273,s*.084,.969),(.278,s*.038,.969),(.3,s*.019,.969)],.0016,alloy)
  bolt(.269,s*.112,.968);bolt(.344,s*.138,.964)
  y=s*.104
  for r,z,h,m,n in [(.041,.959,.013,dark,36),(.035,.972,.005,alloy,36),(.031,.977,.002,black,36),(.028,.979,.004,gold,32),(.021,.983,.002,carbon,36),(.017,.985,.006,alloy,6),(.011,.991,.004,accent,18),(.007,.995,.002,dark,16)]:
   cap(.312,y,z,r,h,m,n)
  for i in range(16):
   a=i*pi/8
   cap(.312+cos(a)*.025,y+sin(a)*.025,.983,.0015,.0009,black,6)
  line([(.307,y-.002,.997),(.317,y+.002,.997)],.00085,black)
  # Flexible brake hoses, cable clips and adjuster wheels
  for j in range(2):
   line([(.32,s*.205,.933-j*.008),(.272,s*.166,.938-j*.01),(.257,s*.097,.932-j*.009),(.272,s*.037,.948-j*.01),(.362,s*.021,.947-j*.01)],.0046,black)
  tube((.322,y,.941),(.342,s*.198,.949),.017,alloy)
  tube((.324,s*.155,.95),(.337,s*.193,.954),.022,carbon,n=16)
  bolt(.332,s*.18,.973)
  cap(.38,s*.225,.958,.012,.01,red if s<0 else gold,16)
  bolt(.38,s*.225,.968)
 for z,r,h,m,n in [(.965,.033,.006,alloy,32),(.971,.028,.009,black,24),(.98,.023,.003,alloy,6),(.983,.014,.004,dark,24),(.987,.01,.002,black,20)]:
  cap(.304,0,z,r,h,m,n)
 # Key barrel behind the steering stem and a red key tag.
 cap(.36,0,.943,.029,.052,carbon)
 cap(.36,0,.995,.024,.004,alloy)
 cap(.36,0,.999,.016,.001,black)
 bridge([(.357,-.009),(.363,-.009),(.363,.009),(.357,.009)],1,.018,alloy)
 bridge([(.355,-.018),(.366,-.018),(.366,.018),(.355,.018)],1.014,.018,rub)
 line([(.36,.012,1.026),(.349,.028,1.019),(.337,.026,1.01),(.35,.008,1.025)],.0016,alloy)
 skin([[V((x,y,z))+V((0,a,b)) for a,b in [(-.01,0),(.01,0),(.01,.002),(-.01,.002)]] for x,y,z in [(.345,.027,1.012),(.304,.05,.984),(.261,.055,.971),(.217,.036,.969)]],red)
 line([(.34,.035,1.013),(.303,.059,.985),(.261,.064,.973),(.217,.045,.972)],.0007,white)
 for s in [-1,1]:
  line([(.318,.133*s,.961),(.346,s*.188,.954),(.312,s*.355,.934)],.014,dark)
  tube((.337,s*.254,.946),(.295,s*.375,.936),.023,rub)
  tube((.297,s*.375,.936),(.284,s*.402,.933),.021,alloy)
  for i in range(12):
   a=V((.337-i*.00346,s*(.254+i*.01),.946-i*.0008))
   tube(a,a+V((-.001,s*.003,0)),.025,carbon)
  tube((.306,s*.187,.955),(.299,s*.254,.955),.045,carbon)
  for j,m in enumerate([red if s<0 else accent,alloy,carbon]):
   ball((.263,s*.22,.982-j*.021),(.013,.018,.009),m,10)
  line([(.365,s*.199,.957),(.397,s*.234,.961),(.369,s*.343,.957),(.355,s*.395,.95)],.007,alloy)
  ball((.355,s*.395,.95),(.011,)*3,alloy,10)
  line([(.347,s*.216,.916),(.301,s*.174,.946),(.284,s*.091,.969),(.243,0,.968)],.006,carbon)
  if s==-1:
   line([(.366,s*.209,.959),(.401,s*.225,1.008)],.01,dark)
   tube((.401,s*.225,1.007),(.401,s*.225,1.059),.033,bronze,n=16)
   tube((.401,s*.225,1.05),(.401,s*.225,1.066),.037,carbon,n=20)
   tube((.401,s*.225,1.066),(.401,s*.225,1.068),.024,alloy,n=20)
  # Machined switch blocks and rocker toggles
  for j in range(3):
   tube((.257,s*.22,.981-j*.021),(.25,s*.22,.984-j*.021),.008,[hot if s<0 else pearl,dark,accent][j],n=12)
  bolt(.304,s*.236,.998,.0035)
  for a in (.192,.249):
   tube((.302,s*a,.955),(.301,s*(a+.003),.955),.046,dark,n=20)
  if s<0:
   # Red engine cutoff rocker, white power symbol on top.
   bridge([(.268,-.234),(.302,-.234),(.302,-.203),(.268,-.203)],.99,.013,red)
   line([(.29+.009*cos(i*.32),-.219+.009*sin(i*.32),1.004) for i in range(3,18)],.0012,white)
   line([(.287,-.219,1.005),(.301,-.219,1.005)],.0012,white)
  else:
   cap(.281,.22,.991,.018,.012,dark,16)
   cap(.281,.22,1.003,.012,.005,black,16)
   line([(.276,.22,1.009),(.286,.22,1.009)],.0011,pearl)
   line([(.281,.215,1.009),(.281,.225,1.009)],.0011,pearl)
  if s<0:
   for j in range(10):
    a=j*tau/10
    cap(.401+cos(a)*.032,.225*s+sin(a)*.032,1.049,.005,.015,rub,10)
   cap(.401,s*.225,1.067,.022,.002,dark)
   bolt(.401,s*.225-.012,1.069,.003);bolt(.401,s*.225+.012,1.069,.003)
 finish('Controls',(.316,0,.949))
 # Gloved hands and sleeves, also used in the rider view
 for s in [-1,1]:
  tube((.024,s*.318,.909),(.269,s*.318,.969),.073,seat,.048,24)
  tube((.167,s*.318,.945),(.241,s*.318,.964),.062,seat,.052,24)
  tube((.187,s*.318,.95),(.201,s*.318,.953),.062,accent)
  ball((.294,s*.312,.964),(.074,.061,.047),seat)
  ball((.282,s*.314,.994),(.044,.051,.024),dark)
  line([(.227,s*.288,.997),(.266,s*.278,1.002),(.293,s*.279,1.012)],.005,accent)
  for j in range(4):
   y=s*(.273+j*.025)
   x=.332-.009*j
   line([(x-.032,y,.982),(x+.006,y,.978),(x+.022,y,.948),(x+.011,y,.924)],.013,rub)
   ball((x-.007,y,.99),(.018,.011,.01),dark,10)
  tube((.263,s*.29,.952),(.32,s*.262,.928),.019,seat)
  # Contrasting wrist seams, reinforced knuckle plates and ventilation holes.
  for j in range(6):
   tube((.123+.007*j,s*.318,.937+j*.001),(.127+.007*j,s*.318,.938+j*.001),.059,carbon,n=18)
  for j in range(4):
   y=s*(.28+j*.022)
   ball((.284,y,1.013),(.021,.011,.013),carbon,12)
   line([(.273,y,1.025),(.284,y,1.027),(.294,y,1.025)],.0015,alloy)
  line([(.064,s*.294,.979),(.167,s*.292,1.002),(.221,s*.299,1.013)],.003,accent)
 finish('Gloves',(.316,0,.949))

 # Articulated silhouette of a tucked rider
 ball((-.36,0,.887),(.172,.17,.128),seat)
 tube((-.342,0,.922),(.043,0,1.182),.143,seat,.186,18)
 ball((-.104,0,1.121),(.202,.157,.147),seat)
 for s in (-1,1):
  hip=(-.344,s*.096,.888);knee=(-.013,s*.218,.593);ankle=(-.379,s*.189,.415)
  tube(hip,knee,.102,seat,.078,14);ball(knee,(.084,.073,.081),dark,12)
  line([(-.383,s*.185,.904),(-.178,s*.26,.719),(-.05,s*.286,.61)],.017,accent)
  tube(knee,ankle,.076,seat,.055,12)
  tube((-.209,s*.203,.496),ankle,.078,dark,.058,12)
  ball((-.301,s*.197,.407),(.133,.064,.058),seat,12)
  shoulder=(.035,s*.158,1.179);elbow=(.047,s*.306,.941);hand=(.352,s*.29,.95)
  ball(shoulder,(.105,.103,.097),dark,12);tube(shoulder,elbow,.092,seat,.061,12)
  ball(elbow,(.073,.069,.069),carbon,12);
  line([(-.021,s*.224,1.195),(.015,s*.337,1.006),(.132,s*.361,.953)],.014,accent)

  line([(-.32,s*.115,1.01),(-.2,s*.118,1.184),(-.065,s*.091,1.257)],.013,paint)
 ball((.117,0,1.255),(.123,.115,.103),carbon)
 ball((.227,0,1.365),(.178,.145,.164),paint,24)
 ball((.299,0,1.367),(.132,.149,.093),visor,24)
 shell([(.207,.132,1.238,1.291),(.357,.098,1.211,1.302),(.397,.07,1.26,1.302)],dark)
 for s in [-1,1]:
  line([(.091,s*.084,1.405),(.199,s*.143,1.409),(.278,s*.128,1.442)],.012,accent)
  tube((.216,s*.131,1.369),(.216,s*.151,1.369),.024,dark)
  line([(.081,s*.066,1.313),(.059,s*.046,1.377),(.125,s*.061,1.484),(.222,s*.063,1.515)],.011,accent)
 finish('Rider')
 bpy.ops.object.select_all(action='DESELECT')
 for obj in collection.objects:obj.select_set(True)
 bpy.ops.export_scene.gltf(filepath=str(ROOT/'assets'/('bike_'+code+'.glb')),export_format='GLB',use_selection=True,export_yup=True,export_animations=False)
 # Packed still for Blender's rendered view only. Godot drives the same UVs live.
 lcd_file=ROOT/'models'/('bike_'+code+'_lcd.png')
 if lcd_file.exists():
  backing=material('Display '+code,'ffffff')
  nodes=backing.node_tree.nodes
  tex=nodes.new('ShaderNodeTexImage')
  tex.image=bpy.data.images.load(str(lcd_file))
  tex.image.pack()
  tex.location=(-510,170)
  shader=nodes.get('Principled BSDF')
  backing.node_tree.links.new(tex.outputs[0],shader.inputs['Emission Color'])
  shader.inputs['Emission Strength'].default_value=1.2
  shader.inputs['Base Color'].default_value=(.001,.001,.003,1)
  shader.inputs['Roughness'].default_value=.6
  screen.data.materials[0]=backing
  for ob in collection.objects:
   if ob.name.startswith(('TachNeedle','SpeedNeedle')):
    pct=137/320 if ob.name.startswith('Speed') else (1450+(.67-.26)/.72*12650)/16000
    ob.rotation_mode='AXIS_ANGLE'
    ob.rotation_axis_angle=(pi*(.75-1.5*pct),*xyz(normal))
 root.location=((k-1.5)*3.8,0,0)
 # Individual saved seat cameras, matching the first-person transform in Godot.
 data=bpy.data.cameras.new('Seat '+code)
 data.angle=1.64;data.clip_start=.012
 camera=bpy.data.objects.new('Rider POV '+code,data)
 collection.objects.link(camera);camera.parent=root
 camera.location=xyz((-.304,0,1.375))
 camera.rotation_euler=xyz((1,0,-.33)).to_track_quat('-Z','Y').to_euler()
 for ob in collection.objects:
  if ob.name.startswith('Rider.'):ob.hide_render=True;ob.hide_set(True)
  if ob.name=='Rider':ob.hide_render=True;ob.hide_set(True)
# Editable lineup and studio lighting
def aim(obj,target):obj.rotation_euler=(V(target)-obj.location).to_track_quat('-Z','Y').to_euler()
for pos,power,size in [((2,-3,5),600,4),((-2,2,3),420,3),((3,3,2),280,2)]:
 bpy.ops.object.light_add(type='AREA',location=pos);a=bpy.context.object;a.data.energy=power;a.data.size=size;aim(a,(0,0,.6))
for code,*_ in specs:
 camera=bpy.data.objects['Rider POV '+code]
 bpy.ops.object.light_add(type='AREA',location=camera.parent.location+V((-.25,1,2.9)))
 a=bpy.context.object;a.data.energy=70;a.data.size=1.4;aim(a,camera.parent.location+V((0,-.25,1)))
bpy.ops.mesh.primitive_plane_add(size=200);bpy.context.object.data.materials.append(material('Studio slate','383f50'))
bpy.ops.object.camera_add(location=(-10,-6,4));cam=bpy.context.object;scene.camera=cam;aim(cam,(0,0,.76));cam.data.type='ORTHO';cam.data.ortho_scale=15
scene.camera=bpy.data.objects["Rider POV h2r"]
for area in bpy.context.screen.areas:
 if area.type=='VIEW_3D':
  area.spaces.active.region_3d.view_perspective='CAMERA'
  area.spaces.active.overlay.show_overlays=False
  area.spaces.active.shading.type='MATERIAL'
scene.render.resolution_x=1600;scene.render.resolution_y=900
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'models'/'Superbikes.blend'))
if 'cockpit' in sys.argv:
 scene.render.resolution_x=1000;scene.render.resolution_y=560
 scene.cycles.samples=5
 for code,*_ in specs:
  for other,*_ in specs:bpy.data.collections[other].hide_render=other!=code
  scene.camera=bpy.data.objects['Rider POV '+code]
  scene.render.filepath=str(ROOT.parent/(code+'_seat.png'))
  bpy.ops.render.render(write_still=True)
if 'preview' in sys.argv:
 scene.camera=cam
 cam.location=(-1.15,-5,1.55);aim(cam,(0,0,.655));cam.data.ortho_scale=2.14
 scene.render.resolution_x=720;scene.render.resolution_y=510
 for i,(code,*_) in enumerate(specs):
  for other,*_ in specs:bpy.data.collections[other].hide_render=other!=code
  bike=bpy.data.objects[code];bike.location=(0,0,0)
  for part in ['Rider','Gloves']:bpy.data.objects[part+('.%03d'%i if i else '')].hide_render=True
  scene.render.filepath=str(ROOT.parent/(code+'_front.png'));bpy.ops.render.render(write_still=True)

