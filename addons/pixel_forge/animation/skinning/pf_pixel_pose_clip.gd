@tool
class_name PFPixelPoseClip
extends Resource
## Клип скелетной пиксельной анимации (Hybrid Pixel Animation System):
## - Художественные ключевые позы с индивидуальной длительностью удержания (hold) и кривыми по частям тела;
## - Управляемый пиксельный тайминг (animation_fps: 0=гладкий, 8/12/16/20/24/30/60 FPS);
## - Явные контактные окна стоп (contact_windows_near / contact_windows_far) для Contact IK & Foot Locking;
## - Метаданные локомоции (reference_speed_px, stride_length_px) для синхронизации фазы без скольжения;
## - Поддержка аддитивных клипов (is_additive + reference_pose) и точных интервальных событий.

@export var clip_name: String = "idle"
@export_range(0.05, 8.0, 0.02) var duration: float = 0.6
@export var loop: bool = true
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var ease_curve: String = "ease_in_out"

@export_group("Pixel Artistic Timing")
## 0 = непрерывная интерполяция; 8/12/16/20/24/30/60 = художественная дискретизация поз (IK при этом остаётся 60 Гц!)
@export_range(0.0, 60.0, 1.0) var animation_fps: float = 0.0

@export_group("Locomotion Sync")
## Эталонная скорость (px/s), под которую поставлен клип (0 = фиксированная длительность duration)
@export_range(0.0, 320.0, 2.0) var reference_speed_px: float = 0.0
## Полная длина двухшагового цикла в пикселях (фаза шага продвигается на delta_dist / stride_length_px)
@export_range(0.0, 200.0, 1.0) var stride_length_px: float = 0.0

@export_group("Additive Settings")
@export var is_additive: bool = false
@export var reference_pose: PFPixelPose = null

@export_group("Per-Foot Contact Windows (u_start, u_end in 0..1)")
## Явные интервалы опорной фазы для ближней и дальней ног (если пусто — читается contact_near/far из позы)
@export var contact_windows_near: Array[Vector2] = []
@export var contact_windows_far: Array[Vector2] = []

## Массив ключей: { "time": float (0..1), "pose": PFPixelPose, "ease": String, "hold": float (0..0.95), "part_curves": Dictionary }
@export var keyframes: Array[Dictionary] = []

## Массив событий: { "time": float (0..1), "name": String }
@export var events: Array[Dictionary] = []

# Предаллоцированный буфер для минимизации GC при интерполяции по частям тела
var _scratch_part: PFPixelPose = null


func add_keyframe(
	time_01: float,
	pose: PFPixelPose,
	ease_nm: String = "",
	hold_ratio: float = 0.0,
	part_curves: Dictionary = {}
) -> void:
	keyframes.append({
		"time": clampf(time_01, 0.0, 1.0),
		"pose": pose,
		"ease": ease_nm,
		"hold": clampf(hold_ratio, 0.0, 0.95),
		"part_curves": part_curves,
	})
	keyframes.sort_custom(_sort_by_time)


func add_event(time_01: float, event_name: String) -> void:
	if event_name == "":
		return
	events.append({
		"time": clampf(time_01, 0.0, 1.0),
		"name": event_name,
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


## Квантует нормализованное время t_01 согласно художественному animation_fps клипа.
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


## Выборка контактного состояния стопы (0..1) строго в непрерывном времени (не зависит от animation_fps!).
func sample_contact(continuous_t01: float, is_near: bool) -> float:
	var wins: Array[Vector2] = contact_windows_near if is_near else contact_windows_far
	if wins.is_empty():
		var p_tmp: PFPixelPose = sample(continuous_t01, false)
		return p_tmp.contact_near if is_near else p_tmp.contact_far
	var u: float = fposmod(continuous_t01, 1.0) if loop else clampf(continuous_t01, 0.0, 1.0)
	var best: float = 0.0
	const EDGE: float = 0.045
	for w in wins:
		var inside: bool = false
		if w.x <= w.y:
			inside = u >= w.x and u <= w.y
		else:
			# Окно контакта переходит через 1.0 -> 0.0 (цикл!)
			inside = u >= w.x or u <= w.y
		if inside:
			# Плавный короткий вход/выход по кромке окна для предотвращения рывка
			var d_start: float = fposmod(u - w.x, 1.0) if w.x > w.y else (u - w.x)
			var d_end: float = fposmod(w.y - u, 1.0) if w.x > w.y else (w.y - u)
			var edge_w: float = clampf(minf(d_start, d_end) / EDGE, 0.25, 1.0)
			best = maxf(best, edge_w)
	return best


## Zero-allocation выборка позы клипа в буфер `out`.
func sample_into(time_01: float, out: PFPixelPose, apply_fps_quantize: bool = true) -> PFPixelPose:
	if out == null:
		out = PFPixelPose.new()
	if keyframes.is_empty():
		return out
	if keyframes.size() == 1:
		var sole: PFPixelPose = keyframes[0]["pose"] as PFPixelPose
		if sole != null:
			out.copy_from(sole)
		return out

	var t_cont: float = clampf(time_01, 0.0, 1.0)
	var t: float = quantize_time_01(t_cont) if apply_fps_quantize else t_cont

	var k0: Dictionary = keyframes[0]
	var k1: Dictionary = keyframes[keyframes.size() - 1]
	if t <= float(k0["time"]):
		out.copy_from(k0["pose"] as PFPixelPose)
		_apply_contact_windows_to_pose(t_cont, out)
		return out
	if t >= float(k1["time"]):
		out.copy_from(k1["pose"] as PFPixelPose)
		_apply_contact_windows_to_pose(t_cont, out)
		return out

	for i in range(keyframes.size() - 1):
		var a: Dictionary = keyframes[i]
		var b: Dictionary = keyframes[i + 1]
		if t >= float(a["time"]) and t <= float(b["time"]):
			k0 = a
			k1 = b
			break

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
	# Frame Hold: удерживает художественный ключевой кадр до доли hold, затем переходит в следующий
	var hold_r: float = clampf(float(k0.get("hold", 0.0)), 0.0, 0.95)
	if hold_r > 0.001:
		if local_u <= hold_r:
			local_u = 0.0
		else:
			local_u = (local_u - hold_r) / maxf(0.01, 1.0 - hold_r)

	var curve: String = String(k0.get("ease", ""))
	if curve == "":
		curve = ease_curve
	var shaped: float = _eval_curve_extended(local_u, curve)
	PFPixelPose.blend_into(p0, p1, shaped, out, PFPixelPose.MASK_ALL)

	# Индивидуальные кривые для отдельных частей тела (например, резкие руки + плавный плащ!)
	var pcurves: Dictionary = k0.get("part_curves", {}) as Dictionary
	if not pcurves.is_empty():
		if _scratch_part == null:
			_scratch_part = PFPixelPose.new()
		for part_key in pcurves.keys():
			var p_mask: int = _part_name_to_mask(String(part_key))
			if p_mask == 0:
				continue
			var p_u: float = _eval_curve_extended(local_u, String(pcurves[part_key]))
			PFPixelPose.blend_into(p0, p1, p_u, _scratch_part, p_mask)
			PFPixelPose.blend_into(out, _scratch_part, 1.0, out, p_mask)

	_apply_contact_windows_to_pose(t_cont, out)
	return out


func _apply_contact_windows_to_pose(t_cont: float, out: PFPixelPose) -> void:
	if not contact_windows_near.is_empty():
		out.contact_near = sample_contact(t_cont, true)
	if not contact_windows_far.is_empty():
		out.contact_far = sample_contact(t_cont, false)


func sample(time_01: float, apply_fps_quantize: bool = true) -> PFPixelPose:
	var out := PFPixelPose.new()
	return sample_into(time_01, out, apply_fps_quantize)


static func _eval_curve_extended(u: float, curve_nm: String) -> float:
	if curve_nm == "stepped":
		return 0.0 if u < 0.999 else 1.0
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


func collect_events(prev_t01: float, curr_t01: float, wrapped: bool) -> Array[String]:
	var fired: Array[String] = []
	for ev in events:
		var et: float = float(ev.get("time", 0.0))
		var nm: String = String(ev.get("name", ""))
		if nm == "":
			continue
		if not wrapped:
			if et > prev_t01 and et <= curr_t01:
				fired.append(nm)
		else:
			if et > prev_t01 or et <= curr_t01:
				fired.append(nm)
	return fired
