@tool
class_name PFStudioPoseKeyframeProxy
extends Resource
## Редакторский прокси-ресурс для ключевой позы в `PFPixelPoseClip.keyframes` (v1.0.2, §§24-25).
##
## Гарантии v1.0.2:
## - Стабильная идентификация элемента по ссылке `PFPixelPose` (`_known_pose_refs`), а не по хрупкому сырому индексу:
##   вставка, удаление или пересортировка соседних ключей НЕ приводят к порче чужого ключа!
## - Безопасная инвалидация (`is_stale` / `is_proxy_stale()`): если связанный ключ удалён,
##   запись в устаревший прокси безопасно игнорируется вместо перезаписи другого элемента.

var source_clip: Resource = null
var key_index: int = -1
var is_stale: bool = false
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false
var _bound_pose_ref: Resource = null
var _known_pose_refs: Array[Resource] = []
var _bound_time: float = -1.0

@export_group("Keyframe Timing")
@export_range(0.0, 1.0, 0.005) var normalized_time: float = 0.0:
	set(v):
		var c: float = clampf(v, 0.0, 1.0)
		if _syncing or is_equal_approx(normalized_time, c):
			normalized_time = c
			return
		normalized_time = c
		_commit_to_source("Edit Key Pose Time")

@export_enum("inherit", "linear", "ease_in", "ease_out", "ease_in_out", "cubic_hermite", "bezier", "snappy_overshoot", "stepped") var ease: String = "inherit":
	set(v):
		if _syncing or ease == v:
			ease = v
			return
		ease = v
		_commit_to_source("Edit Key Pose Curve")

@export_range(0.0, 0.95, 0.02) var hold: float = 0.0:
	set(v):
		var c: float = clampf(v, 0.0, 0.95)
		if _syncing or is_equal_approx(hold, c):
			hold = c
			return
		hold = c
		_commit_to_source("Edit Key Pose Hold")

@export_group("Torso & Head")
@export_range(-45.0, 55.0, 0.5) var lean_deg: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(lean_deg, v):
			lean_deg = v
			return
		lean_deg = v
		_commit_to_source("Edit Pose Lean")

@export_range(-12.0, 18.0, 0.5) var crouch: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(crouch, v):
			crouch = v
			return
		crouch = v
		_commit_to_source("Edit Pose Crouch")

@export_range(-10.0, 10.0, 0.5) var bob: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(bob, v):
			bob = v
			return
		bob = v
		_commit_to_source("Edit Pose Bob")

@export var pelvis_shift: Vector2 = Vector2.ZERO:
	set(v):
		if _syncing or pelvis_shift.is_equal_approx(v):
			pelvis_shift = v
			return
		pelvis_shift = v
		_commit_to_source("Edit Pose Pelvis Shift")

@export_range(-45.0, 45.0, 0.5) var head_deg: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(head_deg, v):
			head_deg = v
			return
		head_deg = v
		_commit_to_source("Edit Pose Head Angle")

@export_group("Arms (shoulder_deg, elbow_deg)")
@export var arm_near: Vector2 = Vector2(-8.0, 22.0):
	set(v):
		if _syncing or arm_near.is_equal_approx(v):
			arm_near = v
			return
		arm_near = v
		_commit_to_source("Edit Pose Near Arm")

@export var arm_far: Vector2 = Vector2(24.0, 16.0):
	set(v):
		if _syncing or arm_far.is_equal_approx(v):
			arm_far = v
			return
		arm_far = v
		_commit_to_source("Edit Pose Far Arm")

@export_group("Legs (hip_deg, knee_deg, foot_deg)")
@export var leg_near: Vector3 = Vector3(-12.0, 6.0, 0.0):
	set(v):
		if _syncing or leg_near.is_equal_approx(v):
			leg_near = v
			return
		leg_near = v
		_commit_to_source("Edit Pose Near Leg")

@export var leg_far: Vector3 = Vector3(16.0, 10.0, 0.0):
	set(v):
		if _syncing or leg_far.is_equal_approx(v):
			leg_far = v
			return
		leg_far = v
		_commit_to_source("Edit Pose Far Leg")

@export_group("Weapon & Expressive")
@export_enum("Near Hand", "Far Hand", "Back", "None") var item_hand: int = 0:
	set(v):
		if _syncing or item_hand == v:
			item_hand = v
			return
		item_hand = v
		_commit_to_source("Edit Pose Item Hand")

@export_range(-180.0, 180.0, 1.0) var item_angle_deg: float = 34.0:
	set(v):
		if _syncing or is_equal_approx(item_angle_deg, v):
			item_angle_deg = v
			return
		item_angle_deg = v
		_commit_to_source("Edit Pose Weapon Angle")

@export_range(0.0, 1.0, 0.05) var smear_alpha: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(smear_alpha, v):
			smear_alpha = v
			return
		smear_alpha = v
		_commit_to_source("Edit Pose Smear")

@export_range(-1.0, 2.0, 0.05) var cloth_flare: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(cloth_flare, v):
			cloth_flare = v
			return
		cloth_flare = v
		_commit_to_source("Edit Pose Cloth Flare")

@export_range(0.0, 1.0, 0.05) var contact_near: float = 1.0:
	set(v):
		if _syncing or is_equal_approx(contact_near, v):
			contact_near = v
			return
		contact_near = v
		_commit_to_source("Edit Pose Near Contact")

@export_range(0.0, 1.0, 0.05) var contact_far: float = 1.0:
	set(v):
		if _syncing or is_equal_approx(contact_far, v):
			contact_far = v
			return
		contact_far = v
		_commit_to_source("Edit Pose Far Contact")


func bind(clip: Resource, idx: int, ur: PFStudioUndoRedoService = null, on_changed: Callable = Callable()) -> void:
	source_clip = clip
	key_index = idx
	is_stale = false
	_ur_service = ur
	_on_changed_cb = on_changed
	_bound_pose_ref = null
	_known_pose_refs.clear()
	_bound_time = -1.0
	if clip != null and idx >= 0:
		var kfs_v: Variant = clip.get("keyframes")
		if kfs_v is Array and idx < (kfs_v as Array).size():
			var kf: Dictionary = (kfs_v as Array)[idx] as Dictionary
			_bound_pose_ref = kf.get("pose", null) as Resource
			if _bound_pose_ref != null:
				_known_pose_refs.append(_bound_pose_ref)
			_bound_time = float(kf.get("time", -1.0))
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func is_proxy_stale() -> bool:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return true
	var kfs_v: Variant = source_clip.get("keyframes")
	if not (kfs_v is Array):
		is_stale = true
		return true
	var idx: int = _resolve_current_index(kfs_v as Array)
	is_stale = (idx < 0)
	return is_stale


func _resolve_current_index(kfs: Array) -> int:
	if not _known_pose_refs.is_empty():
		for i in kfs.size():
			var d: Variant = kfs[i]
			if d is Dictionary:
				var p: Variant = (d as Dictionary).get("pose", null)
				if p is Resource and _known_pose_refs.has(p as Resource):
					key_index = i
					return i
		return -1
	if key_index >= 0 and key_index < kfs.size():
		var d2: Dictionary = kfs[key_index] as Dictionary
		if _bound_time < 0.0 or absf(float(d2.get("time", -99.0)) - _bound_time) < 0.002:
			return key_index
	return -1


func refresh_from_source() -> void:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return
	var kfs_v: Variant = source_clip.get("keyframes")
	if not (kfs_v is Array):
		is_stale = true
		return
	var idx: int = _resolve_current_index(kfs_v as Array)
	if idx < 0:
		is_stale = true
		resource_name = "Key Pose [Removed / Stale]"
		return
	is_stale = false
	key_index = idx
	var kf: Dictionary = (kfs_v as Array)[idx] as Dictionary
	var p: Resource = kf.get("pose", null) as Resource
	if p != null and not _known_pose_refs.has(p):
		_known_pose_refs.append(p)
	_bound_pose_ref = p
	_bound_time = clampf(float(kf.get("time", 0.0)), 0.0, 1.0)
	_syncing = true
	normalized_time = _bound_time
	var raw_ease: String = String(kf.get("ease", ""))
	ease = "inherit" if raw_ease == "" else raw_ease
	hold = clampf(float(kf.get("hold", 0.0)), 0.0, 0.95)
	if p != null:
		lean_deg = float(p.get("lean_deg"))
		crouch = float(p.get("crouch"))
		bob = float(p.get("bob"))
		pelvis_shift = p.get("pelvis_shift") as Vector2 if p.get("pelvis_shift") is Vector2 else Vector2.ZERO
		head_deg = float(p.get("head_deg"))
		arm_near = p.get("arm_near") as Vector2 if p.get("arm_near") is Vector2 else Vector2(-8.0, 22.0)
		arm_far = p.get("arm_far") as Vector2 if p.get("arm_far") is Vector2 else Vector2(24.0, 16.0)
		leg_near = p.get("leg_near") as Vector3 if p.get("leg_near") is Vector3 else Vector3(-12.0, 6.0, 0.0)
		leg_far = p.get("leg_far") as Vector3 if p.get("leg_far") is Vector3 else Vector3(16.0, 10.0, 0.0)
		item_hand = int(p.get("item_hand"))
		item_angle_deg = float(p.get("item_angle_deg"))
		smear_alpha = float(p.get("smear_alpha"))
		cloth_flare = float(p.get("cloth_flare"))
		contact_near = float(p.get("contact_near"))
		contact_far = float(p.get("contact_far"))
	resource_name = "Key Pose #%d (%.0f%%)" % [key_index, normalized_time * 100.0]
	_syncing = false


func _commit_to_source(action_name: String) -> void:
	if source_clip == null or not is_instance_valid(source_clip):
		is_stale = true
		return
	var kfs_v: Variant = source_clip.get("keyframes")
	if not (kfs_v is Array):
		is_stale = true
		return
	var kfs_arr: Array = kfs_v as Array
	var idx: int = _resolve_current_index(kfs_arr)
	if idx < 0:
		is_stale = true
		resource_name = "Key Pose [Removed / Stale]"
		return
	is_stale = false
	key_index = idx

	# Сохраняем ссылки `pose` у соседних (нетронутых) ключей и клонируем `pose` только для редактируемого ключа!
	var old_arr: Array[Dictionary] = _shallow_clone_keyframes(kfs_arr)
	var new_arr: Array[Dictionary] = _shallow_clone_keyframes(kfs_arr)
	var entry: Dictionary = new_arr[idx].duplicate(false)
	entry["time"] = normalized_time
	entry["ease"] = "" if ease == "inherit" else ease
	entry["hold"] = hold
	var old_p: Resource = entry.get("pose", null) as Resource
	if old_p != null:
		if not _known_pose_refs.has(old_p):
			_known_pose_refs.append(old_p)
		var new_p: Resource = old_p.duplicate(true)
		new_p.set("lean_deg", lean_deg)
		new_p.set("crouch", crouch)
		new_p.set("bob", bob)
		new_p.set("pelvis_shift", pelvis_shift)
		new_p.set("head_deg", head_deg)
		new_p.set("arm_near", arm_near)
		new_p.set("arm_far", arm_far)
		new_p.set("leg_near", leg_near)
		new_p.set("leg_far", leg_far)
		new_p.set("item_hand", item_hand)
		new_p.set("item_angle_deg", item_angle_deg)
		new_p.set("smear_alpha", smear_alpha)
		new_p.set("cloth_flare", cloth_flare)
		new_p.set("contact_near", contact_near)
		new_p.set("contact_far", contact_far)
		entry["pose"] = new_p
		_bound_pose_ref = new_p
		if not _known_pose_refs.has(new_p):
			_known_pose_refs.append(new_p)
	new_arr[idx] = entry
	_bound_time = normalized_time
	resource_name = "Key Pose #%d (%.0f%%)" % [key_index, normalized_time * 100.0]

	var post_cb := func() -> void:
		if is_instance_valid(source_clip):
			source_clip.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_clip, &"keyframes", old_arr, new_arr, post_cb, self)
	else:
		source_clip.set("keyframes", new_arr)
		post_cb.call()


static func _shallow_clone_keyframes(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d_v in src:
		if d_v is Dictionary:
			out.append((d_v as Dictionary).duplicate(false))
	return out
