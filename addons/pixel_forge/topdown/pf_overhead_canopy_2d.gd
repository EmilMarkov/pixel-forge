@tool
class_name PFOverheadCanopy2D
extends Area2D
## Top-Down 2D / 3/4 Overhead Canopy / Roof Fade-Out Controller (Pixel Forge v2.0).
##
## Smoothly fades overhead roofs, tree crowns, stone arches, or bridges when a player/actor
## walks behind/underneath them, keeping silhouettes readable without hard popping.

signal canopy_occluded_changed(is_occluded: bool)

@export var visual_target_path: NodePath = NodePath("")
@export var occluder_group: StringName = &"player"
@export_range(0.05, 0.9, 0.05) var faded_alpha: float = 0.30
@export_range(1.0, 20.0, 0.5) var fade_speed: float = 9.0
@export var elevated_z_index: int = 20

var _visual_target: CanvasItem = null
var _overlapping_count: int = 0
var _cur_alpha: float = 1.0
var _is_occluded: bool = false


func _ready() -> void:
	z_index = elevated_z_index
	if visual_target_path != NodePath("") and has_node(visual_target_path):
		_visual_target = get_node(visual_target_path) as CanvasItem
	elif get_parent() is CanvasItem:
		_visual_target = self
	if not Engine.is_editor_hint():
		if not body_entered.is_connected(_on_body_entered):
			body_entered.connect(_on_body_entered)
		if not body_exited.is_connected(_on_body_exited):
			body_exited.connect(_on_body_exited)


func set_visual_target(ci: CanvasItem) -> void:
	_visual_target = ci


func is_occluded() -> bool:
	return _is_occluded


func set_occluded_manual(occluded: bool) -> void:
	_overlapping_count = 1 if occluded else 0
	_update_occluded_state()


func _matches_actor(body: Node) -> bool:
	if body == null:
		return false
	if occluder_group == &"":
		return body is CharacterBody2D
	return body.is_in_group(occluder_group) or body is PFTopDownController2D


func _on_body_entered(body: Node) -> void:
	if _matches_actor(body):
		_overlapping_count += 1
		_update_occluded_state()


func _on_body_exited(body: Node) -> void:
	if _matches_actor(body):
		_overlapping_count = maxi(0, _overlapping_count - 1)
		_update_occluded_state()


func _update_occluded_state() -> void:
	var next_occ: bool = _overlapping_count > 0
	if next_occ != _is_occluded:
		_is_occluded = next_occ
		canopy_occluded_changed.emit(_is_occluded)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var tgt_a: float = faded_alpha if _is_occluded else 1.0
	if absf(_cur_alpha - tgt_a) <= 0.002:
		_cur_alpha = tgt_a
	else:
		_cur_alpha = PFGrid.damp_float(_cur_alpha, tgt_a, fade_speed, minf(delta, 0.05))
	var target: CanvasItem = _visual_target if (_visual_target != null and is_instance_valid(_visual_target)) else self
	target.modulate.a = _cur_alpha
