from pathlib import Path
import bpy, mathutils,math,os,sys,json,struct,hashlib,collections
ROOT=Path(__file__).resolve().parent.parent
M=ROOT/'模型'
def open_file(p):
 bpy.ops.wm.open_mainfile(filepath=str(p),load_ui=False,use_scripts=False)
 bpy.context.preferences.filepaths.save_version=0
from mathutils import Vector,Matrix
import math
from math import sin,cos,pi,radians
def point(obj,pt):
 obj.rotation_euler=(Vector(pt)-obj.location).to_track_quat('-Z','Y').to_euler()
def newobj(n,d,coll=None):
 ob=bpy.data.objects.new(n,d);(coll or bpy.context.collection).objects.link(ob);return ob
def group(n):
 c=bpy.data.collections.new(n);bpy.context.scene.collection.children.link(c);return c
def rgb(x):
 def lin(c):return c/12.92 if c<.04045 else ((c+.055)/1.055)**2.4
 return tuple(lin(int(x[i:i+2],16)/255) for i in (0,2,4))
def material(name,color,metal=0,rough=.36,emit=0):
 mat=bpy.data.materials.new(name);mat.use_nodes=True
 mat.diffuse_color=(*rgb(color),1);bs=mat.node_tree.nodes.get('Principled BSDF')
 bs.inputs['Base Color'].default_value=mat.diffuse_color;bs.inputs['Metallic'].default_value=metal;bs.inputs['Roughness'].default_value=rough
 if emit:bs.inputs['Emission Color'].default_value=mat.diffuse_color;bs.inputs['Emission Strength'].default_value=emit
 return mat
def look(c,pt):
 v=c.data;v.clip_start=max(1e-6,v.ortho_scale*.00006);v.clip_end=v.ortho_scale*1000
 for scr in bpy.data.screens:
  for area in scr.areas:
   if area.type=='VIEW_3D':
    s=area.spaces.active;s.clip_start=v.clip_start;s.clip_end=v.clip_end;s.shading.color_type='MATERIAL';s.shading.show_cavity=True;s.shading.light='STUDIO'
    s.overlay.show_extras=False;s.overlay.show_relationship_lines=False;s.overlay.show_floor=False;s.overlay.show_axis_x=False;s.overlay.show_axis_y=False
    region=s.region_3d;region.view_location=pt;region.view_rotation=c.rotation_euler.to_quaternion();region.view_distance=v.ortho_scale*.76;region.view_perspective='ORTHO'
def setup(stage,center,span,floor,view=(.8,-1,.64),bg='c9d6d6',scale=1.55,ambient=.43,ground=True):
 sc=bpy.context.scene;sc.render.engine='CYCLES';sc.cycles.device='CPU';sc.cycles.max_bounces=5;sc.cycles.transparent_max_bounces=5
 sc.cycles.use_denoising=True;sc.cycles.samples=32;sc.render.resolution_percentage=100
 sc.render.resolution_x=1200;sc.render.resolution_y=960;sc.render.image_settings.file_format='PNG';sc.render.film_transparent=False
 sc.view_settings.view_transform='AgX'
 try:sc.view_settings.look='AgX - Medium High Contrast'
 except:pass
 world=bpy.data.worlds.new('顶光');world.use_nodes=True;sc.world=world
 world.node_tree.nodes['Background'].inputs[0].default_value=(.82,.89,1,1)
 world.node_tree.nodes['Background'].inputs[1].default_value=ambient
 center=Vector(center)
 cam=newobj('工作室 · 正片',bpy.data.cameras.new('工作室相机'),stage);cam.location=center+Vector(view).normalized()*span*3.8;point(cam,center)
 cam.data.type='ORTHO';cam.data.ortho_scale=span*scale;sc.camera=cam
 if ground:
  me=bpy.data.meshes.new('无缝背景');s=span*120
  me.from_pydata([(-s,-s,0),(s,-s,0),(s,s,0),(-s,s,0)],[],[(0,1,2,3)]);me.update()
  pl=newobj('柔影地面',me,stage);pl.location=(center.x,center.y,floor);me.materials.append(material('背景 · '+bg,bg,0,.77));pl.hide_select=True;pl.hide_set(True)
 def area(n,offset,energy,size,color):
  d=bpy.data.lights.new(n,'AREA');d.energy=energy*(span**2);d.shape='DISK';d.size=size*span;d.color=color
  o=newobj(n,d,stage);o.location=center+Vector(offset)*span;point(o,center)
 area('01 主光',(-1.35,-1.6,2.35),91,1.5,(1,.87,.71))
 area('02 柔光',(1.8,-.85,.92),47,1.45,(.68,.86,1))
 area('03 轮廓光',(.1,1.2,1.8),119,1.1,(1,.97,.87))
 look(cam,center)
 return cam
def camera_fit(oblist,ang=(.92,-1.48,.72),bg='b2c3c3'):
 bpy.context.view_layer.update()
 pts=[ob.matrix_world@Vector(corner) for ob in oblist for corner in ob.bound_box]
 lo=Vector(list(map(min,zip(*pts))));hi=Vector(list(map(max,zip(*pts))))
 center=(lo+hi)/2;span=max(hi-lo);assert span>0
 adj=Vector(ang).to_track_quat('Z','Y').inverted();pv=[adj@(p-center) for p in pts];dims=[max(z)-min(z) for z in zip(*pv)]
 scale=1.13*max(dims[0],dims[1]*1.25)/span
 return setup(group('00 · 展示灯光与相机'),center,span,lo.z-.0004*span,ang,bg,scale)
def render(dest,width=880,samples=12):
 sc=bpy.context.scene;sc.render.resolution_x=width;sc.render.resolution_y=round(width*.8)
 sc.cycles.samples=samples;sc.render.filepath=str(dest);sc.render.image_settings.file_format='PNG';sc.render.use_file_extension=True
 bpy.ops.render.render(write_still=True)
def savefile(p):
 bpy.context.preferences.filepaths.save_version=0
 bpy.context.scene.render.filepath='//效果图/'
 bpy.ops.wm.save_as_mainfile(filepath=str(p),compress=True,relative_remap=True,check_existing=False)

import bmesh,sys,os
V=Vector;R=Matrix.Rotation
def reset():
 global C
 bpy.ops.wm.read_factory_settings(use_empty=True)
 bpy.context.scene.unit_settings.system='METRIC'
 bpy.context.scene.unit_settings.length_unit='MILLIMETERS'
 C=group('01 · 主结构')
def into(name):
 global C
 C=group(name)
def assign(ob,n,loc,mat):
 ob.name=n
 for col in list(ob.users_collection):col.objects.unlink(ob)
 C.objects.link(ob);ob.location=loc
 if mat:ob.data.materials.append(mat)
 return ob
def soften(o,b,segments=3,face=True):
 if b:
  m=o.modifiers.new('微圆角 · 边缘高光','BEVEL');m.width=b;m.segments=segments;m.limit_method='ANGLE';m.angle_limit=radians(28);m.harden_normals=True
  if face:
   m=o.modifiers.new('面加权法线','WEIGHTED_NORMAL');m.keep_sharp=True
 return o
def box(n,loc,dim,mat,b=0,seg=4):
 bpy.ops.mesh.primitive_cube_add(size=1);o=assign(bpy.context.object,n,loc,mat)
 o.data.transform(Matrix.Diagonal((*dim,1)));o.data.update();return soften(o,b,seg)
def cyl(n,loc,r,h,mat,b=.0006,axis='Z',count=72):
 bpy.ops.mesh.primitive_cylinder_add(vertices=count,radius=r,depth=h)
 o=assign(bpy.context.object,n,loc,mat)
 if axis=='Y':o.rotation_euler.x=pi/2
 if axis=='X':o.rotation_euler.y=pi/2
 for f in o.data.polygons:f.use_smooth=len(f.vertices)==4
 return soften(o,b)
def tor(n,loc,rad,t,mat,axis='Z'):
 bpy.ops.mesh.primitive_torus_add(major_radius=rad,minor_radius=t,major_segments=80,minor_segments=12)
 o=assign(bpy.context.object,n,loc,mat)
 for f in o.data.polygons:f.use_smooth=True
 if axis=='Y':o.rotation_euler.x=pi/2
 if axis=='X':o.rotation_euler.y=pi/2
 return o
def orb(n,loc,dim,mat):
 bpy.ops.mesh.primitive_uv_sphere_add(segments=48,ring_count=28,radius=1)
 ob=assign(bpy.context.object,n,loc,mat);ob.data.transform(Matrix.Diagonal((*dim,1)))
 for f in ob.data.polygons:f.use_smooth=True
 return ob
def lathe(n,loc,profile,mat,steps=80,flip=False):
 me=bpy.data.meshes.new(n+' · 母线')
 me.from_pydata([(x,0,z) for x,z in profile],[(i,i+1)for i in range(len(profile)-1)],[]);me.update()
 ob=newobj(n,me,C);ob.location=loc;me.materials.append(mat)
 m=ob.modifiers.new('旋转成形 · 编辑模式调整侧面轮廓','SCREW');m.axis='Z';m.angle=2*pi;m.screw_offset=0;m.steps=steps;m.render_steps=max(steps,108);m.use_merge_vertices=True;m.merge_threshold=.00002;m.use_smooth_shade=True;m.use_normal_calculate=True;m.use_normal_flip=flip
 bpy.context.view_layer.update()
 # Keep a closed revolving section consistently outward.
 dg=bpy.context.evaluated_depsgraph_get();ev=ob.evaluated_get(dg);bm=bmesh.new();bm.from_mesh(ev.data)
 if len(bm.faces) and bm.calc_volume(signed=True)<0:m.use_normal_flip=not m.use_normal_flip
 bm.free();return ob
def curve(n,pts,r,mt,cyc=False,rad=None):
 cu=bpy.data.curves.new(n,'CURVE');cu.dimensions='3D';cu.resolution_u=4;cu.bevel_depth=r;cu.bevel_resolution=2;cu.use_fill_caps=True
 sp=cu.splines.new('BEZIER');sp.bezier_points.add(len(pts)-1)
 for i,p in enumerate(pts):
  q=sp.bezier_points[i];q.co=p;q.handle_left_type=q.handle_right_type='AUTO'
  if rad:q.radius=rad[i]
 sp.use_cyclic_u=cyc
 o=newobj(n,cu,C);cu.materials.append(mt);return o
def linear(o,k,delta):
 m=o.modifiers.new('线性阵列 · 调整数量与间距','ARRAY');m.use_relative_offset=False;m.use_constant_offset=True;m.constant_offset_displace=delta;m.count=k
 return o
def around(o,k,center):
 mat=o.matrix_basis.copy();o.data.transform(Matrix.Translation(-V(center))@mat);o.location=center;o.rotation_euler=(0,0,0);o.scale=(1,1,1)
 pivot=newobj('轴心 · '+o.name,None,C);pivot.empty_display_type='PLAIN_AXES';pivot.empty_display_size=.007;pivot.location=center;pivot.rotation_euler.z=2*pi/k;pivot.hide_render=True
 m=o.modifiers.new('环形阵列 · 轴心旋转 360/数量','ARRAY');m.count=k;m.use_relative_offset=False;m.use_constant_offset=False;m.use_object_offset=True;m.offset_object=pivot
 return o
def label(n,t,loc,sz,mat,align='CENTER'):
 d=bpy.data.curves.new(n,'FONT');d.body=t;d.size=sz;d.align_x=align;d.align_y='CENTER';d.extrude=.00013;d.bevel_depth=.000025;d.bevel_resolution=2;d.space_character=1.12
 o=newobj(n,d,C);o.location=loc;o.rotation_euler.x=pi/2;d.materials.append(mat);return o
def ringband(n,loc,ro,ri,height,mat,b=.00025):
 h=height/2
 return lathe(n,loc,[(ri,-h+b),(ri+b,-h),(ro-b,-h),(ro,-h+b),(ro,h-b),(ro-b,h),(ri+b,h),(ri,h-b),(ri,-h+b)],mat)

# A stationary cast figure, constructed from cross-sections and a sculpted parametric surface.
reset()
allparts=[]
def metal(n,x,a=.3,b=.45):return material(n,x,a,b)
bronze=metal('暖石金 · 面与手','D4A66B',.35,.54)
gilt=metal('旧金 · 袈裟','BF8540',.54,.47)
side=metal('明金 · 衣缘','E0B769',.56,.37)
pale=metal('云母石','EED697',.5,.33)
dark=metal('黛铜 · 螺发','404E4C',.24,.62)
black=metal('凿刻阴影','594139',.16,.64)
red=metal('绛砂','AA5942',.25,.45)
patina=metal('石青铜','62776B',.31,.64)
stone=metal('青灰岩','687C7A',.18,.77)
def obj(n,v,f,mt,smooth=True):
 me=bpy.data.meshes.new(n);me.from_pydata(v,[],f);me.update()
 o=newobj(n,me,C);me.materials.append(mt)
 if smooth:
  for p in me.polygons:p.use_smooth=True
 return o
def ball(n,c,d,mt,rot=(0,0,0)):
 o=orb(n,c,d,mt);o.rotation_euler=rot;return o
def loopmesh(n,func,nx,nt,mt):
 v=[];f=[]
 for j in range(nt):
  for i in range(nx):v.append(func(i*2*pi/nx,j/(nt-1)))
 for j in range(nt-1):
  for i in range(nx):
   a=j*nx+i;b=j*nx+(i+1)%nx
   f.append((a,b,b+nx,a+nx))
 f.append(tuple(reversed(range(nx))));f.append(tuple((nt-1)*nx+i for i in range(nx)))
 return obj(n,v,f,mt)
def profile(pr,z):
 for i in range(1,len(pr)):
  if z<=pr[i][0]:
   a,b=pr[i-1],pr[i];tt=max(0,min(1,(z-a[0])/(b[0]-a[0])))
   result=[]
   c=pr[max(0,i-2)];d=pr[min(len(pr)-1,i+1)]
   for q in range(1,len(a)):
    m1=(b[q]-c[q])/(b[0]-c[0])*(b[0]-a[0]);m2=(d[q]-a[q])/(d[0]-a[0])*(b[0]-a[0])
    result.append(a[q]+(b[q]-a[q])*tt*tt*(3-2*tt)+m1*tt*(1-tt)**2-m2*tt*tt*(1-tt))
   return result
 return pr[-1][1:]
def loft(n,pr,mt,flute=0):
 def func(a,t):
  z=pr[0][0]*(1-t)+pr[-1][0]*t
  w,d,cy=profile(pr,z);f=flute*sin(14*a+3*t)*sin(pi*t)
  return (w*(1+f)*sin(a),cy-d*(1+f)*cos(a),z)
 return loopmesh(n,func,116,66,mt)
def blobgrid(n,ls,mt,rings=7,seg=10):
 v=[];f=[]
 for (x,y,z),(w,d,h),angle in ls:
  base=len(v)
  for j in range(1,rings):
   b=-pi/2+pi*j/rings
   for i in range(seg):
    a=i*2*pi/seg+.12*j;fl=1+.1*sin(4*a-5.2*b)*abs(cos(b))**.8;u=w*cos(b)*cos(a)*fl;k=d*cos(b)*sin(a)*fl
    v.append((x+u*cos(angle)-k*sin(angle),y+k*cos(angle)+u*sin(angle),z+h*sin(b)))
  # A shared vertex at each pole prevents collapsed quads after glTF import.
  lo=len(v);hi=lo+1;v.extend([(x,y,z-h),(x,y,z+h)])
  top=base+(rings-2)*seg
  for i in range(seg):
   j=(i+1)%seg
   f.append((lo,base+j,base+i));f.append((hi,top+i,top+j))
  for j in range(rings-2):
   for i in range(seg):
    a=base+j*seg+i;b=base+j*seg+(i+1)%seg
    f.append((a,b,b+seg,a+seg))
 return obj(n,v,f,mt)
def spoke(n,loc,r,rad,mt,k=96):
 x,y,z=loc;return curve(n,[(x+r*sin(i*2*pi/k),y,z+r*cos(i*2*pi/k)) for i in range(k)],rad,mt,True)
def arch(n,pts,r,mt,ratios=None):return curve(n,pts,r,mt,False,ratios)
def circular(n,z,rad,dep,mt,rim=.05):return cyl(n,(0,0,z),rad,dep,mt,rim,'Z',96)
# The double lotus.
circular('须弥座 · 下沿',.42,7.42,.84,stone,.16)
circular('须弥座 · 金线',.87,7.24,.15,side)
circular('承托',1.30,6.94,.76,patina)
circular('宝座 · 上',1.91,6.65,.49,gilt,.13)
circular('莲房',2.27,6.5,.29,side,.09)
def petal_strip(n,k,z,r,w,h,sign,mt):
 v=[];f=[]
 for t in range(k):
  a=(t+(.5 if sign<0 else 0))*2*pi/k;idx=len(v)
  for j in range(21):
   u=j/21;sz=(sin((.075+.925*u)*pi)**.62)*w+.01
   for i in range(20):
    b=i*2*pi/20;xx=sin(b)*sz;yy=r+.55*sin(pi*u*.76)-.30*cos(b)*(.1+.90*sin(pi*u)**.3)
    v.append((xx*cos(a)+yy*sin(a),xx*sin(a)-yy*cos(a),z+sign*u*h))
  # Rounded base and a single pointed tip per petal.
  base=len(v);tip=base+1
  v.extend([(r*sin(a),-r*cos(a),z),((r+.55*sin(pi*.76))*sin(a),-(r+.55*sin(pi*.76))*cos(a),z+sign*h)])
  for i in range(20):
   b=(i+1)%20;f.append((base,idx+b,idx+i));f.append((tip,idx+400+i,idx+400+b))
  for j in range(20):
   for i in range(20):
    p=idx+j*20+i;q=idx+j*20+(i+1)%20;f.append((p,q,q+20,p+20))
 o=obj(n,v,f,mt)
 bm=bmesh.new();bm.from_mesh(o.data);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(o.data);bm.free()
petal_strip('仰莲',32,1.16,6.68,.81,1.42,1,side)
petal_strip('覆莲',32,1.65,6.86,.82,.93,-1,gilt)
into('02 · 跏趺与袈裟')
ball('衣褶 · 下摆',(0,.03,3.03),(6.50,4.50,1.04),gilt)
for s in [-1,1]:
 ball('盘坐 · 膝',(s*3.27,-.62,3.73),(3.30,3.29,1.46),gilt,(0,s*.08,s*.16))
 ball('袈裟下缘',(s*2.70,-2.55,3.69),(3.63,1.95,.95),side,(0,s*.015,s*.33))
 ball('跏趺腿',(s*2.09,-2.72,4.04),(3.78,1.32,.93),gilt,(0,s*.15,s*.33))
 for j in range(3):
  arch('腿部衣纹',[(s*.21,-4.09,3.66-j*.21),(s*2.06,-4.32+j*.04,3.64-j*.27),(s*4.75,-3.24,3.58-j*.27),(s*6.16,-1.64,3.97-j*.31)],.071 if j!=2 else .095,side,[.22,1,1,.15])
body=[(3.61,3.77,2.61,.14),(4.3,3.65,2.57,.12),(5.8,3.20,2.08,.18),(7.4,3.48,2.24,.23),(8.52,3.93,2.32,.35),(9.13,4.09,2.07,.48),(9.58,3.46,1.78,.48),(9.95,2.17,1.45,.34),(10.25,1.34,1.22,.24)]
loft('法衣主体',body,gilt,.021)
loft('颈部',[(9.15,2.15,1.92,.21),(9.53,1.62,1.64,.16),(10.15,1.27,1.35,.1),(11.31,1.44,1.49,.04)],bronze)
for z in [9.94,10.22,10.48]:
 arch('颈纹',[(-1.23,-.27,z+.16),(-.74,-1.06,z), (0,-1.3,z-.045),(.74,-1.06,z),(1.23,-.27,z+.16)],.052,side,[.15,.65,.84,.65,.15])
for s in [-1,1]:
 ball('宽袖',(s*3.66,.05,7.58),(1.26,1.99,2.48),gilt,(.24,-s*.19,0))
 ball('肘袖',(s*3.97,-.85,5.82),(1.22,1.78,1.86),gilt,(-.42,0,0))
 ball('袖口',(s*3.23,-2.03,5.34),(1.95,1.19,1.04),gilt,(0,.13*s,.57*s))
 ball('前臂',(s*2.19,-2.84,5.21),(1.76,.68,.64),bronze,(0,.025,s*.5))
 for j in range(3):
  arch('袖缘',[(s*(4.46+.14*j),-.2,7.76-.42*j),(s*(4.46+.21*j),-1.28,6.48-.32*j),(s*(3.22+.26*j),-2.74,6.11-.23*j),(s*(2.16+.32*j),-2.61,5.74-.23*j)],.084,side,[.12,.9,1,.16])
for j in range(6):
 pts=[(-3.24-.09*j,-.99,9.57-.28*j),(-2.16-.12*j,-1.61,8.78-.36*j),(-.48,-2.11,8.08-.43*j),(1.1,-1.94,7.91-.4*j),(2.97,-1.28,8.26-.36*j)]
 arch('绸褶 · 对角',pts,.10 if j%2==0 else .066,side,[.1,.86,1,.75,.08])
arch('前襟',[(-2.37,-.54,9.96),(-1.48,-1.58,9.07),(.37,-2.18,8.55),(1.78,-1.94,8.88),(2.65,-1.14,9.79)],.17,side,[.34,.96,1,1,.25])
for s in [-1,1]:
 z=5.18+(.24 if s>0 else -.16)
 ball('禅定印 · 手掌',(s*.69,-3.48,z),(1.41,.84,.39),bronze,(0,0,s*.04))
 for i in range(4):
  xx=-s*(.21+i*.016);yy=-3.8-.135*i
  ball('禅定印 · 指',(xx,yy,z-.09+i*.04),(.83-.089*i,.171,.138),bronze,(0,0,s*.05))
 arch('禅定印 · 拇指',[(s*1.15,-3.30,z+.05),(s*.77,-3.64,5.78),(s*.31,-3.84,5.99),(s*.05,-3.89,5.97)],.19,bronze,[1.6,1.15,.97,.8])

into('03 · 低眉石相')
head=[(10.59,.53,.84,-.49),(10.72,.89,1.13,-.42),(11.03,1.34,1.46,-.29),(11.59,1.78,1.72,-.12),(12.1,2.0,1.91,-.04),(12.72,2.13,1.995,.02),(13.55,2.14,1.96,.02),(14.26,2.03,1.86,.08),(14.95,1.83,1.71,.1),(15.67,1.14,1.16,.18),(15.98,.18,.35,.19)]
def ga(x,c,s):return math.exp(-((x-c)/s)**2)
def raise_y(x,z):
 u=abs(x)
 nose=.51*ga(x,0,.285)*ga(z,12.49,.78)+.41*ga(x,0,.352)*ga(z,12.04,.23)+.25*ga(u,.33,.16)*ga(z,11.99,.177)
 eye=.14*ga(u,.86,.58)*ga(z,12.64,.30)-.17*ga(u,.85,.62)*ga(z,13.04+.075*u,.18)
 cheek=.124*ga(u,1.13,.57)*ga(z,12.13,.4)
 mouth=.079*ga(x,0,.6)*ga(z,11.46,.29)+.09*ga(u,.28,.3)*ga(z,11.52,.073)
 return nose-eye+cheek+mouth+.14*ga(x,0,.53)*ga(z,10.99,.23)
def face_y(x,z):
 w,d,c=profile(head,z);return c-d*math.sqrt(max(0,1-(x/w)**2))-raise_y(x,z)
def form(a,t):
 z=10.59+5.39*t;w,d,c=profile(head,z);x=w*sin(a)
 return (x,c-d*cos(a)-(raise_y(x,z) if cos(a)>0 else 0),z)
loopmesh('石相 · 眉弓与鼻梁',form,224,166,bronze)
def fline(n,coords,r,mt,offset=0,rs=None):return arch(n,[(x,face_y(x,z)-offset,z) for x,z in coords],r,mt,rs)
for s in [-1,1]:
 ball('耳轮',(s*2.08,.035,12.10),(.45,.52,1.36),bronze,(0,s*.12,0))
 ball('垂耳',(s*1.98,-.03,11.17),(.32,.36,.65),bronze)
 ball('耳窝',(s*2.20,-.394,12.18),(.18,.086,.77),gilt,(.05,s*.16,0))
 arch('内耳线',[(s*2.04,-.47,11.19),(s*2.26,-.46,12.11),(s*2.38,-.36,12.72),(s*2.23,-.35,13.04)],.057,side)
 eye=[(s*x,12.67-.14*math.sin(t*pi)+.062*t)for t in [i/8 for i in range(9)] for x in [.34+1.15*t]]
 fline('闭目 · 上睑',[(x,z+.072) for x,z in eye],.128,bronze,.014,[.05,.58,.85,1,1,.88,.66,.39,.02])
 fline('眼尾',eye,.041,black,.104,[.08,.61,.96,1,1,1,.89,.58,.06])
 fline('下睑',[(x,z-.075) for x,z in eye],.045,side,.026,[.025,.6,.87,1,1,.79,.52,.2,.025])
 fline('长眉',[(s*x,z) for x,z in [( .15,13.01),(.43,13.23),(.76,13.34),(1.11,13.31),(1.47,13.19),(1.69,13.17)]],.063,black,.042,[.10,.89,1.24,1.03,.61,.05])
 fline('鼻翼',[(s*.17,11.97),(s*.29,11.935),(s*.40,11.956)],.05,black,.038,[.08,1,.07])
fline('上唇',[(-.68,11.55),(-.44,11.51),(-.2,11.535),(0,11.49),(.2,11.535),(.44,11.51),(.68,11.55)],.114,gilt,.042,[.04,.62,1,.95,1,.62,.04])
fline('下唇',[(-.61,11.505),(-.38,11.382),(0,11.339),(.38,11.382),(.61,11.505)],.134,bronze,.05,[.05,.7,1.02,.7,.05])
fline('含笑',[(-.65,11.567),(-.34,11.45),(0,11.434),(.34,11.45),(.65,11.567)],.031,black,.145,[.14,1,1,1,.14])
ball('白毫',(0,face_y(0,13.59)-.067,13.59),(.114,.079,.133),pale)
into('04 · 螺发与背光')
ball('发髻',(0,.19,14.50),(2.16,1.96,1.99),dark)
ball('肉髻',(0,.27,16.11),(1.06,.99,1.00),dark)
hair=[]
for j in range(8):
 t=j/8;phi=.016+1.39*t
 rx=2.16*cos(phi);ry=1.955*cos(phi);n=max(10,int(rx*3.14159/.211))
 for k in range(n):
  a=2*pi*(k+.5*(j%2))/n
  hair.append(((rx*sin(a),.19-ry*cos(a),14.30+2.08*sin(phi)-.16*cos(a*3)*(1-t)**3),(.235,.25,.241),a))
for j in range(4):
 phi=j*.389;rx=1.07*cos(phi);n=round(rx*pi/.225)
 for k in range(n):
  a=2*pi*(k+.5*(j%2))/n
  hair.append(((rx*sin(a),.27-.98*cos(phi)*cos(a),16.04+.96*sin(phi)),(.21,.22,.217),a))
blobgrid('螺发 · 铜铸纹',hair,dark,13,20)
ball('顶珠',(0,.27,17.11),(.25,.25,.19),side)
for r,w in [(4.28,.075),(4.50,.137),(4.76,.039)]:spoke('背光轮',(0,1.99,12.86),r,w,side)
spokes=[]
for i in range(56):
 a=i*2*pi/56;rr=4.76+.07*(i%2==0)
 spokes.append(((rr*sin(a),1.99,12.86+rr*cos(a)),(.065,.10,.065),0))
blobgrid('背光宝珠',spokes,pale,8,14)

into('05 · 背光花轮与錾饰')
# Molded aureole, with a diamond lattice and 32 arched petals.
for a,r in [(4.14,.038),(4.41,.024),(4.90,.048),(4.99,.025)]:
 spoke('背光 · 錾金边',(0,1.91,12.86),a,r,side,96)
for phase in [-1,1]:
 ring=[]
 for j in range(288):
  t=2*pi*j/288;r=4.52+.261*phase*sin(16*t)
  ring.append((r*sin(t),1.819+.038*phase*cos(16*t),12.86+r*cos(t)))
 curve('交错金绳',ring,.036,pale,True)
for j in range(32):
 a=2*pi*j/32
 pts=[]
 for shift,r in [(-.09,4.84),(-.071,5.09),(-.034,5.33),(0,5.65 if j%2==0 else 5.45),(.034,5.33),(.071,5.09),(.09,4.84)]:
  t=a+shift;pts.append((r*sin(t),1.965,12.86+r*cos(t)))
 arch('莲焰 · %02d'%j,pts,.045,side,[.4,1,.92,.52,.92,1,.4])
 if not j%2:
  ball('焰心',(5.156*sin(a),1.924,12.86+5.156*cos(a)),(.068,.104,.183),pale,(0,a,0))
# Layered front panel with curved hems and ridges between the knees.
into('06 · 垂衣与缎边')
def skirt(u,v):
 t=u*2-1
 x=t*(1.34+1.01*v)
 z=4.92-v*(2.16-.37*t*t)+.038*sin(5*pi*t)*v
 y=-4.33-.66*sin(v*2.18)-.31*v+.22*t*t
 y+=.117*(.52+.48*v)*sin(6*pi*t+.51*sin(v*5+t*3))+.034*cos(12*pi*t)
 return x,y,z
verts=[skirt(i/116,j/46) for j in range(47) for i in range(117)]
faces=[(a,a+117,a+118,a+1) for j in range(46) for i in range(116) for a in [j*117+i]]
o=obj('垂衣绸缎',verts,faces,gilt)
mm=o.modifiers.new('翻边厚度','SOLIDIFY');mm.thickness=.04
for v in [.84,.89,.975]:
 arch('衣摆双金线',[(x,y-.028,z) for i in range(77) for x,y,z in [skirt(i/76,v)]],.026,side)
for s in [0,1]:
 arch('垂衣侧缘',[skirt(s,i/28) for i in range(29)],.038,side)
bpy.context.view_layer.update()
shells=[o for o in bpy.context.scene.objects if o.type=='MESH' and o.name.startswith(('盘坐','袈裟下缘','跏趺腿','衣褶 · 下摆'))]
def front_y(x,z):
 hits=[]
 for o in shells:
  inv=o.matrix_world.inverted();did,p,normal,index=o.ray_cast(inv@Vector((x,-12,z)),inv.to_3x3()@Vector((0,1,0)))
  if did:hits.append((o.matrix_world@p).y)
 return min(hits) if hits else None
for sidei in [-1,1]:
 for j in range(5):
  pts=[]
  for i in range(20):
   u=i/19
   x=sidei*(1.23+4.23*u)
   y=0
   z=4.25-.18*j-.34*sin(pi*u)+.17*u
   y=front_y(x,z)
   if y is not None:pts.append((x,y-.016,z))
  arch('半月褶',pts,.043,side,[sin(pi*i/(len(pts)-1))**.6+.02 for i in range(len(pts))])
into('07 · 莲台脉络')
for j in range(32):
 a=2*pi*j/32
 def vein(s,u):
  w=.81*(sin((.075+.925*u)*pi)**.62)+.01
  dx=s*w*sin(pi*u);dy=6.68+.55*sin(pi*u*.76)+.31*math.sqrt(1-(dx/w)**2)*(.1+.90*sin(pi*u)**.30)
  return (dx*cos(a)+dy*sin(a),dx*sin(a)-dy*cos(a),1.16+u*1.42)
 for s in [-.65,0,.65]:
  arch('莲瓣雕筋',[vein(s,.15+i*.083) for i in range(11)],.023 if s else .031,side if s else pale,[.12,.5,.8,1,1,1,1,1,.72,.53,.1])
for z,r in [(.25,7.42),(.38,7.42),(.69,7.4),(.95,7.15)]:
 tor('底座金箍',(0,0,z),r,.041,side)
for k in [1,-1]:
 curve('回纹 · 台基',[(7.428*sin(t),-7.428*cos(t),.536+k*.117*sin(t*48)) for i in range(384) for t in [2*pi*i/384]],.022,side,True)

bpy.context.view_layer.update()
bpy.ops.object.select_all(action='DESELECT')
for ob in list(bpy.context.scene.objects):
 if ob.type in ['MESH','CURVE']:ob.select_set(True)
bpy.context.view_layer.objects.active=bpy.context.selected_objects[0]
bpy.ops.export_scene.gltf(filepath=str(M/'山中坐像.glb'),export_format='GLB',export_apply=True,export_animations=False,use_selection=True,export_yup=True)
bpy.ops.object.select_all(action='DESELECT')
setup(group('90 · 展示灯光'),(0,0,9.26),19.68,-.025,(.22,-1.83,.11),'98845f',1.4,.29)
savefile(M/'山中坐像.blend')
print('STATUS buddha saved',flush=True)
render(ROOT/'图册'/'坐像造型.png',1540,12)
print('STATUS buddha preview',flush=True)
