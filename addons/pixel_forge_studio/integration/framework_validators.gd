@tool
class_name PFStudioFrameworkValidators
extends RefCounted
## Валидаторы Gameplay (§66), Combat (§67) и Animation (§68) без жёстких зависимостей на уровне парсера!
##
## Строгие правила:
## - НЕ считает любое перекрытие Attack Windows ошибкой (§67);
## - НЕ утверждает отсутствие сокета, если у валидатора нет контекста конкретного рига — честно фиксирует info (§67)!


static func register_all(ctx: PFStudioContext) -> void:
	if ctx == null or ctx.validation_service == null:
		return
	# Gameplay (§66)
	ctx.register_validator("PFGameplayAbility", Callable(PFStudioFrameworkValidators, "validate_ability"))
	ctx.register_validator("PFGameplayEffect", Callable(PFStudioFrameworkValidators, "validate_effect"))
	ctx.register_validator("PFAttributeDefinition", Callable(PFStudioFrameworkValidators, "validate_attribute"))
	# Combat (§67)
	ctx.register_validator("PFAttackDefinition", Callable(PFStudioFrameworkValidators, "validate_attack"))
	ctx.register_validator("PFComboDefinition", Callable(PFStudioFrameworkValidators, "validate_combo"))
	ctx.register_validator("PFDefenseProfile", Callable(PFStudioFrameworkValidators, "validate_defense_profile"))
	# Animation (§68)
	ctx.register_validator("PFPixelPoseClip", Callable(PFStudioFrameworkValidators, "validate_pose_clip"))
	ctx.register_validator("PFRigProfile", Callable(PFStudioFrameworkValidators, "validate_rig_profile"))


static func validate_ability(res: Resource, ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var aid: String = String(res.get("ability_id")).strip_edges()
	if aid == "":
		out.append(PFStudioValidationService.make_issue("error", "ABILITY_MISSING_ID", "Ability ID is empty.", res, "ability_id", null, "Set a unique snake_case ability_id."))
	else:
		_check_duplicate_project_id("PFGameplayAbility", aid, res, ctx, out)

	var cd: float = float(res.get("cooldown_sec"))
	if is_nan(cd) or is_inf(cd) or cd < 0.0:
		out.append(PFStudioValidationService.make_issue("error", "ABILITY_INVALID_COOLDOWN", "Cooldown must be >= 0.0s (got %.3f)." % cd, res, "cooldown_sec", null, "Set cooldown_sec >= 0.0."))

	var costs_v: Variant = res.get("costs")
	if costs_v is Dictionary:
		for k in (costs_v as Dictionary).keys():
			var amt: float = float((costs_v as Dictionary)[k])
			if is_nan(amt) or is_inf(amt) or amt < 0.0:
				out.append(PFStudioValidationService.make_issue("error", "ABILITY_INVALID_COST", "Negative/NaN cost for '%s' (%.2f)." % [String(k), amt], res, "costs"))

	# Проверка неизвестных / синтаксически некорректных тегов (реальные поля PFGameplayAbility!)
	var known_reg: Object = _load_default_tag_registry()
	for prop in ["required_tags", "blocked_tags", "granted_tags_while_active", "ability_tags", "cooldown_tags"]:
		var tags_v: Variant = res.get(prop)
		if tags_v is PackedStringArray or tags_v is Array:
			for tv in tags_v:
				var ts: String = String(tv).strip_edges()
				if ts == "":
					continue
				if not _is_valid_tag_syntax(ts):
					out.append(PFStudioValidationService.make_issue("error", "INVALID_GAMEPLAY_TAG", "Invalid tag syntax '%s' in %s." % [ts, prop], res, prop))
				elif known_reg != null and known_reg.has_method("has_registered_tag") and not bool(known_reg.call("has_registered_tag", ts)):
					out.append(PFStudioValidationService.make_issue("warning", "UNKNOWN_GAMEPLAY_TAG", "Tag '%s' in %s is not in the default tag registry." % [ts, prop], res, prop, null, "Register custom tag or check spelling."))

	return out


static func validate_effect(res: Resource, ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var eid: String = String(res.get("effect_id")).strip_edges()
	if eid == "":
		out.append(PFStudioValidationService.make_issue("error", "EFFECT_MISSING_ID", "Effect ID is empty.", res, "effect_id"))
	else:
		_check_duplicate_project_id("PFGameplayEffect", eid, res, ctx, out)
	var dur_pol: int = int(res.get("duration_policy"))
	var dur_s: float = float(res.get("duration_sec"))
	if dur_pol == 1 and dur_s <= 0.0:
		out.append(PFStudioValidationService.make_issue("error", "EFFECT_ZERO_DURATION", "HAS_DURATION effect has duration_sec <= 0.", res, "duration_sec"))
	var per: float = float(res.get("period_sec"))
	if per < 0.0:
		out.append(PFStudioValidationService.make_issue("error", "EFFECT_NEGATIVE_PERIOD", "period_sec must be >= 0.", res, "period_sec"))
	return out


static func validate_attribute(res: Resource, _ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var aid: String = String(res.get("attribute_id")).strip_edges()
	if aid == "":
		out.append(PFStudioValidationService.make_issue("error", "ATTR_MISSING_ID", "Attribute ID is empty.", res, "attribute_id"))
	var min_v: float = float(res.get("min_value"))
	var max_v: float = float(res.get("max_value"))
	if min_v > max_v:
		out.append(PFStudioValidationService.make_issue("error", "ATTR_RANGE_INVERTED", "min_value (%.2f) > max_value (%.2f)." % [min_v, max_v], res, "min_value"))
	return out


static func validate_attack(res: Resource, ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var atk_id: String = String(res.get("attack_id")).strip_edges()
	if atk_id == "":
		out.append(PFStudioValidationService.make_issue("error", "ATTACK_MISSING_ID", "Attack ID is empty.", res, "attack_id"))
	else:
		_check_duplicate_project_id("PFAttackDefinition", atk_id, res, ctx, out)

	var t_st: float = float(res.get("startup_duration"))
	var t_ac: float = float(res.get("active_duration"))
	var t_rc: float = float(res.get("recovery_duration"))
	if t_st < 0.0 or t_ac <= 0.0 or t_rc < 0.0:
		out.append(PFStudioValidationService.make_issue("error", "ATTACK_NEGATIVE_DURATION", "Invalid phase durations (startup=%.2f, active=%.2f, recovery=%.2f)." % [t_st, t_ac, t_rc], res, "active_duration"))

	var dp: Resource = res.get("damage_profile") as Resource
	if dp == null:
		out.append(PFStudioValidationService.make_issue("warning", "ATTACK_MISSING_DAMAGE_PROFILE", "No DamageProfile assigned to attack '%s'." % atk_id, res, "damage_profile", null, "Assign a PFDamageProfile resource."))

	var hb_ids: Dictionary = {}
	var hbs: Array = res.get("hitboxes") as Array if res.get("hitboxes") is Array else []
	if hbs.is_empty():
		out.append(PFStudioValidationService.make_issue("info", "ATTACK_NO_HITBOXES", "Attack '%s' has no Hitbox definitions yet." % atk_id, res, "hitboxes"))
	var has_socket_hb: bool = false
	for hb_v in hbs:
		var hb: Resource = hb_v as Resource
		if hb == null:
			continue
		var hbid: String = String(hb.get("hitbox_id"))
		if hbid != "":
			hb_ids[hbid] = true
		var budget: int = int(hb.get("max_sweep_substeps"))
		var max_err: float = float(hb.get("max_geometric_error_px"))
		if bool(hb.get("enable_swept_detection")) and (budget < 1 or max_err <= 0.0):
			out.append(PFStudioValidationService.make_issue("error", "HITBOX_INVALID_SWEEP_BUDGET", "Hitbox '%s' has invalid sweep budget (%d) or error (%.2f)." % [hbid, budget, max_err], res, "hitboxes", hb))
		if String(hb.get("socket_start_name")) != "" or String(hb.get("socket_end_name")) != "":
			has_socket_hb = true

	# Проверка окон (НЕ считаем перекрытие окон ошибкой! §67)
	var wins: Array = res.get("attack_windows") as Array if res.get("attack_windows") is Array else []
	var anim_clip: String = String(res.get("animation_clip"))
	for w_v in wins:
		var w: Resource = w_v as Resource
		if w == null:
			continue
		var wid: String = String(w.get("window_id"))
		var ws: float = float(w.get("start_time_sec"))
		var we: float = float(w.get("end_time_sec"))
		if ws < 0.0 or we < ws:
			out.append(PFStudioValidationService.make_issue("error", "WINDOW_INVALID_RANGE", "Window '%s' has invalid range [%.2f, %.2f]." % [wid, ws, we], res, "attack_windows", w))
		var assoc: PackedStringArray = w.get("associated_hitbox_ids") as PackedStringArray if w.get("associated_hitbox_ids") is PackedStringArray else PackedStringArray()
		for ahb in assoc:
			if not hb_ids.has(String(ahb)):
				out.append(PFStudioValidationService.make_issue("error", "WINDOW_UNKNOWN_HITBOX", "Window '%s' references unknown hitbox '%s'." % [wid, String(ahb)], res, "attack_windows", w))
		var ts_i: int = int(w.get("time_source"))
		if ts_i == 1 and anim_clip == "":
			out.append(PFStudioValidationService.make_issue("warning", "WINDOW_EVENT_WITHOUT_CLIP", "Window '%s' uses ANIMATION_EVENT_DRIVEN but attack has empty animation_clip." % wid, res, "animation_clip", w))
		if ts_i == 1 and String(w.get("open_event_name")) == "":
			out.append(PFStudioValidationService.make_issue("error", "WINDOW_MISSING_OPEN_EVENT", "Event-driven window '%s' has no open_event_name." % wid, res, "attack_windows", w))

	# Честная политика проверки сокетов (§67): не утверждаем отсутствие сокета без данных рига!
	if has_socket_hb and not ctx.has("rig_sockets"):
		out.append(PFStudioValidationService.make_issue("info", "SOCKET_CHECK_SKIPPED_NO_RIG", "Socket existence check skipped: no target rig context provided.", res, "hitboxes"))

	return out


static func validate_combo(res: Resource, _ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cid: String = String(res.get("combo_id")).strip_edges()
	if cid == "":
		out.append(PFStudioValidationService.make_issue("error", "COMBO_MISSING_ID", "Combo ID is empty.", res, "combo_id"))
	var known_nodes: Dictionary = {}
	var entries_v: Variant = res.get("entry_nodes")
	if entries_v is Array:
		for e_v in (entries_v as Array):
			if e_v is Dictionary:
				var nid: String = String((e_v as Dictionary).get("node_id", ""))
				if nid != "":
					known_nodes[nid] = true
	var trans: Array = res.get("transitions") as Array if res.get("transitions") is Array else []
	for tr_v in trans:
		if tr_v is Dictionary:
			var tn: String = String((tr_v as Dictionary).get("to_node_id", (tr_v as Dictionary).get("to_node", "")))
			if tn != "":
				known_nodes[tn] = true
	for tr_v in trans:
		if not (tr_v is Dictionary):
			continue
		var tr: Dictionary = tr_v as Dictionary
		var fn: String = String(tr.get("from_node_id", tr.get("from_node", "")))
		var tn: String = String(tr.get("to_node_id", tr.get("to_node", "")))
		if fn == "" or tn == "" or not known_nodes.has(fn):
			out.append(PFStudioValidationService.make_issue("error", "COMBO_BROKEN_TRANSITION", "Transition '%s -> %s' references missing combo node." % [fn, tn], res, "transitions"))
	return out


static func validate_defense_profile(res: Resource, _ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pp: float = float(res.get("perfect_parry_window_sec"))
	var pa: float = float(res.get("parry_active_window_sec"))
	if pp > pa + 0.0001:
		out.append(PFStudioValidationService.make_issue("warning", "DEFENSE_PERFECT_EXCEEDS_ACTIVE", "perfect_parry_window_sec (%.3fs) > parry_active_window_sec (%.3fs)." % [pp, pa], res, "perfect_parry_window_sec"))
	var pd: float = float(res.get("perfect_dodge_window_sec"))
	var di: float = float(res.get("dodge_iframe_duration_sec"))
	if bool(res.get("enable_perfect_dodge")) and pd > di + 0.0001:
		out.append(PFStudioValidationService.make_issue("warning", "DEFENSE_PERFECT_DODGE_EXCEEDS_IFRAMES", "perfect_dodge_window_sec (%.3fs) > dodge_iframe_duration_sec (%.3fs)." % [pd, di], res, "perfect_dodge_window_sec"))
	return out


static func validate_pose_clip(res: Resource, _ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dur: float = float(res.get("duration"))
	if dur <= 0.0:
		out.append(PFStudioValidationService.make_issue("error", "CLIP_INVALID_DURATION", "Clip duration must be > 0 (got %.3f)." % dur, res, "duration"))
	var kfs: Array = res.get("keyframes") as Array if res.get("keyframes") is Array else []
	if kfs.is_empty():
		out.append(PFStudioValidationService.make_issue("info", "CLIP_EMPTY_KEYFRAMES", "Pose clip has 0 keyframes (valid empty clip; add keyframes in Timeline or Edit Pose).", res, "keyframes"))
	for i in kfs.size():
		var kf: Dictionary = kfs[i] as Dictionary
		var t: float = float(kf.get("time", -1.0))
		if t < 0.0 or t > 1.0:
			out.append(PFStudioValidationService.make_issue("error", "CLIP_KEYFRAME_OUT_OF_RANGE", "Keyframe #%d normalized time %.3f outside [0, 1]." % [i, t], res, "keyframes"))
	var evs: Array = res.get("events") as Array if res.get("events") is Array else []
	for i in evs.size():
		var ev: Dictionary = evs[i] as Dictionary
		var t: float = float(ev.get("time", -1.0))
		var nm: String = String(ev.get("name", "")).strip_edges()
		if nm == "":
			out.append(PFStudioValidationService.make_issue("warning", "CLIP_EVENT_EMPTY_NAME", "Event #%d has empty name." % i, res, "events"))
		if t < 0.0 or t > 1.0:
			out.append(PFStudioValidationService.make_issue("error", "CLIP_EVENT_OUT_OF_RANGE", "Event '%s' time %.3f outside [0, 1]." % [nm, t], res, "events"))
	for cprop in ["contact_windows_near", "contact_windows_far"]:
		var cw: Array = res.get(cprop) as Array if res.get(cprop) is Array else []
		for i in cw.size():
			var v: Vector2 = cw[i] as Vector2
			if v.x < 0.0 or v.y > 1.0 or v.y < v.x:
				out.append(PFStudioValidationService.make_issue("error", "CLIP_CONTACT_INVALID", "%s[%d] = (%.2f, %.2f) is invalid." % [cprop, i, v.x, v.y], res, cprop))
	return out


static func validate_rig_profile(res: Resource, _ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if float(res.get("thigh_len")) <= 0.0 or float(res.get("shin_len")) <= 0.0:
		out.append(PFStudioValidationService.make_issue("error", "RIG_INVALID_LIMB_LEN", "Leg segment lengths must be positive.", res, "thigh_len"))
	return out


static func _check_duplicate_project_id(cls_key: String, id_val: String, res: Resource, ctx: Dictionary, out: Array[Dictionary]) -> void:
	if not ctx.has("project_seen_ids"):
		return
	var seen: Dictionary = ctx["project_seen_ids"] as Dictionary
	var k: String = "%s:%s" % [cls_key, id_val]
	if seen.has(k) and String(seen[k]) != res.resource_path:
		out.append(PFStudioValidationService.make_issue("error", "DUPLICATE_RESOURCE_ID", "Duplicate %s ID '%s' (also in %s)." % [cls_key, id_val, String(seen[k])], res))
	else:
		seen[k] = res.resource_path


static func _load_default_tag_registry() -> Object:
	var p := "res://addons/pixel_forge/gameplay/tags/pf_gameplay_tag_registry.gd"
	if not FileAccess.file_exists(p):
		return null
	var scr: Script = load(p) as Script
	if scr != null and scr.has_method("create_default_registry"):
		return scr.call("create_default_registry") as Object
	return null


static func _is_valid_tag_syntax(tag_s: String) -> bool:
	var parts: PackedStringArray = tag_s.split(".")
	if parts.is_empty():
		return false
	for seg in parts:
		if seg == "":
			return false
		for i in seg.length():
			var c: int = seg.unicode_at(i)
			var ok: bool = (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45
			if not ok:
				return false
	return true
