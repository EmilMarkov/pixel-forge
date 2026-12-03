class_name PFStudioRuntimeDebuggerBridge
extends RefCounted
## Минимальный безопасный runtime-to-editor диагностический мост (§52, Golden Workflow F).
##
## Строгие гарантии:
## - 0 нагрузки в релизных сборках (`OS.is_debug_build()` и `EngineDebugger.is_active()`);
## - Только чтение ограниченных снимков состояния — никакого удалённого исполнения кода;
## - Ограниченная частота отправки снимков (`MIN_SNAP_INTERVAL_MSEC`).

const MIN_SNAP_INTERVAL_MSEC := 100
static var _last_snap_msec: Dictionary = {}


static func is_debugger_connected() -> bool:
	return OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active()


static func emit_combat_hit_result(attacker_name: String, target_name: String, hit_result: Object) -> void:
	if not is_debugger_connected() or hit_result == null:
		return
	var payload: Dictionary = {
		"attacker": attacker_name,
		"target": target_name,
		"attack_id": String(hit_result.get("attack_id")),
		"outcome": String(hit_result.call("get_outcome_name")) if hit_result.has_method("get_outcome_name") else "HIT",
		"rejection_code": String(hit_result.get("rejection_code")),
		"final_damage": float(hit_result.get("final_health_damage")),
		"shield_absorbed": float(hit_result.get("shield_absorbed")),
		"poise_damage": float(hit_result.get("poise_damage")),
		"world_tick": int(hit_result.get("world_simulation_tick")),
		"world_contact_time": float(hit_result.get("world_contact_time")),
		"geometry_accuracy": String(hit_result.get("geometry_accuracy")),
		"estimated_error_px": float(hit_result.get("estimated_geom_error_px")),
		"guaranteed_coverage": bool(hit_result.get("guaranteed_coverage")),
	}
	EngineDebugger.send_message("pixel_forge:combat_hit", [payload])


static func emit_gameplay_snapshot(actor_name: String, asc: Object) -> void:
	if not is_debugger_connected() or asc == null:
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_last_snap_msec.get("gp:" + actor_name, 0)) < MIN_SNAP_INTERVAL_MSEC:
		return
	_last_snap_msec["gp:" + actor_name] = now
	var attrs: Dictionary = {}
	if asc.has_method("get_attribute_ids"):
		for aid in asc.call("get_attribute_ids"):
			attrs[String(aid)] = snappedf(float(asc.call("get_attribute_value", String(aid))), 0.01)
	var tag_arr: Array[String] = []
	var tc: Object = asc.get("tags") as Object
	if tc != null and tc.has_method("get_all_tags"):
		for t in tc.call("get_all_tags"):
			tag_arr.append(String(t))
	var payload: Dictionary = {
		"actor": actor_name,
		"tick": int(asc.get("simulation_tick")),
		"game_time": float(asc.get("game_time")),
		"attributes": attrs,
		"tags": tag_arr,
		"active_abilities": [],
		"active_effects": [],
		"cooldowns": {},
	}
	EngineDebugger.send_message("pixel_forge:gameplay_snap", [payload])


static func emit_animation_snapshot(actor_name: String, controller: Object) -> void:
	if not is_debugger_connected() or controller == null:
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_last_snap_msec.get("an:" + actor_name, 0)) < MIN_SNAP_INTERVAL_MSEC:
		return
	_last_snap_msec["an:" + actor_name] = now
	var payload: Dictionary = {
		"actor": actor_name,
		"display_mode": int(controller.get("display_mode")),
		"layers": {},
		"contacts": {},
		"logical_sockets": {},
		"visual_sockets": {},
	}
	EngineDebugger.send_message("pixel_forge:anim_snap", [payload])
