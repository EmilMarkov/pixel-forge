@tool
class_name PFGameplayTagContainer
extends RefCounted
## Иерархический контейнер Gameplay Tags с Reference Counting и Owner Handles (Pixel Forge v5.0).
##
## Основные гарантии:
## - Иерархический и точный поиск в O(1): тег `state.attacking.heavy` совпадёт с `has_tag("state.attacking")`,
##   но НЕ совпадёт с `has_tag_exact("state.attacking")`.
## - Reference Counting + Owner Handles: два эффекта могут одновременно выдать `status.burning`;
##   снятие одного источника не удаляет тег, пока активен второй.
## - Идемпотентное снятие: повторный вызов `remove_tag_handle(h)` безопасен и никогда не уводит счётчик в минус.
## - Состояние полностью обновляется ДО отправки сигналов (`tag_added`, `tag_removed`, `tag_count_changed`, `tags_changed`),
##   что делает контейнер безопасным при повторном входе (reentrancy) из обработчиков сигналов.

signal tag_added(tag: String, new_count: int, source_id: String)
signal tag_removed(tag: String, source_id: String)
signal tag_count_changed(tag: String, old_count: int, new_count: int)
signal tags_changed()

var _exact_counts: Dictionary = {}       # tag: String -> int (> 0)
var _hierarchy_counts: Dictionary = {}   # ancestor_tag: String -> int (> 0)
var _handles: Dictionary = {}            # handle_id: int -> Dictionary
var _owner_handles: Dictionary = {}      # owner_key: String -> Array[int]
var _next_handle: int = 1
var _version: int = 0

var _batch_depth: int = 0
var _deferred_events: Array[Dictionary] = []
var _batch_dirty: bool = false
const MAX_DEFERRED_TAG_EVENTS := 512
var deferred_event_overflows: int = 0


func begin_batch() -> void:
	_batch_depth += 1


func commit_batch() -> void:
	if _batch_depth <= 0:
		return
	_batch_depth -= 1
	if _batch_depth > 0:
		return
	if _deferred_events.is_empty() and not _batch_dirty:
		return
	var events: Array[Dictionary] = _deferred_events.duplicate()
	var had_dirty: bool = _batch_dirty
	_deferred_events.clear()
	_batch_dirty = false
	for ev in events:
		var kind: String = String(ev["kind"])
		var tag: String = String(ev["tag"])
		if kind == "added":
			# Не шлём устаревшее tag_added, если тег успели снять ещё внутри той же транзакции!
			if int(_exact_counts.get(tag, 0)) > 0:
				tag_added.emit(tag, int(ev["new_count"]), String(ev["source_id"]))
		elif kind == "removed":
			# Не шлём ложный tag_removed, если другой источник удерживает или перевыдал тег!
			if int(_exact_counts.get(tag, 0)) == 0:
				tag_removed.emit(tag, String(ev["source_id"]))
		elif kind == "count":
			tag_count_changed.emit(tag, int(ev["old_count"]), int(ev["new_count"]))
	if had_dirty:
		tags_changed.emit()


func get_pending_notification_count() -> int:
	return _deferred_events.size() + (1 if _batch_dirty else 0)


func capture_batch_checkpoint() -> Dictionary:
	return {
		"deferred_count": _deferred_events.size(),
		"batch_dirty": _batch_dirty,
	}


func rollback_batch_checkpoint(cp: Dictionary) -> void:
	if cp.is_empty():
		return
	var def_cnt: int = clampi(int(cp.get("deferred_count", 0)), 0, _deferred_events.size())
	_deferred_events.resize(def_cnt)
	_batch_dirty = bool(cp.get("batch_dirty", false))


func _enqueue_tag_event(ev: Dictionary) -> void:
	if _deferred_events.size() >= MAX_DEFERRED_TAG_EVENTS:
		deferred_event_overflows += 1
		push_warning("PFGameplayTagContainer: deferred tag event limit (%d) exceeded." % MAX_DEFERRED_TAG_EVENTS)
		return
	_deferred_events.append(ev)


static func normalize_tag(raw_tag: String) -> String:
	return raw_tag.strip_edges().to_lower()


static func is_valid_tag(raw_tag: String) -> bool:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return false
	if tag.begins_with(".") or tag.ends_with(".") or tag.find("..") >= 0:
		return false
	var segments: PackedStringArray = tag.split(".")
	for seg in segments:
		if seg.is_empty():
			return false
		for i in seg.length():
			var c: int = seg.unicode_at(i)
			var ok: bool = (
				(c >= 97 and c <= 122)  # a-z
				or (c >= 48 and c <= 57) # 0-9
				or c == 95               # _
				or c == 45               # -
			)
			if not ok:
				return false
	return true


static func get_tag_ancestors(raw_tag: String) -> PackedStringArray:
	var tag: String = normalize_tag(raw_tag)
	var out := PackedStringArray()
	if not is_valid_tag(tag):
		return out
	var parts: PackedStringArray = tag.split(".")
	var acc: String = ""
	for i in parts.size():
		acc = parts[i] if i == 0 else (acc + "." + parts[i])
		out.append(acc)
	return out


static func tag_matches_hierarchy(child_tag: String, parent_tag: String) -> bool:
	var c: String = normalize_tag(child_tag)
	var p: String = normalize_tag(parent_tag)
	if c.is_empty() or p.is_empty():
		return false
	if c == p:
		return true
	return c.begins_with(p + ".")


static func _make_owner_key(owner_handle: Variant) -> String:
	if owner_handle == null:
		return ""
	if owner_handle is Object:
		if is_instance_valid(owner_handle):
			return "obj:%d" % (owner_handle as Object).get_instance_id()
		return "obj:invalid"
	return "%d:%s" % [typeof(owner_handle), str(owner_handle)]


func get_version() -> int:
	return _version


func add_tag(raw_tag: String, source_id: String = "manual") -> int:
	return add_tag_owned(raw_tag, source_id, "manual", null)


func add_tag_owned(
	raw_tag: String,
	source_id: String = "manual",
	source_type: String = "custom",
	owner_handle: Variant = null
) -> int:
	var tag: String = normalize_tag(raw_tag)
	if not is_valid_tag(tag):
		push_warning("PFGameplayTagContainer: invalid tag '%s' ignored." % raw_tag)
		return 0

	var handle: int = _next_handle
	_next_handle += 1

	var owner_key: String = _make_owner_key(owner_handle)
	var ancestors: PackedStringArray = get_tag_ancestors(tag)
	var old_count: int = int(_exact_counts.get(tag, 0))
	var new_count: int = old_count + 1
	_exact_counts[tag] = new_count

	for anc in ancestors:
		_hierarchy_counts[anc] = int(_hierarchy_counts.get(anc, 0)) + 1

	_handles[handle] = {
		"handle": handle,
		"tag": tag,
		"ancestors": ancestors,
		"source_id": source_id,
		"source_type": source_type,
		"owner_key": owner_key,
	}

	if owner_key != "":
		if not _owner_handles.has(owner_key):
			_owner_handles[owner_key] = []
		(_owner_handles[owner_key] as Array).append(handle)

	_version += 1

	# Сигналы отправляются ТОЛЬКО после полной фиксации состояния (или откладываются до конца транзакции).
	if _batch_depth > 0:
		if old_count == 0:
			_enqueue_tag_event({"kind": "added", "tag": tag, "new_count": new_count, "source_id": source_id})
		_enqueue_tag_event({"kind": "count", "tag": tag, "old_count": old_count, "new_count": new_count})
		_batch_dirty = true
		return handle
	if old_count == 0:
		tag_added.emit(tag, new_count, source_id)
	tag_count_changed.emit(tag, old_count, new_count)
	tags_changed.emit()
	return handle


func add_tags_owned(
	tags: PackedStringArray,
	source_id: String = "manual",
	source_type: String = "custom",
	owner_handle: Variant = null
) -> Array[int]:
	var handles: Array[int] = []
	for t in tags:
		var h: int = add_tag_owned(String(t), source_id, source_type, owner_handle)
		if h > 0:
			handles.append(h)
	return handles


func remove_tag_handle(handle: int) -> bool:
	if handle <= 0 or not _handles.has(handle):
		return false

	var rec: Dictionary = _handles[handle] as Dictionary
	_handles.erase(handle)

	var tag: String = String(rec["tag"])
	var source_id: String = String(rec["source_id"])
	var owner_key: String = String(rec["owner_key"])
	var ancestors: PackedStringArray = rec["ancestors"] as PackedStringArray

	if owner_key != "" and _owner_handles.has(owner_key):
		var arr: Array = _owner_handles[owner_key] as Array
		arr.erase(handle)
		if arr.is_empty():
			_owner_handles.erase(owner_key)

	var old_count: int = int(_exact_counts.get(tag, 0))
	var new_count: int = maxi(0, old_count - 1)
	if new_count == 0:
		_exact_counts.erase(tag)
	else:
		_exact_counts[tag] = new_count

	for anc in ancestors:
		var h_cnt: int = int(_hierarchy_counts.get(anc, 0)) - 1
		if h_cnt <= 0:
			_hierarchy_counts.erase(anc)
		else:
			_hierarchy_counts[anc] = h_cnt

	_version += 1

	if _batch_depth > 0:
		if old_count > 0 and new_count == 0:
			_enqueue_tag_event({"kind": "removed", "tag": tag, "source_id": source_id})
		_enqueue_tag_event({"kind": "count", "tag": tag, "old_count": old_count, "new_count": new_count})
		_batch_dirty = true
		return true
	if old_count > 0 and new_count == 0:
		tag_removed.emit(tag, source_id)
	tag_count_changed.emit(tag, old_count, new_count)
	tags_changed.emit()
	return true


func remove_tag_handles(handles: Array) -> int:
	if handles.is_empty():
		return 0
	var removed: int = 0
	var copy_list: Array = handles.duplicate()
	begin_batch()
	for h in copy_list:
		if remove_tag_handle(int(h)):
			removed += 1
	commit_batch()
	return removed


func remove_all_for_owner(owner_handle: Variant) -> int:
	var owner_key: String = _make_owner_key(owner_handle)
	if owner_key == "" or not _owner_handles.has(owner_key):
		return 0
	var handles_copy: Array = (_owner_handles[owner_key] as Array).duplicate()
	return remove_tag_handles(handles_copy)


func remove_all_for_source(source_id: String) -> int:
	var matching: Array[int] = []
	for h in _handles.keys():
		var rec: Dictionary = _handles[h] as Dictionary
		if String(rec["source_id"]) == source_id:
			matching.append(int(h))
	return remove_tag_handles(matching)


func remove_tag_manual(raw_tag: String, source_id: String = "") -> bool:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return false
	for h in _handles.keys():
		var rec: Dictionary = _handles[h] as Dictionary
		if String(rec["tag"]) == tag and (source_id == "" or String(rec["source_id"]) == source_id):
			return remove_tag_handle(int(h))
	return false


func clear_all() -> void:
	if _handles.is_empty():
		return
	var all_h: Array = _handles.keys()
	remove_tag_handles(all_h)


func has_tag(raw_tag: String) -> bool:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return false
	return int(_hierarchy_counts.get(tag, 0)) > 0


func has_tag_exact(raw_tag: String) -> bool:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return false
	return int(_exact_counts.get(tag, 0)) > 0


## Проверяет наличие тега (с иерархией), предоставленного НЕ указанным владельцем (для deferred Commit без самоблокировки, v5.0.1 §19).
func has_tag_from_other_owner(raw_tag: String, excluded_owner_handle: Variant, exact: bool = false) -> bool:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return false
	var excl_key: String = _make_owner_key(excluded_owner_handle)
	for h in _handles.keys():
		var rec: Dictionary = _handles[h] as Dictionary
		if excl_key != "" and String(rec["owner_key"]) == excl_key:
			continue
		var rtag: String = String(rec["tag"])
		var matched: bool = (rtag == tag) if exact else tag_matches_hierarchy(rtag, tag)
		if matched:
			return true
	return false


func get_matching_tags_from_other_owner(query_tags: PackedStringArray, excluded_owner_handle: Variant, exact: bool = false) -> PackedStringArray:
	var matched_tags := PackedStringArray()
	for t in query_tags:
		if has_tag_from_other_owner(String(t), excluded_owner_handle, exact):
			matched_tags.append(normalize_tag(String(t)))
	return matched_tags


func has_any(tags: PackedStringArray, exact: bool = false) -> bool:
	if tags.is_empty():
		return false
	for t in tags:
		var matched: bool = has_tag_exact(String(t)) if exact else has_tag(String(t))
		if matched:
			return true
	return false


func has_all(tags: PackedStringArray, exact: bool = false) -> bool:
	if tags.is_empty():
		return true
	for t in tags:
		var matched: bool = has_tag_exact(String(t)) if exact else has_tag(String(t))
		if not matched:
			return false
	return true


func has_none(tags: PackedStringArray, exact: bool = false) -> bool:
	return not has_any(tags, exact)


func get_missing_tags(required_tags: PackedStringArray, exact: bool = false) -> PackedStringArray:
	var missing := PackedStringArray()
	for t in required_tags:
		var matched: bool = has_tag_exact(String(t)) if exact else has_tag(String(t))
		if not matched:
			missing.append(normalize_tag(String(t)))
	return missing


func get_matching_tags(query_tags: PackedStringArray, exact: bool = false) -> PackedStringArray:
	var matched_tags := PackedStringArray()
	for t in query_tags:
		var matched: bool = has_tag_exact(String(t)) if exact else has_tag(String(t))
		if matched:
			matched_tags.append(normalize_tag(String(t)))
	return matched_tags


func get_tag_count(raw_tag: String, exact: bool = true) -> int:
	var tag: String = normalize_tag(raw_tag)
	if tag.is_empty():
		return 0
	return int(_exact_counts.get(tag, 0)) if exact else int(_hierarchy_counts.get(tag, 0))


func get_all_tags() -> PackedStringArray:
	var keys: Array = _exact_counts.keys()
	keys.sort()
	var out := PackedStringArray()
	for k in keys:
		out.append(String(k))
	return out


func get_active_handle_count() -> int:
	return _handles.size()


func get_tag_owners(raw_tag: String, include_children: bool = false) -> Array[Dictionary]:
	var tag: String = normalize_tag(raw_tag)
	var out: Array[Dictionary] = []
	if tag.is_empty():
		return out
	for h in _handles.keys():
		var rec: Dictionary = _handles[h] as Dictionary
		var rtag: String = String(rec["tag"])
		var ok: bool = (rtag == tag) or (include_children and tag_matches_hierarchy(rtag, tag))
		if ok:
			out.append({
				"handle": int(rec["handle"]),
				"tag": rtag,
				"source_id": String(rec["source_id"]),
				"source_type": String(rec["source_type"]),
				"owner_key": String(rec["owner_key"]),
			})
	return out


func get_all_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for h in _handles.keys():
		var rec: Dictionary = _handles[h] as Dictionary
		out.append({
			"handle": int(rec["handle"]),
			"tag": String(rec["tag"]),
			"source_id": String(rec["source_id"]),
			"source_type": String(rec["source_type"]),
			"owner_key": String(rec["owner_key"]),
		})
	return out


func get_debug_snapshot() -> Dictionary:
	var tag_details: Array[Dictionary] = []
	for t in get_all_tags():
		var owners: Array[Dictionary] = get_tag_owners(String(t), false)
		var src_names: PackedStringArray = PackedStringArray()
		for o in owners:
			src_names.append("%s (%s)" % [String(o["source_id"]), String(o["source_type"])])
		tag_details.append({
			"tag": String(t),
			"count": int(_exact_counts.get(String(t), 0)),
			"sources": src_names,
		})
	return {
		"version": _version,
		"unique_tags": _exact_counts.size(),
		"total_handles": _handles.size(),
		"tags": tag_details,
	}
