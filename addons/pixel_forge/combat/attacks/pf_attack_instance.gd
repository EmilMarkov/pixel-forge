@tool
class_name PFAttackInstance
extends RefCounted
## Изолированный runtime-экземпляр атаки, связанный 1:1 с PFAbilityInstance в GAS (Pixel Forge v5.1.1, §§10-20, 25-28, 40, 52).
##
## Ключевые инварианты v5.1.1:
## - Составной `owner_token` (`attack:<id>:<actor>:<gen>`) исключает коллизию владения с реакциями (§27);
## - Перекрывающиеся окна одного Hitbox подсчитываются по ссылкам (`active_hitbox_owners[hbid]`, §28);
## - Журнал временных переходов окон (`window_transitions`) восстанавливает множественные Open/Close
##   анимационных событий внутри одного физического тика (§§16-18);
## - `pending_natural_completion` разделяет конец временной шкалы от разрешения попаданий финального тика (§13).

enum Phase {
	CHARGING = 0,
	STARTUP = 1,
	ACTIVE = 2,
	RECOVERY = 3,
	COMPLETED = 4,
	CANCELLED = 5,
	INTERRUPTED = 6,
	FAILED = 7,
}

const PHASE_NAMES: Array[String] = [
	"CHARGING", "STARTUP", "ACTIVE", "RECOVERY",
	"COMPLETED", "CANCELLED", "INTERRUPTED", "FAILED"
]

const MAX_WINDOW_TRANSITIONS := 64

var attack_instance_id: int = 0
var ability_activation_id: int = 0
var animation_playback_instance_id: int = 0
var has_registered_playback_instance: bool = false
var owner_token: String = ""
var definition: PFAttackDefinition = null
var ability_instance: PFAbilityInstance = null
var combat_context: PFCombatContext = null
var hit_registry: PFHitRegistry = null

var start_time: float = 0.0
var elapsed_time: float = 0.0
var previous_elapsed_time: float = 0.0
var charge_elapsed: float = 0.0
var charge_ratio: float = 0.0
var is_charge_released: bool = true

var current_phase: Phase = Phase.STARTUP
var previous_phase: Phase = Phase.STARTUP
var active_window_ids: Dictionary = {}        # window_id -> { "window": PFAttackWindow, "opened_at": float, "event_driven": bool, "occurrence_id": int }
var active_hitbox_ids: Dictionary = {}        # hitbox_id -> String (последний владелец, обратная совместимость)
var active_hitbox_owners: Dictionary = {}     # hitbox_id -> Array[String] (ref-counted набор window_id, §28!)
var window_tag_handles: Dictionary = {}       # window_id -> Array[int]
var window_occurrence_counter: int = 0
var active_window_occurrences: Dictionary = {} # window_id -> int (текущий Window Occurrence ID, §40)

## Ограниченный журнал временных переходов Attack Windows (OPEN/CLOSE) для animation-event-driven окон (§§16-18)
var window_transitions: Array[Dictionary] = []
var _event_seq: int = 0
var pending_natural_completion: bool = false
var natural_completion_reason: String = ""
var pending_animation_complete: bool = false

var hit_targets: Array[int] = []
var hit_results: Array[PFHitResult] = []
var hit_count: int = 0
var confirmed_hit: bool = false
var confirmed_block: bool = false
var confirmed_parry: bool = false
var confirmed_crit: bool = false
var confirmed_guard_break: bool = false
var confirmed_kill: bool = false

var combo_node_id: String = ""
var committed: bool = false
var cancellation_reason: String = ""
var runtime_params: Dictionary = {}
var created_on_tick: int = -1
var created_mid_tick: bool = false
var creation_remainder_dt: float = -1.0
var _cleaned_up: bool = false

## Состояние предыдущих геометрических сэмплов по hitbox_id для Swept Hitbox
var prev_hitbox_geometry: Dictionary = {}


func allocate_window_occurrence_id() -> int:
	window_occurrence_counter += 1
	return window_occurrence_counter


func record_window_transition(
	window_id: String,
	occurrence_id: int,
	transition_type: String,
	sim_tick: int,
	event_time_in_tick: float,
	normalized_time: float,
	geom_source: String = "unavailable",
	geom_valid: bool = false,
	geom_pose: Dictionary = {}
) -> Dictionary:
	_event_seq += 1
	var rec := {
		"attack_instance_id": attack_instance_id,
		"ability_activation_id": ability_activation_id,
		"animation_playback_instance_id": animation_playback_instance_id,
		"window_id": window_id,
		"window_occurrence_id": occurrence_id,
		"transition_type": transition_type, # "OPEN" | "CLOSE"
		"simulation_tick": sim_tick,
		"event_sequence": _event_seq,
		"event_time_in_tick": event_time_in_tick,
		"normalized_event_time": clampf(normalized_time, 0.0, 1.0),
		"event_geometry_source": geom_source,
		"event_geometry_validity": geom_valid,
		"event_geometry_pose": geom_pose.duplicate(true) if not geom_pose.is_empty() else {},
		"consumed_by_tick": false,
	}
	window_transitions.append(rec)
	while window_transitions.size() > MAX_WINDOW_TRANSITIONS:
		window_transitions.pop_front()
	return rec


func get_phase_name() -> String:
	return PHASE_NAMES[clampi(int(current_phase), 0, PHASE_NAMES.size() - 1)]


func is_running() -> bool:
	return (
		current_phase == Phase.CHARGING
		or current_phase == Phase.STARTUP
		or current_phase == Phase.ACTIVE
		or current_phase == Phase.RECOVERY
	)


func is_terminated() -> bool:
	return (
		current_phase == Phase.COMPLETED
		or current_phase == Phase.CANCELLED
		or current_phase == Phase.INTERRUPTED
		or current_phase == Phase.FAILED
	)


func is_window_open(window_id: String) -> bool:
	return active_window_ids.has(window_id)


func get_window_occurrence_id(window_id: String) -> int:
	return int(active_window_occurrences.get(window_id, 0))


func has_open_window_of_type(wtype: PFAttackWindow.WindowType) -> bool:
	for wid in active_window_ids.keys():
		var rec: Dictionary = active_window_ids[wid] as Dictionary
		var w: PFAttackWindow = rec.get("window", null) as PFAttackWindow
		if w != null and w.window_type == wtype:
			return true
	return false


func get_open_windows_of_type(wtype: PFAttackWindow.WindowType) -> Array[PFAttackWindow]:
	var out: Array[PFAttackWindow] = []
	for wid in active_window_ids.keys():
		var rec: Dictionary = active_window_ids[wid] as Dictionary
		var w: PFAttackWindow = rec.get("window", null) as PFAttackWindow
		if w != null and w.window_type == wtype:
			out.append(w)
	return out


func is_hitbox_active(hitbox_id: String) -> bool:
	return is_running() and active_hitbox_ids.has(hitbox_id)


func get_hitbox_owner_windows(hitbox_id: String) -> Array[String]:
	var out: Array[String] = []
	if active_hitbox_owners.has(hitbox_id):
		for w in (active_hitbox_owners[hitbox_id] as Array):
			out.append(String(w))
	return out


func get_charge_damage_multiplier() -> float:
	if definition == null or not definition.is_chargeable:
		return 1.0
	return lerpf(1.0, maxf(1.0, definition.max_charge_damage_multiplier), clampf(charge_ratio, 0.0, 1.0))


func get_charge_poise_multiplier() -> float:
	if definition == null or not definition.is_chargeable:
		return 1.0
	return lerpf(1.0, maxf(1.0, definition.max_charge_poise_multiplier), clampf(charge_ratio, 0.0, 1.0))


func record_hit_result(res: PFHitResult) -> void:
	if res == null:
		return
	hit_results.append(res)
	if hit_results.size() > 64:
		hit_results.pop_front()
	if res.is_accepted_hit():
		hit_count += 1
		confirmed_hit = true
		if res.target_entity_id != 0 and not hit_targets.has(res.target_entity_id):
			hit_targets.append(res.target_entity_id)
	if res.blocked:
		confirmed_block = true
	if res.parried:
		confirmed_parry = true
	if res.critical_hit:
		confirmed_crit = true
	if res.guard_broken:
		confirmed_guard_break = true
	if res.killed_target:
		confirmed_kill = true


func release_charge() -> bool:
	if current_phase != Phase.CHARGING:
		return false
	is_charge_released = true
	if definition != null and definition.max_charge_sec > 0.001:
		var eff_min: float = minf(definition.min_charge_sec, definition.max_charge_sec)
		var span: float = maxf(0.001, definition.max_charge_sec - eff_min)
		charge_ratio = clampf((charge_elapsed - eff_min) / span, 0.0, 1.0)
	else:
		charge_ratio = 1.0
	previous_phase = current_phase
	current_phase = Phase.STARTUP if (definition == null or definition.startup_duration > 0.00001) else Phase.ACTIVE
	elapsed_time = 0.0
	previous_elapsed_time = 0.0
	return true


func get_debug_dict() -> Dictionary:
	var open_wins: PackedStringArray = PackedStringArray()
	for k in active_window_ids.keys():
		open_wins.append(String(k))
	var open_hbs: PackedStringArray = PackedStringArray()
	for k in active_hitbox_ids.keys():
		open_hbs.append(String(k))
	return {
		"attack_instance_id": attack_instance_id,
		"ability_activation_id": ability_activation_id,
		"animation_playback_instance_id": animation_playback_instance_id,
		"owner_token": owner_token,
		"attack_id": definition.attack_id if definition != null else "",
		"phase": get_phase_name(),
		"elapsed_time": elapsed_time,
		"charge_ratio": charge_ratio,
		"committed": committed,
		"open_windows": open_wins,
		"active_hitboxes": open_hbs,
		"hit_count": hit_count,
		"confirmed_hit": confirmed_hit,
		"confirmed_block": confirmed_block,
		"confirmed_parry": confirmed_parry,
		"pending_natural_completion": pending_natural_completion,
		"window_transition_count": window_transitions.size(),
		"cancellation_reason": cancellation_reason,
	}
