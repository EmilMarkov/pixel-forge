@tool
class_name PFHitRegistry
extends RefCounted
## Реестр попаданий одной атаки с дедупликацией по каноническому Entity ID (Pixel Forge v5.1, §17).
##
## - Объединяет несколько CollisionShape2D и несколько PFHurtbox2D одного персонажа (0 случайного двойного урона!);
## - Разделяет зарегистрированные столкновения и принятые попадания (иммунитет / блок / парирование расходуют
##   право повторного попадания строго по политике PFAttackDefinition!);
## - Имеет жёсткий предел записей (MAX_RECORDS = 256) для защиты от неограниченного роста памяти.

const MAX_RECORDS := 256

var repeat_policy: PFAttackDefinition.HitRepeatPolicy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
var repeat_interval_sec: float = 0.25
var max_hits_per_target: int = 1
var max_total_hits: int = 16
var allow_multi_hurtbox_same_target: bool = false

## key: String -> { "entity_id": int, "hits": int, "collisions": int, "last_hit_time": float, "window_id": String, "hit_group": String, "hurtbox_id": String }
var _records: Dictionary = {}
var _entity_hit_counts: Dictionary = {} # entity_id -> int
var _total_hits: int = 0
var _total_collisions: int = 0


func configure_from_attack(def: PFAttackDefinition) -> void:
	if def == null:
		return
	repeat_policy = def.hit_repeat_policy
	repeat_interval_sec = maxf(0.01, def.hit_repeat_interval_sec)
	max_hits_per_target = maxi(1, def.max_hits_per_target)
	max_total_hits = maxi(1, def.max_total_hits)
	allow_multi_hurtbox_same_target = def.allow_multi_hurtbox_hits_same_target


func _make_key(entity_id: int, window_id: String, hit_group: String, hurtbox_id: String) -> String:
	var hb_suffix: String = (":" + hurtbox_id) if allow_multi_hurtbox_same_target else ""
	match repeat_policy:
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return "e:%d%s" % [entity_id, hb_suffix]
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW:
			return "e:%d:w:%s%s" % [entity_id, window_id, hb_suffix]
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
	hurtbox_id: String = ""
) -> Dictionary:
	if entity_id == 0:
		return {"allowed": false, "reason": "invalid_entity_id"}
	if _total_hits >= max_total_hits:
		return {"allowed": false, "reason": "max_total_hits_reached"}
	var ent_hits: int = int(_entity_hit_counts.get(entity_id, 0))
	if repeat_policy != PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED and ent_hits >= max_hits_per_target:
		if repeat_policy == PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return {"allowed": false, "reason": "already_hit_attack"}
		if ent_hits >= max_hits_per_target:
			return {"allowed": false, "reason": "max_hits_per_target_reached"}

	var key: String = _make_key(entity_id, window_id, hit_group, hurtbox_id)
	if not _records.has(key):
		return {"allowed": true, "reason": ""}

	var rec: Dictionary = _records[key] as Dictionary
	var hits_for_key: int = int(rec.get("hits", 0))
	if hits_for_key <= 0:
		return {"allowed": true, "reason": ""}

	match repeat_policy:
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK:
			return {"allowed": false, "reason": "already_hit_attack"}
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW:
			return {"allowed": false, "reason": "already_hit_window"}
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_HIT_GROUP:
			return {"allowed": false, "reason": "already_hit_group"}
		PFAttackDefinition.HitRepeatPolicy.REPEAT_AFTER_INTERVAL:
			var last_t: float = float(rec.get("last_hit_time", -9999.0))
			if (current_game_time - last_t) + 0.00001 < repeat_interval_sec:
				return {"allowed": false, "reason": "repeat_interval_active"}
			return {"allowed": true, "reason": ""}
		PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED:
			if ent_hits >= max_hits_per_target:
				return {"allowed": false, "reason": "max_hits_per_target_reached"}
			return {"allowed": true, "reason": ""}
	return {"allowed": true, "reason": ""}


## Регистрирует столкновение; если consume_hit == true, расходует право повторного попадания по выбранной политике.
func record_collision(
	entity_id: int,
	current_game_time: float,
	consume_hit: bool,
	window_id: String = "",
	hit_group: String = "main",
	hurtbox_id: String = "",
	outcome_label: String = "HIT"
) -> void:
	if entity_id == 0:
		return
	_total_collisions += 1
	var key: String = _make_key(entity_id, window_id, hit_group, hurtbox_id)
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


func clear() -> void:
	_records.clear()
	_entity_hit_counts.clear()
	_total_hits = 0
	_total_collisions = 0


func get_debug_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in _records.keys():
		out.append((_records[k] as Dictionary).duplicate(true))
	return out
