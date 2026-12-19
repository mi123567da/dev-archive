extends RefCounted
## Crops are expressed in the actual source PNGs. The texture, including its
## transparent border, is never stretched to fit an arbitrary upright rectangle.
const CLOTH := preload("res://maps/trail_design/east_wind/ridge_0.png")
const BOARD := preload("res://maps/trail_design/east_wind/ridge_1.png")
const PLINTH := preload("res://maps/trail_design/east_wind/ridge_2.png")
const CRAG := preload("res://maps/trail_design/east_wind/ridge_3.png")

static func art(parent:Node,tex:Texture2D,at:Vector2,anchor:Vector2,s:Vector2,id:String) -> Sprite2D:
	var sprite:=Sprite2D.new()
	sprite.name=id
	sprite.texture=tex
	sprite.centered=false
	sprite.offset=-anchor
	sprite.position=at
	sprite.scale=s
	sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(sprite)
	return sprite

static func foot(parent:Node,pos:Vector2,w:float,h:float,shade:=Color.WHITE) -> Sprite2D:
	var sprite:=art(parent,PLINTH,pos,Vector2(314,260),Vector2(w/611.0,h/223.0),"Sunstone")
	sprite.modulate=shade
	return sprite

static func flag(parent:Node,base:Vector2,height:float,facing:=1) -> Sprite2D:
	return art(parent,CLOTH,base,Vector2(255,610),Vector2(facing,1)*height/600.0,"SunBanner")

static func signboard(parent:Node,words:String,pos:Vector2,w:float,h:float,em:float) -> void:
	art(parent,BOARD,pos,Vector2(312,316),Vector2(w/620.0,h/143.0),"CloudBoard")
	var label:=Label.new()
	label.text=words
	label.name="Inscription"
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	# Rasterise at twice the logical size for fractional world zoom.
	label.add_theme_font_size_override("font_size",roundi(2.0*em))
	label.add_theme_color_override("font_color",Color("ffe6b3"))
	label.add_theme_color_override("font_outline_color",Color("181a25"))
	label.add_theme_constant_override("outline_size",3)
	label.add_theme_constant_override("line_spacing",-4)
	label.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	label.scale=Vector2.ONE*0.5
	parent.add_child(label)
	label.size=Vector2(w*2.0,h*2.0)
	label.position=pos-label.size*0.25
	label.set_meta("ground_clearance",-label.position.y-label.size.y*0.5)

static func spur(parent:Node,pos:Vector2,w:float,h:float,side:=1) -> Sprite2D:
	var rock:=art(parent,CRAG,pos,Vector2(312,70),Vector2(side*w/609.0,h/519.0),"Crag")
	rock.modulate=Color("889baf")
	return rock
