@tool
class_name PFCombatComponent
extends Node
## Центральный боевой компонент актора поверх Gameplay Foundation & Ability System (Pixel Forge v5.1, §§7, 101-102).
##
## Философия (§2):
## - GAS (PFAbilitySystemComponent) управляет здоровьем, стаминой, маной, тегами, кулдаунами, эффектами и жизненным циклом способностей;
## - PFCombatComponent управляет Attack Instances, Attack Windows, Hitboxes/Swept Hitboxes, Hurtboxes,
##   Hit Registry, Defense (Block/Parry/Dodge/Guard Break), Hit Reactions (Poise/Stagger/Knockback),
##   Input Buffer, Combo Controller и боевой диагностикой — БЕЗ дублирования GAS!

signal attack_started(attack_instance: PFAttackInstance)
signal attack_phase_changed(attack_instance: PFAttackInstance, old_phase: int, new_phase: int)
signal attack_window_opened(attack_instance: PFAttackInstance, window: PFAttackWindow)
signal attack_window_closed(attack_instance: PFAttackInstance, window: PFAttackWindow)
signal attack_ended(attack_instance: PFAttackInstance, reason: String)
signal hit_resolved(result: PFHitResult)
signal defense_triggered(result: PFHitResult)
signal hit_reaction_applied(profile: PFHitReactionProfile, result: PFHitResult)
signal combo_changed(node_id: String, step_index: int)

enum CombatSimulationMode {
	PHYSICS_PROCESS = 0,  ## Автоматическое обновление в _physics_process (без двойного шага в _process! §67)
	MANUAL = 1,           ## Полный ручной контроль через step_combat_tick(dt)
}

const MAX_HIT_HISTORY := 64
const MAX_ATTACK_HISTORY := 64
const MAX_SWEEP_TRACES := 32

@export_group("Bindings & Simulation")
@export var owner_actor_path: NodePath = NodePath("..")
@export var ability_system_path: NodePath = NodePath("")
@export var simulation_mode: CombatSimulationMode = CombatSimulationMode.PHYSICS_PROCESS
@export var enable_frame_inspector: bool = false
@export var force_discrete_hitboxes: bool = false ## Для сравнения дискретной и swept-проверки в Combat Quality Lab!

@export_group("Profiles & Configuration")
@export var defense_profile: PFDefenseProfile = null
@export var combo_definition: PFComboDefinition = null
@export var hit_reaction_profiles: Array[PFHitReactionProfile] = []
@export var initial_attacks: Array[PFAttackDefinition] = []

# Подсистемы экземпляра
var combat_time: PFCombatTime = PFCombatTime.new()
var defense_controller: PFDefenseController = PFDefenseController.new()
var reaction_controller: PFHitReactionController = PFHitReactionController.new()
var input_buffer: PFCombatInputBuffer = PFCombatInputBuffer.new()
var combo_controller: PFComboController = PFComboController.new()
var animation_adapter: PFCombatAnimationAdapter = null
var movement_adapter: PFCombatMovementAdapter = PFCombatMovementAdapter.new()
var frame_inspector: PFCombatFrameInspector = PFCombatFrameInspector.new()
var presentation_profiles: Dictionary = {} # profile_id -> PFCombatPresentationProfile

# Ссылки на владельца и GAS
var _owner_actor: Node2D = null
var _asc: PFAbilitySystemComponent = null
var _initialized: bool = false

# Реестры
var _registered_attacks: Dictionary = {}       # attack_id -> PFAttackDefinition
var _registered_hitboxes: Dictionary = {}      # hitbox_id -> PFHitboxDefinition
var _registered_hurtboxes: Array[PFHurtbox2D] = []
var _active_attacks: Dictionary = {}           # attack_instance_id -> PFAttackInstance
var _active_attack_order: Array[int] = []
var _active_projectiles: Array[PFProjectile2D] = []
var _next_attack_instance_id: int = 1
var _facing_dir: Vector2 = Vector2.RIGHT

# Диагностика и история (жёстко ограничены!)
var _hit_history: Array[Dictionary] = []
var _attack_history: Array[Dictionary] = []
var _last_hit_result: PFHitResult = null
var _last_sweep_traces: Array[Dictionary] = []
var _last_rejected_candidates: Array[Dictionary] = []
var _last_accepted_candidates: Array[Dictionary] = []
var _last_tick_cpu_usec: int = 0
var _last_tick_physics_queries: int = 0
var _last_tick_sweep_samples: int = 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group("pf_combat_component")
	initialize_combat()


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	shutdown_combat()


func initialize_combat() -> void:
	if _initialized:
		return
	_initialized = true
	_resolve_bindings()

	presentation_profiles = PFCombatPresentationProfile.make_standard_profiles()
	if _asc != null and _asc.cue_manager != null:
		for pid in presentation_profiles.keys():
			var prof: PFCombatPresentationProfile = presentation_profiles[pid] as PFCombatPresentationProfile
			if prof != null:
				_asc.cue_manager.register_cue(prof.to_gameplay_cue())

	defense_controller.profile = defense_profile if defense_profile != null else PFDefenseProfile.new()
	defense_controller.asc = _asc
	defense_controller.owner_actor = _owner_actor

	reaction_controller.asc = _asc
	reaction_controller.anim_adapter = animation_adapter
	reaction_controller.movement_adapter = movement_adapter
	reaction_controller.owner_actor = _owner_actor
	if not hit_reaction_profiles.is_empty():
		reaction_controller.profiles = hit_reaction_profiles.duplicate()
	else:
		reaction_controller.install_default_profiles()

	combo_controller.definition = combo_definition

	movement_adapter.owner_actor = _owner_actor
	movement_adapter.asc = _asc

	# Авторегистрация PFHurtbox2D среди дочерних узлов владельца
	if _owner_actor != null:
		_discover_hurtboxes_recursive(_owner_actor)

	# Подключаем события GAS (смерть актора и анимационные события!)
	if _asc != null:
		if not _asc.actor_died.is_connected(_on_actor_died):
			_asc.actor_died.connect(_on_actor_died)
		_bind_animation_event_signal()

	for atk in initial_attacks:
		if atk != null:
			register_attack(atk)


func shutdown_combat() -> void:
	for aid in _active_attack_order.duplicate():
		_end_attack_instance(aid, PFAttackInstance.Phase.CANCELLED, "owner_exited_tree")
	defense_controller.clear_all_defenses()
	reaction_controller.clear_active_reaction("owner_exited_tree")
	movement_adapter.clear_all()
	input_buffer.clear()
	_active_projectiles.clear()


func _resolve_bindings() -> void:
	if not owner_actor_path.is_empty():
		_owner_actor = get_node_or_null(owner_actor_path) as Node2D
	if _owner_actor == null:
		_owner_actor = get_parent() as Node2D
	if not ability_system_path.is_empty():
		_asc = get_node_or_null(ability_system_path) as PFAbilitySystemComponent
	if _asc == null and _owner_actor != null:
		_asc = PFTargetingQuery2D.resolve_asc_for_node(_owner_actor) as PFAbilitySystemComponent
	if animation_adapter == null:
		animation_adapter = PFCombatAnimationAdapter.auto_discover(_owner_actor)


func _bind_animation_event_signal() -> void:
	if _asc == null:
		return
	var ad := _asc.get_animation_adapter()
	if ad != null and not ad.animation_event_received.is_connected(_on_animation_event_info):
		ad.animation_event_received.connect(_on_animation_event_info)
	if ad != null and not ad.playback_completed.is_connected(_on_animation_playback_ended):
		ad.playback_completed.connect(_on_animation_playback_ended)


func _discover_hurtboxes_recursive(n: Node) -> void:
	for ch in n.get_children():
		if ch is PFHurtbox2D:
			register_hurtbox(ch as PFHurtbox2D)
		elif ch != self and not (ch is PFCombatComponent):
			_discover_hurtboxes_recursive(ch)


# ============================================================================== ДОСТУП И КОНФИГУРАЦИЯ
func get_owner_actor() -> Node2D:
	if _owner_actor == null or not is_instance_valid(_owner_actor):
		_resolve_bindings()
	return _owner_actor


func get_ability_system() -> PFAbilitySystemComponent:
	if _asc == null or not is_instance_valid(_asc):
		_resolve_bindings()
	return _asc


func set_ability_system(p_asc: PFAbilitySystemComponent) -> void:
	_asc = p_asc
	defense_controller.asc = _asc
	reaction_controller.asc = _asc
	movement_adapter.asc = _asc
	if _asc != null:
		if not _asc.actor_died.is_connected(_on_actor_died):
			_asc.actor_died.connect(_on_actor_died)
		_bind_animation_event_signal()


func set_facing_direction(dir: Vector2) -> void:
	if dir.length() > 0.001:
		_facing_dir = dir.normalized()


func get_facing_direction() -> Vector2:
	if animation_adapter != null and animation_adapter.get_backend_kind() != "none":
		var fs: float = animation_adapter.get_facing_sign()
		if absf(_facing_dir.y) < 0.05:
			return Vector2(fs, 0.0)
	return _facing_dir


func get_facing_sign() -> float:
	var d: Vector2 = get_facing_direction()
	return -1.0 if d.x < 0.0 else 1.0


func register_hitbox(hb: PFHitboxDefinition) -> void:
	if hb != null and hb.hitbox_id != "":
		_registered_hitboxes[hb.hitbox_id] = hb


func register_hurtbox(hb: PFHurtbox2D) -> void:
	if hb != null and not _registered_hurtboxes.has(hb):
		_registered_hurtboxes.append(hb)


func unregister_hurtbox(hb: PFHurtbox2D) -> void:
	_registered_hurtboxes.erase(hb)


func get_registered_hurtboxes() -> Array[PFHurtbox2D]:
	var valid: Array[PFHurtbox2D] = []
	for h in _registered_hurtboxes:
		if h != null and is_instance_valid(h):
			valid.append(h)
	_registered_hurtboxes = valid
	return valid


func register_spawned_projectile(proj: PFProjectile2D) -> void:
	if proj != null and not _active_projectiles.has(proj):
		_active_projectiles.append(proj)


func register_attack(
	attack_def: PFAttackDefinition,
	costs: Dictionary = {"stamina": 12.0},
	cooldown_sec: float = 0.0,
	commit_policy: PFGameplayAbility.CommitPolicy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION,
	refund_policy: PFGameplayAbility.RefundPolicy = PFGameplayAbility.RefundPolicy.NO_REFUND
) -> int:
	if attack_def == null:
		return 0
	_registered_attacks[attack_def.attack_id] = attack_def
	for hb in attack_def.hitboxes:
		register_hitbox(hb)
	var asc := get_ability_system()
	if asc == null:
		return 0
	var ab: PFCombatAbility = PFCombatAbility.make_for_attack(attack_def, costs, cooldown_sec, commit_policy, refund_policy)
	return asc.grant_ability(ab, 1, "combat_register")


func get_attack_definition(attack_id: String) -> PFAttackDefinition:
	return _registered_attacks.get(attack_id, null) as PFAttackDefinition


func set_combo_definition(cdef: PFComboDefinition) -> void:
	combo_definition = cdef
	combo_controller.definition = cdef


func set_defense_profile(dprof: PFDefenseProfile) -> void:
	defense_profile = dprof
	defense_controller.profile = dprof if dprof != null else PFDefenseProfile.new()


# ============================================================================== ПУБЛИЧНЫЙ БОЕВОЙ API (§§101-102)
func can_start_attack(attack_id: String, context: PFGameplayContext = null) -> PFActivationResult:
	var asc := get_ability_system()
	if asc == null:
		return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.MISSING_ABILITY, "Missing PFAbilitySystemComponent")
	if not _active_attack_order.is_empty():
		var cur_atk: PFAttackInstance = _active_attacks.get(_active_attack_order[_active_attack_order.size() - 1], null) as PFAttackInstance
		var next_def: PFAttackDefinition = get_attack_definition(attack_id)
		var next_tags: PackedStringArray = next_def.attack_tags if next_def != null else PackedStringArray(["ability.attack"])
		if cur_atk != null and cur_atk.is_running():
			var can_c: Dictionary = combo_controller.can_cancel_attack_into(cur_atk, next_tags, asc)
			if not bool(can_c["allowed"]):
				return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.BLOCKED_BY_ABILITY, "Active attack blocks start: " + String(can_c["reason"]))
	return asc.can_activate_ability(attack_id, context)


func try_start_attack(attack_id: String, context: PFGameplayContext = null, combo_node_id: String = "", is_cycle: bool = false, force_cancel_current: bool = false) -> PFActivationResult:
	var asc := get_ability_system()
	if asc == null:
		return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.MISSING_ABILITY, "Missing PFAbilitySystemComponent")

	if not _active_attack_order.is_empty():
		var cur_id: int = _active_attack_order[_active_attack_order.size() - 1]
		var cur_atk: PFAttackInstance = _active_attacks.get(cur_id, null) as PFAttackInstance
		var next_def: PFAttackDefinition = get_attack_definition(attack_id)
		var is_parallel: bool = next_def != null and next_def.allow_parallel_attacks
		if cur_atk != null and cur_atk.is_running() and not is_parallel:
			var next_tags: PackedStringArray = next_def.attack_tags if next_def != null else PackedStringArray(["ability.attack"])
			var allowed: bool = force_cancel_current
			if not allowed:
				var can_c: Dictionary = combo_controller.can_cancel_attack_into(cur_atk, next_tags, asc)
				allowed = bool(can_c["allowed"])
			if not allowed:
				return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.BLOCKED_BY_ABILITY, "Active attack cannot be cancelled yet")
			# Отменяем старую атаку СТРОГО через GAS Cancellation API (§52)!
			cancel_attack(cur_id, "cancelled_by_next_attack:" + attack_id)

	var ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
	ctx.hit_direction = get_facing_direction()
	if combo_node_id != "":
		ctx.metadata["combo_node_id"] = combo_node_id
		ctx.metadata["combo_is_cycle"] = is_cycle

	var res: PFActivationResult = asc.try_activate_ability(attack_id, ctx)
	if res.success:
		var nid: String = combo_node_id if combo_node_id != "" else attack_id
		combo_controller.notify_attack_started(nid, is_cycle)
		combo_changed.emit(combo_controller.current_node_id, combo_controller.current_step_index)
	return res


func cancel_attack(attack_instance_id: int = 0, reason: String = "cancelled") -> bool:
	var asc := get_ability_system()
	if attack_instance_id <= 0:
		var cancelled_any: bool = false
		for aid in _active_attack_order.duplicate():
			if cancel_attack(aid, reason):
				cancelled_any = true
		return cancelled_any
	var atk: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if atk == null:
		return false
	if asc != null and atk.ability_activation_id > 0:
		asc.cancel_ability_instance(atk.ability_activation_id, reason)
	# Гарантируем закрытие даже если способность уже завершилась
	if _active_attacks.has(attack_instance_id):
		_end_attack_instance(attack_instance_id, PFAttackInstance.Phase.CANCELLED, reason)
	return true


func interrupt_attack(attack_instance_id: int = 0, reason: String = "interrupted") -> bool:
	var asc := get_ability_system()
	if attack_instance_id <= 0:
		var ok_any: bool = false
		for aid in _active_attack_order.duplicate():
			if interrupt_attack(aid, reason):
				ok_any = true
		return ok_any
	var atk: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if atk == null:
		return false
	if asc != null and atk.ability_activation_id > 0:
		var ab_inst := asc.get_active_ability_instance(atk.ability_activation_id)
		if ab_inst != null:
			asc._finish_ability_instance(ab_inst, PFAbilityInstance.State.INTERRUPTED, reason)
	if _active_attacks.has(attack_instance_id):
		_end_attack_instance(attack_instance_id, PFAttackInstance.Phase.INTERRUPTED, reason)
	return true


func release_charged_attack(attack_instance_id: int = 0) -> bool:
	var target_inst: PFAttackInstance = null
	if attack_instance_id > 0:
		target_inst = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	elif not _active_attack_order.is_empty():
		target_inst = _active_attacks.get(_active_attack_order[_active_attack_order.size() - 1], null) as PFAttackInstance
	if target_inst == null or target_inst.current_phase != PFAttackInstance.Phase.CHARGING:
		return false
	var asc := get_ability_system()
	if target_inst.ability_instance != null and asc != null and not target_inst.committed:
		var c_ab: PFCombatAbility = target_inst.ability_instance.definition as PFCombatAbility
		if c_ab != null and c_ab.commit_on_attack_release:
			var cr: PFActivationResult = asc.commit_ability_instance_ex(target_inst.ability_instance)
			if not cr.success:
				cancel_attack(target_inst.attack_instance_id, "charge_commit_failed:" + cr.get_reason_name())
				return false
			target_inst.committed = true
	var old_p: PFAttackInstance.Phase = target_inst.current_phase
	if target_inst.release_charge():
		attack_phase_changed.emit(target_inst, int(old_p), int(target_inst.current_phase))
		# Запускаем боевой клип удара при отпускании заряда
		if target_inst.definition != null and target_inst.definition.animation_clip != "" and asc != null:
			var ad := asc.get_animation_adapter()
			if ad != null and ad.get_adapter_kind() != "none":
				var pid: int = ad.play_oneshot(target_inst.definition.animation_clip, target_inst.definition.animation_layer, target_inst.definition.animation_fade_sec, target_inst.definition.animation_speed, "suppress_pending")
				if pid > 0:
					target_inst.animation_playback_instance_id = pid
					if target_inst.ability_instance != null:
						target_inst.ability_instance.register_owned_animation(pid, target_inst.definition.animation_layer, "suppress_pending")
		return true
	return false


func get_active_attacks() -> Array[PFAttackInstance]:
	var out: Array[PFAttackInstance] = []
	for aid in _active_attack_order:
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst != null and inst.is_running():
			out.append(inst)
	return out


func get_primary_active_attack() -> PFAttackInstance:
	if _active_attack_order.is_empty():
		return null
	return _active_attacks.get(_active_attack_order[_active_attack_order.size() - 1], null) as PFAttackInstance


func get_attack_instance_state(attack_instance_id: int) -> Dictionary:
	var inst: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if inst != null:
		return inst.get_debug_dict()
	for h in _attack_history:
		if int(h.get("attack_instance_id", 0)) == attack_instance_id:
			return h.duplicate(true)
	return {}


## Логическая отправка боевой команды через Input Buffer (работает для игрока, AI и тестов! §50, §101).
func submit_action(
	action_id: String,
	direction: Vector2 = Vector2.ZERO,
	priority: int = -1,
	lifetime_sec: float = -1.0,
	extra_context: Dictionary = {}
) -> int:
	var dir: Vector2 = direction if direction.length() > 0.001 else get_facing_direction()
	var eff_prio: int = priority
	if eff_prio < 0:
		if action_id.begins_with("defense.dodge"): eff_prio = 50
		elif action_id.begins_with("defense.parry"): eff_prio = 48
		elif action_id.begins_with("defense.block"): eff_prio = 42
		elif action_id.begins_with("attack.heavy"): eff_prio = 32
		else: eff_prio = 30
	var cmd_id: int = input_buffer.submit_action(action_id, combat_time.get_gameplay_time(), dir, eff_prio, lifetime_sec, extra_context)
	_process_buffered_inputs()
	return cmd_id


func release_action(action_id: String) -> void:
	input_buffer.release_action(action_id, combat_time.get_gameplay_time())
	if action_id == "defense.block":
		defense_controller.stop_block()
	elif action_id.begins_with("attack."):
		release_charged_attack()


func clear_input_buffer() -> void:
	input_buffer.clear()


func reset_combo(reason: String = "explicit") -> void:
	combo_controller.reset(reason)
	combo_changed.emit("", 0)


func resolve_hit(req: PFHitRequest) -> PFHitResult:
	return PFHitResolver.resolve_hit(req)


func get_last_hit_result() -> PFHitResult:
	return _last_hit_result


func get_hit_history() -> Array[Dictionary]:
	return _hit_history


func get_attack_history() -> Array[Dictionary]:
	return _attack_history


func get_active_projectiles() -> Array[PFProjectile2D]:
	var alive: Array[PFProjectile2D] = []
	for p in _active_projectiles:
		if p != null and is_instance_valid(p) and not p.is_despawned:
			alive.append(p)
	_active_projectiles = alive
	return _active_projectiles.duplicate(true)


func get_last_sweep_traces() -> Array[Dictionary]:
	return _last_sweep_traces.duplicate(true)


func get_last_rejected_candidates() -> Array[Dictionary]:
	return _last_rejected_candidates.duplicate(true)


func get_last_accepted_candidates() -> Array[Dictionary]:
	return _last_accepted_candidates.duplicate(true)


# ============================================================================== УПРАВЛЕНИЕ ОКНАМИ АТАКИ (§13, §102)
func open_attack_window(attack_instance_id: int, window_id: String, event_driven: bool = false) -> bool:
	var inst: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if inst == null or not inst.is_running() or inst.definition == null:
		return false
	if inst.active_window_ids.has(window_id):
		return true
	var win: PFAttackWindow = null
	for w in inst.definition.get_effective_windows():
		if w != null and w.window_id == window_id:
			win = w
			break
	if win == null:
		return false
	inst.active_window_ids[window_id] = {
		"window": win,
		"opened_at": inst.elapsed_time,
		"event_driven": event_driven,
	}
	# Активируем связанные хитбоксы
	if win.is_hitbox_window():
		var linked: PackedStringArray = win.associated_hitbox_ids
		if linked.is_empty():
			for hb in inst.definition.hitboxes:
				if hb != null and (hb.activation_window_id == "" or hb.activation_window_id == window_id):
					inst.active_hitbox_ids[hb.hitbox_id] = window_id
		else:
			for hbid in linked:
				inst.active_hitbox_ids[String(hbid)] = window_id
	# Выдаём теги окна (например state.invulnerable, state.super_armor, state.parrying)
	var asc := get_ability_system()
	if asc != null and not win.granted_tags.is_empty():
		var handles: Array[int] = []
		for gt in win.granted_tags:
			var th: int = asc.tags.add_tag_owned(String(gt), "win:" + window_id, "attack_window", "atk_win:%d:%s" % [attack_instance_id, window_id])
			if th > 0:
				handles.append(th)
		inst.window_tag_handles[window_id] = handles
	# Команда движения окна (если задана)
	if win.window_type == PFAttackWindow.WindowType.MOVEMENT and win.movement_velocity.length() > 0.01:
		var mv: Vector2 = win.movement_velocity
		mv.x *= get_facing_sign()
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.ATTACK_MOVEMENT, inst.attack_instance_id, mv, maxf(0.01, win.end_time_sec - win.start_time_sec), 20)
	attack_window_opened.emit(inst, win)
	return true


func close_attack_window(attack_instance_id: int, window_id: String) -> bool:
	var inst: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if inst == null or not inst.active_window_ids.has(window_id):
		return false
	var rec: Dictionary = inst.active_window_ids[window_id] as Dictionary
	var win: PFAttackWindow = rec.get("window", null) as PFAttackWindow
	inst.active_window_ids.erase(window_id)
	# Закрываем только хитбоксы, открытые этим окном
	for hbid in inst.active_hitbox_ids.keys().duplicate():
		if String(inst.active_hitbox_ids[hbid]) == window_id:
			inst.active_hitbox_ids.erase(hbid)
	var asc := get_ability_system()
	if inst.window_tag_handles.has(window_id):
		var hs: Array = inst.window_tag_handles[window_id] as Array
		if asc != null and not hs.is_empty():
			asc.tags.remove_tag_handles(hs)
		inst.window_tag_handles.erase(window_id)
	if win != null:
		attack_window_closed.emit(inst, win)
	return true


# ============================================================================== ВНУТРЕННИЙ ЖИЗНЕННЫЙ ЦИКЛ АТАКИ
func _begin_attack_from_ability(
	attack_def: PFAttackDefinition,
	ability_inst: PFAbilityInstance,
	gctx: PFGameplayContext,
	anim_playback_id: int
) -> PFAttackInstance:
	var asc := get_ability_system()
	var owner_n := get_owner_actor()
	var atk_id: int = _next_attack_instance_id
	_next_attack_instance_id += 1

	var inst := PFAttackInstance.new()
	inst.attack_instance_id = atk_id
	inst.ability_activation_id = ability_inst.activation_id if ability_inst != null else 0
	inst.animation_playback_instance_id = anim_playback_id
	inst.definition = attack_def
	inst.ability_instance = ability_inst
	inst.committed = ability_inst.committed if ability_inst != null else false
	inst.start_time = combat_time.get_gameplay_time()
	inst.created_on_tick = combat_time.get_combat_tick()
	inst.hit_registry = PFHitRegistry.new()
	inst.hit_registry.configure_from_attack(attack_def)
	inst.combat_context = PFCombatContext.make(owner_n, asc, self, attack_def, atk_id, inst.ability_activation_id)
	inst.combat_context.weapon_id = attack_def.weapon_id
	inst.combat_context.damage_profile = attack_def.damage_profile
	inst.combat_context.attack_direction = get_facing_direction()
	if gctx != null:
		inst.combo_node_id = String(gctx.metadata.get("combo_node_id", attack_def.attack_id))
		inst.combat_context.gameplay_context = gctx

	if attack_def.is_chargeable:
		inst.current_phase = PFAttackInstance.Phase.CHARGING
		inst.is_charge_released = false
	else:
		inst.current_phase = PFAttackInstance.Phase.STARTUP if attack_def.startup_duration > 0.00001 else PFAttackInstance.Phase.ACTIVE
		inst.is_charge_released = true

	_active_attacks[atk_id] = inst
	_active_attack_order.append(atk_id)

	# Блокировки движения/направления и pose overrides с владением `atk_id`
	if attack_def.lock_movement_during_attack:
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.MOVEMENT_LOCK, atk_id, Vector2.ZERO, attack_def.get_total_duration(), 20)
	if attack_def.attack_movement_velocity.length() > 0.01:
		var mv := attack_def.attack_movement_velocity
		mv.x *= get_facing_sign()
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.ATTACK_MOVEMENT, atk_id, mv, attack_def.startup_duration + attack_def.active_duration, 20)
	if attack_def.ik_weight_override >= 0.0 and animation_adapter != null:
		animation_adapter.push_pose_override(atk_id, {"ik_master_weight": attack_def.ik_weight_override})

	# Событие начала атаки и опциональный Swing Cue
	if asc != null:
		asc.send_gameplay_event("event.combat.attack.started", 1.0, inst.get_debug_dict(), inst.combat_context.sync_to_gameplay_context())
		if attack_def.swing_cue_tag != "":
			asc.execute_gameplay_cue(attack_def.swing_cue_tag, inst.combat_context.gameplay_context)

	# Захватываем начальную геометрию хитбоксов (для Swept Hitbox с первого кадра Active!)
	_snapshot_hitbox_geometries(inst)

	attack_started.emit(inst)
	return inst


func _end_attack_instance(attack_instance_id: int, terminal_phase: PFAttackInstance.Phase, reason: String) -> void:
	if not _active_attacks.has(attack_instance_id):
		return
	var inst: PFAttackInstance = _active_attacks[attack_instance_id] as PFAttackInstance
	if inst == null or inst._cleaned_up:
		_active_attacks.erase(attack_instance_id)
		_active_attack_order.erase(attack_instance_id)
		return
	inst._cleaned_up = true

	# 1. Закрываем ВСЕ открытые окна, хитбоксы и теги окон ДО отправки событий!
	for wid in inst.active_window_ids.keys().duplicate():
		close_attack_window(attack_instance_id, String(wid))
	inst.active_hitbox_ids.clear()

	# 2. Освобождаем команды движения и pose overrides строго по owner_id = attack_instance_id!
	movement_adapter.cancel_for_owner(attack_instance_id)
	if animation_adapter != null:
		animation_adapter.pop_pose_override(attack_instance_id)

	var old_p: PFAttackInstance.Phase = inst.current_phase
	inst.previous_phase = old_p
	inst.current_phase = terminal_phase
	inst.cancellation_reason = reason

	_active_attacks.erase(attack_instance_id)
	_active_attack_order.erase(attack_instance_id)

	# Сохраняем в ограниченную историю атак
	var snap: Dictionary = inst.get_debug_dict()
	_attack_history.append(snap)
	while _attack_history.size() > MAX_ATTACK_HISTORY:
		_attack_history.pop_front()

	var was_interrupted: bool = (terminal_phase == PFAttackInstance.Phase.INTERRUPTED)
	combo_controller.notify_attack_ended(combat_time.get_gameplay_time(), was_interrupted)

	var asc := get_ability_system()
	if asc != null and is_instance_valid(asc):
		var ev_tag: String = "event.combat.attack.completed" if terminal_phase == PFAttackInstance.Phase.COMPLETED else "event.combat.attack.cancelled"
		asc.send_gameplay_event(ev_tag, float(inst.hit_count), snap, inst.combat_context.gameplay_context if inst.combat_context != null else null)
		# Если атака завершилась сама (COMPLETED), завершаем и связанный PFAbilityInstance!
		if inst.ability_instance != null and inst.ability_instance.is_active():
			var ab_state := PFAbilityInstance.State.ENDED if terminal_phase == PFAttackInstance.Phase.COMPLETED else (
				PFAbilityInstance.State.INTERRUPTED if was_interrupted else PFAbilityInstance.State.CANCELLED
			)
			asc._finish_ability_instance(inst.ability_instance, ab_state, reason)

	attack_phase_changed.emit(inst, int(old_p), int(terminal_phase))
	attack_ended.emit(inst, reason)


# ============================================================================== ГЛАВНЫЙ БОЕВОЙ ТИК (§67, §55)
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or simulation_mode != CombatSimulationMode.PHYSICS_PROCESS:
		return
	step_combat_tick(delta)


func step_combat_tick(raw_dt: float) -> void:
	if raw_dt <= 0.0 or is_nan(raw_dt) or is_inf(raw_dt):
		return
	var t0_us: int = Time.get_ticks_usec()
	_last_tick_physics_queries = 0
	_last_tick_sweep_samples = 0
	_last_sweep_traces.clear()
	_last_rejected_candidates.clear()
	_last_accepted_candidates.clear()

	# 1. Вычисляем шаги доменов времени (Hit Stop + Pause + TimeScale)
	var td: Dictionary = combat_time.step(raw_dt)
	var gp_dt: float = float(td["gameplay_dt"])
	if gp_dt <= 0.0:
		_last_tick_cpu_usec = Time.get_ticks_usec() - t0_us
		return

	# 2. Обновляем защиту, реакции, движение, комбо-таймер и буфер ввода
	defense_controller.step(gp_dt)
	reaction_controller.step(gp_dt)
	movement_adapter.step(float(td["physics_dt"]))
	combo_controller.step(combat_time.get_gameplay_time(), not _active_attack_order.is_empty())
	_process_buffered_inputs()

	# 3. Продвигаем все активные Attack Instances, окна и Swept Hitboxes!
	var owner_n := get_owner_actor()
	var space: PhysicsDirectSpaceState2D = owner_n.get_world_2d().direct_space_state if (owner_n != null and is_instance_valid(owner_n) and owner_n.is_inside_tree()) else null
	var has_anim: bool = animation_adapter != null and animation_adapter.has_animation_backend()
	var pending_requests: Array[Dictionary] = []

	for aid in _active_attack_order.duplicate():
		if not _active_attacks.has(aid):
			continue
		var inst: PFAttackInstance = _active_attacks[aid] as PFAttackInstance
		if inst == null or not inst.is_running() or inst.definition == null:
			continue
		if inst.ability_instance != null:
			inst.committed = inst.ability_instance.committed

		var def: PFAttackDefinition = inst.definition
		var eff_dt: float = gp_dt * def.get_effective_time_scale()

		# Фаза CHARGING (ожидание отпускания или авто-выпуск на max_charge_sec)
		if inst.current_phase == PFAttackInstance.Phase.CHARGING:
			inst.charge_elapsed += eff_dt
			if def.max_charge_sec > 0.001 and inst.charge_elapsed >= def.max_charge_sec:
				release_charged_attack(aid)
			else:
				_snapshot_hitbox_geometries(inst)
				continue

		inst.previous_elapsed_time = inst.elapsed_time
		inst.elapsed_time += eff_dt

		# Обновляем фазу атаки (STARTUP -> ACTIVE -> RECOVERY -> COMPLETED)
		var old_phase: PFAttackInstance.Phase = inst.current_phase
		var t_active_start: float = def.startup_duration
		var t_active_end: float = t_active_start + def.active_duration
		var t_total: float = def.get_total_duration()
		var new_phase: PFAttackInstance.Phase = old_phase
		if inst.elapsed_time >= t_total - 0.00001:
			new_phase = PFAttackInstance.Phase.COMPLETED
		elif inst.elapsed_time >= t_active_end - 0.00001:
			new_phase = PFAttackInstance.Phase.RECOVERY
		elif inst.elapsed_time >= t_active_start - 0.00001:
			new_phase = PFAttackInstance.Phase.ACTIVE
		else:
			new_phase = PFAttackInstance.Phase.STARTUP

		if new_phase != old_phase and new_phase != PFAttackInstance.Phase.COMPLETED:
			inst.previous_phase = old_phase
			inst.current_phase = new_phase
			attack_phase_changed.emit(inst, int(old_phase), int(new_phase))

		# Если способность использует EXPLICIT_TASK commit policy, коммитим при входе в ACTIVE (или при пересечении Hitbox-окна)!
		var asc_for_commit := get_ability_system()
		if asc_for_commit != null and (new_phase == PFAttackInstance.Phase.ACTIVE or new_phase == PFAttackInstance.Phase.RECOVERY or new_phase == PFAttackInstance.Phase.COMPLETED) \
		and inst.ability_instance != null and not inst.ability_instance.committed \
		and inst.ability_instance.definition != null and inst.ability_instance.definition.commit_policy == PFGameplayAbility.CommitPolicy.EXPLICIT_TASK:
			var cr_act: PFActivationResult = asc_for_commit.commit_ability_instance_ex(inst.ability_instance)
			if not cr_act.success:
				cancel_attack(aid, "active_commit_failed:" + cr_act.get_reason_name())
				continue

		# 3a. Обрабатываем ВСЕ окна (включая короткие окна, полностью пересечённые внутри одного тика! §13)
		var crossed_hitbox_windows: Array[Dictionary] = []
		for w in def.get_effective_windows():
			if w == null:
				continue
			if w.is_time_authoritative(has_anim):
				var sub: Dictionary = w.compute_active_subinterval(inst.previous_elapsed_time, inst.elapsed_time)
				if bool(sub["crossed"]):
					if not inst.is_window_open(w.window_id):
						open_attack_window(aid, w.window_id, false)
					if w.is_hitbox_window():
						crossed_hitbox_windows.append({"window": w, "t0": float(sub["t0"]), "t1": float(sub["t1"])})
					if not bool(sub["still_open"]):
						# Окно закрывается в этом тике — но мы УЖЕ добавили его в crossed_hitbox_windows!
						close_attack_window(aid, w.window_id)
				elif inst.is_window_open(w.window_id):
					close_attack_window(aid, w.window_id)
			elif inst.is_window_open(w.window_id) and w.is_hitbox_window():
				# Event-driven окно открыто сейчас — проверяем на всём текущем тике [0, 1]
				crossed_hitbox_windows.append({"window": w, "t0": 0.0, "t1": 1.0})

		# 3b. Проверяем все активные / пересечённые Hitboxes через PFHitbox2D & PFSweptHitbox2D!
		if space != null and not crossed_hitbox_windows.is_empty():
			var hit_cands: Array[PFHitCandidate] = _collect_attack_hit_candidates(inst, space, crossed_hitbox_windows)
			if not hit_cands.is_empty():
				var sorted: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
					PFHitResolver.sort_candidates_deterministic(hit_cands, def.priority),
					def.allow_multi_hurtbox_hits_same_target
				)
				for c in sorted:
					_last_accepted_candidates.append(c.get_debug_dict())
					pending_requests.append({"inst": inst, "cand": c})

		# Обновляем сохранённую геометрию для следующего тика
		_snapshot_hitbox_geometries(inst)

		# Проверяем буферизованные команды (например Combo Window только что открылось!)
		_process_buffered_inputs()

		# Завершаем атаку при достижении total_duration (после проверки хитбоксов финального тика!)
		if new_phase == PFAttackInstance.Phase.COMPLETED and _active_attacks.has(aid):
			_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, "completed")

	# 4. Разрешаем все собранные Hit Requests в детерминированном порядке (§68)!
	for item in pending_requests:
		var inst_r: PFAttackInstance = item["inst"] as PFAttackInstance
		var cand_r: PFHitCandidate = item["cand"] as PFHitCandidate
		if inst_r == null or cand_r == null:
			continue
		# Если атака была отменена/прервана реакцией на предыдущий удар в этом тике (или атакующий погиб от шипов) — прекращаем дальнейшие попадания!
		var asc_alive := get_ability_system()
		if asc_alive != null and asc_alive.has_tag("state.dead"):
			break
		if inst_r.is_terminated() and inst_r.current_phase != PFAttackInstance.Phase.COMPLETED:
			continue
		var req := _build_hit_request_for_candidate(inst_r, cand_r)
		var hres: PFHitResult = PFHitResolver.resolve_hit(req)
		_last_hit_result = hres

	# 5. Пруним удалённые снаряды
	for i in range(_active_projectiles.size() - 1, -1, -1):
		var p: PFProjectile2D = _active_projectiles[i]
		if p == null or not is_instance_valid(p) or p.is_despawned:
			_active_projectiles.remove_at(i)

	_last_tick_cpu_usec = Time.get_ticks_usec() - t0_us

	# 6. Записываем снимок в Frame Inspector (если включён, §83)
	if enable_frame_inspector:
		frame_inspector.record_frame(get_combat_snapshot())


func _collect_attack_hit_candidates(
	inst: PFAttackInstance,
	space: PhysicsDirectSpaceState2D,
	crossed_windows: Array[Dictionary]
) -> Array[PFHitCandidate]:
	var all_cands: Array[PFHitCandidate] = []
	var def: PFAttackDefinition = inst.definition
	var owner_n := get_owner_actor()
	var asc := get_ability_system()
	var fsign: float = get_facing_sign()
	var cur_frame_key: String = animation_adapter.get_current_frame_key() if animation_adapter != null else "static"

	for cw in crossed_windows:
		var win: PFAttackWindow = cw["window"] as PFAttackWindow
		var t0: float = float(cw["t0"])
		var t1: float = float(cw["t1"])
		var target_hbs: Array[PFHitboxDefinition] = []
		if win.associated_hitbox_ids.is_empty():
			for hb in def.hitboxes:
				if hb != null and (hb.activation_window_id == "" or hb.activation_window_id == win.window_id):
					target_hbs.append(hb)
		else:
			for hbid in win.associated_hitbox_ids:
				var hb_f := def.get_hitbox_by_id(String(hbid))
				if hb_f == null:
					hb_f = _registered_hitboxes.get(String(hbid), null) as PFHitboxDefinition
				if hb_f != null:
					target_hbs.append(hb_f)

		for hb in target_hbs:
			var use_swept: bool = (
				hb.enable_swept_detection
				and not force_discrete_hitboxes
				and (
					hb.attachment_mode == PFHitboxDefinition.AttachmentMode.SWEPT_SOCKET_PAIR
					or hb.attachment_mode == PFHitboxDefinition.AttachmentMode.PROCEDURAL_LIMB
					or hb.shape_type == PFHitboxDefinition.ShapeType.SEGMENT
				)
			)
			var cur_xf: Dictionary = PFHitbox2D.compute_world_transform(hb, owner_n, animation_adapter, fsign)
			var rej_local: Array[PFHitCandidate] = []

			if use_swept and cur_xf.has("start") and cur_xf.has("end"):
				var curr_a: Vector2 = cur_xf["start"] as Vector2
				var curr_b: Vector2 = cur_xf["end"] as Vector2
				var prev_rec: Dictionary = inst.prev_hitbox_geometry.get(hb.hitbox_id, {}) as Dictionary
				var prev_a: Vector2 = prev_rec.get("start", curr_a) as Vector2
				var prev_b: Vector2 = prev_rec.get("end", curr_b) as Vector2
				var prev_facing: float = float(prev_rec.get("facing", fsign))
				var prev_fk: String = String(prev_rec.get("frame_key", cur_frame_key))
				var flipped: bool = (prev_facing * fsign) < 0.0
				var swapped: bool = (prev_fk != cur_frame_key)

				var sw: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
					space, hb, prev_a, prev_b, curr_a, curr_b, t0, t1,
					owner_n, asc, win.window_id, String(cur_xf.get("source", "logical_pose")),
					force_discrete_hitboxes, hb.radius_px, "", "", -999999, -1.0, flipped, swapped
				)
				var tr: Dictionary = sw["trace"] as Dictionary
				_record_sweep_trace(tr)
				_last_tick_sweep_samples += int(tr.get("sample_count", 0))
				_last_tick_physics_queries += int(tr.get("sample_count", 0)) + 1
				for c in (sw["candidates"] as Array):
					all_cands.append(c as PFHitCandidate)
				for rc in (sw["rejected"] as Array):
					_last_rejected_candidates.append((rc as PFHitCandidate).get_debug_dict())

				# Multi-Segment Attacks (§24: копьё, хлыст, хвост, цепь — без отдельных Ability Instances!)
				for seg_i in hb.extra_segments.size():
					var es: Dictionary = hb.extra_segments[seg_i]
					var s_id: String = String(es.get("hitbox_id", "%s_seg_%d" % [hb.hitbox_id, seg_i]))
					var s0_info: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_start", "")), hb.geometry_source_policy) if animation_adapter != null else {"valid": false}
					var s1_info: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_end", "")), hb.geometry_source_policy) if animation_adapter != null else {"valid": false}
					if bool(s0_info.get("valid", false)) and bool(s1_info.get("valid", false)):
						var ea1: Vector2 = s0_info["position"] as Vector2
						var eb1: Vector2 = s1_info["position"] as Vector2
						var eprev: Dictionary = inst.prev_hitbox_geometry.get(s_id, {}) as Dictionary
						var sw_e: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
							space, hb,
							eprev.get("start", ea1) as Vector2, eprev.get("end", eb1) as Vector2,
							ea1, eb1, t0, t1, owner_n, asc, win.window_id, String(s1_info.get("source", "logical_pose")),
							force_discrete_hitboxes,
							float(es.get("radius_px", hb.radius_px)),
							s_id,
							String(es.get("hit_group", hb.hit_group)),
							int(es.get("priority", hb.priority)),
							float(es.get("damage_multiplier", hb.damage_multiplier)),
							flipped, swapped
						)
						var tr_e: Dictionary = sw_e["trace"] as Dictionary
						_record_sweep_trace(tr_e)
						_last_tick_sweep_samples += int(tr_e.get("sample_count", 0))
						_last_tick_physics_queries += int(tr_e.get("sample_count", 0)) + 1
						for ce in (sw_e["candidates"] as Array):
							all_cands.append(ce as PFHitCandidate)
			else:
				# Дискретная проверка формы (Circle / Rectangle / Capsule / Polygon / Static)
				var sh: Shape2D = hb.build_godot_shape(float(cur_xf.get("seg_len", -1.0)))
				_last_tick_physics_queries += 1
				var cands_d: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(
					space, sh, cur_xf["transform"] as Transform2D, hb, owner_n, asc,
					cur_xf.get("direction", get_facing_direction()) as Vector2,
					win.window_id, t1, String(cur_xf.get("source", "attached_local")),
					"exact_discrete", 1, 0.0, rej_local
				)
				if cur_xf.has("start") and cur_xf.has("end"):
					_record_sweep_trace({
						"hitbox_id": hb.hitbox_id,
						"prev_start": cur_xf["start"], "prev_end": cur_xf["end"],
						"curr_start": cur_xf["start"], "curr_end": cur_xf["end"],
						"broad_aabb": PFSweptHitbox2D.compute_broad_phase_aabb(cur_xf["start"] as Vector2, cur_xf["end"] as Vector2, cur_xf["start"] as Vector2, cur_xf["end"] as Vector2, hb.radius_px),
						"broad_skipped": false,
						"samples": [{"start": cur_xf["start"], "end": cur_xf["end"], "t": t1}],
						"sample_count": 1, "planned_steps": 1, "radius": hb.radius_px,
						"accuracy": "exact_discrete", "error_px": 0.0, "sub_t0": t0, "sub_t1": t1,
					})
				for c in cands_d:
					all_cands.append(c)
				for rc in rej_local:
					_last_rejected_candidates.append(rc.get_debug_dict())

	return all_cands


func _snapshot_hitbox_geometries(inst: PFAttackInstance) -> void:
	if inst == null or inst.definition == null:
		return
	var owner_n := get_owner_actor()
	var fsign: float = get_facing_sign()
	var fk: String = animation_adapter.get_current_frame_key() if animation_adapter != null else "static"
	for hb in inst.definition.hitboxes:
		if hb == null:
			continue
		var xf: Dictionary = PFHitbox2D.compute_world_transform(hb, owner_n, animation_adapter, fsign)
		if xf.has("start") and xf.has("end"):
			inst.prev_hitbox_geometry[hb.hitbox_id] = {
				"start": xf["start"],
				"end": xf["end"],
				"facing": fsign,
				"frame_key": fk,
			}
		for seg_i in hb.extra_segments.size():
			var es: Dictionary = hb.extra_segments[seg_i]
			var s_id: String = String(es.get("hitbox_id", "%s_seg_%d" % [hb.hitbox_id, seg_i]))
			if animation_adapter != null:
				var s0: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_start", "")), hb.geometry_source_policy)
				var s1: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_end", "")), hb.geometry_source_policy)
				if bool(s0.get("valid", false)) and bool(s1.get("valid", false)):
					inst.prev_hitbox_geometry[s_id] = {
						"start": s0["position"], "end": s1["position"], "facing": fsign, "frame_key": fk
					}


func _build_hit_request_for_candidate(inst: PFAttackInstance, cand: PFHitCandidate) -> PFHitRequest:
	var asc := get_ability_system()
	var owner_n := get_owner_actor()
	var dp: PFDamageProfile = (cand.hitbox_definition.damage_profile_override as PFDamageProfile) if (cand.hitbox_definition != null and cand.hitbox_definition.damage_profile_override is PFDamageProfile) else inst.definition.damage_profile
	var req := PFHitRequest.new()
	req.attack_instance_id = inst.attack_instance_id
	req.ability_activation_id = inst.ability_activation_id
	req.attack_instance = inst
	req.attack_definition = inst.definition
	req.candidate = cand
	req.damage_profile = dp
	req.hit_registry = inst.hit_registry
	req.source_entity = owner_n
	req.source_asc = asc
	req.source_combat = self
	req.target_entity = cand.target_entity
	req.target_entity_id = cand.target_entity_id
	req.target_asc = cand.target_asc
	req.target_combat = cand.target_combat
	req.hurtbox = cand.hurtbox
	req.window_id = cand.window_id
	req.hit_group = cand.hit_group
	var hb_dmg_mul: float = cand.hitbox_definition.damage_multiplier if cand.hitbox_definition != null else 1.0
	req.damage_scale = hb_dmg_mul * inst.get_charge_damage_multiplier()
	req.poise_scale = inst.get_charge_poise_multiplier()
	req.rng_seed = asc.rng_seed if asc != null else 0
	req.simulation_tick = asc.simulation_tick if asc != null else combat_time.get_combat_tick()
	req.event_time = combat_time.get_gameplay_time()
	req.combat_context = inst.combat_context.duplicate_context() if inst.combat_context != null else PFCombatContext.make(owner_n, asc, self, inst.definition, inst.attack_instance_id, inst.ability_activation_id)
	req.combat_context.defender = cand.target_entity
	req.combat_context.target_asc = cand.target_asc
	req.combat_context.target_combat = cand.target_combat
	req.combat_context.hitbox_id = cand.hitbox_id
	req.combat_context.hurtbox_id = cand.hurtbox_id
	req.combat_context.body_region = cand.body_region
	req.combat_context.damage_profile = dp
	req.combat_context.contact_position = cand.contact_position
	req.combat_context.contact_normal = cand.contact_normal
	req.combat_context.attack_direction = cand.attack_direction
	req.combat_context.logical_geometry = {"point": cand.contact_position, "source": cand.geometry_source}
	var vis_pt: Vector2 = animation_adapter.get_visual_socket_world(cand.hitbox_definition.socket_end_name) if (animation_adapter != null and cand.hitbox_definition != null and cand.hitbox_definition.socket_end_name != "") else cand.contact_position
	req.combat_context.visual_geometry = {"point": vis_pt}
	req.combat_context.sync_to_gameplay_context()
	return req


# ============================================================================== БУФЕР ВВОДА, КОМБО И ЗАЩИТНЫЕ КОМАНДЫ
func _process_buffered_inputs() -> void:
	var asc := get_ability_system()
	if asc == null or asc.has_tag("state.dead"):
		return
	var now: float = combat_time.get_gameplay_time()
	var cmds: Array[Dictionary] = input_buffer.get_candidate_commands(now)
	if cmds.is_empty():
		return

	var active_atk: PFAttackInstance = get_primary_active_attack()
	for cmd in cmds:
		var cid: int = int(cmd["command_id"])
		var aid: String = String(cmd["action_id"])
		var dir: Vector2 = cmd.get("direction", get_facing_direction()) as Vector2
		var executed: bool = false

		if aid == "defense.dodge":
			var can_c: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.dodge"]), asc)
			if bool(can_c["allowed"]):
				if active_atk != null and active_atk.is_running():
					cancel_attack(active_atk.attack_instance_id, "cancelled_by_dodge")
				if asc.has_ability("combat_dodge"):
					executed = asc.try_activate_ability("combat_dodge").success
				elif asc.has_ability("dash"):
					executed = asc.try_activate_ability("dash").success
				else:
					executed = defense_controller.start_dodge(dir)
		elif aid == "defense.parry":
			var can_p: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.parry"]), asc)
			if bool(can_p["allowed"]):
				if active_atk != null and active_atk.is_running():
					cancel_attack(active_atk.attack_instance_id, "cancelled_by_parry")
				if asc.has_ability("combat_parry"):
					executed = asc.try_activate_ability("combat_parry").success
				else:
					executed = defense_controller.start_parry(dir)
		elif aid == "defense.block":
			if active_atk == null or not active_atk.is_running():
				executed = defense_controller.start_block(dir)
		else:
			# 1. Ищем переход/вход в PFComboController
			var tr: Dictionary = combo_controller.resolve_action_transition(aid, active_atk, asc)
			if not tr.is_empty():
				var r_tr: PFActivationResult = try_start_attack(
					String(tr["attack_id"]), null, String(tr["node_id"]),
					bool(tr.get("is_cycle", false)), bool(tr.get("cancel_current", false))
				)
				executed = r_tr.success
			# 2. Прямое имя зарегистрированной атаки или способности GAS
			elif _registered_attacks.has(aid):
				executed = try_start_attack(aid).success
			elif asc.has_ability(aid):
				var can_a: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.attack"]), asc)
				if bool(can_a["allowed"]):
					if active_atk != null and active_atk.is_running():
						cancel_attack(active_atk.attack_instance_id, "cancelled_by:" + aid)
					executed = asc.try_activate_ability(aid).success

		if executed:
			input_buffer.mark_consumed(cid)
			return
		elif input_buffer.consume_on_failed_attempt:
			input_buffer.mark_consumed(cid)


# ============================================================================== КОЛБЭКИ ЗАЩИТЫ, РЕАКЦИЙ, ПРЕЗЕНТАЦИИ И СОБЫТИЙ
func evaluate_incoming_defense(req: PFHitRequest) -> Dictionary:
	return defense_controller.evaluate_defense(req, get_facing_direction())


func apply_incoming_hit_reaction(res: PFHitResult, req: PFHitRequest) -> PFHitReactionProfile:
	var prof: PFHitReactionProfile = reaction_controller.apply_hit_reaction(res, req, self, get_facing_direction())
	if prof != null:
		hit_reaction_applied.emit(prof, res)
	return prof


func on_attack_parried(req: PFHitRequest, res: PFHitResult) -> void:
	# При успешном парировании атакующего прерываем согласно политике защитника (§37)
	var def_prof: PFDefenseProfile = null
	if req.target_combat != null and is_instance_valid(req.target_combat):
		def_prof = req.target_combat.get("defense_profile") as PFDefenseProfile
	if def_prof == null or def_prof.parry_interrupts_attacker:
		if req.attack_instance_id > 0:
			interrupt_attack(req.attack_instance_id, "parried")
		var dur: float = def_prof.parry_stagger_duration_sec if def_prof != null else 0.7
		var parry_stag := PFHitReactionProfile.make("parry_stagger", PFHitReactionProfile.ReactionType.STAGGER, 90, dur, "stagger", Vector2(-70.0, 0.0))
		parry_stag.granted_tags = PackedStringArray(["state.staggered", "state.parried_vulnerable"])
		reaction_controller.clear_active_reaction("parried")
		reaction_controller.active_reaction = parry_stag
		reaction_controller.active_reaction_remaining = dur
		var asc := get_ability_system()
		if asc != null:
			for gt in parry_stag.granted_tags:
				var th: int = asc.tags.add_tag_owned(String(gt), "parry_stagger", "hit_reaction", "reaction:parry")
				if th > 0:
					reaction_controller._reaction_tag_handles.append(th)
	var _r: PFHitResult = res


func _on_resolved_hit_as_attacker(res: PFHitResult, req: PFHitRequest) -> void:
	_last_hit_result = res
	_hit_history.append(res.to_dict())
	while _hit_history.size() > MAX_HIT_HISTORY:
		_hit_history.pop_front()
	hit_resolved.emit(res)

	# Локальный Hit Stop и Gameplay Cue презентации (полностью отключаемо без влияния на логику! §§59-60, 96)
	var dp: PFDamageProfile = req.damage_profile
	var prof_id: String = _pick_presentation_profile_id(res, dp)
	var pprof: PFCombatPresentationProfile = presentation_profiles.get(prof_id, null) as PFCombatPresentationProfile
	var asc := get_ability_system()
	var cues_on: bool = PFGameplayCueManager.global_cues_enabled and (asc == null or asc.cue_manager == null or asc.cue_manager.cues_enabled)

	if dp != null and dp.hit_stop_sec > 0.0001 and (res.is_accepted_hit() or res.parried or res.blocked):
		# Если Hit Stop декоративный (PRESENTATION_ONLY) и Cues выключены -> пропускаем, чтобы Cues OFF не касался даже визуального таймера!
		if dp.hit_stop_policy != PFCombatTime.FreezePolicy.PRESENTATION_ONLY or cues_on:
			combat_time.trigger_hitstop(dp.hit_stop_sec, int(dp.hit_stop_policy), 1.0, res.hit_id)

	if asc != null and cues_on:
		var cue_tag: String = pprof.cue_tag if pprof != null else (dp.cue_tag if dp != null else "cue.combat.hit")
		if cue_tag != "":
			var gctx: PFGameplayContext = req.combat_context.sync_to_gameplay_context() if req.combat_context != null else PFGameplayContext.new()
			asc.execute_gameplay_cue(cue_tag, gctx, {
				"hit_outcome": res.get_outcome_name(),
				"actual_damage": res.actual_total_damage,
				"is_crit": res.critical_hit,
				"contact_normal": res.contact_normal,
			})


func _on_resolved_hit_as_defender(res: PFHitResult, req: PFHitRequest) -> void:
	_last_hit_result = res
	_hit_history.append(res.to_dict())
	while _hit_history.size() > MAX_HIT_HISTORY:
		_hit_history.pop_front()
	if res.is_defended() or res.guard_broken:
		defense_triggered.emit(res)
	hit_resolved.emit(res)
	var dp: PFDamageProfile = req.damage_profile
	var asc := get_ability_system()
	var cues_on: bool = PFGameplayCueManager.global_cues_enabled and (asc == null or asc.cue_manager == null or asc.cue_manager.cues_enabled)
	if dp != null and dp.hit_stop_sec > 0.0001 and (res.is_accepted_hit() or res.parried or res.blocked):
		if dp.hit_stop_policy != PFCombatTime.FreezePolicy.PRESENTATION_ONLY or cues_on:
			combat_time.trigger_hitstop(dp.hit_stop_sec, int(dp.hit_stop_policy), 1.0, res.hit_id)


func _pick_presentation_profile_id(res: PFHitResult, dp: PFDamageProfile) -> String:
	if res.parried: return "parry"
	if res.guard_broken: return "guard_break"
	if res.blocked: return "block"
	if res.critical_hit: return "crit_hit"
	if dp != null and dp.presentation_profile_id != "":
		return dp.presentation_profile_id
	return "light_hit"


func _on_animation_event_info(info: Dictionary) -> void:
	var ev_name: String = String(info.get("event", info.get("event_name", "")))
	var playback_instance_id: int = int(info.get("playback_instance_id", info.get("instance_id", 0)))
	_on_animation_event(ev_name, playback_instance_id, info)


func _on_animation_event(event_name: String, playback_instance_id: int, _payload: Dictionary) -> void:
	for aid in _active_attack_order.duplicate():
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst == null or not inst.is_running() or inst.definition == null:
			continue
		if inst.animation_playback_instance_id > 0 and playback_instance_id > 0 and inst.animation_playback_instance_id != playback_instance_id:
			continue
		for w in inst.definition.get_effective_windows():
			if w == null or w.time_source != PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN:
				continue
			if w.open_event_name != "" and event_name == w.open_event_name:
				open_attack_window(aid, w.window_id, true)
			elif w.close_event_name != "" and event_name == w.close_event_name:
				close_attack_window(aid, w.window_id)
		if event_name == "attack_end":
			_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, "anim_event_end")


func _on_animation_playback_ended(_layer_name: String, _clip_name: String, playback_instance_id: int) -> void:
	for aid in _active_attack_order.duplicate():
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst != null and inst.is_running() and inst.animation_playback_instance_id == playback_instance_id:
			# Если клип завершился, закрываем все event-driven окна этого экземпляра
			for wid in inst.active_window_ids.keys().duplicate():
				var rec: Dictionary = inst.active_window_ids[wid] as Dictionary
				if bool(rec.get("event_driven", false)):
					close_attack_window(aid, String(wid))
			if inst.definition != null and inst.definition.end_on_animation_complete:
				_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, "animation_completed")


func _on_actor_died(_actor: Node, _killer: Node) -> void:
	for aid in _active_attack_order.duplicate():
		interrupt_attack(aid, "owner_died")
	defense_controller.clear_all_defenses()
	if combo_controller.definition == null or combo_controller.definition.reset_on_death:
		combo_controller.reset("owner_died")
	input_buffer.clear()


func _record_sweep_trace(tr: Dictionary) -> void:
	_last_sweep_traces.append(tr)
	while _last_sweep_traces.size() > MAX_SWEEP_TRACES:
		_last_sweep_traces.pop_front()


func get_combat_snapshot() -> Dictionary:
	var asc := get_ability_system()
	var owner_n := get_owner_actor()
	var active_list: Array[Dictionary] = []
	for inst in get_active_attacks():
		active_list.append(inst.get_debug_dict())
	var hb_list: Array[Dictionary] = []
	for h in get_registered_hurtboxes():
		hb_list.append({
			"id": h.hurtbox_id,
			"region": h.body_region,
			"enabled": h.is_hurtbox_active(),
			"dmg_mul": h.damage_multiplier,
			"bounds": h.get_world_bounds(),
		})
	var attr_snap: Dictionary = {}
	if asc != null:
		for aid in ["health", "max_health", "stamina", "max_stamina", "poise", "max_poise", "shield"]:
			if asc.has_attribute(aid):
				attr_snap[aid] = asc.get_attribute_value(aid)
	return {
		"actor_name": owner_n.name if owner_n != null else name,
		"tick": combat_time.get_combat_tick(),
		"game_time": combat_time.get_gameplay_time(),
		"facing": get_facing_direction(),
		"anim_backend": animation_adapter.get_backend_kind() if animation_adapter != null else "none",
		"time": combat_time.get_debug_dict(),
		"active_attacks": active_list,
		"defense": defense_controller.get_debug_dict(),
		"reaction": reaction_controller.get_debug_dict(),
		"combo": combo_controller.get_debug_dict(),
		"input_buffer": input_buffer.get_debug_entries(),
		"hurtboxes": hb_list,
		"sweep_traces": _last_sweep_traces.duplicate(true),
		"accepted_candidates": _last_accepted_candidates.duplicate(true),
		"rejected_candidates": _last_rejected_candidates.duplicate(true),
		"last_hit_result": _last_hit_result.to_dict() if _last_hit_result != null else {},
		"attributes": attr_snap,
		"active_projectiles": _active_projectiles.size(),
		"cpu_usec": _last_tick_cpu_usec,
		"physics_queries": _last_tick_physics_queries,
		"sweep_samples": _last_tick_sweep_samples,
	}
