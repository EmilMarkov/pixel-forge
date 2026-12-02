@tool
class_name PFLightShaft2D
extends Node2D
## Объёмные лучи света (God Rays) в пиксельной сетке с аддитивным смешиванием и взвешенной пылью.

@export var beam_length: float = 160.0:
	set(v):
		beam_length = maxf(8.0, v)
		queue_redraw()

@export var top_width: float = 22.0:
	set(v):
		top_width = maxf(2.0, v)
		queue_redraw()

@export var bottom_width: float = 56.0:
	set(v):
		bottom_width = maxf(2.0, v)
		queue_redraw()

@export_range(-65.0, 65.0, 1.0) var angle_deg: float = 20.0:
	set(v):
		angle_deg = v
		queue_redraw()

@export var beam_color: Color = Color("#9cc6ff"):
	set(v):
		beam_color = v
		queue_redraw()

@export_range(0.0, 0.8, 0.02) var beam_opacity: float = 0.24:
	set(v):
		beam_opacity = v
		queue_redraw()

@export_range(1, 5, 1) var ray_slices: int = 3:
	set(v):
		ray_slices = v
		queue_redraw()

@export_range(0.0, 4.0, 0.1) var sway_speed: float = 0.9
@export_range(0.0, 12.0, 0.5) var sway_px: float = 3.0
@export_range(0, 40, 1) var mote_count: int = 12:
	set(v):
		mote_count = v
		_rebuild_motes()
@export var animate_in_editor: bool = true

var _time: float = 0.0
var _motes: Array[Vector3] = []  # (u, v, speed)


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = mat
	_rebuild_motes()
	queue_redraw()


func _rebuild_motes() -> void:
	_motes.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 40271 + int(top_width * 13.0) + mote_count
	for _i in mote_count:
		_motes.append(Vector3(rng.randf_range(-0.42, 0.42), rng.randf(), rng.randf_range(0.08, 0.22)))
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() and not animate_in_editor:
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	var rad: float = deg_to_rad(angle_deg)
	var dx: float = tan(rad) * beam_length + sin(_time * sway_speed) * sway_px
	dx = PFGrid.snap_float(dx)

	for s in ray_slices:
		var t_slice: float = float(s) / maxf(1.0, float(ray_slices))
		var scale_w: float = 1.0 - t_slice * 0.48
		var tw: float = PFGrid.snap_float(top_width * scale_w * 0.5)
		var bw: float = PFGrid.snap_float(bottom_width * scale_w * 0.5)
		var alpha: float = beam_opacity * (0.42 if s == 0 else (0.34 if s == 1 else 0.28))

		# Делим луч на 3 вертикальные ступени затухания для чёткого пиксельного градиента
		for band in 3:
			var y0_t: float = float(band) / 3.0
			var y1_t: float = float(band + 1) / 3.0
			var y0: float = PFGrid.snap_float(beam_length * y0_t)
			var y1: float = PFGrid.snap_float(beam_length * y1_t)
			var cx0: float = PFGrid.snap_float(dx * y0_t)
			var cx1: float = PFGrid.snap_float(dx * y1_t)
			var w0: float = lerpf(tw, bw, y0_t)
			var w1: float = lerpf(tw, bw, y1_t)
			var band_fade: float = 1.0 - float(band) * 0.28
			var col := Color(beam_color.r, beam_color.g, beam_color.b, alpha * band_fade)
			var pts := PackedVector2Array([
				Vector2(cx0 - w0, y0),
				Vector2(cx0 + w0, y0),
				Vector2(cx1 + w1, y1),
				Vector2(cx1 - w1, y1),
			])
			draw_colored_polygon(pts, col)

	# Медленно дрейфующие 1x1 пылинки внутри луча
	for m in _motes:
		var t_v: float = fposmod(m.y + _time * m.z * 0.18, 1.0)
		var width_at_t: float = lerpf(top_width, bottom_width, t_v)
		var px: float = PFGrid.snap_float(dx * t_v + m.x * width_at_t + sin(_time * 1.3 + m.y * 6.0) * 1.5)
		var py: float = PFGrid.snap_float(beam_length * t_v)
		var mote_a: float = clampf(sin(t_v * PI) * 0.9, 0.0, 1.0) * 0.72
		draw_rect(Rect2(Vector2(px, py), Vector2(1.0, 1.0)), Color(beam_color.r, beam_color.g, beam_color.b, mote_a))
