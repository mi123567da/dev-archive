"""Run in Blender 4.5 background mode to build the editable valley from its GLB."""
import bpy, math, os, json, numpy as np
from mathutils import Vector, Euler
from pathlib import Path
from math import radians
ROOT=Path(__file__).resolve().parent.parent
M=ROOT/'模型'
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0
f=M/'云钟山境-可编辑全景.glb'
result=bpy.ops.import_scene.gltf(filepath=str(f),merge_vertices=True,import_shading='NORMALS',import_pack_images=True)
assert result=={'FINISHED'}
s=bpy.context.scene
assert len(s.objects)>50
def collection(name):
 col=bpy.data.collections.new(name)
 s.collection.children.link(col)
 return col
def add(n,dat,col):
 obj=bpy.data.objects.new(n,dat)
 col.objects.link(obj)
 return obj
def sort(obj,col):
 if obj.name not in col.objects:col.objects.link(obj)
 for old in list(obj.users_collection):
  if old!=col:old.objects.unlink(obj)
groups=[collection(q) for q in ['01　远山与云海','02　山道与石栏','03　寺院与山门','04　钟亭与金莲','05　愿灯与山枫','06　大佛与背光','07　镜头与灯光','08　场景总控']]
obs=list(s.objects)
for o in obs:
 n=o.name
 parent=o.parent.name if o.parent else ''
 if ('山中坐像' in n or '坐像' in parent):i=5
 elif any(q in n for q in ['崖座','台基岩','岫','侧岭','近山','飞瀑','云海']):i=0
 elif any(q in n for q in ['渡云台','听松院','照心阶','望佛台','石栏','木桥']):i=1
 elif any(q in n for q in ['山门','山寺','朱门']):i=2
 elif any(q in n for q in ['钟','金莲','莲纹']) and '云钟山境' not in n:i=3
 elif any(q in n for q in ['愿灯','山枫','近松','经幡']):i=4
 else:i=7
 sort(o,groups[i])
 if o.type=='EMPTY':o.empty_display_size=.49
 if o.type=='MESH':
  me=o.data
  assert len(me.polygons)>0
  if me.color_attributes:
   ca=me.color_attributes[0]
   me.color_attributes.active_color=ca
  if i==5:
   # Keep the imported split normals on the face and drapery.
   o['造型源文件']='山中坐像.blend'
for c in list(bpy.data.collections):
 if c not in groups and not c.objects and not c.children:bpy.data.collections.remove(c)
# Animate the two pivots, keeping their geometry and origin intact.
pivots=[o for o in obs if o.name.startswith('山门扉')]
assert len(pivots)==2
for o in pivots:
 o.rotation_mode='XYZ'
 for frame in [1,70,115,210]:
  o.rotation_euler.z=(1 if o.location.x<0 else -1)*(1.485 if frame>=115 else 0)
  o.keyframe_insert(data_path='rotation_euler',index=2,frame=frame)
for o in obs:
 if o.name.startswith(('渡云钟','松涛钟','日照钟')):
  o.rotation_mode='XYZ'
  k=8 if o.name.startswith('渡') else 24 if o.name.startswith('松') else 40
  for j,a in enumerate([0,.33,-.23,.16,-.1,.04,0]):
   o.rotation_euler.y=-a
   o.keyframe_insert(data_path='rotation_euler',index=1,frame=k+6*j)
s.render.fps=24;s.frame_start=1;s.frame_end=210
s.unit_settings.system='METRIC'
s.render.engine='CYCLES';s.cycles.device='CPU';s.cycles.samples=12;s.cycles.max_bounces=3
s.cycles.diffuse_bounces=2;s.cycles.use_denoising=True
s.render.resolution_x=1600;s.render.resolution_y=960;s.render.resolution_percentage=100
s.render.image_settings.file_format='PNG';s.render.image_settings.color_mode='RGB'
s.render.filepath='//../图册/山寺渲染-'
s.view_settings.view_transform='AgX'
try:s.view_settings.look='AgX - Medium High Contrast'
except:pass
s.view_settings.exposure=.4
world=bpy.data.worlds.new('晨光');s.world=world
world.use_nodes=True
nodes=world.node_tree.nodes
bg=nodes.get('Background')
bg.inputs['Color'].default_value=(.52,.69,.84,1)
bg.inputs['Strength'].default_value=.85
# The background uses scene coordinates. Keep the softer neutral illumination for diffuse rays.
def wn(typ,x,y):
 n=nodes.new('ShaderNode'+typ);n.location=(x,y);return n
links=world.node_tree.links
tc=wn('TexCoord',-1040,430);sep=wn('SeparateXYZ',-870,420)
remap=wn('MapRange',-670,430)
remap.inputs['From Min'].default_value=-.73
remap.inputs['From Max'].default_value=-.03
ramp=wn('ValToRGB',-460,455)
ramp.color_ramp.elements[0].color=(.06,.24,.32,1)
ramp.color_ramp.elements[1].color=(2.5,1.76,.94,1)
ramp.color_ramp.elements.new(.56).color=(.42,.81,.94,1)
lp=wn('LightPath',-460,80);bgmix=wn('MixRGB',-130,400)
bgmix.inputs[1].default_value=(.63,.71,.85,1)
links.new(tc.outputs['Normal'],sep.inputs[0]);links.new(sep.outputs['Z'],remap.inputs[0])
links.new(remap.outputs[0],ramp.inputs[0]);links.new(lp.outputs[0],bgmix.inputs[0])
links.new(ramp.outputs[0],bgmix.inputs[2]);links.new(bgmix.outputs[0],bg.inputs[0])
bg.location=(95,380)
nodes.get('World Output').location=(360,380)
def sun(name,strength,angle,rgb,direction):
 dat=bpy.data.lights.new(name,'SUN')
 dat.energy=strength;dat.angle=radians(angle);dat.color=rgb
 o=add(name,dat,groups[6]);o.location=direction
 o.rotation_euler=(-Vector(direction)).to_track_quat('-Z','Y').to_euler()
sun('晨曦暖光',3.35,4.1,(1,.785,.49),(-60,-39,111))
sun('山谷侧光',1.47,6,(1,.56,.28),(-65,65,32))
s.view_layers[0].use_pass_mist=True
world.mist_settings.start=31
world.mist_settings.depth=286
world.mist_settings.falloff='LINEAR'
s.use_nodes=True
nt=s.node_tree;nt.nodes.clear()
def nd(op,x,y):
 a=nt.nodes.new('CompositorNode'+op);a.location=(x,y);return a
layers=nd('RLayers',-490,190)
fac=nd('Math',-260,-90);fac.operation='MULTIPLY';fac.inputs[1].default_value=.39
nt.links.new(layers.outputs['Mist'],fac.inputs[0])
mix=nd('MixRGB',-50,180);mix.blend_type='MIX';mix.inputs[2].default_value=(1.32,.88,.46,1)
nt.links.new(fac.outputs[0],mix.inputs[0]);nt.links.new(layers.outputs['Image'],mix.inputs[1])
out=nd('Composite',230,170);nt.links.new(mix.outputs[0],out.inputs[0])
def camera(n,p,target,lens,frame):
 cam=bpy.data.cameras.new(n)
 cam.lens=lens;cam.clip_start=.08;cam.clip_end=1400
 ob=add(n,cam,groups[6]);ob.location=p
 ob.rotation_euler=(Vector(target)-ob.location).to_track_quat('-Z','Y').to_euler()
 marker=s.timeline_markers.new(n,frame=frame);marker.camera=ob
 return ob
hero=camera('01 · 渡云远眺',(0,-53,7.58),(0,52,22.3),20.7,1)
camera('02 · 山门初开',(0,29.8,17.4),(0,64,23.1),19.4,65)
camera('03 · 望佛台',(0,65.3,20.4),(0,142,56),19.3,122)
camera('04 · 群峰鸟瞰',(48,-44,41),(-8,47,20),23.7,166)
s.frame_set(1);s.camera=hero
for area in bpy.context.screen.areas if bpy.context.screen else []:
 if area.type=='VIEW_3D':
  v=area.spaces.active;v.clip_end=1600;v.clip_start=.06
  v.region_3d.view_perspective='CAMERA';v.region_3d.view_camera_zoom=9;v.overlay.show_overlays=False
  v.shading.type='SOLID';v.shading.color_type='VERTEX';v.shading.light='STUDIO'
  v.shading.show_cavity=True;v.shading.cavity_type='WORLD'
bpy.ops.object.select_all(action='DESELECT')
bpy.context.view_layer.objects.active=hero
bpy.data.texts.new('从这里开始').write(
 '云钟山境  /  高模场景研究版\n\n时间轴 1、65、122、166 帧切换四台相机。70 至 115 帧山门打开。\n'
 '小键盘 0 在相机和透视视图之间切换，右上角可打开叠加层。\n'
 '建筑和山体按区域合批，编辑模式将指针放在一个零件上，按 L 选择相连几何。P 可分离。顶点颜色决定岩彩。台面和山崖另含两套 PBR 贴图。\n'
 '坐像按材质合并。面部曲线、手势和衣纹可在同目录的 山中坐像.blend 中调整。\n'
 '本文件有独立灯光和雾效。互动、天空、风、钟声及昼夜切换在双击游玩.html 中。\n')
# The imported placards must remain available even if the scene is moved.
for im in bpy.data.images:
 if im.source=='FILE' and not im.packed_file and im.has_data:im.pack()
out=M/'云钟山境-全景工程.blend'
bpy.ops.wm.save_as_mainfile(filepath=str(out),compress=True)
print('STATUS saved',out.stat().st_size,flush=True)
bpy.ops.wm.open_mainfile(filepath=str(out),load_ui=False,use_scripts=False)
s=bpy.context.scene
obj=[q for q in s.objects if q.type=='MESH']
report=dict(meshes=len(obj),faces=sum(len(q.data.polygons) for q in obj),verts=sum(len(q.data.vertices) for q in obj),colors=sum(int(bool(q.data.color_attributes)) for q in obj),cameras=len([o for o in s.objects if o.type=='CAMERA']),packed_images=sum(bool(i.packed_file) for i in bpy.data.images))
assert report['meshes']>=48 and report['faces']>1450000 and report['colors']>40 and report['cameras']==4 and report['packed_images']>=8,report
assert not any(i.source=='FILE' and not i.packed_file for i in bpy.data.images)
for f in [1,65,122,166]:
 s.frame_set(f)
 print('STATUS shot',f,s.camera.name,flush=True)
assert abs(next(o for o in s.objects if o.name.startswith('山门扉')).rotation_euler.z)>1
s.frame_set(1)
print('STATUS readback',json.dumps(report),flush=True)
(ROOT/'源码/全景回读.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
s.render.resolution_percentage=100;s.cycles.samples=8
s.render.filepath=str(ROOT/'图册/全景工程渲染.png')
bpy.ops.render.render(write_still=True)
print('STATUS rendered',flush=True)
