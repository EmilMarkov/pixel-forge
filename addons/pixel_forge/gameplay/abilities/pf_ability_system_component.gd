@tool
class_name PFAbilitySystemComponent
extends Node
## Центральный компонент Gameplay Foundation & Ability System для конкретного актора (Pixel Forge v5.0).
##
## Ключевые архитектурные гарантии:
## - Полная изоляция состояния: каждый актор (игрок, враг, процедурное существо, разрушаемый объект)
##   имеет собственный PFAbilitySystemComponent — ZERO глобальных синглтонов игрового состояния.
## - Независимость от типа владельца: работает на Node2D, CharacterBody2D, Area2D, StaticBody2D или Node.
## - Независимость от визуала: отключение анимации, VFX, света и звука не изменяет расчёты геймплея.
## - Безопасность при повторном входе (reentrancy) и ограничение глубины реактивных цепочек событий.
## - Детерминированный fixed-tick / game-time таймер без зависимости от частоты кадров (30–200+ Гц).

enum SimulationMode {
	PHYSICS_PROCESS = 0,
	PROCESS = 1,
	MANUAL = 2,
}

signal ability_granted(spec: PFAbilitySpec)
signal ability_revoked(ability_handle: int, ability_id: String)
signal ability_activated(instance: PFAbilityInstance)
signal ability_activation_failed(result: PFActivationResult)
signal ability_committed(instance: PFAbilityInstance)
signal ability_ended(instance: PFAbilityInstance, reason: String)
signal ability_cancelled(instance: PFAbilityInstance, reason: String)
signal effect_applied(effect_handle: int, effect_id: String, stack_count: int)
signal effect_stack_changed(effect_handle: int, effect_id: String, old_stacks: int, new_stacks: int)
signal effect_periodic_executed(effect_handle: int, effect_id: String, execution_index: int)
signal effect_removed(effect_handle: int, effect_id: String, reason: String)
signal cooldown_started(cooldown_tag: String, duration_sec: float, effect_handle: int)
signal cooldown_ended(cooldown_tag: String)
signal gameplay_event_received(event: PFGameplayEvent)
signal actor_died(owner_actor: Node, killer_source: Node)
signal movement_action_requested(action: String, payload: Dictionary)

const TIME_EPS := 0.00001

@export_group("Actor & Clock")
@export var owner_actor_path: NodePath = NodePath("..")
@export var simulation_mode: SimulationMode = SimulationMode.PHYSICS_PROCESS
@export var use_fixed_timestep: bool = false
@export_range(0.004, 0.05, 0.001) var fixed_dt: float = 1.0 / 60.0
@export_range(0.0, 4.0, 0.05) var time_scale: float = 1.0
@export var is_paused: bool = false
@export var auto_handle_death: bool = true
@export var clear_effects_on_death: bool = true
@export var rng_seed: int = 0

@export_group("Initial Configuration")
@export var initial_attributes: Array[PFAttributeDefinition] = []
@export var initial_tags: PackedStringArray = PackedStringArray()
@export var initial_abilities: Array[PFGameplayAbility] = []

@export_group("Optional Integrations")
@export var auto_bind_animation: bool = true
@export var auto_bind_cue_manager: bool = true
@export var create_default_cue_manager: bool = true
@export var is_local_player: bool = false

@export_group("Safety & Diagnostics Limits")
@export_range(4, 64, 1) var max_reentrancy_depth: int = 16
@export_range(16, 512, 16) var max_event_history: int = 128
@export_range(16, 512, 16) var max_completed_instance_history: int = 128

# Основные подсистемы экземпляра
var tags: PFGameplayTagContainer = PFGameplayTagContainer.new()
var attributes: PFAttributeSet = PFAttributeSet.new()
var animation_adapter: PFAbilityAnimationAdapter = PFAbilityAnimationAdapter.new()
var cue_manager: PFGameplayCueManager = null
var movement_handler: Callable = Callable()

# Runtime таблицы
var _specs_by_handle: Dictionary = {}       # ability_handle -> PFAbilitySpec
var _handle_by_ability_id: Dictionary = {}  # ability_id -> ability_handle
var _active_instances: Dictionary = {}      # activation_id -> PFAbilityInstance
var _active_instance_order: Array[int] = []
var _active_effects: Dictionary = {}        # effect_handle -> PFActiveGameplayEffect
var _active_effect_order: Array[int] = []
var _cooldown_tags_active: Dictionary = {}  # cooldown_tag -> effect_handle

var _next_ability_handle: int = 1
var _next_activation_id: int = 1
var _next_effect_handle: int = 1
var _next_event_id: int = 1

# Часы и RNG
var simulation_tick: int = 0
var game_time: float = 0.0
var _dt_accumulator: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Защита от реентрантности и история
var _reentrancy_depth: int = 0
var _event_chain_depth: int = 0
var reentrancy_budget_overflows: int = 0
var event_budget_overflows: int = 0
var _event_history: Array[Dictionary] = []
var _completed_instance_history: Array[Dictionary] = []
var _last_activation_failure: Dictionary = {}
var _initialized: bool = false
var _dead_handled: bool = false
var _processing_tag_reactions: bool = false
var _owner_actor_override: Node = null


func _init() -> void:
	attributes.bind_tag_container(tags)
	tags.tags_changed.connect(_on_tags_changed)
	attributes.attribute_changed.connect(_on_attribute_changed)
	_rng.randomize()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group("pf_ability_system")
	initialize_component()


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	shutdown_component()


func initialize_component() -> void:
	if _initialized:
		return
	_initialized = true
	if rng_seed != 0:
		_rng.seed = rng_seed
	if not initial_attributes.is_empty():
		attributes.initialize_from_definitions(initial_attributes)
	for t in initial_tags:
		tags.add_tag_owned(String(t), "initial", "initial", "init")
	if auto_bind_animation and animation_adapter.get_adapter_kind() == "none":
		_auto_discover_animation_adapter()
	if auto_bind_cue_manager and cue_manager == null:
		_auto_discover_cue_manager()
	if cue_manager != null:
		cue_manager.is_local_player = is_local_player
		cue_manager.bind_animation_adapter(animation_adapter)
	for ab in initial_abilities:
		if ab != null:
			grant_ability(ab, 1, "initial")


func shutdown_component() -> void:
	cancel_all_abilities("owner_exited_tree")
	remove_all_effects("owner_exited_tree")
	if cue_manager != null and is_instance_valid(cue_manager):
		cue_manager.clear_all_cues()
	if animation_adapter != null:
		animation_adapter.unbind()
	tags.clear_all()


func set_rng_seed(seed_val: int) -> void:
	rng_seed = seed_val
	_rng.seed = seed_val


func get_owner_actor() -> Node:
	if _owner_actor_override != null and is_instance_valid(_owner_actor_override):
		return _owner_actor_override
	if not owner_actor_path.is_empty() and is_inside_tree():
		var n: Node = get_node_or_null(owner_actor_path)
		if n != null:
			return n
	var p: Node = get_parent()
	return p if p != null else self


func set_owner_actor(actor: Node) -> void:
	_owner_actor_override = actor


func set_animation_adapter(adapter: PFAbilityAnimationAdapter) -> void:
	if animation_adapter != null and animation_adapter != adapter:
		animation_adapter.unbind()
	animation_adapter = adapter if adapter != null else PFAbilityAnimationAdapter.new()
	if cue_manager != null and is_instance_valid(cue_manager):
		cue_manager.bind_animation_adapter(animation_adapter)


func get_animation_adapter() -> PFAbilityAnimationAdapter:
	return animation_adapter


func set_cue_manager(mgr: PFGameplayCueManager) -> void:
	cue_manager = mgr
	if cue_manager != null and is_instance_valid(cue_manager):
		cue_manager.is_local_player = is_local_player
		cue_manager.bind_animation_adapter(animation_adapter)


func _auto_discover_animation_adapter() -> void:
	var owner_n: Node = get_owner_actor()
	if owner_n == null or owner_n == self:
		return
	var ac: Variant = owner_n.get("anim_controller")
	if ac is PFAnimationController2D and is_instance_valid(ac):
		set_animation_adapter(PFHybridAnimationAdapter.new(ac as PFAnimationController2D))
		return
	for ch in owner_n.get_children():
		if ch is PFAnimationController2D:
			set_animation_adapter(PFHybridAnimationAdapter.new(ch as PFAnimationController2D))
			return
	for ch in owner_n.get_children():
		if ch is AnimationPlayer:
			set_animation_adapter(PFAnimationPlayerAdapter.new(ch as AnimationPlayer, owner_n as Node2D))
			return


func _auto_discover_cue_manager() -> void:
	for ch in get_children():
		if ch is PFGameplayCueManager:
			cue_manager = ch as PFGameplayCueManager
			return
	var owner_n: Node = get_owner_actor()
	if owner_n != null and owner_n != self:
		for ch in owner_n.get_children():
			if ch is PFGameplayCueManager:
				cue_manager = ch as PFGameplayCueManager
				return
	if create_default_cue_manager:
		var mgr := PFGameplayCueManager.new()
		mgr.name = "GameplayCueManager"
		mgr.is_local_player = is_local_player
		add_child(mgr)
		cue_manager = mgr


# ============================================================================== ЧАСЫ И ФИКСИРОВАННЫЙ ШАГ
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or simulation_mode != SimulationMode.PHYSICS_PROCESS:
		return
	_advance_clock(delta)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or simulation_mode != SimulationMode.PROCESS:
		return
	_advance_clock(delta)


func _advance_clock(delta: float) -> void:
	if is_paused or delta <= 0.0:
		return
	var scaled_dt: float = delta * maxf(0.0, time_scale)
	if scaled_dt <= 0.0:
		return
	if use_fixed_timestep:
		_dt_accumulator += scaled_dt
		var step: float = maxf(0.002, fixed_dt)
		var guard: int = 0
		while _dt_accumulator + TIME_EPS >= step and guard < 16:
			_dt_accumulator -= step
			step_gameplay_tick(step)
			guard += 1
	else:
		step_gameplay_tick(scaled_dt)


## Детерминированный шаг симуляции (для ручного управления, фиксированных тиков и Multi-Hz QA).
func step_gameplay_tick(dt: float) -> void:
	if is_paused or dt <= 0.0:
		return
	var step_dt: float = dt * maxf(0.0, time_scale)
	if step_dt <= 0.0:
		return

	simulation_tick += 1
	game_time += step_dt

	# 1. Тик активных Gameplay Effects (копия порядка защищает от реентрантного удаления/добавления)
	var eff_snapshot: Array[int] = _active_effect_order.duplicate()
	for h in eff_snapshot:
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.is_removed or ae.is_paused:
			continue
		_tick_active_effect(ae, step_dt)

	# 2. Тик активных способностей и их задач
	var inst_snapshot: Array[int] = _active_instance_order.duplicate()
	for aid in inst_snapshot:
		if not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if inst == null or not inst.is_active():
			continue
		inst.tick_tasks(step_dt)
		if inst.is_active() and inst.definition != null:
			inst.definition._on_tick(inst, self, step_dt)

	# 3. Шаг Cue Manager в manual-режиме
	if simulation_mode == SimulationMode.MANUAL and cue_manager != null and is_instance_valid(cue_manager):
		cue_manager.step_cues(step_dt)


func _tick_active_effect(ae: PFActiveGameplayEffect, step_dt: float) -> void:
	var is_inf: bool = ae.is_infinite()
	var active_slice: float = step_dt if is_inf else minf(step_dt, maxf(0.0, ae.remaining_duration))
	ae.elapsed_time += active_slice

	# Периодические тики выполняются строго по накопленному игровому времени (FPS-independent!)
	if ae.is_periodic() and active_slice > 0.0:
		ae.period_accumulator += active_slice
		var executed_in_tick: int = 0
		while ae.period_accumulator + TIME_EPS >= ae.period_sec:
			if executed_in_tick >= ae.max_periods_per_tick:
				ae.period_overflow_count += 1
				ae.period_accumulator = fmod(ae.period_accumulator, ae.period_sec)
				break
			ae.period_accumulator = maxf(0.0, ae.period_accumulator - ae.period_sec)
			executed_in_tick += 1
			ae.period_executions_count += 1
			_execute_effect_payload(ae.spec, ae.stack_count, ae.effect_handle)
			effect_periodic_executed.emit(ae.effect_handle, ae.effect_id, ae.period_executions_count)
			if ae.is_removed or not _active_effects.has(ae.effect_handle):
				return

	if not is_inf:
		ae.remaining_duration -= step_dt
		if ae.remaining_duration <= TIME_EPS:
			var def: PFGameplayEffect = ae.spec.effect
			if def.execute_on_expire:
				_execute_effect_payload(ae.spec, ae.stack_count, ae.effect_handle)
				if ae.is_removed or not _active_effects.has(ae.effect_handle):
					return
			if def.expiration_policy == PFGameplayEffect.StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH and ae.stack_count > 1:
				var old_s: int = ae.stack_count
				ae.stack_count -= 1
				ae.remaining_duration = ae.duration_total
				_sync_active_effect_modifiers(ae)
				_sync_active_effect_cues(ae)
				effect_stack_changed.emit(ae.effect_handle, ae.effect_id, old_s, ae.stack_count)
			else:
				remove_effect_by_handle(ae.effect_handle, "expired")


# ============================================================================== ПУБЛИЧНЫЙ API ТЕГОВ И АТРИБУТОВ
func has_tag(tag: String) -> bool:
	return tags.has_tag(tag)

func has_tag_exact(tag: String) -> bool:
	return tags.has_tag_exact(tag)

func has_all_tags(req: PackedStringArray, exact: bool = false) -> bool:
	return tags.has_all(req, exact)

func has_any_tag(any_tags: PackedStringArray, exact: bool = false) -> bool:
	return tags.has_any(any_tags, exact)

func has_none_tags(none_tags: PackedStringArray, exact: bool = false) -> bool:
	return tags.has_none(none_tags, exact)

func add_tag_owned(tag: String, source_id: String = "manual", source_type: String = "custom", owner_handle: Variant = null) -> int:
	return tags.add_tag_owned(tag, source_id, source_type, owner_handle)

func remove_tag_handle(handle: int) -> bool:
	return tags.remove_tag_handle(handle)

func has_attribute(attr_id: String) -> bool:
	return attributes.has_attribute(attr_id)

func get_attribute_ids() -> PackedStringArray:
	return attributes.get_attribute_ids()

func get_attribute_value(attr_id: String, default_val: float = 0.0) -> float:
	return attributes.get_value(attr_id, default_val)

func get_attribute_base_value(attr_id: String, default_val: float = 0.0) -> float:
	return attributes.get_base_value(attr_id, default_val)

func set_attribute_base_value(attr_id: String, new_base: float, source_id: String = "manual") -> float:
	return attributes.set_base_value(attr_id, new_base, source_id)

func modify_attribute_base_value(attr_id: String, delta: float, source_id: String = "manual") -> float:
	return attributes.modify_base_value(attr_id, delta, source_id)

func get_socket_world_position(socket_name: String, prefer_visual: bool = true) -> Dictionary:
	if animation_adapter != null and animation_adapter.is_valid():
		return animation_adapter.get_socket_world(socket_name, prefer_visual)
	var o: Node = get_owner_actor()
	if o is Node2D:
		return {"found": false, "world_pos": (o as Node2D).global_position, "source": "actor_origin"}
	return {"found": false, "world_pos": Vector2.ZERO, "source": "unavailable"}

func notify_movement_action(action: String, payload: Dictionary = {}) -> void:
	if movement_handler.is_valid():
		movement_handler.call(action, payload)
	movement_action_requested.emit(action, payload)


# ============================================================================== GAMEPLAY EFFECTS API (§11–§15)
func make_effect_spec(effect: PFGameplayEffect, context: PFGameplayContext = null, level: int = 1) -> PFGameplayEffectSpec:
	var ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
	if ctx.get_valid_source_asc() == null:
		ctx.source_asc = self
	if ctx.get_valid_source_node() == null:
		ctx.source_node = get_owner_actor()
	if ctx.get_valid_instigator() == null:
		ctx.instigator = ctx.get_valid_source_node()
	return PFGameplayEffectSpec.make(effect, ctx, level)


func apply_effect_to_self(effect: PFGameplayEffect, context: PFGameplayContext = null, set_by_caller: Dictionary = {}) -> int:
	var sp: PFGameplayEffectSpec = make_effect_spec(effect, context)
	for k in set_by_caller.keys():
		sp.set_magnitude(String(k), float(set_by_caller[k]))
	return apply_effect_spec_to_self(sp)


func apply_effect_to_target(effect: PFGameplayEffect, target_asc: Node, context: PFGameplayContext = null, set_by_caller: Dictionary = {}) -> int:
	var sp: PFGameplayEffectSpec = make_effect_spec(effect, context)
	for k in set_by_caller.keys():
		sp.set_magnitude(String(k), float(set_by_caller[k]))
	return apply_effect_spec_to_target(sp, target_asc)


func apply_effect_spec_to_target(spec: PFGameplayEffectSpec, target_asc: Node) -> int:
	if spec == null or not spec.is_valid() or target_asc == null or not is_instance_valid(target_asc):
		return 0
	if target_asc.has_method("apply_effect_spec_to_self"):
		return int(target_asc.call("apply_effect_spec_to_self", spec))
	return 0


func apply_effect_spec_to_self(spec: PFGameplayEffectSpec) -> int:
	if spec == null or not spec.is_valid():
		return 0
	var def: PFGameplayEffect = spec.effect

	# 1. Проверка условий применения, блокировок и иммунитета
	if not def.immunity_tags.is_empty() and tags.has_any(def.immunity_tags, false):
		return 0
	if not def.required_tags.is_empty() and not tags.has_all(def.required_tags, false):
		return 0
	if not def.blocked_tags.is_empty() and tags.has_any(def.blocked_tags, false):
		return 0

	# Подготавливаем независимую копию спеки с заполненным target-контекстом
	var applied_spec: PFGameplayEffectSpec = spec.duplicate_spec()
	if applied_spec.context == null:
		applied_spec.context = PFGameplayContext.new()
	applied_spec.context.target_asc = self
	applied_spec.context.target_node = get_owner_actor()

	# 2. Cleanse / Dispel указанных тегов эффектов
	if not def.remove_effects_with_tags.is_empty():
		remove_effects_with_tags(def.remove_effects_with_tags, "dispelled_by:" + def.effect_id)

	# 3. Мгновенный эффект (INSTANT)
	if def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT:
		_execute_effect_payload(applied_spec, maxi(1, applied_spec.initial_stacks), 0)
		_trigger_effect_instant_cues(def, applied_spec.context, 1)
		effect_applied.emit(0, def.effect_id, 1)
		return 1 # Возвращаем >0 как признак успешного применения Instant-эффекта

	# 4. Длительный или бесконечный эффект (DURATION / INFINITE) — обработка Stacking Policy
	var src_node: Node = applied_spec.context.get_valid_source_node()
	var src_id: int = src_node.get_instance_id() if src_node != null else 0
	var existing: PFActiveGameplayEffect = _find_stacking_match(def, src_id)

	if existing != null:
		match def.stacking_policy:
			PFGameplayEffect.StackingPolicy.REJECT_DUPLICATE:
				return 0
			PFGameplayEffect.StackingPolicy.REFRESH_DURATION:
				var new_dur: float = applied_spec.get_resolved_duration()
				if not existing.is_infinite():
					existing.duration_total = new_dur
					existing.remaining_duration = new_dur
				if def.reset_period_on_stack:
					existing.period_accumulator = 0.0
				_sync_active_effect_cues(existing)
				effect_applied.emit(existing.effect_handle, existing.effect_id, existing.stack_count)
				return existing.effect_handle
			PFGameplayEffect.StackingPolicy.ADD_STACK:
				var old_stacks: int = existing.stack_count
				var add_n: int = maxi(1, applied_spec.initial_stacks)
				if old_stacks >= def.max_stacks:
					match def.overflow_policy:
						PFGameplayEffect.StackOverflowPolicy.IGNORE_OVERFLOW:
							return existing.effect_handle
						PFGameplayEffect.StackOverflowPolicy.REFRESH_DURATION_ONLY:
							if not existing.is_infinite():
								existing.remaining_duration = existing.duration_total
							return existing.effect_handle
						PFGameplayEffect.StackOverflowPolicy.APPLY_OVERFLOW_EFFECT:
							if def.refresh_duration_on_stack and not existing.is_infinite():
								existing.remaining_duration = existing.duration_total
							if def.overflow_effect != null:
								var ov_sp: PFGameplayEffectSpec = make_effect_spec(def.overflow_effect, applied_spec.context)
								apply_effect_spec_to_self(ov_sp)
							return existing.effect_handle
				existing.stack_count = mini(def.max_stacks, old_stacks + add_n)
				if def.refresh_duration_on_stack and not existing.is_infinite():
					var rd: float = applied_spec.get_resolved_duration()
					existing.duration_total = rd
					existing.remaining_duration = rd
				if def.reset_period_on_stack:
					existing.period_accumulator = 0.0
				_sync_active_effect_modifiers(existing)
				_sync_active_effect_cues(existing)
				effect_stack_changed.emit(existing.effect_handle, existing.effect_id, old_stacks, existing.stack_count)
				effect_applied.emit(existing.effect_handle, existing.effect_id, existing.stack_count)
				return existing.effect_handle
			PFGameplayEffect.StackingPolicy.REPLACE_EXISTING:
				remove_effect_by_handle(existing.effect_handle, "replaced")
			PFGameplayEffect.StackingPolicy.KEEP_STRONGEST:
				var new_str: float = applied_spec.get_strength_score()
				var old_str: float = existing.spec.get_strength_score()
				if new_str > old_str + 0.0001:
					remove_effect_by_handle(existing.effect_handle, "replaced_by_stronger")
				elif absf(new_str - old_str) <= 0.0001:
					if not existing.is_infinite():
						existing.remaining_duration = maxf(existing.remaining_duration, applied_spec.get_resolved_duration())
					return existing.effect_handle
				else:
					return 0

	# 5. Создаём новый PFActiveGameplayEffect
	var handle: int = _next_effect_handle
	_next_effect_handle += 1
	applied_spec.context.effect_handle = handle

	var ae := PFActiveGameplayEffect.new()
	ae.effect_handle = handle
	ae.spec = applied_spec
	ae.effect_id = def.effect_id
	ae.duration_total = applied_spec.get_resolved_duration()
	ae.remaining_duration = ae.duration_total
	ae.period_sec = applied_spec.get_resolved_period()
	ae.stack_count = clampi(applied_spec.initial_stacks, 1, maxi(1, def.max_stacks))
	ae.start_game_time = game_time
	ae.source_node_id = src_id
	ae.owner_ability_activation_id = applied_spec.owner_ability_activation_id
	ae.bound_to_ability_lifetime = applied_spec.bound_to_ability_lifetime

	_active_effects[handle] = ae
	_active_effect_order.append(handle)

	# 6. Выдаём временные теги эффекта и отмечаем cooldown-теги
	var owner_token: String = "effect:%d" % handle
	for gt in applied_spec.get_all_granted_tags():
		var th: int = tags.add_tag_owned(String(gt), def.effect_id, "effect", owner_token)
		if th > 0:
			ae.granted_tag_handles.append(th)
		var norm_gt: String = PFGameplayTagContainer.normalize_tag(String(gt))
		if norm_gt.begins_with("cooldown."):
			_cooldown_tags_active[norm_gt] = handle
			cooldown_started.emit(norm_gt, ae.duration_total, handle)

	# 7. Для НЕ-периодических эффектов накладываем постоянные (временные) модификаторы атрибутов
	if not ae.is_periodic():
		_sync_active_effect_modifiers(ae)

	# 8. Длительные Cues эффекта
	_attach_active_effect_cues(ae)

	# 9. Первичное периодическое выполнение (если включено execute_periodic_on_apply)
	if ae.is_periodic() and def.execute_periodic_on_apply:
		ae.period_executions_count += 1
		_execute_effect_payload(ae.spec, ae.stack_count, handle)
		effect_periodic_executed.emit(handle, ae.effect_id, ae.period_executions_count)

	# Проверяем ongoing-теги сразу
	_update_effect_pause_state(ae)

	if _active_effects.has(handle):
		effect_applied.emit(handle, ae.effect_id, ae.stack_count)
	return handle


func _find_stacking_match(def: PFGameplayEffect, src_id: int) -> PFActiveGameplayEffect:
	if def.stacking_policy == PFGameplayEffect.StackingPolicy.INDEPENDENT:
		return null
	var target_id: int = get_instance_id()
	var probe_key: String = ""
	match def.stack_group:
		PFGameplayEffect.StackGroup.BY_EFFECT:
			probe_key = "eff:" + def.effect_id
		PFGameplayEffect.StackGroup.BY_SOURCE:
			probe_key = "src:%d:%s" % [src_id, def.effect_id]
		PFGameplayEffect.StackGroup.BY_TARGET:
			probe_key = "tgt:%d:%s" % [target_id, def.effect_id]

	for h in _active_effect_order:
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae != null and not ae.is_removed and ae.get_stack_group_key(target_id) == probe_key:
			return ae
	return null


func _sync_active_effect_modifiers(ae: PFActiveGameplayEffect) -> void:
	if ae == null or ae.spec == null or ae.spec.effect == null or ae.is_periodic():
		return
	var owner_token: String = "effect:%d" % ae.effect_handle
	if ae.is_paused:
		if not ae.active_modifier_handles.is_empty():
			attributes.remove_modifiers(ae.active_modifier_handles)
			ae.active_modifier_handles.clear()
		return
	var mods: Array[PFAttributeModifier] = ae.spec.effect.modifiers
	if mods.is_empty():
		return
	if ae.active_modifier_handles.size() == mods.size():
		attributes.begin_batch()
		for i in mods.size():
			var mag: float = ae.spec.resolve_modifier_magnitude(mods[i], ae.stack_count)
			attributes.update_modifier_magnitude(ae.active_modifier_handles[i], mag, ae.effect_id)
		attributes.commit_batch()
	else:
		if not ae.active_modifier_handles.is_empty():
			attributes.remove_modifiers(ae.active_modifier_handles)
			ae.active_modifier_handles.clear()
		attributes.begin_batch()
		for m in mods:
			if m == null:
				continue
			var mag: float = ae.spec.resolve_modifier_magnitude(m, ae.stack_count)
			var mh: int = attributes.add_modifier(m, ae.effect_id, owner_token, mag)
			if mh > 0:
				ae.active_modifier_handles.append(mh)
		attributes.commit_batch()


func _execute_effect_payload(spec: PFGameplayEffectSpec, stack_count: int, effect_handle: int) -> void:
	if spec == null or spec.effect == null:
		return
	var def: PFGameplayEffect = spec.effect
	var src_asc: Node = spec.context.get_valid_source_asc() if spec.context != null else null
	var eff_rng: RandomNumberGenerator = _rng
	if spec.use_seeded_rng:
		eff_rng = RandomNumberGenerator.new()
		eff_rng.seed = spec.rng_seed + simulation_tick

	# 1. Прямые модификаторы (для INSTANT и PERIODIC изменяют Base Value!)
	if not def.modifiers.is_empty():
		attributes.begin_batch()
		for m in def.modifiers:
			if m == null:
				continue
			if not m.required_tags.is_empty() and not tags.has_all(m.required_tags, false):
				continue
			if not m.blocked_tags.is_empty() and tags.has_any(m.blocked_tags, false):
				continue
			var mag: float = spec.resolve_modifier_magnitude(m, stack_count)
			match m.operation:
				PFAttributeModifier.Operation.ADD:
					attributes.modify_base_value(m.attribute_id, mag, def.effect_id)
				PFAttributeModifier.Operation.PERCENT_ADD:
					var cur_b: float = attributes.get_base_value(m.attribute_id)
					attributes.set_base_value(m.attribute_id, cur_b * (1.0 + mag), def.effect_id)
				PFAttributeModifier.Operation.MULTIPLY:
					var cur_m: float = attributes.get_base_value(m.attribute_id)
					attributes.set_base_value(m.attribute_id, cur_m * mag, def.effect_id)
				PFAttributeModifier.Operation.DIVIDE:
					if absf(mag) > 0.000001:
						var cur_d: float = attributes.get_base_value(m.attribute_id)
						attributes.set_base_value(m.attribute_id, cur_d / mag, def.effect_id)
				PFAttributeModifier.Operation.OVERRIDE:
					attributes.set_base_value(m.attribute_id, mag, def.effect_id)
		attributes.commit_batch()

	# 2. Расширяемый расчётный блок PFEffectExecution
	if def.execution != null:
		var outputs: Array[Dictionary] = def.execution.execute(spec, src_asc, self, stack_count, eff_rng)
		var pending_target_events: Array[Dictionary] = []
		var pending_source_events: Array[Dictionary] = []
		var pending_extra_effects: Array[PFGameplayEffect] = []

		attributes.begin_batch()
		for out in outputs:
			var aid: String = String(out.get("attribute_id", ""))
			var delta: float = float(out.get("delta", 0.0))
			if aid != "" and absf(delta) > 0.000001 and attributes.has_attribute(aid):
				attributes.modify_base_value(aid, delta, def.effect_id)
			var t_ev: String = String(out.get("target_event_tag", ""))
			if t_ev != "":
				pending_target_events.append({"tag": t_ev, "mag": absf(float(out.get("total_damage", delta))), "payload": out})
			var s_ev: String = String(out.get("source_event_tag", ""))
			if s_ev != "" and src_asc != null and is_instance_valid(src_asc):
				pending_source_events.append({"tag": s_ev, "mag": absf(float(out.get("total_damage", delta))), "payload": out})
			var ex_eff: Variant = out.get("extra_effect", null)
			if ex_eff is PFGameplayEffect:
				pending_extra_effects.append(ex_eff as PFGameplayEffect)
		attributes.commit_batch()

		# События и бонусные эффекты отправляются ПОСЛЕ фиксации атрибутов
		for pev in pending_target_events:
			var ev_ctx: PFGameplayContext = spec.context.duplicate_context() if spec.context != null else PFGameplayContext.new()
			ev_ctx.effect_handle = effect_handle
			ev_ctx.magnitude = float(pev["mag"])
			send_gameplay_event(String(pev["tag"]), float(pev["mag"]), pev["payload"] as Dictionary, ev_ctx)
		for sev in pending_source_events:
			if src_asc != null and is_instance_valid(src_asc) and src_asc.has_method("send_gameplay_event"):
				src_asc.call("send_gameplay_event", String(sev["tag"]), float(sev["mag"]), sev["payload"] as Dictionary, spec.context)
		for ex_e in pending_extra_effects:
			var ex_sp: PFGameplayEffectSpec = make_effect_spec(ex_e, spec.context)
			apply_effect_spec_to_self(ex_sp)


func _attach_active_effect_cues(ae: PFActiveGameplayEffect) -> void:
	if cue_manager == null or not is_instance_valid(cue_manager) or ae.spec == null or ae.spec.effect == null:
		return
	var def: PFGameplayEffect = ae.spec.effect
	var owner_token: String = "effect:%d" % ae.effect_handle
	var params: Dictionary = {"stack_count": ae.stack_count, "intensity": 1.0 + float(ae.stack_count - 1) * 0.25}
	for c_res in def.cue_resources:
		if c_res != null:
			var ch: int = cue_manager.add_cue(c_res, ae.spec.context, owner_token, params)
			if ch > 0:
				ae.active_cue_handles.append(ch)
	for c_tag in def.cue_tags:
		var ch2: int = cue_manager.add_cue(String(c_tag), ae.spec.context, owner_token, params)
		if ch2 > 0:
			ae.active_cue_handles.append(ch2)


func _sync_active_effect_cues(ae: PFActiveGameplayEffect) -> void:
	if cue_manager == null or not is_instance_valid(cue_manager):
		return
	var params: Dictionary = {"stack_count": ae.stack_count, "intensity": 1.0 + float(ae.stack_count - 1) * 0.25}
	for ch in ae.active_cue_handles:
		cue_manager.update_cue(ch, params)


func _trigger_effect_instant_cues(def: PFGameplayEffect, ctx: PFGameplayContext, stacks: int) -> void:
	if cue_manager == null or not is_instance_valid(cue_manager) or def == null:
		return
	var params: Dictionary = {"stack_count": stacks}
	for c_res in def.cue_resources:
		if c_res != null:
			cue_manager.execute_cue(c_res, ctx, params)
	for c_tag in def.cue_tags:
		cue_manager.execute_cue(String(c_tag), ctx, params)


func remove_effect_by_handle(effect_handle: int, reason: String = "removed") -> bool:
	if effect_handle <= 0 or not _active_effects.has(effect_handle):
		return false
	var ae: PFActiveGameplayEffect = _active_effects[effect_handle] as PFActiveGameplayEffect
	if ae == null or ae.is_removed:
		return false

	# Атомарно помечаем и убираем ДО отправки сигналов (защита от реентрантности!)
	ae.is_removed = true
	_active_effects.erase(effect_handle)
	_active_effect_order.erase(effect_handle)

	var ended_cd_tags: Array[String] = []
	for cd_tag in _cooldown_tags_active.keys().duplicate():
		if int(_cooldown_tags_active[cd_tag]) == effect_handle:
			_cooldown_tags_active.erase(cd_tag)
			ended_cd_tags.append(String(cd_tag))

	if not ae.active_modifier_handles.is_empty():
		attributes.remove_modifiers(ae.active_modifier_handles)
		ae.active_modifier_handles.clear()

	if not ae.granted_tag_handles.is_empty():
		tags.remove_tag_handles(ae.granted_tag_handles)
		ae.granted_tag_handles.clear()

	if cue_manager != null and is_instance_valid(cue_manager) and not ae.active_cue_handles.is_empty():
		for ch in ae.active_cue_handles:
			cue_manager.remove_cue(ch)
		ae.active_cue_handles.clear()

	for cdt in ended_cd_tags:
		cooldown_ended.emit(cdt)
	effect_removed.emit(effect_handle, ae.effect_id, reason)
	return true


func remove_effects_with_tags(query_tags: PackedStringArray, reason: String = "removed_by_tag") -> int:
	if query_tags.is_empty():
		return 0
	var to_remove: Array[int] = []
	for h in _active_effect_order:
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.spec == null:
			continue
		for qt in query_tags:
			if ae.spec.has_matching_tag(String(qt)):
				to_remove.append(h)
				break
	var cnt: int = 0
	for h in to_remove:
		if remove_effect_by_handle(h, reason):
			cnt += 1
	return cnt


func remove_all_effects(reason: String = "clear_all") -> int:
	var handles: Array[int] = _active_effect_order.duplicate()
	var cnt: int = 0
	for h in handles:
		if remove_effect_by_handle(h, reason):
			cnt += 1
	return cnt


func get_active_effect(effect_handle: int) -> PFActiveGameplayEffect:
	return _active_effects.get(effect_handle, null) as PFActiveGameplayEffect


func get_active_effects() -> Array[PFActiveGameplayEffect]:
	var out: Array[PFActiveGameplayEffect] = []
	for h in _active_effect_order:
		if _active_effects.has(h):
			out.append(_active_effects[h] as PFActiveGameplayEffect)
	return out


func get_active_effect_count() -> int:
	return _active_effects.size()


func _update_effect_pause_state(ae: PFActiveGameplayEffect) -> void:
	if ae == null or ae.is_removed or ae.spec == null or ae.spec.effect == null:
		return
	var def: PFGameplayEffect = ae.spec.effect
	var should_pause: bool = false
	if not def.ongoing_required_tags.is_empty() and not tags.has_all(def.ongoing_required_tags, false):
		should_pause = true
	if not def.ongoing_blocked_tags.is_empty() and tags.has_any(def.ongoing_blocked_tags, false):
		should_pause = true
	if ae.is_paused != should_pause:
		ae.is_paused = should_pause
		if not ae.is_periodic():
			_sync_active_effect_modifiers(ae)


# ============================================================================== COOLDOWNS API (§21 — НА БАЗЕ GAMEPLAY EFFECTS!)
func get_cooldown_info(tag_or_ability_id: String) -> Dictionary:
	var query_tags := PackedStringArray()
	if _handle_by_ability_id.has(tag_or_ability_id):
		var sp: PFAbilitySpec = _specs_by_handle[_handle_by_ability_id[tag_or_ability_id]] as PFAbilitySpec
		if sp != null and sp.definition != null:
			for ct in sp.definition.get_effective_cooldown_tags():
				query_tags.append(String(ct))
			for gt in sp.definition.cooldown_group_tags:
				query_tags.append(String(gt))
	if query_tags.is_empty():
		query_tags.append(PFGameplayTagContainer.normalize_tag(tag_or_ability_id))

	var best_rem: float = 0.0
	var best_total: float = 0.0
	var best_tag: String = ""
	var best_handle: int = 0
	for h in _active_effect_order:
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.spec == null:
			continue
		for qt in query_tags:
			if ae.spec.has_matching_tag(String(qt)):
				if ae.remaining_duration > best_rem:
					best_rem = ae.remaining_duration
					best_total = ae.duration_total
					best_tag = String(qt)
					best_handle = h
	var active: bool = best_rem > TIME_EPS
	return {
		"active": active,
		"remaining": best_rem,
		"total": best_total,
		"progress_01": clampf(1.0 - (best_rem / maxf(0.0001, best_total)), 0.0, 1.0) if active else 1.0,
		"tag": best_tag,
		"effect_handle": best_handle,
	}


func reset_cooldown(tag_or_ability_id: String) -> int:
	var info: Dictionary = get_cooldown_info(tag_or_ability_id)
	if bool(info["active"]):
		var h: int = int(info["effect_handle"])
		if h > 0 and remove_effect_by_handle(h, "cooldown_reset"):
			return 1
	return remove_effects_with_tags(PackedStringArray([tag_or_ability_id]), "cooldown_reset")


func modify_cooldown(tag_or_ability_id: String, delta_sec: float) -> int:
	var norm: String = PFGameplayTagContainer.normalize_tag(tag_or_ability_id)
	var modified: int = 0
	for h in _active_effect_order.duplicate():
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae != null and ae.spec != null and ae.spec.has_matching_tag(norm):
			ae.remaining_duration += delta_sec
			if delta_sec > 0.0 and ae.remaining_duration > ae.duration_total:
				ae.duration_total = ae.remaining_duration
			modified += 1
			if ae.remaining_duration <= TIME_EPS:
				remove_effect_by_handle(h, "cooldown_reduced_to_zero")
	return modified


func _apply_cooldown_effect(cd_tags: PackedStringArray, base_dur: float, ability_id: String, ctx: PFGameplayContext) -> int:
	if cd_tags.is_empty() or base_dur <= TIME_EPS:
		return 0
	var mult: float = 1.0
	if attributes.has_attribute("cooldown_multiplier"):
		mult = maxf(0.05, attributes.get_value("cooldown_multiplier", 1.0))
	var final_dur: float = maxf(0.01, base_dur * mult)

	var cd_eff := PFGameplayEffect.new()
	cd_eff.effect_id = "cd:" + String(cd_tags[0])
	cd_eff.display_name = "Cooldown (%s)" % ability_id
	cd_eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	cd_eff.duration_sec = final_dur
	cd_eff.asset_tags = cd_tags.duplicate()
	cd_eff.granted_tags = cd_tags.duplicate()
	cd_eff.stacking_policy = PFGameplayEffect.StackingPolicy.REPLACE_EXISTING
	cd_eff.stack_group = PFGameplayEffect.StackGroup.BY_EFFECT
	var sp: PFGameplayEffectSpec = make_effect_spec(cd_eff, ctx)
	return apply_effect_spec_to_self(sp)


# ============================================================================== ABILITIES API (§16–§23, §28–§29)
func grant_ability(ability_def: PFGameplayAbility, level: int = 1, grant_source: String = "manual") -> int:
	if ability_def == null or ability_def.ability_id.strip_edges().is_empty():
		return 0
	var aid: String = ability_def.ability_id.strip_edges()
	if _handle_by_ability_id.has(aid):
		var existing_h: int = int(_handle_by_ability_id[aid])
		var existing_sp: PFAbilitySpec = _specs_by_handle[existing_h] as PFAbilitySpec
		existing_sp.level = level
		return existing_h

	var handle: int = _next_ability_handle
	_next_ability_handle += 1
	var spec := PFAbilitySpec.new()
	spec.ability_handle = handle
	spec.ability_id = aid
	spec.definition = ability_def
	spec.level = level
	spec.grant_source = grant_source
	spec.input_action = ability_def.input_action

	_specs_by_handle[handle] = spec
	_handle_by_ability_id[aid] = handle
	ability_granted.emit(spec)

	# Пассивная способность активируется автоматически при выдаче
	if ability_def.activation_policy == PFGameplayAbility.ActivationPolicy.PASSIVE_ON_GRANTED:
		try_activate_ability(aid)
	return handle


func revoke_ability(ability_id_or_handle: Variant, cancel_active: bool = true) -> bool:
	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	if spec == null:
		return false
	var handle: int = spec.ability_handle
	var aid: String = spec.ability_id

	if cancel_active:
		var inst_ids: Array[int] = spec.active_instance_ids.duplicate()
		for iid in inst_ids:
			cancel_ability_instance(iid, "ability_revoked")

	_specs_by_handle.erase(handle)
	if _handle_by_ability_id.get(aid, 0) == handle:
		_handle_by_ability_id.erase(aid)
	ability_revoked.emit(handle, aid)
	return true


func has_ability(ability_id: String) -> bool:
	return _handle_by_ability_id.has(ability_id)


func get_ability_spec(ability_id_or_handle: Variant) -> PFAbilitySpec:
	return _resolve_spec(ability_id_or_handle)


func get_granted_abilities() -> Array[PFAbilitySpec]:
	var out: Array[PFAbilitySpec] = []
	for h in _specs_by_handle.keys():
		out.append(_specs_by_handle[h] as PFAbilitySpec)
	return out


func _resolve_spec(ability_id_or_handle: Variant) -> PFAbilitySpec:
	if ability_id_or_handle is int:
		return _specs_by_handle.get(int(ability_id_or_handle), null) as PFAbilitySpec
	if ability_id_or_handle is String:
		var aid: String = String(ability_id_or_handle)
		if _handle_by_ability_id.has(aid):
			return _specs_by_handle.get(int(_handle_by_ability_id[aid]), null) as PFAbilitySpec
	return null


## Чистая проверка возможности активации — ZERO побочных эффектов! (§17.4)
func can_activate_ability(
	ability_id_or_handle: Variant,
	context: PFGameplayContext = null,
	target_data: PFTargetData2D = null
) -> PFActivationResult:
	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	var req_name: String = String(ability_id_or_handle) if ability_id_or_handle is String else ("handle:%s" % str(ability_id_or_handle))
	if spec == null or spec.definition == null:
		return PFActivationResult.fail(req_name, PFActivationResult.FailureReason.MISSING_ABILITY, "Ability not granted: " + req_name)

	var def: PFGameplayAbility = spec.definition
	var aid: String = spec.ability_id

	# 1. Реентрантный бюджет
	if _reentrancy_depth >= max_reentrancy_depth:
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED, "Max reentrancy depth exceeded")

	# 2. Мёртвый владелец
	if not def.allow_while_dead and tags.has_tag("state.dead"):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.OWNER_DEAD, "Owner has state.dead")

	# 3. Retrigger policy
	if spec.has_active_instances() and def.retrigger_policy == PFGameplayAbility.RetriggerPolicy.REJECT_WHILE_ACTIVE:
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.ALREADY_ACTIVE, "Ability already active")

	# 4. Блокировка активными способностями (block_abilities_with_tags)
	for active_id in _active_instance_order:
		if not _active_instances.has(active_id):
			continue
		var a_inst: PFAbilityInstance = _active_instances[active_id] as PFAbilityInstance
		if a_inst == null or not a_inst.is_active():
			continue
		if a_inst.ability_handle == spec.ability_handle and def.retrigger_policy == PFGameplayAbility.RetriggerPolicy.CANCEL_PREVIOUS_AND_RESTART:
			continue
		if not a_inst.owned_block_tags.is_empty():
			for ab_tag in def.ability_tags:
				for blk in a_inst.owned_block_tags:
					if PFGameplayTagContainer.tag_matches_hierarchy(String(ab_tag), String(blk)):
						var res_blk := PFActivationResult.fail(aid, PFActivationResult.FailureReason.BLOCKED_BY_ABILITY, "Blocked by active ability '%s'" % a_inst.ability_id)
						res_blk.blocking_tags = PackedStringArray([String(blk)])
						return res_blk

	# 5. Кулдаун (индивидуальный и групповой — на базе Gameplay Effects + Cooldown Tags)
	var all_cd_tags := PackedStringArray()
	for t in def.get_effective_cooldown_tags():
		all_cd_tags.append(String(t))
	for gt in def.cooldown_group_tags:
		all_cd_tags.append(String(gt))
	if not all_cd_tags.is_empty():
		var cd_blocking := tags.get_matching_tags(all_cd_tags, false)
		if not cd_blocking.is_empty():
			var cd_info: Dictionary = get_cooldown_info(aid)
			var res_cd := PFActivationResult.fail(aid, PFActivationResult.FailureReason.COOLDOWN_ACTIVE, "Cooldown active (%.2fs)" % float(cd_info["remaining"]))
			res_cd.cooldown_remaining = float(cd_info["remaining"])
			res_cd.cooldown_tags = cd_blocking
			return res_cd

	# 6. Теги владельца (required / blocked / tag_query)
	if not def.required_tags.is_empty():
		var missing := tags.get_missing_tags(def.required_tags, false)
		if not missing.is_empty():
			var res_req := PFActivationResult.fail(aid, PFActivationResult.FailureReason.REQUIRED_TAG_MISSING, "Missing required tags: " + ", ".join(missing))
			res_req.missing_tags = missing
			return res_req

	if not def.blocked_tags.is_empty():
		var blocking := tags.get_matching_tags(def.blocked_tags, false)
		if not blocking.is_empty():
			var res_b := PFActivationResult.fail(aid, PFActivationResult.FailureReason.BLOCKED_BY_TAG, "Blocked by tags: " + ", ".join(blocking))
			res_b.blocking_tags = blocking
			return res_b

	if def.activation_tag_query != null and not def.activation_tag_query.matches(tags):
		var exp: Dictionary = def.activation_tag_query.explain(tags)
		var res_q := PFActivationResult.fail(aid, PFActivationResult.FailureReason.REQUIRED_TAG_MISSING, "Activation tag query failed")
		res_q.missing_tags = exp.get("missing_all", PackedStringArray()) as PackedStringArray
		res_q.blocking_tags = exp.get("blocking_none", PackedStringArray()) as PackedStringArray
		return res_q

	# 7. Ресурсы (costs)
	if not def.costs.is_empty():
		var afford: Dictionary = attributes.can_afford(def.costs)
		if not bool(afford["ok"]):
			var res_cost := PFActivationResult.fail(aid, PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES, "Insufficient resources")
			res_cost.missing_attributes = afford["missing"] as Dictionary
			return res_cost

	# 8. Проверка обязательности анимации
	if def.animation_required and (animation_adapter == null or not animation_adapter.is_valid()):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.ANIMATION_UNAVAILABLE, "Animation required but no valid animation adapter")

	# 9. Проверка целевых тегов (если цель уже передана или требуется при активации)
	var target_asc: Node = null
	if target_data != null and target_data.has_targets():
		target_asc = target_data.get_primary_asc()
	elif context != null and context.get_valid_target_asc() != null:
		target_asc = context.get_valid_target_asc()

	if def.require_valid_target and target_data == null and target_asc == null and def.targeting_query == null:
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.INVALID_TARGET, "Valid target required")

	if target_asc != null and is_instance_valid(target_asc):
		var t_tags: PFGameplayTagContainer = target_asc.get("tags") as PFGameplayTagContainer
		if t_tags != null:
			if not def.target_required_tags.is_empty():
				var t_miss := t_tags.get_missing_tags(def.target_required_tags, false)
				if not t_miss.is_empty():
					var res_tr := PFActivationResult.fail(aid, PFActivationResult.FailureReason.TARGET_REQUIRED_TAG_MISSING, "Target missing required tags")
					res_tr.missing_tags = t_miss
					return res_tr
			if not def.target_blocked_tags.is_empty():
				var t_blk := t_tags.get_matching_tags(def.target_blocked_tags, false)
				if not t_blk.is_empty():
					var res_tb := PFActivationResult.fail(aid, PFActivationResult.FailureReason.TARGET_BLOCKED_BY_TAG, "Target has blocked tags")
					res_tb.blocking_tags = t_blk
					return res_tb

	# 10. Пользовательская проверка подкласса
	var custom_err: String = def._can_activate_custom(self, context, target_data)
	if custom_err != "":
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.CUSTOM_CONDITION_FAILED, custom_err)

	return PFActivationResult.ok(aid, 0)


func try_activate_ability(
	ability_id_or_handle: Variant,
	context: PFGameplayContext = null,
	target_data: PFTargetData2D = null
) -> PFActivationResult:
	var check: PFActivationResult = can_activate_ability(ability_id_or_handle, context, target_data)
	if not check.success:
		if check.failure_reason == PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED:
			reentrancy_budget_overflows += 1
		_last_activation_failure = check.to_dict()
		ability_activation_failed.emit(check)
		return check

	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	var def: PFGameplayAbility = spec.definition

	# Предварительный поиск цели (если acquire_target_on_activate или require_valid_target без переданных target_data)
	var resolved_td: PFTargetData2D = target_data
	if resolved_td == null and def.targeting_query != null and (def.acquire_target_on_activate or def.require_valid_target):
		var ov: Dictionary = {}
		if context != null and context.metadata.has("targeting_overrides") and context.metadata["targeting_overrides"] is Dictionary:
			ov = (context.metadata["targeting_overrides"] as Dictionary).duplicate(true)
		resolved_td = def.targeting_query.execute(get_owner_actor(), self, ov)
		if def.require_valid_target and not resolved_td.has_targets():
			var fail_t := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.INVALID_TARGET, "No valid targets found by query")
			_last_activation_failure = fail_t.to_dict()
			ability_activation_failed.emit(fail_t)
			return fail_t

	_reentrancy_depth += 1

	# Retrigger: CANCEL_PREVIOUS_AND_RESTART
	if spec.has_active_instances() and def.retrigger_policy == PFGameplayAbility.RetriggerPolicy.CANCEL_PREVIOUS_AND_RESTART:
		for prev_id in spec.active_instance_ids.duplicate():
			cancel_ability_instance(prev_id, "retriggered")

	# Отмена других способностей по cancel_abilities_with_tags
	if not def.cancel_abilities_with_tags.is_empty():
		cancel_abilities_with_tags(def.cancel_abilities_with_tags, "cancelled_by:" + spec.ability_id, 0)

	# Создаём новый изолированный PFAbilityInstance
	var act_id: int = _next_activation_id
	_next_activation_id += 1

	var ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
	ctx.source_node = get_owner_actor()
	ctx.source_asc = self
	if ctx.get_valid_instigator() == null:
		ctx.instigator = ctx.source_node
	ctx.ability_id = spec.ability_id
	ctx.activation_id = act_id
	if resolved_td != null:
		ctx.target_data = resolved_td
		if ctx.get_valid_target_node() == null and resolved_td.has_targets():
			ctx.target_node = resolved_td.get_primary_entity()
			ctx.target_asc = resolved_td.get_primary_asc()

	var inst := PFAbilityInstance.new()
	inst.activation_id = act_id
	inst.ability_handle = spec.ability_handle
	inst.ability_id = spec.ability_id
	inst.spec = spec
	inst.definition = def
	inst.source_asc = self
	inst.context = ctx
	inst.target_data = resolved_td
	inst.start_game_time = game_time
	inst.state = PFAbilityInstance.State.ACTIVATING
	inst.owned_block_tags = def.block_abilities_with_tags.duplicate()

	_active_instances[act_id] = inst
	_active_instance_order.append(act_id)
	spec.active_instance_ids.append(act_id)

	# Выдаём временные теги способности ДО commit и _on_activate
	var owner_token: String = "ability:%d" % act_id
	for gt in def.granted_tags_while_active:
		var th: int = tags.add_tag_owned(String(gt), spec.ability_id, "ability", owner_token)
		if th > 0:
			inst.owned_tag_handles.append(th)

	# Commit при активации (ON_ACTIVATION)
	if def.commit_policy == PFGameplayAbility.CommitPolicy.ON_ACTIVATION:
		if not commit_ability_instance(inst):
			_finish_ability_instance(inst, PFAbilityInstance.State.FAILED, "commit_failed")
			_reentrancy_depth -= 1
			var fail_c := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES, "Commit failed at activation")
			_last_activation_failure = fail_c.to_dict()
			ability_activation_failed.emit(fail_c)
			return fail_c

	# Если способность ещё не была отменена реентрантно на этапе commit/tags -> переходим в ACTIVE и запускаем тело!
	if inst.state == PFAbilityInstance.State.ACTIVATING:
		inst.state = PFAbilityInstance.State.ACTIVE
		ability_activated.emit(inst)
		if inst.state == PFAbilityInstance.State.ACTIVE:
			def._on_activate(inst, self)

	_reentrancy_depth -= 1
	return PFActivationResult.ok(spec.ability_id, act_id)


func try_activate_by_input(input_action_name: String, context: PFGameplayContext = null) -> PFActivationResult:
	for h in _specs_by_handle.keys():
		var sp: PFAbilitySpec = _specs_by_handle[h] as PFAbilitySpec
		if sp != null and sp.input_action == input_action_name:
			return try_activate_ability(sp.ability_handle, context)
	return PFActivationResult.fail(input_action_name, PFActivationResult.FailureReason.MISSING_ABILITY, "No ability bound to input: " + input_action_name)


## Атомарный Commit способности (списание всех ресурсов + наложение cooldown-эффектов, защита от double-commit!).
func commit_ability_instance(inst: PFAbilityInstance) -> bool:
	if inst == null or inst.definition == null or not inst.is_active():
		return false
	if inst.committed:
		return true # Защита от повторного списания (double commit)!

	var def: PFGameplayAbility = inst.definition
	if not def.costs.is_empty():
		if not attributes.try_spend_resources(def.costs, inst.ability_id):
			return false
		inst.spent_costs = def.costs.duplicate(true)

	inst.committed = true
	if def.cooldown_sec > TIME_EPS:
		_apply_cooldown_effect(def.get_effective_cooldown_tags(), def.cooldown_sec, inst.ability_id, inst.context)
	if def.cooldown_group_sec > TIME_EPS and not def.cooldown_group_tags.is_empty():
		_apply_cooldown_effect(def.cooldown_group_tags, def.cooldown_group_sec, inst.ability_id, inst.context)

	ability_committed.emit(inst)
	return true


func cancel_ability_instance(activation_id: int, reason: String = "cancelled") -> bool:
	if not _active_instances.has(activation_id):
		return false
	var inst: PFAbilityInstance = _active_instances[activation_id] as PFAbilityInstance
	if inst == null or inst.is_terminated():
		return false
	_finish_ability_instance(inst, PFAbilityInstance.State.CANCELLED, reason)
	return true


func cancel_ability(ability_id_or_handle: Variant, reason: String = "cancelled") -> int:
	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	if spec == null:
		return 0
	var cnt: int = 0
	for iid in spec.active_instance_ids.duplicate():
		if cancel_ability_instance(iid, reason):
			cnt += 1
	return cnt


func cancel_abilities_with_tags(cancel_tags: PackedStringArray, reason: String = "cancelled_by_tag", exclude_activation_id: int = 0) -> int:
	if cancel_tags.is_empty():
		return 0
	var to_cancel: Array[int] = []
	for aid in _active_instance_order:
		if aid == exclude_activation_id or not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if inst == null or not inst.is_active() or inst.definition == null:
			continue
		var matched: bool = false
		for at in inst.definition.ability_tags:
			for ct in cancel_tags:
				if PFGameplayTagContainer.tag_matches_hierarchy(String(at), String(ct)):
					matched = true
					break
			if matched:
				break
		if matched:
			to_cancel.append(aid)
	var cnt: int = 0
	for aid in to_cancel:
		if cancel_ability_instance(aid, reason):
			cnt += 1
	return cnt


func cancel_all_abilities(reason: String = "cancel_all", keep_passive: bool = false) -> int:
	var cnt: int = 0
	for aid in _active_instance_order.duplicate():
		if not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if keep_passive and inst != null and inst.definition != null and inst.definition.activation_policy == PFGameplayAbility.ActivationPolicy.PASSIVE_ON_GRANTED:
			continue
		if cancel_ability_instance(aid, reason):
			cnt += 1
	return cnt


func _finish_ability_instance(inst: PFAbilityInstance, terminal_state: PFAbilityInstance.State, reason: String) -> void:
	if inst == null or inst.is_terminated() or inst.state == PFAbilityInstance.State.ENDING:
		return

	inst.state = PFAbilityInstance.State.ENDING
	inst.end_reason = reason
	inst.end_game_time = game_time

	var was_cancelled: bool = (
		terminal_state == PFAbilityInstance.State.CANCELLED
		or terminal_state == PFAbilityInstance.State.INTERRUPTED
		or terminal_state == PFAbilityInstance.State.FAILED
	)

	# Убираем из активных списков ДО отправки сигналов (защита от реентрантности!)
	_active_instances.erase(inst.activation_id)
	_active_instance_order.erase(inst.activation_id)
	if inst.spec != null:
		inst.spec.active_instance_ids.erase(inst.activation_id)

	# Политика возврата ресурсов (Refund Policy) при отмене
	if was_cancelled and inst.committed and inst.definition != null and not inst.spent_costs.is_empty():
		match inst.definition.refund_policy:
			PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL:
				attributes.restore_resources(inst.spent_costs, "refund:" + inst.ability_id)
			PFGameplayAbility.RefundPolicy.CUSTOM_REFUND:
				inst.definition._on_refund(inst, self, inst.spent_costs)

	# Однократная очистка всех задач, тегов, привязанных эффектов, Cues, override'ов и собственных анимаций
	inst.cleanup_all_owned_resources(was_cancelled, reason)
	inst.state = terminal_state

	# Записываем в ограниченный кольцевой буфер истории
	_completed_instance_history.append(inst.get_debug_dict())
	if _completed_instance_history.size() > max_completed_instance_history:
		_completed_instance_history.pop_front()

	# Хуки и сигналы
	if inst.definition != null:
		if was_cancelled:
			inst.definition._on_cancel(inst, self, reason)
		inst.definition._on_end(inst, self, not was_cancelled)

	if was_cancelled:
		ability_cancelled.emit(inst, reason)
	ability_ended.emit(inst, reason)


func get_active_ability_instances() -> Array[PFAbilityInstance]:
	var out: Array[PFAbilityInstance] = []
	for aid in _active_instance_order:
		if _active_instances.has(aid):
			out.append(_active_instances[aid] as PFAbilityInstance)
	return out


func get_active_ability_instance(activation_id: int) -> PFAbilityInstance:
	return _active_instances.get(activation_id, null) as PFAbilityInstance


func is_ability_active(ability_id: String) -> bool:
	var sp: PFAbilitySpec = _resolve_spec(ability_id)
	return sp != null and sp.has_active_instances()


# ============================================================================== GAMEPLAY EVENTS & РЕАКТИВНЫЕ СПОСОБНОСТИ
func send_gameplay_event(
	event_tag: String,
	magnitude: float = 0.0,
	payload: Dictionary = {},
	context: PFGameplayContext = null
) -> PFGameplayEvent:
	if _event_chain_depth >= max_event_chain_depth():
		event_budget_overflows += 1
		push_warning("PFAbilitySystemComponent(%s): reactive event chain budget (%d) exceeded on '%s'." % [get_owner_actor().name, max_event_chain_depth(), event_tag])
		return null

	var ev := PFGameplayEvent.make(event_tag, get_owner_actor(), get_owner_actor(), magnitude, payload, context)
	ev.event_id = _next_event_id
	_next_event_id += 1
	ev.simulation_tick = simulation_tick
	ev.event_time = game_time
	if context != null:
		if context.get_valid_source_node() != null:
			ev.source = context.get_valid_source_node()
		if context.get_valid_target_node() != null:
			ev.target = context.get_valid_target_node()

	_event_history.append(ev.to_dict())
	if _event_history.size() > max_event_history:
		_event_history.pop_front()

	_event_chain_depth += 1

	# 1. Внешние подписчики и WaitGameplayEvent задачи
	gameplay_event_received.emit(ev)

	# 2. Доставка активным способностям (_on_event)
	for aid in _active_instance_order.duplicate():
		if not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if inst != null and inst.is_active() and inst.definition != null:
			inst.definition._on_event(inst, self, ev)

	# 3. Реактивный запуск способностей с ActivationPolicy.GAMEPLAY_EVENT
	for h in _specs_by_handle.keys().duplicate():
		if not _specs_by_handle.has(h):
			continue
		var sp: PFAbilitySpec = _specs_by_handle[h] as PFAbilitySpec
		if sp == null or sp.definition == null:
			continue
		if sp.definition.activation_policy != PFGameplayAbility.ActivationPolicy.GAMEPLAY_EVENT:
			continue
		var matched: bool = false
		for trig_t in sp.definition.trigger_event_tags:
			if ev.matches_tag(String(trig_t), false):
				matched = true
				break
		if matched:
			var trig_ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
			trig_ctx.metadata["trigger_event"] = ev.to_dict()
			trig_ctx.magnitude = ev.magnitude
			try_activate_ability(sp.ability_handle, trig_ctx)

	_event_chain_depth -= 1
	return ev


func max_event_chain_depth() -> int:
	return max_reentrancy_depth


# ============================================================================== GAMEPLAY CUES УДОБНЫЕ ОБЁРТКИ
func execute_gameplay_cue(cue_or_tag: Variant, context: PFGameplayContext = null, params: Dictionary = {}) -> bool:
	if cue_manager == null or not is_instance_valid(cue_manager):
		return false
	var ctx: PFGameplayContext = context if context != null else PFGameplayContext.make(get_owner_actor(), self, get_owner_actor(), self)
	return cue_manager.execute_cue(cue_or_tag, ctx, params)


func add_gameplay_cue(cue_or_tag: Variant, context: PFGameplayContext = null, owner_handle: Variant = null, params: Dictionary = {}) -> int:
	if cue_manager == null or not is_instance_valid(cue_manager):
		return 0
	var ctx: PFGameplayContext = context if context != null else PFGameplayContext.make(get_owner_actor(), self, get_owner_actor(), self)
	return cue_manager.add_cue(cue_or_tag, ctx, owner_handle, params)


func remove_gameplay_cue(cue_handle: int) -> bool:
	if cue_manager == null or not is_instance_valid(cue_manager):
		return false
	return cue_manager.remove_cue(cue_handle)


# ============================================================================== РЕАКЦИИ НА ИЗМЕНЕНИЕ ТЕГОВ И СМЕРТЬ
func _on_tags_changed() -> void:
	if _processing_tag_reactions:
		return
	_processing_tag_reactions = true
	for h in _active_effect_order.duplicate():
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.is_removed or ae.spec == null or ae.spec.effect == null:
			continue
		var def: PFGameplayEffect = ae.spec.effect
		if not def.removal_tags.is_empty() and tags.has_any(def.removal_tags, false):
			remove_effect_by_handle(h, "removal_tag_present")
			continue
		_update_effect_pause_state(ae)
	_processing_tag_reactions = false


func _on_attribute_changed(info: Dictionary) -> void:
	if not auto_handle_death:
		return
	if String(info.get("attribute_id", "")) != "health":
		return
	var new_hp: float = float(info.get("new_value", 0.0))
	if new_hp <= TIME_EPS and not _dead_handled:
		_dead_handled = true
		tags.add_tag_owned("state.dead", "death", "system", "death_state")
		cancel_all_abilities("owner_died", false)
		if clear_effects_on_death:
			remove_all_effects("owner_died")
		send_gameplay_event("event.actor.died", 0.0, {"source_id": String(info.get("source_id", ""))})
		actor_died.emit(get_owner_actor(), null)
	elif new_hp > TIME_EPS and _dead_handled:
		_dead_handled = false
		tags.remove_all_for_owner("death_state")


# ============================================================================== ДИАГНОСТИКА И ПРОФИЛИРОВАНИЕ (§47, §64)
func get_event_history() -> Array[Dictionary]:
	return _event_history.duplicate(true)


func get_completed_instance_history() -> Array[Dictionary]:
	return _completed_instance_history.duplicate(true)


func get_debug_snapshot() -> Dictionary:
	var owner_n: Node = get_owner_actor()
	var ab_list: Array[Dictionary] = []
	for inst in get_active_ability_instances():
		ab_list.append(inst.get_debug_dict())
	var eff_list: Array[Dictionary] = []
	var cd_list: Array[Dictionary] = []
	for ae in get_active_effects():
		var d: Dictionary = ae.get_debug_dict()
		var is_cd: bool = false
		for gt in (d["granted_tags"] as PackedStringArray):
			if String(gt).begins_with("cooldown."):
				is_cd = true
				cd_list.append({
					"tag": String(gt),
					"remaining": ae.remaining_duration,
					"total": ae.duration_total,
					"progress_01": ae.get_progress_01(),
				})
		if not is_cd:
			eff_list.append(d)
	return {
		"actor_name": owner_n.name if owner_n != null else name,
		"simulation_tick": simulation_tick,
		"game_time": game_time,
		"is_paused": is_paused,
		"time_scale": time_scale,
		"animation_adapter": animation_adapter.get_adapter_kind() if animation_adapter != null else "none",
		"attributes": attributes.get_debug_snapshot(),
		"tags": tags.get_debug_snapshot(),
		"granted_abilities": _specs_by_handle.size(),
		"active_abilities": ab_list,
		"active_effects": eff_list,
		"cooldowns": cd_list,
		"cues": cue_manager.get_debug_snapshot() if (cue_manager != null and is_instance_valid(cue_manager)) else {},
		"recent_events": _event_history.slice(maxi(0, _event_history.size() - 12)),
		"last_activation_failure": _last_activation_failure.duplicate(true),
		"memory": {
			"event_history_size": _event_history.size(),
			"completed_instances_size": _completed_instance_history.size(),
			"active_effects": _active_effects.size(),
			"active_abilities": _active_instances.size(),
			"tag_handles": tags.get_active_handle_count(),
			"modifier_handles": attributes.get_active_modifier_count(),
			"reentrancy_overflows": reentrancy_budget_overflows,
			"event_overflows": event_budget_overflows,
		},
	}
