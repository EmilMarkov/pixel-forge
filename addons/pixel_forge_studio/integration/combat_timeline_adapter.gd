@tool
class_name PFStudioCombatTimelineAdapter
extends PFTimelineAdapter
## Адаптер общего Timeline к реальному `PFAttackDefinition` через `PFCombatTimelineContract` (§§44-45, §56, S14, S16).
##
## Гарантии:
## - НЕ дублирует `PFAttackDefinition` — редактирует сам Resource напрямую с Compound Undo/Redo;
## - НЕ мутирует незаметно абсолютные времена других окон при изменении длительности фазы (§56);
## - Честно различает Authored [A], Derived [D] и Estimated [E] времена событий (§45)!

const CONTRACT_SCRIPT_PATH := "res://addons/pixel_forge/combat/attacks/pf_combat_timeline_contract.gd"

var _contract_cache: Dictionary = {}
var _window_map: Dictionary = {} # item_id -> Resource (PFAttackWindow)


func build_model() -> PFTimelineModel:
	var m := PFTimelineModel.new()
	_window_map.clear()
	_contract_cache.clear()
	if source_resource == null:
		return m

	var contract_scr: Script = load(CONTRACT_SCRIPT_PATH) as Script if FileAccess.file_exists(CONTRACT_SCRIPT_PATH) else null
	if contract_scr != null and contract_scr.has_method("build_from_attack"):
		_contract_cache = contract_scr.call("build_from_attack", source_resource, null) as Dictionary

	var t_st: float = float(source_resource.get("startup_duration"))
	var t_ac: float = float(source_resource.get("active_duration"))
	var t_rc: float = float(source_resource.get("recovery_duration"))
	var tot: float = maxf(0.05, t_st + t_ac + t_rc)
	m.duration_sec = tot
	m.artistic_fps = 12.0
	m.simulation_hz = 60.0

	# Дорожки (§56 — разделяем Combo и Cancel для чистой читаемости без наложения меток!)
	m.tracks.append(PFTimelineModel.make_track("phases", "Attack Phases", "phase", "startup"))
	m.tracks.append(PFTimelineModel.make_track("hitbox", "Hitbox Windows", "hitbox", "active"))
	m.tracks.append(PFTimelineModel.make_track("combo", "Combo Windows", "combo", "combo"))
	m.tracks.append(PFTimelineModel.make_track("cancel", "Cancel Windows", "cancel", "cancel"))
	m.tracks.append(PFTimelineModel.make_track("defense", "Armor / Defense", "defense", "defense"))
	m.tracks.append(PFTimelineModel.make_track("events", "Anim Events & Cues", "event", "event"))

	# 1. Фазы Startup / Active / Recovery (редактируются изменением длительности фазы, без скрытого сдвига других окон! §56)
	m.items.append(PFTimelineModel.make_item(
		"phase:startup", "phases", "Startup (%.2fs)" % t_st, 0.0, t_st,
		"interval", "startup", true, PFTimelineModel.PROVENANCE_AUTHORED, source_resource, {"phase": "startup"}
	))
	m.items.append(PFTimelineModel.make_item(
		"phase:active", "phases", "Active (%.2fs)" % t_ac, t_st, t_st + t_ac,
		"interval", "active", true, PFTimelineModel.PROVENANCE_AUTHORED, source_resource, {"phase": "active"}
	))
	m.items.append(PFTimelineModel.make_item(
		"phase:recovery", "phases", "Recovery (%.2fs)" % t_rc, t_st + t_ac, tot,
		"interval", "recovery", true, PFTimelineModel.PROVENANCE_AUTHORED, source_resource, {"phase": "recovery"}
	))

	# 2. Реальные окна PFAttackWindow (Authored если явно заданы в attack_windows, Derived если авто-генерированы!)
	var authored_wins_v: Variant = source_resource.get("attack_windows")
	var authored_wins: Array = authored_wins_v as Array if authored_wins_v is Array else []
	var eff_wins: Array = source_resource.call("get_effective_windows") as Array if source_resource.has_method("get_effective_windows") else authored_wins

	for i in eff_wins.size():
		var w: Resource = eff_wins[i] as Resource
		if w == null:
			continue
		var is_authored: bool = authored_wins.has(w)
		var wid: String = String(w.get("window_id"))
		var wtype_i: int = int(w.get("window_type"))
		var ws: float = float(w.get("start_time_sec"))
		var we: float = float(w.get("end_time_sec"))
		var track_id: String = "hitbox"
		var role: String = "active"
		if wtype_i == 0 or wtype_i == 1: # DAMAGE / HITBOX
			track_id = "hitbox"; role = "active"
		elif wtype_i == 6: # COMBO
			track_id = "combo"; role = "combo"
		elif wtype_i == 7: # CANCEL
			track_id = "cancel"; role = "cancel"
		elif wtype_i == 3 or wtype_i == 4 or wtype_i == 5: # INVULNERABILITY / ARMOR / PARRY
			track_id = "defense"; role = "defense"
		else:
			track_id = "events"; role = "animation"

		var iid: String = "win:%d:%s" % [i, wid]
		_window_map[iid] = w
		var prov: String = PFTimelineModel.PROVENANCE_AUTHORED if is_authored else PFTimelineModel.PROVENANCE_DERIVED
		m.items.append(PFTimelineModel.make_item(
			iid, track_id, "%s (%.2f–%.2fs)" % [wid, ws, we], ws, we,
			"interval", role, true, prov, w, {"window_index": i, "window_id": wid, "is_authored": is_authored}
		))

		# Анимационные события открытия/закрытия окна: ЧЕСТНО помечаем [E] Estimated, т.к. время взято из настроенных границ окна (§45)!
		var open_ev: String = String(w.get("open_event_name"))
		var close_ev: String = String(w.get("close_event_name"))
		if open_ev != "":
			m.items.append(PFTimelineModel.make_item(
				"ev_open:%d:%s" % [i, wid], "events", "Ev:%s" % open_ev, ws, -1.0,
				"event", "event", false, PFTimelineModel.PROVENANCE_ESTIMATED, w, {"event": open_ev, "note": "Estimated from configured window start (not clip-resolved)"}
			))
		if close_ev != "":
			m.items.append(PFTimelineModel.make_item(
				"ev_close:%d:%s" % [i, wid], "events", "Ev:%s" % close_ev, we, -1.0,
				"event", "event", false, PFTimelineModel.PROVENANCE_ESTIMATED, w, {"event": close_ev, "note": "Estimated from configured window end (not clip-resolved)"}
			))

	# 3. Gameplay Cues (Derived / Estimated)
	var swing_cue: String = String(source_resource.get("swing_cue_tag"))
	if swing_cue != "":
		m.items.append(PFTimelineModel.make_item(
			"cue:swing", "events", "Cue:" + swing_cue, 0.0, -1.0,
			"point", "vfx", false, PFTimelineModel.PROVENANCE_DERIVED, source_resource, {"cue_tag": swing_cue}
		))
	var dp: Resource = source_resource.get("damage_profile") as Resource
	if dp != null and String(dp.get("cue_tag")) != "":
		m.items.append(PFTimelineModel.make_item(
			"cue:hit", "events", "Cue:" + String(dp.get("cue_tag")), t_st, -1.0,
			"point", "vfx", false, PFTimelineModel.PROVENANCE_ESTIMATED, dp, {"cue_tag": String(dp.get("cue_tag"))}
		))

	return m


func get_cached_contract() -> Dictionary:
	return _contract_cache.duplicate(true)


func validate_edit(item_id: String, new_start: float, new_end: float) -> Dictionary:
	if new_start < 0.0 or new_end < new_start + 0.005:
		return {"ok": false, "reason": "minimum_duration_5ms"}
	if item_id.begins_with("phase:"):
		if new_end - new_start < 0.01 and item_id == "phase:active":
			return {"ok": false, "reason": "active_phase_min_10ms"}
	return {"ok": true}


func capture_edit_snapshot(item_id: String) -> Variant:
	if source_resource == null:
		return {}
	if item_id.begins_with("phase:"):
		return {
			"kind": "phase",
			"startup_duration": float(source_resource.get("startup_duration")),
			"active_duration": float(source_resource.get("active_duration")),
			"recovery_duration": float(source_resource.get("recovery_duration")),
		}
	if _window_map.has(item_id):
		var w: Resource = _window_map[item_id] as Resource
		var authored_v: Variant = source_resource.get("attack_windows")
		var is_auth: bool = authored_v is Array and (authored_v as Array).has(w)
		return {
			"kind": "window" if is_auth else "derived_active_phase",
			"window": w,
			"start_time_sec": float(w.get("start_time_sec")),
			"end_time_sec": float(w.get("end_time_sec")),
			"startup_duration": float(source_resource.get("startup_duration")),
			"active_duration": float(source_resource.get("active_duration")),
		}
	return {}


func preview_edit(item_id: String, new_start: float, new_end: float) -> Variant:
	var snap: Dictionary = capture_edit_snapshot(item_id) as Dictionary
	if snap.is_empty():
		return snap
	var kind: String = String(snap.get("kind", ""))
	if kind == "phase":
		var dur: float = maxf(0.01, new_end - new_start)
		if item_id == "phase:startup":
			snap["startup_duration"] = maxf(0.0, new_end)
		elif item_id == "phase:active":
			snap["active_duration"] = maxf(0.01, dur)
		elif item_id == "phase:recovery":
			snap["recovery_duration"] = maxf(0.0, dur)
	elif kind == "window":
		snap["start_time_sec"] = maxf(0.0, new_start)
		snap["end_time_sec"] = maxf(new_start + 0.01, new_end)
	elif kind == "derived_active_phase":
		# Если у атаки нет явных окон и используется авто-окно фазы Active — обновляем фазы напрямую!
		snap["startup_duration"] = maxf(0.0, new_start)
		snap["active_duration"] = maxf(0.01, new_end - new_start)
	return snap


func apply_edit_snapshot(_item_id: String, snapshot: Variant) -> void:
	if source_resource == null or not (snapshot is Dictionary):
		return
	var snap: Dictionary = snapshot as Dictionary
	var kind: String = String(snap.get("kind", ""))
	if kind == "phase":
		source_resource.set("startup_duration", float(snap["startup_duration"]))
		source_resource.set("active_duration", float(snap["active_duration"]))
		source_resource.set("recovery_duration", float(snap["recovery_duration"]))
	elif kind == "window":
		var w: Resource = snap.get("window", null) as Resource
		if w != null:
			w.set("start_time_sec", float(snap["start_time_sec"]))
			w.set("end_time_sec", float(snap["end_time_sec"]))
	elif kind == "derived_active_phase":
		source_resource.set("startup_duration", float(snap["startup_duration"]))
		source_resource.set("active_duration", float(snap["active_duration"]))
	source_resource.emit_changed()
	if studio_context != null:
		var doc: PFStudioDocument = studio_context.document_manager.find_by_resource(source_resource)
		if doc != null:
			studio_context.document_manager.mark_dirty(doc.document_id, true)
			studio_context.validate_document(doc)


func get_edit_action_name(item_id: String) -> String:
	return "Combat Timeline: Edit " + item_id
