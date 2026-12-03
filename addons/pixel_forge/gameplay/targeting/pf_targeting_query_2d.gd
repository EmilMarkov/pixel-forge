@tool
class_name PFTargetingQuery2D
extends Resource
## Декларативный 2D-поиск целей через реальную физику Godot 2D (Pixel Forge v5.0).
##
## Поддерживает:
## - Самонаведение (SELF), явные цели (EXPLICIT), мировую точку (WORLD_POSITION),
##   ближайшую цель (NEAREST), круг (RADIUS), прямоугольник (RECT), конус (CONE),
##   линию (LINE), луч (RAYCAST), Area2D (AREA_OVERLAP), направленный прямоугольник (DIRECTIONAL).
## - Реальные запросы PhysicsDirectSpaceState2D + проверку Line of Sight (стены/препятствия).
## - Дедупликацию нескольких CollisionShape2D одного актора по entity instance_id.
## - Фильтрацию по тегам, команде, наличию ASC и пользовательскому Callable.
## - Детерминированную сортировку с tie-break по instance_id.

enum QueryShape {
	SELF = 0,
	EXPLICIT = 1,
	WORLD_POSITION = 2,
	NEAREST = 3,
	RADIUS = 4,
	RECT = 5,
	CONE = 6,
	LINE = 7,
	RAYCAST = 8,
	AREA_OVERLAP = 9,
	DIRECTIONAL = 10,
}

enum SortPolicy {
	NEAREST = 0,
	FARTHEST = 1,
	LOWEST_HEALTH = 2,
	HIGHEST_HEALTH = 3,
	ANGLE_TO_AIM = 4,
}

enum TeamPolicy {
	ANY = 0,
	ALLIES_ONLY = 1,
	ENEMIES_ONLY = 2,
	NEUTRAL_ONLY = 3,
}

const SHAPE_NAMES: Array[String] = [
	"SELF", "EXPLICIT", "WORLD_POSITION", "NEAREST", "RADIUS",
	"RECT", "CONE", "LINE", "RAYCAST", "AREA_OVERLAP", "DIRECTIONAL"
]

@export var query_name: String = ""
@export var shape: QueryShape = QueryShape.RADIUS
@export_range(0.0, 2000.0, 1.0) var range_px: float = 48.0
@export_range(0.0, 2000.0, 1.0) var radius_px: float = 36.0
@export var rect_size_px: Vector2 = Vector2(48.0, 28.0)
@export_range(1.0, 180.0, 1.0) var cone_half_angle_deg: float = 45.0
@export_range(1.0, 256.0, 1.0) var line_width_px: float = 12.0
@export var origin_offset_px: Vector2 = Vector2.ZERO
@export var flip_offset_with_aim: bool = true
@export var socket_name: String = ""

@export_group("Physics & Line of Sight")
@export_flags_2d_physics var collision_mask: int = 0xFFFFFFFF
@export var collide_with_bodies: bool = true
@export var collide_with_areas: bool = true
@export var require_line_of_sight: bool = false
@export_flags_2d_physics var los_collision_mask: int = 1
@export_range(8, 256, 1) var max_physics_results: int = 64

@export_group("Filtering & Sorting")
@export var include_self: bool = false
@export var require_asc: bool = false
@export_range(0, 128, 1) var max_targets: int = 8
@export_range(0.0, 4000.0, 1.0) var max_distance_px: float = 0.0
@export var required_tags: PackedStringArray = PackedStringArray()
@export var blocked_tags: PackedStringArray = PackedStringArray()
@export var tag_query: PFGameplayTagQuery = null
@export var team_policy: TeamPolicy = TeamPolicy.ANY
@export var sort_policy: SortPolicy = SortPolicy.NEAREST


static func resolve_asc_for_node(node: Node) -> Node:
	if node == null or not is_instance_valid(node):
		return null
	if node.has_method("try_activate_ability") and node.has_method("get_attribute_value"):
		return node
	var direct_prop: Variant = node.get("ability_system")
	if direct_prop is Node and is_instance_valid(direct_prop) and (direct_prop as Node).has_method("try_activate_ability"):
		return direct_prop as Node
	for ch in node.get_children():
		if ch.has_method("try_activate_ability") and ch.has_method("get_attribute_value"):
			return ch
	var parent: Node = node.get_parent()
	if parent != null and is_instance_valid(parent):
		var p_prop: Variant = parent.get("ability_system")
		if p_prop is Node and is_instance_valid(p_prop) and (p_prop as Node).has_method("try_activate_ability"):
			return p_prop as Node
		for ch in parent.get_children():
			if ch.has_method("try_activate_ability") and ch.has_method("get_attribute_value"):
				return ch
	return null


static func resolve_entity_root(collider: Object) -> Node:
	if not is_instance_valid(collider) or not (collider is Node):
		return null
	var n: Node = collider as Node
	# Если столкнулись с дочерним Area2D/Hitbox, поднимаемся к родительскому актору с ASC или телу
	if n.has_method("try_activate_ability"):
		return n.get_parent() if n.get_parent() != null else n
	if n.get("ability_system") != null:
		return n
	for ch in n.get_children():
		if ch.has_method("try_activate_ability"):
			return n
	var p: Node = n.get_parent()
	if p != null and is_instance_valid(p):
		if p.get("ability_system") != null:
			return p
		for ch in p.get_children():
			if ch.has_method("try_activate_ability"):
				return p
		if p is CharacterBody2D or p is RigidBody2D or p is StaticBody2D:
			return p
	return n


static func collect_exclude_rids(nodes: Array) -> Array[RID]:
	var rids: Array[RID] = []
	for item in nodes:
		if not is_instance_valid(item) or not (item is Node):
			continue
		var n: Node = item as Node
		if n is CollisionObject2D:
			rids.append((n as CollisionObject2D).get_rid())
		for ch in n.get_children():
			if ch is CollisionObject2D:
				rids.append((ch as CollisionObject2D).get_rid())
	return rids


static func _get_node_world_pos(node: Node) -> Vector2:
	if node is Node2D:
		return (node as Node2D).global_position
	return Vector2.ZERO


static func _infer_aim_direction(source_node: Node) -> Vector2:
	if source_node == null or not is_instance_valid(source_node):
		return Vector2.RIGHT
	var fl: Variant = source_node.get("facing_left")
	if fl is bool:
		return Vector2.LEFT if bool(fl) else Vector2.RIGHT
	var fd: Variant = source_node.get("facing_dir")
	if fd is float or fd is int:
		return Vector2.LEFT if float(fd) < 0.0 else Vector2.RIGHT
	if source_node is Node2D:
		var sx: float = (source_node as Node2D).scale.x
		if sx < 0.0:
			return Vector2.LEFT
	return Vector2.RIGHT


func execute(source_node: Node, source_asc: Node = null, overrides: Dictionary = {}) -> PFTargetData2D:
	var td := PFTargetData2D.new()
	td.query_shape_name = SHAPE_NAMES[clampi(int(shape), 0, SHAPE_NAMES.size() - 1)]

	var eff_src_asc: Node = source_asc if (source_asc != null and is_instance_valid(source_asc)) else resolve_asc_for_node(source_node)
	var aim_dir: Vector2 = _infer_aim_direction(source_node)
	if overrides.has("direction") and overrides["direction"] is Vector2:
		var ov_d: Vector2 = overrides["direction"] as Vector2
		if ov_d.length_squared() > 0.0001:
			aim_dir = ov_d.normalized()
	td.aim_direction = aim_dir

	var origin: Vector2 = _get_node_world_pos(source_node)
	if overrides.has("origin") and overrides["origin"] is Vector2:
		origin = overrides["origin"] as Vector2
	else:
		var used_socket: bool = false
		if socket_name != "" and eff_src_asc != null and eff_src_asc.has_method("get_socket_world_position"):
			var s_res: Dictionary = eff_src_asc.call("get_socket_world_position", socket_name, false) as Dictionary
			if bool(s_res.get("found", false)):
				origin = s_res["world_pos"] as Vector2
				used_socket = true
		if not used_socket and origin_offset_px != Vector2.ZERO:
			var off: Vector2 = origin_offset_px
			if flip_offset_with_aim and aim_dir.x < 0.0:
				off.x = -off.x
			origin += off
	td.origin_position = origin

	# Быстрые не-физические режимы
	if shape == QueryShape.SELF:
		if source_node != null and is_instance_valid(source_node):
			var pos: Vector2 = _get_node_world_pos(source_node)
			if _passes_filters(source_node, eff_src_asc, source_node, eff_src_asc, overrides, true):
				td.add_entry(source_node, eff_src_asc, pos, pos, Vector2.UP, 0.0, aim_dir)
		return td

	if shape == QueryShape.WORLD_POSITION:
		var pt: Vector2 = (overrides["target_point"] as Vector2) if (overrides.has("target_point") and overrides["target_point"] is Vector2) else (origin + aim_dir * range_px)
		td.has_target_point = true
		td.target_point = pt
		if radius_px <= 0.001:
			return td
		origin = pt

	var space: PhysicsDirectSpaceState2D = null
	if source_node is Node2D and source_node.is_inside_tree():
		var w2d: World2D = (source_node as Node2D).get_world_2d()
		if w2d != null:
			space = w2d.direct_space_state
	elif overrides.has("world_2d") and overrides["world_2d"] is World2D:
		space = (overrides["world_2d"] as World2D).direct_space_state

	var extra_exclude: Array = overrides.get("exclude_nodes", []) as Array
	var excl_nodes: Array = extra_exclude.duplicate()
	if not include_self and source_node != null:
		excl_nodes.append(source_node)
	var exclude_rids: Array[RID] = collect_exclude_rids(excl_nodes)

	# Сырые кандидаты: entity_id -> {entity, asc, world_pos, hit_pos, hit_normal, dist}
	var dedup: Dictionary = {}

	if shape == QueryShape.EXPLICIT:
		var explicit_list: Array = overrides.get("explicit_targets", []) as Array
		for item in explicit_list:
			if not (item is Node) or not is_instance_valid(item):
				continue
			var n: Node = item as Node
			var p: Vector2 = _get_node_world_pos(n)
			_consider_candidate(dedup, n, p, Vector2.UP, origin, aim_dir, source_node, eff_src_asc, space, overrides)

	elif shape == QueryShape.AREA_OVERLAP:
		var area_v: Variant = overrides.get("area", null)
		if area_v is Area2D and is_instance_valid(area_v):
			var area: Area2D = area_v as Area2D
			for b in area.get_overlapping_bodies():
				var ent: Node = resolve_entity_root(b)
				if ent != null:
					_consider_candidate(dedup, ent, _get_node_world_pos(ent), Vector2.UP, origin, aim_dir, source_node, eff_src_asc, space, overrides)
			for a in area.get_overlapping_areas():
				var ent2: Node = resolve_entity_root(a)
				if ent2 != null:
					_consider_candidate(dedup, ent2, _get_node_world_pos(ent2), Vector2.UP, origin, aim_dir, source_node, eff_src_asc, space, overrides)

	elif shape == QueryShape.RAYCAST and space != null:
		var ray_end: Vector2 = origin + aim_dir * maxf(1.0, range_px)
		var rp := PhysicsRayQueryParameters2D.create(origin, ray_end, collision_mask, exclude_rids)
		rp.collide_with_bodies = collide_with_bodies
		rp.collide_with_areas = collide_with_areas
		var hit: Dictionary = space.intersect_ray(rp)
		if not hit.is_empty():
			var hit_pos: Vector2 = hit.get("position", ray_end) as Vector2
			var hit_nrm: Vector2 = hit.get("normal", Vector2.UP) as Vector2
			td.has_target_point = true
			td.target_point = hit_pos
			var ent: Node = resolve_entity_root(hit.get("collider", null))
			if ent != null:
				_consider_candidate(dedup, ent, hit_pos, hit_nrm, origin, aim_dir, source_node, eff_src_asc, space, overrides)
		else:
			td.has_target_point = true
			td.target_point = ray_end

	elif space != null:
		var sq := PhysicsShapeQueryParameters2D.new()
		sq.collision_mask = collision_mask
		sq.collide_with_bodies = collide_with_bodies
		sq.collide_with_areas = collide_with_areas
		sq.exclude = exclude_rids

		match shape:
			QueryShape.RADIUS, QueryShape.NEAREST, QueryShape.CONE, QueryShape.WORLD_POSITION:
				var c_shape := CircleShape2D.new()
				var rad: float = maxf(1.0, radius_px if radius_px > 0.0 else range_px)
				if shape == QueryShape.CONE:
					rad = maxf(1.0, range_px)
				c_shape.radius = rad
				sq.shape = c_shape
				sq.transform = Transform2D(0.0, origin)
			QueryShape.RECT:
				var r_shape := RectangleShape2D.new()
				r_shape.size = Vector2(maxf(2.0, rect_size_px.x), maxf(2.0, rect_size_px.y))
				sq.shape = r_shape
				sq.transform = Transform2D(0.0, origin)
			QueryShape.DIRECTIONAL:
				var d_shape := RectangleShape2D.new()
				var len_x: float = maxf(2.0, range_px if range_px > 0.0 else rect_size_px.x)
				var thick_y: float = maxf(2.0, rect_size_px.y)
				d_shape.size = Vector2(len_x, thick_y)
				var center: Vector2 = origin + aim_dir * (len_x * 0.5)
				sq.shape = d_shape
				sq.transform = Transform2D(aim_dir.angle(), center)
			QueryShape.LINE:
				var l_shape := RectangleShape2D.new()
				var l_len: float = maxf(2.0, range_px)
				l_shape.size = Vector2(l_len, maxf(2.0, line_width_px))
				var l_center: Vector2 = origin + aim_dir * (l_len * 0.5)
				sq.shape = l_shape
				sq.transform = Transform2D(aim_dir.angle(), l_center)

		var raw_hits: Array[Dictionary] = space.intersect_shape(sq, max_physics_results)
		for h in raw_hits:
			var col: Object = h.get("collider", null)
			var ent: Node = resolve_entity_root(col)
			if ent == null:
				continue
			var pos: Vector2 = _get_node_world_pos(ent)
			if shape == QueryShape.CONE:
				var to_t: Vector2 = pos - origin
				if to_t.length_squared() > 0.001:
					var ang_deg: float = rad_to_deg(absf(aim_dir.angle_to(to_t.normalized())))
					if ang_deg > cone_half_angle_deg:
						continue
			_consider_candidate(dedup, ent, pos, Vector2.UP, origin, aim_dir, source_node, eff_src_asc, space, overrides)

	# Опциональные явные кандидаты (для headless / не-физических тестов или сценариев без тел)
	if overrides.has("candidate_nodes") and overrides["candidate_nodes"] is Array:
		for c_item in (overrides["candidate_nodes"] as Array):
			if not (c_item is Node) or not is_instance_valid(c_item):
				continue
			var cn: Node = c_item as Node
			var cpos: Vector2 = _get_node_world_pos(cn)
			if not _point_inside_analytical_shape(cpos, origin, aim_dir):
				continue
			_consider_candidate(dedup, cn, cpos, Vector2.UP, origin, aim_dir, source_node, eff_src_asc, space, overrides)

	# Детерминированная сортировка кандидатов
	var arr: Array[Dictionary] = []
	for k in dedup.keys():
		arr.append(dedup[k] as Dictionary)

	arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: float = _sort_metric(a, aim_dir)
		var sb: float = _sort_metric(b, aim_dir)
		if absf(sa - sb) > 0.0001:
			return sa < sb
		return int(a["entity_id"]) < int(b["entity_id"])
	)

	var limit: int = 1 if shape == QueryShape.NEAREST else max_targets
	if limit > 0 and arr.size() > limit:
		arr.resize(limit)

	for item in arr:
		td.entries.append(item)
	return td


func _point_inside_analytical_shape(pt: Vector2, origin: Vector2, aim_dir: Vector2) -> bool:
	var rel: Vector2 = pt - origin
	match shape:
		QueryShape.RADIUS, QueryShape.NEAREST, QueryShape.WORLD_POSITION:
			var rad: float = maxf(1.0, radius_px if radius_px > 0.0 else range_px)
			return rel.length() <= rad + 0.001
		QueryShape.CONE:
			if rel.length() > maxf(1.0, range_px) + 0.001:
				return false
			if rel.length_squared() <= 0.001:
				return true
			return rad_to_deg(absf(aim_dir.angle_to(rel.normalized()))) <= cone_half_angle_deg
		QueryShape.RECT:
			return absf(rel.x) <= rect_size_px.x * 0.5 + 0.001 and absf(rel.y) <= rect_size_px.y * 0.5 + 0.001
		QueryShape.DIRECTIONAL:
			var forward: float = rel.dot(aim_dir)
			var perp: float = absf(rel.cross(aim_dir))
			var len_x: float = maxf(2.0, range_px if range_px > 0.0 else rect_size_px.x)
			return forward >= -0.001 and forward <= len_x + 0.001 and perp <= rect_size_px.y * 0.5 + 0.001
		QueryShape.LINE:
			var f2: float = rel.dot(aim_dir)
			var p2: float = absf(rel.cross(aim_dir))
			return f2 >= -0.001 and f2 <= maxf(2.0, range_px) + 0.001 and p2 <= line_width_px * 0.5 + 0.001
	return true


func _consider_candidate(
	dedup: Dictionary,
	entity: Node,
	hit_pos: Vector2,
	hit_normal: Vector2,
	origin: Vector2,
	aim_dir: Vector2,
	source_node: Node,
	source_asc: Node,
	space: PhysicsDirectSpaceState2D,
	overrides: Dictionary
) -> void:
	if entity == null or not is_instance_valid(entity):
		return
	if not include_self and source_node != null and entity == source_node:
		return

	var eid: int = entity.get_instance_id()
	var wpos: Vector2 = _get_node_world_pos(entity)
	var dist: float = origin.distance_to(wpos)
	if max_distance_px > 0.0 and dist > max_distance_px:
		return

	var target_asc: Node = resolve_asc_for_node(entity)
	if not _passes_filters(entity, target_asc, source_node, source_asc, overrides, false):
		return

	# Проверка Line of Sight через реальный PhysicsRayQueryParameters2D
	if require_line_of_sight and space != null and dist > 1.0:
		var los_exclude: Array[RID] = collect_exclude_rids([source_node, entity])
		var los_ray := PhysicsRayQueryParameters2D.create(origin, wpos, los_collision_mask, los_exclude)
		los_ray.collide_with_bodies = true
		los_ray.collide_with_areas = false
		var blocker: Dictionary = space.intersect_ray(los_ray)
		if not blocker.is_empty():
			return

	var dir: Vector2 = (wpos - origin).normalized() if dist > 0.001 else aim_dir
	var entry: Dictionary = {
		"entity": entity,
		"entity_id": eid,
		"asc": target_asc,
		"world_position": wpos,
		"hit_position": hit_pos,
		"hit_normal": hit_normal,
		"distance": dist,
		"direction": dir,
	}

	if overrides.has("custom_filter") and overrides["custom_filter"] is Callable:
		var cf: Callable = overrides["custom_filter"] as Callable
		if cf.is_valid() and not bool(cf.call(entity, target_asc, entry)):
			return

	# Дедупликация по entity_id: если несколько CollisionShape2D одного актора попали в запрос, храним один с минимальным dist
	if dedup.has(eid):
		var prev: Dictionary = dedup[eid] as Dictionary
		if dist < float(prev["distance"]):
			dedup[eid] = entry
	else:
		dedup[eid] = entry


func _passes_filters(
	entity: Node,
	target_asc: Node,
	_source_node: Node,
	source_asc: Node,
	_overrides: Dictionary,
	is_self_query: bool
) -> bool:
	if require_asc and target_asc == null:
		return false

	if not required_tags.is_empty():
		if target_asc == null or not target_asc.has_method("has_all_tags") or not bool(target_asc.call("has_all_tags", required_tags)):
			return false

	if not blocked_tags.is_empty() and target_asc != null and target_asc.has_method("has_any_tag"):
		if bool(target_asc.call("has_any_tag", blocked_tags)):
			return false

	if tag_query != null:
		var t_tags: PFGameplayTagContainer = target_asc.get("tags") as PFGameplayTagContainer if target_asc != null else null
		if not tag_query.matches(t_tags):
			return false

	if team_policy != TeamPolicy.ANY and not is_self_query:
		var src_team: String = _get_team_tag(source_asc)
		var tgt_team: String = _get_team_tag(target_asc)
		match team_policy:
			TeamPolicy.ALLIES_ONLY:
				if src_team == "" or src_team != tgt_team:
					return false
			TeamPolicy.ENEMIES_ONLY:
				if tgt_team == "" or tgt_team == "team.neutral" or (src_team != "" and src_team == tgt_team):
					return false
			TeamPolicy.NEUTRAL_ONLY:
				if tgt_team != "" and tgt_team != "team.neutral":
					return false

	return true


static func _get_team_tag(asc: Node) -> String:
	if asc == null or not is_instance_valid(asc) or not asc.has_method("has_tag"):
		return ""
	if bool(asc.call("has_tag", "team.player")):
		return "team.player"
	if bool(asc.call("has_tag", "team.enemy")):
		return "team.enemy"
	if bool(asc.call("has_tag", "team.neutral")):
		return "team.neutral"
	return ""


func _sort_metric(entry: Dictionary, aim_dir: Vector2) -> float:
	match sort_policy:
		SortPolicy.NEAREST:
			return float(entry.get("distance", 0.0))
		SortPolicy.FARTHEST:
			return -float(entry.get("distance", 0.0))
		SortPolicy.LOWEST_HEALTH:
			var a: Node = entry.get("asc", null) as Node
			return float(a.call("get_attribute_value", "health", 999999.0)) if (a != null and a.has_method("get_attribute_value")) else 999999.0
		SortPolicy.HIGHEST_HEALTH:
			var a2: Node = entry.get("asc", null) as Node
			return -float(a2.call("get_attribute_value", "health", 0.0)) if (a2 != null and a2.has_method("get_attribute_value")) else 0.0
		SortPolicy.ANGLE_TO_AIM:
			var dir: Vector2 = entry.get("direction", aim_dir) as Vector2
			return absf(aim_dir.angle_to(dir))
	return float(entry.get("distance", 0.0))
