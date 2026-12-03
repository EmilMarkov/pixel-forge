@tool
class_name PFComboDefinition
extends Resource
## Data-driven ориентированный граф боевых комбинаций (Pixel Forge v5.1, §§46-49).
##
## Поддерживает:
## - Последовательные комбо (Light 1 -> Light 2 -> Light 3);
## - Ветвящиеся комбо (Light 1 -> Light 2 или Heavy Finisher);
## - Контекстные комбо (airborne, post-parry, charged, required_tags, blocked_tags);
## - Циклические комбо с жёстким лимитом `max_cycle_loops` (исключает случайный бесконечный цикл!);
## - Hit-Confirm требования (ANY / ON_HIT / ON_BLOCK / ON_PARRY / ON_WHIFF / ON_CRIT / ON_GUARD_BREAK / ON_KILL).

enum HitConfirmRequirement {
	ANY = 0,
	ON_HIT = 1,
	ON_BLOCK = 2,
	ON_PARRY = 3,
	ON_WHIFF = 4,
	ON_CRIT = 5,
	ON_GUARD_BREAK = 6,
	ON_KILL = 7,
}

@export var combo_id: String = "default_combo"
@export var combo_reset_timeout_sec: float = 0.75
@export var max_cycle_loops: int = 3
@export var reset_on_interruption: bool = true
@export var reset_on_death: bool = true
@export var reset_on_movement_state_change: bool = false

## Точки входа из нейтрального состояния:
## [{ "action_id": String, "attack_id": String, "node_id": String, "required_tags": PackedStringArray, "blocked_tags": PackedStringArray, "priority": int }]
@export var entry_nodes: Array[Dictionary] = []

## Граф переходов:
## [{ "from_node_id": String, "to_node_id": String, "to_attack_id": String, "action_id": String,
##    "hit_confirm": HitConfirmRequirement (int), "require_combo_window": bool,
##    "required_tags": PackedStringArray, "blocked_tags": PackedStringArray,
##    "target_required_tags": PackedStringArray, "priority": int, "is_cycle_link": bool }]
@export var transitions: Array[Dictionary] = []


func add_entry(
	action_id: String,
	attack_id: String,
	node_id: String = "",
	req_tags: PackedStringArray = PackedStringArray(),
	blk_tags: PackedStringArray = PackedStringArray(),
	priority: int = 10
) -> void:
	entry_nodes.append({
		"action_id": action_id,
		"attack_id": attack_id,
		"node_id": node_id if node_id != "" else attack_id,
		"required_tags": req_tags,
		"blocked_tags": blk_tags,
		"priority": priority,
	})


func add_transition(
	from_node: String,
	action_id: String,
	to_attack_id: String,
	to_node: String = "",
	hit_confirm: HitConfirmRequirement = HitConfirmRequirement.ANY,
	require_window: bool = true,
	req_tags: PackedStringArray = PackedStringArray(),
	blk_tags: PackedStringArray = PackedStringArray(),
	priority: int = 10,
	is_cycle: bool = false
) -> void:
	transitions.append({
		"from_node_id": from_node,
		"to_node_id": to_node if to_node != "" else to_attack_id,
		"to_attack_id": to_attack_id,
		"action_id": action_id,
		"hit_confirm": int(hit_confirm),
		"require_combo_window": require_window,
		"required_tags": req_tags,
		"blocked_tags": blk_tags,
		"target_required_tags": PackedStringArray(),
		"priority": priority,
		"is_cycle_link": is_cycle,
	})


func validate(known_attack_ids: PackedStringArray = PackedStringArray()) -> Array[String]:
	var errs: Array[String] = []
	if combo_id.strip_edges().is_empty():
		errs.append("PFComboDefinition: combo_id is empty.")
	var known_nodes: Dictionary = {}
	for e in entry_nodes:
		var nid: String = String(e.get("node_id", ""))
		var aid: String = String(e.get("attack_id", ""))
		if nid != "":
			known_nodes[nid] = true
		if not known_attack_ids.is_empty() and not known_attack_ids.has(aid):
			errs.append("Combo '%s': entry references unknown attack_id '%s'." % [combo_id, aid])
	for tr in transitions:
		var tid: String = String(tr.get("to_node_id", ""))
		var aid: String = String(tr.get("to_attack_id", ""))
		if tid != "":
			known_nodes[tid] = true
		if not known_attack_ids.is_empty() and not known_attack_ids.has(aid):
			errs.append("Combo '%s': transition references unknown attack_id '%s'." % [combo_id, aid])
	for tr in transitions:
		var fid: String = String(tr.get("from_node_id", ""))
		if fid != "" and not known_nodes.has(fid):
			errs.append("Combo '%s': transition from unknown node '%s'." % [combo_id, fid])
	return errs
