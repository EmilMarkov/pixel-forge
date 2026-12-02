@tool
class_name PFSpriteClip
extends Resource
## Клип спрайтовой анимации Pixel Forge (Модуль 2.4 Advanced Sprite Animator):
## Поддерживает покадровые текстуры или индексы, индивидуальные трансформации,
## кривые движения, события на кадрах и треки точек крепления (сокетов).

@export var clip_name: String = "idle"
@export_range(1.0, 60.0, 1.0) var fps: float = 8.0
@export var loop: bool = true
@export var ease_curve: String = "ease_in_out"  # linear | ease_in | ease_out | ease_in_out | snappy_overshoot | stepped

@export var frames: PackedInt32Array = PackedInt32Array()
@export var frame_textures: Array[Texture2D] = []
@export var frame_offsets: Array[Vector2] = []
@export var frame_scales: Array[Vector2] = []
@export var frame_rotations_deg: PackedFloat32Array = PackedFloat32Array()

## Словарь: { int frame_idx: Array[String] }
@export var events: Dictionary = {}

## Словарь: { String socket_name: Array[Vector3(x, y, rot_deg)] }
@export var sockets: Dictionary = {}


func get_frame_count() -> int:
	return maxi(1, maxi(frame_textures.size(), maxi(frames.size(), frame_offsets.size())))


func get_frame_texture(idx: int) -> Texture2D:
	if frame_textures.is_empty():
		return null
	var ci: int = clampi(idx, 0, frame_textures.size() - 1)
	return frame_textures[ci]


func get_frame_transform(idx: int) -> Dictionary:
	var off: Vector2 = frame_offsets[idx] if idx >= 0 and idx < frame_offsets.size() else Vector2.ZERO
	var sc: Vector2 = frame_scales[idx] if idx >= 0 and idx < frame_scales.size() else Vector2.ONE
	var rot: float = frame_rotations_deg[idx] if idx >= 0 and idx < frame_rotations_deg.size() else 0.0
	return {"offset": off, "scale": sc, "rotation_deg": rot}


func add_event(frame_idx: int, event_name: String) -> void:
	if event_name == "":
		return
	var arr: Array = []
	if events.has(frame_idx):
		arr = events[frame_idx] as Array
	if not arr.has(event_name):
		arr.append(event_name)
	events[frame_idx] = arr


func get_events_at(frame_idx: int) -> Array:
	if events.has(frame_idx):
		return events[frame_idx] as Array
	return []


func set_socket_track(socket_name: String, track: Array[Vector3]) -> void:
	sockets[socket_name] = track


func get_socket_pose(socket_name: String, frame_idx: int) -> Vector3:
	if not sockets.has(socket_name):
		return Vector3.ZERO
	var arr: Array = sockets[socket_name] as Array
	if arr.is_empty():
		return Vector3.ZERO
	var ci: int = clampi(frame_idx, 0, arr.size() - 1)
	var v: Variant = arr[ci]
	if v is Vector3:
		return v as Vector3
	return Vector3.ZERO


static func eval_curve(t: float, curve_name: String) -> float:
	var u: float = clampf(t, 0.0, 1.0)
	match curve_name:
		"stepped":
			return 1.0 if u >= 1.0 else 0.0
		"ease_in":
			return u * u
		"ease_out":
			return 1.0 - (1.0 - u) * (1.0 - u)
		"ease_in_out":
			return u * u * (3.0 - 2.0 * u)
		"snappy_overshoot":
			var s: float = 1.70158
			var m: float = u - 1.0
			return 1.0 + (s + 1.0) * (m * m * m) + s * (m * m)
		_:
			return u
