@tool
class_name PFHitRegistry
extends RefCounted
## Реестр попаданий одной атаки с резервированием права удара и Window Occurrence Identity (Pixel Forge v5.1.1, §§17, 38-40).
##
## Жизненный цикл записи попадания (§38):
##   AVAILABLE -> RESERVED (до отправки event.combat.hit.detected!) -> CONSUMED (при принятии/расходе)
##                                                                \-> AVAILABLE (при отклонении / отмене / non-consume)
## Это гарантирует невозможность обхода `ONCE_PER_ATTACK` / `ONCE_PER_ACTIVE_WINDOW` через реентрантное
## создание второго PFHitRequest с новым Hit ID внутри обработчика `event.combat.hit.detected`!

const MAX_RECORDS := 256
const MAX_ACTIVE_RESERVATIONS := 64

var repeat_policy: PFAttackDefinition.HitRepeatPolicy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
var repeat_interval_sec: float = 0.25
var max_hits_per_target: int = 1
var max_total_hits: int = 16
var allow_multi_hurtbox_same_target: bool = false

## key: String -> { "entity_id": int, "hits": int, "collisions": int, "last_hit_time": float, "window_id": String, "window_occurrence_id": int, "hit_group": String, "hurtbox_id": String, "last_outcome": String }
var _records: Dictionary = {}
var _entity_hit_counts: Dictionary = {} # entity_id -> int
var _total_hits: int = 0
var _total_collisions: int = 0

## Активные резервирования (§38): reservation_id -> { "key": String, "entity_id": int }
var _reservations: Dictionary = {}
var _reserved_by_key: Dictionary = {} # key -> int (count)
var _reserved_by_entity: Dictionary = {} # entity_id -> int (count)
var _total_reserved: int = 0
var _next_reservation_id: int = 1


func configure_from_attack(def: PFAttackDefinition) -> void:
	if def == null:
		return
	repeat_policy = def.hit_repeat_policy
	repeat_interval_sec = maxf(0.01, def.hit_repeat_interval_sec)
	max_hits_per_target = maxi(1, def.max_hits_per_target)
	max_total_hits = maxi(1, def.max_total_hits)
	allow_multi_hurtbox_same_target = def.allow_multi_hurtbox_hits_same_target


## Формирует канонический ключ дедупликации с учётом HitRepeatPolicy и Window Occurrence ID (§40).
func make_dedup_key(
	entity_id: int,
	window_id: String = "",
	hit_group: String = "main",
	hurtbox_id: String = "",
	window_occurrence_id: int = 0
) -> String:
	var hb_suffix: String = (":" + hurtbox_id) if allow_multi_hurtbox_same_target else ""
	match repeat_policy:
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return "e:%d%s" % [entity_id, hb_suffix]
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW:
			var w_part: String = ("%s#%d" % [window_id, window_occurrence_id]) if window_occurrence_id > 0 else window_id
			return "e:%d:w:%s%s" % [entity_id, w_part, hb_suffix]
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_HIT_GROUP:
			return "e:%d:g:%s%s" % [entity_id, hit_group, hb_suffix]
		PFAttackDefinition.HitRepeatPolicy.REPEAT_AFTER_INTERVAL:
			return "e:%d:g:%s%s" % [entity_id, hit_group, hb_suffix]
		PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED:
			return "e:%d%s" % [entity_id, hb_suffix]
	return "e:%d%s" % [entity_id, hb_suffix]


func can_hit(
	entity_id: int,
	current_game_time: float,
	window_id: String = "",
	hit_group: String = "main",
	hurtbox_id: String = "",
	window_occurrence_id: int = 0
) -> Dictionary:
	if entity_id == 0:
		return {"allowed": false, "reason": "invalid_entity_id", "code": "INVALID_TARGET"}
	if (_total_hits + _total_reserved) >= max_total_hits:
		return {"allowed": false, "reason": "max_total_hits_reached", "code": "DUPLICATE_HIT_RESERVATION" if _total_reserved > 0 else "ALREADY_HIT"}

	var ent_hits: int = int(_entity_hit_counts.get(entity_id, 0))
	var ent_res: int = int(_reserved_by_entity.get(entity_id, 0))
	if repeat_policy != PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED and (ent_hits + ent_res) >= max_hits_per_target:
		if ent_res > 0 and ent_hits < max_hits_per_target:
			return {"allowed": false, "reason": "hit_already_reserved", "code": "DUPLICATE_HIT_RESERVATION"}
		if repeat_policy == PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return {"allowed": false, "reason": "already_hit_attack", "code": "ALREADY_HIT"}
		return {"allowed": false, "reason": "max_hits_per_target_reached", "code": "ALREADY_HIT"}

	var key: String = make_dedup_key(entity_id, window_id, hit_group, hurtbox_id, window_occurrence_id)
	if int(_reserved_by_key.get(key, 0)) > 0:
		return {"allowed": false, "reason": "hit_key_reserved_in_progress", "code": "DUPLICATE_HIT_RESERVATION"}

	if not _records.has(key):
		return {"allowed": true, "reason": "", "code": ""}

	var rec: Dictionary = _records[key] as Dictionary
	var hits_for_key: int = int(rec.get("hits", 0))
	if hits_for_key <= 0:
		return {"allowed": true, "reason": "", "code": ""}

	match repeat_policy:
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return {"allowed": false, "reason": "already_hit_attack", "code": "ALREADY_HIT"}
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW:
			return {"allowed": false, "reason": "already_hit_window", "code": "ALREADY_HIT"}
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_HIT_GROUP:
			return {"allowed": false, "reason": "already_hit_group", "code": "ALREADY_HIT"}
		PFAttackDefinition.HitRepeatPolicy.REPEAT_AFTER_INTERVAL:
			var last_t: float = float(rec.get("last_hit_time", -9999.0))
			if (current_game_time - last_t) + 0.00001 < repeat_interval_sec:
				return {"allowed": false, "reason": "repeat_interval_active", "code": "ALREADY_HIT"}
			return {"allowed": true, "reason": "", "code": ""}
		PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED:
			if (ent_hits + ent_res) >= max_hits_per_target:
				return {"allowed": false, "reason": "max_hits_per_target_reached", "code": "ALREADY_HIT"}
			return {"allowed": true, "reason": "", "code": ""}
	return {"allowed": true, "reason": "", "code": ""}


## Резервирует право попадания (AVAILABLE -> RESERVED) до вызова внешних обработчиков `hit.detected` (§38).
## Возвращает { "allowed": bool, "reservation_id": int, "reason": String, "code": String }.
func reserve_hit(
	entity_id: int,
	current_game_time: float,
	window_id: String = "",
	hit_group: String = "main",
	hurtbox_id: String = "",
	window_occurrence_id: int = 0
) -> Dictionary:
	var chk: Dictionary = can_hit(entity_id, current_game_time, window_id, hit_group, hurtbox_id, window_occurrence_id)
	if not bool(chk["allowed"]):
		chk["reservation_id"] = 0
		return chk
	if _reservations.size() >= MAX_ACTIVE_RESERVATIONS:
		return {"allowed": false, "reservation_id": 0, "reason": "reservation_budget_exceeded", "code": "DUPLICATE_HIT_RESERVATION"}

	var key: String = make_dedup_key(entity_id, window_id, hit_group, hurtbox_id, window_occurrence_id)
	var rid: int = _next_reservation_id
	_next_reservation_id += 1
	_reservations[rid] = {
		"key": key,
		"entity_id": entity_id,
		"window_id": window_id,
		"window_occurrence_id": window_occurrence_id,
		"hit_group": hit_group,
		"hurtbox_id": hurtbox_id,
	}
	_reserved_by_key[key] = int(_reserved_by_key.get(key, 0)) + 1
	_reserved_by_entity[entity_id] = int(_reserved_by_entity.get(entity_id, 0)) + 1
	_total_reserved += 1
	return {"allowed": true, "reservation_id": rid, "reason": "", "code": ""}


## Переводит резервирование RESERVED -> CONSUMED (или освобождает в AVAILABLE при consume_hit == false).
func commit_reservation(
	reservation_id: int,
	current_game_time: float,
	consume_hit: bool,
	outcome_label: String = "HIT"
) -> bool:
	if not _reservations.has(reservation_id):
		return false
	var r: Dictionary = _reservations[reservation_id] as Dictionary
	release_reservation(reservation_id)
	record_collision(
		int(r["entity_id"]),
		current_game_time,
		consume_hit,
		String(r["window_id"]),
		String(r["hit_group"]),
		String(r["hurtbox_id"]),
		outcome_label,
		int(r["window_occurrence_id"])
	)
	return true


## Освобождает активное резервирование (RESERVED -> AVAILABLE) при отмене или отклонении запроса.
func release_reservation(reservation_id: int) -> bool:
	if not _reservations.has(reservation_id):
		return false
	var r: Dictionary = _reservations[reservation_id] as Dictionary
	_reservations.erase(reservation_id)
	var key: String = String(r["key"])
	var eid: int = int(r["entity_id"])
	var kc: int = int(_reserved_by_key.get(key, 0)) - 1
	if kc <= 0:
		_reserved_by_key.erase(key)
	else:
		_reserved_by_key[key] = kc
	var ec: int = int(_reserved_by_entity.get(eid, 0)) - 1
	if ec <= 0:
		_reserved_by_entity.erase(eid)
	else:
		_reserved_by_entity[eid] = ec
	_total_reserved = maxi(0, _total_reserved - 1)
	return true


## Регистрирует столкновение; если consume_hit == true, расходует право повторного попадания по выбранной политике.
func record_collision(
	entity_id: int,
	current_game_time: float,
	consume_hit: bool,
	window_id: String = "",
	hit_group: String = "main",
	hurtbox_id: String = "",
	outcome_label: String = "HIT",
	window_occurrence_id: int = 0
) -> void:
	if entity_id == 0:
		return
	_total_collisions += 1
	var key: String = make_dedup_key(entity_id, window_id, hit_group, hurtbox_id, window_occurrence_id)
	if not _records.has(key):
		if _records.size() >= MAX_RECORDS:
			var first_k: Variant = _records.keys()[0]
			_records.erase(first_k)
		_records[key] = {
			"entity_id": entity_id,
			"hits": 0,
			"collisions": 0,
			"last_hit_time": -9999.0,
			"window_id": window_id,
			"window_occurrence_id": window_occurrence_id,
			"hit_group": hit_group,
			"hurtbox_id": hurtbox_id,
			"last_outcome": outcome_label,
		}
	var rec: Dictionary = _records[key] as Dictionary
	rec["collisions"] = int(rec["collisions"]) + 1
	rec["last_outcome"] = outcome_label
	if consume_hit:
		rec["hits"] = int(rec["hits"]) + 1
		rec["last_hit_time"] = current_game_time
		_entity_hit_counts[entity_id] = int(_entity_hit_counts.get(entity_id, 0)) + 1
		_total_hits += 1


func get_total_hits() -> int:
	return _total_hits


func get_total_collisions() -> int:
	return _total_collisions


func get_record_count() -> int:
	return _records.size()


func get_active_reservation_count() -> int:
	return _reservations.size()


func clear() -> void:
	_records.clear()
	_entity_hit_counts.clear()
	_reservations.clear()
	_reserved_by_key.clear()
	_reserved_by_entity.clear()
	_total_hits = 0
	_total_collisions = 0
	_total_reserved = 0


func get_debug_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in _records.keys():
		out.append((_records[k] as Dictionary).duplicate(true))
	return out
