@tool
class_name PFJuiceManager
extends Node
## Центральный движок Game Feel / отдачи Pixel Forge:
## - Screen Shake с квадратичной травмой и целочисленной сеткой пикселей;
## - Безопасный Hit Stop по реальному времени (не залипает при time_scale = 0);
## - Hit Flash через pf_hit_flash.gdshader с сохранным восстановлением исходного материала;
## - Recoil (отдача объектов), Slow-Motion, Spring Scale Punch и пульсация UI.

const HIT_FLASH_SHADER := "res://addons/pixel_forge/shaders/pf_hit_flash.gdshader"

@export_enum("light_hit", "heavy_crit", "parry_clang", "boss_finisher", "pickup_pop") var default_preset_id: String = "heavy_crit"
@export_range(0.5, 6.0, 0.1) var trauma_decay: float = 2.6
@export_range(1.0, 24.0, 1.0) var default_shake_max_px: float = 8.0
@export var shake_pixel_snap: bool = true
@export var camera_path: NodePath = NodePath("")

var _camera: Camera2D = null
var _trauma: float = 0.0
var _shake_dir: Vector2 = Vector2.ZERO
var _shake_max_override: float = -1.0
var _shake_time: float = 0.0

# Реальное время для HitStop и SlowMo (независимо от Engine.time_scale!)
var _hitstop_end_ms: int = 0
var _hitstop_scale: float = 1.0
var _slowmo_end_ms: int = 0
var _slowmo_recover_end_ms: int = 0
var _slowmo_scale: float = 1.0

# Кеши состояний узлов (чтобы перекрывающиеся вспышки/панчи не ломали исходные материалы и масштаб)
var _flash_saved_mats: Dictionary = {}
var _flash_tokens: Dictionary = {}
var _punch_rest_scales: Dictionary = {}
var _punch_tokens: Dictionary = {}
var _recoil_deltas: Dictionary = {}
var _recoil_tokens: Dictionary = {}
var _ui_tokens: Dictionary = {}
var _ui_rest_scales: Dictionary = {}
var _ui_rest_mods: Dictionary = {}


static func find(tree: SceneTree) -> PFJuiceManager:
	if tree == null:
		return null
	var list: Array[Node] = tree.get_nodes_in_group(&"pf_juice")
	if list.size() > 0:
		return list[0] as PFJuiceManager
	return null


func _ready() -> void:
	add_to_group(&"pf_juice")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if camera_path != NodePath("") and has_node(camera_path):
		_camera = get_node(camera_path) as Camera2D


func _exit_tree() -> void:
	if not Engine.is_editor_hint() and not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0


func register_camera(cam: Camera2D) -> void:
	_camera = cam


func get_current_trauma() -> float:
	return _trauma


func add_shake(trauma: float, dir: Vector2 = Vector2.ZERO, max_px: float = -1.0) -> void:
	_trauma = clampf(_trauma + clampf(trauma, 0.0, 1.0), 0.0, 1.0)
	_shake_dir = dir.normalized() if dir.length_squared() > 0.001 else Vector2.ZERO
	if max_px >= 0.0:
		_shake_max_override = max_px


func hit_stop(duration_sec: float = 0.055, time_scale_val: float = 0.04) -> void:
	if Engine.is_editor_hint() or duration_sec <= 0.001:
		return
	var now: int = Time.get_ticks_msec()
	var end_t: int = now + int(roundf(duration_sec * 1000.0))
	_hitstop_end_ms = maxi(_hitstop_end_ms, end_t)
	_hitstop_scale = clampf(time_scale_val, 0.0, 0.8)
	Engine.time_scale = _hitstop_scale


func slow_mo(scale_val: float = 0.25, hold_sec: float = 0.30, recover_sec: float = 0.30) -> void:
	if Engine.is_editor_hint() or hold_sec <= 0.001:
		return
	var now: int = Time.get_ticks_msec()
	_slowmo_scale = clampf(scale_val, 0.05, 1.0)
	_slowmo_end_ms = now + int(roundf(hold_sec * 1000.0))
	_slowmo_recover_end_ms = _slowmo_end_ms + int(roundf(maxf(0.01, recover_sec) * 1000.0))


func flash_node(node: CanvasItem, color: Color = Color.WHITE, duration_sec: float = 0.09) -> void:
	if node == null or not is_instance_valid(node):
		return
	# Нативная вспышка PFPixelSkin2D без подмены шейдера (сохраняет selout и освещение!)
	if node is PFPixelSkin2D:
		var skin: PFPixelSkin2D = node as PFPixelSkin2D
		var oid_s: int = skin.get_instance_id()
		var tok_s: int = int(_flash_tokens.get(oid_s, 0)) + 1
		_flash_tokens[oid_s] = tok_s
		skin.set_flash(1.0, color)
		var tw_s: Tween = create_tween()
		tw_s.set_ignore_time_scale(true)
		tw_s.tween_method(
			func(v: float) -> void:
				if is_instance_valid(skin) and int(_flash_tokens.get(oid_s, 0)) == tok_s:
					skin.set_flash(v, color),
			1.0,
			0.0,
			maxf(0.03, duration_sec)
		)
		return

	var oid: int = node.get_instance_id()
	if not _flash_saved_mats.has(oid):
		_flash_saved_mats[oid] = node.material
	var tok: int = int(_flash_tokens.get(oid, 0)) + 1
	_flash_tokens[oid] = tok

	var mat: ShaderMaterial = PFShaderUtil.make_material(HIT_FLASH_SHADER)
	if mat == null:
		return
	mat.set_shader_parameter("flash_color", color)
	mat.set_shader_parameter("flash_amount", 1.0)
	node.material = mat

	var tw: Tween = create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_method(
		func(v: float) -> void:
			if is_instance_valid(mat) and int(_flash_tokens.get(oid, 0)) == tok:
				mat.set_shader_parameter("flash_amount", v),
		1.0,
		0.0,
		maxf(0.02, duration_sec)
	)
	tw.tween_callback(_restore_flash_mat.bind(node, oid, tok))


func _restore_flash_mat(node: CanvasItem, oid: int, tok: int) -> void:
	if int(_flash_tokens.get(oid, 0)) != tok:
		return
	var orig: Variant = _flash_saved_mats.get(oid, null)
	if is_instance_valid(node):
		node.material = orig as Material
	_flash_saved_mats.erase(oid)


func recoil_node(node: Node2D, impulse: Vector2, duration_sec: float = 0.14) -> void:
	if node == null or not is_instance_valid(node) or impulse.length_squared() < 0.01:
		return
	var oid: int = node.get_instance_id()
	# Сначала откатываем старый остаток дельты, чтобы позиция объекта никогда не «уплыла»!
	var prev_delta: Vector2 = _recoil_deltas.get(oid, Vector2.ZERO)
	node.position -= prev_delta
	_recoil_deltas[oid] = Vector2.ZERO

	var tok: int = int(_recoil_tokens.get(oid, 0)) + 1
	_recoil_tokens[oid] = tok

	var tw: Tween = create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_method(
		func(t_norm: float) -> void:
			if not is_instance_valid(node) or int(_recoil_tokens.get(oid, 0)) != tok:
				return
			var cur_d: Vector2 = _recoil_deltas.get(oid, Vector2.ZERO)
			var env: float = sin(t_norm * PI) if t_norm < 0.25 else (1.0 - (t_norm - 0.25) / 0.75)
			env = clampf(env, 0.0, 1.0)
			var next_d: Vector2 = PFGrid.snap_vec2(impulse * env)
			node.position += (next_d - cur_d)
			_recoil_deltas[oid] = next_d,
		0.0,
		1.0,
		maxf(0.03, duration_sec)
	)
	tw.tween_callback(func() -> void:
		if int(_recoil_tokens.get(oid, 0)) == tok and is_instance_valid(node):
			var d_left: Vector2 = _recoil_deltas.get(oid, Vector2.ZERO)
			node.position -= d_left
			_recoil_deltas.erase(oid)
	)


func punch_scale(node: Node2D, delta_scale: Vector2 = Vector2(0.24, -0.18), duration_sec: float = 0.18) -> void:
	if node == null or not is_instance_valid(node):
		return
	var oid: int = node.get_instance_id()
	if not _punch_rest_scales.has(oid):
		_punch_rest_scales[oid] = node.scale
	var rest: Vector2 = _punch_rest_scales[oid]
	var tok: int = int(_punch_tokens.get(oid, 0)) + 1
	_punch_tokens[oid] = tok

	node.scale = rest + delta_scale
	var tw: Tween = create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(node, "scale", rest, maxf(0.04, duration_sec)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if int(_punch_tokens.get(oid, 0)) == tok and is_instance_valid(node):
			node.scale = rest
			_punch_rest_scales.erase(oid)
	)


func pulse_ui(ctrl: Control, scale_boost: float = 1.22, tint: Color = Color(1.35, 1.25, 0.95, 1.0), duration_sec: float = 0.18) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	var oid: int = ctrl.get_instance_id()
	if not _ui_rest_scales.has(oid):
		_ui_rest_scales[oid] = ctrl.scale
		_ui_rest_mods[oid] = ctrl.modulate
	var rest_sc: Vector2 = _ui_rest_scales[oid]
	var rest_mod: Color = _ui_rest_mods[oid]
	var tok: int = int(_ui_tokens.get(oid, 0)) + 1
	_ui_tokens[oid] = tok

	ctrl.pivot_offset = ctrl.size * 0.5
	ctrl.scale = rest_sc * scale_boost
	ctrl.modulate = tint
	var tw: Tween = create_tween().set_parallel(true)
	tw.set_ignore_time_scale(true)
	tw.tween_property(ctrl, "scale", rest_sc, maxf(0.05, duration_sec)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "modulate", rest_mod, maxf(0.05, duration_sec))
	tw.chain().tween_callback(func() -> void:
		if int(_ui_tokens.get(oid, 0)) == tok and is_instance_valid(ctrl):
			ctrl.scale = rest_sc
			ctrl.modulate = rest_mod
			_ui_rest_scales.erase(oid)
			_ui_rest_mods.erase(oid)
	)


func play_preset(
	preset_or_id: Variant = null,
	target_node: Node = null,
	dir: Vector2 = Vector2.RIGHT,
	ui_node: Control = null
) -> void:
	var p: PFJuicePreset = null
	if preset_or_id is PFJuicePreset:
		p = preset_or_id as PFJuicePreset
	elif preset_or_id is String and String(preset_or_id) != "":
		p = PFJuicePreset.builtin(String(preset_or_id))
	else:
		p = PFJuicePreset.builtin(default_preset_id)
	if p == null:
		return

	if p.shake_trauma > 0.001:
		add_shake(p.shake_trauma, dir, p.shake_max_px)
	if p.hit_stop_sec > 0.001:
		hit_stop(p.hit_stop_sec, p.hit_stop_scale)
	if p.slowmo_duration > 0.001 and p.slowmo_scale < 0.99:
		slow_mo(p.slowmo_scale, p.slowmo_duration, 0.30)

	var d_norm: Vector2 = dir.normalized() if dir.length_squared() > 0.001 else Vector2.RIGHT
	if target_node != null and is_instance_valid(target_node):
		if target_node is CanvasItem and p.flash_duration > 0.001:
			flash_node(target_node as CanvasItem, p.flash_color, p.flash_duration)
		if target_node is Node2D:
			var t2d: Node2D = target_node as Node2D
			if p.recoil_px > 0.01:
				recoil_node(t2d, d_norm * p.recoil_px, p.recoil_duration)
			if p.punch_scale_delta.length_squared() > 0.0001:
				punch_scale(t2d, p.punch_scale_delta, p.recoil_duration + 0.04)

	if ui_node != null and is_instance_valid(ui_node):
		pulse_ui(ui_node, 1.24, p.flash_color * 1.15, 0.20)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	# 1. Управление HitStop и SlowMo в реальном времени
	var now: int = Time.get_ticks_msec()
	if now < _hitstop_end_ms:
		Engine.time_scale = _hitstop_scale
	elif now < _slowmo_end_ms:
		Engine.time_scale = _slowmo_scale
	elif now < _slowmo_recover_end_ms:
		var t_rec: float = float(now - _slowmo_end_ms) / maxf(1.0, float(_slowmo_recover_end_ms - _slowmo_end_ms))
		Engine.time_scale = lerpf(_slowmo_scale, 1.0, clampf(t_rec, 0.0, 1.0))
	elif not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0

	# 2. Обновление пиксельной тряски камеры
	if _camera == null or not is_instance_valid(_camera):
		if camera_path != NodePath("") and has_node(camera_path):
			_camera = get_node(camera_path) as Camera2D
		elif get_viewport() != null:
			_camera = get_viewport().get_camera_2d()

	if _trauma > 0.0:
		var unscaled_dt: float = delta / maxf(0.05, Engine.time_scale)
		_shake_time += unscaled_dt * 38.0
		_trauma = maxf(0.0, _trauma - trauma_decay * unscaled_dt)
		var mag: float = (_trauma * _trauma) * (_shake_max_override if _shake_max_override >= 0.0 else default_shake_max_px)
		var off := Vector2(
			sin(_shake_time * 1.13 + 0.4) * 0.7 + cos(_shake_time * 2.41) * 0.3,
			cos(_shake_time * 1.37 + 1.1) * 0.7 + sin(_shake_time * 2.19) * 0.3
		) * mag
		if _shake_dir.length_squared() > 0.01:
			off = off.lerp(_shake_dir * sin(_shake_time * 1.7) * mag, 0.35)
		if shake_pixel_snap:
			off = PFGrid.snap_vec2(off)
		_apply_camera_shake(off)
		if _trauma <= 0.0:
			_shake_max_override = -1.0
			_apply_camera_shake(Vector2.ZERO)


func _apply_camera_shake(off: Vector2) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	if _camera.has_method("set_shake_offset"):
		_camera.call("set_shake_offset", off)
	else:
		_camera.offset = off
