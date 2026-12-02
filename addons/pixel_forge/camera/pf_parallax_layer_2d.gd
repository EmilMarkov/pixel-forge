@tool
class_name PFParallaxLayer2D
extends Node2D
## Слой расширенного параллакса (Advanced Parallax):
## - depth_factor: 0.0 = далёкое небо, 0.25..0.8 = средние планы, 1.0 = игровой слой, >1.0 = передний план;
## - Воздушная перспектива (автоматическое смешивание тона дальних слоёв с aerial_haze_color);
## - Горизонтальный автодрейф (облака/туман) и опциональное пиксельное зацикливание.

@export_range(0.0, 1.5, 0.02) var depth_factor: float = 0.35
@export_range(0.0, 1.0, 0.05) var vertical_factor: float = 0.15
@export var auto_scroll_px_s: Vector2 = Vector2.ZERO
@export var wrap_width_px: float = 0.0
@export var base_tint: Color = Color.WHITE
@export_range(0.0, 1.0, 0.05) var aerial_override: float = -1.0

var _origin_pos: Vector2 = Vector2.ZERO
var _scroll_accum: Vector2 = Vector2.ZERO
var _captured_origin: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_origin_pos = position
	_captured_origin = true


func update_from_camera(cam_delta: Vector2, dt: float, haze_col: Color, haze_strength: float, wind_mult: float, snap: bool) -> void:
	if not _captured_origin:
		_origin_pos = position
		_captured_origin = true

	_scroll_accum += auto_scroll_px_s * wind_mult * dt
	var shift_x: float = cam_delta.x * (1.0 - depth_factor) + _scroll_accum.x
	var shift_y: float = cam_delta.y * (1.0 - vertical_factor) + _scroll_accum.y
	if wrap_width_px > 4.0:
		shift_x = fposmod(shift_x, wrap_width_px)

	var next_p: Vector2 = _origin_pos + Vector2(shift_x, shift_y)
	position = PFGrid.snap_vec2(next_p) if snap else next_p

	# Автоматическая воздушная перспектива: чем меньше depth_factor (< 1.0), тем сильнее дымка
	var dist_weight: float = clampf(1.0 - depth_factor, 0.0, 1.0)
	var eff_haze: float = aerial_override if aerial_override >= 0.0 else (dist_weight * haze_strength)
	var graded: Color = base_tint.lerp(haze_col, clampf(eff_haze, 0.0, 0.85))
	graded.a = base_tint.a
	modulate = graded
