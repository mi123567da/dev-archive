import bpy,os,sys,json,math,struct,hashlib,collections,mathutils
from pathlib import Path
M=Path(__file__).resolve().parent.parent
EX=M/'01-可导入范例';LOC=M/'02-本机工程两轮优化';NEW=M/'03-新作与教程';S=M/'04-生成脚本与验证'
B=Path('./blender')
focused=['01手机壳/k80pro.blend','01手机壳/k80pro挖孔_001.blend','电脑水冷设计/最终打印.blend','电脑水冷设计/风扇挡板.blend','电脑水冷设计/水冷设计.blend','清灰/刮板（榫）_001.blend','清灰/涂抹凝胶工具.blend','电脑水冷设计/风扇支架.blend']
def open_file(p):
 bpy.ops.wm.open_mainfile(filepath=str(p),load_ui=False,use_scripts=False)
 bpy.context.preferences.filepaths.save_version=0
def sha(p):
 with open(p,'rb') as f:return hashlib.sha256(f.read()).hexdigest()

import bmesh,csv
from mathutils import Vector,Matrix
def sig():
 return {ob.name:[ob.type,len(ob.data.vertices) if ob.type=='MESH' else 0,len(ob.data.polygons) if ob.type=='MESH' else 0,[m.type for m in ob.modifiers],[float(f'{n:.6g}') for row in ob.matrix_world for n in row]] for ob in bpy.context.scene.objects}
def save(p):
 bpy.context.preferences.filepaths.save_version=0
 bpy.ops.wm.save_as_mainfile(filepath=str(p),check_existing=False,compress=True,relative_remap=True)
def geometry(me):
 bm=bmesh.new();bm.from_mesh(me)
 try:
  xs=[v.co.x for v in bm.verts];ys=[v.co.y for v in bm.verts];zs=[v.co.z for v in bm.verts]
  bounds=[b for arr in [xs,ys,zs] for b in (min(arr),max(arr))]
  return len(bm.verts),len(bm.faces),sum(f.calc_area() for f in bm.faces),bounds,len([e for e in bm.edges if not e.is_manifold]),abs(bm.calc_volume(signed=True))
 finally:bm.free()
def optimize(me):
 a=geometry(me);temp=me.copy();bm=bmesh.new();bm.from_mesh(temp)
 # Collapse planar internal edges only. Reject the edit if any acceptance metric fails.
 try:
  bm.normal_update()
  bmesh.ops.dissolve_limit(bm,angle_limit=math.radians(.08),use_dissolve_boundaries=False,verts=bm.verts[:],edges=bm.edges[:],delimit={'NORMAL','MATERIAL','SEAM','SHARP','UV'})
  bm.to_mesh(temp);temp.update()
 finally:bm.free()
 b=geometry(temp);mx=max(1e-9,max(abs(x-y) for x,y in zip(a[3][::2],a[3][1::2])))
 db=max(abs(x-y) for x,y in zip(a[3],b[3]))/mx
 da=abs(a[2]-b[2])/max(a[2],1e-12);dv=abs(a[5]-b[5])/max(a[5],mx**3*1e-5)
 if b[1]<a[1] and b[1] and b[4]<=a[4] and db<.00001 and da<.0001 and (a[4]>0 or dv<.0002):
  return temp,a,b,'合并近共面边'
 bpy.data.meshes.remove(temp)
 return me,a,a,'保持几何'
def blank():
 bpy.ops.wm.read_factory_settings(use_empty=True)
 bpy.context.preferences.filepaths.save_version=0
def addnew(name,me):
 obj=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(obj);return obj
def run(index,p):
 src=B/p;name='%02d-'%index+src.stem;folder=LOC/name;folder.mkdir(exist_ok=True)
 compact=folder/'1-完整精简版.blend';study=folder/'2-轻量拆件版.blend'
 prev=sha(src)
 assert src.resolve().is_relative_to(B) and compact.resolve().is_relative_to(LOC) and study.resolve().is_relative_to(LOC)
 open_file(src)
 if index==5:
  for item in bpy.context.scene.objects:
   for m in item.modifiers:
    if m.type=='REMESH':m.show_viewport=False
  bpy.context.scene['水冷预览提示']='体素重构仅在视口暂时关闭，参数和渲染开关仍保留。拆件练习使用基础网格。'
 if bpy.context.object and bpy.context.object.mode!='OBJECT':bpy.ops.object.mode_set(mode='OBJECT')
 bpy.context.view_layer.update();before=sig()
 default_sum=sum(z[2] for z in before.values())
 if len(bpy.data.libraries):raise ValueError('linked library')
 # Keep original mesh, transforms, named objects and modifier stacks. Rebase relative paths in the compact variant.
 for img in bpy.data.images:
  if img.source=='FILE' and not img.packed_file:
   assert Path(bpy.path.abspath(img.filepath)).exists(),'missing texture'

 for screen in bpy.data.screens:
  for area in screen.areas:
   if area.type=='VIEW_3D':
    area.spaces.active.shading.type='SOLID'
    area.spaces.active.overlay.show_stats=True
 save(compact);open_file(compact);bpy.context.view_layer.update()
 assert sig()==before,'structure changed'
 dg=bpy.context.evaluated_depsgraph_get()
 pieces=[]
 for o in list(bpy.context.scene.objects):
  if o.type!='MESH' or len(o.data.polygons)<3:continue
  if o.display_type in ['WIRE','BOUNDS'] and len(o.data.polygons)<200:continue
  # Freeze evaluated geometry on a separate copy, never touch the saved editable stage.
  try:
   oe=o if index==5 else o.evaluated_get(dg)
   if index==5 or (oe.type=='MESH' and len(oe.data.polygons)>800000):
    data=o.data.copy()
   else:data=bpy.data.meshes.new_from_object(oe,preserve_all_data_layers=False,depsgraph=dg)
   geom=oe.matrix_world.to_3x3().to_4x4()
   if not data.polygons:continue
   data.transform(geom)
   if geom.determinant()<0:data.flip_normals()
   mesh,a,b,method=optimize(data)
   mm=(max(x-y for x,y in zip(b[3][1::2],b[3][::2])))
   if mm<1e-9:continue
   v=[tuple(x.co) for x in mesh.vertices];f=[tuple(x.vertices) for x in mesh.polygons]
   pieces.append((o.name,v,f,a,b,method,mm))
  except Exception as er:print('WARNCHK',o.name,str(er)[:120],flush=True);raise
 assert pieces
 blank();sc=bpy.context.scene
 sc.unit_settings.system='METRIC'
 sc.render.engine='BLENDER_WORKBENCH'
 shades=[(.055,.31,.30,1),(.84,.36,.13,1),(.27,.43,.54,1),(.74,.71,.57,1),(.37,.56,.47,1)]
 mats=[]
 for i,col in enumerate(shades):
  mat=bpy.data.materials.new('分件 %02d'%(i+1));mat.diffuse_color=col;mat.metallic=.25;mat.roughness=.32;mats.append(mat)
 largest=max(t[-1] for t in pieces)
 columns=math.ceil(math.sqrt(len(pieces)*1.33));numrows=math.ceil(len(pieces)/columns)
 for j,(nm,v,f,pre,post,method,mm) in enumerate(pieces):
  me=bpy.data.meshes.new(nm);me.from_pydata(v,[],f);me.update();ob=addnew('%02d · '%(j+1)+nm,me);me.materials.append(mats[j%len(mats)])
  center=Vector([(x+y)/2 for x,y in zip(post[3][::2],post[3][1::2])])
  me.transform(Matrix.Translation(-center))
  ob.location=((j%columns-(columns-1)/2)*largest*1.28,((numrows-1)/2-j//columns)*largest*1.28,0)
  ob['原件名称']=nm;ob['处理']=method;ob['原始面数']=pre[1];ob['精简面数']=post[1];ob['源模型尺寸已保留']=True
  ob['仅用于学习']=True
  partslog.append([name,nm,method,pre[0],post[0],pre[1],post[1],round(abs(pre[2]-post[2])/max(pre[2],1e-12)*100,6),max(abs(x-y) for x,y in zip(pre[3],post[3])),pre[4],post[4]])
 diag=largest*max(columns,numrows)*1.42
 cd=bpy.data.cameras.new('拆件总览');cam=addnew('拆件总览',cd);cam.location=Vector((.2,-.43,1)).normalized()*diag*2;cam.rotation_euler=(-cam.location).to_track_quat('-Z','Y').to_euler()
 cd.type='ORTHO';cd.ortho_scale=diag*1.42;cd.clip_start=max(.00001,diag*.0001);cd.clip_end=diag*6;sc.camera=cam
 for screen in bpy.data.screens:
  for area in screen.areas:
   if area.type=='VIEW_3D':
    sp=area.spaces.active;sp.overlay.show_stats=True;sp.overlay.show_floor=False;sp.overlay.show_axis_x=False;sp.overlay.show_axis_y=False;sp.overlay.show_extras=False
    sp.region_3d.view_location=(0,0,0);sp.region_3d.view_rotation=cam.rotation_euler.to_quaternion();sp.region_3d.view_distance=diag*1.04;sp.region_3d.view_perspective='ORTHO'
    sp.clip_start=max(.00001,diag*.0001);sp.clip_end=diag*12;sp.shading.color_type='MATERIAL';sp.shading.show_cavity=True
 sc['说明']='源文件的网格另存为拆件图，保持各零件大小，位置已重排。未做装配或打印公差验证。'
 sc.render.resolution_x=900;sc.render.resolution_y=720;sc.render.resolution_percentage=100
 save(study);open_file(study)
 assert len([o for o in bpy.context.scene.objects if o.type=='MESH'])==len(pieces)
 assert sha(src)==prev,'source changed'
 c0=sum(t[3][1] for t in pieces);c1=sum(t[4][1] for t in pieces)
 print('STATUS',name,'pieces',len(pieces),'faces',c0,c1,'sizes',src.stat().st_size,compact.stat().st_size,flush=True)
 return [name,str(src),prev,src.stat().st_size,compact.stat().st_size,study.stat().st_size,len(pieces),c0,c1,default_sum]
def write(path,cols,items):
 with open(path,'w',encoding='utf-8-sig',newline='') as f:
  w=csv.writer(f);w.writerow(cols);w.writerows(items)
summary=[];partslog=[]
def prevrows(file):
 with open(LOC/file,encoding='utf-8-sig',newline='') as f:
  return [x for x in list(csv.reader(f))[1:] if int(x[0][:2])<5]
if '--resume-after-four' in sys.argv and (LOC/'两轮优化对照.csv').exists() and (LOC/'逐零件验收.csv').exists():
 summary=prevrows('两轮优化对照.csv');partslog=prevrows('逐零件验收.csv')
 if len(summary)!=4:summary=[];partslog=[]
for i,fn in enumerate(focused,1):
 if i<=len(summary):continue
 summary.append(run(i,fn))
 write(LOC/'两轮优化对照.csv',['项目','本机源文件','原件SHA256','原字节','精简版字节','拆件版字节','分件数','处理前面数','处理后面数','原场景基础面数'],summary)
 write(LOC/'逐零件验收.csv',['项目','零件','操作','原顶点','新顶点','原多边形','新多边形','面积变化百分比','局部边界最大差','原非流形边','新非流形边'],partslog)

