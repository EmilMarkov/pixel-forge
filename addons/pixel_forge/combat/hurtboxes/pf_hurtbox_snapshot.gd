@tool
class_name PFHurtboxSnapshot
extends RefCounted
## Компактный согласованный геометрический снимок PFHurtbox2D на границе боевого тика (Pixel Forge v5.1.1, §§8-11).
##
## Позволяет сравнивать Weapon(t) против Hurtbox(t) для поддерживаемых форм (Circle, Capsule, Rectangle, Segment)
## БЕЗ перемещения реальных CollisionObject2D внутри физического мира Godot!
## Не копирует игровые ресурсы — хранит ссылку на Shape2D и компактные Transform2D предыдущего/текущего тиков.

enum ShapeKind {
	UNSUPPORTED = 0,
	CIRCLE = 1,
	CAPSULE = 2,
	RECTANGLE = 3,
	SEGMENT = 4,
}

var hurtbox: PFHurtbox2D = null
var hurtbox_instance_id: int = 0
var hurtbox_id: String = ""
var entity_id: int = 0
var stable_actor_id: String = ""
var owner_entity: Node = null
var target_asc: Node = null
var target_combat: Node = null
var body_region: String = "body.torso"
var hurtbox_priority: int = 10
var collision_layer: int = 0
var enabled: bool = false

var simulation_tick: int = -1
var has_previous: bool = false
var discontinuity: bool = false
var discontinuity_reason: String = ""
var _last_seen_discontinuity_seq: int = 0

var prev_transform: Transform2D = Transform2D.IDENTITY
var curr_transform: Transform2D = Transform2D.IDENTITY
var prev_bounds: Rect2 = Rect2()
var curr_bounds: Rect2 = Rect2()

var shape_ref: Shape2D = null
var shape_kind: ShapeKind = ShapeKind.UNSUPPORTED
var shape_instance_id: int = 0
var parent_instance_id: int = 0
var prev_scale: Vector2 = Vector2.ONE
var curr_scale: Vector2 = Vector2.ONE

# Компактные параметры формы в локальном пространстве CollisionShape2D (без аллокаций!)
var circle_radius: float = 0.0
var capsule_radius: float = 0.0
var capsule_half_seg: float = 0.0
var rect_half_extents: Vector2 = Vector2.ZERO
var seg_a: Vector2 = Vector2.ZERO
var seg_b: Vector2 = Vector2.ZERO

## Консервативный порог разрыва при резком изменении масштаба, смене формы/родителя или сверхдальнем скачке
const SCALE_DISCONTINUITY_EPS := 0.05
const DEFAULT_TELEPORT_GUARD_PX := 384.0


func capture_from_hurtbox(hb: PFHurtbox2D, tick: int, explicit_discontinuity: bool = false, reason: String = "") -> void:
	if hb == null or not is_instance_valid(hb):
		enabled = false
		return

	var prev_was_enabled: bool = enabled and has_previous
	var prev_xf_old: Transform2D = curr_transform
	var prev_bounds_old: Rect2 = curr_bounds
	var prev_shape_id: int = shape_instance_id
	var prev_parent_id: int = parent_instance_id
	var prev_sc_old: Vector2 = curr_scale

	hurtbox = hb
	hurtbox_instance_id = hb.get_instance_id()
	hurtbox_id = hb.hurtbox_id
	owner_entity = hb.get_owner_entity()
	entity_id = hb.get_canonical_entity_id()
	target_asc = hb.get_asc()
	target_combat = hb.get_combat_component()
	stable_actor_id = String(target_asc.call("get_stable_actor_key")) if (target_asc != null and is_instance_valid(target_asc) and target_asc.has_method("get_stable_actor_key")) else (String(owner_entity.name) if owner_entity != null else hb.name)
	body_region = hb.body_region
	hurtbox_priority = hb.hurtbox_priority
	collision_layer = hb.collision_layer
	enabled = hb.is_hurtbox_active()

	# Ищем первый активный CollisionShape2D (наиболее частый случай; если несколько — fallback на world physics!)
	var active_cs: CollisionShape2D = null
	var active_shape_count: int = 0
	for ch in hb.get_children():
		if ch is CollisionShape2D:
			var cs := ch as CollisionShape2D
			if not cs.disabled and cs.shape != null:
				active_shape_count += 1
				if active_cs == null:
					active_cs = cs

	if active_cs == null or active_shape_count != 1:
		shape_ref = active_cs.shape if active_cs != null else null
		shape_kind = ShapeKind.UNSUPPORTED
		shape_instance_id = shape_ref.get_instance_id() if shape_ref != null else 0
		curr_transform = hb.global_transform
	else:
		shape_ref = active_cs.shape
		shape_instance_id = shape_ref.get_instance_id()
		curr_transform = active_cs.global_transform
		_extract_shape_params(shape_ref)

	var par: Node = hb.get_parent()
	parent_instance_id = par.get_instance_id() if par != null else 0
	curr_scale = curr_transform.get_scale()
	curr_bounds = hb.get_world_bounds()

	# Обнаружение разрывов движения (§11: телепорт, появление, смена формы/родителя/масштаба, принудительная поза!)
	# Используем монотонный счётчик `discontinuity_seq` на PFHurtbox2D, чтобы несколько наблюдателей не крали флаг друг у друга!
	var hb_seq: int = hb.discontinuity_seq
	var hb_flag_disc: bool = has_previous and (hb_seq != _last_seen_discontinuity_seq)
	_last_seen_discontinuity_seq = hb_seq
	var disc: bool = explicit_discontinuity or hb_flag_disc or (not prev_was_enabled)
	var disc_r: String = reason
	if not prev_was_enabled:
		disc_r = "newly_active"
	elif hb_flag_disc and disc_r == "":
		disc_r = hb.last_discontinuity_reason if hb.last_discontinuity_reason != "" else "hurtbox_discontinuity"
	elif prev_shape_id != 0 and prev_shape_id != shape_instance_id:
		disc = true
		disc_r = "shape_changed"
	elif prev_parent_id != 0 and prev_parent_id != parent_instance_id:
		disc = true
		disc_r = "parent_changed"
	elif prev_sc_old.distance_to(curr_scale) > SCALE_DISCONTINUITY_EPS:
		disc = true
		disc_r = "scale_changed"
	elif (prev_sc_old.x * curr_scale.x) < 0.0 or (prev_sc_old.y * curr_scale.y) < 0.0:
		disc = true
		disc_r = "mirror_flip"
	elif prev_xf_old.origin.distance_to(curr_transform.origin) > DEFAULT_TELEPORT_GUARD_PX:
		disc = true
		disc_r = "teleport_distance_guard"

	discontinuity = disc
	discontinuity_reason = disc_r
	if disc or not has_previous:
		prev_transform = curr_transform
		prev_bounds = curr_bounds
		prev_scale = curr_scale
	else:
		prev_transform = prev_xf_old
		prev_bounds = prev_bounds_old
		prev_scale = prev_sc_old

	has_previous = true
	simulation_tick = tick


func _extract_shape_params(sh: Shape2D) -> void:
	if sh is CircleShape2D:
		shape_kind = ShapeKind.CIRCLE
		circle_radius = maxf(0.1, (sh as CircleShape2D).radius)
	elif sh is CapsuleShape2D:
		shape_kind = ShapeKind.CAPSULE
		var c := sh as CapsuleShape2D
		capsule_radius = maxf(0.1, c.radius)
		capsule_half_seg = maxf(0.0, (c.height - c.radius * 2.0) * 0.5)
	elif sh is RectangleShape2D:
		shape_kind = ShapeKind.RECTANGLE
		rect_half_extents = (sh as RectangleShape2D).size * 0.5
	elif sh is SegmentShape2D:
		shape_kind = ShapeKind.SEGMENT
		var sg := sh as SegmentShape2D
		seg_a = sg.a
		seg_b = sg.b
	else:
		shape_kind = ShapeKind.UNSUPPORTED


func is_valid_for_query() -> bool:
	return enabled and has_previous and hurtbox != null and is_instance_valid(hurtbox) and owner_entity != null and is_instance_valid(owner_entity)


func supports_analytic_relative_motion() -> bool:
	return shape_kind != ShapeKind.UNSUPPORTED


func get_swept_bounds() -> Rect2:
	if discontinuity or not has_previous:
		return curr_bounds
	var merged: Rect2 = prev_bounds.merge(curr_bounds)
	var rot0: float = prev_transform.get_rotation()
	var d_rot: float = absf(angle_difference(rot0, curr_transform.get_rotation()))
	if d_rot <= 0.001 or shape_kind == ShapeKind.CIRCLE:
		return merged
	# Консервативная оценка вращающегося Hurtbox (§3.3): радиус описанной окружности формы вокруг
	# отрезка перемещения центра prev_origin -> curr_origin гарантированно покрывает любую промежуточную дугу (включая 0° -> 180°)!
	var max_r_world: float = _compute_max_local_radius_world()
	if max_r_world > 0.001:
		var p0: Vector2 = prev_transform.origin
		var p1: Vector2 = curr_transform.origin
		var min_x: float = minf(p0.x, p1.x) - max_r_world
		var min_y: float = minf(p0.y, p1.y) - max_r_world
		var max_x: float = maxf(p0.x, p1.x) + max_r_world
		var max_y: float = maxf(p0.y, p1.y) + max_r_world
		var rot_rect := Rect2(Vector2(min_x, min_y), Vector2(maxf(1.0, max_x - min_x), maxf(1.0, max_y - min_y)))
		merged = merged.merge(rot_rect)
	return merged


func _compute_max_local_radius_world() -> float:
	var max_sx: float = maxf(absf(prev_scale.x), absf(curr_scale.x))
	var max_sy: float = maxf(absf(prev_scale.y), absf(curr_scale.y))
	var max_sc: float = maxf(max_sx, max_sy)
	match shape_kind:
		ShapeKind.CIRCLE:
			return circle_radius * max_sc
		ShapeKind.CAPSULE:
			return (capsule_half_seg + capsule_radius) * max_sc
		ShapeKind.RECTANGLE:
			return Vector2(rect_half_extents.x * max_sx, rect_half_extents.y * max_sy).length()
		ShapeKind.SEGMENT:
			var ra: float = Vector2(seg_a.x * max_sx, seg_a.y * max_sy).length()
			var rb: float = Vector2(seg_b.x * max_sx, seg_b.y * max_sy).length()
			return maxf(ra, rb)
	# Неподдерживаемая форма: консервативная оценка по полудиагонали локального AABB
	var diag0: float = prev_bounds.size.length() * 0.5
	var diag1: float = curr_bounds.size.length() * 0.5
	return maxf(diag0, diag1)


func get_motion_displacement_px() -> float:
	if discontinuity or not has_previous:
		return 0.0
	var lin: float = prev_transform.origin.distance_to(curr_transform.origin)
	var d_rot: float = absf(angle_difference(prev_transform.get_rotation(), curr_transform.get_rotation()))
	var approx_rad: float = maxf(curr_bounds.size.x, curr_bounds.size.y) * 0.5
	return lin + approx_rad * d_rot


func get_transform_at(t: float) -> Transform2D:
	if discontinuity or not has_previous:
		return curr_transform
	var tc: float = clampf(t, 0.0, 1.0)
	var pos: Vector2 = prev_transform.origin.lerp(curr_transform.origin, tc)
	var rot0: float = prev_transform.get_rotation()
	var drot: float = angle_difference(rot0, curr_transform.get_rotation())
	var sc: Vector2 = prev_scale.lerp(curr_scale, tc)
	return Transform2D(rot0 + drot * tc, sc, 0.0, pos)


## Математическая проверка пересечения капсулы оружия (seg_a -> seg_b, radius_px) с Hurtbox(t) в момент t in [0..1] (§9).
## НЕ изменяет состояние PhysicsServer2D!
func intersect_capsule_at_time(w_a: Vector2, w_b: Vector2, w_radius: float, t: float) -> Dictionary:
	if not is_valid_for_query() or shape_kind == ShapeKind.UNSUPPORTED:
		return {"hit": false}

	var xf: Transform2D = get_transform_at(t)
	var sc_abs := Vector2(absf(curr_scale.x), absf(curr_scale.y))
	var max_sc: float = maxf(sc_abs.x, sc_abs.y)

	match shape_kind:
		ShapeKind.CIRCLE:
			var c_world: Vector2 = xf.origin
			var cr: float = circle_radius * max_sc
			var closest: Vector2 = Geometry2D.get_closest_point_to_segment(c_world, w_a, w_b)
			var delta: Vector2 = closest - c_world
			var dist_sq: float = delta.length_squared()
			var sum_r: float = w_radius + cr
			if dist_sq <= sum_r * sum_r:
				var nrm: Vector2 = delta.normalized() if dist_sq > 0.000001 else Vector2.UP
				return {"hit": true, "contact_position": closest, "contact_normal": nrm}
			return {"hit": false}

		ShapeKind.CAPSULE:
			# В Godot CapsuleShape2D вытянута вдоль локальной оси Y: (0, -half_seg) .. (0, +half_seg)
			var h_a: Vector2 = xf * Vector2(0.0, -capsule_half_seg)
			var h_b: Vector2 = xf * Vector2(0.0, capsule_half_seg)
			var hr: float = capsule_radius * max_sc
			var pair: PackedVector2Array = Geometry2D.get_closest_points_between_segments(w_a, w_b, h_a, h_b)
			var pw: Vector2 = pair[0]
			var ph: Vector2 = pair[1]
			var delta_c: Vector2 = pw - ph
			var sum_rc: float = w_radius + hr
			if delta_c.length_squared() <= sum_rc * sum_rc:
				var nrm_c: Vector2 = delta_c.normalized() if delta_c.length_squared() > 0.000001 else Vector2.UP
				return {"hit": true, "contact_position": (pw + ph) * 0.5, "contact_normal": nrm_c}
			return {"hit": false}

		ShapeKind.SEGMENT:
			var s_a: Vector2 = xf * seg_a
			var s_b: Vector2 = xf * seg_b
			var pair_s: PackedVector2Array = Geometry2D.get_closest_points_between_segments(w_a, w_b, s_a, s_b)
			var pws: Vector2 = pair_s[0]
			var phs: Vector2 = pair_s[1]
			var delta_s: Vector2 = pws - phs
			if delta_s.length_squared() <= w_radius * w_radius:
				var nrm_s: Vector2 = delta_s.normalized() if delta_s.length_squared() > 0.000001 else Vector2.UP
				return {"hit": true, "contact_position": phs, "contact_normal": nrm_s}
			return {"hit": false}

		ShapeKind.RECTANGLE:
			# Переводим сегмент оружия в локальные координаты ориентированного прямоугольника Hurtbox(t)!
			var inv_xf: Transform2D = xf.affine_inverse()
			var la: Vector2 = inv_xf * w_a
			var lb: Vector2 = inv_xf * w_b
			# Учитываем масштаб (если равномерный, локальный радиус = w_radius / scale; для безопасности берём по min scale)
			var min_sc: float = maxf(0.01, minf(sc_abs.x, sc_abs.y))
			var local_r: float = w_radius / min_sc
			var hit_rect: Dictionary = _intersect_segment_capsule_with_local_aabb(la, lb, local_r, rect_half_extents)
			if bool(hit_rect["hit"]):
				var c_local: Vector2 = hit_rect["contact_local"] as Vector2
				var n_local: Vector2 = hit_rect["normal_local"] as Vector2
				var c_world: Vector2 = xf * c_local
				var n_world: Vector2 = (xf.basis_xform(n_local)).normalized()
				return {"hit": true, "contact_position": c_world, "contact_normal": n_world}
			return {"hit": false}

	return {"hit": false}


## Точная проверка пересечения 2D-капсулы (la->lb, r) с осевым прямоугольником [-ext, +ext].
static func _intersect_segment_capsule_with_local_aabb(la: Vector2, lb: Vector2, r: float, ext: Vector2) -> Dictionary:
	# 1. Быстрая проверка: пересекает ли сам отрезок la->lb прямоугольник [-ext, +ext] (Slab test!)
	var slab_hit: Dictionary = _segment_intersects_aabb(la, lb, -ext, ext)
	if bool(slab_hit["hit"]):
		var pt: Vector2 = slab_hit["point"] as Vector2
		var nrm: Vector2 = slab_hit["normal"] as Vector2
		return {"hit": true, "contact_local": pt, "normal_local": nrm}

	# 2. Проверяем кратчайшее расстояние от отрезка la->lb до 4 рёбер и концов отрезка до прямоугольника
	var best_dist_sq: float = INF
	var best_seg_p: Vector2 = la
	var best_box_p: Vector2 = Vector2.ZERO

	# Концы отрезка к AABB
	for ep in [la, lb]:
		var clamped := Vector2(clampf(ep.x, -ext.x, ext.x), clampf(ep.y, -ext.y, ext.y))
		var d2: float = ep.distance_squared_to(clamped)
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_seg_p = ep
			best_box_p = clamped

	# 4 ребра AABB к отрезку la->lb
	var c0 := Vector2(-ext.x, -ext.y)
	var c1 := Vector2(ext.x, -ext.y)
	var c2 := Vector2(ext.x, ext.y)
	var c3 := Vector2(-ext.x, ext.y)
	var edges := [[c0, c1], [c1, c2], [c2, c3], [c3, c0]]
	for ed in edges:
		var pr: PackedVector2Array = Geometry2D.get_closest_points_between_segments(la, lb, ed[0] as Vector2, ed[1] as Vector2)
		var d2e: float = pr[0].distance_squared_to(pr[1])
		if d2e < best_dist_sq:
			best_dist_sq = d2e
			best_seg_p = pr[0]
			best_box_p = pr[1]

	if best_dist_sq <= r * r + 0.0001:
		var diff: Vector2 = best_seg_p - best_box_p
		var nrm_out: Vector2 = diff.normalized() if diff.length_squared() > 0.000001 else Vector2.UP
		return {"hit": true, "contact_local": (best_seg_p + best_box_p) * 0.5, "normal_local": nrm_out}
	return {"hit": false}


static func _segment_intersects_aabb(p0: Vector2, p1: Vector2, bmin: Vector2, bmax: Vector2) -> Dictionary:
	var d: Vector2 = p1 - p0
	var tmin: float = 0.0
	var tmax: float = 1.0
	var hit_nrm: Vector2 = Vector2.UP

	# X slab
	if absf(d.x) < 0.000001:
		if p0.x < bmin.x or p0.x > bmax.x:
			return {"hit": false}
	else:
		var inv_x: float = 1.0 / d.x
		var tx1: float = (bmin.x - p0.x) * inv_x
		var tx2: float = (bmax.x - p0.x) * inv_x
		var nx: float = -1.0
		if tx1 > tx2:
			var tmp: float = tx1
			tx1 = tx2
			tx2 = tmp
			nx = 1.0
		if tx1 > tmin:
			tmin = tx1
			hit_nrm = Vector2(nx, 0.0)
		tmax = minf(tmax, tx2)
		if tmin > tmax:
			return {"hit": false}

	# Y slab
	if absf(d.y) < 0.000001:
		if p0.y < bmin.y or p0.y > bmax.y:
			return {"hit": false}
	else:
		var inv_y: float = 1.0 / d.y
		var ty1: float = (bmin.y - p0.y) * inv_y
		var ty2: float = (bmax.y - p0.y) * inv_y
		var ny: float = -1.0
		if ty1 > ty2:
			var tmpy: float = ty1
			ty1 = ty2
			ty2 = tmpy
			ny = 1.0
		if ty1 > tmin:
			tmin = ty1
			hit_nrm = Vector2(0.0, ny)
		tmax = minf(tmax, ty2)
		if tmin > tmax:
			return {"hit": false}

	return {"hit": true, "point": p0 + d * tmin, "normal": hit_nrm}
