class_name PFStudioRuntimeDebuggerBridge
extends RefCounted
## Минимальный безопасный runtime-to-editor диагностический мост (Pixel Forge Studio v1.0.2, §§34-42).
##
## Строгие гарантии:
## - 0 нагрузки в релизных сборках (`OS.is_debug_build()` и `EngineDebugger.is_active()`);
## - Читает ТОЛЬКО публичные API снимков Framework (`get_debug_snapshot()`, `get_final_animation_snapshot()`,
##   `get_diagnostics_snapshot()`) — ZERO приватных полей и ZERO повторных IK solve!
## - Персонажи идентифицируются строго по `(actor_instance_id, actor_node_path)` — 20 врагов с
##   одинаковым именем НИКОГДА не перезаписывают и не троттлят друг друга!

const MIN_SNAP_INTERVAL_MSEC := 100
static var _last_snap_msec: Dictionary = {} # "gp:<instance_id>" | "an:<instance_id>" -> int msec


static func is_debugger_connected() -> bool:
	return OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active()


static func build_combat_hit_payload(attacker_name: String, target_name: String, hit_result: Object, attacker_node: Node = null, target_node: Node = null) -> Dictionary:
	if hit_result == null:
		return {}
	var atk_id: int = attacker_node.get_instance_id() if (attacker_node != null and is_instance_valid(attacker_node)) else 0
	var tgt_id: int = target_node.get_instance_id() if (target_node != null and is_instance_valid(target_node)) else 0
	var atk_path: String = String(attacker_node.get_path()) if (attacker_node != null and is_instance_valid(attacker_node) and attacker_node.is_inside_tree()) else attacker_name
	var tgt_path: String = String(target_node.get_path()) if (target_node != null and is_instance_valid(target_node) and target_node.is_inside_tree()) else target_name
	var h_dmg: float = float(hit_result.get("actual_health_damage")) if hit_result.get("actual_health_damage") != null else float(hit_result.get("final_health_damage"))
	var s_dmg: float = float(hit_result.get("actual_shield_damage")) if hit_result.get("actual_shield_damage") != null else float(hit_result.get("shield_absorbed"))
	return {
		"hit_id": int(hit_result.get("hit_id")),
		"attacker": attacker_name,
		"target": target_name,
		"attacker_instance_id": atk_id,
		"target_instance_id": tgt_id,
		"attacker_path": atk_path,
		"target_path": tgt_path,
		"actor_key": "%d:%s" % [atk_id, atk_path],
		"attack_id": String(hit_result.get("attack_id")),
		"attack_instance_id": int(hit_result.get("attack_instance_id")),
		"outcome": String(hit_result.call("get_outcome_name")) if hit_result.has_method("get_outcome_name") else "HIT",
		"rejection_code": String(hit_result.get("rejection_code")),
		"final_damage": h_dmg,
		"shield_absorbed": s_dmg,
		"poise_damage": float(hit_result.get("poise_damage")),
		"world_tick": int(hit_result.get("world_simulation_tick")),
		"world_contact_time": float(hit_result.get("world_contact_time")),
		"geometry_accuracy": String(hit_result.get("geometry_accuracy")),
		"estimated_error_px": float(hit_result.get("estimated_geom_error_px")),
		"guaranteed_coverage": bool(hit_result.get("guaranteed_coverage")),
	}


static func emit_combat_hit_result(attacker_name: String, target_name: String, hit_result: Object, attacker_node: Node = null, target_node: Node = null) -> void:
	if not is_debugger_connected() or hit_result == null:
		return
	var payload: Dictionary = build_combat_hit_payload(attacker_name, target_name, hit_result, attacker_node, target_node)
	EngineDebugger.send_message("pixel_forge:combat_hit", [payload])


## Собирает полноценный Gameplay Snapshot строго через публичный `PFAbilitySystemComponent.get_debug_snapshot()` (§36).
static func build_gameplay_payload(actor_name: String, asc: Object) -> Dictionary:
	if asc == null or not is_instance_valid(asc):
		return {}
	var snap: Dictionary = asc.call("get_debug_snapshot") as Dictionary if asc.has_method("get_debug_snapshot") else {}
	var target_n: Node = null
	if asc.has_method("get_owner_actor"):
		target_n = asc.call("get_owner_actor") as Node
	if (target_n == null or not is_instance_valid(target_n)) and asc is Node:
		target_n = asc as Node
	var inst_id: int = target_n.get_instance_id() if target_n != null else asc.get_instance_id()
	var npath: String = String(target_n.get_path()) if (target_n != null and target_n.is_inside_tree()) else (actor_name if actor_name != "" else String(snap.get("actor_name", "Actor")))
	var disp_name: String = actor_name if actor_name != "" else String(snap.get("actor_name", target_n.name if target_n != null else "Actor"))

	var attr_map: Dictionary = {}
	var attr_snap: Dictionary = snap.get("attributes", {}) as Dictionary
	for ad_v in (attr_snap.get("attributes", []) as Array):
		if ad_v is Dictionary:
			var ad: Dictionary = ad_v as Dictionary
			attr_map[String(ad.get("attribute_id", ""))] = {
				"base": snappedf(float(ad.get("base", 0.0)), 0.01),
				"current": snappedf(float(ad.get("effective", 0.0)), 0.01),
				"min": snappedf(float(ad.get("min", 0.0)), 0.01),
				"max": snappedf(float(ad.get("max", 0.0)), 0.01),
			}

	var tag_names: Array[String] = []
	var tag_sources: Array[Dictionary] = []
	var tag_snap: Dictionary = snap.get("tags", {}) as Dictionary
	for td_v in (tag_snap.get("tags", []) as Array):
		if td_v is Dictionary:
			var td: Dictionary = td_v as Dictionary
			var t_nm: String = String(td.get("tag", ""))
			tag_names.append(t_nm)
			tag_sources.append({
				"tag": t_nm,
				"count": int(td.get("count", 0)),
				"sources": Array(td.get("sources", PackedStringArray())),
			})

	return {
		"actor": disp_name,
		"actor_instance_id": inst_id,
		"actor_node_path": npath,
		"stable_actor_key": String(snap.get("stable_actor_key", disp_name)),
		"actor_key": "%d:%s" % [inst_id, npath],
		"tick": int(snap.get("simulation_tick", 0)),
		"game_time": snappedf(float(snap.get("game_time", 0.0)), 0.001),
		"attributes": attr_map,
		"tags": tag_names,
		"tag_sources": tag_sources,
		"active_abilities": snap.get("active_abilities", []),
		"active_effects": snap.get("active_effects", []),
		"cooldowns": snap.get("cooldowns", []),
		"last_activation_failure": snap.get("last_activation_failure", {}),
	}


static func emit_gameplay_snapshot(actor_name: String, asc: Object, force: bool = false) -> void:
	if not is_debugger_connected() or asc == null or not is_instance_valid(asc):
		return
	var key: String = "gp:%d" % asc.get_instance_id()
	var now: int = Time.get_ticks_msec()
	if not force and _last_snap_msec.has(key) and (now - int(_last_snap_msec[key])) < MIN_SNAP_INTERVAL_MSEC:
		return
	_last_snap_msec[key] = now
	var payload: Dictionary = build_gameplay_payload(actor_name, asc)
	EngineDebugger.send_message("pixel_forge:gameplay_snap", [payload])


## Собирает полноценный Animation Snapshot строго через публичные API (`get_final_animation_snapshot` & `get_diagnostics_snapshot`, §37).
static func build_animation_payload(actor_name: String, controller: Object) -> Dictionary:
	if controller == null or not is_instance_valid(controller):
		return {}
	var final_snap: Dictionary = controller.call("get_final_animation_snapshot") as Dictionary if controller.has_method("get_final_animation_snapshot") else {}
	var diag: Dictionary = controller.call("get_diagnostics_snapshot") as Dictionary if controller.has_method("get_diagnostics_snapshot") else {}
	var owner_n: Node = null
	if controller is Node:
		var cn: Node = controller as Node
		var par: Node = cn.get_parent()
		owner_n = par if (par != null and not (par is Window) and not (par is Viewport)) else cn
	var inst_id: int = owner_n.get_instance_id() if owner_n != null else controller.get_instance_id()
	var npath: String = String(owner_n.get_path()) if (owner_n != null and owner_n.is_inside_tree()) else actor_name
	var disp_name: String = actor_name if actor_name != "" else (String(owner_n.name) if owner_n != null else "Actor")

	var log_socks: Dictionary = {}
	for k in (final_snap.get("logical_sockets", {}) as Dictionary).keys():
		var v: Variant = (final_snap["logical_sockets"] as Dictionary)[k]
		if v is Vector2:
			log_socks[String(k)] = [snappedf((v as Vector2).x, 0.1), snappedf((v as Vector2).y, 0.1)]
	var vis_socks: Dictionary = {}
	for k2 in (final_snap.get("visual_sockets", {}) as Dictionary).keys():
		var v2: Variant = (final_snap["visual_sockets"] as Dictionary)[k2]
		if v2 is Vector2:
			vis_socks[String(k2)] = [snappedf((v2 as Vector2).x, 0.1), snappedf((v2 as Vector2).y, 0.1)]
	var vis_contacts: Dictionary = {}
	for k3 in (final_snap.get("visual_contacts", {}) as Dictionary).keys():
		var v3: Variant = (final_snap["visual_contacts"] as Dictionary)[k3]
		if v3 is Vector2:
			vis_contacts[String(k3)] = [snappedf((v3 as Vector2).x, 0.1), snappedf((v3 as Vector2).y, 0.1)]

	return {
		"actor": disp_name,
		"actor_instance_id": inst_id,
		"actor_node_path": npath,
		"actor_key": "%d:%s" % [inst_id, npath],
		"tick": int(controller.get("diag_step_count")),
		"display_mode": int(diag.get("display_mode", controller.get("display_mode"))),
		"loco_state": String(diag.get("loco_state", "")),
		"gait_phase": snappedf(float(diag.get("gait_phase", 0.0)), 0.001),
		"active_clip": str(final_snap.get("clip_name", "")),
		"visual_authority": str(final_snap.get("visual_authority", "logical")),
		"playback_instance_id": int(final_snap.get("playback_instance_id", 0)),
		"layers": diag.get("layers", []),
		"contacts": {
			"feet": diag.get("feet", {}),
			"visual_contacts": vis_contacts,
			"confirmed_steps": diag.get("confirmed_steps", []),
		},
		"logical_sockets": log_socks,
		"visual_sockets": vis_socks,
	}


static func emit_animation_snapshot(actor_name: String, controller: Object, force: bool = false) -> void:
	if not is_debugger_connected() or controller == null or not is_instance_valid(controller):
		return
	var key: String = "an:%d" % controller.get_instance_id()
	var now: int = Time.get_ticks_msec()
	if not force and _last_snap_msec.has(key) and (now - int(_last_snap_msec[key])) < MIN_SNAP_INTERVAL_MSEC:
		return
	_last_snap_msec[key] = now
	var payload: Dictionary = build_animation_payload(actor_name, controller)
	EngineDebugger.send_message("pixel_forge:anim_snap", [payload])
