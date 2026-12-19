from pathlib import Path
p=Path(r'tools/painted_trace_build.py');s=p.read_text(encoding='utf-8')
s=s.replace("'935,374 948,381 962,389 977,393 991,401 1004,412'", "'932,355 944,367 959,379 976,387 994,388 1005,403 1018,409'")
s=s.replace("from PIL import Image,ImageDraw,ImageFont", "from PIL import Image,ImageDraw,ImageFont,ImageFilter")
s=s.replace("\n for fragment in s.get('collision_polygons',[s['polygon']]):d.polygon([tuple(v) for v in fragment],fill=c,outline=c[:3]+(180,))\n d.line(surface", "\n mask=Image.new('L',im.size);md=ImageDraw.Draw(mask)\n for fragment in s.get('collision_polygons',[s['polygon']]):md.polygon([tuple(v) for v in fragment],fill=255)\n fill=Image.new('RGBA',im.size,c[:3]+(0,));fill.putalpha(mask.point(lambda v:55 if v else 0));tint=Image.alpha_composite(tint,fill)\n edge=mask.filter(ImageFilter.FIND_EDGES).point(lambda v:180 if v else 0);outline=Image.new('RGBA',im.size,c[:3]+(0,));outline.putalpha(edge);tint=Image.alpha_composite(tint,outline);d=ImageDraw.Draw(tint)\n d.line(surface")
p.write_text(s,encoding='utf-8')
