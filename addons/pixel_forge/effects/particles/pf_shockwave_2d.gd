@tool
class_name PFShockwave2D
extends Node2D
## 3.1 Pixel VFX Studio — Пиксельная ударная волна и резонансное кольцо.
## Поддерживает:
## 1) Квантованное GPU-преломление фона (pf_shockwave.gdshader + BackBufferCopy) на целой сетке пикселей;
## 2) Одновременный пул нескольких резонансных колец без обрыва предыдущих импульсов;
## 3) Двойную волну колоколов/боссов и живой предпросмотр в редакторе.

const SHOCK_SHADER := "res://addons/pixel_forge/shaders/pf_shockwave.gdshader"

@export_enum("custom", "bell_shockwave") var preset_name: String = "custom":
	set(v):
		preset_name = v
		if v != "custom":
			PFVfxPreset.builtin(v).apply_to(self)

@export_range(12.0, 220.0, 2.0) var max_radius_px: float = 84.0:
	set(v):
		max_radius_px = clampf(v, 12.0, 220.0)
		_rebuild_quad()

@export_range(0.08, 2.5, 0.02) var duration_sec: float = 0.56
@export_range(0.015, 0.22, 0.005) var ring_thickness: float = 0.068
@export_range(0.0, 8.0, 0.5) var distortion_px: float = 2.5
@export var enable_refraction: bool = true:
	set(v):
		enable_refraction = v
		_sync_shader_static()

@export var double_ring: bool = false:
	set(v):
		double_ring = v
		_sync_shader_static()

@export var ring_color: Color = Color("#7cf2e6"):
	set(v):
		ring_color = v
		_sync_shader_static()

@export var core_color: Color = Color("#fff6da"):
	set(v):
		core_color = v
		_sync_shader_static()

@export_range(0.1, 1.0, 0.05) var ring_opacity: float = 0.88
@export var virtual_resolution: Vector2 = Vector2(480.0, 270.0)
@export var editor_loop_preview: bool = false

var _back_buffer: BackBufferCopy = null
var _quad: Sprite2D = null
var _mat: ShaderMaterial = null
var _waves: Array[Dictionary] = []
var _editor_t: float = 0.0

static var _quad_tex_cache: Dictionary = {}


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_ensure_gpu_nodes()
	_rebuild_quad()
	_sync_shader_static()


func _ensure_gpu_nodes() -> void:
	if _back_buffer == null:
		_back_buffer = BackBufferCopy.new()
		_back_buffer.name = "_ShockBackBuffer"
		_back_buffer.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		add_child(_back_buffer)
	if _quad == null:
		_quad = Sprite2D.new()
		_quad.name = "_ShockQuad"
		_quad.centered = true
		_quad.visible = false
		PFGrid.apply_nearest(_quad)
		_mat = PFShaderUtil.make_material(SHOCK_SHADER)
		_quad.material = _mat
		add_child(_quad)


func _rebuild_quad() -> void:
	if _quad == null:
		return
	var sz: int = clampi(int(ceilf(max_radius_px * 2.0)), 24, 440)
	if not _quad_tex_cache.has(sz):
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_quad_tex_cache[sz] = ImageTexture.create_from_image(img)
	_quad.texture = _quad_tex_cache[sz] as ImageTexture


func _sync_shader_static() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("ring_thickness", ring_thickness)
	_mat.set_shader_parameter("distortion_px", distortion_px)
	_mat.set_shader_parameter("virtual_resolution", virtual_resolution)
	_mat.set_shader_parameter("ring_color", ring_color)
	_mat.set_shader_parameter("core_color", core_color)
	_mat.set_shader_parameter("ring_opacity", ring_opacity)
	_mat.set_shader_parameter("enable_refraction", enable_refraction)
	_mat.set_shader_parameter("enable_double_ring", double_ring)


func trigger(
	world_pos: Vector2 = Vector2(INF, INF),
	custom_max_radius: float = -1.0,
	custom_color: Color = Color(0.0, 0.0, 0.0, 0.0),
	custom_duration: float = -1.0,
	use_double: bool = false
) -> void:
	var wp: Vector2 = world_pos if is_finite(world_pos.x) else global_position
	var mr: float = custom_max_radius if custom_max_radius > 4.0 else max_radius_px
	var dur: float = custom_duration if custom_duration > 0.04 else duration_sec
	var col: Color = custom_color if custom_color.a > 0.01 else ring_color
	_waves.append({
		"world_pos": wp,
		"age": 0.0,
		"dur": dur,
		"max_r": mr,
		"col": col,
		"double": use_double or double_ring,
		"primary_gpu": true,
	})
	# Сохраняем GPU-квад за самой свежей волной, остальные рисуются резкими пиксельными кольцами
	for i in range(_waves.size() - 1):
		_waves[i]["primary_gpu"] = false
	if absf(mr - max_radius_px) > 2.0:
		max_radius_px = mr
	queue_redraw()


func play_double_resonance(world_pos: Vector2, outer_radius: float = 116.0, primary_col: Color = Color("#7cf2e6"), accent_col: Color = Color("#ffe08e")) -> void:
	trigger(world_pos, outer_radius, primary_col, 0.72, true)
	_waves.append({
		"world_pos": world_pos,
		"age": 0.0,
		"dur": 0.92,
		"max_r": outer_radius * 0.78,
		"col": accent_col,
		"double": false,
		"primary_gpu": false,
	})
	queue_redraw()


func get_active_wave_count() -> int:
	return _waves.size()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if Engine.is_editor_hint() and editor_loop_preview:
		_editor_t += dt
		if _editor_t >= maxf(0.45, duration_sec + 0.35):
			_editor_t = 0.0
			trigger(global_position)

	if _waves.is_empty():
		if _quad != null and _quad.visible:
			_quad.visible = false
		return

	var alive: Array[Dictionary] = []
	var has_gpu := false
	for w in _waves:
		var a: float = float(w["age"]) + dt
		var d: float = maxf(0.05, float(w["dur"]))
		if a < d:
			w["age"] = a
			alive.append(w)
			if bool(w["primary_gpu"]) and _quad != null and _mat != null:
				has_gpu = true
				var prog: float = clampf(a / d, 0.0, 1.0)
				# Лёгкий ease-out для резкого начального импульса и долгого затухания
				var eased: float = 1.0 - pow(1.0 - prog, 1.85)
				_quad.visible = true
				_quad.position = PFGrid.snap_vec2(to_local(w["world_pos"] as Vector2))
				_mat.set_shader_parameter("progress", eased)
				_mat.set_shader_parameter("ring_color", w["col"] as Color)
				_mat.set_shader_parameter("core_color", core_color)
				_mat.set_shader_parameter("enable_refraction", enable_refraction)
				_mat.set_shader_parameter("enable_double_ring", bool(w["double"]))
				_mat.set_shader_parameter("ring_thickness", ring_thickness)
				_mat.set_shader_parameter("distortion_px", distortion_px)
				_mat.set_shader_parameter("ring_opacity", ring_opacity)
	_waves = alive

	if not has_gpu and _quad != null:
		_quad.visible = false
	queue_redraw()


func _draw() -> void:
	if _waves.is_empty():
		return
	for w in _waves:
		if bool(w["primary_gpu"]) and _quad != null and _quad.visible:
			continue
		var a: float = float(w["age"])
		var d: float = maxf(0.05, float(w["dur"]))
		var prog: float = clampf(a / d, 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - prog, 1.85)
		var r: float = lerpf(4.0, float(w["max_r"]), eased)
		var fade: float = clampf(1.0 - prog, 0.0, 1.0)
		var base_c: Color = w["col"] as Color
		var col := Color(base_c.r, base_c.g, base_c.b, fade * ring_opacity)
		var center: Vector2 = PFGrid.snap_vec2(to_local(w["world_pos"] as Vector2))
		_draw_pixel_ring(center, r, col)
		if bool(w["double"]) and r > 10.0:
			var col2 := Color(core_color.r, core_color.g, core_color.b, fade * ring_opacity * 0.65)
			_draw_pixel_ring(center, r * 0.72, col2)


func _draw_pixel_ring(center: Vector2, r: float, col: Color) -> void:
	var segs: int = maxi(16, int(r * 0.9))
	var prev := Vector2.ZERO
	for i in range(segs + 1):
		var ang: float = (float(i) / float(segs)) * TAU
		var pt: Vector2 = PFGrid.snap_vec2(center + Vector2(cos(ang) * r, sin(ang) * r))
		if i > 0:
			draw_line(prev, pt, col, 1.0)
		prev = pt
