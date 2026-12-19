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

def radio():
 reset()
 shell=material('海湾蓝搪瓷','276966',.34,.25);dark=material('深色橡胶','172826',.05,.47)
 saffron=material('蜜蜡金属','e2ae68',.72,.27);cream=material('米白树脂','f3dfbd',.08,.29)
 ink=material('显示窗','0c201f',.18,.21);orange=material('刻度指针','fa592c',.3,.3,.24)
 dial=material('微光示数','ffdc99',.1,.34,.58);brn=material('手柄皮革','9c512f',.02,.4)
 steel=material('天线','b2bfbb',.82,.2)
 box('机身 · 17 毫米圆角',(0,0,.091),(.268,.098,.164),shell,.017,8)
 box('面板衬边',(0,-.042,.091),(.257,.023,.152),saffron,.011,7)
 box('奶油色前面板',(0,-.045,.091),(.253,.021,.148),cream,.0103,7)
 for i in [-1,1]:
  for j in [-1,1]:cyl('防滑支脚',(i*.098,j*.029,.006),.013,.012,dark,.002)
 into('02 · 喇叭和格栅')
 cx,cz=-.056,.092
 cyl('扬声器包边',(cx,-.057,cz),.061,.0094,shell,.002,'Y')
 cyl('下沉式网面',(cx,-.062,cz),.056,.004,ink,.001,'Y')
 tor('亮金内缘',(cx,-.064,cz),.056,.0015,saffron,'Y')
 for i in range(-11,12):
  zz=.00455*i;dx=math.sqrt(.0535**2-zz**2)
  box('横栅 %02d'%(i+12),(cx,-.0658,cz+zz),(2*dx,.0033,.00212),shell,.001,3)
 for i in range(-13,14):
  dx=.0037*i;h=math.sqrt(.053**2-dx**2)
  box('网底织线',(cx+dx,-.0645,cz),(.00065,.00065,h*2),dark,.0002,2)
 cyl('音盆标牌',(cx,-.068,cz),.0112,.0043,saffron,.00095,'Y')
 cyl('标牌嵌件',(cx,-.0702,cz),.0087,.0014,cream,.00032,'Y')
 label('铭牌','N', (cx,-.0711,cz),.010,shell)
 into('03 · 调谐与音量')
 box('窗框',(.063,-.0565,.125),(.106,.008,.044),saffron,.0038)
 box('背光窗',(.063,-.0602,.125),(.101,.005,.038),ink,.00235)
 linear(box('刻度 · 短',(.019,-.0632,.124),(.00046,.00055,.005),dial,.00016,2),45,(.002,0,0))
 linear(box('刻度 · 长',(.019,-.06325,.126),(.00083,.00058,.009),dial,.00015,2),12,(.008,0,0))
 for j,s in enumerate(['88','92','96','100','104','108']):label('调频刻度 '+s,s,(.022+.016*j,-.0636,.135),.0055,cream)
 box('调台定位线',(.071,-.0638,.125),(.00136,.00072,.032),orange,.00025)
 label('频段标记','FM      /      MHz',(.045,-.0637,.114),.0049,dial)
 for x,angle,n in [(.036,.62,'音量'),(.091,-.7,'调台')]:
  z=.063
  cyl(n+'座',(x,-.0585,z),.021,.008,shell,.0017,'Y')
  cyl(n+'黄铜外圈',(x,-.064,z),.017,.012,saffron,.0016,'Y')
  cyl(n+'旋钮',(x,-.071,z),.0145,.008,cream,.0021,'Y')
  box('定位线',(x+.009*sin(angle),-.0752,z+.009*cos(angle)),(.00172,.0009,.0084),shell,.00039).rotation_euler.y=angle
  for j in range(13):
   a=radians(-124+248*j/12)
   orb('点刻度',(x+.023*sin(a),-.0558,z+.023*cos(a)),(.00083,.00055,.00083),shell)
  label('旋钮下标','VOL' if x<.05 else 'TUNE',(x,-.056,.034),.0069,shell)
 label('箱体代号','B A Y     /     8 6',(.063,-.0561,.0943),.0073,shell)
 into('04 · 把手和拉杆天线')
 for i in [-1,1]:
  box('把手座',(i*.084,.002,.174),(.024,.023,.009),saffron,.0038)
  box('提柄侧柱',(i*.084,.002,.191),(.009,.014,.033),saffron,.0038)
 box('提柄顶梁',(0,.002,.207),(.177,.014,.012),saffron,.0048)
 box('皮革包覆',(0,.002,.207),(.127,.020,.017),brn,.0079,6)
 for i in [-1,1]:box('金属束圈',(i*.060,.002,.207),(.004,.021,.0176),saffron,.0017)
 cyl('天线轴套',(-.11,.026,.175),.006,.014,steel,.001)
 def linepole(a,b,r,mt):
  a=V(a);b=V(b);o=cyl('伸缩杆',(a+b)/2,r,(b-a).length,mt,.00015);o.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler()
 linepole((-.11,.026,.182),(-.134,.027,.215),.0023,steel);linepole((-.134,.027,.215),(-.156,.028,.245),.00135,steel)
 orb('天线端帽',(-.156,.028,.245),(.003,.003,.003),saffron)
 linear(box('侧散热缝',(.134,.001,.054),(.001,.056,.0029),dark,.00043),10,(0,0,.0072))
 for i in range(4):box('频段切换键',(.033+.011*i,-.017,.175),(.009,.017,.0065),orange if i==0 else cream,.002)
 finish('02-海湾收音机','练习一　主机身倒角宽度 17 毫米，调整宽度和段数观察高光。\n练习二　长短刻度、侧面散热缝来自线性阵列。试试间距与重复次数。\n练习三　旋钮、调频窗与提手均在独立集合，可单独拆解。',((-.01,0,.119),.303,0,(.84,-1.8,.70),'c5b296',1.38,.34))
radio()

