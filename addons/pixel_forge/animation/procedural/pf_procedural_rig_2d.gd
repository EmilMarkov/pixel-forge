@tool
class_name PFProceduralRig2D
extends Node2D
## Процедурный риг 2D-анимации Pixel Forge:
## Дополняет ЛЮБЫЕ существующие спрайты живой физикой без перерисовки кадров:
## - Инерция тела и покачивание при остановке;
## - Сохраняющий объём Squash & Stretch (прыжок / приземление / удар);
## - Дыхание в покое;
## - Наклон по скорости движения;
## - Реакция на столкновения (trigger_bump);
## - Целочисленный pixel_snap и живой предпросмотр в редакторе!

@export_group("Preset & Target")
@export_enum("custom", "snappy_platformer", "heavy_knight", "bouncy_slime", "ghost_float", "samurai_poise") var preset_name: String = "snappy_platformer":
	set(v):
		preset_name = v
		if v != "custom" and not _applying:
			_applying = true
			PFProceduralPreset.builtin(v).apply_to(self)
			_applying = false

@export var preset: PFProceduralPreset = null:
	set(v):
		preset = v
		if v != null and not _applying:
			_applying = true
			v.apply_to(self)
			_applying = false

## Если пусто — трансформации применяются к самому PFProceduralRig2D (рекомендуется класть спрайты внутрь!).
@export var target_path: NodePath = NodePath(""):
	set(v):
		target_path = v
		rebind_target()

## Опциональная прямая привязка к PFPixelSkeleton2D (передаёт squash/lean/bob без mixel-вращения спрайта!).
@export var skeleton_path: NodePath = NodePath("")
@export var auto_read_parent_body: bool = true
@export var manual_pipeline_mode: bool = false

@export_group("Spring Physics")
@export_range(4.0, 40.0, 0.5) var spring_freq: float = 18.0
@export_range(0.1, 1.5, 0.05) var spring_damping: float = 0.50
@export var pixel_snap: bool = true

@export_group("Breathing")
@export var breath_enabled: bool = true
@export_range(0.5, 8.0, 0.1) var breath_speed: float = 2.8
@export_range(0.0, 0.15, 0.005) var breath_amp: float = 0.032

@export_group("Motion Tilt & Inertia")
@export var tilt_enabled: bool = true
@export_range(0.0, 25.0, 0.5) var tilt_max_deg: float = 8.5
@export_range(20.0, 400.0, 5.0) var tilt_velocity_ref: float = 115.0
@export_range(0.0, 2.0, 0.05) var stop_sway_strength: float = 0.72

@export_group("Squash & Stretch")
@export var squash_enabled: bool = true
@export_range(0.0, 0.5, 0.01) var jump_stretch: float = 0.17
@export_range(0.0, 0.6, 0.01) var land_squash: float = 0.24
@export_range(0.2, 2.5, 0.05) var impact_stiffness: float = 1.0

@export_group("Editor Preview")
@export var preview_in_editor: bool = true
@export var preview_run_velocity: Vector2 = Vector2.ZERO

var _target: Node2D = null
var _rest_pos: Vector2 = Vector2.ZERO
var _rest_scale: Vector2 = Vector2.ONE
var _rest_rot: float = 0.0

var _ext_vel: Vector2 = Vector2.ZERO
var _ext_on_floor: bool = true
var _use_external_vel: bool = false

var _prev_vel: Vector2 = Vector2.ZERO
var _prev_parent_pos: Vector2 = Vector2.ZERO
var _was_on_floor: bool = true
var _t: float = 0.0

# Состояния 2-го порядка пружин
var _squash: float = 0.0       # >0 вытяжение вверх (sy > 1), <0 сплющивание (sy < 1)
var _squash_vel: float = 0.0
var _tilt_deg: float = 0.0
var _tilt_vel: float = 0.0
var _offset: Vector2 = Vector2.ZERO
var _offset_vel: Vector2 = Vector2.ZERO
var _applying: bool = false


func _ready() -> void:
	rebind_target()
	if preset_name != "custom" and preset == null and owner == null and scene_file_path == "":
		_applying = true
		PFProceduralPreset.builtin(preset_name).apply_to(self)
		_applying = false
	if get_parent() is Node2D:
		_prev_parent_pos = (get_parent() as Node2D).global_position


func rebind_target() -> void:
	var next_t: Node2D = null
	if target_path != NodePath("") and has_node(target_path):
		next_t = get_node(target_path) as Node2D
	if next_t == null:
		next_t = self
	_target = next_t
	_rest_pos = _target.position
	_rest_scale = _target.scale
	_rest_rot = _target.rotation


func reset_rest_pose() -> void:
	_squash = 0.0
	_squash_vel = 0.0
	_tilt_deg = 0.0
	_tilt_vel = 0.0
	_offset = Vector2.ZERO
	_offset_vel = Vector2.ZERO
	if _target != null:
		_target.position = _rest_pos
		_target.scale = _rest_scale
		_target.rotation = _rest_rot


func set_external_velocity(vel: Vector2, on_floor: bool = true) -> void:
	_use_external_vel = true
	_ext_vel = vel
	_ext_on_floor = on_floor


func clear_external_velocity() -> void:
	_use_external_vel = false


func trigger_squash(amount: float) -> void:
	if not squash_enabled:
		return
	_squash_vel += amount * spring_freq * 0.85


func trigger_land(impact_01: float = 1.0) -> void:
	if not squash_enabled:
		return
	var k: float = clampf(impact_01, 0.2, 1.8) * impact_stiffness
	_squash = minf(_squash, -land_squash * 0.45 * k)
	_squash_vel -= land_squash * spring_freq * 1.15 * k
	_offset_vel.y += 18.0 * k


func trigger_bump(normal: Vector2, strength: float = 1.0) -> void:
	var n: Vector2 = normal.normalized() if normal.length_squared() > 0.001 else Vector2.LEFT
	var k: float = clampf(strength, 0.1, 2.5) * impact_stiffness
	_offset_vel += n * (65.0 * k)
	_tilt_vel += (-n.x * 160.0 + n.y * 45.0) * k
	if squash_enabled:
		_squash_vel -= 0.16 * spring_freq * k


func get_current_scale() -> Vector2:
	return _target.scale if _target != null else Vector2.ONE


func get_current_offset() -> Vector2:
	return (_target.position - _rest_pos) if _target != null else Vector2.ZERO


func get_current_tilt_deg() -> float:
	return rad_to_deg(_target.rotation - _rest_rot) if _target != null else 0.0


func _process(delta: float) -> void:
	if manual_pipeline_mode:
		return
	step_procedural(delta, null, 1.0)


func step_procedural(delta: float, sk_override: PFPixelSkeleton2D = null, weight_mult: float = 1.0) -> void:
	if _target == null or not is_instance_valid(_target):
		rebind_target()
	if _target == null:
		return
	if Engine.is_editor_hint() and not preview_in_editor:
		reset_rest_pose()
		return

	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	_t += dt

	# 1. Определяем скорость и контакт с полом
	var vel: Vector2 = Vector2.ZERO
	var on_floor: bool = true
	if Engine.is_editor_hint():
		vel = preview_run_velocity
		on_floor = absf(vel.y) < 5.0
	elif _use_external_vel:
		vel = _ext_vel
		on_floor = _ext_on_floor
	elif auto_read_parent_body and get_parent() is CharacterBody2D:
		var body: CharacterBody2D = get_parent() as CharacterBody2D
		vel = body.velocity
		on_floor = body.is_on_floor()
	elif auto_read_parent_body and get_parent() is Node2D:
		var pnode: Node2D = get_parent() as Node2D
		vel = (pnode.global_position - _prev_parent_pos) / dt
		_prev_parent_pos = pnode.global_position
		on_floor = absf(vel.y) < 8.0

	# Автоматическая реакция на взлёт и приземление
	if not _was_on_floor and on_floor:
		var fall_impact: float = clampf(absf(_prev_vel.y) / 280.0, 0.35, 1.4)
		trigger_land(fall_impact)
	elif _was_on_floor and not on_floor and vel.y < -40.0 and squash_enabled:
		trigger_squash(jump_stretch * 1.15)
	_was_on_floor = on_floor

	# 2. Инерция от ускорения (рывок старта и покачивание при резкой остановке!)
	var accel: Vector2 = (vel - _prev_vel) / dt
	var stopped_now: bool = _prev_vel.length() > 35.0 and vel.length() < 12.0
	if stopped_now and stop_sway_strength > 0.01:
		var brake_dir: float = signf(_prev_vel.x)
		_tilt_vel += brake_dir * 95.0 * stop_sway_strength
		_offset_vel.x += brake_dir * 26.0 * stop_sway_strength
	_tilt_vel += clampf(-accel.x * 0.012, -22.0, 22.0) * stop_sway_strength * dt * 60.0
	_prev_vel = vel

	# 3. Целевой наклон от скорости и вытяжение в воздухе
	var target_tilt: float = 0.0
	if tilt_enabled:
		target_tilt = clampf(vel.x / maxf(1.0, tilt_velocity_ref), -1.25, 1.25) * tilt_max_deg

	var target_squash: float = 0.0
	if squash_enabled and not on_floor:
		target_squash = clampf(-vel.y / 320.0, -0.3, 1.0) * jump_stretch
	elif breath_enabled:
		var move_fade: float = 1.0 - clampf(absf(vel.x) / maxf(1.0, tilt_velocity_ref * 0.8), 0.0, 0.85)
		target_squash += sin(_t * breath_speed) * breath_amp * move_fade

	# 4. Полунеявное подшаговое интегрирование пружин (<= 1/120 с — никогда не «взрывается» и не дёргается!)
	var omega: float = spring_freq
	var k_stiff: float = omega * omega
	var c_damp: float = 2.0 * spring_damping * omega
	var substeps: int = maxi(1, int(ceil(dt * 120.0)))
	var h: float = dt / float(substeps)
	for _s in substeps:
		var sq_force: float = (target_squash - _squash) * k_stiff - _squash_vel * c_damp
		_squash_vel += sq_force * h
		_squash = clampf(_squash + _squash_vel * h, -0.45, 0.45)

		var tl_force: float = (target_tilt - _tilt_deg) * (k_stiff * 0.9) - _tilt_vel * (c_damp * 0.95)
		_tilt_vel += tl_force * h
		_tilt_deg = clampf(_tilt_deg + _tilt_vel * h, -28.0, 28.0)

		var off_force: Vector2 = -_offset * (k_stiff * 1.1) - _offset_vel * c_damp
		_offset_vel += off_force * h
		_offset += _offset_vel * h

	# 5. Прямая подача в PFPixelSkeleton2D (без mixel-поворота спрайта!) или трансформация Node2D
	var sk: PFPixelSkeleton2D = sk_override
	if sk == null and skeleton_path != NodePath("") and has_node(skeleton_path):
		sk = get_node(skeleton_path) as PFPixelSkeleton2D
	if sk != null:
		var wm: float = clampf(weight_mult, 0.0, 1.5)
		sk.external_squash_y = clampf(1.0 + _squash * wm, 0.65, 1.35)
		sk.external_lean_deg = _tilt_deg * wm * (-1.0 if sk.facing_left else 1.0)
		sk.external_bob = _offset.y * 0.35 * wm
		return

	var final_scale := Vector2.ONE
	if absf(_squash) >= 0.008:
		var sy: float = clampf(1.0 + _squash, 0.58, 1.48)
		var sx: float = clampf(1.0 / sqrt(sy), 0.68, 1.45)
		final_scale = Vector2(sx, sy)

	_target.scale = Vector2(_rest_scale.x * final_scale.x, _rest_scale.y * final_scale.y)
	_target.rotation = _rest_rot + deg_to_rad(_tilt_deg)
	var final_off: Vector2 = PFGrid.snap_vec2(_offset) if pixel_snap else _offset
	_target.position = _rest_pos + final_off
