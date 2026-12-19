from pathlib import Path
from PIL import Image,ImageDraw
import numpy as np
from scipy.ndimage import distance_transform_edt
import json,hashlib
root=Path(r".")
base=root/"assets/map/mossy-cavern/huashan-oct02"
data=json.loads((base/"frozen-geometry.json").read_text(encoding="utf-8-sig"))
scale=3.0
origin=(0,-3400)
size=(4000,2268)
mask=Image.new("1",size,0)
draw=ImageDraw.Draw(mask)
for solid in data["solids"]:
    draw.polygon([(round((p[0]-origin[0])/scale),round((p[1]-origin[1])/scale)) for p in solid],fill=1)
occupancy=np.asarray(mask,dtype=np.uint8)
distance=distance_transform_edt(occupancy)*scale
gy,gx=np.gradient(distance)
norm=np.sqrt(gx*gx+gy*gy)+1e-7
# R is scalar distance, G/B encode outward normal for directional rim brightness.
encoded=np.zeros((size[1],size[0],3),dtype=np.uint8)
encoded[:,:,0]=np.round(np.clip(distance/384,0,1)*255).astype(np.uint8)
encoded[:,:,1]=np.round(np.clip(-gx/norm*.5+.5,0,1)*255).astype(np.uint8)
encoded[:,:,2]=np.round(np.clip(-gy/norm*.5+.5,0,1)*255).astype(np.uint8)
target=base/"solid-distance-data.png"
Image.fromarray(encoded).save(target)
print("GEOMETRY_DATA solids=%d rooms=%d corridors=%d texture=%s alpha=none"% (len(data["solids"]),len(data["rooms"]),len(data["corridors"]),size))


manifest_path=root/"assets/map/mossy-cavern/art-manifest.json"
manifest=json.loads(manifest_path.read_text(encoding="utf-8"))
manifest["environment_upgrade_2026_10_02"]["geometry_distance_data"]={"path":"huashan-oct02/solid-distance-data.png","sha256":hashlib.sha256(target.read_bytes()).hexdigest(),"source":"frozen-geometry.json: exact collision polygon union; metadata only, not creative visual artwork","origin_world":origin,"dimensions_px":size,"world_units_per_pixel":scale,"channels":"R=inside-solid distance /384; GB=outward normal mapped to 0..1","edge_policy":"The real Polygon2D still clips every visible pixel. The sampled field only affects shading, never collision.","geometry_sha256":hashlib.sha256((base/"frozen-geometry.json").read_bytes()).hexdigest(),"regeneration":"Re-export with tools/art_oct02_export_geometry.gd and process tools/art_oct02_distance.py after changing terrain."}
manifest_path.write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")

contract={"geometry_sha256":data["geometry_sha256"],"terrain_source_sha256":data["terrain_source_sha256"],"dimensions_px":size,"origin_world":origin,"world_units_per_pixel":scale,"distance_range":384,"mask_semantics":"solid union; shading only; actual Polygon2D clips all pixels"}
(base/"distance-contract.json").write_text(json.dumps(contract,ensure_ascii=False,indent=2),encoding="utf-8")
manifest["environment_upgrade_2026_10_02"]["geometry_distance_data"]["world_geometry_sha256"]=data["geometry_sha256"]
manifest["environment_upgrade_2026_10_02"]["geometry_distance_data"]["terrain_source_sha256"]=data["terrain_source_sha256"]
manifest_path.write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")
