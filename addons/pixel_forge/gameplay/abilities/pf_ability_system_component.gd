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
@export var stable_actor_id: String = ""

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
@export_range(64, 2048, 64) var max_deferred_notifications: int = 512
@export_range(32, 1024, 32) var max_deferred_commands: int = 256

const MAX_TAG_REACTION_PASSES := 16

## Межакторный диагностический счётчик глубины причинной цепочки (строго защита от циклов, ZERO игрового состояния!).
static var _global_chain_depth: int = 0
static var _global_chain_id: int = 0
static var _next_global_chain_id: int = 1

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
var _cooldown_tags_active: Dictionary = {}  # cooldown_tag -> Array[int] (effect handles)

var _next_ability_handle: int = 1
var _next_activation_id: int = 1
## Active effect handles начинаются с 1001, чтобы legacy-возврат Instant (1) никогда не пересекался с активным handle (v5.0.1 §18).
var _next_effect_handle: int = 1001
var _next_effect_app_id: int = 1
var _next_commit_id: int = 1
var _next_event_id: int = 1

# Часы и RNG
var simulation_tick: int = 0
var game_time: float = 0.0
var _dt_accumulator: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _in_gameplay_tick: bool = false

# Транзакции и отложенные очереди (v5.0.1 §§3-4)
var _tx_depth: int = 0
var _tx_next_id: int = 1
var _tx_active_id: int = 0
var _tx_max_depth_seen: int = 0
var _deferred_notifications: Array[Callable] = []
var _deferred_commands: Array[Callable] = []
var deferred_notification_overflows: int = 0
var deferred_command_overflows: int = 0

# Защита от реентрантности, реактивных цепочек и диагностика
var _reentrancy_depth: int = 0
var _event_chain_depth: int = 0
var reentrancy_budget_overflows: int = 0
var event_budget_overflows: int = 0
var reactive_chain_overflows: int = 0
var tag_reaction_overflows: int = 0
var post_cleanup_registration_blocks: int = 0
var last_reactive_chain_id: int = 0
var max_reactive_chain_depth_seen: int = 0
var _event_history: Array[Dictionary] = []
var _completed_instance_history: Array[Dictionary] = []
var _last_activation_failure: Dictionary = {}
var last_failed_operation: Dictionary = {}
var last_invariant_violation: String = ""
var _initialized: bool = false
var _dead_handled: bool = false
var _processing_tag_reactions: bool = false
var _tags_reaction_dirty: bool = false
var _owner_actor_override: Node = null
var _dbg_last_snap_msec: int = 0
const DBG_SNAP_INTERVAL_MSEC := 100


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


func get_stable_actor_key() -> String:
	if not stable_actor_id.is_empty():
		return stable_actor_id
	var owner_n: Node = get_owner_actor()
	if owner_n != null and is_instance_valid(owner_n):
		return String(owner_n.name)
	return String(name)


static func _mix_u64(h: int, v: int) -> int:
	var x: int = (h ^ v) * 1099511628211
	x = x ^ ((x >> 33) & 0x7FFFFFFF)
	return x


static func _mix_str_u64(h: int, s: String) -> int:
	var x: int = h
	for i in s.length():
		x = _mix_u64(x, s.unicode_at(i))
	return _mix_u64(x, 0xFF)


## Детерминированное частотно-независимое хеширование RNG-потока (SplitMix64 + FNV-1a, v5.0.1 §27).
static func _compute_deterministic_seed(
	base_seed: int,
	source_key: String,
	target_key: String,
	effect_id: String,
	activation_id: int,
	application_id: int,
	execution_index: int,
	stream_id: int
) -> int:
	var h: int = 1469598103934665603
	h = _mix_u64(h, base_seed)
	h = _mix_str_u64(h, source_key)
	h = _mix_str_u64(h, target_key)
	h = _mix_str_u64(h, effect_id)
	h = _mix_u64(h, activation_id)
	h = _mix_u64(h, application_id)
	h = _mix_u64(h, execution_index)
	h = _mix_u64(h, stream_id)
	h = h ^ ((h >> 30) & 0x3FFFFFFFF)
	h = h * -4658895280553007687
	h = h ^ ((h >> 27) & 0x1FFFFFFFFF)
	return h & 0x7FFFFFFFFFFFFFFF


# ============================================================================== ТРАНЗАКЦИИ И БЮДЖЕТ РЕАКТИВНЫХ ЦЕПОЧЕК (v5.0.1 §§3-4, §28)
func _begin_transaction() -> int:
	_tx_depth += 1
	if _tx_depth > _tx_max_depth_seen:
		_tx_max_depth_seen = _tx_depth
	if _tx_depth == 1:
		_tx_active_id = _tx_next_id
		_tx_next_id += 1
	tags.begin_batch()
	attributes.begin_batch()
	return _tx_active_id


func _enqueue_notification(cb: Callable) -> bool:
	if not cb.is_valid():
		return false
	if _tx_depth > 0:
		if _deferred_notifications.size() >= max_deferred_notifications:
			deferred_notification_overflows += 1
			_record_invariant_violation("Deferred notification queue overflow (%d)." % max_deferred_notifications)
			push_warning("PFAbilitySystemComponent(%s): %s" % [get_stable_actor_key(), last_invariant_violation])
			return false
		_deferred_notifications.append(cb)
		return true
	cb.call()
	return true


func _enqueue_deferred_command(cb: Callable) -> bool:
	if not cb.is_valid():
		return false
	if _tx_depth > 0:
		if _deferred_commands.size() >= max_deferred_commands:
			deferred_command_overflows += 1
			_record_invariant_violation("Deferred command queue overflow (%d)." % max_deferred_commands)
			push_warning("PFAbilitySystemComponent(%s): %s" % [get_stable_actor_key(), last_invariant_violation])
			return false
		_deferred_commands.append(cb)
		return true
	cb.call()
	return true


func _end_transaction() -> void:
	if _tx_depth <= 0:
		return
	_tx_depth -= 1
	if _tx_depth > 0:
		attributes.commit_batch()
		tags.commit_batch()
		return
	_tx_active_id = 0
	var notifs: Array[Callable] = _deferred_notifications.duplicate()
	_deferred_notifications.clear()
	var cmds: Array[Callable] = _deferred_commands.duplicate()
	_deferred_commands.clear()

	# Стабильный порядок отправки после фиксации состояния (v5.0.1 §4):
	# 1) Tag notifications -> 2) Attribute notifications -> 3) Gameplay notifications -> 4) Deferred commands.
	tags.commit_batch()
	if not is_instance_valid(self):
		return
	attributes.commit_batch()
	if not is_instance_valid(self):
		return
	for cb in notifs:
		if not is_instance_valid(self):
			return
		if cb.is_valid():
			cb.call()
	for cmd in cmds:
		if not is_instance_valid(self):
			return
		if cmd.is_valid():
			cmd.call()


func _enter_reactive_chain(kind: String, op_label: String) -> bool:
	if _global_chain_depth >= max_reentrancy_depth:
		reactive_chain_overflows += 1
		if kind == "event":
			event_budget_overflows += 1
		elif kind == "ability":
			reentrancy_budget_overflows += 1
		var msg: String = "Reactive chain #%d depth budget (%d) exceeded on %s '%s'." % [_global_chain_id, max_reentrancy_depth, kind, op_label]
		_record_invariant_violation(msg)
		_record_failed_operation(kind, "REENTRANCY_BUDGET_EXCEEDED", msg)
		push_warning("PFAbilitySystemComponent(%s): %s" % [get_stable_actor_key(), msg])
		return false
	if _global_chain_depth == 0:
		_global_chain_id = _next_global_chain_id
		_next_global_chain_id += 1
	_global_chain_depth += 1
	last_reactive_chain_id = _global_chain_id
	if _global_chain_depth > max_reactive_chain_depth_seen:
		max_reactive_chain_depth_seen = _global_chain_depth
	return true


static func _exit_reactive_chain_static() -> void:
	_global_chain_depth = maxi(0, _global_chain_depth - 1)
	if _global_chain_depth == 0:
		_global_chain_id = 0


func _exit_reactive_chain() -> void:
	_exit_reactive_chain_static()


func _record_failed_operation(op: String, code: String, msg: String, extra: Dictionary = {}) -> void:
	last_failed_operation = {
		"operation": op,
		"reason": code,
		"message": msg,
		"game_time": game_time,
		"tick": simulation_tick,
		"chain_id": _global_chain_id,
		"extra": extra.duplicate(true),
	}


func _record_invariant_violation(msg: String) -> void:
	last_invariant_violation = "[t=%.2f tick=%d] %s" % [game_time, simulation_tick, msg]


func _emit_cooldown_started_if_active(norm_gt: String, dur_snap: float, handle: int, ae: PFActiveGameplayEffect) -> void:
	if _active_effects.has(handle) and ae.lifecycle_state == PFActiveGameplayEffect.LifecycleState.ACTIVE:
		cooldown_started.emit(norm_gt, dur_snap, handle)


func _emit_effect_applied_if_active(handle: int, ae: PFActiveGameplayEffect) -> void:
	if _active_effects.has(handle) and ae.lifecycle_state == PFActiveGameplayEffect.LifecycleState.ACTIVE:
		effect_applied.emit(handle, ae.effect_id, ae.stack_count)


func _emit_cooldown_ended_if_absent(cdt: String) -> void:
	if not _cooldown_tags_active.has(cdt):
		cooldown_ended.emit(cdt)


func _emit_effect_removed_deferred(effect_handle: int, eid: String, reason: String) -> void:
	effect_removed.emit(effect_handle, eid, reason)


func _record_post_cleanup_block(ab_id: String, act_id: int, kind: String) -> void:
	post_cleanup_registration_blocks += 1
	_record_failed_operation("register_owned_resource", "ABILITY_CANCELLED", "Blocked post-cleanup %s registration on %s#%d" % [kind, ab_id, act_id])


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
	var anim_prop: Variant = owner_n.get("layered_animator")
	if anim_prop is PFLayeredAnimator2D and is_instance_valid(anim_prop):
		set_animation_adapter(PFSpriteAnimationAdapter.new(anim_prop as PFLayeredAnimator2D, owner_n as Node2D))
		return
	for ch in owner_n.get_children():
		if ch is PFLayeredAnimator2D:
			set_animation_adapter(PFSpriteAnimationAdapter.new(ch as PFLayeredAnimator2D, owner_n as Node2D))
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
	var prev_in_tick: bool = _in_gameplay_tick
	_in_gameplay_tick = true

	# 1. Тик активных Gameplay Effects (новые эффекты, созданные на этом тике, не получают полный dt этого тика! v5.0.1 §25)
	var eff_snapshot: Array[int] = _active_effect_order.duplicate()
	for h in eff_snapshot:
		if not is_instance_valid(self):
			return
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or ae.is_paused:
			continue
		if ae.created_on_tick == simulation_tick:
			continue
		_tick_active_effect(ae, step_dt)

	# 2. Тик активных способностей и их задач (новые способности, созданные внутри тика, не получают весь dt этого тика!)
	var inst_snapshot: Array[int] = _active_instance_order.duplicate()
	for aid in inst_snapshot:
		if not is_instance_valid(self):
			return
		if not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if inst == null or not inst.is_active():
			continue
		if inst.created_on_tick == simulation_tick:
			continue
		inst.tick_tasks(step_dt)
		if inst.is_active() and inst.definition != null:
			inst.definition._on_tick(inst, self, step_dt)

	_in_gameplay_tick = prev_in_tick

	# 3. Шаг Cue Manager в manual-режиме
	if simulation_mode == SimulationMode.MANUAL and cue_manager != null and is_instance_valid(cue_manager):
		cue_manager.step_cues(step_dt)

	# 4. Опциональный rate-limited снимок в Godot Debugger (0 нагрузки в релизе и без активного отладчика!)
	if OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active():
		_emit_runtime_debug_snapshot(false)


func _tick_active_effect(ae: PFActiveGameplayEffect, step_dt: float) -> void:
	if ae == null or ae.spec == null or ae.spec.effect == null:
		return
	var def: PFGameplayEffect = ae.spec.effect
	var is_inf: bool = ae.is_infinite()
	# Включаем перенесённый остаток времени симуляции при предыдущем cap max_periods_per_tick (v5.1 §4.5).
	var dt_left: float = step_dt + ae.carryover_sim_dt
	ae.carryover_sim_dt = 0.0
	var executed_in_tick: int = 0
	var iter_guard: int = 0

	while dt_left > TIME_EPS or (ae.is_periodic() and ae.pending_periods > 0) or ((not is_inf) and ae.remaining_duration <= TIME_EPS):
		iter_guard += 1
		if iter_guard > 128:
			_record_invariant_violation("Effect '%s' exceeded max stack-decay iterations per tick (128)." % ae.effect_id)
			break
		if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or not _active_effects.has(ae.effect_handle):
			return

		var active_slice: float = dt_left if is_inf else minf(dt_left, maxf(0.0, ae.remaining_duration))
		dt_left = maxf(0.0, dt_left - active_slice)
		ae.elapsed_time += active_slice
		if not is_inf:
			ae.remaining_duration = maxf(0.0, ae.remaining_duration - active_slice)

		var hit_expiration_boundary: bool = (not is_inf) and (ae.remaining_duration <= TIME_EPS)
		var fired_periodic_at_boundary: bool = false

		# Периодические тики выполняются строго по накопленному игровому времени (FPS-independent, v5.0.1 §§22-24 + v5.1 §4.5!)
		if ae.is_periodic():
			ae.period_accumulator += active_slice
			var debt_capped: bool = false
			while ae.period_accumulator + TIME_EPS >= ae.period_sec:
				# Если достигли границы истечения и execute_periodic_at_expiration_boundary == false — подавляем пограничный тик.
				if hit_expiration_boundary and not def.execute_periodic_at_expiration_boundary and absf(ae.period_accumulator - ae.period_sec) <= TIME_EPS * 10.0:
					ae.period_accumulator = 0.0
					break
				if executed_in_tick >= ae.max_periods_per_tick:
					ae.period_overflow_count += 1
					var pend_n: int = int(floorf((ae.period_accumulator + TIME_EPS) / ae.period_sec))
					if def.period_overflow_policy == PFGameplayEffect.PeriodOverflowPolicy.CARRY_TIME_DEBT:
						ae.pending_periods = pend_n
						ae.remaining_time_debt = ae.period_accumulator
						# Сохраняем необработанный остаток времени симуляции (для последующих стаков/истечения!), не теряя длительность!
						ae.carryover_sim_dt = dt_left
						debt_capped = true
					else:
						ae.dropped_periods += pend_n
						ae.period_accumulator = fmod(ae.period_accumulator, ae.period_sec)
						ae.pending_periods = 0
						ae.remaining_time_debt = 0.0
					break
				ae.period_accumulator = maxf(0.0, ae.period_accumulator - ae.period_sec)
				executed_in_tick += 1
				ae.period_executions_count += 1
				if hit_expiration_boundary and ae.period_accumulator <= TIME_EPS * 10.0:
					fired_periodic_at_boundary = true
				_execute_effect_payload(ae.spec, ae.stack_count, ae.effect_handle, ae.application_id, ae.period_executions_count)
				effect_periodic_executed.emit(ae.effect_handle, ae.effect_id, ae.period_executions_count)
				if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or not _active_effects.has(ae.effect_handle):
					return
			if not debt_capped:
				ae.pending_periods = 0
				ae.remaining_time_debt = 0.0
			else:
				# Бюджет тика исчерпан в режиме CARRY_TIME_DEBT — дообработаем на следующем тике с сохранением carryover_sim_dt!
				return

		if is_inf:
			break

		if hit_expiration_boundary:
			var run_expire_payload: bool = def.execute_on_expire and not (fired_periodic_at_boundary and def.suppress_expire_if_periodic_at_boundary)
			if run_expire_payload:
				_execute_effect_payload(ae.spec, ae.stack_count, ae.effect_handle, ae.application_id, ae.period_executions_count + 1)
				if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or not _active_effects.has(ae.effect_handle):
					return
			if def.expiration_policy == PFGameplayEffect.StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH and ae.stack_count > 1:
				var old_s: int = ae.stack_count
				ae.stack_count -= 1
				ae.consume_expired_stack()
				ae.remaining_duration = ae.duration_total
				_sync_active_effect_modifiers(ae)
				_sync_active_effect_cues(ae)
				effect_stack_changed.emit(ae.effect_handle, ae.effect_id, old_s, ae.stack_count)
				# Остаток dt_left сохраняется и продолжает обрабатываться на обновлённом стаке в этой же петле!
				if ae.duration_total <= TIME_EPS:
					break
			else:
				remove_effect_by_handle(ae.effect_handle, "expired")
				return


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


## Узкий публичный контракт GAS для атомарного применения рассчитанного боевого результата (§§43-44).
## Применяет Guard, Shield, Health и Poise внутри единой GAS-транзакции без обхода clamping,
## attribute_changed уведомлений и единого жизненного цикла смерти (`state.dead` / `actor_died`).
func apply_resolved_damage(plan: Dictionary) -> Dictionary:
	var out := {
		"applied": false,
		"actual_guard_delta": 0.0,
		"guard_broken": false,
		"actual_shield_delta": 0.0,
		"actual_shield_damage": 0.0,
		"shield_absorbed": 0.0,
		"actual_health_delta": 0.0,
		"actual_health_damage": 0.0,
		"overkill": 0.0,
		"actual_poise_delta": 0.0,
		"poise_broken": false,
	}
	if plan.is_empty():
		return out
	var source_id: String = String(plan.get("source_id", "combat_damage"))
	var guard_attr: String = String(plan.get("guard_attribute", ""))
	var guard_dmg: float = maxf(0.0, float(plan.get("guard_damage", 0.0)))
	var final_dmg: float = maxf(0.0, float(plan.get("final_damage", 0.0)))
	var absorb_shield: bool = bool(plan.get("absorb_with_shield", true))
	var sh_mul: float = maxf(0.0001, float(plan.get("shield_damage_multiplier", 1.0)))
	var poise_dmg: float = maxf(0.0, float(plan.get("poise_damage", 0.0)))

	_begin_transaction()

	# 1. Guard / Stamina drain (если блок)
	if guard_attr != "" and guard_dmg > 0.00001 and has_attribute(guard_attr):
		var before_g: float = get_attribute_value(guard_attr)
		var after_g: float = modify_attribute_base_value(guard_attr, -guard_dmg, source_id + ":guard")
		out["actual_guard_delta"] = after_g - before_g
		if before_g + 0.0001 < guard_dmg or after_g <= attributes.get_effective_min_value(guard_attr) + 0.0001:
			out["guard_broken"] = true

	# 2. Shield absorption с честным разделением actual_shield_damage (ресурс щита) и shield_absorbed (входящий урон, §45!)
	var remaining: float = final_dmg
	if remaining > 0.00001 and absorb_shield and has_attribute("shield"):
		var sh_val: float = get_attribute_value("shield", 0.0)
		if sh_val > 0.00001:
			var want_sh: float = minf(sh_val, remaining * sh_mul)
			var after_sh: float = modify_attribute_base_value("shield", -want_sh, source_id + ":shield")
			var actual_sh_delta: float = after_sh - sh_val
			var act_sh_dmg: float = maxf(0.0, -actual_sh_delta)
			var incoming_absorbed: float = minf(remaining, act_sh_dmg / sh_mul)
			remaining = maxf(0.0, remaining - incoming_absorbed)
			out["actual_shield_delta"] = actual_sh_delta
			out["actual_shield_damage"] = act_sh_dmg
			out["shield_absorbed"] = incoming_absorbed

	# 3. Health damage & Overkill
	if remaining > 0.00001 and has_attribute("health"):
		var hp_before: float = get_attribute_value("health", 0.0)
		var hp_after: float = modify_attribute_base_value("health", -remaining, source_id)
		var actual_hp_delta: float = hp_after - hp_before
		var act_hp_dmg: float = maxf(0.0, -actual_hp_delta)
		out["actual_health_delta"] = actual_hp_delta
		out["actual_health_damage"] = act_hp_dmg
		out["overkill"] = maxf(0.0, remaining - act_hp_dmg)

	# 4. Poise damage
	if poise_dmg > 0.00001 and has_attribute("poise"):
		var p_before: float = get_attribute_value("poise")
		var p_after: float = modify_attribute_base_value("poise", -poise_dmg, source_id + ":poise")
		out["actual_poise_delta"] = p_after - p_before
		if p_after <= attributes.get_effective_min_value("poise") + 0.0001:
			out["poise_broken"] = true

	out["applied"] = true
	_end_transaction()
	return out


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


func apply_effect_spec_to_target_ex(spec: PFGameplayEffectSpec, target_asc: Node) -> Dictionary:
	if spec == null or not spec.is_valid() or target_asc == null or not is_instance_valid(target_asc):
		return _make_effect_result(false, false, 0, 0, 0, "rejected_invalid_target", 0, [], {}, "invalid_spec_or_target")
	if target_asc.has_method("apply_effect_spec_to_self_ex"):
		return target_asc.call("apply_effect_spec_to_self_ex", spec) as Dictionary
	var h: int = apply_effect_spec_to_target(spec, target_asc)
	var is_inst: bool = spec.effect.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT
	return _make_effect_result(h > 0, is_inst, 0 if is_inst else h, 0, 0, "applied" if h > 0 else "rejected", 1 if h > 0 else 0, [], {}, "" if h > 0 else "failed")


static func _make_effect_result(
	p_success: bool,
	p_is_instant: bool,
	p_active_handle: int,
	p_lease_id: int,
	p_op_id: int,
	p_app_result: String,
	p_stacks: int,
	p_exec_results: Array[Dictionary],
	p_actual_deltas: Dictionary,
	p_failure_reason: String
) -> Dictionary:
	return {
		"success": p_success,
		"is_instant": p_is_instant,
		"active_effect_handle": p_active_handle,
		"lease_id": p_lease_id,
		"operation_id": p_op_id,
		"application_result": p_app_result,
		"stack_count": p_stacks,
		"execution_results": p_exec_results,
		"actual_deltas": p_actual_deltas,
		"failure_reason": p_failure_reason,
	}


## Обратно-совместимая обёртка над `apply_effect_spec_to_self_ex`:
## Для активных эффектов возвращает handle (>= 1001), для Instant — 1 при успехе (не пересекается с active handles!), при отказе — 0.
func apply_effect_spec_to_self(spec: PFGameplayEffectSpec) -> int:
	var res: Dictionary = apply_effect_spec_to_self_ex(spec)
	if not bool(res["success"]):
		return 0
	if bool(res["is_instant"]):
		return 1
	return int(res["active_effect_handle"])


## Структурированное, транзакционно безопасное применение Gameplay Effect (v5.0.1 §§15-18, §28, §53).
func apply_effect_spec_to_self_ex(spec: PFGameplayEffectSpec) -> Dictionary:
	if spec == null or not spec.is_valid():
		return _make_effect_result(false, false, 0, 0, 0, "rejected_invalid_spec", 0, [], {}, "invalid_spec")
	var def: PFGameplayEffect = spec.effect

	# Защита от бесконечных рекурсивных цепочек эффектов и межакторных каскадов (v5.0.1 §28)
	if not _enter_reactive_chain("effect", def.effect_id):
		return _make_effect_result(false, def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT, 0, 0, 0, "rejected_reactive_budget", 0, [], {}, "reentrancy_budget_exceeded")

	# 1. Проверка условий применения, блокировок и иммунитета
	if not def.immunity_tags.is_empty() and tags.has_any(def.immunity_tags, false):
		_exit_reactive_chain()
		return _make_effect_result(false, def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT, 0, 0, 0, "rejected_immune", 0, [], {}, "immune")
	if not def.required_tags.is_empty() and not tags.has_all(def.required_tags, false):
		_exit_reactive_chain()
		return _make_effect_result(false, def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT, 0, 0, 0, "rejected_required_tags", 0, [], {}, "missing_required_tags")
	if not def.blocked_tags.is_empty() and tags.has_any(def.blocked_tags, false):
		_exit_reactive_chain()
		return _make_effect_result(false, def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT, 0, 0, 0, "rejected_blocked_tags", 0, [], {}, "blocked_by_tag")

	# Подготавливаем независимую копию спеки с заполненным target-контекстом
	var applied_spec: PFGameplayEffectSpec = spec.duplicate_spec()
	if applied_spec.context == null:
		applied_spec.context = PFGameplayContext.new()
	applied_spec.context.target_asc = self
	applied_spec.context.target_node = get_owner_actor()

	var app_id: int = _next_effect_app_id
	_next_effect_app_id += 1

	# 2. Cleanse / Dispel указанных тегов эффектов
	if not def.remove_effects_with_tags.is_empty():
		remove_effects_with_tags(def.remove_effects_with_tags, "dispelled_by:" + def.effect_id)
		if not is_instance_valid(self):
			_exit_reactive_chain()
			return _make_effect_result(false, false, 0, 0, app_id, "aborted_owner_destroyed", 0, [], {}, "owner_destroyed")

	# 3. Мгновенный эффект (INSTANT) — active_effect_handle ВСЕГДА 0!
	if def.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT:
		var stacks_i: int = maxi(1, applied_spec.initial_stacks)
		var payload_res: Dictionary = _execute_effect_payload(applied_spec, stacks_i, 0, app_id, 1)
		_trigger_effect_instant_cues(def, applied_spec.context, stacks_i)
		effect_applied.emit(0, def.effect_id, stacks_i)
		_exit_reactive_chain()
		return _make_effect_result(
			true, true, 0, 0, app_id, "applied", stacks_i,
			payload_res.get("execution_results", []) as Array[Dictionary],
			payload_res.get("actual_deltas", {}) as Dictionary,
			""
		)

	# 4. Длительный или бесконечный эффект (DURATION / INFINITE) — обработка Stacking Policy + владение lease (§17)
	var src_node: Node = applied_spec.context.get_valid_source_node()
	var src_id: int = src_node.get_instance_id() if src_node != null else 0
	var existing: PFActiveGameplayEffect = _find_stacking_match(def, src_id)

	if existing != null:
		match def.stacking_policy:
			PFGameplayEffect.StackingPolicy.REJECT_DUPLICATE:
				_exit_reactive_chain()
				return _make_effect_result(false, false, 0, 0, app_id, "rejected_duplicate", existing.stack_count, [], {}, "duplicate_rejected")
			PFGameplayEffect.StackingPolicy.REFRESH_DURATION:
				var new_dur: float = applied_spec.get_resolved_duration()
				if not existing.is_infinite():
					existing.duration_total = new_dur
					existing.remaining_duration = new_dur
				if def.reset_period_on_stack:
					existing.period_accumulator = 0.0
				var lid_ref: int = 0
				if applied_spec.bound_to_ability_lifetime:
					lid_ref = existing.add_owner_lease(applied_spec.owner_ability_activation_id, 0)
				else:
					existing.has_unbound_application = true
				_sync_active_effect_cues(existing)
				effect_applied.emit(existing.effect_handle, existing.effect_id, existing.stack_count)
				_exit_reactive_chain()
				return _make_effect_result(true, false, existing.effect_handle, lid_ref, app_id, "refreshed", existing.stack_count, [], {}, "")
			PFGameplayEffect.StackingPolicy.ADD_STACK:
				var old_stacks: int = existing.stack_count
				var add_n: int = maxi(1, applied_spec.initial_stacks)
				if old_stacks >= def.max_stacks:
					var lid_ov: int = 0
					if applied_spec.bound_to_ability_lifetime:
						lid_ov = existing.add_owner_lease(applied_spec.owner_ability_activation_id, 0)
					else:
						existing.has_unbound_application = true
					match def.overflow_policy:
						PFGameplayEffect.StackOverflowPolicy.IGNORE_OVERFLOW:
							_exit_reactive_chain()
							return _make_effect_result(true, false, existing.effect_handle, lid_ov, app_id, "overflow_ignored", existing.stack_count, [], {}, "")
						PFGameplayEffect.StackOverflowPolicy.REFRESH_DURATION_ONLY:
							if not existing.is_infinite():
								existing.remaining_duration = existing.duration_total
							_exit_reactive_chain()
							return _make_effect_result(true, false, existing.effect_handle, lid_ov, app_id, "overflow_refreshed", existing.stack_count, [], {}, "")
						PFGameplayEffect.StackOverflowPolicy.APPLY_OVERFLOW_EFFECT:
							if def.refresh_duration_on_stack and not existing.is_infinite():
								existing.remaining_duration = existing.duration_total
							if def.overflow_effect != null:
								var ov_sp: PFGameplayEffectSpec = make_effect_spec(def.overflow_effect, applied_spec.context)
								apply_effect_spec_to_self_ex(ov_sp)
							_exit_reactive_chain()
							return _make_effect_result(true, false, existing.effect_handle, lid_ov, app_id, "overflow_effect_applied", existing.stack_count, [], {}, "")
				var actual_added: int = mini(def.max_stacks, old_stacks + add_n) - old_stacks
				existing.stack_count = old_stacks + actual_added
				var lid_st: int = 0
				if applied_spec.bound_to_ability_lifetime:
					lid_st = existing.add_owner_lease(applied_spec.owner_ability_activation_id, actual_added)
				else:
					existing.has_unbound_application = true
					existing.unbound_stacks += actual_added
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
				_exit_reactive_chain()
				return _make_effect_result(true, false, existing.effect_handle, lid_st, app_id, "stacked", existing.stack_count, [], {}, "")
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
					var lid_ks: int = 0
					if applied_spec.bound_to_ability_lifetime:
						lid_ks = existing.add_owner_lease(applied_spec.owner_ability_activation_id, 0)
					else:
						existing.has_unbound_application = true
					_exit_reactive_chain()
					return _make_effect_result(true, false, existing.effect_handle, lid_ks, app_id, "refreshed_equal_strength", existing.stack_count, [], {}, "")
				else:
					_exit_reactive_chain()
					return _make_effect_result(false, false, 0, 0, app_id, "rejected_weaker", existing.stack_count, [], {}, "weaker_than_existing")

	if not is_instance_valid(self):
		_exit_reactive_chain()
		return _make_effect_result(false, false, 0, 0, app_id, "aborted_owner_destroyed", 0, [], {}, "owner_destroyed")

	# 5. Создаём новый PFActiveGameplayEffect с явным жизненным циклом PENDING -> APPLYING -> ACTIVE (§15)
	var handle: int = _next_effect_handle
	_next_effect_handle += 1
	applied_spec.context.effect_handle = handle

	var ae := PFActiveGameplayEffect.new()
	ae.effect_handle = handle
	ae.application_id = app_id
	ae.spec = applied_spec
	ae.effect_id = def.effect_id
	ae.lifecycle_state = PFActiveGameplayEffect.LifecycleState.APPLYING
	ae.duration_total = applied_spec.get_resolved_duration()
	ae.remaining_duration = ae.duration_total
	ae.period_sec = applied_spec.get_resolved_period()
	ae.stack_count = clampi(applied_spec.initial_stacks, 1, maxi(1, def.max_stacks))
	ae.start_game_time = game_time
	ae.created_on_tick = simulation_tick if _in_gameplay_tick else -1
	ae.source_node_id = src_id
	ae.owner_ability_activation_id = applied_spec.owner_ability_activation_id
	ae.bound_to_ability_lifetime = applied_spec.bound_to_ability_lifetime

	var lease_id: int = 0
	if applied_spec.bound_to_ability_lifetime:
		lease_id = ae.add_owner_lease(applied_spec.owner_ability_activation_id, ae.stack_count)
	else:
		ae.has_unbound_application = true
		ae.unbound_stacks = ae.stack_count

	# Транзакционно фиксируем все внутренние ресурсы (теги, кулдауны, модификаторы) ДО отправки внешних сигналов!
	_begin_transaction()
	_active_effects[handle] = ae
	_active_effect_order.append(handle)

	# 6. Временные теги и cooldown-источники (все handles регистрируются ДО уведомлений!)
	var owner_token: String = "effect:%d" % handle
	var is_cd_eff: bool = _is_cooldown_effect(ae)
	for gt in applied_spec.get_all_granted_tags():
		var th: int = tags.add_tag_owned(String(gt), def.effect_id, "effect", owner_token)
		if th > 0:
			ae.granted_tag_handles.append(th)
		var norm_gt: String = PFGameplayTagContainer.normalize_tag(String(gt))
		if norm_gt.begins_with("cooldown.") or is_cd_eff:
			if norm_gt.begins_with("cooldown."):
				if not _cooldown_tags_active.has(norm_gt):
					_cooldown_tags_active[norm_gt] = []
				var cd_arr: Array = _cooldown_tags_active[norm_gt] as Array
				if not cd_arr.has(handle):
					cd_arr.append(handle)
				var dur_snap: float = ae.duration_total
				_enqueue_notification(_emit_cooldown_started_if_active.bind(norm_gt, dur_snap, handle, ae))

	# 7. Для НЕ-периодических эффектов накладываем временные модификаторы атрибутов (внутри транзакции!)
	if not ae.is_periodic():
		_sync_active_effect_modifiers(ae)

	ae.lifecycle_state = PFActiveGameplayEffect.LifecycleState.ACTIVE
	_update_effect_pause_state(ae)

	# Уведомление effect_applied подавляется, если эффект был удалён в одном из ранних сигналов транзакции!
	_enqueue_notification(_emit_effect_applied_if_active.bind(handle, ae))
	_end_transaction()

	# Если эффект удалён в обработчиках tag_added / attribute_changed / cooldown_started — немедленно прерываем!
	if not is_instance_valid(self) or ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or not _active_effects.has(handle):
		_exit_reactive_chain()
		return _make_effect_result(false, false, 0, 0, app_id, "removed_during_apply", 0, [], {}, "removed_during_apply")

	# 8. Длительные Cues эффекта (с защитой от удаления внутри cue_added)
	_attach_active_effect_cues(ae)
	if not is_instance_valid(self) or ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or not _active_effects.has(handle):
		_exit_reactive_chain()
		return _make_effect_result(false, false, 0, 0, app_id, "removed_during_cue", 0, [], {}, "removed_during_cue")

	# 9. Первичное периодическое выполнение (если включено execute_periodic_on_apply)
	var init_exec: Array[Dictionary] = []
	var init_deltas: Dictionary = {}
	if ae.is_periodic() and def.execute_periodic_on_apply:
		ae.period_executions_count += 1
		var p_res: Dictionary = _execute_effect_payload(ae.spec, ae.stack_count, handle, ae.application_id, ae.period_executions_count)
		init_exec = p_res.get("execution_results", []) as Array[Dictionary]
		init_deltas = p_res.get("actual_deltas", {}) as Dictionary
		if is_instance_valid(self):
			effect_periodic_executed.emit(handle, ae.effect_id, ae.period_executions_count)

	_exit_reactive_chain()
	if not is_instance_valid(self) or ae.is_removed or not _active_effects.has(handle):
		return _make_effect_result(false, false, 0, 0, app_id, "removed_on_initial_period", 0, init_exec, init_deltas, "removed_on_initial_period")
	return _make_effect_result(true, false, handle, lease_id, app_id, "applied", ae.stack_count, init_exec, init_deltas, "")


## Освобождает конкретную аренду (lease) способности на разделяемом stacking-эффекте (v5.0.1 §17 + v5.1 §4.4).
## Разделяет фактические вклады leases, независимые стаки и права удержания:
## lease с нулевым вкладом НИКОГДА не создаёт фиктивных дополнительных стаков!
func release_effect_lease(effect_handle: int, lease_id: int, reason: String = "lease_released") -> bool:
	if effect_handle <= 0 or not _active_effects.has(effect_handle):
		return false
	var ae: PFActiveGameplayEffect = _active_effects[effect_handle] as PFActiveGameplayEffect
	if ae == null or ae.is_removed:
		return false
	if lease_id <= 0:
		return remove_effect_by_handle(effect_handle, reason)
	var rel: Dictionary = ae.release_owner_lease(lease_id)
	if not bool(rel["found"]):
		return false
	var contrib: int = int(rel["stacks_contributed"])
	var rem_leases: int = int(rel["remaining_leases"])
	if rem_leases == 0 and ae.unbound_stacks <= 0 and not ae.has_unbound_application:
		return remove_effect_by_handle(effect_handle, reason)
	if contrib > 0 and ae.stack_count > 1:
		var old_s: int = ae.stack_count
		var actual_contributed: int = ae.get_total_lease_contributed_stacks() + ae.unbound_stacks
		# Нулевой вклад другого lease даёт право удержания эффекта (минимум 1 стак, только если actual_contributed == 0),
		# но не прибавляет стаки сверх фактических вкладов оставшихся владельцев!
		var desired_s: int = actual_contributed if actual_contributed > 0 else 1
		ae.stack_count = clampi(mini(old_s - contrib, desired_s) if actual_contributed > 0 else desired_s, 1, old_s)
		if ae.stack_count != old_s:
			_sync_active_effect_modifiers(ae)
			_sync_active_effect_cues(ae)
			effect_stack_changed.emit(ae.effect_handle, ae.effect_id, old_s, ae.stack_count)
	return true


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


func _execute_effect_payload(
	spec: PFGameplayEffectSpec,
	stack_count: int,
	effect_handle: int,
	application_id: int = 0,
	execution_index: int = 1
) -> Dictionary:
	var actual_deltas: Dictionary = {}
	var exec_results: Array[Dictionary] = []
	if spec == null or spec.effect == null:
		return {"execution_results": exec_results, "actual_deltas": actual_deltas}
	var def: PFGameplayEffect = spec.effect
	var src_asc: Node = spec.context.get_valid_source_asc() if spec.context != null else null

	# Детерминированный частотно-независимый RNG (v5.0.1 §27: ZERO зависимости от simulation_tick / instance_id!)
	var eff_rng: RandomNumberGenerator = _rng
	var use_det_seed: bool = spec.use_seeded_rng or (rng_seed != 0)
	if use_det_seed:
		var base_seed: int = spec.rng_seed if spec.use_seeded_rng else rng_seed
		var src_key: String = String(src_asc.call("get_stable_actor_key")) if (src_asc != null and is_instance_valid(src_asc) and src_asc.has_method("get_stable_actor_key")) else ""
		var tgt_key: String = get_stable_actor_key()
		eff_rng = RandomNumberGenerator.new()
		eff_rng.seed = _compute_deterministic_seed(
			base_seed,
			src_key,
			tgt_key,
			def.effect_id,
			spec.owner_ability_activation_id,
			application_id,
			execution_index,
			spec.rng_stream_id
		)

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
			var before_v: float = attributes.get_value(m.attribute_id)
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
			var after_v: float = attributes.get_value(m.attribute_id)
			actual_deltas[m.attribute_id] = float(actual_deltas.get(m.attribute_id, 0.0)) + (after_v - before_v)
		attributes.commit_batch()

	# 2. Расширяемый расчётный блок PFEffectExecution (§53 + v5.1 §4.3: однозначная семантика фактического урона и overkill!)
	if def.execution != null:
		var outputs: Array[Dictionary] = def.execution.execute(spec, src_asc, self, stack_count, eff_rng)
		var pending_target_events: Array[Dictionary] = []
		var pending_source_events: Array[Dictionary] = []
		var pending_extra_effects: Array[PFGameplayEffect] = []
		var batch_actual_shield_delta: float = 0.0
		var shield_attr_id: String = def.execution.shield_attribute if def.execution.shield_attribute != "" else "shield"

		attributes.begin_batch()
		for raw_out in outputs:
			var out: Dictionary = raw_out.duplicate(true)
			var aid: String = String(out.get("attribute_id", ""))
			var delta: float = float(out.get("delta", 0.0))
			var actual_d: float = 0.0
			if aid != "" and absf(delta) > 0.000001 and attributes.has_attribute(aid):
				var before_a: float = attributes.get_value(aid)
				attributes.modify_base_value(aid, delta, def.effect_id)
				var after_a: float = attributes.get_value(aid)
				actual_d = after_a - before_a
				actual_deltas[aid] = float(actual_deltas.get(aid, 0.0)) + actual_d
			out["actual_delta"] = actual_d
			if aid == shield_attr_id and delta < 0.0:
				batch_actual_shield_delta += actual_d
				out["actual_shield_delta"] = actual_d
				out["actual_shield_damage"] = maxf(0.0, -actual_d)
				out["absorbed_damage"] = maxf(0.0, -actual_d)
				out["shield_absorbed"] = maxf(0.0, -actual_d)
			var is_damage_row: bool = (def.execution.mode == PFEffectExecution.ExecutionMode.DAMAGE_FORMULA and aid == def.execution.target_attribute) or out.has("actual_health_damage")
			if is_damage_row or aid == "health":
				var act_hp_dmg: float = maxf(0.0, -actual_d)
				var act_sh_dmg: float = maxf(0.0, -batch_actual_shield_delta)
				var req_hp_dmg: float = maxf(0.0, -delta)
				var overkill_val: float = maxf(0.0, req_hp_dmg - act_hp_dmg) if not bool(out.get("was_immune", false)) else 0.0
				var act_total_dmg: float = act_hp_dmg + act_sh_dmg
				out["actual_health_delta"] = actual_d
				out["actual_health_damage"] = act_hp_dmg
				out["actual_shield_delta"] = batch_actual_shield_delta
				out["actual_shield_damage"] = act_sh_dmg
				out["absorbed_damage"] = act_sh_dmg
				out["shield_absorbed"] = act_sh_dmg
				out["actual_total_damage"] = act_total_dmg
				out["overkill"] = overkill_val
				if not out.has("mitigated_damage"):
					out["mitigated_damage"] = maxf(0.0, float(out.get("requested_damage", 0.0)) - float(out.get("calculated_damage", 0.0)))
				if not out.has("blocked_damage"):
					out["blocked_damage"] = 0.0
				if not out.has("prevented_damage"):
					out["prevented_damage"] = float(out["mitigated_damage"]) + float(out["blocked_damage"]) + (float(out.get("requested_damage", 0.0)) if bool(out.get("was_immune", false)) else 0.0)
			exec_results.append(out)

			# Для событий урона event.magnitude однозначно передаёт фактический применённый урон (health + shield),
			# а все 9 компонент (requested / calculated / mitigated / absorbed / actual_health / actual_shield / overkill / blocked / prevented) лежат в payload!
			var ev_mag: float = float(out["actual_total_damage"]) if is_damage_row else absf(actual_d if absf(actual_d) > 0.000001 else delta)
			var t_ev: String = String(out.get("target_event_tag", ""))
			if t_ev != "":
				pending_target_events.append({"tag": t_ev, "mag": ev_mag, "payload": out})
			var s_ev: String = String(out.get("source_event_tag", ""))
			if s_ev != "" and src_asc != null and is_instance_valid(src_asc):
				pending_source_events.append({"tag": s_ev, "mag": ev_mag, "payload": out})
			var ex_eff: Variant = out.get("extra_effect", null)
			if ex_eff is PFGameplayEffect:
				pending_extra_effects.append(ex_eff as PFGameplayEffect)
		attributes.commit_batch()

		# События и бонусные эффекты отправляются ПОСЛЕ фиксации атрибутов
		for pev in pending_target_events:
			if not is_instance_valid(self):
				break
			var ev_ctx: PFGameplayContext = spec.context.duplicate_context() if spec.context != null else PFGameplayContext.new()
			ev_ctx.effect_handle = effect_handle
			ev_ctx.magnitude = float(pev["mag"])
			send_gameplay_event(String(pev["tag"]), float(pev["mag"]), pev["payload"] as Dictionary, ev_ctx)
		for sev in pending_source_events:
			if src_asc != null and is_instance_valid(src_asc) and src_asc.has_method("send_gameplay_event"):
				src_asc.call("send_gameplay_event", String(sev["tag"]), float(sev["mag"]), sev["payload"] as Dictionary, spec.context)
		for ex_e in pending_extra_effects:
			if not is_instance_valid(self):
				break
			var ex_sp: PFGameplayEffectSpec = make_effect_spec(ex_e, spec.context)
			apply_effect_spec_to_self_ex(ex_sp)

	return {"execution_results": exec_results, "actual_deltas": actual_deltas}


func _attach_active_effect_cues(ae: PFActiveGameplayEffect) -> void:
	if cue_manager == null or not is_instance_valid(cue_manager) or ae.spec == null or ae.spec.effect == null:
		return
	var def: PFGameplayEffect = ae.spec.effect
	var owner_token: String = "effect:%d" % ae.effect_handle
	var params: Dictionary = {"stack_count": ae.stack_count, "intensity": 1.0 + float(ae.stack_count - 1) * 0.25}
	for c_res in def.cue_resources:
		if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE:
			return
		if c_res != null:
			var ch: int = cue_manager.add_cue(c_res, ae.spec.context, owner_token, params)
			if ch > 0:
				if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE:
					cue_manager.remove_cue(ch)
					return
				ae.active_cue_handles.append(ch)
	for c_tag in def.cue_tags:
		if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE:
			return
		var ch2: int = cue_manager.add_cue(String(c_tag), ae.spec.context, owner_token, params)
		if ch2 > 0:
			if ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE:
				cue_manager.remove_cue(ch2)
				return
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
	if ae == null or ae.is_removed or ae.lifecycle_state == PFActiveGameplayEffect.LifecycleState.REMOVING or ae.lifecycle_state == PFActiveGameplayEffect.LifecycleState.REMOVED:
		return false

	# Атомарно переводим в REMOVING и убираем из реестров ДО любых внешних сигналов (v5.0.1 §16)!
	ae.lifecycle_state = PFActiveGameplayEffect.LifecycleState.REMOVING
	ae.is_removed = true
	_active_effects.erase(effect_handle)
	_active_effect_order.erase(effect_handle)

	_begin_transaction()
	var ended_cd_tags: Array[String] = []
	for cd_tag in _cooldown_tags_active.keys().duplicate():
		var handles_arr: Array = _cooldown_tags_active[cd_tag] as Array
		if handles_arr.has(effect_handle):
			handles_arr.erase(effect_handle)
			if handles_arr.is_empty():
				_cooldown_tags_active.erase(cd_tag)
				ended_cd_tags.append(String(cd_tag))

	if not ae.active_modifier_handles.is_empty():
		var mod_snap: Array[int] = ae.active_modifier_handles.duplicate()
		ae.active_modifier_handles.clear()
		attributes.remove_modifiers(mod_snap)

	if not ae.granted_tag_handles.is_empty():
		var tag_snap: Array[int] = ae.granted_tag_handles.duplicate()
		ae.granted_tag_handles.clear()
		tags.remove_tag_handles(tag_snap)

	if cue_manager != null and is_instance_valid(cue_manager) and not ae.active_cue_handles.is_empty():
		var cue_snap: Array[int] = ae.active_cue_handles.duplicate()
		ae.active_cue_handles.clear()
		for ch in cue_snap:
			cue_manager.remove_cue(ch)
	else:
		ae.active_cue_handles.clear()

	ae.owner_leases.clear()
	ae.lifecycle_state = PFActiveGameplayEffect.LifecycleState.REMOVED

	for cdt in ended_cd_tags:
		_enqueue_notification(_emit_cooldown_ended_if_absent.bind(cdt))
	_enqueue_notification(_emit_effect_removed_deferred.bind(effect_handle, ae.effect_id, reason))
	_end_transaction()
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
func _is_cooldown_effect(ae: PFActiveGameplayEffect) -> bool:
	if ae == null or ae.spec == null or ae.spec.effect == null:
		return false
	if bool(ae.spec.effect.metadata.get("pf_is_cooldown_effect", false)):
		return true
	for gt in ae.spec.get_all_granted_tags():
		if PFGameplayTagContainer.normalize_tag(String(gt)).begins_with("cooldown."):
			return true
	return false


func _resolve_cooldown_query_tags(tag_or_ability_id: String, scope: String = "all") -> PackedStringArray:
	var query_tags := PackedStringArray()
	if _handle_by_ability_id.has(tag_or_ability_id):
		var sp: PFAbilitySpec = _specs_by_handle[_handle_by_ability_id[tag_or_ability_id]] as PFAbilitySpec
		if sp != null and sp.definition != null:
			if scope == "all" or scope == "individual":
				for ct in sp.definition.get_effective_cooldown_tags():
					query_tags.append(PFGameplayTagContainer.normalize_tag(String(ct)))
			if scope == "all" or scope == "group":
				for gt in sp.definition.cooldown_group_tags:
					query_tags.append(PFGameplayTagContainer.normalize_tag(String(gt)))
	if query_tags.is_empty() and scope == "all":
		var norm: String = PFGameplayTagContainer.normalize_tag(tag_or_ability_id)
		if not norm.is_empty():
			query_tags.append(norm)
	elif query_tags.is_empty() and not _handle_by_ability_id.has(tag_or_ability_id):
		var norm2: String = PFGameplayTagContainer.normalize_tag(tag_or_ability_id)
		if not norm2.is_empty():
			query_tags.append(norm2)
	return query_tags


func get_active_cooldown_sources(tag_or_ability_id: String = "", scope: String = "all") -> Array[Dictionary]:
	var query_tags := PackedStringArray()
	if tag_or_ability_id != "":
		query_tags = _resolve_cooldown_query_tags(tag_or_ability_id, scope)
	var out: Array[Dictionary] = []
	for h in _active_effect_order:
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.is_removed or not _is_cooldown_effect(ae):
			continue
		var matched_tag: String = ""
		if query_tags.is_empty():
			for gt in ae.spec.get_all_granted_tags():
				var ng: String = PFGameplayTagContainer.normalize_tag(String(gt))
				if ng.begins_with("cooldown."):
					matched_tag = ng
					break
		else:
			for qt in query_tags:
				var q_norm: String = String(qt)
				if q_norm == "cooldown":
					if ae.spec.has_matching_tag("cooldown"):
						matched_tag = "cooldown"
						break
				else:
					# Конкретные теги cooldown.x и cooldown.x.group различаются строго точно (v5.0.1 §21)!
					for gt in ae.spec.get_all_granted_tags():
						if PFGameplayTagContainer.normalize_tag(String(gt)) == q_norm:
							matched_tag = q_norm
							break
					if matched_tag == "":
						for at in ae.spec.get_all_asset_tags():
							if PFGameplayTagContainer.normalize_tag(String(at)) == q_norm:
								matched_tag = q_norm
								break
					if matched_tag != "":
						break
		if matched_tag == "":
			continue
		var kind: String = String(ae.spec.effect.metadata.get("pf_cooldown_kind", "custom"))
		if scope == "individual" and kind == "group":
			continue
		if scope == "group" and kind == "individual":
			continue
		out.append({
			"effect_handle": h,
			"effect_id": ae.effect_id,
			"tag": matched_tag,
			"kind": kind,
			"ability_id": String(ae.spec.effect.metadata.get("pf_cooldown_ability_id", "")),
			"remaining": ae.remaining_duration,
			"total": ae.duration_total,
			"progress_01": ae.get_progress_01(),
		})
	return out


func get_cooldown_info(tag_or_ability_id: String, scope: String = "all") -> Dictionary:
	var sources: Array[Dictionary] = get_active_cooldown_sources(tag_or_ability_id, scope)
	var best_rem: float = 0.0
	var best_total: float = 0.0
	var best_tag: String = ""
	var best_handle: int = 0
	for s in sources:
		var rem: float = float(s["remaining"])
		if rem > best_rem:
			best_rem = rem
			best_total = float(s["total"])
			best_tag = String(s["tag"])
			best_handle = int(s["effect_handle"])
	var active: bool = best_rem > TIME_EPS
	return {
		"active": active,
		"remaining": best_rem,
		"total": best_total,
		"progress_01": clampf(1.0 - (best_rem / maxf(0.0001, best_total)), 0.0, 1.0) if active else 1.0,
		"tag": best_tag,
		"effect_handle": best_handle,
		"sources": sources,
	}


## Сбрасывает ВСЕ подходящие cooldown-эффекты (НИКОГДА не удаляет обычные не-cooldown эффекты! v5.0.1 §21).
func reset_cooldown(tag_or_ability_id: String, scope: String = "all") -> int:
	var sources: Array[Dictionary] = get_active_cooldown_sources(tag_or_ability_id, scope)
	var removed: int = 0
	for s in sources:
		var h: int = int(s["effect_handle"])
		if h > 0 and remove_effect_by_handle(h, "cooldown_reset"):
			removed += 1
	return removed


func reset_individual_cooldown(ability_id: String) -> int:
	return reset_cooldown(ability_id, "individual")


func reset_group_cooldown(group_tag_or_ability_id: String) -> int:
	return reset_cooldown(group_tag_or_ability_id, "group")


func modify_cooldown(tag_or_ability_id: String, delta_sec: float, scope: String = "all") -> int:
	var sources: Array[Dictionary] = get_active_cooldown_sources(tag_or_ability_id, scope)
	var modified: int = 0
	for s in sources:
		var h: int = int(s["effect_handle"])
		if not _active_effects.has(h):
			continue
		var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
		if ae == null or ae.is_removed:
			continue
		ae.remaining_duration += delta_sec
		if delta_sec > 0.0 and ae.remaining_duration > ae.duration_total:
			ae.duration_total = ae.remaining_duration
		modified += 1
		if ae.remaining_duration <= TIME_EPS:
			remove_effect_by_handle(h, "cooldown_reduced_to_zero")
	return modified


func _apply_cooldown_effect(
	cd_tags: PackedStringArray,
	base_dur: float,
	ability_id: String,
	ctx: PFGameplayContext,
	cooldown_kind: String = "individual"
) -> int:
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
	cd_eff.metadata = {
		"pf_is_cooldown_effect": true,
		"pf_cooldown_kind": cooldown_kind,
		"pf_cooldown_ability_id": ability_id,
	}
	var sp: PFGameplayEffectSpec = make_effect_spec(cd_eff, ctx)
	var res: Dictionary = apply_effect_spec_to_self_ex(sp)
	return int(res.get("active_effect_handle", 0)) if bool(res.get("success", false)) else 0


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


## Чистая проверка возможности активации — ZERO побочных эффектов! (§17.4, v5.0.1 §§9, 13, 31)
func can_activate_ability(
	ability_id_or_handle: Variant,
	context: PFGameplayContext = null,
	target_data: PFTargetData2D = null
) -> PFActivationResult:
	return _can_activate_ability_internal(ability_id_or_handle, context, target_data, false, 0)


## Чистая проверка возможности замены активной способности (игнорирует теги и block-ограничения
## конкретной заменяемой способности `replaced_activation_id`, чтобы не отменять текущую атаку
## перед проверкой стоимости/кулдауна новой! v5.1.1 §50).
func can_activate_ability_replacing(
	ability_id_or_handle: Variant,
	replaced_activation_id: int,
	context: PFGameplayContext = null,
	target_data: PFTargetData2D = null
) -> PFActivationResult:
	return _can_activate_ability_internal(ability_id_or_handle, context, target_data, false, replaced_activation_id)


func _can_activate_ability_internal(
	ability_id_or_handle: Variant,
	context: PFGameplayContext,
	target_data: PFTargetData2D,
	skip_chain_budget: bool,
	ignore_active_ability_id: int = 0
) -> PFActivationResult:
	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	var req_name: String = String(ability_id_or_handle) if ability_id_or_handle is String else ("handle:%s" % str(ability_id_or_handle))
	if spec == null or spec.definition == null:
		return PFActivationResult.fail(req_name, PFActivationResult.FailureReason.MISSING_ABILITY, "Ability not granted: " + req_name)

	var def: PFGameplayAbility = spec.definition
	var aid: String = spec.ability_id

	# 1. Реентрантный и межакторный реактивный бюджет
	if not skip_chain_budget and (_reentrancy_depth >= max_reentrancy_depth or _global_chain_depth >= max_reentrancy_depth):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED, "Max reactive/reentrancy depth exceeded")

	# 2. Мёртвый владелец
	if not def.allow_while_dead and tags.has_tag("state.dead"):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.OWNER_DEAD, "Owner has state.dead")

	# 3. Retrigger policy
	if spec.has_active_instances() and def.retrigger_policy == PFGameplayAbility.RetriggerPolicy.REJECT_WHILE_ACTIVE:
		var other_active: bool = false
		for act_id_s in spec.active_instance_ids:
			if int(act_id_s) != ignore_active_ability_id:
				other_active = true
				break
		if other_active or ignore_active_ability_id <= 0:
			return PFActivationResult.fail(aid, PFActivationResult.FailureReason.ALREADY_ACTIVE, "Ability already active")

	# 4. Блокировка активными способностями (block_abilities_with_tags)
	for active_id in _active_instance_order:
		if not _active_instances.has(active_id):
			continue
		if ignore_active_ability_id > 0 and active_id == ignore_active_ability_id:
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
		var blocking := PackedStringArray()
		if ignore_active_ability_id > 0:
			var excl_owner: String = "ability:%d" % ignore_active_ability_id
			for bt in def.blocked_tags:
				if tags.has_tag_from_other_owner(String(bt), excl_owner, false):
					blocking.append(String(bt))
		else:
			blocking = tags.get_matching_tags(def.blocked_tags, false)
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

	# 7. Ресурсы (costs) — разделяем игровой отказ и ошибку конфигурации (v5.0.1 §9, §50)!
	if not def.costs.is_empty():
		var afford: Dictionary = attributes.can_afford(def.costs)
		if not bool(afford["ok"]):
			if bool(afford.get("has_config_error", false)):
				var res_cfg := PFActivationResult.fail(aid, PFActivationResult.FailureReason.INVALID_RESOURCE_CONFIGURATION, "Invalid resource cost configuration: %s" % str(afford.get("config_errors", {})))
				res_cfg.missing_attributes = afford.get("config_errors", {}) as Dictionary
				return res_cfg
			var res_cost := PFActivationResult.fail(aid, PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES, "Insufficient resources")
			res_cost.missing_attributes = afford["missing"] as Dictionary
			return res_cost

	# 8. Проверка обязательности анимации
	if def.animation_required and (animation_adapter == null or not animation_adapter.is_valid()):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.ANIMATION_UNAVAILABLE, "Animation required but no valid animation adapter")

	# 9. Проверка целевых тегов (БЕЗ обхода target_required_tags при отсутствии ASC! v5.0.1 §31)
	var target_check: PFActivationResult = _validate_target_requirements(aid, def, context, target_data)
	if not target_check.success:
		return target_check

	# 10. Пользовательская проверка подкласса
	var custom_err: String = def._can_activate_custom(self, context, target_data)
	if custom_err != "":
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.CUSTOM_CONDITION_FAILED, custom_err)

	return PFActivationResult.ok(aid, 0)


func _validate_target_requirements(
	aid: String,
	def: PFGameplayAbility,
	context: PFGameplayContext,
	target_data: PFTargetData2D
) -> PFActivationResult:
	var has_explicit_target: bool = false
	var target_asc: Node = null
	if target_data != null and target_data.has_targets():
		has_explicit_target = true
		target_asc = target_data.get_primary_asc()
	elif context != null:
		if context.get_valid_target_asc() != null:
			has_explicit_target = true
			target_asc = context.get_valid_target_asc()
		elif context.get_valid_target_node() != null:
			has_explicit_target = true
			target_asc = PFTargetingQuery2D.resolve_asc_for_node(context.get_valid_target_node())

	if def.require_valid_target and not has_explicit_target and target_data == null and def.targeting_query == null:
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.INVALID_TARGET, "Valid target required")

	if has_explicit_target:
		if target_asc == null or not is_instance_valid(target_asc):
			if not def.target_required_tags.is_empty():
				var res_no_asc := PFActivationResult.fail(aid, PFActivationResult.FailureReason.TARGET_REQUIRED_TAG_MISSING, "Target has no ASC to satisfy required tags")
				res_no_asc.missing_tags = def.target_required_tags.duplicate()
				return res_no_asc
		else:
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
		_record_failed_operation("try_activate_ability", check.get_reason_name(), check.message, {"ability_id": check.ability_id})
		ability_activation_failed.emit(check)
		if OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active():
			_emit_runtime_debug_snapshot(true)
		return check

	var spec: PFAbilitySpec = _resolve_spec(ability_id_or_handle)
	var def: PFGameplayAbility = spec.definition
	var spec_handle: int = spec.ability_handle

	# Предварительный поиск цели (автоматические цели проходят те же проверки, что и явные! v5.0.1 §31)
	var resolved_td: PFTargetData2D = target_data
	if resolved_td == null and def.targeting_query != null and (def.acquire_target_on_activate or def.require_valid_target):
		var ov: Dictionary = {}
		if context != null and context.metadata.has("targeting_overrides") and context.metadata["targeting_overrides"] is Dictionary:
			ov = (context.metadata["targeting_overrides"] as Dictionary).duplicate(true)
		resolved_td = def.targeting_query.execute(get_owner_actor(), self, ov)
		if not def.target_required_tags.is_empty() or not def.target_blocked_tags.is_empty():
			var owner_n: Node = get_owner_actor()
			var orig_v: Variant = (owner_n as Node2D).global_position if (owner_n is Node2D) else null
			resolved_td.revalidate(-1.0, orig_v, def.target_required_tags, def.target_blocked_tags)
		if def.require_valid_target and not resolved_td.has_targets():
			var fail_t := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.INVALID_TARGET, "No valid targets found by query")
			_last_activation_failure = fail_t.to_dict()
			_record_failed_operation("try_activate_ability", fail_t.get_reason_name(), fail_t.message, {"ability_id": spec.ability_id})
			ability_activation_failed.emit(fail_t)
			return fail_t

	if not _enter_reactive_chain("ability", spec.ability_id):
		var fail_b := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED, "Reactive chain depth budget exceeded")
		_last_activation_failure = fail_b.to_dict()
		ability_activation_failed.emit(fail_b)
		return fail_b
	_reentrancy_depth += 1

	var had_cancellations: bool = false
	# Retrigger: CANCEL_PREVIOUS_AND_RESTART
	if spec.has_active_instances() and def.retrigger_policy == PFGameplayAbility.RetriggerPolicy.CANCEL_PREVIOUS_AND_RESTART:
		for prev_id in spec.active_instance_ids.duplicate():
			if cancel_ability_instance(prev_id, "retriggered"):
				had_cancellations = true

	# Отмена других способностей по cancel_abilities_with_tags
	if not def.cancel_abilities_with_tags.is_empty():
		if cancel_abilities_with_tags(def.cancel_abilities_with_tags, "cancelled_by:" + spec.ability_id, 0) > 0:
			had_cancellations = true

	# Повторная проверка актуальности после колбэков отмены конфликтующих способностей (v5.0.1 §13)!
	if not is_instance_valid(self):
		_reentrancy_depth -= 1
		_exit_reactive_chain()
		return PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Owner destroyed during cancellation")

	if had_cancellations:
		var post_spec: PFAbilitySpec = _resolve_spec(spec_handle)
		if post_spec == null or post_spec.definition == null:
			_reentrancy_depth -= 1
			_exit_reactive_chain()
			var fail_rev := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.MISSING_ABILITY, "Ability was revoked during conflicting ability cancellation")
			_last_activation_failure = fail_rev.to_dict()
			_record_failed_operation("try_activate_ability", fail_rev.get_reason_name(), fail_rev.message, {"ability_id": spec.ability_id})
			ability_activation_failed.emit(fail_rev)
			return fail_rev
		spec = post_spec
		def = spec.definition
		var recheck: PFActivationResult = _can_activate_ability_internal(spec_handle, context, resolved_td, true)
		if not recheck.success:
			_reentrancy_depth -= 1
			_exit_reactive_chain()
			_last_activation_failure = recheck.to_dict()
			_record_failed_operation("try_activate_ability", recheck.get_reason_name(), recheck.message, {"ability_id": spec.ability_id})
			ability_activation_failed.emit(recheck)
			return recheck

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
	inst.created_on_tick = simulation_tick if _in_gameplay_tick else -1
	inst.state = PFAbilityInstance.State.ACTIVATING
	inst.owned_block_tags = def.block_abilities_with_tags.duplicate()

	# Транзакция 1: Регистрация экземпляра + выдача и регистрация ВСЕХ временных тегов ДО отправки tag_added (v5.0.1 §11)!
	_begin_transaction()
	_active_instances[act_id] = inst
	_active_instance_order.append(act_id)
	spec.active_instance_ids.append(act_id)

	var owner_token: String = "ability:%d" % act_id
	for gt in def.granted_tags_while_active:
		var th: int = tags.add_tag_owned(String(gt), spec.ability_id, "ability", owner_token)
		if th > 0:
			inst.register_owned_tag(th)
	_end_transaction()

	# Если способность отменена внутри tag_added -> ZERO commit, ZERO сиротских тегов!
	if not is_instance_valid(self) or not inst.is_active():
		_reentrancy_depth -= 1
		_exit_reactive_chain()
		var fail_can := PFActivationResult.fail(spec.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Ability cancelled during tag granting: " + inst.end_reason)
		fail_can.activation_id = act_id
		_last_activation_failure = fail_can.to_dict()
		_record_failed_operation("try_activate_ability", fail_can.get_reason_name(), fail_can.message, {"ability_id": spec.ability_id, "activation_id": act_id})
		return fail_can

	# Транзакция 2: Атомарный Commit при активации (ON_ACTIVATION)
	if def.commit_policy == PFGameplayAbility.CommitPolicy.ON_ACTIVATION:
		var commit_res: PFActivationResult = commit_ability_instance_ex(inst)
		if not commit_res.success:
			if is_instance_valid(self) and not inst.is_terminated():
				_finish_ability_instance(inst, PFAbilityInstance.State.FAILED, "commit_failed:" + commit_res.get_reason_name())
			_reentrancy_depth -= 1
			_exit_reactive_chain()
			_last_activation_failure = commit_res.to_dict()
			if commit_res.failure_reason != PFActivationResult.FailureReason.ABILITY_CANCELLED:
				ability_activation_failed.emit(commit_res)
			return commit_res

	# Если способность всё ещё в ACTIVATING -> переходим в ACTIVE и запускаем тело!
	if is_instance_valid(self) and inst.state == PFAbilityInstance.State.ACTIVATING:
		inst.state = PFAbilityInstance.State.ACTIVE
		ability_activated.emit(inst)
		if is_instance_valid(self) and inst.state == PFAbilityInstance.State.ACTIVE:
			def._on_activate(inst, self)

	_reentrancy_depth -= 1
	_exit_reactive_chain()
	return PFActivationResult.ok(spec.ability_id, act_id)


func try_activate_by_input(input_action_name: String, context: PFGameplayContext = null) -> PFActivationResult:
	for h in _specs_by_handle.keys():
		var sp: PFAbilitySpec = _specs_by_handle[h] as PFAbilitySpec
		if sp != null and sp.input_action == input_action_name:
			return try_activate_ability(sp.ability_handle, context)
	return PFActivationResult.fail(input_action_name, PFActivationResult.FailureReason.MISSING_ABILITY, "No ability bound to input: " + input_action_name)


## Повторная проверка условий при Commit (включая отложенный Commit и групповые cooldowns без самоблокировки! v5.0.1 §§19-20).
func _validate_commit_requirements(inst: PFAbilityInstance) -> PFActivationResult:
	var def: PFGameplayAbility = inst.definition
	var aid: String = inst.ability_id

	# 1. Владелец жив
	if not def.allow_while_dead and tags.has_tag("state.dead"):
		return PFActivationResult.fail(aid, PFActivationResult.FailureReason.OWNER_DEAD, "Owner is dead at Commit time")

	# 2. Индивидуальные и ГРУППОВЫЕ кулдауны (предотвращает обход shared cooldown между пред-активированными способностями!)
	var all_cd_tags := PackedStringArray()
	for t in def.get_effective_cooldown_tags():
		all_cd_tags.append(String(t))
	for gt in def.cooldown_group_tags:
		all_cd_tags.append(String(gt))
	if not all_cd_tags.is_empty():
		var cd_blocking := tags.get_matching_tags(all_cd_tags, false)
		if not cd_blocking.is_empty():
			var cd_info: Dictionary = get_cooldown_info(aid)
			var res_cd := PFActivationResult.fail(aid, PFActivationResult.FailureReason.COOLDOWN_ACTIVE, "Cooldown active at Commit (%.2fs)" % float(cd_info["remaining"]))
			res_cd.cooldown_remaining = float(cd_info["remaining"])
			res_cd.cooldown_tags = cd_blocking
			return res_cd

	# 3. Теги владельца (исключаем теги, выданные самим этим экземпляром, чтобы не блокировать самого себя!)
	if def.revalidate_tags_on_deferred_commit and def.commit_policy != PFGameplayAbility.CommitPolicy.ON_ACTIVATION:
		if not def.required_tags.is_empty():
			var missing := tags.get_missing_tags(def.required_tags, false)
			if not missing.is_empty():
				var res_req := PFActivationResult.fail(aid, PFActivationResult.FailureReason.REQUIRED_TAG_MISSING, "Missing required tags at Commit: " + ", ".join(missing))
				res_req.missing_tags = missing
				return res_req
		if not def.blocked_tags.is_empty():
			var owner_token: String = "ability:%d" % inst.activation_id
			var blocking := tags.get_matching_tags_from_other_owner(def.blocked_tags, owner_token, false)
			if not blocking.is_empty():
				var res_b := PFActivationResult.fail(aid, PFActivationResult.FailureReason.BLOCKED_BY_TAG, "Blocked by tags at Commit: " + ", ".join(blocking))
				res_b.blocking_tags = blocking
				return res_b

	# 4. Ресурсы (costs)
	if not def.costs.is_empty():
		var afford: Dictionary = attributes.can_afford(def.costs)
		if not bool(afford["ok"]):
			if bool(afford.get("has_config_error", false)):
				var res_cfg := PFActivationResult.fail(aid, PFActivationResult.FailureReason.INVALID_RESOURCE_CONFIGURATION, "Invalid cost config at Commit: %s" % str(afford.get("config_errors", {})))
				res_cfg.missing_attributes = afford.get("config_errors", {}) as Dictionary
				return res_cfg
			var res_cost := PFActivationResult.fail(aid, PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES, "Insufficient resources at Commit")
			res_cost.missing_attributes = afford["missing"] as Dictionary
			return res_cost

	return PFActivationResult.ok(aid, inst.activation_id)


## Атомарный Commit с явным CommitState, проверкой владельца, отложенной ревалидацией и политикой Cancel-During-Commit (Model 1) (v5.0.1 §§5-7, §§19-20).
func commit_ability_instance_ex(inst: PFAbilityInstance) -> PFActivationResult:
	if inst == null or inst.definition == null:
		var r_inv := PFActivationResult.fail("", PFActivationResult.FailureReason.INVALID_ABILITY_INSTANCE, "Null ability instance or definition")
		_record_failed_operation("commit", r_inv.get_reason_name(), r_inv.message)
		return r_inv

	# Защита от передачи экземпляра чужого ASC (v5.0.1 §49)
	if inst.source_asc != self:
		var r_foreign := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.INVALID_ABILITY_INSTANCE, "Ability instance belongs to another ASC")
		_record_failed_operation("commit", r_foreign.get_reason_name(), r_foreign.message, {"activation_id": inst.activation_id})
		return r_foreign

	if inst.is_terminated() or inst.state == PFAbilityInstance.State.ENDING:
		var r_term := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Cannot commit terminated ability instance")
		r_term.activation_id = inst.activation_id
		_record_failed_operation("commit", r_term.get_reason_name(), r_term.message, {"activation_id": inst.activation_id})
		return r_term

	if _active_instances.get(inst.activation_id, null) != inst:
		var r_unreg := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.INVALID_ABILITY_INSTANCE, "Ability instance is not active in ASC registry")
		r_unreg.activation_id = inst.activation_id
		_record_failed_operation("commit", r_unreg.get_reason_name(), r_unreg.message, {"activation_id": inst.activation_id})
		return r_unreg

	# Явный автомат CommitState (v5.0.1 §5)
	match inst.commit_state:
		PFAbilityInstance.CommitState.COMMITTED:
			var r_dup := PFActivationResult.ok(inst.ability_id, inst.activation_id)
			r_dup.failure_reason = PFActivationResult.FailureReason.ALREADY_COMMITTED
			r_dup.message = "Already committed (idempotent)"
			return r_dup
		PFAbilityInstance.CommitState.COMMITTING:
			var r_prog := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.COMMIT_IN_PROGRESS, "Reentrant Commit rejected while COMMITTING")
			r_prog.activation_id = inst.activation_id
			_record_failed_operation("commit", r_prog.get_reason_name(), r_prog.message, {"activation_id": inst.activation_id})
			return r_prog
		PFAbilityInstance.CommitState.FAILED:
			var r_prev := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.COMMIT_REJECTED, "Previous Commit attempt already failed")
			r_prev.activation_id = inst.activation_id
			_record_failed_operation("commit", r_prev.get_reason_name(), r_prev.message, {"activation_id": inst.activation_id})
			return r_prev

	# Переходим в COMMITTING ДО любых операций, способных вызвать повторный вход!
	inst.commit_state = PFAbilityInstance.CommitState.COMMITTING

	# Повторная проверка условий Commit (ресурсы, индивидуальный и групповой cooldown, теги, состояние владельца)
	var val_res: PFActivationResult = _validate_commit_requirements(inst)
	if not val_res.success:
		inst.commit_state = PFAbilityInstance.CommitState.FAILED
		_record_failed_operation("commit", val_res.get_reason_name(), val_res.message, {"ability_id": inst.ability_id, "activation_id": inst.activation_id})
		return val_res

	var def: PFGameplayAbility = inst.definition
	var cid: int = _next_commit_id
	_next_commit_id += 1
	inst.commit_id = cid

	# Атомарная транзакция списания стоимости и создания ВСЕХ обязательных cooldown-эффектов (v5.1 §4.1: ZERO частичного списания и ZERO обхода CD!)
	_begin_transaction()
	var attr_cp: Dictionary = attributes.capture_batch_checkpoint(def.costs.keys())
	var tag_cp: Dictionary = tags.capture_batch_checkpoint()
	var notif_mark: int = _deferred_notifications.size()
	var cmd_mark: int = _deferred_commands.size()

	if not def.costs.is_empty():
		var spend_res: Dictionary = attributes.try_spend_resources_ex(def.costs, inst.ability_id, cid)
		if not bool(spend_res["ok"]):
			attributes.rollback_batch_checkpoint(attr_cp)
			tags.rollback_batch_checkpoint(tag_cp)
			_deferred_notifications.resize(notif_mark)
			_deferred_commands.resize(cmd_mark)
			inst.commit_state = PFAbilityInstance.CommitState.FAILED
			_end_transaction()
			var fr := PFActivationResult.FailureReason.INVALID_RESOURCE_CONFIGURATION if bool(spend_res.get("has_config_error", false)) else PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES
			var r_sf := PFActivationResult.fail(inst.ability_id, fr, "Atomic resource spend failed: " + String(spend_res.get("reason", "")))
			r_sf.activation_id = inst.activation_id
			r_sf.missing_attributes = (spend_res.get("missing", {}) as Dictionary).duplicate(true)
			_record_failed_operation("commit", r_sf.get_reason_name(), r_sf.message, {"activation_id": inst.activation_id})
			return r_sf
		var recs: Array[Dictionary] = []
		for r_item in (spend_res["spent_records"] as Array):
			var d_item: Dictionary = (r_item as Dictionary).duplicate(true)
			d_item["ability_id"] = inst.ability_id
			d_item["activation_id"] = inst.activation_id
			recs.append(d_item)
		inst.spent_records = recs
		inst.spent_costs = (spend_res["spent_map"] as Dictionary).duplicate(true)

	# Создаём индивидуальный и групповой cooldown внутри транзакции — если ЛЮБОЙ обязательный cooldown не создан,
	# откатываем и ресурсы, и первый cooldown ДО отправки внешних уведомлений!
	var created_cd_handles: Array[int] = []
	var cd_failed: bool = false
	var cd_fail_msg: String = ""
	var cd_fail_reason := PFActivationResult.FailureReason.COMMIT_REJECTED
	var pre_chain_overflows: int = reactive_chain_overflows

	var need_ind_cd: bool = def.cooldown_sec > TIME_EPS
	var need_grp_cd: bool = def.cooldown_group_sec > TIME_EPS and not def.cooldown_group_tags.is_empty()

	if need_ind_cd:
		var h_ind: int = _apply_cooldown_effect(def.get_effective_cooldown_tags(), def.cooldown_sec, inst.ability_id, inst.context, "individual")
		if h_ind > 0:
			created_cd_handles.append(h_ind)
		else:
			cd_failed = true
			cd_fail_msg = "Failed to apply mandatory individual cooldown"
	if not cd_failed and need_grp_cd:
		var h_grp: int = _apply_cooldown_effect(def.cooldown_group_tags, def.cooldown_group_sec, inst.ability_id, inst.context, "group")
		if h_grp > 0:
			created_cd_handles.append(h_grp)
		else:
			cd_failed = true
			cd_fail_msg = "Failed to apply mandatory group cooldown"

	if cd_failed:
		if reactive_chain_overflows > pre_chain_overflows:
			cd_fail_reason = PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED
		# Откатываем ТОЛЬКО созданные в этом Commit эффекты перезарядки (ранее существовавшие cooldown не затрагиваются!).
		for ch in created_cd_handles:
			remove_effect_by_handle(ch, "commit_rollback")
		# Откатываем потраченные ресурсы и все отложенные уведомления этого неуспешного Commit ДО _end_transaction()!
		attributes.rollback_batch_checkpoint(attr_cp)
		tags.rollback_batch_checkpoint(tag_cp)
		_deferred_notifications.resize(notif_mark)
		_deferred_commands.resize(cmd_mark)
		inst.spent_records.clear()
		inst.spent_costs.clear()
		inst.applied_cooldown_handles.clear()
		inst.commit_state = PFAbilityInstance.CommitState.FAILED
		_end_transaction()
		var r_cdf := PFActivationResult.fail(inst.ability_id, cd_fail_reason, cd_fail_msg)
		r_cdf.activation_id = inst.activation_id
		_record_failed_operation("commit", r_cdf.get_reason_name(), r_cdf.message, {"activation_id": inst.activation_id})
		return r_cdf

	for ch in created_cd_handles:
		inst.applied_cooldown_handles.append(ch)

	# Сбрасываем транзакцию: сигналы attribute_changed / resource_spent / cooldown_started срабатывают пока commit_state == COMMITTING!
	# -> Reentrant Commit видит COMMITTING и получает COMMIT_IN_PROGRESS (0 двойного списания!).
	# -> Cancel/Death/Revoke во время этих сигналов регистрирует has_pending_cancel (Model 1) и завершится сразу после фиксации!
	_end_transaction()

	if not is_instance_valid(self):
		return PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Owner destroyed during Commit")

	# Фиксируем атомарный Commit
	inst.commit_state = PFAbilityInstance.CommitState.COMMITTED
	inst.committed = true
	ability_committed.emit(inst)

	if not is_instance_valid(self):
		return PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Owner destroyed during ability_committed")

	# Model 1 (v5.0.1 §6): если во время COMMITTING поступила отмена/смерть/отзыв -> выполняем её немедленно с точной Refund Policy!
	if inst.has_pending_cancel:
		var p_state: PFAbilityInstance.State = inst.pending_cancel_state
		var p_reason: String = inst.pending_cancel_reason
		inst.has_pending_cancel = false
		_finish_ability_instance(inst, p_state, p_reason)
		var r_pc := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Committed then cancelled: " + p_reason)
		r_pc.activation_id = inst.activation_id
		return r_pc

	if inst.is_terminated():
		var r_tc := PFActivationResult.fail(inst.ability_id, PFActivationResult.FailureReason.ABILITY_CANCELLED, "Cancelled during ability_committed: " + inst.end_reason)
		r_tc.activation_id = inst.activation_id
		return r_tc

	return PFActivationResult.ok(inst.ability_id, inst.activation_id)


## Обратно-совместимая булева обёртка над `commit_ability_instance_ex()`.
func commit_ability_instance(inst: PFAbilityInstance) -> bool:
	return commit_ability_instance_ex(inst).success


## Безопасный частичный или полный возврат фактически потраченных ресурсов (для CUSTOM_REFUND и API, защита от двойного Refund! §7).
func refund_ability_costs(inst: PFAbilityInstance, ratio: float = 1.0, refund_cooldown: bool = false) -> Dictionary:
	if inst == null or inst.source_asc != self or inst.commit_state != PFAbilityInstance.CommitState.COMMITTED:
		return {}
	if inst.refunded:
		return {}
	inst.refunded = true
	var restored: Dictionary = {}
	if not inst.spent_records.is_empty():
		restored = attributes.restore_from_spent_records(inst.spent_records, "refund:" + inst.ability_id, ratio)
		inst.refunded_amounts = restored.duplicate(true)
	if refund_cooldown and not inst.applied_cooldown_handles.is_empty():
		var cd_snap: Array[int] = inst.applied_cooldown_handles.duplicate()
		inst.applied_cooldown_handles.clear()
		for cdh in cd_snap:
			remove_effect_by_handle(cdh, "cooldown_refunded")
	return restored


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

	# Model 1 (v5.0.1 §6): если отмена пришла во время COMMITTING -> откладываем до мгновенного выполнения после атомарной фиксации Commit!
	if inst.commit_state == PFAbilityInstance.CommitState.COMMITTING:
		if not inst.has_pending_cancel:
			inst.has_pending_cancel = true
			inst.pending_cancel_state = terminal_state
			inst.pending_cancel_reason = reason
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

	# Политика возврата ресурсов (Refund Policy) по фактическим spent_records с защитой от двойного Refund (§7)
	if was_cancelled and inst.commit_state == PFAbilityInstance.CommitState.COMMITTED and not inst.refunded and inst.definition != null:
		match inst.definition.refund_policy:
			PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL:
				refund_ability_costs(inst, 1.0, inst.definition.refund_cooldown_on_cancel)
			PFGameplayAbility.RefundPolicy.CUSTOM_REFUND:
				inst.definition._on_refund(inst, self, inst.spent_costs.duplicate(true))
				if not inst.refunded:
					inst.refunded = true
				if inst.definition.refund_cooldown_on_cancel and not inst.applied_cooldown_handles.is_empty():
					var cd_snap_c: Array[int] = inst.applied_cooldown_handles.duplicate()
					inst.applied_cooldown_handles.clear()
					for cdh in cd_snap_c:
						remove_effect_by_handle(cdh, "cooldown_refunded")
			PFGameplayAbility.RefundPolicy.NO_REFUND:
				if inst.definition.refund_cooldown_on_cancel and not inst.applied_cooldown_handles.is_empty():
					var cd_snap_n: Array[int] = inst.applied_cooldown_handles.duplicate()
					inst.applied_cooldown_handles.clear()
					for cdh in cd_snap_n:
						remove_effect_by_handle(cdh, "cooldown_refunded")

	# Однократная очистка всех задач, тегов, привязанных эффектов/аренд, Cues, override'ов и собственных анимаций
	inst.cleanup_all_owned_resources(was_cancelled, reason)
	inst.state = terminal_state

	# Записываем в ограниченный кольцевой буфер истории
	_completed_instance_history.append(inst.get_debug_dict())
	if _completed_instance_history.size() > max_completed_instance_history:
		_completed_instance_history.pop_front()

	# Хуки и сигналы (после фиксации терминального состояния — экземпляр больше не может регистрировать ресурсы!)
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
	if _event_chain_depth >= max_event_chain_depth() or not _enter_reactive_chain("event", event_tag):
		if _event_chain_depth >= max_event_chain_depth():
			event_budget_overflows += 1
			push_warning("PFAbilitySystemComponent(%s): reactive event chain budget (%d) exceeded on '%s'." % [get_stable_actor_key(), max_event_chain_depth(), event_tag])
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

	# Фиксируем неизменяемую запись истории ДО рассылки подписчикам (v5.0.1 §30)
	var canonical_dict: Dictionary = ev.to_dict()
	_event_history.append(canonical_dict)
	if _event_history.size() > max_event_history:
		_event_history.pop_front()

	_event_chain_depth += 1

	# 1. Нативная рассылка через стандартный сигнал Godot с замороженным read-only контрактом PFGameplayEvent (v5.1 §4.2):
	#    полностью сохраняет CONNECT_ONE_SHOT, CONNECT_DEFERRED, CONNECT_REFERENCE_COUNTED, disconnect() и connect() во время эмита,
	#    одновременно защищая payload/поля события от порчи другими подписчиками!
	ev.freeze()
	gameplay_event_received.emit(ev)
	if not is_instance_valid(self):
		_exit_reactive_chain_static()
		return ev

	# 2. Доставка активным способностям (_on_event) с изолированным снимком
	for aid in _active_instance_order.duplicate():
		if not is_instance_valid(self):
			_exit_reactive_chain_static()
			return ev
		if not _active_instances.has(aid):
			continue
		var inst: PFAbilityInstance = _active_instances[aid] as PFAbilityInstance
		if inst != null and inst.is_active() and inst.definition != null:
			inst.definition._on_event(inst, self, ev.duplicate_snapshot())
			if not is_instance_valid(self):
				_exit_reactive_chain_static()
				return ev

	if not is_instance_valid(self):
		_exit_reactive_chain_static()
		return ev

	# 3. Реактивный запуск способностей с ActivationPolicy.GAMEPLAY_EVENT
	for h in _specs_by_handle.keys().duplicate():
		if not is_instance_valid(self):
			_exit_reactive_chain_static()
			return ev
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
			trig_ctx.metadata["trigger_event"] = canonical_dict.duplicate(true)
			trig_ctx.magnitude = ev.magnitude
			try_activate_ability(sp.ability_handle, trig_ctx)
			if not is_instance_valid(self):
				_exit_reactive_chain_static()
				return ev

	if not is_instance_valid(self):
		_exit_reactive_chain_static()
		return ev

	_event_chain_depth -= 1
	_exit_reactive_chain_static()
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
## Bounded dirty-pass обработка реакций на изменение тегов (v5.0.1 §29):
## изменения тегов, возникшие внутри реакции, НЕ теряются, а циклы гасятся лимитом MAX_TAG_REACTION_PASSES.
func _on_tags_changed() -> void:
	if _processing_tag_reactions:
		_tags_reaction_dirty = true
		return
	_processing_tag_reactions = true
	var passes: int = 0
	while true:
		_tags_reaction_dirty = false
		passes += 1
		if passes > MAX_TAG_REACTION_PASSES:
			tag_reaction_overflows += 1
			var msg: String = "Tag reaction dirty-pass limit (%d) exceeded — cyclic tag/effect configuration." % MAX_TAG_REACTION_PASSES
			_record_invariant_violation(msg)
			push_warning("PFAbilitySystemComponent(%s): %s" % [get_stable_actor_key(), msg])
			break
		var ver_before: int = tags.get_version()
		for h in _active_effect_order.duplicate():
			if not is_instance_valid(self):
				_processing_tag_reactions = false
				return
			if not _active_effects.has(h):
				continue
			var ae: PFActiveGameplayEffect = _active_effects[h] as PFActiveGameplayEffect
			if ae == null or ae.is_removed or ae.lifecycle_state != PFActiveGameplayEffect.LifecycleState.ACTIVE or ae.spec == null or ae.spec.effect == null:
				continue
			var def: PFGameplayEffect = ae.spec.effect
			if not def.removal_tags.is_empty() and tags.has_any(def.removal_tags, false):
				remove_effect_by_handle(h, "removal_tag_present")
				continue
			_update_effect_pause_state(ae)
		if not _tags_reaction_dirty and tags.get_version() == ver_before:
			break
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
	var cd_list: Array[Dictionary] = get_active_cooldown_sources()
	var total_period_overflows: int = 0
	var total_dropped_periods: int = 0
	var total_time_debt: float = 0.0
	for ae in get_active_effects():
		total_period_overflows += ae.period_overflow_count
		total_dropped_periods += ae.dropped_periods
		total_time_debt += ae.remaining_time_debt
		if not _is_cooldown_effect(ae):
			eff_list.append(ae.get_debug_dict())
	return {
		"actor_name": owner_n.name if owner_n != null else name,
		"stable_actor_key": get_stable_actor_key(),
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
		"last_failed_operation": last_failed_operation.duplicate(true),
		"last_invariant_violation": last_invariant_violation,
		"transactions": {
			"tx_depth": _tx_depth,
			"tx_active_id": _tx_active_id,
			"tx_max_depth_seen": _tx_max_depth_seen,
			"pending_notifications": _deferred_notifications.size() + tags.get_pending_notification_count() + attributes.get_pending_notification_count(),
			"pending_commands": _deferred_commands.size(),
			"notification_overflows": deferred_notification_overflows + tags.deferred_event_overflows + attributes.batch_signal_overflows,
			"command_overflows": deferred_command_overflows,
		},
		"reactive_chain": {
			"current_chain_id": _global_chain_id,
			"current_chain_depth": _global_chain_depth,
			"last_chain_id": last_reactive_chain_id,
			"max_depth_seen": max_reactive_chain_depth_seen,
			"reactive_overflows": reactive_chain_overflows,
			"tag_reaction_overflows": tag_reaction_overflows,
			"post_cleanup_blocks": post_cleanup_registration_blocks,
		},
		"timing": {
			"total_period_overflows": total_period_overflows,
			"total_dropped_periods": total_dropped_periods,
			"total_time_debt": total_time_debt,
		},
		"memory": {
			"event_history_size": _event_history.size(),
			"completed_instances_size": _completed_instance_history.size(),
			"active_effects": _active_effects.size(),
			"active_abilities": _active_instances.size(),
			"tag_handles": tags.get_active_handle_count(),
			"modifier_handles": attributes.get_active_modifier_count(),
			"reentrancy_overflows": reentrancy_budget_overflows,
			"event_overflows": event_budget_overflows,
			"reactive_overflows": reactive_chain_overflows,
			"pending_notifications": _deferred_notifications.size(),
			"pending_commands": _deferred_commands.size(),
		},
	}


func _emit_runtime_debug_snapshot(force: bool = false) -> void:
	var now: int = Time.get_ticks_msec()
	if not force and _dbg_last_snap_msec > 0 and (now - _dbg_last_snap_msec) < DBG_SNAP_INTERVAL_MSEC:
		return
	_dbg_last_snap_msec = now
	var snap: Dictionary = get_debug_snapshot()
	var owner_n: Node = get_owner_actor()
	var target_n: Node = owner_n if (owner_n != null and is_instance_valid(owner_n)) else self
	var inst_id: int = target_n.get_instance_id()
	var npath: String = String(target_n.get_path()) if target_n.is_inside_tree() else String(target_n.name)
	var actor_nm: String = String(snap.get("actor_name", target_n.name))
	var actor_key: String = "%d:%s" % [inst_id, npath]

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

	var tag_details: Array[Dictionary] = []
	var tag_names: Array[String] = []
	var tag_snap: Dictionary = snap.get("tags", {}) as Dictionary
	for td_v in (tag_snap.get("tags", []) as Array):
		if td_v is Dictionary:
			var td: Dictionary = td_v as Dictionary
			var t_nm: String = String(td.get("tag", ""))
			tag_names.append(t_nm)
			tag_details.append({
				"tag": t_nm,
				"count": int(td.get("count", 0)),
				"sources": Array(td.get("sources", PackedStringArray())),
			})

	var payload: Dictionary = {
		"actor": actor_nm,
		"actor_instance_id": inst_id,
		"actor_node_path": npath,
		"stable_actor_key": String(snap.get("stable_actor_key", actor_nm)),
		"actor_key": actor_key,
		"tick": int(snap.get("simulation_tick", 0)),
		"game_time": snappedf(float(snap.get("game_time", 0.0)), 0.001),
		"attributes": attr_map,
		"tags": tag_names,
		"tag_sources": tag_details,
		"active_abilities": snap.get("active_abilities", []),
		"active_effects": snap.get("active_effects", []),
		"cooldowns": snap.get("cooldowns", []),
		"last_activation_failure": snap.get("last_activation_failure", {}),
	}
	EngineDebugger.send_message("pixel_forge:gameplay_snap", [payload])
