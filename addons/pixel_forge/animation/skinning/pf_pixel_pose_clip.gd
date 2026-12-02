@tool
class_name PFPixelPoseClip
extends Resource
## Единый клип гибридной пиксельной анимации (Pixel Forge v4 — Unified Sprite + Pose Clip):
## Объединяет в одном ресурсе (100% обратная совместимость со старыми клипами):
## - Художественные покадровые спрайты (sprite_frames: Array[PFSpriteFrameMeta]) с индивидуальной длительностью кадров,
##   разметкой суставов, сокетов, контактов и событий;
## - Скелетные ключевые позы с кривыми linear, stepped, ease_in/out/in_out, snappy_overshoot, bezier и
##   циклическим cubic_hermite (C1-непрерывность скорости без «пульсации» между ключами!);
## - Индивидуальные кривые по частям тела (part_curves), удержание кадров (hold), аддитивность;
## - Явные контактные окна (contact_windows_near / far) и правила процедурной адаптации;
## - Геометрический анализатор длины шага (analyze_locomotion_geometry) по реальным пропорциям PFRigProfile!

@export var clip_name: String = "idle"
@export_range(0.05, 8.0, 0.02) var duration: float = 0.6
@export var loop: bool = true
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "cubic_hermite", "bezier", "snappy_overshoot", "stepped") var ease_curve: String = "ease_in_out"

@export_group("Pixel Artistic Timing")
## 0 = непрерывная интерполяция; 8/12/16/20/24/30/60 = художественная дискретизация поз (IK при этом остаётся 60 Гц!)
@export_range(0.0, 60.0, 1.0) var animation_fps: float = 0.0

@export_group("Unified Artistic Sprite Track")
## Художественные размеченные кадры клипа (PFSpriteFrameMeta) — единый источник геометрии в Full Sprite Mode!
@export var sprite_frames: Array[PFSpriteFrameMeta] = []
@export_range(0.0, 60.0, 1.0) var sprite_fps: float = 0.0
@export var sprite_anim_name: String = ""
## true = события в Full Sprite Mode берутся из разметки sprite_frames без дублирования!
@export var sprite_events_authoritative: bool = false
## -1 = режим контроллера; 0 = FULL_SPRITE, 1 = HYBRID_PARTS, 2 = PROCEDURAL
@export_range(-1, 2, 1) var preferred_display_mode: int = -1

@export_group("Locomotion Sync & Procedural Rules")
@export_range(0.0, 320.0, 2.0) var reference_speed_px: float = 0.0
@export_range(0.0, 200.0, 1.0) var stride_length_px: float = 0.0
@export var allowed_procedural_mask: int = PFPixelPose.MASK_ALL
@export var allowed_ik_near: bool = true
@export var allowed_ik_far: bool = true

@export_group("Additive Settings")
@export var is_additive: bool = false
@export var reference_pose: PFPixelPose = null

@export_group("Per-Foot Contact Windows (u_start, u_end in 0..1)")
@export var contact_windows_near: Array[Vector2] = []
@export var contact_windows_far: Array[Vector2] = []

## Массив ключей: { "time": float (0..1), "pose": PFPixelPose, "ease": String, "hold": float (0..0.95),
## "part_curves": Dictionary, "bezier_p1": Vector2, "bezier_p2": Vector2, "tension": float }
@export var keyframes: Array[Dictionary] = []

## Массив событий: { "time": float (0..1), "name": String, "category": String }
@export var events: Array[Dictionary] = []

var _scratch_part: PFPixelPose = null
var _hermite_buf: PFPixelPose = null


func has_sprite_frames() -> bool:
	return not sprite_frames.is_empty()


func get_sprite_frame_count() -> int:
	return sprite_frames.size()


func get_sprite_frame(idx: int) -> PFSpriteFrameMeta:
	if idx < 0 or idx >= sprite_frames.size():
		return null
	return sprite_frames[idx]


## Выбирает индекс художественного кадра по нормализованной фазе 0..1 с учётом индивидуальных duration_weight!
func sample_sprite_frame_index(time_01: float) -> int:
	var n: int = sprite_frames.size()
	if n <= 0:
		return -1
	if n == 1:
		return 0
	var u: float = fposmod(time_01, 1.0) if loop else clampf(time_01, 0.0, 0.99999)
	var total_w: float = 0.0
	for fm in sprite_frames:
		total_w += maxf(0.1, fm.duration_weight) if fm != null else 1.0
	if total_w <= 0.001:
		return clampi(int(floorf(u * float(n))), 0, n - 1)
	var target: float = u * total_w
	var acc: float = 0.0
	for i in n:
		var w: float = maxf(0.1, sprite_frames[i].duration_weight) if sprite_frames[i] != null else 1.0
		acc += w
		if target < acc or i == n - 1:
			return i
	return n - 1


func sample_sprite_frame(time_01: float) -> PFSpriteFrameMeta:
	var idx: int = sample_sprite_frame_index(time_01)
	if idx < 0 or idx >= sprite_frames.size():
		return null
	return sprite_frames[idx]


func add_keyframe(
	time_01: float,
	pose: PFPixelPose,
	ease_nm: String = "",
	hold_ratio: float = 0.0,
	part_curves: Dictionary = {},
	bezier_p1: Vector2 = Vector2(0.25, 0.1),
	bezier_p2: Vector2 = Vector2(0.25, 1.0),
	tension: float = 0.0
) -> void:
	keyframes.append({
		"time": clampf(time_01, 0.0, 1.0),
		"pose": pose,
		"ease": ease_nm,
		"hold": clampf(hold_ratio, 0.0, 0.95),
		"part_curves": part_curves,
		"bezier_p1": bezier_p1,
		"bezier_p2": bezier_p2,
		"tension": clampf(tension, -1.0, 1.0),
	})
	keyframes.sort_custom(_sort_by_time)


func add_event(time_01: float, event_name: String, category: String = "", relevant_socket: String = "", payload: Dictionary = {}) -> void:
	if event_name == "":
		return
	var explicit: bool = (category != "")
	var eff_cat: String = category if explicit else infer_event_category(event_name)
	var eff_sock: String = relevant_socket if relevant_socket != "" else infer_relevant_socket(event_name, eff_cat)
	events.append({
		"time": clampf(time_01, 0.0, 1.0),
		"name": event_name,
		"category": eff_cat,
		"explicit_category": explicit,
		"relevant_socket": eff_sock,
		"payload": payload.duplicate(true),
	})
	events.sort_custom(_sort_by_time)


func add_contact_window(is_near: bool, start_u: float, end_u: float) -> void:
	var win := Vector2(clampf(start_u, 0.0, 1.0), clampf(end_u, 0.0, 1.0))
	if is_near:
		contact_windows_near.append(win)
	else:
		contact_windows_far.append(win)


func _sort_by_time(a: Dictionary, b: Dictionary) -> bool:
	return float(a.get("time", 0.0)) < float(b.get("time", 0.0))


func quantize_time_01(time_01: float) -> float:
	var t: float = clampf(time_01, 0.0, 1.0)
	if animation_fps <= 0.5:
		return t
	var total_frames: float = maxf(1.0, roundf(duration * animation_fps))
	var f_idx: float = floor(t * total_frames)
	if loop:
		f_idx = fposmod(f_idx, total_frames)
	else:
		f_idx = minf(f_idx, total_frames)
	return clampf(f_idx / total_frames, 0.0, 1.0)


func sample_contact(continuous_t01: float, is_near: bool) -> float:
	var wins: Array[Vector2] = contact_windows_near if is_near else contact_windows_far
	if wins.is_empty():
		var p_tmp: PFPixelPose = sample(continuous_t01, false)
		return p_tmp.contact_near if is_near else p_tmp.contact_far
	var u: float = fposmod(continuous_t01, 1.0) if loop else clampf(continuous_t01, 0.0, 1.0)
	var best: float = 0.0
	const EDGE: float = 0.04
	for w in wins:
		# Полный цикл контакта [0.0, 1.0] (idle/crouch/stop/landing): постоянная 100% опора без провала на стыке!
		if w.x <= 0.001 and w.y >= 0.999:
			return 1.0
		var inside: bool = false
		if w.x <= w.y:
			inside = u >= w.x and u <= w.y
		else:
			inside = u >= w.x or u <= w.y
		if inside:
			var d_start: float = fposmod(u - w.x, 1.0) if w.x > w.y else (u - w.x)
			var d_end: float = fposmod(w.y - u, 1.0) if w.x > w.y else (w.y - u)
			var edge_w: float = clampf(minf(d_start, d_end) / EDGE, 0.58, 1.0)
			best = maxf(best, edge_w)
	return best


func get_max_contact_window_ratio() -> float:
	var best: float = 0.0
	for wins in [contact_windows_near, contact_windows_far]:
		for w in wins:
			var span: float = (w.y - w.x) if w.x <= w.y else (1.0 - w.x + w.y)
			best = maxf(best, span)
	return best


func is_full_stance_foot(is_near: bool) -> bool:
	var wins: Array[Vector2] = contact_windows_near if is_near else contact_windows_far
	for w in wins:
		if w.x <= 0.001 and w.y >= 0.999:
			return true
	return false


func is_static_stance_clip() -> bool:
	return is_full_stance_foot(true) or is_full_stance_foot(false)


static func infer_event_category(event_name: String) -> String:
	var ev: String = event_name.to_lower()
	if ev in ["strike_hit", "attack_hit", "hit_on", "hit", "interact_trigger", "dash_burst", "damage", "parry_window"]:
		return "gameplay"
	if ev in ["footstep", "step", "land_contact", "heavy_land", "foot_plant", "foot_release"]:
		return "contact"
	if ev in ["skid_dust", "dust", "spark", "flash"] or ev.begins_with("vfx_"):
		return "vfx"
	if ev.begins_with("sfx_") or ev.begins_with("audio_") or ev.begins_with("sound_"):
		return "audio"
	if ev.begins_with("state_") or ev.begins_with("transition_"):
		return "state"
	return "artistic"


## ГЕОМЕТРИЧЕСКИЙ АНАЛИЗАТОР ШАГА (Часть II.7):
## Проверяет согласованность stride_length_px и контактных окон с реальными пропорциями PFRigProfile!
func analyze_locomotion_geometry(profile: PFRigProfile) -> Dictionary:
	if profile == null:
		profile = PFRigProfile.builtin("bell_tuner")
	var leg_len: float = profile.thigh_len + profile.shin_len
	var safe_reach: float = leg_len * 0.96
	var stance_ratio: float = get_max_contact_window_ratio()
	var body_travel_in_stance: float = stride_length_px * stance_ratio

	var min_foot_x: float = 999.0
	var max_foot_x: float = -999.0
	var avg_dy: float = 0.0
	var stance_samples: int = 0
	var max_crouch: float = 0.0
	var p_buf := PFPixelPose.new()

	for s in 40:
		var u: float = float(s) / 40.0
		sample_into(u, p_buf, false)
		if p_buf.contact_near >= 0.5:
			var hip_y: float = profile.origin_px.y - profile.pelvis_height + p_buf.crouch + 0.5
			var ankle_y: float = profile.origin_px.y - profile.ankle_up - 0.6
			avg_dy += maxf(2.0, ankle_y - hip_y)
			max_crouch = maxf(max_crouch, p_buf.crouch)
			var r_th: float = deg_to_rad(p_buf.leg_near.x)
			var r_sh: float = deg_to_rad(p_buf.leg_near.x - p_buf.leg_near.y)
			var fx: float = -0.8 + sin(r_th) * profile.thigh_len + sin(r_sh) * profile.shin_len
			min_foot_x = minf(min_foot_x, fx)
			max_foot_x = maxf(max_foot_x, fx)
			stance_samples += 1

	var eff_dy: float = (avg_dy / float(stance_samples)) if stance_samples > 0 else maxf(2.0, profile.pelvis_height - profile.ankle_up - 1.1)
	var max_half_dx: float = sqrt(maxf(0.0, safe_reach * safe_reach - eff_dy * eff_dy))
	var max_reachable_span: float = max_half_dx * 2.0
	# С учётом разумной адаптации таза (+2.5 px при приседании на шаге)
	var dy_adapted: float = maxf(2.0, eff_dy - 2.5)
	var adapted_span: float = sqrt(maxf(0.0, safe_reach * safe_reach - dy_adapted * dy_adapted)) * 2.0
	var fk_foot_span: float = maxf(0.0, max_foot_x - min_foot_x) if stance_samples > 0 else 0.0
	var overflow_px: float = maxf(0.0, body_travel_in_stance - max_reachable_span)
	var recommended_stride: float = (max_reachable_span * 0.88 / maxf(0.15, stance_ratio)) if stance_ratio > 0.05 else stride_length_px
	var consistent: bool = (stride_length_px <= 0.1) or (body_travel_in_stance <= adapted_span)

	return {
		"clip": clip_name,
		"profile": profile.profile_id,
		"leg_length_px": leg_len,
		"stance_dy_px": eff_dy,
		"stance_ratio": stance_ratio,
		"stride_length_px": stride_length_px,
		"body_travel_in_stance_px": body_travel_in_stance,
		"fk_foot_span_px": fk_foot_span,
		"max_reachable_span_px": max_reachable_span,
		"reachable_span_px": max_reachable_span,
		"adapted_reachable_span_px": adapted_span,
		"reach_overflow_px": overflow_px,
		"recommended_stride_px": recommended_stride,
		"is_geometrically_consistent": consistent,
	}


## Zero-allocation выборка позы клипа в буфер `out` с поддержкой Cubic Hermite (C1), Bezier и per-part кривых!
func sample_into(time_01: float, out: PFPixelPose, apply_fps_quantize: bool = true) -> PFPixelPose:
	if out == null:
		out = PFPixelPose.new()
	if keyframes.is_empty():
		return out
	if keyframes.size() == 1:
		var sole: PFPixelPose = keyframes[0]["pose"] as PFPixelPose
		if sole != null:
			out.copy_from(sole)
		_apply_contact_windows_to_pose(clampf(time_01, 0.0, 1.0), out)
		return out

	var t_cont: float = fposmod(time_01, 1.0) if loop else clampf(time_01, 0.0, 1.0)
	var t: float = quantize_time_01(t_cont) if apply_fps_quantize else t_cont

	var k_count: int = keyframes.size()
	var idx0: int = 0
	var idx1: int = k_count - 1
	if t <= float(keyframes[0]["time"]):
		out.copy_from(keyframes[0]["pose"] as PFPixelPose)
		_apply_contact_windows_to_pose(t_cont, out)
		return out
	if t >= float(keyframes[k_count - 1]["time"]):
		out.copy_from(keyframes[k_count - 1]["pose"] as PFPixelPose)
		_apply_contact_windows_to_pose(t_cont, out)
		return out

	for i in range(k_count - 1):
		if t >= float(keyframes[i]["time"]) and t <= float(keyframes[i + 1]["time"]):
			idx0 = i
			idx1 = i + 1
			break

	var k0: Dictionary = keyframes[idx0]
	var k1: Dictionary = keyframes[idx1]
	var p0: PFPixelPose = k0["pose"] as PFPixelPose
	var p1: PFPixelPose = k1["pose"] as PFPixelPose
	var t0: float = float(k0["time"])
	var t1: float = float(k1["time"])
	if t1 <= t0 + 0.0001 or p1 == null:
		if p0 != null:
			out.copy_from(p0)
		_apply_contact_windows_to_pose(t_cont, out)
		return out

	var local_u: float = clampf((t - t0) / (t1 - t0), 0.0, 1.0)
	var hold_r: float = clampf(float(k0.get("hold", 0.0)), 0.0, 0.95)
	if hold_r > 0.001:
		if local_u <= hold_r:
			local_u = 0.0
		else:
			local_u = (local_u - hold_r) / maxf(0.01, 1.0 - hold_r)

	var curve: String = String(k0.get("ease", ""))
	if curve == "":
		curve = ease_curve

	if curve == "cubic_hermite" and k_count >= 3:
		# Точный время-масштабированный C¹ Cardinal/Catmull-Rom Hermite:
		# гарантирует совпадение левой и правой производной dp/dt в КАЖДОМ ключе (включая неравномерные интервалы и стык 0.0 <-> 1.0)!
		var prev_info: Dictionary = _neighbor_info(idx0, -1)
		var next_info: Dictionary = _neighbor_info(idx1, 1)
		var dt_seg: float = maxf(0.0001, t1 - t0)
		var dt_span0: float = maxf(0.0001, float(prev_info["dt"]) + dt_seg)
		var dt_span1: float = maxf(0.0001, dt_seg + float(next_info["dt"]))
		var tens: float = float(k0.get("tension", 0.0))
		var scale0: float = (1.0 - tens) * (dt_seg / dt_span0)
		var scale1: float = (1.0 - tens) * (dt_seg / dt_span1)
		_eval_pose_hermite_into(prev_info["pose"] as PFPixelPose, p0, p1, next_info["pose"] as PFPixelPose, local_u, scale0, scale1, out)
	else:
		var shaped: float = _eval_curve_key(local_u, curve, k0)
		PFPixelPose.blend_into(p0, p1, shaped, out, PFPixelPose.MASK_ALL)

	# Индивидуальные кривые для отдельных частей тела (например, плавный таз + резкая рука!)
	var pcurves: Dictionary = k0.get("part_curves", {}) as Dictionary
	if not pcurves.is_empty():
		if _scratch_part == null:
			_scratch_part = PFPixelPose.new()
		for part_key in pcurves.keys():
			var p_mask: int = _part_name_to_mask(String(part_key))
			if p_mask == 0:
				continue
			var pcurve_nm: String = String(pcurves[part_key])
			if pcurve_nm == "cubic_hermite" and k_count >= 3:
				var pi2: Dictionary = _neighbor_info(idx0, -1)
				var ni2: Dictionary = _neighbor_info(idx1, 1)
				var dt_s2: float = maxf(0.0001, t1 - t0)
				_eval_pose_hermite_into(
					pi2["pose"] as PFPixelPose, p0, p1, ni2["pose"] as PFPixelPose,
					local_u, dt_s2 / maxf(0.0001, float(pi2["dt"]) + dt_s2), dt_s2 / maxf(0.0001, dt_s2 + float(ni2["dt"])), _scratch_part
				)
			else:
				var p_u: float = _eval_curve_key(local_u, pcurve_nm, k0)
				PFPixelPose.blend_into(p0, p1, p_u, _scratch_part, p_mask)
			PFPixelPose.blend_into(out, _scratch_part, 1.0, out, p_mask)

	_apply_contact_windows_to_pose(t_cont, out)
	return out


func _neighbor_info(idx: int, step: int) -> Dictionary:
	var n: int = keyframes.size()
	var t_cur: float = float(keyframes[idx]["time"])
	if loop and n >= 3:
		var has_dup_end: bool = absf(float(keyframes[n - 1]["time"]) - 1.0) < 0.005 and absf(float(keyframes[0]["time"])) < 0.005
		var span: int = (n - 1) if has_dup_end else n
		var base_idx: int = idx % span
		var ni: int = posmod(base_idx + step, span)
		var t_nb: float = float(keyframes[ni]["time"])
		var dt_nb: float
		if step < 0:
			dt_nb = (t_cur - t_nb) if t_cur >= t_nb else (t_cur + (1.0 - t_nb))
			if absf(t_cur - 1.0) < 0.005 and base_idx == 0:
				dt_nb = 1.0 - t_nb
		else:
			dt_nb = (t_nb - t_cur) if t_nb >= t_cur else ((1.0 - t_cur) + t_nb)
			if absf(t_cur - 1.0) < 0.005 and base_idx == 0:
				dt_nb = t_nb
		return {"pose": keyframes[ni]["pose"] as PFPixelPose, "dt": maxf(0.0001, dt_nb)}
	var ci: int = clampi(idx + step, 0, n - 1)
	var t_c: float = float(keyframes[ci]["time"])
	var dt_c: float = absf(t_c - t_cur)
	if dt_c < 0.0001:
		# На границах незацикленного клипа используем шаг соседнего сегмента
		var alt: int = clampi(idx - step, 0, n - 1)
		dt_c = maxf(0.0001, absf(float(keyframes[alt]["time"]) - t_cur))
	return {"pose": keyframes[ci]["pose"] as PFPixelPose, "dt": dt_c}


func _neighbor_pose(idx: int, step: int) -> PFPixelPose:
	return _neighbor_info(idx, step)["pose"] as PFPixelPose


static func _hermite_f(pm1: float, p0: float, p1: float, p2: float, u: float, s0: float = 0.5, s1: float = 0.5) -> float:
	var m0: float = (p1 - pm1) * s0
	var m1: float = (p2 - p0) * s1
	var u2: float = u * u
	var u3: float = u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * m0 + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * m1


static func _hermite_v2(pm1: Vector2, p0: Vector2, p1: Vector2, p2: Vector2, u: float, s0: float = 0.5, s1: float = 0.5) -> Vector2:
	return Vector2(
		_hermite_f(pm1.x, p0.x, p1.x, p2.x, u, s0, s1),
		_hermite_f(pm1.y, p0.y, p1.y, p2.y, u, s0, s1)
	)


static func _eval_pose_hermite_into(pm1: PFPixelPose, p0: PFPixelPose, p1: PFPixelPose, p2: PFPixelPose, u: float, s0: float, s1: float, out: PFPixelPose) -> void:
	out.copy_from(p0)
	if u <= 0.0000001:
		return
	if u >= 0.9999999:
		out.copy_from(p1)
		return
	out.root_offset = _hermite_v2(pm1.root_offset, p0.root_offset, p1.root_offset, p2.root_offset, u, s0, s1)
	out.pelvis_shift = _hermite_v2(pm1.pelvis_shift, p0.pelvis_shift, p1.pelvis_shift, p2.pelvis_shift, u, s0, s1)
	out.bob = _hermite_f(pm1.bob, p0.bob, p1.bob, p2.bob, u, s0, s1)
	out.lean_deg = _hermite_f(pm1.lean_deg, p0.lean_deg, p1.lean_deg, p2.lean_deg, u, s0, s1)
	out.crouch = _hermite_f(pm1.crouch, p0.crouch, p1.crouch, p2.crouch, u, s0, s1)
	out.shoulder_shrug = _hermite_f(pm1.shoulder_shrug, p0.shoulder_shrug, p1.shoulder_shrug, p2.shoulder_shrug, u, s0, s1)
	out.head_deg = _hermite_f(pm1.head_deg, p0.head_deg, p1.head_deg, p2.head_deg, u, s0, s1)
	out.arm_near = _hermite_v2(pm1.arm_near, p0.arm_near, p1.arm_near, p2.arm_near, u, s0, s1)
	out.arm_far = _hermite_v2(pm1.arm_far, p0.arm_far, p1.arm_far, p2.arm_far, u, s0, s1)
	out.leg_near = Vector3(
		_hermite_f(pm1.leg_near.x, p0.leg_near.x, p1.leg_near.x, p2.leg_near.x, u, s0, s1),
		clampf(_hermite_f(pm1.leg_near.y, p0.leg_near.y, p1.leg_near.y, p2.leg_near.y, u, s0, s1), 0.0, 155.0),
		_hermite_f(pm1.leg_near.z, p0.leg_near.z, p1.leg_near.z, p2.leg_near.z, u, s0, s1)
	)
	out.leg_far = Vector3(
		_hermite_f(pm1.leg_far.x, p0.leg_far.x, p1.leg_far.x, p2.leg_far.x, u, s0, s1),
		clampf(_hermite_f(pm1.leg_far.y, p0.leg_far.y, p1.leg_far.y, p2.leg_far.y, u, s0, s1), 0.0, 155.0),
		_hermite_f(pm1.leg_far.z, p0.leg_far.z, p1.leg_far.z, p2.leg_far.z, u, s0, s1)
	)
	out.foot_ik_weight_near = clampf(lerpf(p0.foot_ik_weight_near, p1.foot_ik_weight_near, u), 0.0, 1.0)
	out.foot_ik_weight_far = clampf(lerpf(p0.foot_ik_weight_far, p1.foot_ik_weight_far, u), 0.0, 1.0)
	out.contact_near = clampf(lerpf(p0.contact_near, p1.contact_near, u), 0.0, 1.0)
	out.contact_far = clampf(lerpf(p0.contact_far, p1.contact_far, u), 0.0, 1.0)
	out.foot_pivot_near = clampf(lerpf(p0.foot_pivot_near, p1.foot_pivot_near, u), -1.0, 1.0)
	out.foot_pivot_far = clampf(lerpf(p0.foot_pivot_far, p1.foot_pivot_far, u), -1.0, 1.0)
	out.item_angle_deg = _hermite_f(pm1.item_angle_deg, p0.item_angle_deg, p1.item_angle_deg, p2.item_angle_deg, u, s0, s1)
	out.item_grip = lerpf(p0.item_grip, p1.item_grip, u)
	out.smear_alpha = clampf(lerpf(p0.smear_alpha, p1.smear_alpha, u), 0.0, 1.0)
	out.smear_arc_deg = lerpf(p0.smear_arc_deg, p1.smear_arc_deg, u)
	out.cloth_flare = _hermite_f(pm1.cloth_flare, p0.cloth_flare, p1.cloth_flare, p2.cloth_flare, u, s0, s1)
	out.cloth_sway = _hermite_f(pm1.cloth_sway, p0.cloth_sway, p1.cloth_sway, p2.cloth_sway, u, s0, s1)
	out.cloth_lift = _hermite_f(pm1.cloth_lift, p0.cloth_lift, p1.cloth_lift, p2.cloth_lift, u, s0, s1)
	out.secondary_weight = clampf(lerpf(p0.secondary_weight, p1.secondary_weight, u), 0.0, 1.0)
	out.hair_lag = _hermite_v2(pm1.hair_lag, p0.hair_lag, p1.hair_lag, p2.hair_lag, u, s0, s1)
	out.accent_glow = maxf(0.0, lerpf(p0.accent_glow, p1.accent_glow, u))
	out.blink = p1.blink if u >= 0.5 else p0.blink
	if u >= 0.5:
		out.item_hand = p1.item_hand
		out.item_front = p1.item_front


func _apply_contact_windows_to_pose(t_cont: float, out: PFPixelPose) -> void:
	if not contact_windows_near.is_empty():
		out.contact_near = sample_contact(t_cont, true)
	if not contact_windows_far.is_empty():
		out.contact_far = sample_contact(t_cont, false)


func sample(time_01: float, apply_fps_quantize: bool = true) -> PFPixelPose:
	var out := PFPixelPose.new()
	return sample_into(time_01, out, apply_fps_quantize)


static func _eval_bezier_1d(u: float, p1: Vector2, p2: Vector2) -> float:
	# Итеративное решение x(s) = u (4 шага Ньютона), затем вычисление y(s) для кривой Безье (0,0)-p1-p2-(1,1)
	var x: float = clampf(u, 0.0, 1.0)
	var s: float = x
	for _i in 4:
		var inv: float = 1.0 - s
		var bx: float = 3.0 * inv * inv * s * p1.x + 3.0 * inv * s * s * p2.x + s * s * s
		var dbx: float = 3.0 * inv * inv * p1.x + 6.0 * inv * s * (p2.x - p1.x) + 3.0 * s * s * (1.0 - p2.x)
		if absf(dbx) < 0.0001:
			break
		s = clampf(s - (bx - x) / dbx, 0.0, 1.0)
	var inv_s: float = 1.0 - s
	return 3.0 * inv_s * inv_s * s * p1.y + 3.0 * inv_s * s * s * p2.y + s * s * s


static func _eval_curve_key(u: float, curve_nm: String, kf: Dictionary) -> float:
	if curve_nm == "bezier":
		var p1: Vector2 = kf.get("bezier_p1", Vector2(0.25, 0.1)) as Vector2
		var p2: Vector2 = kf.get("bezier_p2", Vector2(0.25, 1.0)) as Vector2
		return _eval_bezier_1d(u, p1, p2)
	return _eval_curve_extended(u, curve_nm)


static func _eval_curve_extended(u: float, curve_nm: String) -> float:
	if curve_nm == "stepped":
		return 0.0 if u < 0.999 else 1.0
	if curve_nm == "cubic_hermite":
		return u
	if curve_nm == "bezier":
		return _eval_bezier_1d(u, Vector2(0.25, 0.1), Vector2(0.25, 1.0))
	if curve_nm == "snappy_overshoot":
		var t: float = clampf(u, 0.0, 1.0)
		if t < 0.68:
			var a: float = t / 0.68
			return (1.0 - pow(1.0 - a, 3.0)) * 1.08
		var b: float = (t - 0.68) / 0.32
		return lerpf(1.08, 1.0, b * b * (3.0 - 2.0 * b))
	return PFSpriteClip.eval_curve(u, curve_nm)


static func _part_name_to_mask(nm: String) -> int:
	match nm:
		"lower", "legs":
			return PFPixelPose.MASK_LOWER
		"upper", "torso":
			return PFPixelPose.MASK_UPPER
		"head":
			return PFPixelPose.MASK_HEAD
		"arms":
			return PFPixelPose.MASK_ARMS
		"item", "weapon":
			return PFPixelPose.MASK_ITEM
		"cloth":
			return PFPixelPose.MASK_CLOTH
	return 0


static func infer_relevant_socket(event_name: String, category: String = "") -> String:
	var ev: String = event_name.to_lower()
	if ev in ["strike_hit", "attack_hit", "hit_on", "hit", "damage", "parry_window", "spark", "flash"]:
		return "item_tip"
	if ev in ["footstep", "step", "land_contact", "heavy_land", "skid_dust", "foot_plant", "foot_release"]:
		return "active_contact_n"
	if ev in ["interact_trigger"]:
		return "hand_n"
	if ev in ["dash_burst"]:
		return "pelvis"
	if category == "contact":
		return "active_contact_n"
	if category == "gameplay":
		return "item_tip"
	return ""


func collect_event_entries(prev_t01: float, curr_t01: float, wrapped: bool, include_start: bool = false) -> Array[Dictionary]:
	var fired: Array[Dictionary] = []
	for ei in events.size():
		var ev: Dictionary = events[ei]
		var et: float = float(ev.get("time", 0.0))
		var nm: String = String(ev.get("name", ""))
		if nm == "":
			continue
		var hit: bool = false
		if not wrapped:
			if include_start:
				hit = (et >= prev_t01 - 0.000001 and et <= curr_t01 + 0.000001)
			else:
				hit = (et > prev_t01 + 0.000001 and et <= curr_t01 + 0.000001)
		else:
			if include_start:
				hit = (et >= prev_t01 - 0.000001 or et <= curr_t01 + 0.000001)
			else:
				hit = (et > prev_t01 + 0.000001 or et <= curr_t01 + 0.000001)
		if hit:
			var cat: String = String(ev.get("category", ""))
			if cat == "" or cat == "gameplay":
				var inferred: String = infer_event_category(nm)
				if cat == "":
					cat = inferred
				elif not bool(ev.get("explicit_category", false)) and inferred != "artistic":
					cat = inferred
			var sock: String = String(ev.get("relevant_socket", ""))
			if sock == "":
				sock = infer_relevant_socket(nm, cat)
			fired.append({
				"name": nm,
				"category": cat,
				"time": et,
				"event_idx": ei,
				"relevant_socket": sock,
				"payload": (ev.get("payload", {}) as Dictionary).duplicate(true),
			})
	return fired


func collect_events(prev_t01: float, curr_t01: float, wrapped: bool) -> Array[String]:
	var fired: Array[String] = []
	for entry in collect_event_entries(prev_t01, curr_t01, wrapped):
		fired.append(String(entry["name"]))
	return fired
