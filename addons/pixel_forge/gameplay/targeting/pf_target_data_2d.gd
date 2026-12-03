@tool
class_name PFTargetData2D
extends RefCounted
## Структурированный результат поиска и фильтрации целей в 2D-пространстве (Pixel Forge v5.0).
## Безопасно переживает уничтожение целей между этапами способности через `revalidate()`.

var origin_position: Vector2 = Vector2.ZERO
var aim_direction: Vector2 = Vector2.RIGHT
var has_target_point: bool = false
var target_point: Vector2 = Vector2.ZERO
var query_shape_name: String = ""
## Элементы: { "entity": Node, "entity_id": int, "asc": Node, "world_position": Vector2,
##             "hit_position": Vector2, "hit_normal": Vector2, "distance": float, "direction": Vector2 }
var entries: Array[Dictionary] = []


func is_empty() -> bool:
	return entries.is_empty() and not has_target_point


func has_targets() -> bool:
	return not entries.is_empty()


func get_count() -> int:
	return entries.size()


func get_primary_entry() -> Dictionary:
	if entries.is_empty():
		return {}
	return entries[0]


func get_primary_entity() -> Node:
	if entries.is_empty():
		return null
	var e: Variant = entries[0].get("entity", null)
	return (e as Node) if (is_instance_valid(e) and e is Node) else null


func get_primary_asc() -> Node:
	if entries.is_empty():
		return null
	var a: Variant = entries[0].get("asc", null)
	return (a as Node) if (is_instance_valid(a) and a is Node) else null


func get_primary_position() -> Vector2:
	if not entries.is_empty():
		var e: Node = get_primary_entity()
		if e is Node2D:
			return (e as Node2D).global_position
		return entries[0].get("hit_position", origin_position) as Vector2
	if has_target_point:
		return target_point
	return origin_position


func get_entities() -> Array[Node]:
	var out: Array[Node] = []
	for entry in entries:
		var e: Variant = entry.get("entity", null)
		if is_instance_valid(e) and e is Node:
			out.append(e as Node)
	return out


func get_ascs() -> Array[Node]:
	var out: Array[Node] = []
	for entry in entries:
		var a: Variant = entry.get("asc", null)
		if is_instance_valid(a) and a is Node:
			out.append(a as Node)
	return out


func add_entry(
	entity: Node,
	asc: Node,
	world_pos: Vector2,
	hit_pos: Vector2,
	hit_normal: Vector2,
	dist: float,
	dir: Vector2
) -> void:
	if not is_instance_valid(entity):
		return
	entries.append({
		"entity": entity,
		"entity_id": entity.get_instance_id(),
		"asc": asc if is_instance_valid(asc) else null,
		"world_position": world_pos,
		"hit_position": hit_pos,
		"hit_normal": hit_normal,
		"distance": dist,
		"direction": dir,
	})


## Повторная валидация ранее найденных целей (перед уроном/эффектом):
## удаляет уничтоженные, вышедшие из дерева, мёртвые (state.dead) или ушедшие за пределы max_distance цели.
func revalidate(
	max_distance_px: float = -1.0,
	origin_override: Variant = null,
	required_tags: PackedStringArray = PackedStringArray(),
	blocked_tags: PackedStringArray = PackedStringArray()
) -> int:
	var ref_origin: Vector2 = (origin_override as Vector2) if (origin_override is Vector2) else origin_position
	var valid_entries: Array[Dictionary] = []
	for entry in entries:
		var e: Variant = entry.get("entity", null)
		if not is_instance_valid(e) or not (e is Node):
			continue
		var node: Node = e as Node
		if not node.is_inside_tree():
			continue
		var cur_pos: Vector2 = (node as Node2D).global_position if (node is Node2D) else (entry.get("world_position", Vector2.ZERO) as Vector2)
		var dist: float = ref_origin.distance_to(cur_pos)
		if max_distance_px > 0.0 and dist > max_distance_px:
			continue
		var asc_v: Variant = entry.get("asc", null)
		var asc: Node = (asc_v as Node) if (is_instance_valid(asc_v) and asc_v is Node) else null
		if asc != null:
			if not required_tags.is_empty() and asc.has_method("has_all_tags") and not bool(asc.call("has_all_tags", required_tags)):
				continue
			if not blocked_tags.is_empty() and asc.has_method("has_any_tag") and bool(asc.call("has_any_tag", blocked_tags)):
				continue
		elif not required_tags.is_empty():
			continue
		entry["world_position"] = cur_pos
		entry["distance"] = dist
		entry["direction"] = (cur_pos - ref_origin).normalized() if dist > 0.001 else aim_direction
		valid_entries.append(entry)
	entries = valid_entries
	return entries.size()


func to_debug_dict() -> Dictionary:
	var names: Array[String] = []
	for entry in entries:
		var e: Variant = entry.get("entity", null)
		if e is Node and is_instance_valid(e):
			names.append("%s (%.1fpx)" % [(e as Node).name, float(entry.get("distance", 0.0))])
	return {
		"shape": query_shape_name,
		"origin": origin_position,
		"direction": aim_direction,
		"count": entries.size(),
		"has_target_point": has_target_point,
		"target_point": target_point,
		"targets": names,
	}
