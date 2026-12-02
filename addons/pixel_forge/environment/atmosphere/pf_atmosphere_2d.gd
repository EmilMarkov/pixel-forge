@tool
class_name PFAtmosphere2D
extends Node2D
## Единый контроллер атмосферы сцены (Модуль 1.3 Atmospheric Engine 2D):
## - Воздушная пыль / искра / пыльца на целочисленной сетке;
## - Плывущие тени облаков;
## - Хелпер воздушной перспективы (apply_aerial_perspective) для глубинных планов.

@export_enum("custom", "moonlit_fog", "cathedral_dust", "swamp_miasma", "sunlit_glade", "ash_storm") var preset_name: String = "moonlit_fog":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFAtmospherePreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var bounds_size: Vector2 = Vector2(480.0, 270.0):
	set(v):
		bounds_size = Vector2(maxf(32.0, v.x), maxf(32.0, v.y))
		rebuild_motes()

@export_range(0, 160, 4) var mote_count: int = 36:
	set(v):
		mote_count = v
		rebuild_motes()

@export var mote_color: Color = Color(0.82, 0.91, 1.0, 0.75):
	set(v):
		mote_color = v
		queue_redraw()

@export_range(1, 3, 1) var mote_size_px: int = 1:
	set(v):
		mote_size_px = v
		queue_redraw()

@export var wind_velocity: Vector2 = Vector2(9.0, 2.5)
@export var cloud_shadows_enabled: bool = true:
	set(v):
		cloud_shadows_enabled = v
		queue_redraw()

@export var cloud_shadow_color: Color = Color(0.03, 0.05, 0.14, 0.20):
	set(v):
		cloud_shadow_color = v
		queue_redraw()

@export_range(1, 6, 1) var cloud_band_count: int = 3:
	set(v):
		cloud_band_count = v
		queue_redraw()

@export var horizon_tint: Color = Color("#243354")
@export_range(0.0, 1.0, 0.05) var aerial_strength: float = 0.45
@export var animate_in_editor: bool = true

var _motes: Array[Dictionary] = []
var _time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFAtmospherePreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_motes()


func rebuild_motes() -> void:
	_motes.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 81923 + mote_count
	for _i in mote_count:
		_motes.append({
			"pos": Vector2(rng.randf_range(0.0, bounds_size.x), rng.randf_range(0.0, bounds_size.y)),
			"speed": rng.randf_range(0.65, 1.45),
			"phase": rng.randf_range(0.0, TAU),
		})
	queue_redraw()


func apply_aerial_perspective(target: CanvasItem, depth_01: float) -> void:
	if target == null:
		return
	var t: float = clampf(depth_01, 0.0, 1.0) * aerial_strength
	target.modulate = Color.WHITE.lerp(horizon_tint, t)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() and not animate_in_editor:
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	if cloud_shadows_enabled and cloud_shadow_color.a > 0.01:
		var span_w: float = bounds_size.x * 1.4
		for i in cloud_band_count:
			var band_w: float = PFGrid.snap_float(64.0 + float((i * 37) % 48))
			var band_x: float = fposmod(float(i) * 145.0 + _time * (wind_velocity.x * 1.35 + 8.0), span_w) - band_w
			var band_h: float = PFGrid.snap_float(18.0 + float(i * 6))
			var pts := PackedVector2Array([
				Vector2(PFGrid.snap_float(band_x), 0.0),
				Vector2(PFGrid.snap_float(band_x + band_w), 0.0),
				Vector2(PFGrid.snap_float(band_x + band_w - 36.0), PFGrid.snap_float(bounds_size.y)),
				Vector2(PFGrid.snap_float(band_x - 36.0), PFGrid.snap_float(bounds_size.y)),
			])
			draw_colored_polygon(pts, Color(cloud_shadow_color.r, cloud_shadow_color.g, cloud_shadow_color.b, cloud_shadow_color.a * 0.55))
			draw_rect(Rect2(Vector2(PFGrid.snap_float(band_x), 0.0), Vector2(band_w, band_h)), cloud_shadow_color)

	var sz := Vector2(float(mote_size_px), float(mote_size_px))
	for m in _motes:
		var base_p: Vector2 = m["pos"] as Vector2
		var spd: float = float(m["speed"])
		var ph: float = float(m["phase"])
		var px: float = fposmod(base_p.x + wind_velocity.x * spd * _time + sin(_time * 1.4 + ph) * 3.0, bounds_size.x)
		var py: float = fposmod(base_p.y + wind_velocity.y * spd * _time + cos(_time * 1.1 + ph) * 2.0, bounds_size.y)
		var flicker: float = 0.55 + 0.45 * sin(_time * 2.6 + ph)
		var col := Color(mote_color.r, mote_color.g, mote_color.b, mote_color.a * flicker)
		draw_rect(Rect2(PFGrid.snap_floor_vec2(Vector2(px, py)), sz), col)
