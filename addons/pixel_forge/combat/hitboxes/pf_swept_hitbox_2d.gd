@tool
class_name PFSweptHitbox2D
extends RefCounted
## Продвинутая система Swept Hitboxes с адаптивным семплированием (Pixel Forge v5.1, §§18-25, 100).
##
## Решает проблему пропуска целей при быстрых взмахах, коротких окнах, вращении оружия и низком FPS:
## - Берёт пару логических сокетов/сегментов: Previous (root_prev -> tip_prev) и Current (root_curr -> tip_curr);
## - Вырезает строго активный подинтервал окна [t0, t1] (Startup/Recovery не протекают в Active!);
## - Адаптивно вычисляет число промежуточных капсул по линейному перемещению, угловой дуге (L * dTheta),
##   изменению длины сегмента и допустимой геометрической ошибке `max_geometric_error_px`;
## - Защищает от телепортации, мгновенного разворота и скачка художественного кадра;
## - При достижении `max_sweep_substeps` расширяет радиус капсулы (conservative fallback) и честно
##   фиксирует `geometry_accuracy = "swept_capped_conservative"` и `estimated_geom_error_px`!
##
## ВАЖНО (§20, §88): алгоритм является высокоточной адаптивной аппроксимацией непрерывного sweep
## (последовательность капсул с контролем погрешности хорды и линейного шага), а не аналитическим CCD
## произвольных невыпуклых тел. Точность и предел семплирования явно диагностируются в каждом запросе.

const PI_VAL := PI


## Вычисляет адаптивный план семплирования для перемещающегося и вращающегося сегмента [a0->b0] => [a1->b1].
static func compute_adaptive_sweep_plan(
	a0: Vector2,
	b0: Vector2,
	a1: Vector2,
	b1: Vector2,
	radius_px: float,
	max_error_px: float,
	max_substeps: int,
	teleport_guard_px: float,
	target_rel_speed_px: float = 0.0
) -> Dictionary:
	var r: float = maxf(1.0, radius_px)
	var err_tol: float = maxf(0.25, max_error_px)
	var cap_steps: int = maxi(1, max_substeps)

	var d_start: float = a0.distance_to(a1)
	var d_end: float = b0.distance_to(b1)
	var linear_disp: float = maxf(d_start, d_end) + maxf(0.0, target_rel_speed_px)

	# Проверка телепортации: если оружие скакнуло за один тик дальше teleport_guard_px -> проверяем только текущую позу!
	if linear_disp > teleport_guard_px:
		return {
			"steps": 1,
			"effective_radius": r,
			"estimated_error_px": 0.0,
			"accuracy": "teleport_guard_current_only",
			"teleport_guarded": true,
			"capped": false,
			"linear_disp": linear_disp,
			"angular_disp_rad": 0.0,
		}

	var v0: Vector2 = b0 - a0
	var v1: Vector2 = b1 - a1
	var len0: float = v0.length()
	var len1: float = v1.length()
	var max_len: float = maxf(len0, len1)
	var d_len: float = absf(len1 - len0)
	var d_theta: float = absf(v0.angle_to(v1)) if (len0 > 0.001 and len1 > 0.001) else 0.0

	# 1. Требуемое число шагов по линейному перемещению (шаг не больше max(radius * 0.9, err_tol * 2))
	var linear_step_limit: float = maxf(err_tol * 1.5, minf(r * 0.9, err_tol * 2.5))
	var steps_linear: int = int(ceilf(linear_disp / maxf(0.5, linear_step_limit)))

	# 2. Требуемое число шагов по угловой дуге (погрешность сагитты хорды s = L * (1 - cos(dTheta / (2N))) <= err_tol!)
	var steps_angular: int = 1
	if d_theta > 0.01 and max_len > 0.5:
		var arc_len: float = max_len * d_theta
		var steps_arc: int = int(ceilf(arc_len / maxf(0.5, linear_step_limit)))
		var cos_lim: float = clampf(1.0 - (err_tol / max_len), -1.0, 1.0)
		var max_step_angle: float = maxf(0.08, 2.0 * acos(cos_lim))
		var steps_sagitta: int = int(ceilf(d_theta / max_step_angle))
		steps_angular = maxi(steps_arc, steps_sagitta)

	# 3. Требуемое число шагов по изменению длины сегмента
	var steps_len: int = int(ceilf(d_len / maxf(0.5, linear_step_limit))) if d_len > err_tol else 1

	var desired_steps: int = maxi(1, maxi(steps_linear, maxi(steps_angular, steps_len)))
	var actual_steps: int = mini(desired_steps, cap_steps)
	var capped: bool = desired_steps > cap_steps

	# Оценка фактической геометрической ошибки при actual_steps
	var step_angle: float = d_theta / float(actual_steps)
	var sagitta_err: float = max_len * (1.0 - cos(step_angle * 0.5)) if actual_steps > 0 else 0.0
	var lin_gap: float = maxf(0.0, (linear_disp / float(actual_steps)) - r * 2.0) * 0.5
	var est_err: float = maxf(sagitta_err, lin_gap)

	# Если упёрлись в предел семплирования — применяем консервативное расширение радиуса (до +50% ошибки) и диагностируем это явно (§21)!
	var eff_radius: float = r
	var accuracy_label: String = "swept_adaptive" if actual_steps > 1 else "exact_discrete"
	if capped:
		eff_radius = r + minf(r * 0.65, est_err * 0.65)
		accuracy_label = "swept_capped_conservative"

	return {
		"steps": actual_steps,
		"desired_steps": desired_steps,
		"effective_radius": eff_radius,
		"estimated_error_px": est_err,
		"accuracy": accuracy_label,
		"teleport_guarded": false,
		"capped": capped,
		"linear_disp": linear_disp,
		"angular_disp_rad": d_theta,
	}


## Интерполирует позу сегмента [a0->b0] => [a1->b1] на нормализованном времени t in [0..1],
## сохраняя плавную дугу вращения (SLERP направления + LERP длины), чтобы вращающееся оружие не "сжималось" посередине взмаха!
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
		var d_ang: float = v0.angle_to(v1) # кратчайшая дуга (-PI..PI)
		var len_t: float = lerpf(len0, len1, tc)
		tip_t = root_t + Vector2.RIGHT.rotated(ang0 + d_ang * tc) * len_t
	else:
		tip_t = b0.lerp(b1, tc)
	return {"start": root_t, "end": tip_t}


## Вычисляет Broad-Phase AABB для всего swept-интервала с учётом радиуса.
static func compute_broad_phase_aabb(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, radius_px: float) -> Rect2:
	var min_x: float = minf(minf(a0.x, b0.x), minf(a1.x, b1.x)) - radius_px
	var min_y: float = minf(minf(a0.y, b0.y), minf(a1.y, b1.y)) - radius_px
	var max_x: float = maxf(maxf(a0.x, b0.x), maxf(a1.x, b1.x)) + radius_px
	var max_y: float = maxf(maxf(a0.y, b0.y), maxf(a1.y, b1.y)) + radius_px
	return Rect2(Vector2(min_x, min_y), Vector2(maxf(1.0, max_x - min_x), maxf(1.0, max_y - min_y)))


## Полный swept-запрос одного сегмента оружия/конечности с Broad-Phase, адаптивным семплированием и отсечением по активному подинтервалу [t0, t1]!
## Возвращает { "candidates": Array[PFHitCandidate], "rejected": Array[PFHitCandidate], "trace": Dictionary }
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
	frame_swapped: bool = false
) -> Dictionary:
	var out_cands: Array[PFHitCandidate] = []
	var out_rej: Array[PFHitCandidate] = []
	var r_base: float = radius_override if radius_override > 0.0 else maxf(1.0, hb.radius_px)

	# 1. Вырезаем строго активный подинтервал окна [sub_t0, sub_t1] (§22: Startup/Recovery не проверяются!)
	var seg_lo: Dictionary = interpolate_weapon_segment(prev_a, prev_b, curr_a, curr_b, sub_t0)
	var seg_hi: Dictionary = interpolate_weapon_segment(prev_a, prev_b, curr_a, curr_b, sub_t1)
	var a0: Vector2 = seg_lo["start"] as Vector2
	var b0: Vector2 = seg_lo["end"] as Vector2
	var a1: Vector2 = seg_hi["start"] as Vector2
	var b1: Vector2 = seg_hi["end"] as Vector2

	# 2. Защита от мгновенного разворота персонажа или дискретного скачка кадра на > teleport_guard_px (§20)
	var plan: Dictionary
	if forced_discrete_only or not hb.enable_swept_detection or facing_flipped:
		plan = {
			"steps": 1,
			"desired_steps": 1,
			"effective_radius": r_base,
			"estimated_error_px": 0.0,
			"accuracy": "facing_flip_current_only" if facing_flipped else "exact_discrete",
			"teleport_guarded": facing_flipped,
			"capped": false,
			"linear_disp": a0.distance_to(a1),
			"angular_disp_rad": 0.0,
		}
		a0 = a1
		b0 = b1
	else:
		plan = compute_adaptive_sweep_plan(a0, b0, a1, b1, r_base, hb.max_geometric_error_px, hb.max_sweep_substeps, hb.teleport_guard_distance_px)
		if bool(plan["teleport_guarded"]):
			a0 = a1
			b0 = b1
		elif frame_swapped and String(plan["accuracy"]) == "swept_adaptive":
			plan["accuracy"] = "swept_adaptive_frame_bridged"

	var eff_r: float = float(plan["effective_radius"])
	var broad_aabb: Rect2 = compute_broad_phase_aabb(a0, b0, a1, b1, eff_r)
	var steps: int = int(plan["steps"])
	var sample_segments: Array[Dictionary] = []

	# 3. Broad-Phase AABB фильтр через PhysicsDirectSpaceState2D — если в широком окне пусто, пропускаем все N узких проверок (§100)!
	var broad_hit_count: int = 0
	if space_state != null:
		var bp_shape := RectangleShape2D.new()
		bp_shape.size = broad_aabb.size
		var bp_params := PhysicsShapeQueryParameters2D.new()
		bp_params.shape = bp_shape
		bp_params.transform = Transform2D(0.0, broad_aabb.get_center())
		bp_params.collision_mask = hb.collision_mask
		bp_params.collide_with_areas = hb.collide_with_areas
		bp_params.collide_with_bodies = hb.collide_with_bodies
		var bp_res: Array[Dictionary] = space_state.intersect_shape(bp_params, 16)
		broad_hit_count = bp_res.size()
		if broad_hit_count == 0:
			sample_segments.append({"start": a1, "end": b1, "t": sub_t1})
			return {
				"candidates": out_cands,
				"rejected": out_rej,
				"trace": {
					"hitbox_id": hitbox_id_override if hitbox_id_override != "" else hb.hitbox_id,
					"prev_start": a0, "prev_end": b0,
					"curr_start": a1, "curr_end": b1,
					"broad_aabb": broad_aabb,
					"broad_skipped": true,
					"samples": sample_segments,
					"sample_count": 0,
					"planned_steps": steps,
					"radius": eff_r,
					"accuracy": String(plan["accuracy"]),
					"error_px": float(plan["estimated_error_px"]),
					"sub_t0": sub_t0, "sub_t1": sub_t1,
				},
			}

	# 4. Narrow-Phase: адаптивные промежуточные капсулы (от t=0 до t=1 по хронологическому порядку для точного contact_time_01!)
	var reuse_cap := CapsuleShape2D.new()
	var seen_entity_hurtbox: Dictionary = {} # сохраняем самое раннее попадание по времени внутри тика!
	var total_narrow_queries: int = 0

	for i in steps:
		var frac: float = 1.0 if steps == 1 else (float(i) / float(steps - 1))
		var t_tick: float = lerpf(sub_t0, sub_t1, frac)
		var seg_i: Dictionary = interpolate_weapon_segment(a0, b0, a1, b1, frac)
		var p0: Vector2 = seg_i["start"] as Vector2
		var p1: Vector2 = seg_i["end"] as Vector2
		sample_segments.append({"start": p0, "end": p1, "t": t_tick})

		# Направление движения кончика оружия в момент сэмпла (важно для directional hit reaction и block angle!)
		var swing_dir: Vector2 = (b1 - b0)
		if swing_dir.length() < 0.01:
			swing_dir = (p1 - p0)
		if swing_dir.length() < 0.01:
			swing_dir = Vector2.RIGHT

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
			steps,
			float(plan["estimated_error_px"]),
			out_rej,
			hitbox_id_override,
			hit_group_override,
			priority_override,
			dmg_mul_override
		)
		for c in step_cands:
			var key: String = "%d:%s" % [c.target_entity_id, c.hurtbox_id]
			if not seen_entity_hurtbox.has(key):
				seen_entity_hurtbox[key] = true
				# Уточняем ближайшую точку контакта на сегменте p0->p1
				var tgt_p: Vector2 = (c.hurtbox.global_position if c.hurtbox != null else (c.target_entity as Node2D).global_position) if c.target_entity is Node2D else c.contact_position
				var closest_on_seg: Vector2 = Geometry2D.get_closest_point_to_segment(tgt_p, p0, p1)
				c.contact_position = closest_on_seg
				var norm: Vector2 = closest_on_seg - tgt_p
				if norm.length() > 0.001:
					c.contact_normal = norm.normalized()
				out_cands.append(c)

	return {
		"candidates": out_cands,
		"rejected": out_rej,
		"trace": {
			"hitbox_id": hitbox_id_override if hitbox_id_override != "" else hb.hitbox_id,
			"prev_start": a0, "prev_end": b0,
			"curr_start": a1, "curr_end": b1,
			"broad_aabb": broad_aabb,
			"broad_skipped": false,
			"samples": sample_segments,
			"sample_count": total_narrow_queries,
			"planned_steps": steps,
			"radius": eff_r,
			"accuracy": String(plan["accuracy"]),
			"error_px": float(plan["estimated_error_px"]),
			"sub_t0": sub_t0, "sub_t1": sub_t1,
		},
	}
