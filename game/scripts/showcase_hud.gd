@tool
class_name ShowcaseHudCanvas
extends Node2D
## Лаконичный верхний HUD шоукейса «Ниже звона» (строго полоса y = 0..20).
## Вынесен в самостоятельный узел сцены main.tscn с предпросмотром в редакторе Godot!

@export var hp: int = 3:
	set(v):
		hp = v
		queue_redraw()

@export var max_hp: int = 3:
	set(v):
		max_hp = maxi(1, v)
		queue_redraw()

@export var bell_pier_rung: bool = false:
	set(v):
		bell_pier_rung = v
		queue_redraw()

@export var bell_great_rung: bool = false:
	set(v):
		bell_great_rung = v
		queue_redraw()

@export var room_title: String = "КОЛОКОЛЬНЫЙ ПРИЧАЛ":
	set(v):
		room_title = v
		queue_redraw()

@export var audit_active: bool = false:
	set(v):
		audit_active = v
		queue_redraw()

var finale_alpha: float = 0.0


func _ready() -> void:
	# Включаем LINEAR-фильтр для HUD-слоя, чтобы векторные шрифты рендерились кристально чётко в HD/Retina!
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(480.0, 21.0)), Color(0.035, 0.045, 0.08, 0.68))
	draw_line(Vector2(0.0, 21.0), Vector2(480.0, 21.0), Color(0.38, 0.50, 0.64, 0.50), 1.0)

	for i in max_hp:
		var px: float = 10.0 + float(i) * 11.0
		draw_rect(Rect2(Vector2(px - 1.0, 6.0), Vector2(9.0, 8.0)), Color("#14121b"))
		var col: Color = Color("#e3bc68") if i < hp else Color("#282e3b")
		draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 6.0)), col)
		if i < hp:
			draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 2.0)), Color("#fff2cc"))

	for b in 2:
		var bx: float = 54.0 + float(b) * 14.0
		var by: float = 10.5
		var rung: bool = bell_pier_rung if b == 0 else bell_great_rung
		var pts := PackedVector2Array([
			Vector2(bx, by - 4.0),
			Vector2(bx + 4.0, by),
			Vector2(bx, by + 4.0),
			Vector2(bx - 4.0, by),
		])
		draw_colored_polygon(pts, Color("#7ff0e6") if rung else Color("#2a3444"))
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color("#12161e"), 1.0)

	if font != null:
		var title_str: String = room_title + (" [AUDIT]" if audit_active else "")
		draw_string(font, Vector2(150.0, 15.0), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.0, 0.0, 0.0, 0.65))
		draw_string(font, Vector2(149.0, 14.0), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#eef5ff"))
		var hint_str: String = "A/D · SPACE · J · F1 · F11"
		draw_string(font, Vector2(335.0, 14.5), hint_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.0, 0.0, 0.0, 0.6))
		draw_string(font, Vector2(334.0, 14.0), hint_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#c3d8ee"))
