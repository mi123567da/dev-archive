from pathlib import Path
from PIL import Image
import json, hashlib, shutil
root=Path(r".")
asset=root/"assets/map/mossy-cavern"
out=asset/"huashan-oct02"
out.mkdir(exist_ok=True)
source=Path(r"inputs/scene-props.png")
shutil.copy2(source,out/"props-source.png")
im=Image.open(source).convert("RGBA")
w,h=im.size
files={}
for i,name in enumerate(["shrine","incense","bamboo","soul-lantern"]):
    x=(i%2)*w//2;y=(i//2)*h//2
    box=(x,y,(i%2+1)*w//2,(i//2+1)*h//2)
    cell=im.crop(box)
    bounds=cell.getchannel("A").point(lambda a:255 if a>16 else 0).getbbox()
    assert bounds and bounds[0]>4 and bounds[1]>4 and bounds[2]<cell.width-4 and bounds[3]<cell.height-4
    crop=(max(0,bounds[0]-4),max(0,bounds[1]-4),min(cell.width,bounds[2]+4),min(cell.height,bounds[3]+4))
    prop=cell.crop(crop)
    target=out/(name+".png");prop.save(target)
    alpha=prop.getchannel("A")
    files[name]={"path":str(target.relative_to(asset)).replace("\\","/"),"source_cell_px":box,"cell_alpha_crop_px":crop,"dimensions_px":list(prop.size),"sha256":hashlib.sha256(target.read_bytes()).hexdigest(),"alpha_range":list(alpha.getextrema()),"transparent_pixels":sum(a==0 for a in alpha.getdata()),"edge_touch":False,"anchor":"bottom center","z_index":-2,"collision":"none","occlusion_policy":"Always behind actors; short display height; base grounded on exact solid union."}
manifest=json.loads((asset/"art-manifest.json").read_text(encoding="utf-8"))
manifest["runtime_assets"]["stalk.png"]["display_height"]=28
manifest["runtime_assets"]["stalk.png"]["placement"]="Only the foot_root_secret entry; no green reeds in underworld"
manifest["runtime_assets"]["rock.png"]["display_heights"]=[29.9]
manifest["runtime_assets"]["rock-edge.png"]["role"]="Source-pack strip retained as rollback source, biome strip variants are sampled in material"
manifest["runtime_assets"]["column.png"]["parallax_factors"]=[0.1,0.2,0.3]
manifest["runtime_assets"]["column.png"]["placement"]="Three restrained cold-tinted depths; biome column variants used at runtime"
manifest["runtime_assets"]["stone-fill.png"]["policy"]="Mirrored UV; 130-unit exposed boundary depth fade; actual solid polygon clips all rim pixels"
manifest["runtime_build"]["rim_policy"]="Original nine biome textures remain active: fills in solid shader, rim strips blended within solid polygons, columns in parallax"
manifest["runtime_build"]["profiling"]="Existing PISHAN_PROFILE_ART counters retained; no FPS claim"
manifest["style"]="Unified broad-facet painted stone; subdued cold distance; Huashan votive landmarks and biome-specific low accents"
existing_distance=manifest.get("environment_upgrade_2026_10_02",{}).get("geometry_distance_data")
manifest["environment_upgrade_2026_10_02"]={"origin_type":"AI-generated through built-in image_gen, not source-pack crop","tool":"image_gen.imagegen built-in","source_image":"huashan-oct02/props-source.png","source_sha256":hashlib.sha256(source.read_bytes()).hexdigest(),"source_dimensions_px":list(im.size),"source_alpha_range":list(im.getchannel("A").getextrema()),"prompt_path":"huashan-oct02/props-source.prompt.txt","exact_prompt":(out/"props-source.prompt.txt").read_text(encoding="utf-8-sig").strip(),"visual_reference":"Existing ai-biome-atlas-source.png made visible immediately before generation; reference for material language, not claimed original author artwork","processing":"2x2 alpha cell extraction; crop to alpha>16 bounds with 4px margin; alpha preserved. No procedural art drawn.","files":files,"placement":"Main-route landmarks/gate approaches use incense; mountain loop and secret entrances use stone shrines; bamboo marks the bamboo secret; underworld loop joins/return and portal use soul lanterns. Exact solid-ground snapping. All below player render layer, none has collision.","rollback":"backups/2026-10-02-环境优化"}
if existing_distance:
    manifest["environment_upgrade_2026_10_02"]["geometry_distance_data"]=existing_distance
(asset/"art-manifest.json").write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")
(out/"props-extraction.json").write_text(json.dumps(files,ensure_ascii=False,indent=2),encoding="utf-8")
print(json.dumps(files,ensure_ascii=False))

