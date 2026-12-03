@tool
class_name PFAttributeSet
extends RefCounted
## Изолированное хранилище игровых атрибутов актора с детерминированным конвейером расчёта (Pixel Forge v5.0).
##
## Конвейер расчёта Effective Value:
##   Base Value
##   -> Flat Add (+= mag)
##   -> Percent Add (* (1.0 + sum_pct))
##   -> Multiply (*= mag) / Divide (/= mag, защита от деления на 0)
##   -> Override (детерминированный выбор максимального priority, при равенстве — последний handle)
##   -> Clamp Min / Clamp Max (модификаторы + статические/динамические границы PFAttributeDefinition)
##   -> Final Effective Value (с защитой от NaN/Inf)
##
## Все модификаторы пересчитываются с нуля от Base Value, поэтому повторное добавление и снятие
## любых модификаторов НЕ накапливает ошибку округления.

signal attribute_changed(info: Dictionary)
signal attribute_min_reached(attribute_id: String, value: float, source_id: String)
signal attribute_max_reached(attribute_id: String, value: float, source_id: String)
signal resource_spent(attribute_id: String, amount: float, remaining: float, source_id: String)
signal resource_restored(attribute_id: String, amount: float, current: float, source_id: String)
signal modifier_added(handle: int, attribute_id: String, source_id: String)
signal modifier_removed(handle: int, attribute_id: String, source_id: String)

var _definitions: Dictionary = {}       # attr_id -> PFAttributeDefinition
var _base_values: Dictionary = {}       # attr_id -> float
var _effective_values: Dictionary = {}  # attr_id -> float
var _last_max_values: Dictionary = {}   # attr_id -> float
var _modifiers: Dictionary = {}         # handle: int -> Dictionary
var _attr_modifiers: Dictionary = {}    # attr_id -> Array[int]
var _owner_modifiers: Dictionary = {}   # owner_key: String -> Array[int]
var _eval_order: Array[String] = []
var _dependents: Dictionary = {}        # parent_attr_id -> Array[String]
var _next_handle: int = 1
var _tag_container: PFGameplayTagContainer = null

var _batch_depth: int = 0
var _batch_snapshots: Dictionary = {}   # attr_id -> {old_base, old_eff, source_id}
var _batch_deferred_signals: Array[Dictionary] = []
const MAX_BATCH_DEFERRED_SIGNALS := 512
var batch_signal_overflows: int = 0

var has_dependency_cycle: bool = false
var cycle_attributes: Array[String] = []
var last_error: String = ""


func bind_tag_container(tags: PFGameplayTagContainer) -> void:
	if _tag_container == tags:
		return
	if _tag_container != null and _tag_container.tags_changed.is_connected(_on_tags_changed):
		_tag_container.tags_changed.disconnect(_on_tags_changed)
	_tag_container = tags
	if _tag_container != null:
		_tag_container.tags_changed.connect(_on_tags_changed)
	recalculate_all("tag_bind")


func _on_tags_changed() -> void:
	# Пересчитываем только если есть хотя бы один условный модификатор
	var has_cond: bool = false
	for h in _modifiers.keys():
		var rec: Dictionary = _modifiers[h] as Dictionary
		if not (rec["required_tags"] as PackedStringArray).is_empty() or not (rec["blocked_tags"] as PackedStringArray).is_empty():
			has_cond = true
			break
	if has_cond:
		recalculate_all("tags_changed")


func initialize_from_definitions(defs: Array[PFAttributeDefinition]) -> void:
	_definitions.clear()
	_base_values.clear()
	_effective_values.clear()
	_last_max_values.clear()
	_modifiers.clear()
	_attr_modifiers.clear()
	_owner_modifiers.clear()
	_eval_order.clear()
	_dependents.clear()
	has_dependency_cycle = false
	cycle_attributes.clear()
	last_error = ""

	for d in defs:
		if d == null or d.attribute_id.strip_edges().is_empty():
			continue
		register_definition(d, false)

	_rebuild_dependency_order()
	recalculate_all("init", false)


func register_definition(def: PFAttributeDefinition, rebuild_now: bool = true) -> bool:
	if def == null:
		return false
	var aid: String = def.attribute_id.strip_edges()
	if aid.is_empty():
		return false
	_definitions[aid] = def
	if not _base_values.has(aid):
		var v: float = def.default_value
		if is_nan(v) or is_inf(v):
			v = 0.0
		_base_values[aid] = v
		_effective_values[aid] = v
	if not _attr_modifiers.has(aid):
		_attr_modifiers[aid] = []
	if rebuild_now:
		_rebuild_dependency_order()
		recalculate_all("register_def", false)
	return true


func has_attribute(attr_id: String) -> bool:
	return _definitions.has(attr_id)


func get_attribute_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for aid in _eval_order:
		out.append(aid)
	return out


func get_definition(attr_id: String) -> PFAttributeDefinition:
	return _definitions.get(attr_id, null) as PFAttributeDefinition


func get_base_value(attr_id: String, default_val: float = 0.0) -> float:
	if not _base_values.has(attr_id):
		return default_val
	return float(_base_values[attr_id])


func get_value(attr_id: String, default_val: float = 0.0) -> float:
	if not _effective_values.has(attr_id):
		return default_val
	return float(_effective_values[attr_id])


func get_effective_value(attr_id: String, default_val: float = 0.0) -> float:
	return get_value(attr_id, default_val)


func get_max_value(attr_id: String) -> float:
	var def: PFAttributeDefinition = _definitions.get(attr_id, null) as PFAttributeDefinition
	if def == null:
		return INF
	if def.max_attribute_id != "" and _effective_values.has(def.max_attribute_id):
		return float(_effective_values[def.max_attribute_id])
	if def.use_max_clamp:
		return def.max_value
	return INF


func get_min_value(attr_id: String) -> float:
	var def: PFAttributeDefinition = _definitions.get(attr_id, null) as PFAttributeDefinition
	if def == null:
		return -INF
	if def.min_attribute_id != "" and _effective_values.has(def.min_attribute_id):
		return float(_effective_values[def.min_attribute_id])
	if def.use_min_clamp:
		return def.min_value
	return -INF


## Эффективный нижний предел с учётом активных CLAMP_MIN модификаторов (v5.0.1 §9).
func get_effective_min_value(attr_id: String) -> float:
	var lo: float = get_min_value(attr_id)
	var handles: Array = _attr_modifiers.get(attr_id, []) as Array
	if handles.is_empty():
		return lo
	for h in handles:
		if not _modifiers.has(h):
			continue
		var rec: Dictionary = _modifiers[h] as Dictionary
		if int(rec["operation"]) == PFAttributeModifier.Operation.CLAMP_MIN and _is_modifier_active(rec):
			var mag: float = float(rec["magnitude"])
			lo = maxf(lo, mag) if lo > -INF else mag
	return lo


## Эффективный верхний предел с учётом активных CLAMP_MAX модификаторов (v5.0.1 §9).
func get_effective_max_value(attr_id: String) -> float:
	var hi: float = get_max_value(attr_id)
	var handles: Array = _attr_modifiers.get(attr_id, []) as Array
	if handles.is_empty():
		return hi
	for h in handles:
		if not _modifiers.has(h):
			continue
		var rec: Dictionary = _modifiers[h] as Dictionary
		if int(rec["operation"]) == PFAttributeModifier.Operation.CLAMP_MAX and _is_modifier_active(rec):
			var mag: float = float(rec["magnitude"])
			hi = minf(hi, mag) if hi < INF else mag
	return hi


func _rebuild_dependency_order() -> void:
	_eval_order.clear()
	_dependents.clear()
	has_dependency_cycle = false
	cycle_attributes.clear()

	var all_ids: Array[String] = []
	for k in _definitions.keys():
		all_ids.append(String(k))
	all_ids.sort()

	var in_degree: Dictionary = {}
	for aid in all_ids:
		in_degree[aid] = 0
		_dependents[aid] = []

	for aid in all_ids:
		var def: PFAttributeDefinition = _definitions[aid] as PFAttributeDefinition
		var parents: Array[String] = []
		if def.min_attribute_id != "" and _definitions.has(def.min_attribute_id):
			parents.append(def.min_attribute_id)
		if def.max_attribute_id != "" and _definitions.has(def.max_attribute_id) and not parents.has(def.max_attribute_id):
			parents.append(def.max_attribute_id)
		for p in parents:
			(_dependents[p] as Array).append(aid)
			in_degree[aid] = int(in_degree[aid]) + 1

	var queue: Array[String] = []
	for aid in all_ids:
		if int(in_degree[aid]) == 0:
			queue.append(aid)

	while not queue.is_empty():
		var cur: String = queue.pop_front()
		_eval_order.append(cur)
		for dep in (_dependents[cur] as Array):
			var d_id: String = String(dep)
			in_degree[d_id] = int(in_degree[d_id]) - 1
			if int(in_degree[d_id]) == 0:
				queue.append(d_id)
				queue.sort()

	if _eval_order.size() < all_ids.size():
		has_dependency_cycle = true
		for aid in all_ids:
			if not _eval_order.has(aid):
				cycle_attributes.append(aid)
				_eval_order.append(aid)
		last_error = "Dependency cycle detected among attributes: %s" % str(cycle_attributes)
		push_error("PFAttributeSet: " + last_error)


func begin_batch() -> void:
	_batch_depth += 1


func commit_batch() -> void:
	if _batch_depth <= 0:
		return
	_batch_depth -= 1
	if _batch_depth > 0:
		return
	var snaps: Dictionary = _batch_snapshots.duplicate(true)
	_batch_snapshots.clear()
	var deferred: Array[Dictionary] = _batch_deferred_signals.duplicate()
	_batch_deferred_signals.clear()

	for aid in _eval_order:
		if not snaps.has(aid):
			continue
		var s: Dictionary = snaps[aid] as Dictionary
		_emit_if_changed(
			aid,
			float(s["old_base"]),
			float(s["old_eff"]),
			String(s["source_id"])
		)

	for ev in deferred:
		_dispatch_deferred_signal(ev)


func _queue_or_emit_signal(ev: Dictionary) -> void:
	if _batch_depth > 0:
		if _batch_deferred_signals.size() >= MAX_BATCH_DEFERRED_SIGNALS:
			batch_signal_overflows += 1
			push_warning("PFAttributeSet: deferred batch signal limit (%d) exceeded." % MAX_BATCH_DEFERRED_SIGNALS)
			return
		_batch_deferred_signals.append(ev)
	else:
		_dispatch_deferred_signal(ev)


func _dispatch_deferred_signal(ev: Dictionary) -> void:
	match String(ev.get("kind", "")):
		"resource_spent":
			resource_spent.emit(String(ev["attr"]), float(ev["amount"]), float(ev["remaining"]), String(ev["source_id"]))
		"resource_restored":
			resource_restored.emit(String(ev["attr"]), float(ev["amount"]), float(ev["current"]), String(ev["source_id"]))
		"modifier_added":
			modifier_added.emit(int(ev["handle"]), String(ev["attr"]), String(ev["source_id"]))
		"modifier_removed":
			modifier_removed.emit(int(ev["handle"]), String(ev["attr"]), String(ev["source_id"]))


func get_pending_notification_count() -> int:
	return _batch_snapshots.size() + _batch_deferred_signals.size()


func capture_batch_checkpoint(attr_ids: Array = []) -> Dictionary:
	var bases: Dictionary = {}
	for raw_id in attr_ids:
		var aid: String = String(raw_id)
		if _base_values.has(aid):
			bases[aid] = float(_base_values[aid])
	return {
		"bases": bases,
		"snapshots": _batch_snapshots.duplicate(true),
		"deferred_count": _batch_deferred_signals.size(),
	}


func rollback_batch_checkpoint(cp: Dictionary) -> void:
	if cp.is_empty():
		return
	var bases: Dictionary = cp.get("bases", {}) as Dictionary
	for aid_v in bases.keys():
		var aid: String = String(aid_v)
		if _definitions.has(aid):
			_base_values[aid] = float(bases[aid_v])
			_recalculate_subgraph(aid, "tx_rollback", false)
	_batch_snapshots = (cp.get("snapshots", {}) as Dictionary).duplicate(true)
	var def_cnt: int = clampi(int(cp.get("deferred_count", 0)), 0, _batch_deferred_signals.size())
	_batch_deferred_signals.resize(def_cnt)


func set_base_value(attr_id: String, new_base: float, source_id: String = "manual") -> float:
	if not _definitions.has(attr_id):
		return 0.0
	if is_nan(new_base) or is_inf(new_base):
		push_warning("PFAttributeSet: ignoring NaN/Inf set_base_value on '%s'." % attr_id)
		return get_value(attr_id)

	var def: PFAttributeDefinition = _definitions[attr_id] as PFAttributeDefinition
	var clamped_base: float = _clamp_to_bounds(attr_id, def, new_base)
	var old_base: float = float(_base_values[attr_id])
	var old_eff: float = float(_effective_values[attr_id])
	_record_batch_snapshot(attr_id, old_base, old_eff, source_id)
	_base_values[attr_id] = clamped_base
	_recalculate_subgraph(attr_id, source_id, true)
	return float(_effective_values[attr_id])


func modify_base_value(attr_id: String, delta: float, source_id: String = "manual") -> float:
	if not _definitions.has(attr_id):
		return 0.0
	if is_nan(delta) or is_inf(delta):
		push_warning("PFAttributeSet: ignoring NaN/Inf delta on '%s'." % attr_id)
		return get_value(attr_id)
	var cur: float = float(_base_values[attr_id])
	return set_base_value(attr_id, cur + delta, source_id)


func can_afford(costs: Dictionary) -> Dictionary:
	var missing: Dictionary = {}
	var config_errors: Dictionary = {}
	for k in costs.keys():
		var aid: String = String(k)
		var raw_v: Variant = costs[k]
		if typeof(raw_v) != TYPE_FLOAT and typeof(raw_v) != TYPE_INT:
			config_errors[aid] = "non_numeric_cost"
			continue
		var req: float = float(raw_v)
		if is_nan(req) or is_inf(req) or req < 0.0:
			config_errors[aid] = "invalid_cost_value"
			continue
		if req <= 0.0:
			continue
		if not _definitions.has(aid):
			config_errors[aid] = "undefined_attribute"
			missing[aid] = {"required": req, "available": 0.0, "deficit": req}
			continue
		var def: PFAttributeDefinition = _definitions[aid] as PFAttributeDefinition
		var eps: float = maxf(0.00001, def.precision_epsilon)
		if not def.is_spendable_resource():
			config_errors[aid] = "non_spendable_attribute"
			continue
		var lo: float = get_effective_min_value(aid)
		var hi: float = get_effective_max_value(aid)
		if lo > -INF and hi < INF and lo > hi + eps:
			config_errors[aid] = "inconsistent_bounds"
			continue
		var cur_val: float = float(_effective_values[aid])
		var spendable: float = (cur_val - lo) if lo > -INF else cur_val
		spendable = maxf(0.0, spendable)
		if spendable + eps < req:
			missing[aid] = {
				"required": req,
				"available": spendable,
				"current": cur_val,
				"min_bound": lo,
				"deficit": req - spendable,
			}
	return {
		"ok": missing.is_empty() and config_errors.is_empty(),
		"missing": missing,
		"config_errors": config_errors,
		"has_config_error": not config_errors.is_empty(),
	}


## Атомарное списание нескольких расходуемых ресурсов с точным журналом spent_records и откатом при нехватке (v5.0.1 §§7-10).
func try_spend_resources_ex(costs: Dictionary, source_id: String = "ability", commit_id: int = 0) -> Dictionary:
	var check: Dictionary = can_afford(costs)
	if not bool(check["ok"]):
		return {
			"ok": false,
			"has_config_error": bool(check["has_config_error"]),
			"config_errors": (check["config_errors"] as Dictionary).duplicate(true),
			"missing": (check["missing"] as Dictionary).duplicate(true),
			"spent_records": [],
			"spent_map": {},
			"reason": "invalid_resource_configuration" if bool(check["has_config_error"]) else "insufficient_resources",
		}
	if costs.is_empty():
		return {
			"ok": true,
			"has_config_error": false,
			"config_errors": {},
			"missing": {},
			"spent_records": [],
			"spent_map": {},
			"reason": "",
		}

	# Сохраняем контрольную точку на случай, если взаимозависимые ресурсы/границы вызовут частичную недоплату!
	var snap_base: Dictionary = _base_values.duplicate()
	var snap_eff: Dictionary = _effective_values.duplicate()
	var snap_max: Dictionary = _last_max_values.duplicate()
	var snap_batch: Dictionary = _batch_snapshots.duplicate(true)
	var snap_def_len: int = _batch_deferred_signals.size()

	var sorted_keys: Array = costs.keys()
	sorted_keys.sort()

	begin_batch()
	var spent_records: Array[Dictionary] = []
	var spent_map: Dictionary = {}
	var shortfall_missing: Dictionary = {}
	var failed_atomic: bool = false

	for k in sorted_keys:
		var aid: String = String(k)
		var req: float = float(costs[k])
		if req <= 0.0:
			continue
		var def: PFAttributeDefinition = _definitions[aid] as PFAttributeDefinition
		var eps: float = maxf(0.00001, def.precision_epsilon)
		var prev_val: float = float(_effective_values[aid])
		var lo: float = get_effective_min_value(aid)
		var avail_now: float = maxf(0.0, (prev_val - lo) if lo > -INF else prev_val)
		if avail_now + eps < req:
			shortfall_missing[aid] = {"required": req, "available": avail_now, "current": prev_val, "min_bound": lo, "deficit": req - avail_now}
			failed_atomic = true
			break
		var new_val: float = modify_base_value(aid, -req, source_id)
		var actual_spent: float = prev_val - new_val
		if actual_spent + eps < req:
			shortfall_missing[aid] = {"required": req, "available": actual_spent, "current": prev_val, "min_bound": lo, "deficit": req - actual_spent}
			failed_atomic = true
			break
		spent_records.append({
			"attribute_id": aid,
			"requested_cost": req,
			"actual_spent": actual_spent,
			"previous_value": prev_val,
			"new_value": new_val,
			"commit_id": commit_id,
			"source_id": source_id,
		})
		spent_map[aid] = actual_spent

	if failed_atomic:
		# Полный атомарный откат — ZERO частичного списания и ZERO сигналов!
		_base_values = snap_base
		_effective_values = snap_eff
		_last_max_values = snap_max
		_batch_snapshots = snap_batch
		_batch_deferred_signals.resize(snap_def_len)
		_batch_depth = maxi(0, _batch_depth - 1)
		return {
			"ok": false,
			"has_config_error": false,
			"config_errors": {},
			"missing": shortfall_missing,
			"spent_records": [],
			"spent_map": {},
			"reason": "atomic_spend_shortfall",
		}

	for rec in spent_records:
		_queue_or_emit_signal({
			"kind": "resource_spent",
			"attr": String(rec["attribute_id"]),
			"amount": float(rec["actual_spent"]),
			"remaining": float(rec["new_value"]),
			"source_id": source_id,
		})
	commit_batch()

	return {
		"ok": true,
		"has_config_error": false,
		"config_errors": {},
		"missing": {},
		"spent_records": spent_records,
		"spent_map": spent_map,
		"reason": "",
	}


func try_spend_resources(costs: Dictionary, source_id: String = "ability") -> bool:
	var res: Dictionary = try_spend_resources_ex(costs, source_id, 0)
	return bool(res["ok"])


func restore_resources(amounts: Dictionary, source_id: String = "restore") -> Dictionary:
	var actual_restored: Dictionary = {}
	if amounts.is_empty():
		return actual_restored
	begin_batch()
	var sorted_keys: Array = amounts.keys()
	sorted_keys.sort()
	for k in sorted_keys:
		var aid: String = String(k)
		var raw_v: Variant = amounts[k]
		if typeof(raw_v) != TYPE_FLOAT and typeof(raw_v) != TYPE_INT:
			continue
		var req: float = float(raw_v)
		if is_nan(req) or is_inf(req) or req <= 0.0 or not _definitions.has(aid):
			continue
		var before: float = get_value(aid)
		var after: float = modify_base_value(aid, req, source_id)
		var gained: float = maxf(0.0, after - before)
		actual_restored[aid] = gained
		if gained > 0.00001:
			_queue_or_emit_signal({
				"kind": "resource_restored",
				"attr": aid,
				"amount": gained,
				"current": after,
				"source_id": source_id,
			})
	commit_batch()
	return actual_restored


## Точный возврат ресурсов по фактическим spent_records с учётом текущих ограничений (v5.0.1 §7).
func restore_from_spent_records(spent_records: Array[Dictionary], source_id: String = "refund", ratio: float = 1.0) -> Dictionary:
	var clamped_ratio: float = clampf(ratio, 0.0, 1.0)
	if clamped_ratio <= 0.000001 or spent_records.is_empty():
		return {}
	var amounts: Dictionary = {}
	for rec in spent_records:
		var aid: String = String(rec.get("attribute_id", ""))
		var spent: float = float(rec.get("actual_spent", 0.0)) * clamped_ratio
		if aid != "" and spent > 0.000001:
			amounts[aid] = float(amounts.get(aid, 0.0)) + spent
	return restore_resources(amounts, source_id)


static func _make_owner_key(owner_handle: Variant) -> String:
	if owner_handle == null:
		return ""
	if owner_handle is Object:
		if is_instance_valid(owner_handle):
			return "obj:%d" % (owner_handle as Object).get_instance_id()
		return "obj:invalid"
	return "%d:%s" % [typeof(owner_handle), str(owner_handle)]


func add_modifier(
	mod: PFAttributeModifier,
	source_id: String = "effect",
	owner_handle: Variant = null,
	magnitude_override: Variant = null
) -> int:
	if mod == null:
		return 0
	var aid: String = mod.attribute_id.strip_edges()
	if not _definitions.has(aid):
		return 0
	var def: PFAttributeDefinition = _definitions[aid] as PFAttributeDefinition
	# Защита семантики расходуемых ресурсов (v5.0.1 §8):
	# Прямые не-ограничивающие модификаторы (ADD/PERCENT_ADD/MULTIPLY/DIVIDE/OVERRIDE) запрещены на RESOURCE,
	# чтобы списание/восстановление/refund всегда были математически точны (1:1).
	if def.is_spendable_resource() and mod.operation != PFAttributeModifier.Operation.CLAMP_MIN and mod.operation != PFAttributeModifier.Operation.CLAMP_MAX:
		last_error = "Direct %s modifier rejected on consumable RESOURCE '%s'. Modify its CAPACITY ('%s') or apply an Instant/Periodic effect." % [
			PFAttributeModifier.OPERATION_NAMES[clampi(int(mod.operation), 0, PFAttributeModifier.OPERATION_NAMES.size() - 1)],
			aid,
			def.max_attribute_id if def.max_attribute_id != "" else "max_" + aid
		]
		push_warning("PFAttributeSet: " + last_error)
		return 0
	var mag: float = float(magnitude_override) if magnitude_override != null else mod.magnitude
	if is_nan(mag) or is_inf(mag):
		push_warning("PFAttributeSet: ignoring NaN/Inf modifier on '%s'." % aid)
		return 0
	if mod.operation == PFAttributeModifier.Operation.DIVIDE and absf(mag) <= 0.000001:
		push_warning("PFAttributeSet: ignoring DIVIDE-by-zero modifier on '%s'." % aid)
		return 0

	var handle: int = _next_handle
	_next_handle += 1
	var owner_key: String = _make_owner_key(owner_handle)
	_modifiers[handle] = {
		"handle": handle,
		"attribute_id": aid,
		"operation": mod.operation,
		"magnitude": mag,
		"priority": mod.priority,
		"required_tags": mod.required_tags.duplicate(),
		"blocked_tags": mod.blocked_tags.duplicate(),
		"source_id": source_id,
		"owner_key": owner_key,
	}
	(_attr_modifiers[aid] as Array).append(handle)
	if owner_key != "":
		if not _owner_modifiers.has(owner_key):
			_owner_modifiers[owner_key] = []
		(_owner_modifiers[owner_key] as Array).append(handle)

	_recalculate_subgraph(aid, source_id, true)
	_queue_or_emit_signal({"kind": "modifier_added", "handle": handle, "attr": aid, "source_id": source_id})
	return handle


func add_raw_modifier(
	attr_id: String,
	operation: PFAttributeModifier.Operation,
	magnitude: float,
	source_id: String = "manual",
	owner_handle: Variant = null,
	priority: int = 0,
	required_tags: PackedStringArray = PackedStringArray(),
	blocked_tags: PackedStringArray = PackedStringArray()
) -> int:
	var m := PFAttributeModifier.new()
	m.attribute_id = attr_id
	m.operation = operation
	m.magnitude = magnitude
	m.priority = priority
	m.required_tags = required_tags
	m.blocked_tags = blocked_tags
	return add_modifier(m, source_id, owner_handle)


func update_modifier_magnitude(handle: int, new_magnitude: float, source_id: String = "") -> bool:
	if handle <= 0 or not _modifiers.has(handle):
		return false
	if is_nan(new_magnitude) or is_inf(new_magnitude):
		return false
	var rec: Dictionary = _modifiers[handle] as Dictionary
	if int(rec["operation"]) == PFAttributeModifier.Operation.DIVIDE and absf(new_magnitude) <= 0.000001:
		return false
	rec["magnitude"] = new_magnitude
	var aid: String = String(rec["attribute_id"])
	var src: String = source_id if source_id != "" else String(rec["source_id"])
	_recalculate_subgraph(aid, src, true)
	return true


func remove_modifier(handle: int) -> bool:
	if handle <= 0 or not _modifiers.has(handle):
		return false
	var rec: Dictionary = _modifiers[handle] as Dictionary
	_modifiers.erase(handle)
	var aid: String = String(rec["attribute_id"])
	var src: String = String(rec["source_id"])
	var owner_key: String = String(rec["owner_key"])

	if _attr_modifiers.has(aid):
		(_attr_modifiers[aid] as Array).erase(handle)
	if owner_key != "" and _owner_modifiers.has(owner_key):
		var oarr: Array = _owner_modifiers[owner_key] as Array
		oarr.erase(handle)
		if oarr.is_empty():
			_owner_modifiers.erase(owner_key)

	_recalculate_subgraph(aid, src, true)
	_queue_or_emit_signal({"kind": "modifier_removed", "handle": handle, "attr": aid, "source_id": src})
	return true


func remove_modifiers(handles: Array) -> int:
	if handles.is_empty():
		return 0
	var removed: int = 0
	begin_batch()
	for h in handles.duplicate():
		if remove_modifier(int(h)):
			removed += 1
	commit_batch()
	return removed


func remove_modifiers_for_owner(owner_handle: Variant) -> int:
	var owner_key: String = _make_owner_key(owner_handle)
	if owner_key == "" or not _owner_modifiers.has(owner_key):
		return 0
	var copy_h: Array = (_owner_modifiers[owner_key] as Array).duplicate()
	return remove_modifiers(copy_h)


func remove_modifiers_for_source(source_id: String) -> int:
	var matching: Array[int] = []
	for h in _modifiers.keys():
		var rec: Dictionary = _modifiers[h] as Dictionary
		if String(rec["source_id"]) == source_id:
			matching.append(int(h))
	return remove_modifiers(matching)


func get_modifiers_for_attribute(attr_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _attr_modifiers.has(attr_id):
		return out
	for h in (_attr_modifiers[attr_id] as Array):
		if _modifiers.has(h):
			var rec: Dictionary = _modifiers[h] as Dictionary
			out.append({
				"handle": int(rec["handle"]),
				"operation": int(rec["operation"]),
				"magnitude": float(rec["magnitude"]),
				"priority": int(rec["priority"]),
				"source_id": String(rec["source_id"]),
				"active": _is_modifier_active(rec),
			})
	return out


func get_active_modifier_count() -> int:
	return _modifiers.size()


func recalculate_all(source_id: String = "recalc", emit_signals: bool = true) -> void:
	for aid in _eval_order:
		_recalculate_single(aid, source_id, emit_signals)


func _recalculate_subgraph(root_attr_id: String, source_id: String, emit_signals: bool) -> void:
	# Собираем затронутый подграф и пересчитываем строго в топологическом порядке _eval_order
	var affected: Dictionary = {root_attr_id: true}
	var stack: Array[String] = [root_attr_id]
	while not stack.is_empty():
		var cur: String = stack.pop_back()
		if _dependents.has(cur):
			for dep in (_dependents[cur] as Array):
				var did: String = String(dep)
				if not affected.has(did):
					affected[did] = true
					stack.append(did)
	for aid in _eval_order:
		if affected.has(aid):
			_recalculate_single(aid, source_id, emit_signals)


func _is_modifier_active(rec: Dictionary) -> bool:
	var req: PackedStringArray = rec["required_tags"] as PackedStringArray
	var blk: PackedStringArray = rec["blocked_tags"] as PackedStringArray
	if req.is_empty() and blk.is_empty():
		return true
	if _tag_container == null:
		return req.is_empty()
	if not req.is_empty() and not _tag_container.has_all(req, false):
		return false
	if not blk.is_empty() and not _tag_container.has_none(blk, false):
		return false
	return true


func _clamp_to_bounds(attr_id: String, def: PFAttributeDefinition, val: float) -> float:
	var lo: float = get_min_value(attr_id)
	var hi: float = get_max_value(attr_id)
	if lo <= hi:
		if lo > -INF:
			val = maxf(val, lo)
		if hi < INF:
			val = minf(val, hi)
	else:
		if lo > -INF:
			val = maxf(val, lo)
	return val


func _recalculate_single(attr_id: String, source_id: String, emit_signals: bool) -> void:
	if not _definitions.has(attr_id):
		return
	var def: PFAttributeDefinition = _definitions[attr_id] as PFAttributeDefinition
	var old_base: float = float(_base_values[attr_id])
	var old_eff: float = float(_effective_values[attr_id])

	# Политика реакции на изменение зависимого максимума (например, max_health -> health)
	var cur_max: float = get_max_value(attr_id)
	if cur_max < INF:
		if _last_max_values.has(attr_id):
			var prev_max: float = float(_last_max_values[attr_id])
			if absf(cur_max - prev_max) > def.precision_epsilon:
				var cur_b: float = float(_base_values[attr_id])
				match def.max_change_policy:
					PFAttributeDefinition.MaxChangePolicy.PRESERVE_CURRENT:
						_base_values[attr_id] = _clamp_to_bounds(attr_id, def, cur_b)
					PFAttributeDefinition.MaxChangePolicy.PRESERVE_PERCENTAGE:
						var ratio: float = (cur_b / prev_max) if absf(prev_max) > def.precision_epsilon else 1.0
						_base_values[attr_id] = _clamp_to_bounds(attr_id, def, ratio * cur_max)
					PFAttributeDefinition.MaxChangePolicy.PRESERVE_MISSING:
						var missing: float = maxf(0.0, prev_max - cur_b)
						_base_values[attr_id] = _clamp_to_bounds(attr_id, def, cur_max - missing)
					PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY:
						_base_values[attr_id] = _clamp_to_bounds(attr_id, def, cur_b)
		_last_max_values[attr_id] = cur_max

	var base_v: float = _clamp_to_bounds(attr_id, def, float(_base_values[attr_id]))
	_base_values[attr_id] = base_v

	# Конвейер модификаторов (пересчёт с нуля -> 0 накопленной погрешности)
	var flat_add: float = 0.0
	var pct_add: float = 0.0
	var mult_prod: float = 1.0
	var div_prod: float = 1.0
	var has_override: bool = false
	var override_val: float = 0.0
	var override_prio: int = -2147483648
	var override_handle: int = -1
	var has_clamp_min: bool = false
	var clamp_min_val: float = -INF
	var has_clamp_max: bool = false
	var clamp_max_val: float = INF

	var handles: Array = _attr_modifiers.get(attr_id, []) as Array
	for h in handles:
		if not _modifiers.has(h):
			continue
		var rec: Dictionary = _modifiers[h] as Dictionary
		if not _is_modifier_active(rec):
			continue
		var mag: float = float(rec["magnitude"])
		match int(rec["operation"]):
			PFAttributeModifier.Operation.ADD:
				flat_add += mag
			PFAttributeModifier.Operation.PERCENT_ADD:
				pct_add += mag
			PFAttributeModifier.Operation.MULTIPLY:
				mult_prod *= mag
			PFAttributeModifier.Operation.DIVIDE:
				if absf(mag) > 0.000001:
					div_prod *= mag
			PFAttributeModifier.Operation.OVERRIDE:
				var prio: int = int(rec["priority"])
				var hid: int = int(rec["handle"])
				if (not has_override) or prio > override_prio or (prio == override_prio and hid > override_handle):
					has_override = true
					override_val = mag
					override_prio = prio
					override_handle = hid
			PFAttributeModifier.Operation.CLAMP_MIN:
				clamp_min_val = maxf(clamp_min_val, mag) if has_clamp_min else mag
				has_clamp_min = true
			PFAttributeModifier.Operation.CLAMP_MAX:
				clamp_max_val = minf(clamp_max_val, mag) if has_clamp_max else mag
				has_clamp_max = true

	var eff: float = ((base_v + flat_add) * (1.0 + pct_add) * mult_prod) / div_prod
	if has_override:
		eff = override_val
	if has_clamp_min:
		eff = maxf(eff, clamp_min_val)
	if has_clamp_max:
		eff = minf(eff, clamp_max_val)
	eff = _clamp_to_bounds(attr_id, def, eff)

	if is_nan(eff) or is_inf(eff):
		push_warning("PFAttributeSet: NaN/Inf effective value on '%s', falling back to base." % attr_id)
		eff = base_v

	_effective_values[attr_id] = eff

	if not emit_signals:
		return
	if _batch_depth > 0:
		_record_batch_snapshot(attr_id, old_base, old_eff, source_id)
		return
	_emit_if_changed(attr_id, old_base, old_eff, source_id)


func _record_batch_snapshot(attr_id: String, old_base: float, old_eff: float, source_id: String) -> void:
	if _batch_depth <= 0:
		return
	if not _batch_snapshots.has(attr_id):
		_batch_snapshots[attr_id] = {
			"old_base": old_base,
			"old_eff": old_eff,
			"source_id": source_id,
		}


func _emit_if_changed(attr_id: String, old_base: float, old_eff: float, source_id: String) -> void:
	var def: PFAttributeDefinition = _definitions[attr_id] as PFAttributeDefinition
	var eps: float = maxf(0.000001, def.precision_epsilon)
	var new_base: float = float(_base_values[attr_id])
	var new_eff: float = float(_effective_values[attr_id])
	var base_changed: bool = absf(new_base - old_base) > eps
	var eff_changed: bool = absf(new_eff - old_eff) > eps
	if not base_changed and not eff_changed:
		return

	var info: Dictionary = {
		"attribute_id": attr_id,
		"old_base": old_base,
		"new_base": new_base,
		"old_value": old_eff,
		"new_value": new_eff,
		"delta": new_eff - old_eff,
		"source_id": source_id,
	}
	attribute_changed.emit(info)

	var lo: float = get_min_value(attr_id)
	var hi: float = get_max_value(attr_id)
	if lo > -INF and old_eff > lo + eps and new_eff <= lo + eps:
		attribute_min_reached.emit(attr_id, new_eff, source_id)
	if hi < INF and old_eff < hi - eps and new_eff >= hi - eps:
		attribute_max_reached.emit(attr_id, new_eff, source_id)


func get_debug_snapshot() -> Dictionary:
	var attrs: Array[Dictionary] = []
	for aid in _eval_order:
		var def: PFAttributeDefinition = _definitions[aid] as PFAttributeDefinition
		attrs.append({
			"attribute_id": aid,
			"display_name": def.display_name,
			"role": def.get_role_name(),
			"is_spendable": def.is_spendable_resource(),
			"base": float(_base_values[aid]),
			"effective": float(_effective_values[aid]),
			"min": get_effective_min_value(aid),
			"max": get_effective_max_value(aid),
			"modifiers": get_modifiers_for_attribute(aid),
		})
	return {
		"attributes": attrs,
		"active_modifiers": _modifiers.size(),
		"has_dependency_cycle": has_dependency_cycle,
	}
