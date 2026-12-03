@tool
class_name PFGameplayAbility
extends Resource
## Неизменяемое ресурсное описание Gameplay Ability (Pixel Forge v5.0).
##
## Поддерживает два равноправных способа создания способностей:
## 1. Полностью декларативно через Инспектор (теги, стоимость, кулдаун, эффекты, таргетинг, анимация, события, Cues).
## 2. Расширением GDScript-подклассом с переопределением `_can_activate_custom`, `_on_activate`, `_on_tick`,
##    `_on_event`, `_on_cancel`, `_on_end`, `_on_refund`.
##
## ВАЖНО: PFGameplayAbility не хранит runtime-состояние экземпляра — всё состояние живёт в PFAbilityInstance.

enum ActivationPolicy {
	MANUAL = 0,
	INPUT_TRIGGERED = 1,
	GAMEPLAY_EVENT = 2,
	PASSIVE_ON_GRANTED = 3,
}

enum RetriggerPolicy {
	REJECT_WHILE_ACTIVE = 0,
	CANCEL_PREVIOUS_AND_RESTART = 1,
	ALLOW_PARALLEL = 2,
}

enum CommitPolicy {
	ON_ACTIVATION = 0,
	EXPLICIT_TASK = 1,
	ON_EVENT = 2,
}

enum RefundPolicy {
	NO_REFUND = 0,
	FULL_REFUND_ON_CANCEL = 1,
	CUSTOM_REFUND = 2,
}

@export var ability_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D = null

@export_group("Activation & Retrigger")
@export var activation_policy: ActivationPolicy = ActivationPolicy.MANUAL
@export var input_action: String = ""
@export var trigger_event_tags: PackedStringArray = PackedStringArray()
@export var retrigger_policy: RetriggerPolicy = RetriggerPolicy.REJECT_WHILE_ACTIVE
@export var priority: int = 0
@export var allow_while_dead: bool = false

@export_group("Gameplay Tags")
@export var ability_tags: PackedStringArray = PackedStringArray()
@export var required_tags: PackedStringArray = PackedStringArray()
@export var blocked_tags: PackedStringArray = PackedStringArray()
@export var activation_tag_query: PFGameplayTagQuery = null
@export var target_required_tags: PackedStringArray = PackedStringArray()
@export var target_blocked_tags: PackedStringArray = PackedStringArray()
@export var granted_tags_while_active: PackedStringArray = PackedStringArray()
@export var cancel_abilities_with_tags: PackedStringArray = PackedStringArray()
@export var block_abilities_with_tags: PackedStringArray = PackedStringArray()

@export_group("Costs, Commit & Cooldown")
## Словарь стоимости ресурсов: { "stamina": 20.0, "mana": 10.0 }
@export var costs: Dictionary = {}
@export var commit_policy: CommitPolicy = CommitPolicy.ON_ACTIVATION
@export var refund_policy: RefundPolicy = RefundPolicy.NO_REFUND
## Отдельная политика возврата Cooldown при отмене после Commit (не смешивается с Resource Refund! v5.0.1 §6-7).
@export var refund_cooldown_on_cancel: bool = false
## Повторная проверка required/blocked тегов при отложенном Commit (EXPLICIT_TASK / ON_EVENT, v5.0.1 §19).
@export var revalidate_tags_on_deferred_commit: bool = true
@export_range(0.0, 600.0, 0.05) var cooldown_sec: float = 0.0
@export var cooldown_tags: PackedStringArray = PackedStringArray()
@export_range(0.0, 600.0, 0.05) var cooldown_group_sec: float = 0.0
@export var cooldown_group_tags: PackedStringArray = PackedStringArray()

@export_group("Targeting 2D")
@export var targeting_query: PFTargetingQuery2D = null
@export var acquire_target_on_activate: bool = false
@export var require_valid_target: bool = false

@export_group("Animation Integration (Optional)")
@export var animation_clip: String = ""
@export var animation_layer: String = "upper"
@export var animation_loop: bool = false
@export_range(0.0, 1.0, 0.01) var animation_fade_sec: float = 0.04
@export_range(0.1, 4.0, 0.05) var animation_speed_scale: float = 1.0
@export var animation_allow_mode_override: bool = true
@export var animation_required: bool = false
@export var animation_event_name: String = ""
@export_enum("suppress_pending", "flush_gameplay_only", "flush_all") var animation_cancel_policy: String = "suppress_pending"

@export_group("Timing & Effects")
@export_range(0.0, 600.0, 0.02) var duration_sec: float = 0.0
## Применяются к владельцу при активации (независимый срок жизни).
@export var self_effects_on_activate: Array[PFGameplayEffect] = []
## Применяются к владельцу на время жизни способности (снимаются при завершении/отмене).
@export var self_effects_while_active: Array[PFGameplayEffect] = []
## Применяются к найденным целям в момент срабатывания (независимый срок жизни — переживают отмену способности!).
@export var target_effects_on_trigger: Array[PFGameplayEffect] = []
## Если > 0 во время active-фазы, регулярно опрашивает targeting_query (например, Fire Dash поджигает задетых врагов).
@export_range(0.0, 5.0, 0.02) var periodic_target_poll_sec: float = 0.0

@export_group("Gameplay Cues")
@export var cue_on_activate: PFGameplayCue = null
@export var cue_tag_on_activate: String = ""
@export var cue_while_active: PFGameplayCue = null
@export var cue_tag_while_active: String = ""
@export var cue_on_trigger: PFGameplayCue = null
@export var cue_tag_on_trigger: String = ""

@export_group("Movement Hook (Controller-Agnostic)")
## Опциональный импульс скорости (передаётся в movement_handler владельца, без жёсткой привязки к CharacterBody2D).
@export var movement_impulse_speed_px: float = 0.0
@export var movement_impulse_tag: String = ""
@export var metadata: Dictionary = {}


func get_effective_cooldown_tags() -> PackedStringArray:
	if not cooldown_tags.is_empty():
		return cooldown_tags
	if cooldown_sec > 0.0001 and ability_id != "":
		return PackedStringArray(["cooldown." + PFGameplayTagContainer.normalize_tag(ability_id)])
	return PackedStringArray()


func validate() -> Array[String]:
	var errs: Array[String] = []
	if ability_id.strip_edges().is_empty():
		errs.append("PFGameplayAbility: ability_id must not be empty.")
	if cooldown_sec < 0.0 or cooldown_group_sec < 0.0:
		errs.append("PFGameplayAbility '%s': cooldown cannot be negative." % ability_id)
	if duration_sec < 0.0:
		errs.append("PFGameplayAbility '%s': duration_sec cannot be negative." % ability_id)
	if animation_required and animation_clip.strip_edges().is_empty():
		errs.append("PFGameplayAbility '%s': animation_required=true but animation_clip is empty." % ability_id)
	for k in costs.keys():
		var v: float = float(costs[k])
		if is_nan(v) or is_inf(v) or v < 0.0:
			errs.append("PFGameplayAbility '%s': invalid cost for '%s' (%.2f)." % [ability_id, String(k), v])
	for tag_list in [ability_tags, required_tags, blocked_tags, target_required_tags, target_blocked_tags, granted_tags_while_active, cancel_abilities_with_tags, block_abilities_with_tags, cooldown_tags, cooldown_group_tags, trigger_event_tags]:
		for t in tag_list:
			if not PFGameplayTagContainer.is_valid_tag(String(t)):
				errs.append("PFGameplayAbility '%s': invalid tag '%s'." % [ability_id, String(t)])
	if activation_tag_query != null:
		errs.append_array(activation_tag_query.validate())
	for e in self_effects_on_activate:
		if e != null:
			errs.append_array(e.validate())
	for e in self_effects_while_active:
		if e != null:
			errs.append_array(e.validate())
	for e in target_effects_on_trigger:
		if e != null:
			errs.append_array(e.validate())
	return errs


# ============================================================================== ВИРТУАЛЬНЫЕ ХУКИ ДЛЯ ПОДКЛАССОВ
func _can_activate_custom(_asc: Node, _context: PFGameplayContext, _target_data: PFTargetData2D) -> String:
	return ""


## Стандартная декларативная реализация активации (переопределяется в подклассах при необходимости).
func _on_activate(instance: RefCounted, asc: Node) -> void:
	if not bool(instance.call("is_active")):
		return
	# 1. Мгновенные эффекты на себя и длительные эффекты, привязанные к жизни способности
	for eff in self_effects_on_activate:
		if not bool(instance.call("is_active")):
			return
		if eff != null:
			var sp: PFGameplayEffectSpec = asc.call("make_effect_spec", eff, instance.get("context")) as PFGameplayEffectSpec
			sp.owner_ability_activation_id = int(instance.get("activation_id"))
			sp.bound_to_ability_lifetime = false
			asc.call("apply_effect_spec_to_self_ex", sp)

	for eff_w in self_effects_while_active:
		if not bool(instance.call("is_active")):
			return
		if eff_w != null:
			var sp_w: PFGameplayEffectSpec = asc.call("make_effect_spec", eff_w, instance.get("context")) as PFGameplayEffectSpec
			sp_w.owner_ability_activation_id = int(instance.get("activation_id"))
			sp_w.bound_to_ability_lifetime = true
			var res_w: Dictionary = asc.call("apply_effect_spec_to_self_ex", sp_w) as Dictionary
			var active_h: int = int(res_w.get("active_effect_handle", 0))
			var lease_id: int = int(res_w.get("lease_id", 0))
			# Instant-эффекты имеют active_effect_handle == 0 и НИКОГДА не регистрируются как owned active effect (§18)!
			if bool(res_w.get("success", false)) and active_h > 0:
				instance.call("register_owned_effect", active_h, asc, lease_id)

	if not bool(instance.call("is_active")):
		return

	# 2. Cues при активации и на время действия
	var ctx: PFGameplayContext = instance.get("context") as PFGameplayContext
	if cue_on_activate != null or cue_tag_on_activate != "":
		asc.call("execute_gameplay_cue", cue_on_activate if cue_on_activate != null else cue_tag_on_activate, ctx, {})
	if not bool(instance.call("is_active")):
		return
	if cue_while_active != null or cue_tag_while_active != "":
		var ch: int = int(asc.call("add_gameplay_cue", cue_while_active if cue_while_active != null else cue_tag_while_active, ctx, "ability:%d" % int(instance.get("activation_id")), {}))
		if ch > 0:
			instance.call("register_owned_cue", ch)

	if not bool(instance.call("is_active")):
		return

	# 3. Movement impulse hook (например, Dash / Fire Dash)
	if absf(movement_impulse_speed_px) > 0.01:
		asc.call("notify_movement_action", "impulse_start", {
			"ability_id": ability_id,
			"activation_id": int(instance.get("activation_id")),
			"speed_px": movement_impulse_speed_px,
			"duration_sec": duration_sec,
			"tag": movement_impulse_tag,
			"direction": ctx.hit_direction if ctx != null else Vector2.RIGHT,
		})

	if not bool(instance.call("is_active")):
		return

	# 4. Пассивная способность остаётся активной до явной отмены или отзыва
	if activation_policy == ActivationPolicy.PASSIVE_ON_GRANTED:
		return

	# 5. Ветка синхронизации с анимацией (если задан animation_clip и адаптер доступен)
	var adapter: PFAbilityAnimationAdapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter
	var has_anim: bool = (animation_clip != "" and adapter != null and adapter.is_valid())

	if has_anim and animation_event_name != "":
		var play_t := PFAbilityTasks.play_animation(
			animation_clip, animation_layer, animation_loop, animation_fade_sec,
			animation_speed_scale, animation_cancel_policy, animation_allow_mode_override, false
		)
		var wait_ev := PFAbilityTasks.wait_animation_event(animation_event_name, 0)
		var trigger_act := PFAbilityTasks.call_action(func(inst_r: RefCounted, asc_r: Node) -> bool:
			if not bool(inst_r.call("is_active")):
				return false
			var ev_info: Dictionary = wait_ev.last_result.get("event_info", {}) as Dictionary
			var inst_ctx: PFGameplayContext = inst_r.get("context") as PFGameplayContext
			if inst_ctx != null and not ev_info.is_empty():
				inst_ctx.animation_instance_id = int(ev_info.get("playback_instance_id", 0))
				# Строгое разделение Event-time Logical (геймплей) и Event-time Visual (презентация Cues) (v5.0.1 §33)!
				if ev_info.has("event_socket_world_logical"):
					inst_ctx.hit_position = ev_info["event_socket_world_logical"] as Vector2
					inst_ctx.has_hit_position = true
					inst_ctx.metadata["event_socket_world_logical"] = ev_info["event_socket_world_logical"]
				elif ev_info.has("socket_world_logical"):
					inst_ctx.hit_position = ev_info["socket_world_logical"] as Vector2
					inst_ctx.has_hit_position = true
					inst_ctx.metadata["event_socket_world_logical"] = ev_info["socket_world_logical"]
				if ev_info.has("event_socket_world_visual"):
					inst_ctx.metadata["event_socket_world_visual"] = ev_info["event_socket_world_visual"]
				elif ev_info.has("socket_world_visual"):
					inst_ctx.metadata["event_socket_world_visual"] = ev_info["socket_world_visual"]
				inst_ctx.metadata["animation_event"] = ev_info
			if commit_policy == CommitPolicy.ON_EVENT or commit_policy == CommitPolicy.EXPLICIT_TASK:
				if not bool(inst_r.call("commit")):
					return false
			if not bool(inst_r.call("is_active")):
				return false
			_execute_declarative_trigger(inst_r, asc_r, ev_info)
			return true
		, "AnimEventTrigger")
		var wait_done := PFAbilityTasks.wait_animation_completed(0)
		var seq := PFAbilityTasks.sequence([play_t, wait_ev, trigger_act, wait_done])
		seq.on_complete(func(_r: Dictionary) -> void: instance.call("end_ability", "animation_completed"))
		seq.on_fail(func(rsn: String) -> void: instance.call("cancel_ability", rsn))
		instance.call("start_task", seq)
		return

	if has_anim and duration_sec <= 0.0001:
		# Проигрываем анимацию и ждём её завершения (эффект срабатывает сразу)
		_execute_declarative_trigger(instance, asc, {})
		if not bool(instance.call("is_active")):
			return
		var play_wait := PFAbilityTasks.play_animation(
			animation_clip, animation_layer, animation_loop, animation_fade_sec,
			animation_speed_scale, animation_cancel_policy, animation_allow_mode_override, true
		)
		play_wait.on_complete(func(_r: Dictionary) -> void: instance.call("end_ability", "animation_completed"))
		play_wait.on_fail(func(rsn: String) -> void: instance.call("cancel_ability", rsn))
		instance.call("start_task", play_wait)
		return

	if has_anim and duration_sec > 0.0001:
		var fire_anim := PFAbilityTasks.play_animation(
			animation_clip, animation_layer, animation_loop, animation_fade_sec,
			animation_speed_scale, animation_cancel_policy, animation_allow_mode_override, false
		)
		instance.call("start_task", fire_anim)
		if not bool(instance.call("is_active")):
			return

	# 6. Ветка с длительностью (например, Dash / Fire Dash / Channel)
	if duration_sec > 0.0001:
		if periodic_target_poll_sec <= 0.0001:
			_execute_declarative_trigger(instance, asc, {})
		else:
			instance.set_runtime_var("poll_acc", periodic_target_poll_sec)
			instance.set_runtime_var("poll_count", 0)
			instance.set_runtime_var("poll_skipped_intervals", 0)
			instance.set_runtime_var("hit_entities", {})
		if not bool(instance.call("is_active")):
			return
		var dur_t := PFAbilityTasks.wait_delay(duration_sec)
		dur_t.on_complete(func(_r: Dictionary) -> void: instance.call("end_ability", "duration_completed"))
		instance.call("start_task", dur_t)
		return

	# 7. Мгновенная декларативная способность (Heal / Haste / Poison / Shield)
	if commit_policy == CommitPolicy.EXPLICIT_TASK or commit_policy == CommitPolicy.ON_EVENT:
		if not bool(instance.call("commit")):
			if bool(instance.call("is_active")):
				instance.call("cancel_ability", "commit_failed")
			return
	if not bool(instance.call("is_active")):
		return
	_execute_declarative_trigger(instance, asc, {})
	if bool(instance.call("is_active")):
		instance.call("end_ability", "completed")


func _execute_declarative_trigger(instance: RefCounted, asc: Node, ev_info: Dictionary) -> void:
	if not bool(instance.call("is_active")):
		return
	var ctx: PFGameplayContext = instance.get("context") as PFGameplayContext
	var owner_n: Node = asc.call("get_owner_actor") as Node
	var owner_pos: Variant = (owner_n as Node2D).global_position if (owner_n is Node2D and is_instance_valid(owner_n)) else null

	if targeting_query != null and (instance.get("target_data") == null or not acquire_target_on_activate):
		var ov: Dictionary = {}
		if ctx != null and ctx.metadata.has("targeting_overrides") and ctx.metadata["targeting_overrides"] is Dictionary:
			ov = (ctx.metadata["targeting_overrides"] as Dictionary).duplicate(true)
		# Геймплейный origin берётся СТРОГО из Event-time Logical Geometry (никогда не из визуальной координаты! §33).
		if ev_info.has("event_socket_world_logical"):
			ov["origin"] = ev_info["event_socket_world_logical"] as Vector2
		elif ev_info.has("socket_world_logical"):
			ov["origin"] = ev_info["socket_world_logical"] as Vector2
		var td: PFTargetData2D = targeting_query.execute(owner_n, asc, ov)
		if not target_required_tags.is_empty() or not target_blocked_tags.is_empty():
			td.revalidate(targeting_query.max_distance_px if targeting_query.max_distance_px > 0.0 else -1.0, owner_pos, target_required_tags, target_blocked_tags)
		instance.set("target_data", td)
		if ctx != null:
			ctx.target_data = td
	elif instance.get("target_data") != null:
		# Повторная проверка предварительно сохранённой цели перед применением эффекта (v5.0.1 §31)!
		var prev_td: PFTargetData2D = instance.get("target_data") as PFTargetData2D
		var max_d: float = targeting_query.max_distance_px if (targeting_query != null and targeting_query.max_distance_px > 0.0) else -1.0
		prev_td.revalidate(max_d, owner_pos, target_required_tags, target_blocked_tags)

	var td_cur: PFTargetData2D = instance.get("target_data") as PFTargetData2D
	if cue_on_trigger != null or cue_tag_on_trigger != "":
		asc.call("execute_gameplay_cue", cue_on_trigger if cue_on_trigger != null else cue_tag_on_trigger, ctx, {})

	if target_effects_on_trigger.is_empty() or not bool(instance.call("is_active")):
		return
	var target_ascs: Array[Node] = []
	if td_cur != null:
		target_ascs = td_cur.get_ascs()
	if target_ascs.is_empty() and ctx != null and ctx.get_valid_target_asc() != null:
		var fb_asc: Node = ctx.get_valid_target_asc()
		var fb_ok: bool = true
		if not target_required_tags.is_empty() and (not fb_asc.has_method("has_all_tags") or not bool(fb_asc.call("has_all_tags", target_required_tags))):
			fb_ok = false
		if fb_ok and not target_blocked_tags.is_empty() and fb_asc.has_method("has_any_tag") and bool(fb_asc.call("has_any_tag", target_blocked_tags)):
			fb_ok = false
		if fb_ok:
			target_ascs.append(fb_asc)

	for t_asc in target_ascs:
		if not is_instance_valid(t_asc):
			continue
		for eff in target_effects_on_trigger:
			if eff == null:
				continue
			var t_ctx: PFGameplayContext = ctx.duplicate_context() if ctx != null else PFGameplayContext.new()
			t_ctx.target_asc = t_asc
			t_ctx.target_node = t_asc.call("get_owner_actor") as Node if t_asc.has_method("get_owner_actor") else t_asc.get_parent()
			var sp: PFGameplayEffectSpec = asc.call("make_effect_spec", eff, t_ctx) as PFGameplayEffectSpec
			sp.owner_ability_activation_id = int(instance.get("activation_id"))
			sp.bound_to_ability_lifetime = false # Эффект на цели независим от жизни способности!
			asc.call("apply_effect_spec_to_target_ex", sp, t_asc)


func _on_tick(instance: RefCounted, asc: Node, dt: float) -> void:
	if periodic_target_poll_sec > 0.0001 and targeting_query != null and not target_effects_on_trigger.is_empty():
		var acc: float = float(instance.get_runtime_var("poll_acc", 0.0)) + dt
		if acc >= periodic_target_poll_sec:
			# Явная диагностируемая политика периодического Targeting (v5.0.1 §26):
			# выполняется 1 авторитетный пространственный запрос в текущей позиции; пропущенные интервалы учитываются в диагностике.
			var intervals: int = int(floorf(acc / periodic_target_poll_sec))
			acc = fmod(acc, periodic_target_poll_sec)
			instance.set_runtime_var("poll_count", int(instance.get_runtime_var("poll_count", 0)) + 1)
			if intervals > 1:
				instance.set_runtime_var("poll_skipped_intervals", int(instance.get_runtime_var("poll_skipped_intervals", 0)) + (intervals - 1))
			var owner_n: Node = asc.call("get_owner_actor") as Node
			var ctx: PFGameplayContext = instance.get("context") as PFGameplayContext
			var ov: Dictionary = {}
			if ctx != null and ctx.metadata.has("targeting_overrides") and ctx.metadata["targeting_overrides"] is Dictionary:
				ov = (ctx.metadata["targeting_overrides"] as Dictionary).duplicate(true)
			var td: PFTargetData2D = targeting_query.execute(owner_n, asc, ov)
			var hit_map: Dictionary = instance.get_runtime_var("hit_entities", {}) as Dictionary
			for entry in td.entries:
				if not bool(instance.call("is_active")):
					break
				var eid: int = int(entry.get("entity_id", 0))
				if eid <= 0 or hit_map.has(eid):
					continue
				var t_asc: Node = entry.get("asc", null) as Node
				if t_asc == null or not is_instance_valid(t_asc):
					continue
				hit_map[eid] = true
				for eff in target_effects_on_trigger:
					if eff == null:
						continue
					var t_ctx: PFGameplayContext = ctx.duplicate_context() if ctx != null else PFGameplayContext.new()
					t_ctx.target_asc = t_asc
					t_ctx.target_node = entry.get("entity", null) as Node
					t_ctx.hit_position = entry.get("hit_position", Vector2.ZERO) as Vector2
					t_ctx.has_hit_position = true
					var sp: PFGameplayEffectSpec = asc.call("make_effect_spec", eff, t_ctx) as PFGameplayEffectSpec
					sp.owner_ability_activation_id = int(instance.get("activation_id"))
					sp.bound_to_ability_lifetime = false
					asc.call("apply_effect_spec_to_target_ex", sp, t_asc)
			instance.set_runtime_var("hit_entities", hit_map)
		instance.set_runtime_var("poll_acc", acc)


func _on_event(_instance: RefCounted, _asc: Node, _event: PFGameplayEvent) -> void:
	pass


## _on_cancel НЕ дублирует impulse_stop — остановка импульса выполняется ровно ОДИН раз в _on_end (v5.0.1 §14, §35)!
func _on_cancel(_instance: RefCounted, _asc: Node, _reason: String) -> void:
	pass


func _on_end(instance: RefCounted, asc: Node, ended_normally: bool) -> void:
	if absf(movement_impulse_speed_px) > 0.01:
		asc.call("notify_movement_action", "impulse_stop", {
			"ability_id": ability_id,
			"activation_id": int(instance.get("activation_id")),
			"cancelled": not ended_normally,
		})


func _on_refund(_instance: RefCounted, _asc: Node, _spent_costs: Dictionary) -> void:
	pass
