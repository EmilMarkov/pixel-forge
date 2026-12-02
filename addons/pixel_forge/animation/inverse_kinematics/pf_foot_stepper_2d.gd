@tool
class_name PFFootStepper2D
extends Node2D
## Процедурный IK-шаг двуногого персонажа с адаптацией обеих ног к неровной поверхности / ступеням.
## Поддерживает пользовательский ground_sampler(world_x), физический raycast или запасной floor_y.

signal foot_planted(foot_index: int, world_pos: Vector2)

@export_enum("custom", "biped_walker", "heavy_mech", "agile_archer") var preset_name: String = "biped_walker":
	set(v):
		preset_name = v
		if v != "custom" and is_inside_tree():
			PFIKPreset.builtin(v).apply_to(self)

@export_group("Leg Geometry")
@export_range(4.0, 48.0, 1.0) var upper_length: float = 11.0
@export_range(4.0, 48.0, 1.0) var lower_length: float = 12.0
@export var bend_direction: float = 1.0
@export var hip_offset: Vector2 = Vector2(0.0, -18.0)
@export_range(0.0, 12.0, 1.0) var hip_spread_x: float = 3.0
@export var foot_rest_offset_x: Vector2 = Vector2(-5.0, 5.0)

@export_group("Stepping & Terrain")
@export_range(2.0, 24.0, 1.0) var step_trigger_dist: float = 8.0
@export_range(2.0, 18.0, 1.0) var step_height_px: float = 5.0
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.14
@export_range(0.0, 0.4, 0.02) var stride_lead: float = 0.12
@export var fallback_floor_y: float = 200.0
@export var use_physics_raycast: bool = false
@export_range(1, 32, 1) var raycast_mask: int = 1
@export_range(12.0, 96.0, 4.0) var raycast_depth: float = 40.0

@export_group("Pixel Skinning Integration")
@export var skeleton_path: NodePath = NodePath("")
@export var draw_standalone_legs: bool = true:
	set(v):
		draw_standalone_legs = v
		queue_redraw()

@export_group("Pixel Render")
@export var facing_left: bool = false:
	set(v):
		facing_left = v
		queue_redraw()
@export_range(1, 5, 1) var limb_thickness: int = 3
@export var limb_color: Color = Color("#7e96c7")
@export var limb_highlight: Color = Color("#d8e8ff")
@export var back_limb_tint: Color = Color("#4d5d82")
@export var outline_color: Color = Color("#121626")
@export var boot_color: Color = Color("#343c54")

var _ground_sampler: Callable = Callable()
var _foot_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _stepping: Array[bool] = [false, false]
var _step_t: Array[float] = [0.0, 0.0]
var _step_from: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _step_to: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _prev_global_x: float = 0.0
var _initialized: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom":
		PFIKPreset.builtin(preset_name).apply_to(self)
	snap_feet_to_ground()


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	snap_feet_to_ground()


func snap_feet_to_ground() -> void:
	if not is_inside_tree():
		return
	var gx: float = global_position.x
	_prev_global_x = gx
	for i in 2:
		var rest_x: float = gx + (foot_rest_offset_x.x if i == 0 else foot_rest_offset_x.y)
		var gy: float = _sample_ground_y(rest_x, global_position.y)
		_foot_world[i] = Vector2(rest_x, gy)
		_step_from[i] = _foot_world[i]
		_step_to[i] = _foot_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
	_initialized = true
	queue_redraw()


func get_foot_world_positions() -> Array[Vector2]:
	return _foot_world.duplicate()


func get_recommended_body_offset_y() -> float:
	if not _initialized or not is_inside_tree():
		return 0.0
	var max_foot_y: float = maxf(_foot_world[0].y, _foot_world[1].y)
	var min_foot_y: float = minf(_foot_world[0].y, _foot_world[1].y)
	var mid_y: float = (max_foot_y + min_foot_y) * 0.5
	return clampf(mid_y - global_position.y, -8.0, 8.0)


func _sample_ground_y(world_x: float, ref_y: float) -> float:
	if _ground_sampler.is_valid():
		return float(_ground_sampler.call(world_x))
	if use_physics_raycast and is_inside_tree() and get_world_2d() != null and not Engine.is_editor_hint():
		var dss: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
		if dss != null:
			var q := PhysicsRayQueryParameters2D.create(
				Vector2(world_x, ref_y - 24.0),
				Vector2(world_x, ref_y + raycast_depth),
				raycast_mask
			)
			var hit: Dictionary = dss.intersect_ray(q)
			if not hit.is_empty():
				return (hit["position"] as Vector2).y
	if fallback_floor_y > 1.0:
		return fallback_floor_y
	return ref_y


func _process(delta: float) -> void:
	if not _initialized:
		snap_feet_to_ground()
		return
	var dt: float = minf(delta, 0.05)
	var gx: float = global_position.x
	var vx: float = (gx - _prev_global_x) / maxf(0.001, dt)
	_prev_global_x = gx

	for i in 2:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.04, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var arc: float = sin(pow(t, 0.82) * PI) * step_height_px
			_foot_world[i] = _step_from[i].lerp(_step_to[i], ease_t) - Vector2(0.0, arc)
			if t >= 1.0:
				_stepping[i] = false
				_foot_world[i] = _step_to[i]
				foot_planted.emit(i, _foot_world[i])

	for i in 2:
		if _stepping[i] or _stepping[1 - i]:
			continue
		var ideal_x: float = gx + (foot_rest_offset_x.x if i == 0 else foot_rest_offset_x.y)
		if absf(vx) > 8.0:
			ideal_x += clampf(vx * stride_lead, -10.0, 10.0)
		var ideal_y: float = _sample_ground_y(ideal_x, global_position.y)
		var dx: float = absf(_foot_world[i].x - ideal_x)
		var dy: float = absf(_foot_world[i].y - ideal_y)
		if dx >= step_trigger_dist or dy >= step_trigger_dist * 0.75:
			_stepping[i] = true
			_step_t[i] = 0.0
			_step_from[i] = _foot_world[i]
			_step_to[i] = Vector2(ideal_x, ideal_y)

	var sk: PFPixelSkeleton2D = get_node_or_null(skeleton_path) as PFPixelSkeleton2D if skeleton_path != NodePath("") else null
	if sk != null:
		sk.set_foot_ik_world(_foot_world[0], _foot_world[1], -1.0)
	if draw_standalone_legs and sk == null:
		queue_redraw()


func _draw() -> void:
	if not draw_standalone_legs:
		return
	if skeleton_path != NodePath("") and get_node_or_null(skeleton_path) is PFPixelSkeleton2D:
		return
	var dir_sign: float = -1.0 if facing_left else 1.0
	var b_dir: float = bend_direction * dir_sign
	# Рисуем сначала дальнюю ногу (0), затем ближнюю (1)
	for i in 2:
		var hip_local := hip_offset + Vector2((-hip_spread_x if i == 0 else hip_spread_x) * dir_sign, 0.0)
		var foot_local: Vector2 = to_local(_foot_world[i])
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip_local, foot_local, upper_length, lower_length, b_dir)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip_local)
		var knee_p: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)

		var col: Color = back_limb_tint if i == 0 else limb_color
		var hl: Color = Color(0, 0, 0, 0) if i == 0 else limb_highlight
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee_p, col, outline_color, limb_thickness, hl)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee_p, foot_p, col, outline_color, maxi(2, limb_thickness - 1), hl)
		# Чёткий пиксельный башмак у ступни
		var toe_dx: float = 2.0 * dir_sign
		PFDrawUtil.draw_pixel_line(self, foot_p, foot_p + Vector2(toe_dx, 0.0), outline_color, 3)
		PFDrawUtil.draw_pixel_line(self, foot_p, foot_p + Vector2(toe_dx, 0.0), boot_color, 1)
