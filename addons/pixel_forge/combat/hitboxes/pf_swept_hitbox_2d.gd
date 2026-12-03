@tool
class_name PFSweptHitbox2D
extends RefCounted
## Продвинутая система Swept Hitboxes с консервативным Broad Phase, честной семантикой интервалов,
## разделением источников погрешности и поддержкой относительного движения целей (Pixel Forge v5.1.1, §§3-12).
##
## Ключевые гарантии:
## - Консервативный Broad Phase аналитически включает промежуточные экстремумы вращающейся дуги
##   (перемещение основания + вращение + изменение длины + радиус капсулы + доп. запас);
## - Строгое разделение requested_intervals, actual_intervals, sample_count (= actual_intervals + 1 при движении),
##   max_sample_spacing_px, sampling_budget и guaranteed_coverage;
## - Предел бюджета НЕ скрывается искусственным раздуванием радиуса: честно выставляется
##   `accuracy = "swept_budget_limited"` и `guaranteed_coverage = false`;
## - Диагностика разделяет Trajectory Reconstruction Error, Sampling Error, Shape Approximation Error,
##   Target Motion Error и Contact Position Error;
## - Поддерживает дополнительные промежуточные позы (Event-time / Authored / Procedural samples) и
##   математическую проверку относительного движения Weapon(t) vs Hurtbox(t) для Circle/Capsule/Rectangle/Segment.

const PI_VAL := PI


## Вычисляет точный диапазон [cos_min, cos_max, sin_min, sin_max] на замкнутой угловой дуге [ang0, ang0 + d_ang].
static func _compute_arc_trig_bounds(ang0: float, d_ang: float) -> Dictionary:
	var a_end: float = ang0 + d_ang
	var c0: float = cos(ang0)
	var c1: float = cos(a_end)
	var s0: float = sin(ang0)
	var s1: float = sin(a_end)
	var cos_min: float = minf(c0, c1)
	var cos_max: float = maxf(c0, c1)
	var sin_min: float = minf(s0, s1)
	var sin_max: float = maxf(s0, s1)

	if absf(d_ang) >= TAU - 0.0001:
		return {"cos_min": -1.0, "cos_max": 1.0, "sin_min": -1.0, "sin_max": 1.0}

	var lo: float = minf(ang0, a_end)
	var hi: float = maxf(ang0, a_end)
	var half_pi: float = PI * 0.5
	var k_start: int = int(ceilf(lo / half_pi))
	var k_end: int = int(floorf(hi / half_pi))
	for k in range(k_start, k_end + 1):
		var ang_k: float = float(k) * half_pi
		var ck: float = cos(ang_k)
		var sk: float = sin(ang_k)
		cos_min = minf(cos_min, ck)
		cos_max = maxf(cos_max, ck)
		sin_min = minf(sin_min, sk)
		sin_max = maxf(sin_max, sk)
	return {
		"cos_min": clampf(cos_min, -1.0, 1.0),
		"cos_max": clampf(cos_max, -1.0, 1.0),
		"sin_min": clampf(sin_min, -1.0, 1.0),
		"sin_max": clampf(sin_max, -1.0, 1.0),
	}


## Вычисляет математически консервативный AABB для одного под-интервала вращающегося и перемещающегося сегмента.
static func _compute_subarc_aabb(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2) -> Rect2:
	var min_x: float = minf(minf(a0.x, b0.x), minf(a1.x, b1.x))
	var min_y: float = minf(minf(a0.y, b0.y), minf(a1.y, b1.y))
	var max_x: float = maxf(maxf(a0.x, b0.x), maxf(a1.x, b1.x))
	var max_y: float = maxf(maxf(a0.y, b0.y), maxf(a1.y, b1.y))

	var v0: Vector2 = b0 - a0
	var v1: Vector2 = b1 - a1
	var len0: float = v0.length()
	var len1: float = v1.length()
	if len0 > 0.0001 and len1 > 0.0001:
		var ang0: float = v0.angle()
		var d_ang: float = v0.angle_to(v1)
		if absf(d_ang) > 0.0005:
			var trig: Dictionary = _compute_arc_trig_bounds(ang0, d_ang)
			var cmin: float = float(trig["cos_min"])
			var cmax: float = float(trig["cos_max"])
			var smin: float = float(trig["sin_min"])
			var smax: float = float(trig["sin_max"])
			var min_len: float = minf(len0, len1)
			var max_len: float = maxf(len0, len1)
			var root_min_x: float = minf(a0.x, a1.x)
			var root_max_x: float = maxf(a0.x, a1.x)
			var root_min_y: float = minf(a0.y, a1.y)
			var root_max_y: float = maxf(a0.y, a1.y)

			var tip_min_x: float = root_min_x + (max_len * cmin if cmin <= 0.0 else min_len * cmin)
			var tip_max_x: float = root_max_x + (max_len * cmax if cmax >= 0.0 else min_len * cmax)
			var tip_min_y: float = root_min_y + (max_len * smin if smin <= 0.0 else min_len * smin)
			var tip_max_y: float = root_max_y + (max_len * smax if smax >= 0.0 else min_len * smax)

			min_x = minf(min_x, tip_min_x)
			max_x = maxf(max_x, tip_max_x)
			min_y = minf(min_y, tip_min_y)
			max_y = maxf(max_y, tip_max_y)

	return Rect2(Vector2(min_x, min_y), Vector2(maxf(0.0, max_x - min_x), maxf(0.0, max_y - min_y)))


## Аналитический консервативный Broad-Phase AABB для вращающегося, перемещающегося и меняющего длину сегмента (§3).
## Гарантированно содержит ВСЕ промежуточные положения дуги [a0->b0] => [a1->b1] с радиусом капсулы!
## Разбиение на 2 поддуги делает границу плотной даже при одновременном быстром переносе основания и вращении.
static func compute_broad_phase_aabb(
	a0: Vector2,
	b0: Vector2,
	a1: Vector2,
	b1: Vector2,
	radius_px: float,
	extra_margin_px: float = 0.0
) -> Rect2:
	var mid: Dictionary = interpolate_weapon_segment(a0, b0, a1, b1, 0.5)
	var am: Vector2 = mid["start"] as Vector2
	var bm: Vector2 = mid["end"] as Vector2
	var r0: Rect2 = _compute_subarc_aabb(a0, b0, am, bm)
	var r1: Rect2 = _compute_subarc_aabb(am, bm, a1, b1)
	var merged: Rect2 = r0.merge(r1)
	var pad: float = maxf(0.0, radius_px) + maxf(0.0, extra_margin_px)
	var pos := merged.position - Vector2(pad, pad)
	var sz := Vector2(maxf(1.0, merged.size.x + pad * 2.0), maxf(1.0, merged.size.y + pad * 2.0))
	return Rect2(pos, sz)


## Консервативный Broad-Phase AABB для произвольной кусочной траектории (несколько промежуточных поз, §7).
static func compute_piecewise_broad_phase_aabb(poses: Array[Dictionary], radius_px: float, extra_margin_px: float = 0.0) -> Rect2:
	if poses.is_empty():
		return Rect2(Vector2.ZERO, Vector2(1.0, 1.0))
	if poses.size() == 1:
		var p: Dictionary = poses[0]
		var s: Vector2 = p["start"] as Vector2
		var e: Vector2 = p["end"] as Vector2
		return compute_broad_phase_aabb(s, e, s, e, radius_px, extra_margin_px)
	var acc: Rect2 = compute_broad_phase_aabb(
		poses[0]["start"] as Vector2, poses[0]["end"] as Vector2,
		poses[1]["start"] as Vector2, poses[1]["end"] as Vector2,
		radius_px, extra_margin_px
	)
	for i in range(1, poses.size() - 1):
		var sub: Rect2 = compute_broad_phase_aabb(
			poses[i]["start"] as Vector2, poses[i]["end"] as Vector2,
			poses[i + 1]["start"] as Vector2, poses[i + 1]["end"] as Vector2,
			radius_px, extra_margin_px
		)
		acc = acc.merge(sub)
	return acc


## Вычисляет адаптивный план семплирования с честной семантикой интервалов и разделением ошибок (§§4-7).
##
## ВАЖНО (§4):
## - `actual_intervals` = число проверяемых интервалов (N);
## - `sample_count` = N + 1 при N >= 1 (включает начало t=0 и конец t=1!), либо 1 при N == 0 (одиночная поза);
## - `guaranteed_coverage = true` выставляется ТОЛЬКО когда `actual_intervals >= requested_intervals` и нет
##   неизвестной нелинейной траектории / разрыва движения;
## - При превышении `sampling_budget` выставляется `accuracy = "swept_budget_limited"`, `guaranteed_coverage = false`,
##   радиус НЕ раздувается скрытно для маскировки нехватки сэмплов (§5)!
static func compute_adaptive_sweep_plan(
	a0: Vector2,
	b0: Vector2,
	a1: Vector2,
	b1: Vector2,
	radius_px: float,
	max_error_px: float,
	max_substeps: int,
	teleport_guard_px: float,
	target_rel_speed_px: float = 0.0,
	has_relative_target_motion: bool = false,
	explicit_discontinuity: bool = false
) -> Dictionary:
	var r: float = maxf(1.0, radius_px)
	var err_tol: float = maxf(0.25, max_error_px)
	var budget_intervals: int = maxi(1, max_substeps)

	var d_start: float = a0.distance_to(a1)
	var d_end: float = b0.distance_to(b1)
	var weapon_linear_disp: float = maxf(d_start, d_end)
	var rel_target_disp: float = maxf(0.0, target_rel_speed_px)
	var combined_disp: float = weapon_linear_disp + rel_target_disp

	# 1. Разрыв движения / явная телепортация (§11): проверяем ТОЛЬКО конечную позу (не называем это swept-покрытием!)
	if explicit_discontinuity or weapon_linear_disp > teleport_guard_px:
		return {
			"requested_intervals": 0,
			"actual_intervals": 0,
			"sample_count": 1,
			"sampling_budget": budget_intervals,
			"steps": 1,
			"desired_steps": 1,
			"effective_radius": r,
			"max_sample_spacing_px": weapon_linear_disp,
			"estimated_error_px": 0.0,
			"guaranteed_error_bound_px": -1.0,
			"sampling_error_within_tolerance": false,
			"guaranteed_coverage": false,
			"is_swept_coverage": false,
			"accuracy": "teleport_guard_current_only",
			"teleport_guarded": true,
			"capped": false,
			"linear_disp": weapon_linear_disp,
			"angular_disp_rad": 0.0,
			"arc_length_px": 0.0,
			"length_delta_px": 0.0,
			"target_rel_disp_px": rel_target_disp,
			"errors": {
				"trajectory_reconstruction_error_px": weapon_linear_disp,
				"sampling_error_px": 0.0,
				"shape_approximation_error_px": 0.0,
				"target_motion_error_px": 0.0 if has_relative_target_motion else rel_target_disp * 0.5,
				"contact_position_error_px": 0.0,
			},
		}

	var v0: Vector2 = b0 - a0
	var v1: Vector2 = b1 - a1
	var len0: float = v0.length()
	var len1: float = v1.length()
	var max_len: float = maxf(len0, len1)
	var d_len: float = absf(len1 - len0)
	var d_theta: float = absf(v0.angle_to(v1)) if (len0 > 0.001 and len1 > 0.001) else 0.0
	var arc_len: float = max_len * d_theta

	# 2. Полностью статичная поза (нет движения ни оружия, ни цели) -> 1 точный дискретный сэмпл (0-ошибочная статика)
	if combined_disp <= 0.001 and d_theta <= 0.001 and d_len <= 0.001:
		return {
			"requested_intervals": 0,
			"actual_intervals": 0,
			"sample_count": 1,
			"sampling_budget": budget_intervals,
			"steps": 1,
			"desired_steps": 1,
			"effective_radius": r,
			"max_sample_spacing_px": 0.0,
			"estimated_error_px": 0.0,
			"guaranteed_error_bound_px": 0.0,
			"sampling_error_within_tolerance": true,
			"guaranteed_coverage": true,
			"is_swept_coverage": false,
			"accuracy": "exact_discrete",
			"teleport_guarded": false,
			"capped": false,
			"linear_disp": 0.0,
			"angular_disp_rad": 0.0,
			"arc_length_px": 0.0,
			"length_delta_px": 0.0,
			"target_rel_disp_px": 0.0,
			"errors": {
				"trajectory_reconstruction_error_px": 0.0,
				"sampling_error_px": 0.0,
				"shape_approximation_error_px": 0.0,
				"target_motion_error_px": 0.0,
				"contact_position_error_px": 0.0,
			},
		}

	# 3. Максимально допустимый шаг между соседними капсулами радиуса r для погрешности <= err_tol:
	#    Две окружности радиуса r на расстоянии d имеют впадину (pinch) = r - sqrt(r^2 - (d/2)^2).
	#    Чтобы pinch <= err_tol, требуется d <= 2 * sqrt(2*r*err_tol - err_tol^2) (при err_tol < r).
	var max_capsule_spacing: float = 2.0 * r
	if err_tol < r:
		max_capsule_spacing = 2.0 * sqrt(maxf(0.01, 2.0 * r * err_tol - err_tol * err_tol))
	var step_limit: float = maxf(0.5, minf(max_capsule_spacing, maxf(err_tol * 2.0, r * 0.9)))

	var req_linear: int = int(ceilf(combined_disp / step_limit)) if combined_disp > 0.001 else 0
	var req_angular: int = 0
	if d_theta > 0.005 and max_len > 0.5:
		var req_arc: int = int(ceilf(arc_len / step_limit))
		# Ограничение сагитты хорды s = L * (1 - cos(dTheta / (2*N))) <= err_tol
		var cos_lim: float = clampf(1.0 - (err_tol / max_len), -1.0, 1.0)
		var max_step_ang: float = maxf(0.04, 2.0 * acos(cos_lim))
		var req_sagitta: int = int(ceilf(d_theta / max_step_ang))
		req_angular = maxi(req_arc, req_sagitta)
	var req_len: int = int(ceilf(d_len / step_limit)) if d_len > err_tol else 0

	var requested_intervals: int = maxi(1, maxi(req_linear, maxi(req_angular, req_len)))
	var actual_intervals: int = mini(requested_intervals, budget_intervals)
	var sample_count: int = actual_intervals + 1
	var budget_limited: bool = requested_intervals > budget_intervals

	# 4. Фактические метрики ошибок для ВЫПОЛНЕННОГО числа интервалов actual_intervals (§4, §6)!
	var step_angle: float = d_theta / float(actual_intervals)
	var sagitta_err: float = max_len * (1.0 - cos(step_angle * 0.5))
	var spacing_linear: float = combined_disp / float(actual_intervals)
	var spacing_arc: float = arc_len / float(actual_intervals)
	var spacing_len: float = d_len / float(actual_intervals)
	var max_spacing: float = maxf(spacing_linear, maxf(spacing_arc, spacing_len))

	# Оценка провала между соседними капсулами при max_spacing:
	var pinch_err: float = 0.0
	if max_spacing > r * 2.0:
		# Есть реальный геометрический разрыв (туннелирование между сэмплами)
		pinch_err = (max_spacing - r * 2.0) * 0.5 + r
	elif max_spacing > 0.001:
		var half_sp: float = max_spacing * 0.5
		pinch_err = maxf(0.0, r - sqrt(maxf(0.0, r * r - half_sp * half_sp)))
	var sampling_err: float = maxf(sagitta_err, pinch_err)

	# Ошибка восстановления траектории при неоднозначном большом повороте (>= ~162°, §7)
	var nonlinear_ambiguous: bool = d_theta >= (PI * 0.90)
	var traj_err: float = (max_len * 0.25) if nonlinear_ambiguous else 0.0
	var target_motion_err: float = 0.0 if has_relative_target_motion else (rel_target_disp * 0.5)
	var contact_pos_err: float = max_spacing * 0.5
	var est_err: float = maxf(sampling_err, traj_err)

	# 5. Честный контракт точности (§3.4, §5):
	#    Строго разделяем:
	#    - `sampling_error_within_tolerance`: укладывается ли дискретная аппроксимация в err_tol (без превышения бюджета и нелинейной неоднозначности);
	#    - `estimated_error_px`: расчётная погрешность;
	#    - `guaranteed_error_bound_px`: доказанная верхняя граница ошибки дискретизации (или -1.0 при неоднозначности/лимите бюджета);
	#    - `guaranteed_coverage`: false для дискретной многосэмпловой аппроксимации (НЕ называем её гарантированным аналитическим CCD!).
	var accuracy_label: String = "swept_adaptive"
	var within_tol: bool = (not budget_limited) and (not nonlinear_ambiguous) and (sampling_err <= err_tol + 0.05) and (target_motion_err <= 0.001)
	if budget_limited:
		accuracy_label = "swept_budget_limited"
		within_tol = false
	elif nonlinear_ambiguous:
		accuracy_label = "swept_nonlinear_approx"
		within_tol = false
	var guaranteed_ccd: bool = false

	return {
		"requested_intervals": requested_intervals,
		"actual_intervals": actual_intervals,
		"sample_count": sample_count,
		"sampling_budget": budget_intervals,
		"steps": sample_count, # legacy alias = фактическое число сэмплов
		"desired_steps": requested_intervals + 1,
		"effective_radius": r, # честный радиус без искусственного раздувания (§5)
		"max_sample_spacing_px": max_spacing,
		"estimated_error_px": est_err,
		"guaranteed_error_bound_px": sampling_err if within_tol else -1.0,
		"sampling_error_within_tolerance": within_tol,
		"guaranteed_coverage": guaranteed_ccd,
		"is_swept_coverage": true,
		"accuracy": accuracy_label,
		"teleport_guarded": false,
		"capped": budget_limited,
		"linear_disp": weapon_linear_disp,
		"angular_disp_rad": d_theta,
		"arc_length_px": arc_len,
		"length_delta_px": d_len,
		"target_rel_disp_px": rel_target_disp,
		"errors": {
			"trajectory_reconstruction_error_px": traj_err,
			"sampling_error_px": sampling_err,
			"shape_approximation_error_px": 0.0,
			"target_motion_error_px": target_motion_err,
			"contact_position_error_px": contact_pos_err,
		},
	}


## Обрезает кусочную траекторию `poses` на подинтервал [sub_t0, sub_t1], сохраняя ВСЕ внутренние ключевые позы (§3.2).
static func _clip_piecewise_poses(poses: Array[Dictionary], sub_t0: float, sub_t1: float) -> Array[Dictionary]:
	if poses.is_empty():
		return []
	var lo: float = clampf(sub_t0, 0.0, 1.0)
	var hi: float = clampf(sub_t1, lo, 1.0)
	var out: Array[Dictionary] = []
	var s_lo: Dictionary = sample_piecewise_poses(poses, lo)
	out.append({"t": lo, "start": s_lo["start"], "end": s_lo["end"]})
	for p in poses:
		var pt: float = float(p.get("t", 0.0))
		if pt > lo + 0.0001 and pt < hi - 0.0001:
			out.append({"t": pt, "start": p["start"], "end": p["end"]})
	if hi > lo + 0.00001:
		var s_hi: Dictionary = sample_piecewise_poses(poses, hi)
		out.append({"t": hi, "start": s_hi["start"], "end": s_hi["end"]})
	return out


## Планирует сэмплирование для кусочной траектории по КАЖДОМУ сегменту (poses[k] -> poses[k+1]),
## корректно обрабатывая возвратные траектории вида 0° -> 90° -> 0°, где старт == финишу (§3.2)!
static func compute_piecewise_sweep_plan(
	clipped_poses: Array[Dictionary],
	radius_px: float,
	max_error_px: float,
	max_substeps: int,
	teleport_guard_px: float,
	target_rel_speed_px: float = 0.0,
	has_relative_target_motion: bool = false,
	explicit_discontinuity: bool = false
) -> Dictionary:
	if clipped_poses.size() < 2:
		var p0: Vector2 = clipped_poses[0]["start"] as Vector2 if not clipped_poses.is_empty() else Vector2.ZERO
		var p1: Vector2 = clipped_poses[0]["end"] as Vector2 if not clipped_poses.is_empty() else Vector2.ZERO
		var base_p: Dictionary = compute_adaptive_sweep_plan(
			p0, p1, p0, p1, radius_px, max_error_px, max_substeps, teleport_guard_px,
			target_rel_speed_px, has_relative_target_motion, explicit_discontinuity
		)
		base_p["sample_times"] = [float(clipped_poses[0].get("t", 1.0))] if not clipped_poses.is_empty() else [1.0]
		return base_p

	var budget_intervals: int = maxi(1, max_substeps)
	var seg_plans: Array[Dictionary] = []
	var total_req_intervals: int = 0
	var total_lin: float = 0.0
	var total_ang: float = 0.0
	var total_arc: float = 0.0
	var max_dlen: float = 0.0
	var any_teleport: bool = explicit_discontinuity
	var any_nonlinear: bool = false
	var t_span_total: float = maxf(0.00001, float(clipped_poses[clipped_poses.size() - 1]["t"]) - float(clipped_poses[0]["t"]))

	for k in range(clipped_poses.size() - 1):
		var pa: Dictionary = clipped_poses[k]
		var pb: Dictionary = clipped_poses[k + 1]
		var seg_dt_frac: float = maxf(0.0, float(pb["t"]) - float(pa["t"])) / t_span_total
		var sp: Dictionary = compute_adaptive_sweep_plan(
			pa["start"] as Vector2, pa["end"] as Vector2,
			pb["start"] as Vector2, pb["end"] as Vector2,
			radius_px, max_error_px, maxi(1, max_substeps), teleport_guard_px,
			target_rel_speed_px * seg_dt_frac, has_relative_target_motion, explicit_discontinuity
		)
		seg_plans.append(sp)
		if bool(sp["teleport_guarded"]):
			any_teleport = true
		if String(sp["accuracy"]) == "swept_nonlinear_approx":
			any_nonlinear = true
		total_req_intervals += maxi(1, int(sp["requested_intervals"]))
		total_lin += float(sp["linear_disp"])
		total_ang += float(sp["angular_disp_rad"])
		total_arc += float(sp["arc_length_px"])
		max_dlen = maxf(max_dlen, float(sp["length_delta_px"]))

	if any_teleport:
		var last_p: Dictionary = clipped_poses[clipped_poses.size() - 1]
		var tp: Dictionary = compute_adaptive_sweep_plan(
			clipped_poses[0]["start"] as Vector2, clipped_poses[0]["end"] as Vector2,
			last_p["start"] as Vector2, last_p["end"] as Vector2,
			radius_px, max_error_px, max_substeps, teleport_guard_px,
			target_rel_speed_px, has_relative_target_motion, true
		)
		tp["sample_times"] = [float(last_p["t"])]
		return tp

	# Распределяем бюджет по участкам, гарантируя, что КАЖДОЕ промежуточное ключевое положение включено в расписание (§3.2)!
	var seg_count: int = seg_plans.size()
	var budget_limited: bool = total_req_intervals > budget_intervals
	var sample_times: Array[float] = [float(clipped_poses[0]["t"])]
	var actual_intervals_sum: int = 0
	var max_est_err: float = 0.0
	var max_sampling_err: float = 0.0
	var max_traj_err: float = 0.0
	var max_tm_err: float = 0.0
	var max_cp_err: float = 0.0
	var max_spacing: float = 0.0
	var all_within_tol: bool = not budget_limited and not any_nonlinear

	var rem_budget: int = maxi(seg_count, budget_intervals)
	for k in seg_count:
		var sp: Dictionary = seg_plans[k]
		var req_k: int = maxi(1, int(sp["requested_intervals"]))
		var alloc_k: int = req_k
		if budget_limited:
			var left_segs: int = seg_count - k - 1
			var prop: int = maxi(1, int(round(float(req_k) * float(budget_intervals) / float(maxi(1, total_req_intervals)))))
			alloc_k = clampi(prop, 1, maxi(1, rem_budget - left_segs))
		rem_budget = maxi(0, rem_budget - alloc_k)
		actual_intervals_sum += alloc_k

		var t_a: float = float(clipped_poses[k]["t"])
		var t_b: float = float(clipped_poses[k + 1]["t"])
		for s_i in range(1, alloc_k + 1):
			sample_times.append(lerpf(t_a, t_b, float(s_i) / float(alloc_k)))

		# Пересчитываем фактическую ошибку участка при alloc_k интервалах
		var sp_actual: Dictionary = sp if alloc_k >= req_k else compute_adaptive_sweep_plan(
			clipped_poses[k]["start"] as Vector2, clipped_poses[k]["end"] as Vector2,
			clipped_poses[k + 1]["start"] as Vector2, clipped_poses[k + 1]["end"] as Vector2,
			radius_px, max_error_px, alloc_k, teleport_guard_px,
			target_rel_speed_px * (maxf(0.0, t_b - t_a) / t_span_total), has_relative_target_motion, false
		)
		var errs_k: Dictionary = sp_actual["errors"] as Dictionary
		max_est_err = maxf(max_est_err, float(sp_actual["estimated_error_px"]))
		max_sampling_err = maxf(max_sampling_err, float(errs_k.get("sampling_error_px", 0.0)))
		max_traj_err = maxf(max_traj_err, float(errs_k.get("trajectory_reconstruction_error_px", 0.0)))
		max_tm_err = maxf(max_tm_err, float(errs_k.get("target_motion_error_px", 0.0)))
		max_cp_err = maxf(max_cp_err, float(errs_k.get("contact_position_error_px", 0.0)))
		max_spacing = maxf(max_spacing, float(sp_actual["max_sample_spacing_px"]))
		if not bool(sp_actual.get("sampling_error_within_tolerance", false)):
			all_within_tol = false

	var acc_label: String = "swept_adaptive"
	if budget_limited:
		acc_label = "swept_budget_limited"
		all_within_tol = false
	elif any_nonlinear:
		acc_label = "swept_nonlinear_approx"
		all_within_tol = false

	return {
		"requested_intervals": total_req_intervals,
		"actual_intervals": actual_intervals_sum,
		"sample_count": sample_times.size(),
		"sampling_budget": budget_intervals,
		"steps": sample_times.size(),
		"desired_steps": total_req_intervals + 1,
		"effective_radius": maxf(1.0, radius_px),
		"max_sample_spacing_px": max_spacing,
		"estimated_error_px": max_est_err,
		"guaranteed_error_bound_px": max_sampling_err if all_within_tol else -1.0,
		"sampling_error_within_tolerance": all_within_tol,
		"guaranteed_coverage": false, # кусочная многосэмпловая аппроксимация НЕ является доказанным CCD (§3.4)
		"is_swept_coverage": true,
		"accuracy": acc_label,
		"teleport_guarded": false,
		"capped": budget_limited,
		"linear_disp": total_lin,
		"angular_disp_rad": total_ang,
		"arc_length_px": total_arc,
		"length_delta_px": max_dlen,
		"target_rel_disp_px": maxf(0.0, target_rel_speed_px),
		"sample_times": sample_times,
		"errors": {
			"trajectory_reconstruction_error_px": max_traj_err,
			"sampling_error_px": max_sampling_err,
			"shape_approximation_error_px": 0.0,
			"target_motion_error_px": max_tm_err,
			"contact_position_error_px": max_cp_err,
		},
	}


## Интерполирует позу сегмента [a0->b0] => [a1->b1] на нормализованном времени t in [0..1],
## сохраняя дугу вращения (SLERP направления + LERP длины), чтобы вращающееся оружие не сжималось.
static func interpolate_weapon_segment(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, t: float) -> Dictionary:
	var tc: float = clampf(t, 0.0, 1.0)
	var root_t: Vector2 = a0.lerp(a1, tc)
	var v0: Vector2 = b0 - a0
	var v1: Vector2 = b1 - a1
	var len0: float = v0.length()
	var len1: float = v1.length()
	var tip_t: Vector2
	if len0 > 0.001 and len1 > 0.001:
		var ang0: float = v0.angle()
		var d_ang: float = v0.angle_to(v1)
		var len_t: float = lerpf(len0, len1, tc)
		tip_t = root_t + Vector2.RIGHT.rotated(ang0 + d_ang * tc) * len_t
	else:
		tip_t = b0.lerp(b1, tc)
	return {"start": root_t, "end": tip_t}


## Интерполирует позу вдоль кусочной траектории из дополнительных опорных поз (§7).
## poses: [{ "t": float (0..1), "start": Vector2, "end": Vector2 }, ...] отсортированные по t.
static func sample_piecewise_poses(poses: Array[Dictionary], t: float) -> Dictionary:
	if poses.is_empty():
		return {"start": Vector2.ZERO, "end": Vector2.ZERO}
	if poses.size() == 1:
		return {"start": poses[0]["start"], "end": poses[0]["end"]}
	var tc: float = clampf(t, 0.0, 1.0)
	if tc <= float(poses[0].get("t", 0.0)):
		return {"start": poses[0]["start"], "end": poses[0]["end"]}
	var last_i: int = poses.size() - 1
	if tc >= float(poses[last_i].get("t", 1.0)):
		return {"start": poses[last_i]["start"], "end": poses[last_i]["end"]}
	for i in range(last_i):
		var t0: float = float(poses[i].get("t", 0.0))
		var t1: float = float(poses[i + 1].get("t", 1.0))
		if tc >= t0 and tc <= t1:
			var span: float = maxf(0.00001, t1 - t0)
			var local_u: float = clampf((tc - t0) / span, 0.0, 1.0)
			return interpolate_weapon_segment(
				poses[i]["start"] as Vector2, poses[i]["end"] as Vector2,
				poses[i + 1]["start"] as Vector2, poses[i + 1]["end"] as Vector2,
				local_u
			)
	return {"start": poses[last_i]["start"], "end": poses[last_i]["end"]}


## Полный swept-запрос одного сегмента оружия/конечности с консервативным Broad Phase,
## честными интервалами семплирования, поддержкой промежуточных поз (§7) и относительного движения Hurtboxes (§§8-11)!
static func execute_segment_sweep(
	space_state: PhysicsDirectSpaceState2D,
	hb: PFHitboxDefinition,
	prev_a: Vector2,
	prev_b: Vector2,
	curr_a: Vector2,
	curr_b: Vector2,
	sub_t0: float,
	sub_t1: float,
	owner_actor: Node,
	source_asc: Node,
	window_id: String,
	geometry_source: String,
	forced_discrete_only: bool = false,
	radius_override: float = -1.0,
	hitbox_id_override: String = "",
	hit_group_override: String = "",
	priority_override: int = -999999,
	dmg_mul_override: float = -1.0,
	facing_flipped: bool = false,
	frame_swapped: bool = false,
	hurtbox_snapshots: Array = [],
	intermediate_poses: Array[Dictionary] = [],
	explicit_discontinuity: bool = false,
	window_occurrence_id: int = 0
) -> Dictionary:
	var out_cands: Array[PFHitCandidate] = []
	var out_rej: Array[PFHitCandidate] = []
	var r_base: float = radius_override if radius_override > 0.0 else maxf(1.0, hb.radius_px)
	var eff_hb_id: String = hitbox_id_override if hitbox_id_override != "" else hb.hitbox_id
	var eff_group: String = hit_group_override if hit_group_override != "" else hb.hit_group
	var eff_prio: int = priority_override if priority_override != -999999 else hb.priority
	var eff_mul: float = dmg_mul_override if dmg_mul_override >= 0.0 else hb.damage_multiplier
	var owner_id: int = owner_actor.get_instance_id() if (owner_actor != null and is_instance_valid(owner_actor)) else 0

	# 1. Вырезаем строго активный подинтервал окна [sub_t0, sub_t1] (сохраняя внутренние ключевые позы! §3.2)
	var use_piecewise: bool = intermediate_poses.size() >= 2
	var clipped_piecewise: Array[Dictionary] = []
	var a0: Vector2
	var b0: Vector2
	var a1: Vector2
	var b1: Vector2
	if use_piecewise:
		clipped_piecewise = _clip_piecewise_poses(intermediate_poses, sub_t0, sub_t1)
		a0 = clipped_piecewise[0]["start"] as Vector2
		b0 = clipped_piecewise[0]["end"] as Vector2
		a1 = clipped_piecewise[clipped_piecewise.size() - 1]["start"] as Vector2
		b1 = clipped_piecewise[clipped_piecewise.size() - 1]["end"] as Vector2
	else:
		var seg_lo: Dictionary = interpolate_weapon_segment(prev_a, prev_b, curr_a, curr_b, sub_t0)
		var seg_hi: Dictionary = interpolate_weapon_segment(prev_a, prev_b, curr_a, curr_b, sub_t1)
		a0 = seg_lo["start"] as Vector2
		b0 = seg_lo["end"] as Vector2
		a1 = seg_hi["start"] as Vector2
		b1 = seg_hi["end"] as Vector2

	# 2. Определяем максимальную относительную скорость движущихся Hurtboxes (если переданы снимки §8-10!)
	var has_rel_snaps: bool = not hurtbox_snapshots.is_empty()
	var max_target_disp: float = 0.0
	var moving_snaps_broad: Array = []
	var broad_aabb: Rect2 = compute_piecewise_broad_phase_aabb(clipped_piecewise, r_base) if use_piecewise else compute_broad_phase_aabb(a0, b0, a1, b1, r_base)

	if has_rel_snaps:
		for snap_v in hurtbox_snapshots:
			var snap := snap_v as PFHurtboxSnapshot
			if snap == null or not snap.is_valid_for_query():
				continue
			if snap.entity_id == owner_id and hb.team_policy != PFTargetingQuery2D.TeamPolicy.ANY:
				continue
			if (snap.collision_layer & hb.collision_mask) == 0:
				continue
			# Broad Phase для движущегося Hurtbox: пересечение swept_bounds цели с консервативным Broad Phase оружия! (§10)
			if broad_aabb.intersects(snap.get_swept_bounds()):
				moving_snaps_broad.append(snap)
				if not snap.discontinuity:
					max_target_disp = maxf(max_target_disp, snap.get_motion_displacement_px())

	# 3. Планируем число интервалов семплирования (§§4-7)
	var plan: Dictionary
	var is_single_pose_fallback: bool = false
	if forced_discrete_only or not hb.enable_swept_detection or facing_flipped or explicit_discontinuity:
		var moved_px: float = maxf(a0.distance_to(a1), b0.distance_to(b1))
		var acc_nm: String = "facing_flip_current_only" if facing_flipped else (
			"teleport_guard_current_only" if explicit_discontinuity else (
				"discrete_single_pose_fallback" if moved_px > 0.001 else "exact_discrete"
			)
		)
		plan = {
			"requested_intervals": 0,
			"actual_intervals": 0,
			"sample_count": 1,
			"sampling_budget": maxi(1, hb.max_sweep_substeps),
			"steps": 1,
			"desired_steps": 1,
			"effective_radius": r_base,
			"max_sample_spacing_px": moved_px,
			"estimated_error_px": 0.0,
			"guaranteed_error_bound_px": 0.0 if acc_nm == "exact_discrete" else -1.0,
			"sampling_error_within_tolerance": acc_nm == "exact_discrete",
			"guaranteed_coverage": acc_nm == "exact_discrete",
			"is_swept_coverage": false,
			"accuracy": acc_nm,
			"teleport_guarded": facing_flipped or explicit_discontinuity,
			"capped": false,
			"linear_disp": moved_px,
			"angular_disp_rad": 0.0,
			"arc_length_px": 0.0,
			"length_delta_px": 0.0,
			"target_rel_disp_px": max_target_disp,
			"errors": {
				"trajectory_reconstruction_error_px": moved_px if (facing_flipped or explicit_discontinuity) else 0.0,
				"sampling_error_px": 0.0,
				"shape_approximation_error_px": 0.0,
				"target_motion_error_px": 0.0,
				"contact_position_error_px": 0.0,
			},
		}
		a0 = a1
		b0 = b1
		is_single_pose_fallback = true
		broad_aabb = compute_broad_phase_aabb(a1, b1, a1, b1, r_base)
	elif use_piecewise:
		plan = compute_piecewise_sweep_plan(
			clipped_piecewise,
			r_base, hb.max_geometric_error_px, hb.max_sweep_substeps,
			hb.teleport_guard_distance_px,
			max_target_disp,
			has_rel_snaps,
			explicit_discontinuity
		)
		if bool(plan["teleport_guarded"]):
			a0 = a1
			b0 = b1
			is_single_pose_fallback = true
			broad_aabb = compute_broad_phase_aabb(a1, b1, a1, b1, r_base)
		elif frame_swapped and String(plan["accuracy"]) == "swept_adaptive":
			plan["accuracy"] = "swept_adaptive_frame_bridged"
			plan["sampling_error_within_tolerance"] = false
			plan["guaranteed_coverage"] = false
			plan["guaranteed_error_bound_px"] = -1.0
			var errs_dp: Dictionary = plan["errors"] as Dictionary
			errs_dp["trajectory_reconstruction_error_px"] = maxf(float(errs_dp.get("trajectory_reconstruction_error_px", 0.0)), float(plan["linear_disp"]) * 0.25)
	else:
		plan = compute_adaptive_sweep_plan(
			a0, b0, a1, b1,
			r_base, hb.max_geometric_error_px, hb.max_sweep_substeps,
			hb.teleport_guard_distance_px,
			max_target_disp,
			has_rel_snaps,
			explicit_discontinuity
		)
		if bool(plan["teleport_guarded"]):
			a0 = a1
			b0 = b1
			is_single_pose_fallback = true
			broad_aabb = compute_broad_phase_aabb(a1, b1, a1, b1, r_base)
		elif frame_swapped and String(plan["accuracy"]) == "swept_adaptive":
			plan["accuracy"] = "swept_adaptive_frame_bridged"
			plan["sampling_error_within_tolerance"] = false
			plan["guaranteed_coverage"] = false
			plan["guaranteed_error_bound_px"] = -1.0
			var errs_d: Dictionary = plan["errors"] as Dictionary
			errs_d["trajectory_reconstruction_error_px"] = maxf(float(errs_d.get("trajectory_reconstruction_error_px", 0.0)), float(plan["linear_disp"]) * 0.25)

	var eff_r: float = float(plan["effective_radius"])
	var sample_count: int = int(plan["sample_count"])
	var actual_intervals: int = int(plan["actual_intervals"])
	var requested_intervals: int = int(plan["requested_intervals"])
	var guaranteed_cov: bool = bool(plan["guaranteed_coverage"])
	var within_tol: bool = bool(plan.get("sampling_error_within_tolerance", guaranteed_cov))
	var guar_bound: float = float(plan["guaranteed_error_bound_px"])
	var budget_exceeded: bool = bool(plan["capped"])
	var errors_dict: Dictionary = (plan.get("errors", {}) as Dictionary).duplicate(true)
	var planned_sample_times: Array = plan.get("sample_times", []) as Array
	var sample_segments: Array[Dictionary] = []

	# 4. Консервативный Broad Phase:
	#    Проверяем И физический мир Godot (для статичных/незарегистрированных коллайдеров),
	#    И движущиеся Hurtbox Snapshots (которые могли пересечь траекторию и покинуть её к концу тика! §10).
	var world_broad_hit_count: int = 0
	if space_state != null:
		var bp_shape := RectangleShape2D.new()
		bp_shape.size = broad_aabb.size
		var bp_params := PhysicsShapeQueryParameters2D.new()
		bp_params.shape = bp_shape
		bp_params.transform = Transform2D(0.0, broad_aabb.get_center())
		bp_params.collision_mask = hb.collision_mask
		bp_params.collide_with_areas = hb.collide_with_areas
		bp_params.collide_with_bodies = hb.collide_with_bodies
		var bp_res: Array[Dictionary] = space_state.intersect_shape(bp_params, 32)
		world_broad_hit_count = bp_res.size()

	if world_broad_hit_count == 0 and moving_snaps_broad.is_empty():
		sample_segments.append({"start": a1, "end": b1, "t": sub_t1})
		return {
			"candidates": out_cands,
			"rejected": out_rej,
			"trace": _build_trace(
				eff_hb_id, a0, b0, a1, b1, broad_aabb, true, sample_segments, 0,
				requested_intervals, actual_intervals, int(plan["sampling_budget"]),
				eff_r, String(plan["accuracy"]), float(plan["estimated_error_px"]),
				guar_bound, within_tol, guaranteed_cov, errors_dict,
				sub_t0, sub_t1, moving_snaps_broad
			),
		}

	# 5. Narrow Phase: хронологический обход от sample 0 (sub_t0) до sample N (sub_t1)
	#    5a. Для Hurtboxes с активным относительным снимком проверяем математически Weapon(t) vs Hurtbox(t)! (§9)
	#    5b. Для остальных объектов в мире (статичных / полигонов / без снимка) — PhysicsDirectSpaceState2D.
	var snap_hurtbox_ids: Dictionary = {} # hurtbox instance_id -> true (чтобы не дублировать с world physics!)
	for snap_v in moving_snaps_broad:
		var snap := snap_v as PFHurtboxSnapshot
		if snap != null and snap.supports_analytic_relative_motion():
			snap_hurtbox_ids[snap.hurtbox_instance_id] = true

	var reuse_cap := CapsuleShape2D.new()
	var seen_entity_hurtbox: Dictionary = {}
	var total_narrow_queries: int = 0
	var rel_motion_checks: int = 0

	for i in sample_count:
		var frac: float = 1.0 if sample_count <= 1 else (float(i) / float(sample_count - 1))
		var t_tick: float = float(planned_sample_times[i]) if (i < planned_sample_times.size()) else lerpf(sub_t0, sub_t1, frac)
		var p0: Vector2
		var p1: Vector2
		if is_single_pose_fallback:
			p0 = a1
			p1 = b1
			t_tick = sub_t1
		elif use_piecewise:
			var seg_pw: Dictionary = sample_piecewise_poses(clipped_piecewise, t_tick)
			p0 = seg_pw["start"] as Vector2
			p1 = seg_pw["end"] as Vector2
		else:
			var seg_i: Dictionary = interpolate_weapon_segment(a0, b0, a1, b1, frac)
			p0 = seg_i["start"] as Vector2
			p1 = seg_i["end"] as Vector2
		sample_segments.append({"start": p0, "end": p1, "t": t_tick})

		# Локальное направление взмаха (касательная к дуге или кусочной траектории!)
		var swing_dir: Vector2
		if use_piecewise and not is_single_pose_fallback:
			var eps_pw: float = 0.015
			var s_lo_pw: Vector2 = sample_piecewise_poses(clipped_piecewise, maxf(sub_t0, t_tick - eps_pw))["end"] as Vector2
			var s_hi_pw: Vector2 = sample_piecewise_poses(clipped_piecewise, minf(sub_t1, t_tick + eps_pw))["end"] as Vector2
			var tv_pw: Vector2 = s_hi_pw - s_lo_pw
			swing_dir = tv_pw.normalized() if tv_pw.length() > 0.01 else ((p1 - p0).normalized() if (p1 - p0).length() > 0.01 else Vector2.RIGHT)
		else:
			swing_dir = _compute_local_swing_direction(a0, b0, a1, b1, p0, p1, frac, is_single_pose_fallback)

		# 5a. Relative Motion Narrow Phase: Weapon(t_tick) vs Hurtbox(t_tick) для Circle/Capsule/Rectangle/Segment! (§9)
		if not moving_snaps_broad.is_empty():
			for snap_v in moving_snaps_broad:
				var snap := snap_v as PFHurtboxSnapshot
				if snap == null or not snap.supports_analytic_relative_motion():
					continue
				var pair_k: String = "%d:%s" % [snap.entity_id, snap.hurtbox_id]
				if seen_entity_hurtbox.has(pair_k):
					continue
				rel_motion_checks += 1
				var hit_test: Dictionary = snap.intersect_capsule_at_time(p0, p1, eff_r, t_tick)
				if not bool(hit_test.get("hit", false)):
					continue
				var c_rel: PFHitCandidate = _build_candidate_from_snapshot(
					snap, hb, owner_id, source_asc, swing_dir, window_id, window_occurrence_id,
					t_tick, geometry_source, String(plan["accuracy"]), sample_count,
					float(plan["estimated_error_px"]), guar_bound, within_tol, guaranteed_cov, budget_exceeded, errors_dict,
					hit_test["contact_position"] as Vector2, hit_test["contact_normal"] as Vector2,
					eff_hb_id, eff_group, eff_prio, eff_mul
				)
				if c_rel == null:
					continue
				if c_rel.rejected_reason != "":
					out_rej.append(c_rel)
					continue
				seen_entity_hurtbox[pair_k] = true
				out_cands.append(c_rel)

		# 5b. World Physics Narrow Phase (для статичных целей, не-поддерживаемых полигонов и незарегистрированных коллайдеров)
		if space_state != null and world_broad_hit_count > 0:
			var seg_xf: Dictionary = PFHitbox2D.build_segment_transform(p0, p1, geometry_source)
			var seg_len: float = float(seg_xf["seg_len"])
			reuse_cap.radius = eff_r
			reuse_cap.height = maxf(eff_r * 2.0 + 0.01, seg_len + eff_r * 2.0)

			total_narrow_queries += 1
			var step_cands: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(
				space_state,
				reuse_cap,
				seg_xf["transform"] as Transform2D,
				hb,
				owner_actor,
				source_asc,
				swing_dir,
				window_id,
				t_tick,
				geometry_source,
				String(plan["accuracy"]),
				sample_count,
				float(plan["estimated_error_px"]),
				out_rej,
				eff_hb_id,
				eff_group,
				eff_prio,
				eff_mul
			)
			for c in step_cands:
				# Если этот PFHurtbox2D уже проверен с учётом относительного движения Weapon(t) vs Hurtbox(t),
				# не подменяем результат устаревшим статичным положением конца тика! (§9, сценарий 6!)
				if c.hurtbox != null and snap_hurtbox_ids.has(c.hurtbox.get_instance_id()):
					continue
				var key: String = "%d:%s" % [c.target_entity_id, c.hurtbox_id]
				if not seen_entity_hurtbox.has(key):
					seen_entity_hurtbox[key] = true
					var tgt_p: Vector2 = (c.hurtbox.global_position if c.hurtbox != null else (c.target_entity as Node2D).global_position) if c.target_entity is Node2D else c.contact_position
					var closest_on_seg: Vector2 = Geometry2D.get_closest_point_to_segment(tgt_p, p0, p1)
					c.contact_position = closest_on_seg
					var norm: Vector2 = closest_on_seg - tgt_p
					if norm.length() > 0.001:
						c.contact_normal = norm.normalized()
					c.window_occurrence_id = window_occurrence_id
					c.guaranteed_error_bound_px = guar_bound
					c.sampling_error_within_tolerance = within_tol
					c.guaranteed_coverage = guaranteed_cov
					c.sampling_budget_exceeded = budget_exceeded
					c.geometry_errors = errors_dict.duplicate(true)
					out_cands.append(c)

	var tr: Dictionary = _build_trace(
		eff_hb_id, a0, b0, a1, b1, broad_aabb, false, sample_segments, sample_count,
		requested_intervals, actual_intervals, int(plan["sampling_budget"]),
		eff_r, String(plan["accuracy"]), float(plan["estimated_error_px"]),
		guar_bound, within_tol, guaranteed_cov, errors_dict,
		sub_t0, sub_t1, moving_snaps_broad
	)
	tr["world_narrow_queries"] = total_narrow_queries
	tr["relative_motion_checks"] = rel_motion_checks
	return {
		"candidates": out_cands,
		"rejected": out_rej,
		"trace": tr,
	}


static func _compute_local_swing_direction(
	a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2,
	p0: Vector2, p1: Vector2, frac: float, single_pose: bool
) -> Vector2:
	if not single_pose:
		var eps: float = 0.02
		var f_lo: float = maxf(0.0, frac - eps)
		var f_hi: float = minf(1.0, frac + eps)
		if f_hi - f_lo > 0.0001:
			var s_lo: Vector2 = (interpolate_weapon_segment(a0, b0, a1, b1, f_lo)["end"] as Vector2)
			var s_hi: Vector2 = (interpolate_weapon_segment(a0, b0, a1, b1, f_hi)["end"] as Vector2)
			var tan_v: Vector2 = s_hi - s_lo
			if tan_v.length() > 0.01:
				return tan_v.normalized()
	var swing_dir: Vector2 = b1 - b0
	if swing_dir.length() < 0.01:
		swing_dir = p1 - p0
	if swing_dir.length() < 0.01:
		return Vector2.RIGHT
	return swing_dir.normalized()


static func _build_candidate_from_snapshot(
	snap: PFHurtboxSnapshot,
	hb: PFHitboxDefinition,
	owner_id: int,
	source_asc: Node,
	attack_dir: Vector2,
	window_id: String,
	window_occurrence_id: int,
	contact_time_01: float,
	geometry_source: String,
	geometry_accuracy: String,
	sample_count: int,
	est_err: float,
	guar_bound: float,
	within_tol: bool,
	guaranteed_cov: bool,
	budget_exceeded: bool,
	errors_dict: Dictionary,
	contact_pos: Vector2,
	contact_norm: Vector2,
	eff_hb_id: String,
	eff_group: String,
	eff_prio: int,
	eff_mul: float
) -> PFHitCandidate:
	if snap.owner_entity == null or not is_instance_valid(snap.owner_entity):
		return null
	if snap.hurtbox == null or not is_instance_valid(snap.hurtbox):
		return null
	var cand := PFHitCandidate.new()
	cand.candidate_id = PFHitbox2D.allocate_candidate_id()
	cand.target_entity = snap.owner_entity
	cand.target_entity_id = snap.entity_id
	cand.target_stable_id = snap.stable_actor_id
	cand.target_asc = snap.target_asc
	cand.target_combat = snap.target_combat
	cand.hitbox_definition = hb
	cand.hitbox_id = eff_hb_id
	cand.hit_group = eff_group
	cand.hitbox_priority = eff_prio
	cand.damage_multiplier = eff_mul
	cand.hurtbox = snap.hurtbox
	cand.hurtbox_id = snap.hurtbox_id
	cand.body_region = snap.body_region
	cand.hurtbox_priority = snap.hurtbox_priority
	cand.collider_object = snap.hurtbox
	cand.attack_direction = attack_dir
	cand.contact_position = contact_pos
	cand.contact_normal = contact_norm if contact_norm.length() > 0.001 else -attack_dir
	cand.contact_time_01 = contact_time_01
	cand.geometry_source = geometry_source + "+relative_hurtbox"
	cand.geometry_accuracy = geometry_accuracy
	cand.sweep_sample_count = sample_count
	cand.estimated_geom_error_px = est_err
	cand.guaranteed_error_bound_px = guar_bound
	cand.sampling_error_within_tolerance = within_tol
	cand.guaranteed_coverage = guaranteed_cov
	cand.sampling_budget_exceeded = budget_exceeded
	cand.geometry_errors = errors_dict.duplicate(true)
	cand.window_id = window_id
	cand.window_occurrence_id = window_occurrence_id

	var rej: String = PFHitbox2D._validate_candidate_filters(hb, source_asc, snap.target_asc, snap.hurtbox, owner_id, snap.entity_id)
	if rej != "":
		cand.rejected_reason = rej
	return cand


static func _build_trace(
	hitbox_id: String,
	a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2,
	broad_aabb: Rect2,
	broad_skipped: bool,
	samples: Array[Dictionary],
	sample_count: int,
	requested_intervals: int,
	actual_intervals: int,
	sampling_budget: int,
	radius: float,
	accuracy: String,
	est_err: float,
	guaranteed_bound: float,
	within_tol: bool,
	guaranteed_cov: bool,
	errors_dict: Dictionary,
	sub_t0: float,
	sub_t1: float,
	rel_snaps: Array
) -> Dictionary:
	var hurtbox_motion: Array[Dictionary] = []
	for sv in rel_snaps:
		var s := sv as PFHurtboxSnapshot
		if s != null:
			hurtbox_motion.append({
				"hurtbox_id": s.hurtbox_id,
				"prev_bounds": s.prev_bounds,
				"curr_bounds": s.curr_bounds,
				"swept_bounds": s.get_swept_bounds(),
				"discontinuity": s.discontinuity,
			})
	return {
		"hitbox_id": hitbox_id,
		"prev_start": a0, "prev_end": b0,
		"curr_start": a1, "curr_end": b1,
		"broad_aabb": broad_aabb,
		"broad_skipped": broad_skipped,
		"samples": samples,
		"sample_count": sample_count,
		"planned_steps": sample_count,
		"requested_intervals": requested_intervals,
		"actual_intervals": actual_intervals,
		"sampling_budget": sampling_budget,
		"radius": radius,
		"accuracy": accuracy,
		"error_px": est_err,
		"guaranteed_error_bound_px": guaranteed_bound,
		"sampling_error_within_tolerance": within_tol,
		"guaranteed_coverage": guaranteed_cov,
		"errors": errors_dict,
		"sub_t0": sub_t0, "sub_t1": sub_t1,
		"relative_hurtboxes": hurtbox_motion,
	}
