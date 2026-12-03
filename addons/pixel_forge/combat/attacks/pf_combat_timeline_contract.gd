@tool
class_name PFCombatTimelineContract
extends RefCounted
## Чистый контракт данных боевого таймлайна для Godot Dock и будущего Pixel Forge Studio v1.0 (Pixel Forge v5.1.1, §§82-85).
##
## Гарантии:
## - НЕ создаёт дублирующий формат сериализации — строит представление дорожек строго из существующих Resource
##   (`PFAttackDefinition`, `PFAttackWindow`, `PFHitboxDefinition`, `PFComboDefinition`);
## - Preview-оценка (`evaluate_preview_at`) на 100% детерминирована и НЕ вызывает игровых побочных эффектов
##   (никаких мутаций атрибутов, тегов, событий GAS или сцен!).

const CONTRACT_VERSION := "5.1.1"


## Строит структурированный контракт дорожек таймлайна из существующих Resource (§83).
static func build_from_attack(attack: PFAttackDefinition, combo: PFComboDefinition = null) -> Dictionary:
	if attack == null:
		return {"version": CONTRACT_VERSION, "valid": false, "tracks": {}}

	var tot: float = maxf(0.001, attack.get_total_duration())
	var t_act_s: float = attack.startup_duration
	var t_act_e: float = t_act_s + attack.active_duration

	var phases: Array[Dictionary] = [
		{"id": "startup", "label": "Startup", "start": 0.0, "end": t_act_s},
		{"id": "active", "label": "Active", "start": t_act_s, "end": t_act_e},
		{"id": "recovery", "label": "Recovery", "start": t_act_e, "end": tot},
	]
	if attack.is_chargeable:
		phases.push_front({
			"id": "charge", "label": "Charge",
			"start": 0.0, "end": attack.max_charge_sec, "min_charge": attack.min_charge_sec
		})

	var hitbox_windows: Array[Dictionary] = []
	var defense_windows: Array[Dictionary] = []
	var combo_windows: Array[Dictionary] = []
	var cancel_windows: Array[Dictionary] = []
	var movement_windows: Array[Dictionary] = []
	var anim_events: Array[Dictionary] = []

	for w in attack.get_effective_windows():
		if w == null:
			continue
		var entry := {
			"window_id": w.window_id,
			"window_type": w.get_type_name(),
			"time_source": int(w.time_source),
			"start": w.start_time_sec,
			"end": w.end_time_sec,
			"associated_hitboxes": Array(w.associated_hitbox_ids),
			"granted_tags": Array(w.granted_tags),
			"allowed_cancel_tags": Array(w.allowed_cancel_tags),
		}
		if w.is_hitbox_window():
			hitbox_windows.append(entry)
		elif w.window_type == PFAttackWindow.WindowType.COMBO:
			combo_windows.append(entry)
		elif w.window_type == PFAttackWindow.WindowType.CANCEL:
			cancel_windows.append(entry)
		elif w.window_type == PFAttackWindow.WindowType.MOVEMENT:
			movement_windows.append(entry)
		elif w.window_type == PFAttackWindow.WindowType.PARRY or w.window_type == PFAttackWindow.WindowType.ARMOR or w.window_type == PFAttackWindow.WindowType.INVULNERABILITY:
			defense_windows.append(entry)

		if w.open_event_name != "":
			anim_events.append({"event": w.open_event_name, "action": "OPEN", "window_id": w.window_id, "time": w.start_time_sec})
		if w.close_event_name != "":
			anim_events.append({"event": w.close_event_name, "action": "CLOSE", "window_id": w.window_id, "time": w.end_time_sec})

	var cues: Array[Dictionary] = []
	if attack.swing_cue_tag != "":
		cues.append({"cue_tag": attack.swing_cue_tag, "trigger": "attack_start", "time": 0.0})
	if attack.damage_profile != null and attack.damage_profile.cue_tag != "":
		cues.append({"cue_tag": attack.damage_profile.cue_tag, "trigger": "hit_confirm", "time": t_act_s})

	var hb_tracks: Array[Dictionary] = []
	for hb in attack.hitboxes:
		if hb == null:
			continue
		hb_tracks.append({
			"hitbox_id": hb.hitbox_id,
			"activation_window_id": hb.activation_window_id,
			"shape_type": int(hb.shape_type),
			"attachment_mode": int(hb.attachment_mode),
			"swept": hb.enable_swept_detection,
			"radius_px": hb.radius_px,
			"max_sweep_substeps": hb.max_sweep_substeps,
			"max_geometric_error_px": hb.max_geometric_error_px,
		})

	return {
		"version": CONTRACT_VERSION,
		"valid": true,
		"attack_id": attack.attack_id,
		"display_name": attack.display_name,
		"animation_clip": attack.animation_clip,
		"total_duration": tot,
		"end_on_animation_complete": attack.end_on_animation_complete,
		"tracks": {
			"phases": phases,
			"hitbox_windows": hitbox_windows,
			"defense_windows": defense_windows,
			"combo_windows": combo_windows,
			"cancel_windows": cancel_windows,
			"movement_windows": movement_windows,
			"animation_events": anim_events,
			"gameplay_cues": cues,
			"hitboxes": hb_tracks,
		},
		"combo_id": combo.combo_id if combo != null else "",
	}


## Чистое состояние предпросмотра на момент `t_sec` (ZERO игровых побочных эффектов! §84).
static func evaluate_preview_at(attack: PFAttackDefinition, t_sec: float) -> Dictionary:
	if attack == null:
		return {"valid": false, "phase": "NONE", "active_windows": [], "active_hitboxes": [], "t_norm": 0.0}
	var tot: float = maxf(0.001, attack.get_total_duration())
	var tc: float = clampf(t_sec, 0.0, tot)
	var phase: String = "STARTUP"
	if tc >= attack.startup_duration + attack.active_duration - 0.00001:
		phase = "RECOVERY"
	elif tc >= attack.startup_duration - 0.00001:
		phase = "ACTIVE"

	var open_wins: Array[String] = []
	var open_hbs: Array[String] = []
	for w in attack.get_effective_windows():
		if w == null:
			continue
		if tc >= w.start_time_sec - 0.00001 and tc <= w.end_time_sec + 0.00001:
			open_wins.append(w.window_id)
			if w.is_hitbox_window():
				if w.associated_hitbox_ids.is_empty():
					for hb in attack.hitboxes:
						if hb != null and (hb.activation_window_id == "" or hb.activation_window_id == w.window_id):
							if not open_hbs.has(hb.hitbox_id):
								open_hbs.append(hb.hitbox_id)
				else:
					for hbid in w.associated_hitbox_ids:
						if not open_hbs.has(String(hbid)):
							open_hbs.append(String(hbid))

	return {
		"valid": true,
		"time_sec": tc,
		"total_duration": tot,
		"t_norm": tc / tot,
		"phase": phase,
		"active_windows": open_wins,
		"active_hitboxes": open_hbs,
		"has_active_hitbox": not open_hbs.is_empty(),
	}
