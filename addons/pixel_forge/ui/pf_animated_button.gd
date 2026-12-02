@tool
class_name PFAnimatedButton
extends Button
## Модуль Д10: Pixel UI Engine — Анимированная пиксельная кнопка:
## - Чёткая 1px рамка без сглаживания, пружинный отклик при наведении/нажатии и сдвиг на 1px вниз;
## - Встроенные пресеты PFUiPreset и сигнал ui_sound_requested("hover" | "click").

signal ui_sound_requested(kind: String)

@export_enum("custom", "jade_resonance", "cathedral_brass", "blood_gothic", "clean_retro") var preset_name: String = "jade_resonance":
	set(v):
		preset_name = v
		if v != "custom":
			PFUiPreset.builtin(v).apply_to(self)

@export var normal_bg: Color = Color(0.05, 0.07, 0.12, 0.86)
@export var hover_bg: Color = Color(0.09, 0.14, 0.21, 0.94)
@export var border_color: Color = Color("#4a6678")
@export var accent_color: Color = Color("#7cf0e4")
@export var text_color: Color = Color("#eef5e8")
@export_range(6, 20, 1) var pixel_font_size: int = 8
@export var spring_hover_scale: float = 1.06

var _cur_scale: float = 1.0
var _target_scale: float = 1.0
var _hovered: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	focus_mode = Control.FOCUS_NONE
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFUiPreset.builtin(preset_name).apply_to(self)
	else:
		apply_pixel_style()
	mouse_entered.connect(_on_hover_enter)
	mouse_exited.connect(_on_hover_exit)
	button_down.connect(_on_btn_down)
	button_up.connect(_on_btn_up)


func apply_pixel_style() -> void:
	var st_norm := _make_box(normal_bg, border_color)
	var st_hov := _make_box(hover_bg, accent_color)
	var st_press := _make_box(hover_bg.darkened(0.22), accent_color.lightened(0.2))
	add_theme_stylebox_override("normal", st_norm)
	add_theme_stylebox_override("hover", st_hov)
	add_theme_stylebox_override("pressed", st_press)
	add_theme_stylebox_override("focus", st_hov)
	add_theme_color_override("font_color", text_color)
	add_theme_color_override("font_hover_color", accent_color.lightened(0.25))
	add_theme_color_override("font_pressed_color", Color.WHITE)
	add_theme_font_size_override("font_size", pixel_font_size)


func _make_box(bg: Color, bdr: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = bdr
	s.set_border_width_all(1)
	s.set_content_margin_all(3)
	s.anti_aliasing = false
	return s


func _on_hover_enter() -> void:
	_hovered = true
	_target_scale = spring_hover_scale
	ui_sound_requested.emit("hover")


func _on_hover_exit() -> void:
	_hovered = false
	_target_scale = 1.0


func _on_btn_down() -> void:
	_target_scale = 0.94
	ui_sound_requested.emit("click")


func _on_btn_up() -> void:
	_target_scale = spring_hover_scale if _hovered else 1.0


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	pivot_offset = size * 0.5
	_cur_scale = PFGrid.damp_float(_cur_scale, _target_scale, 18.0, minf(delta, 0.05))
	scale = Vector2(_cur_scale, _cur_scale)
