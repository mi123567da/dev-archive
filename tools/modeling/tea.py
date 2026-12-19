import bpy,os,sys,json,math,struct,hashlib,collections,mathutils
from pathlib import Path
M=Path(__file__).resolve().parent.parent
EX=M/'01-可导入范例';LOC=M/'02-本机工程两轮优化';NEW=M/'03-新作与教程';S=M/'04-生成脚本与验证'
def open_file(p):
 bpy.ops.wm.open_mainfile(filepath=str(p),load_ui=False,use_scripts=False)
 bpy.context.preferences.filepaths.save_version=0
def sha(p):
 with open(p,'rb') as f:return hashlib.sha256(f.read()).hexdigest()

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
 bpy.ops.mesh.primitive_uv_sphere_add(segments=40,ring_count=24,radius=1)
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
 cu=bpy.data.curves.new(n,'CURVE');cu.dimensions='3D';cu.resolution_u=20;cu.bevel_depth=r;cu.bevel_resolution=5;cu.use_fill_caps=True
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
def finish(key,tips,viewinfo,export=True):
 sc=bpy.context.scene
 product=[ob for ob in sc.objects if ob.type in ['MESH','FONT','CURVE'] and not ob.hide_render and not ob.hide_get()]
 info=bpy.data.texts.new('读我 · 如何练习.txt');info.write(tips);sc['练习']=tips
 bpy.ops.object.select_all(action='DESELECT')
 for ob in product:ob.select_set(True)
 bpy.context.view_layer.objects.active=product[0]
 if export:
  path=NEW/(key+'.glb')
  bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,export_apply=True,export_animations=False,export_cameras=False,export_lights=False,export_yup=True)
  assert path.exists() and path.stat().st_size>1024
 bpy.ops.object.select_all(action='DESELECT')
 stage=group('90 · 工作室灯光与相机')
 setup(stage,*viewinfo)
 sc.cycles.samples=48;sc.render.resolution_x=1440;sc.render.resolution_y=1152
 path=NEW/(key+'.blend');savefile(path);open_file(path)
 assert bpy.context.scene.camera and len(bpy.context.scene.objects)>=len(product)
 print('STATUS saved',key,len(product),flush=True)
 render(NEW/(key+'.png'),1000,18)
 print('STATUS rendered',key,flush=True)

def tea():
 reset()
 jade=material('碧青陶釉','316661',.09,.24);clay=material('浅米瓷釉','f1dcbb',.015,.25)
 wood=material('胡桃木','79452e',.015,.4);honey=material('竹材','bd8951',.09,.41)
 bronze=material('拉丝黄铜','cb9756',.76,.26);inside=material('注水孔','221813',0,.58)
 drink=material('琥珀茶汤','ac4e0b',.05,.135);darktea=material('红茶','83331b',.06,.11)
 box('托盘厚底',(0,0,.009),(.406,.252,.018),wood,.0085,6)
 box('托盘面',(0,0,.0185),(.391,.237,.0032),honey,.0013)
 linear(box('等距竹片',(-.182,0,.0203),(.012,.224,.0016),honey,.00078),27,(.014,0,0))
 for i in [-1,1]:
  box('托盘边 · 长',(0,i*.117,.024),(.389,.008,.013),wood,.0038)
  box('托盘边 · 短',(i*.192,0,.024),(.008,.23,.013),wood,.0038)
  for j in [-1,1]:cyl('角钉',(j*.185,i*.117,.0305),.0024,.00065,bronze,.00016,'Z',24)
 into('02 · 壶身与圆盖')
 x,y,z=-.047,.021,.0211
 lathe('青瓷壶 · 壶身轮廓',(x,y,z),[(0,0),(.042,0),(.047,.0018),(.048,.005),(.058,.009),(.067,.018),(.071,.030),(.072,.043),(.07,.056),(.066,.067),(.057,.078),(.050,.082),(.048,.086),(.043,.0865),(.042,.084),(.042,.08),(.05,.076),(.059,.066),(.065,.055),(.067,.043),(.066,.032),(.062,.021),(.054,.013),(.041,.007),(0,.007)],jade,108)
 tor('壶身金线',(x,y,z+.073),.0619,.00072,bronze)
 tor('圈足',(x,y,z+.003),.0465,.0016,jade)
 lathe('瓷盖 · 侧面轮廓',(x,y,z),[(0,.085),(.046,.085),(.05,.086),(.0508,.088),(.05,.09),(.044,.092),(.032,.0955),(.017,.0978),(0,.0985)],clay,96)
 tor('盖口包金',(x,y,z+.087),.0503,.00086,bronze)
 cyl('盖纽座',(x,y,z+.0995),.009,.006,bronze,.00135)
 orb('盖纽',(x,y,z+.106),(.013,.013,.0072),wood)
 into('03 · 壶嘴和绕藤提梁')
 # Tapered swept spout with a return wall.
 coords=[(-.056,-.004,.037,.021),(-.072,-.007,.041,.018),(-.084,-.012,.052,.015),(-.093,-.016,.068,.0125),(-.101,-.020,.082,.0105),(-.109,-.024,.091,.0098),(-.114,-.026,.096,.0109)]
 centers=[V((x+i,y+j,z+k)) for i,j,k,_ in coords]
 def spout():
  verts=[];faces=[];segs=48;axes=[]
  for j,c in enumerate(centers):
   tangent=(centers[min(len(centers)-1,j+1)]-centers[max(0,j-1)]).normalized()
   u=tangent.cross(V((0,1,0))).normalized();v=tangent.cross(u).normalized();axes.append((u,v))
  for j in [*range(len(centers)),*reversed(range(len(centers)))]:
   rad=coords[j][3]-(.002 if len(verts)>=segs*len(centers) else 0)
   u,v=axes[j]
   for k in range(segs):
    a=2*pi*k/segs;verts.append(tuple(centers[j]+rad*(u*cos(a)+v*sin(a))))
  for j in range(2*len(centers)-1):
   for k in range(segs):
    r=j*segs+k;t=j*segs+(k+1)%segs
    faces.append((r,t,t+segs,r+segs))
  me=bpy.data.meshes.new('壶嘴分段截面');me.from_pydata(verts,[],faces);me.update();o=newobj('渐收壶嘴 · 双层管壁',me,C)
  for mt in [jade,inside,bronze]:me.materials.append(mt)
  for face in me.polygons:
   j=face.index//segs;face.use_smooth=True;face.material_index=2 if j==len(centers)-1 else 1 if j>=len(centers) else 0
  m=o.modifiers.new('曲面细分','SUBSURF');m.levels=1;m.render_levels=2
 spout()
 for i in [-1,1]:
  cyl('提梁铰链',(x+i*.064,y,z+.071),.009,.018,bronze,.0016,'X')
  cyl('轴销',(x+i*.074,y,z+.071),.0051,.006,wood,.00085,'X')
 curve('弧形黄铜提梁',[(x-.071,y,z+.071),(x-.076,y,z+.107),(x-.058,y,z+.142),(x-.030,y,z+.157),(x,y,z+.161),(x+.030,y,z+.157),(x+.058,y,z+.142),(x+.076,y,z+.107),(x+.071,y,z+.071)],.0043,bronze)
 curve('提梁握把',[(x-.043,y,z+.152),(x-.02,y,z+.1595),(x,y,z+.1615),(x+.02,y,z+.1595),(x+.043,y,z+.152)],.0072,honey)
 for j in range(-10,11):
  xx=j*.00395;zz=.1615-.0096*(xx/.043)**2
  o=tor('藤编绕线',(x+xx,y,z+zz),.00724,.00081,wood,'X');o.rotation_euler.y=pi/2+.43*xx/.043
 for index,(a,b,r,mat,mt) in enumerate([(.058,-.059,.038,clay,drink),(.123,.046,.039,jade,darktea)],1):
  into('0'+str(index+3)+' · 茶盏与杯托')
  lathe('杯托 · '+str(index),(a,b,.0211),[(0,0),(.031,0),(.039,.001),(.047,.004),(.048,.006),(.047,.007),(.043,.0065),(.034,.004),(0,.004)],wood,84)
  v=.0251
  lathe('茶盏 · '+str(index),(a,b,v),[(0,0),(.017,0),(.019,.001),(.019,.004),(.024,.006),(.03,.011),(.034,.018),(.036,.025),(r,.039),(r-.001,.041),(r-.003,.041),(r-.004,.039),(.032,.026),(.03,.02),(.026,.014),(.019,.009),(0,.007)],mat)
  tor('金边',(a,b,v+.0403),r-.0019,.00096,bronze)
  cyl('茶汤',(a,b,v+.0323),.03355,.0017,mt,.0006)
  tor('液面弯月线',(a,b,v+.033),.0328,.00036,mt)
 finish('03-青釉茶席','练习一　选择茶盏侧面母线，把杯口向外推 2 毫米并同步调整金边。\n练习二　壶嘴使用内外两层截面与细分曲面，关闭细分比较。\n练习三　托盘的竹片可用阵列间距与数量调整。该场景供外观练习，壶嘴没有打通至内腔。',((0,0,.079),.41,0,(.55,-1.57,1.10),'bfc4b5',1.255,.33))
tea()

