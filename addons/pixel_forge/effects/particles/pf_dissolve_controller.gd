@tool
class_name PFDissolveController
extends Node
## 3.1 Pixel VFX Studio — Универсальный контроллер пиксельного растворения (Dissolve).
## Нативно управляет PFLayeredAnimator2D и любым Sprite2D/CanvasItem
## (подключая pf_pixel_dissolve.gdshader и восстанавливая исходный материал при сбросе).

signal dissolve_started(direction_out: bool)
signal dissolve_finished(direction_out: bool)

const DISSOLVE_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_dissolve.gdshader"

@export var target_path: NodePath = NodePath("")
@export var ember_emitter_path: NodePath = NodePath("")

@export_range(0.0, 1.0, 0.01) var dissolve_amount: float = 0.0:
	set(v):
		dissolve_amount = clampf(v, 0.0, 1.0)
		_apply_dissolve_value()

@export var edge_color: Color = Color("#7cf0e4"):
	set(v):
		edge_color = v
		_apply_dissolve_value()

@export var edge_hot_color: Color = Color("#fff6da"):
	set(v):
		edge_hot_color = v
		_apply_dissolve_value()

@export_range(0.02, 0.35, 0.01) var edge_width: float = 0.14:
	set(v):
		edge_width = v
		_apply_dissolve_value()

@export_range(1.0, 4.0, 1.0) var pixel_cell_px: float = 1.0:
	set(v):
		pixel_cell_px = clampf(v, 1.0, 4.0)
		_apply_dissolve_value()

@export var sweep_direction: Vector2 = Vector2(0.0, -1.0):
	set(v):
		sweep_direction = v
		_apply_dissolve_value()

@export_range(0.1, 4.0, 0.05) var default_duration: float = 0.85

var _target_node: Node = null
var _ember_emitter: PFVfxEmitter2D = null
var _saved_material: Material = null
var _dissolve_mat: ShaderMaterial = null
var _has_overridden_mat: bool = false

var _animating: bool = false
var _anim_dir_out: bool = true
var _anim_t: float = 0.0
var _anim_dur: float = 0.85
var _ember_accum: float = 0.0


func _ready() -> void:
	_bind_targets()
	_apply_dissolve_value()


func bind_target(node: Node, emitter: PFVfxEmitter2D = null) -> void:
	_restore_material_if_needed()
	_target_node = node
	if emitter != null:
		_ember_emitter = emitter
	_apply_dissolve_value()


func _bind_targets() -> void:
	if _target_node == null or not is_instance_valid(_target_node):
		if target_path != NodePath("") and has_node(target_path):
			_target_node = get_node(target_path)
		elif get_parent() != null:
			for sib in get_parent().get_children():
				if sib is PFLayeredAnimator2D:
					_target_node = sib
					break
			if _target_node == null and get_parent() is CanvasItem:
				_target_node = get_parent()

	if _ember_emitter == null or not is_instance_valid(_ember_emitter):
		if ember_emitter_path != NodePath("") and has_node(ember_emitter_path):
			_ember_emitter = get_node(ember_emitter_path) as PFVfxEmitter2D


func dissolve_out(duration: float = -1.0, custom_edge: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	_bind_targets()
	if custom_edge.a > 0.01:
		edge_color = custom_edge
	_anim_dur = duration if duration > 0.04 else default_duration
	_anim_t = 0.0
	_anim_dir_out = true
	_animating = true
	_ember_accum = 0.0
	dissolve_started.emit(true)


func dissolve_in(duration: float = -1.0, custom_edge: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	_bind_targets()
	if custom_edge.a > 0.01:
		edge_color = custom_edge
	_anim_dur = duration if duration > 0.04 else default_duration
	_anim_t = 0.0
	_anim_dir_out = false
	_animating = true
	dissolve_amount = 1.0
	dissolve_started.emit(false)


func reset_dissolve() -> void:
	_animating = false
	dissolve_amount = 0.0
	_restore_material_if_needed()


func is_animating() -> bool:
	return _animating


func _process(delta: float) -> void:
	if not _animating:
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	_anim_t += dt
	var u: float = clampf(_anim_t / maxf(0.05, _anim_dur), 0.0, 1.0)
	# Плавное ускорение распада
	var eased: float = u * u * (3.0 - 2.0 * u)
	dissolve_amount = eased if _anim_dir_out else (1.0 - eased)

	if _anim_dir_out and _ember_emitter != null and is_instance_valid(_ember_emitter) and u > 0.05 and u < 0.92:
		_ember_accum += dt * 28.0
		var cnt: int = int(_ember_accum)
		if cnt > 0:
			_ember_accum -= float(cnt)
			var base_pos: Vector2 = _target_node.global_position if _target_node is Node2D else Vector2.ZERO
			var front_y: float = lerpf(-4.0, -40.0, u)
			_ember_emitter.emit_burst(cnt, base_pos + Vector2(0.0, front_y), Vector2(0.0, -1.0), edge_color, 0.85)

	if u >= 1.0:
		_animating = false
		if not _anim_dir_out:
			_restore_material_if_needed()
		dissolve_finished.emit(_anim_dir_out)


func _resolve_canvas_target() -> CanvasItem:
	if _target_node == null or not is_instance_valid(_target_node):
		return null
	if _target_node is PFLayeredAnimator2D:
		var sp: Sprite2D = (_target_node as PFLayeredAnimator2D).get_active_sprite()
		if sp != null and is_instance_valid(sp):
			return sp
	return _target_node as CanvasItem


func _apply_dissolve_value() -> void:
	var ci: CanvasItem = _resolve_canvas_target()
	if ci == null:
		return
	if dissolve_amount <= 0.001:
		_restore_material_if_needed()
		return
	if not _has_overridden_mat:
		_saved_material = ci.material
		_dissolve_mat = PFShaderUtil.make_material(DISSOLVE_SHADER)
		if _dissolve_mat != null:
			ci.material = _dissolve_mat
			_has_overridden_mat = true
	if _dissolve_mat != null:
		_dissolve_mat.set_shader_parameter("dissolve_amount", dissolve_amount)
		_dissolve_mat.set_shader_parameter("edge_color", edge_color)
		_dissolve_mat.set_shader_parameter("edge_hot_color", edge_hot_color)
		_dissolve_mat.set_shader_parameter("edge_width", edge_width)
		_dissolve_mat.set_shader_parameter("pixel_cell_px", pixel_cell_px)
		_dissolve_mat.set_shader_parameter("sweep_direction", sweep_direction)


func _restore_material_if_needed() -> void:
	var ci: CanvasItem = _resolve_canvas_target()
	if _has_overridden_mat and ci != null:
		ci.material = _saved_material
	_has_overridden_mat = false
	_saved_material = null
	_dissolve_mat = null
