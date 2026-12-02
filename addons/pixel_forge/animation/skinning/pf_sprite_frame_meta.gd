@tool
class_name PFSpriteFrameMeta
extends Resource
## Разметка одного художественного спрайтового кадра (Annotated Sprite Animation, Pixel Forge v4):
## Хранит текстуру, origin/pivot, координаты суставов и точек опоры (heel/sole/toe),
## сокеты предметов, точки крепления одежды, контактные фазы, порядок отрисовки и события кадра.
## Координаты задаются в локальных пикселях персонажа относительно origin (x вправо, y вниз; стопы у y ≈ 0).

@export var frame_index: int = 0
@export var texture: Texture2D = null
@export_range(0.1, 10.0, 0.05) var duration_weight: float = 1.0
@export var origin_px: Vector2 = Vector2(32.0, 60.0)
@export var pivot_px: Vector2 = Vector2(32.0, 60.0)
@export var frame_offset: Vector2 = Vector2.ZERO

@export_group("Annotated Joints (relative to origin, facing right)")
## Ключи: pelvis, neck, head, shoulder_n, elbow_n, hand_n, shoulder_f, elbow_f, hand_f,
## hip_n, knee_n, ankle_n, heel_n, sole_n, toe_n, hip_f, knee_f, ankle_f, heel_f, sole_f, toe_f
@export var joints: Dictionary = {}

@export_group("Sockets, Cloth & Contacts")
## Ключи: item_root, item_tip, weapon_fx, lantern, cloak_top, cloak_tip и др. (Vector2)
@export var sockets: Dictionary = {}
@export var cloth_anchors: Dictionary = {}
@export_range(0.0, 1.0, 0.05) var contact_near: float = 1.0
@export_range(0.0, 1.0, 0.05) var contact_far: float = 1.0
## -1.0 = пятка, 0.0 = подошва, +1.0 = носок
@export_range(-1.0, 1.0, 0.1) var foot_pivot_near: float = 0.0
@export_range(-1.0, 1.0, 0.1) var foot_pivot_far: float = 0.0

@export_group("Procedural Rules & Layering")
## Битовая маска PFPixelPose.MASK_* допустимой процедурной коррекции на этом кадре
@export var allowed_procedural_mask: int = PFPixelPose.MASK_ALL
@export var allow_ik_near: bool = true
@export var allow_ik_far: bool = true
@export var draw_order: PackedStringArray = PackedStringArray()
@export var occlusions: Dictionary = {}
@export var events: PackedStringArray = PackedStringArray()
## Происхождение разметки по ключам суставов/сокетов ("verified" / "auto_estimated" / "approximate" / "missing")
@export var annotation_status: Dictionary = {}
@export var annotation_source: String = "auto_estimated"


func get_joint_local(joint_name: String, facing_left: bool = false, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if not joints.has(joint_name):
		return fallback
	var v: Vector2 = joints[joint_name] as Vector2
	return Vector2(-v.x, v.y) if facing_left else v


func get_socket_local(socket_name: String, facing_left: bool = false, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if sockets.has(socket_name):
		var sv: Vector2 = sockets[socket_name] as Vector2
		return Vector2(-sv.x, sv.y) if facing_left else sv
	if joints.has(socket_name):
		return get_joint_local(socket_name, facing_left, fallback)
	return fallback


func has_joint(joint_name: String) -> bool:
	return joints.has(joint_name)


func has_socket(socket_name: String) -> bool:
	return sockets.has(socket_name) or joints.has(socket_name)


func set_joint_local(joint_name: String, local_right_pos: Vector2, status: String = "verified") -> void:
	joints[joint_name] = local_right_pos
	if status != "":
		annotation_status[joint_name] = status


func set_socket_local(socket_name: String, local_right_pos: Vector2, status: String = "verified") -> void:
	sockets[socket_name] = local_right_pos
	if status != "":
		annotation_status[socket_name] = status


func get_annotation_status(key: String) -> String:
	if annotation_status.has(key):
		return String(annotation_status[key])
	if joints.has(key) or sockets.has(key) or cloth_anchors.has(key):
		return annotation_source
	return "missing"


func is_entry_verified(key: String) -> bool:
	return get_annotation_status(key) == "verified"


func get_verification_summary() -> Dictionary:
	var counts: Dictionary = {"verified": 0, "auto_estimated": 0, "approximate": 0, "missing": 0}
	for k in annotation_status.keys():
		var st: String = String(annotation_status[k])
		counts[st] = int(counts.get(st, 0)) + 1
	return counts


func clone_meta() -> PFSpriteFrameMeta:
	var c := PFSpriteFrameMeta.new()
	c.frame_index = frame_index
	c.texture = texture
	c.duration_weight = duration_weight
	c.origin_px = origin_px
	c.pivot_px = pivot_px
	c.frame_offset = frame_offset
	c.joints = joints.duplicate(true)
	c.sockets = sockets.duplicate(true)
	c.cloth_anchors = cloth_anchors.duplicate(true)
	c.contact_near = contact_near
	c.contact_far = contact_far
	c.foot_pivot_near = foot_pivot_near
	c.foot_pivot_far = foot_pivot_far
	c.allowed_procedural_mask = allowed_procedural_mask
	c.allow_ik_near = allow_ik_near
	c.allow_ik_far = allow_ik_far
	c.draw_order = draw_order.duplicate()
	c.occlusions = occlusions.duplicate(true)
	c.events = events.duplicate()
	c.annotation_status = annotation_status.duplicate(true)
	c.annotation_source = annotation_source
	return c


## Зеркалирование ближних/дальних суставов и контактов для редактора разметки.
func mirror_limbs() -> void:
	var pairs: Array = [
		["shoulder_n", "shoulder_f"],
		["elbow_n", "elbow_f"],
		["hand_n", "hand_f"],
		["hip_n", "hip_f"],
		["knee_n", "knee_f"],
		["ankle_n", "ankle_f"],
		["heel_n", "heel_f"],
		["sole_n", "sole_f"],
		["toe_n", "toe_f"],
	]
	for pair in pairs:
		var a_k: String = String(pair[0])
		var b_k: String = String(pair[1])
		var has_a: bool = joints.has(a_k)
		var has_b: bool = joints.has(b_k)
		if has_a and has_b:
			var tmp: Vector2 = joints[a_k] as Vector2
			joints[a_k] = joints[b_k]
			joints[b_k] = tmp
	var tc: float = contact_near
	contact_near = contact_far
	contact_far = tc
	var tp: float = foot_pivot_near
	foot_pivot_near = foot_pivot_far
	foot_pivot_far = tp


## Полуавтоматическое заполнение стартовой разметки по текущей позе PFPixelSkeleton2D.
func seed_from_skeleton(sk: PFPixelSkeleton2D) -> void:
	if sk == null or sk.profile == null or sk.joints.is_empty():
		return
	var orig: Vector2 = sk.profile.origin_px
	for k in [
		"pelvis", "neck", "shoulder_n", "elbow_n", "hand_n", "shoulder_f", "elbow_f", "hand_f",
		"hip_n", "knee_n", "ankle_n", "hip_f", "knee_f", "ankle_f",
		"heel_n", "sole_n", "toe_n", "heel_f", "sole_f", "toe_f"
	]:
		if sk.joints.has(k):
			joints[k] = (sk.joints[k] as Vector2) - orig
	if sk.joints.has("neck"):
		joints["head"] = (sk.joints["neck"] as Vector2) - orig + Vector2(0.0, -5.0)
	if sk.joints.has("item_root"):
		sockets["item_root"] = (sk.joints["item_root"] as Vector2) - orig
	if sk.joints.has("item_tip"):
		sockets["item_tip"] = (sk.joints["item_tip"] as Vector2) - orig
	var coat_pts: PackedVector2Array = sk.get_coat_points_canvas()
	if coat_pts.size() >= 2:
		cloth_anchors["cloak_top"] = coat_pts[0] - orig
		cloth_anchors["cloak_tip"] = coat_pts[coat_pts.size() - 1] - orig
	if sk.current_pose != null:
		contact_near = sk.current_pose.contact_near
		contact_far = sk.current_pose.contact_far
		foot_pivot_near = sk.current_pose.foot_pivot_near
		foot_pivot_far = sk.current_pose.foot_pivot_far


## Интерполяция разметки между двумя кадрами (используется в редакторе для быстрого заполнения промежуточных кадров).
static func interpolate_into(a: PFSpriteFrameMeta, b: PFSpriteFrameMeta, t: float, dst: PFSpriteFrameMeta) -> void:
	if a == null or b == null or dst == null:
		return
	var u: float = clampf(t, 0.0, 1.0)
	for k in a.joints.keys():
		if b.joints.has(k):
			dst.joints[k] = (a.joints[k] as Vector2).lerp(b.joints[k] as Vector2, u)
	for sk_k in a.sockets.keys():
		if b.sockets.has(sk_k):
			dst.sockets[sk_k] = (a.sockets[sk_k] as Vector2).lerp(b.sockets[sk_k] as Vector2, u)
	dst.contact_near = lerpf(a.contact_near, b.contact_near, u)
	dst.contact_far = lerpf(a.contact_far, b.contact_far, u)
	dst.foot_pivot_near = lerpf(a.foot_pivot_near, b.foot_pivot_near, u)
	dst.foot_pivot_far = lerpf(a.foot_pivot_far, b.foot_pivot_far, u)


func to_dict() -> Dictionary:
	var j_out: Dictionary = {}
	for k in joints.keys():
		var v: Vector2 = joints[k] as Vector2
		j_out[k] = [snappedf(v.x, 0.05), snappedf(v.y, 0.05)]
	var s_out: Dictionary = {}
	for k in sockets.keys():
		var v: Vector2 = sockets[k] as Vector2
		s_out[k] = [snappedf(v.x, 0.05), snappedf(v.y, 0.05)]
	var c_out: Dictionary = {}
	for k in cloth_anchors.keys():
		var v: Vector2 = cloth_anchors[k] as Vector2
		c_out[k] = [snappedf(v.x, 0.05), snappedf(v.y, 0.05)]
	return {
		"frame_index": frame_index,
		"duration_weight": duration_weight,
		"origin": [origin_px.x, origin_px.y],
		"pivot": [pivot_px.x, pivot_px.y],
		"joints": j_out,
		"sockets": s_out,
		"cloth_anchors": c_out,
		"contact_near": contact_near,
		"contact_far": contact_far,
		"foot_pivot_near": foot_pivot_near,
		"foot_pivot_far": foot_pivot_far,
		"allow_ik_near": allow_ik_near,
		"allow_ik_far": allow_ik_far,
		"draw_order": Array(draw_order),
		"occlusions": occlusions.duplicate(true),
		"events": Array(events),
		"annotation_source": annotation_source,
		"annotation_status": annotation_status.duplicate(true),
	}


func apply_dict(d: Dictionary) -> void:
	if d.has("duration_weight"):
		duration_weight = maxf(0.1, float(d["duration_weight"]))
	if d.has("origin") and d["origin"] is Array and (d["origin"] as Array).size() >= 2:
		var oa: Array = d["origin"] as Array
		origin_px = Vector2(float(oa[0]), float(oa[1]))
	if d.has("pivot") and d["pivot"] is Array and (d["pivot"] as Array).size() >= 2:
		var pa: Array = d["pivot"] as Array
		pivot_px = Vector2(float(pa[0]), float(pa[1]))
	if d.has("annotation_source"):
		annotation_source = String(d["annotation_source"])
	if d.has("joints") and d["joints"] is Dictionary:
		for k in (d["joints"] as Dictionary).keys():
			var arr: Variant = (d["joints"] as Dictionary)[k]
			if arr is Array and (arr as Array).size() >= 2:
				joints[String(k)] = Vector2(float((arr as Array)[0]), float((arr as Array)[1]))
	if d.has("sockets") and d["sockets"] is Dictionary:
		for k in (d["sockets"] as Dictionary).keys():
			var arr2: Variant = (d["sockets"] as Dictionary)[k]
			if arr2 is Array and (arr2 as Array).size() >= 2:
				sockets[String(k)] = Vector2(float((arr2 as Array)[0]), float((arr2 as Array)[1]))
	if d.has("cloth_anchors") and d["cloth_anchors"] is Dictionary:
		for k in (d["cloth_anchors"] as Dictionary).keys():
			var arr3: Variant = (d["cloth_anchors"] as Dictionary)[k]
			if arr3 is Array and (arr3 as Array).size() >= 2:
				cloth_anchors[String(k)] = Vector2(float((arr3 as Array)[0]), float((arr3 as Array)[1]))
	if d.has("contact_near"):
		contact_near = clampf(float(d["contact_near"]), 0.0, 1.0)
	if d.has("contact_far"):
		contact_far = clampf(float(d["contact_far"]), 0.0, 1.0)
	if d.has("foot_pivot_near"):
		foot_pivot_near = clampf(float(d["foot_pivot_near"]), -1.0, 1.0)
	if d.has("foot_pivot_far"):
		foot_pivot_far = clampf(float(d["foot_pivot_far"]), -1.0, 1.0)
	if d.has("allow_ik_near"):
		allow_ik_near = bool(d["allow_ik_near"])
	if d.has("allow_ik_far"):
		allow_ik_far = bool(d["allow_ik_far"])
	if d.has("draw_order") and d["draw_order"] is Array:
		var dro := PackedStringArray()
		for item in (d["draw_order"] as Array):
			dro.append(String(item))
		draw_order = dro
	if d.has("occlusions") and d["occlusions"] is Dictionary:
		occlusions = (d["occlusions"] as Dictionary).duplicate(true)
	if d.has("events") and d["events"] is Array:
		var evs := PackedStringArray()
		for ev in (d["events"] as Array):
			evs.append(String(ev))
		events = evs
	if d.has("annotation_status") and d["annotation_status"] is Dictionary:
		for k in (d["annotation_status"] as Dictionary).keys():
			annotation_status[String(k)] = String((d["annotation_status"] as Dictionary)[k])
