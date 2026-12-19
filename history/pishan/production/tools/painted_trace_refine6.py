from pathlib import Path
p=Path(r'tools/painted_trace_clearance.gd');s=p.read_text(encoding='utf-8-sig');s=s.replace("for p in floor:mask.append(p-Vector2(0,10.0))", "var headroom:float=12.5 if item.kind=='stair' else 10.0\n  for p in floor:mask.append(p-Vector2(0,headroom))")
s=s.replace("'headroom_source_pixels':10.0", "'headroom_source_pixels':10.0,'stair_slope_and_half_width_allowance_source_pixels':2.5,'stair_mask_headroom_source_pixels':12.5")
p.write_text(s,encoding='utf-8')
