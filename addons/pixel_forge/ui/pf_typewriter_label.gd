@tool
class_name PFTypewriterLabel
extends Control
## Модуль Д10: Pixel UI Engine — Печатная машинка с пиксельными эффектами текста:
## - Плавное посимвольное появление (chars_per_sec) с паузами на знаках препинания;
## - Эффекты букв: NONE, WAVE (плавная волна), SHAKE (тремор угрозы), RESONANCE_SHIMMER (перелив цвета);
## - 1px пиксельная тень, опциональная стилизованная рамка плашки и чёткий pixel-snap!

signal character_typed(ch: String)
signal text_completed()

enum TextEffect {
	NONE,
	WAVE,
	SHAKE,
	RESONANCE_SHIMMER,
}

@export_enum("custom", "jade_resonance", "cathedral_brass", "blood_gothic", "clean_retro") var preset_name: String = "jade_resonance":
	set(v):
		preset_name = v
		if v != "custom":
			PFUiPreset.builtin(v).apply_to(self)

@export var full_text: String = "ВОСЬМОЙ ЗВОН ПРОБУЖДЁН":
	set(v):
		full_text = v
		if Engine.is_editor_hint():
			_visible_chars = full_text.length()
			queue_redraw()

@export_range(4.0, 90.0, 1.0) var chars_per_sec: float = 28.0
@export var ignore_time_scale: bool = true
@export var text_effect: TextEffect = TextEffect.RESONANCE_SHIMMER
@export_range(0.5, 4.0, 0.5) var effect_amp_px: float = 1.0
@export_range(1.0, 14.0, 0.5) var effect_speed: float = 5.5
@export_range(7, 24, 1) var font_size: int = 10
@export var draw_panel_bg: bool = true
@export var panel_bg_color: Color = Color(0.05, 0.07, 0.12, 0.84)
@export var panel_border_color: Color = Color("#7cf0e4")
@export var text_color: Color = Color("#f5f0dc")
@export var shimmer_accent: Color = Color("#8ef8ee")
@export var shadow_color: Color = Color("#090b12")

var _visible_chars: int = 0
var _accum: float = 0.0
var _pause_t: float = 0.0
var _playing: bool = false
var _time: float = 0.0
var _fade_alpha: float = 1.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFUiPreset.builtin(preset_name).apply_to(self)
	if Engine.is_editor_hint():
		_visible_chars = full_text.length()
	queue_redraw()


func play_text(txt: String, effect_override: int = -1) -> void:
	full_text = txt
	if effect_override >= 0 and effect_override <= 3:
		text_effect = effect_override as TextEffect
	_visible_chars = 0
	_accum = 0.0
	_pause_t = 0.0
	_playing = true
	_fade_alpha = 1.0
	visible = true
	queue_redraw()


func skip_to_end() -> void:
	_visible_chars = full_text.length()
	_playing = false
	text_completed.emit()
	queue_redraw()


func set_fade_alpha(a: float) -> void:
	_fade_alpha = clampf(a, 0.0, 1.0)
	visible = _fade_alpha > 0.02
	queue_redraw()


func is_finished() -> bool:
	return not _playing and _visible_chars >= full_text.length()


func get_visible_char_count() -> int:
	return _visible_chars


func _process(delta: float) -> void:
	var raw_dt: float = delta
	if ignore_time_scale and not Engine.is_editor_hint() and Engine.time_scale > 0.001 and Engine.time_scale < 0.99:
		raw_dt = delta / Engine.time_scale
	var dt: float = clampf(raw_dt, 0.0, 0.05)
	if dt <= 0.0001:
		return
	_time += dt

	if _playing:
		if _pause_t > 0.0:
			_pause_t = maxf(0.0, _pause_t - dt)
		else:
			_accum += chars_per_sec * dt
			while _accum >= 1.0 and _visible_chars < full_text.length():
				_accum -= 1.0
				_visible_chars += 1
				var ch: String = full_text.substr(_visible_chars - 1, 1)
				character_typed.emit(ch)
				if ch in [".", ",", "!", "?", "—", "…"]:
					_pause_t = 0.14
					break
			if _visible_chars >= full_text.length():
				_playing = false
				text_completed.emit()
		queue_redraw()
	elif text_effect != TextEffect.NONE and visible and _fade_alpha > 0.02:
		queue_redraw()


func _draw() -> void:
	if _fade_alpha <= 0.02:
		return
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return

	var rect := Rect2(Vector2.ZERO, size)
	if draw_panel_bg and size.x > 4.0 and size.y > 4.0:
		var bg := Color(panel_bg_color.r, panel_bg_color.g, panel_bg_color.b, panel_bg_color.a * _fade_alpha)
		var bdr := Color(panel_border_color.r, panel_border_color.g, panel_border_color.b, panel_border_color.a * _fade_alpha)
		draw_rect(rect, bg, true)
		draw_rect(rect, bdr, false, 1.0)
		# Пиксельные уголки-засечки на рамке
		var corn := Color(bdr.r, bdr.g, bdr.b, minf(1.0, bdr.a * 1.15))
		draw_rect(Rect2(Vector2(2.0, 2.0), Vector2(2.0, 1.0)), corn)
		draw_rect(Rect2(Vector2(size.x - 4.0, 2.0), Vector2(2.0, 1.0)), corn)

	var shown: String = full_text.substr(0, clampi(_visible_chars, 0, full_text.length()))
	if shown.is_empty():
		return

	var total_w: float = font.get_string_size(full_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var start_x: float = floorf((size.x - total_w) * 0.5) if size.x > total_w + 6.0 else 6.0
	var base_y: float = floorf(size.y * 0.5 + float(font_size) * 0.36)
	var cur_x: float = start_x

	for i in shown.length():
		var ch: String = shown.substr(i, 1)
		var cw: float = font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var off := Vector2.ZERO
		var c: Color = text_color
		match text_effect:
			TextEffect.WAVE:
				off.y = roundf(sin(_time * effect_speed + float(i) * 0.55) * effect_amp_px)
			TextEffect.SHAKE:
				var sx: float = sin(_time * 42.0 + float(i) * 7.3)
				var sy: float = cos(_time * 38.0 + float(i) * 11.1)
				off = Vector2(roundf(sx * effect_amp_px), roundf(sy * effect_amp_px))
			TextEffect.RESONANCE_SHIMMER:
				var wv: float = 0.5 + 0.5 * sin(_time * effect_speed - float(i) * 0.42)
				c = text_color.lerp(shimmer_accent, pow(wv, 3.0) * 0.65)
				off.y = roundf(sin(_time * (effect_speed * 0.5) + float(i) * 0.38) * (effect_amp_px * 0.5))

		var gp := Vector2(roundf(cur_x + off.x), roundf(base_y + off.y))
		draw_string(font, gp + Vector2(1.0, 1.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(shadow_color.r, shadow_color.g, shadow_color.b, _fade_alpha * 0.9))
		draw_string(font, gp, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(c.r, c.g, c.b, _fade_alpha))
		cur_x += cw
