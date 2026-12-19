from pathlib import Path
root=Path(r".")
s=(root/"tools/capture_map_preview.gd").read_text(encoding="utf-8")
s=s.replace('const OUTPUT_DIR := "res://generatedpreviews"','const OUTPUT_DIR := "res://generatedpreviews/art-oct02"')
s=s.replace('\tawait create_timer(15.0).timeout','''	var prop_counts: Dictionary = {}
	for accent in scene.get_children():
		if not accent.name.begins_with("PaintedAccent_"):
			continue
		for sprite in accent.get_children():
			if sprite is Sprite2D and sprite.texture != null:
				var path: String = sprite.texture.resource_path
				prop_counts[path] = int(prop_counts.get(path, 0)) + 1
	print("ART_PROP_COUNTS=%s" % JSON.stringify(prop_counts))
''')
(root/"tools/art_oct02_capture.gd").write_text(s,encoding="utf-8")
print("Independent GUI art capture ready.")

