@tool
class_name PFParallaxRig2D
extends Node2D
## Контроллер многослойного параллакса (Advanced Parallax):
## Управляет дочерними PFParallaxLayer2D, отслеживает активную Camera2D,
## рассчитывает воздушную перспективу и поддерживает процедурный силуэтный фон для быстрого прототипирования.

@export_enum("custom", "harbor_night_depth", "cathedral_vault", "amber_sunset_ridge", "misty_forest") var preset_name: String = "harbor_night_depth":
	set(v):
		preset_name = v
		if v != "custom":
			PFParallaxPreset.builtin(v).apply_to(self)

@export var camera_path: NodePath = NodePath("")
@export var anchor_camera_pos: Vector2 = Vector2(240.0, 135.0)
@export var aerial_haze_color: Color = Color("#1b2942"):
	set(v):
		aerial_haze_color = v
		sync_layers()

@export_range(0.0, 0.85, 0.05) var aerial_haze_strength: float = 0.44:
	set(v):
		aerial_haze_strength = v
		sync_layers()

@export_range(0.0, 10.0, 0.25) var global_wind_scroll_mult: float = 1.0
@export var pixel_snap: bool = true

var _camera: Camera2D = null
var _layers: Array[PFParallaxLayer2D] = []


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFParallaxPreset.builtin(preset_name).apply_to(self)
	sync_layers()


func bind_camera(cam: Camera2D) -> void:
	_camera = cam
	if cam != null:
		anchor_camera_pos = cam.global_position


func sync_layers() -> void:
	_layers.clear()
	for ch in get_children():
		if ch is PFParallaxLayer2D:
			_layers.append(ch as PFParallaxLayer2D)
	_step_layers(0.0)


func get_layer_count() -> int:
	return _layers.size()


func _resolve_camera() -> Camera2D:
	if _camera != null and is_instance_valid(_camera):
		return _camera
	if camera_path != NodePath("") and has_node(camera_path):
		_camera = get_node(camera_path) as Camera2D
		return _camera
	if get_viewport() != null:
		_camera = get_viewport().get_camera_2d()
	return _camera


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	_step_layers(dt)


func _step_layers(dt: float) -> void:
	if _layers.is_empty():
		return
	var cam: Camera2D = _resolve_camera()
	var cam_pos: Vector2 = cam.get_screen_center_position() if (cam != null and is_inside_tree()) else anchor_camera_pos
	var cam_delta: Vector2 = cam_pos - anchor_camera_pos
	for l in _layers:
		if is_instance_valid(l):
			l.update_from_camera(cam_delta, dt, aerial_haze_color, aerial_haze_strength, global_wind_scroll_mult, pixel_snap)
