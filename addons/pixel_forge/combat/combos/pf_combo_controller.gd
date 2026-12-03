@tool
class_name PFComboController
extends RefCounted
## Контроллер комбинаций, Hit-Confirm, Cancel Windows и приоритетов действий (Pixel Forge v5.1, §§46-53).
## Все отмены атак выполняются СТРОГО через GAS Cancellation API!

var definition: PFComboDefinition = null
var current_node_id: String = ""
var current_step_index: int = 0
var cycle_count: int = 0
var last_attack_end_time: float = -9999.0
var is_in_combo: bool = false

## Настраиваемая таблица приоритетов категорий действий (§53)
var action_priorities: Dictionary = {
	"state.dead": 100,
	"state.staggered": 85,
	"state.guard_broken": 80,
	"ability.parry_counter": 70,
	"ability.dodge": 50,
	"ability.parry": 48,
	"ability.block": 42,
	"ability.attack.heavy": 32,
	"ability.attack": 30,
	"state.locomotion": 10,
}


func reset(reason: String = "explicit") -> void:
	current_node_id = ""
	current_step_index = 0
	cycle_count = 0
	is_in_combo = false
	var _r: String = reason


func step(current_game_time: float, has_active_attack: bool) -> void:
	if is_in_combo and not has_active_attack and definition != null:
		if last_attack_end_time >= 0.0 and (current_game_time - last_attack_end_time) > definition.combo_reset_timeout_sec + 0.00001:
			reset("timeout")


func notify_attack_started(node_id: String, is_cycle: bool = false) -> void:
	current_node_id = node_id
	current_step_index += 1
	is_in_combo = true
	if is_cycle:
		cycle_count += 1


func notify_attack_ended(current_game_time: float, was_interrupted: bool) -> void:
	last_attack_end_time = current_game_time
	if was_interrupted and definition != null and definition.reset_on_interruption:
		reset("interrupted")


func get_priority_for_tags(tags: PackedStringArray, fallback: int = 20) -> int:
	var best: int = fallback
	for t in tags:
		for k in action_priorities.keys():
			if PFGameplayTagContainer.tag_matches_hierarchy(String(t), String(k)):
				best = maxi(best, int(action_priorities[k]))
	return best


## Проверяет, разрешает ли активная атака отмену в указанные теги целевой способности (Cancel Window / Pre-Commit, §52).
func can_cancel_attack_into(active_inst: PFAttackInstance, target_ability_tags: PackedStringArray, asc: PFAbilitySystemComponent) -> Dictionary:
	if active_inst == null or active_inst.is_terminated():
		return {"allowed": true, "reason": "no_active_attack"}
	var def: PFAttackDefinition = active_inst.definition
	# 1. Проверяем открытые CANCEL-окна атаки
	for w in active_inst.get_open_windows_of_type(PFAttackWindow.WindowType.CANCEL):
		if _window_matches_tags(w.allowed_cancel_tags, target_ability_tags):
			if _check_window_hit_confirm(w.parameters, active_inst):
				return {"allowed": true, "reason": "cancel_window:" + w.window_id}
	# 2. Если атака в фазе RECOVERY и целевой тег указан в def.cancel_allowed_tags
	if active_inst.current_phase == PFAttackInstance.Phase.RECOVERY and def != null:
		if _window_matches_tags(def.cancel_allowed_tags, target_ability_tags):
			return {"allowed": true, "reason": "recovery_cancel"}
	# 3. Если атака ещё не прошла Commit (CHARGING или STARTUP до Commit) и разрешена отмена до Commit
	if not active_inst.committed and active_inst.current_phase == PFAttackInstance.Phase.CHARGING:
		return {"allowed": true, "reason": "pre_commit_charge_cancel"}
	# 4. Приоритет защитного действия (например Death/Stagger/GuardBreak всегда перебивают обычную атаку!)
	var cur_p: int = get_priority_for_tags(def.attack_tags if def != null else PackedStringArray(["ability.attack"]), 30)
	var new_p: int = get_priority_for_tags(target_ability_tags, 20)
	if new_p >= 70 and new_p > cur_p:
		return {"allowed": true, "reason": "higher_priority_override"}
	var _u_asc: Node = asc
	return {"allowed": false, "reason": "cancel_window_closed"}


## Подбирает наилучший переход комбинации (или входную атаку) для логического `action_id`.
func resolve_action_transition(
	action_id: String,
	active_inst: PFAttackInstance,
	asc: PFAbilitySystemComponent
) -> Dictionary:
	if definition == null:
		return {}

	# 1. Если сейчас идёт комбо (активна атака или не истекло окно между ударами) — ищем подходящий переход!
	if is_in_combo and current_node_id != "":
		var best_tr: Dictionary = {}
		var best_prio: int = -999999
		for tr in definition.transitions:
			if String(tr.get("from_node_id", "")) != current_node_id:
				continue
			if String(tr.get("action_id", "")) != action_id:
				continue
			if bool(tr.get("is_cycle_link", false)) and cycle_count >= definition.max_cycle_loops:
				continue
			# Проверка Combo Window, если атака всё ещё активна
			if active_inst != null and active_inst.is_running():
				var req_win: bool = bool(tr.get("require_combo_window", true))
				var win_ok: bool = (not req_win) or active_inst.has_open_window_of_type(PFAttackWindow.WindowType.COMBO) or active_inst.current_phase == PFAttackInstance.Phase.RECOVERY
				if not win_ok:
					continue
			# Проверка Hit-Confirm СТРОГО по PFHitResult (§48)!
			var hc: PFComboDefinition.HitConfirmRequirement = int(tr.get("hit_confirm", 0)) as PFComboDefinition.HitConfirmRequirement
			if not _matches_hit_confirm(hc, active_inst):
				continue
			if not _check_actor_tags(tr, asc):
				continue
			var pr: int = int(tr.get("priority", 10))
			if pr > best_prio:
				best_prio = pr
				best_tr = tr
		if not best_tr.is_empty():
			return {
				"kind": "transition",
				"attack_id": String(best_tr["to_attack_id"]),
				"node_id": String(best_tr["to_node_id"]),
				"is_cycle": bool(best_tr.get("is_cycle_link", false)),
				"cancel_current": active_inst != null and active_inst.is_running(),
			}

	# 2. Если активной атаки нет — ищем входную атаку `entry_nodes`
	if active_inst == null or active_inst.is_terminated():
		var best_e: Dictionary = {}
		var best_ep: int = -999999
		for e in definition.entry_nodes:
			if String(e.get("action_id", "")) != action_id:
				continue
			if not _check_actor_tags(e, asc):
				continue
			var ep: int = int(e.get("priority", 10))
			if ep > best_ep:
				best_ep = ep
				best_e = e
		if not best_e.is_empty():
			return {
				"kind": "entry",
				"attack_id": String(best_e["attack_id"]),
				"node_id": String(best_e["node_id"]),
				"is_cycle": false,
				"cancel_current": false,
			}

	return {}


static func _matches_hit_confirm(req: PFComboDefinition.HitConfirmRequirement, inst: PFAttackInstance) -> bool:
	if req == PFComboDefinition.HitConfirmRequirement.ANY:
		return true
	if inst == null:
		return req == PFComboDefinition.HitConfirmRequirement.ON_WHIFF
	match req:
		PFComboDefinition.HitConfirmRequirement.ON_HIT:
			return inst.confirmed_hit
		PFComboDefinition.HitConfirmRequirement.ON_BLOCK:
			return inst.confirmed_block
		PFComboDefinition.HitConfirmRequirement.ON_PARRY:
			return inst.confirmed_parry
		PFComboDefinition.HitConfirmRequirement.ON_WHIFF:
			return not inst.confirmed_hit and not inst.confirmed_block and not inst.confirmed_parry
		PFComboDefinition.HitConfirmRequirement.ON_CRIT:
			return inst.confirmed_crit
		PFComboDefinition.HitConfirmRequirement.ON_GUARD_BREAK:
			return inst.confirmed_guard_break
		PFComboDefinition.HitConfirmRequirement.ON_KILL:
			return inst.confirmed_kill
	return true


static func _check_window_hit_confirm(params: Dictionary, inst: PFAttackInstance) -> bool:
	if not params.has("hit_confirm"):
		return true
	return _matches_hit_confirm(int(params["hit_confirm"]) as PFComboDefinition.HitConfirmRequirement, inst)


static func _check_actor_tags(rec: Dictionary, asc: PFAbilitySystemComponent) -> bool:
	if asc == null or not is_instance_valid(asc):
		return true
	var req_t: PackedStringArray = rec.get("required_tags", PackedStringArray()) as PackedStringArray
	if not req_t.is_empty() and not asc.has_all_tags(req_t, false):
		return false
	var blk_t: PackedStringArray = rec.get("blocked_tags", PackedStringArray()) as PackedStringArray
	if not blk_t.is_empty() and asc.has_any_tag(blk_t, false):
		return false
	return true


static func _window_matches_tags(allowed: PackedStringArray, target_tags: PackedStringArray) -> bool:
	if allowed.is_empty():
		return true
	for a in allowed:
		for tt in target_tags:
			if PFGameplayTagContainer.tag_matches_hierarchy(String(tt), String(a)):
				return true
	return false


func get_debug_dict() -> Dictionary:
	return {
		"in_combo": is_in_combo,
		"node_id": current_node_id,
		"step_index": current_step_index,
		"cycle_count": cycle_count,
	}
