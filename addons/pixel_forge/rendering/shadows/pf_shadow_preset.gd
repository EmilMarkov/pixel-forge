@tool
class_name PFShadowPreset
extends PFPreset
## Пресет теней Pixel Forge (контактный овал, псевдообъём, направленная тень по высоте).

@export var shadow_color: Color = Color(0.03, 0.04, 0.11, 0.62)
@export var contact_radius: Vector2 = Vector2(10.0, 3.0)
@export var sun_direction: Vector2 = Vector2(0.45, 0.18)
@export var cast_silhouette: bool = true
@export_range(-1.2, 1.2, 0.02) var silhouette_skew: float = 0.36
@export_range(0.1, 1.0, 0.02) var silhouette_scale_y: float = 0.34
@export_range(0.05, 0.95, 0.02) var silhouette_opacity: float = 0.44


func apply_to(target: Node) -> void:
	if target is PFDropShadow2D:
		var ds: PFDropShadow2D = target as PFDropShadow2D
		ds.shadow_color = shadow_color
		ds.contact_radius = contact_radius
		ds.sun_direction = sun_direction
		ds.cast_silhouette = cast_silhouette
		ds.silhouette_skew = silhouette_skew
		ds.silhouette_scale_y = silhouette_scale_y
		ds.silhouette_opacity = silhouette_opacity
		ds.rebuild_shadow()
	elif target is PFHeightShadow2D:
		var hs: PFHeightShadow2D = target as PFHeightShadow2D
		hs.shadow_color = shadow_color
		hs.sun_direction = sun_direction
		hs.queue_redraw()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["shadow_color"] = "#" + shadow_color.to_html(true)
	d["contact_radius"] = [contact_radius.x, contact_radius.y]
	d["sun_direction"] = [sun_direction.x, sun_direction.y]
	d["silhouette_skew"] = silhouette_skew
	return d


static func builtin(id: String) -> PFShadowPreset:
	var p := PFShadowPreset.new()
	p.module_id = "pixel_shadow"
	p.preset_id = id
	match id:
		"contact_oval":
			p.display_name = "Контактный овал (платформер)"
			p.description = "Чёткая двухуровневая контактная тень под ногами, сжимающаяся при прыжке."
			p.shadow_color = Color(0.02, 0.03, 0.09, 0.68)
			p.contact_radius = Vector2(10.0, 3.0)
			p.sun_direction = Vector2(0.0, 0.15)
			p.cast_silhouette = false
			p.silhouette_skew = 0.0
			p.silhouette_scale_y = 0.25
			p.silhouette_opacity = 0.35
		"side_drop":
			p.display_name = "Боковая тень с силуэтом"
			p.description = "Контактная тень + отброшенный на пол квантованный силуэт спрайта."
			p.shadow_color = Color(0.03, 0.04, 0.11, 0.62)
			p.contact_radius = Vector2(10.0, 3.0)
			p.sun_direction = Vector2(0.45, 0.16)
			p.cast_silhouette = true
			p.silhouette_skew = 0.38
			p.silhouette_scale_y = 0.32
			p.silhouette_opacity = 0.44
		"long_sunset":
			p.display_name = "Длинная тень (низкое солнце)"
			p.description = "Вытянутый диагональный силуэт при низком боковом свете фонаря или заката."
			p.shadow_color = Color(0.04, 0.03, 0.10, 0.56)
			p.contact_radius = Vector2(11.0, 3.0)
			p.sun_direction = Vector2(0.85, 0.24)
			p.cast_silhouette = true
			p.silhouette_skew = 0.72
			p.silhouette_scale_y = 0.44
			p.silhouette_opacity = 0.42
		"topdown_34":
			p.display_name = "Top-Down 3/4 (псевдообъём)"
			p.description = "Плотное контактное пятно и короткая проекция в сторону от верхнего источника."
			p.shadow_color = Color(0.02, 0.03, 0.08, 0.65)
			p.contact_radius = Vector2(9.0, 4.0)
			p.sun_direction = Vector2(0.30, 0.42)
			p.cast_silhouette = true
			p.silhouette_skew = 0.20
			p.silhouette_scale_y = 0.40
			p.silhouette_opacity = 0.40
		_:
			p.display_name = "Свободная тень"
	return p
