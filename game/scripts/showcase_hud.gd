@tool
class_name ShowcaseHudCanvas
extends Node2D
## Лаконичный верхний HUD шоукейса «Ниже звона» (строго полоса y = 0..21).
## Вынесен в самостоятельный узел сцены main.tscn с предпросмотром в редакторе Godot!
## Отображает: HP, 2 колокола, шкалу выносливости (Stamina из GAS), название комнаты и подсказку клавиш.

@export var hp: int = 3:
	set(v):
		hp = v
		queue_redraw()

@export var max_hp: int = 3:
	set(v):
		max_hp = maxi(1, v)
		queue_redraw()

@export var stamina: float = 100.0:
	set(v):
		var nv: float = clampf(v, 0.0, max_stamina)
		if absf(stamina - nv) > 0.05:
			stamina = nv
			queue_redraw()

@export var max_stamina: float = 100.0:
	set(v):
		max_stamina = maxf(1.0, v)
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

@export var clock_text: String = "":
	set(v):
		if clock_text != v:
			clock_text = v
			queue_redraw()

@export var audit_active: bool = false:
	set(v):
		audit_active = v
		queue_redraw()

var finale_alpha: float = 0.0
var _stamina_flash_t: float = 0.0


func _ready() -> void:
	# Включаем LINEAR-фильтр для HUD-слоя, чтобы векторные шрифты рендерились кристально чётко в HD/Retina!
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	queue_redraw()


func trigger_low_stamina_flash() -> void:
	_stamina_flash_t = 0.36
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _stamina_flash_t > 0.0:
		_stamina_flash_t = maxf(0.0, _stamina_flash_t - delta)
		queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(480.0, 21.0)), Color(0.035, 0.045, 0.08, 0.72))
	draw_line(Vector2(0.0, 21.0), Vector2(480.0, 21.0), Color(0.38, 0.50, 0.64, 0.50), 1.0)

	# 1. Здоровье (HP pips)
	for i in max_hp:
		var px: float = 8.0 + float(i) * 10.0
		draw_rect(Rect2(Vector2(px - 1.0, 6.0), Vector2(9.0, 8.0)), Color("#14121b"))
		var col: Color = Color("#e3bc68") if i < hp else Color("#282e3b")
		draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 6.0)), col)
		if i < hp:
			draw_rect(Rect2(Vector2(px, 7.0), Vector2(7.0, 2.0)), Color("#fff2cc"))

	# 2. Колокола (Причал + Восьмой Звон)
	for b in 2:
		var bx: float = 46.0 + float(b) * 12.0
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

	# 3. Выносливость (GAS Stamina Bar)
	var st_ratio: float = clampf(stamina / maxf(1.0, max_stamina), 0.0, 1.0)
	var flash_w: float = clampf(_stamina_flash_t / 0.36, 0.0, 1.0)
	var bar_x: float = 70.0
	var bar_y: float = 7.0
	var bar_w: float = 64.0
	var bar_h: float = 7.0
	var frame_col: Color = Color("#12161e").lerp(Color("#ef4444"), flash_w * 0.85)
	var border_col: Color = Color("#466078").lerp(Color("#ff6b6b"), flash_w)
	draw_rect(Rect2(Vector2(bar_x - 1.0, bar_y - 1.0), Vector2(bar_w + 2.0, bar_h + 2.0)), frame_col)
	draw_rect(Rect2(Vector2(bar_x, bar_y), Vector2(bar_w, bar_h)), Color("#1d2633"))
	var fill_w: float = floorf(bar_w * st_ratio)
	if fill_w > 0.0:
		var fill_col: Color = Color("#4de09d") if st_ratio > 0.25 else Color("#f5a623")
		if flash_w > 0.01:
			fill_col = fill_col.lerp(Color("#ff5c6c"), flash_w * 0.75)
		draw_rect(Rect2(Vector2(bar_x, bar_y), Vector2(fill_w, bar_h)), fill_col)
		draw_rect(Rect2(Vector2(bar_x, bar_y), Vector2(fill_w, 2.0)), fill_col.lightened(0.32))
	# Тонкие засечки на 25% / 50% / 75% и рамка шкалы
	for q in range(1, 4):
		var tx: float = bar_x + bar_w * (float(q) * 0.25)
		draw_line(Vector2(tx, bar_y), Vector2(tx, bar_y + bar_h), Color(0.05, 0.07, 0.11, 0.55), 1.0)
	draw_rect(Rect2(Vector2(bar_x - 1.0, bar_y - 1.0), Vector2(bar_w + 2.0, bar_h + 2.0)), border_col, false, 1.0)

	if font != null:
		var title_str: String = room_title + (" [AUDIT]" if audit_active else "")
		draw_string(font, Vector2(146.0, 14.5), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.0, 0.0, 0.0, 0.65))
		draw_string(font, Vector2(145.0, 13.5), title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#eef5ff"))
		if clock_text != "":
			draw_string(font, Vector2(288.0, 14.5), clock_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.0, 0.0, 0.0, 0.65))
			draw_string(font, Vector2(287.0, 14.0), clock_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#f2d49b"))
		var hint_str: String = "A/D · J/K · F1 · F9 · F11"
		draw_string(font, Vector2(333.0, 14.5), hint_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.0, 0.0, 0.0, 0.6))
		draw_string(font, Vector2(332.0, 14.0), hint_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#c3d8ee"))
