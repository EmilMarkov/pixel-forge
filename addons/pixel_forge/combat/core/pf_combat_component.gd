@tool
class_name PFCombatComponent
extends Node
## Центральный боевой компонент актора поверх Gameplay Foundation & Ability System (Pixel Forge v5.1.1, §§1-67).
##
## Философия:
## - GAS (PFAbilitySystemComponent) управляет здоровьем, стаминой, маной, тегами, кулдаунами, эффектами и жизненным циклом способностей;
## - PFCombatComponent управляет Attack Instances, Attack Windows, Hitboxes/Swept Hitboxes, Hurtboxes,
##   Hit Registry, Defense (Block/Parry/Dodge/Guard Break), Hit Reactions (Poise/Stagger/Knockback),
##   Input Buffer, Combo Controller и боевой диагностикой — БЕЗ дублирования GAS!
##
## Ключевые гарантии v5.1.1:
## - Фазовый тик (begin -> collect -> resolve -> finalize) идентичен в локальном режиме и под PFCombatCoordinator2D (§§30-35);
## - Финальный тик атаки и однотиковые короткие атаки НЕ теряют попадания: естественное завершение выполняется ПОСЛЕ resolve (§§13-15);
## - Animation-event-driven окна восстанавливают множественные Open/Close в тике, проверяют строгий Playback Instance ID,
##   откладывают Animation Complete до завершения разрешения удара и уважают Hit Stop (§§16-20, 57);
## - Безопасное владение тегами окон, ref-counted разделяемые Hitboxes, ранняя привязка attack_instance_id,
##   составные Owner Tokens, безопасная замена действия без отмены текущей атаки при провале Stamina/Cooldown (§§25-29, 50-53).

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
	PHYSICS_PROCESS = 0,  ## Автоматическое обновление в _physics_process (локальный автономный режим)
	MANUAL = 1,           ## Полный ручной контроль через step_combat_tick(dt)
	COORDINATED = 2,      ## Пофазная синхронизация через опциональный PFCombatCoordinator2D (§30)
}

const MAX_HIT_HISTORY := 64
const MAX_ATTACK_HISTORY := 64
const MAX_SWEEP_TRACES := 32
const MAX_TICK_TRACE_EVENTS := 128
const MAX_OBSERVED_WORLD_HURTBOXES := 64

@export_group("Bindings & Simulation")
@export var owner_actor_path: NodePath = NodePath("..")
@export var ability_system_path: NodePath = NodePath("")
@export var simulation_mode: CombatSimulationMode = CombatSimulationMode.PHYSICS_PROCESS
@export_enum("Side-View", "Top-Down") var projection_mode: int = 0
@export var enable_frame_inspector: bool = false
@export var force_discrete_hitboxes: bool = false ## Для сравнения дискретной и swept-проверки в тестах!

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
var _hurtbox_snapshots: Dictionary = {}        # hurtbox_instance_id -> PFHurtboxSnapshot
var _observed_world_hurtboxes: Dictionary = {} # hurtbox_instance_id -> PFHurtboxSnapshot (локальный режим)
var _observed_world_order: Array[int] = []
var _active_attacks: Dictionary = {}           # attack_instance_id -> PFAttackInstance
var _active_attack_order: Array[int] = []
var _active_projectiles: Array[PFProjectile2D] = []
var _next_attack_instance_id: int = 1
var _owner_token_generation: int = 1
var _facing_dir: Vector2 = Vector2.RIGHT

# Состояние текущего тика (для точного estimated_contact_time, mid-tick creation и Frame Inspector)
var _in_combat_tick: bool = false
var _tick_start_usec: int = 0
var _current_tick_start_time: float = 0.0
var _current_tick_gp_dt: float = 0.0
var _current_tick_phys_dt: float = 0.0
var _pending_discontinuity: bool = false
var _pending_discontinuity_reason: String = ""

# Диагностика и история (жёстко ограничены!)
var _hit_history: Array[Dictionary] = []
var _attack_history: Array[Dictionary] = []
var _last_hit_result: PFHitResult = null
var _last_sweep_traces: Array[Dictionary] = []
var _last_rejected_candidates: Array[Dictionary] = []
var _last_accepted_candidates: Array[Dictionary] = []
var _tick_trace_events: Array[Dictionary] = []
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

	if defense_profile == null:
		defense_profile = PFDefenseProfile.new()
	defense_controller.profile = defense_profile
	defense_controller.asc = _asc
	defense_controller.owner_actor = _owner_actor

	reaction_controller.asc = _asc
	reaction_controller.anim_adapter = animation_adapter
	reaction_controller.movement_adapter = movement_adapter
	reaction_controller.owner_actor = _owner_actor
	reaction_controller.top_down_mode = (projection_mode == 1)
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
	_hurtbox_snapshots.clear()
	_observed_world_hurtboxes.clear()
	_observed_world_order.clear()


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


# ============================================================================== ДОСТУП, ИДЕНТИЧНОСТЬ И СНИМКИ HURTBOX
func get_owner_actor() -> Node2D:
	if _owner_actor == null or not is_instance_valid(_owner_actor):
		_resolve_bindings()
	return _owner_actor


func get_ability_system() -> PFAbilitySystemComponent:
	if _asc == null or not is_instance_valid(_asc):
		_resolve_bindings()
	return _asc


func get_stable_actor_key() -> String:
	var asc := get_ability_system()
	if asc != null and asc.has_method("get_stable_actor_key"):
		return String(asc.call("get_stable_actor_key"))
	var owner_n := get_owner_actor()
	if owner_n != null and is_instance_valid(owner_n):
		return String(owner_n.name)
	return String(name)


func set_ability_system(p_asc: PFAbilitySystemComponent) -> void:
	_asc = p_asc
	defense_controller.asc = _asc
	reaction_controller.asc = _asc
	movement_adapter.asc = _asc
	if _asc != null:
		if not _asc.actor_died.is_connected(_on_actor_died):
			_asc.actor_died.connect(_on_actor_died)
		_bind_animation_event_signal()


## Привязывает PFLayeredAnimator2D одновременно к PFCombatAnimationAdapter и к GAS PFSpriteAnimationAdapter.
func bind_layered_animator(anim: PFLayeredAnimator2D) -> void:
	if animation_adapter == null:
		animation_adapter = PFCombatAnimationAdapter.auto_discover(get_owner_actor())
	animation_adapter.layered_animator = anim
	var asc := get_ability_system()
	if asc != null and anim != null and is_instance_valid(anim):
		var cur_ad := asc.get_animation_adapter()
		if cur_ad is PFSpriteAnimationAdapter:
			(cur_ad as PFSpriteAnimationAdapter).bind_animator(anim, get_owner_actor())
		else:
			asc.set_animation_adapter(PFSpriteAnimationAdapter.new(anim, get_owner_actor()))
		_bind_animation_event_signal()


func set_facing_direction(dir: Vector2) -> void:
	if dir.length() > 0.001:
		_facing_dir = dir.normalized()
		if animation_adapter != null and animation_adapter.layered_animator != null and is_instance_valid(animation_adapter.layered_animator):
			animation_adapter.layered_animator.set_facing_direction(_facing_dir)


func get_facing_direction() -> Vector2:
	if projection_mode == 1:
		if _facing_dir.length_squared() > 0.0001:
			return _facing_dir
		if animation_adapter != null and animation_adapter.get_backend_kind() != "none":
			return animation_adapter.get_facing_direction()
		return Vector2.DOWN
	if animation_adapter != null and animation_adapter.get_backend_kind() != "none":
		var fs: float = animation_adapter.get_facing_sign()
		if absf(_facing_dir.y) < 0.05:
			return Vector2(fs, 0.0)
	return _facing_dir


func get_facing_sign() -> float:
	var d: Vector2 = get_facing_direction()
	return -1.0 if d.x < 0.0 else 1.0


func _orient_combat_velocity(local_vel: Vector2) -> Vector2:
	if projection_mode == 1:
		return local_vel.rotated(get_facing_direction().angle())
	return Vector2(local_vel.x * get_facing_sign(), local_vel.y)


## Сообщает боевому компоненту, адаптеру движения и всем Hurtbox о разрыве движения (телепортация, смена комнаты, §11).
func notify_discontinuity(reason: String = "explicit_teleport") -> void:
	_pending_discontinuity = true
	_pending_discontinuity_reason = reason
	movement_adapter.notify_discontinuity(reason)
	for hb in get_registered_hurtboxes():
		hb.notify_discontinuity(reason)
	# Сбрасываем предыдущую геометрию хитбоксов активных атак, чтобы избежать ложного sweep через всю карту
	for aid in _active_attack_order:
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst != null and inst.is_running():
			_snapshot_hitbox_geometries(inst)


func register_hitbox(hb: PFHitboxDefinition) -> void:
	if hb != null and hb.hitbox_id != "":
		_registered_hitboxes[hb.hitbox_id] = hb


func register_hurtbox(hb: PFHurtbox2D) -> void:
	if hb != null and not _registered_hurtboxes.has(hb):
		_registered_hurtboxes.append(hb)


func unregister_hurtbox(hb: PFHurtbox2D) -> void:
	if hb != null:
		_registered_hurtboxes.erase(hb)
		_hurtbox_snapshots.erase(hb.get_instance_id())


func get_registered_hurtboxes() -> Array[PFHurtbox2D]:
	var valid: Array[PFHurtbox2D] = []
	for h in _registered_hurtboxes:
		if h != null and is_instance_valid(h):
			valid.append(h)
	_registered_hurtboxes = valid
	return valid


## Захватывает согласованные снимки всех зарегистрированных PFHurtbox2D актора для Relative Motion Sweep (§§8-11).
func capture_hurtbox_snapshots(explicit_discontinuity: bool = false, reason: String = "", tick_override: int = -1) -> Array[PFHurtboxSnapshot]:
	var out: Array[PFHurtboxSnapshot] = []
	var valid_ids: Dictionary = {}
	var t_tick: int = tick_override if tick_override >= 0 else combat_time.get_combat_tick()
	for hb in get_registered_hurtboxes():
		var iid: int = hb.get_instance_id()
		valid_ids[iid] = true
		var snap: PFHurtboxSnapshot = _hurtbox_snapshots.get(iid, null) as PFHurtboxSnapshot
		if snap == null:
			snap = PFHurtboxSnapshot.new()
			_hurtbox_snapshots[iid] = snap
		snap.capture_from_hurtbox(hb, t_tick, explicit_discontinuity, reason)
		if snap.is_valid_for_query():
			out.append(snap)
	for existing_id in _hurtbox_snapshots.keys().duplicate():
		if not valid_ids.has(existing_id):
			_hurtbox_snapshots.erase(existing_id)
	return out


func get_hurtbox_snapshots() -> Array[PFHurtboxSnapshot]:
	var out: Array[PFHurtboxSnapshot] = []
	for iid in _hurtbox_snapshots.keys().duplicate():
		var snap: PFHurtboxSnapshot = _hurtbox_snapshots[iid] as PFHurtboxSnapshot
		if snap != null and snap.is_valid_for_query():
			out.append(snap)
		elif snap == null or snap.hurtbox == null or not is_instance_valid(snap.hurtbox):
			_hurtbox_snapshots.erase(iid)
	return out


func _gather_local_hurtbox_snapshots() -> Array:
	var out: Array = []
	if not is_inside_tree():
		return out
	var tree := get_tree()
	if tree == null:
		return out
	var my_owner := get_owner_actor()
	var my_owner_id: int = my_owner.get_instance_id() if (my_owner != null and is_instance_valid(my_owner)) else 0
	var my_tick: int = combat_time.get_combat_tick()
	var seen_hb_ids: Dictionary = {}

	# 1. Сначала берём актуальные снимки у других PFCombatComponent, если они уже прошли этот тик
	for node_v in tree.get_nodes_in_group("pf_combat_component"):
		var other_cc := node_v as PFCombatComponent
		if other_cc == null or other_cc == self or not is_instance_valid(other_cc):
			continue
		if other_cc.combat_time.get_combat_tick() == my_tick:
			for s in other_cc.get_hurtbox_snapshots():
				if s.entity_id != my_owner_id:
					out.append(s)
					seen_hb_ids[s.hurtbox_instance_id] = true

	# 2. Все прочие PFHurtbox2D сцены (включая цели, которые ещё не шагнули в этом тике или не имеют PFCombatComponent)
	for hb_v in tree.get_nodes_in_group("pf_hurtbox_2d"):
		var hb := hb_v as PFHurtbox2D
		if hb == null or not is_instance_valid(hb) or not hb.is_hurtbox_active():
			continue
		var hb_iid: int = hb.get_instance_id()
		if seen_hb_ids.has(hb_iid):
			continue
		if hb.get_canonical_entity_id() == my_owner_id:
			continue
		var obs: PFHurtboxSnapshot = _observed_world_hurtboxes.get(hb_iid, null) as PFHurtboxSnapshot
		if obs == null:
			obs = PFHurtboxSnapshot.new()
			# Если у владельца уже был сохранён снимок на предыдущем тике, берем его curr как нашу базу prev!
			var tgt_cc := hb.get_combat_component() as PFCombatComponent
			if tgt_cc != null and tgt_cc._hurtbox_snapshots.has(hb_iid):
				var base_s: PFHurtboxSnapshot = tgt_cc._hurtbox_snapshots[hb_iid] as PFHurtboxSnapshot
				if base_s != null and base_s.has_previous:
					obs.curr_transform = base_s.curr_transform
					obs.curr_bounds = base_s.curr_bounds
					obs.curr_scale = base_s.curr_scale
					obs.shape_instance_id = base_s.shape_instance_id
					obs.parent_instance_id = base_s.parent_instance_id
					obs.enabled = base_s.enabled
					obs.has_previous = true
					obs._last_seen_discontinuity_seq = base_s._last_seen_discontinuity_seq
			_observed_world_hurtboxes[hb_iid] = obs
			_observed_world_order.append(hb_iid)
			while _observed_world_order.size() > MAX_OBSERVED_WORLD_HURTBOXES:
				var old_id: int = _observed_world_order.pop_front()
				_observed_world_hurtboxes.erase(old_id)
		obs.capture_from_hurtbox(hb, my_tick, false, "")
		if obs.is_valid_for_query():
			out.append(obs)
			seen_hb_ids[hb_iid] = true

	# Пруним удалённые из дерева наблюдаемые hurtboxes
	for i in range(_observed_world_order.size() - 1, -1, -1):
		var oid: int = _observed_world_order[i]
		var osnap: PFHurtboxSnapshot = _observed_world_hurtboxes.get(oid, null) as PFHurtboxSnapshot
		if osnap == null or osnap.hurtbox == null or not is_instance_valid(osnap.hurtbox):
			_observed_world_hurtboxes.erase(oid)
			_observed_world_order.remove_at(i)

	return out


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


# ============================================================================== ПУБЛИЧНЫЙ БОЕВОЙ API (§§50, 101-102)
func can_start_attack(attack_id: String, context: PFGameplayContext = null) -> PFActivationResult:
	var asc := get_ability_system()
	if asc == null:
		return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.MISSING_ABILITY, "Missing PFAbilitySystemComponent")
	if not _active_attack_order.is_empty():
		var cur_atk: PFAttackInstance = _active_attacks.get(_active_attack_order[_active_attack_order.size() - 1], null) as PFAttackInstance
		var next_def: PFAttackDefinition = get_attack_definition(attack_id)
		var is_parallel: bool = next_def != null and next_def.allow_parallel_attacks
		var next_tags: PackedStringArray = next_def.attack_tags if next_def != null else PackedStringArray(["ability.attack"])
		if cur_atk != null and cur_atk.is_running() and not is_parallel:
			var can_c: Dictionary = combo_controller.can_cancel_attack_into(cur_atk, next_tags, asc)
			if not bool(can_c["allowed"]):
				return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.BLOCKED_BY_ABILITY, "Active attack blocks start: " + String(can_c["reason"]))
			return asc.can_activate_ability_replacing(attack_id, cur_atk.ability_activation_id, context)
	return asc.can_activate_ability(attack_id, context)


func try_start_attack(attack_id: String, context: PFGameplayContext = null, combo_node_id: String = "", is_cycle: bool = false, force_cancel_current: bool = false) -> PFActivationResult:
	var asc := get_ability_system()
	if asc == null:
		return PFActivationResult.fail(attack_id, PFActivationResult.FailureReason.MISSING_ABILITY, "Missing PFAbilitySystemComponent")

	var ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
	ctx.hit_direction = get_facing_direction()
	if combo_node_id != "":
		ctx.metadata["combo_node_id"] = combo_node_id
		ctx.metadata["combo_is_cycle"] = is_cycle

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
			# Безопасная замена действия (§50): проверяем стоимость/cooldown/теги НОВОЙ способности ДО отмены текущей!
			var precheck: PFActivationResult = asc.can_activate_ability_replacing(attack_id, cur_atk.ability_activation_id, ctx)
			if not precheck.success:
				_add_tick_trace(_current_tick_gp_dt, "replace_rejected", "Keep attack #%d; next '%s' failed: %s" % [cur_id, attack_id, precheck.get_reason_name()])
				return precheck
			# Отменяем старую атаку СТРОГО через GAS Cancellation API!
			cancel_attack(cur_id, "cancelled_by_next_attack:" + attack_id)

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
		if target_inst.definition != null and target_inst.definition.animation_clip != "" and asc != null:
			var ad := asc.get_animation_adapter()
			if ad != null and ad.get_adapter_kind() != "none":
				var pid: int = ad.play_oneshot(target_inst.definition.animation_clip, target_inst.definition.animation_layer, target_inst.definition.animation_fade_sec, target_inst.definition.animation_speed, "suppress_pending")
				if pid > 0:
					target_inst.animation_playback_instance_id = pid
					target_inst.has_registered_playback_instance = true
					if target_inst.ability_instance != null:
						target_inst.ability_instance.register_owned_animation(pid, target_inst.definition.animation_layer, "suppress_pending")
		_add_tick_trace(0.0, "charge_released", "Attack #%d charge=%.2f" % [target_inst.attack_instance_id, target_inst.charge_ratio])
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


## Логическая отправка боевой команды через Input Buffer (работает для игрока, AI и тестов! §§50-51).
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


func get_last_tick_trace_events() -> Array[Dictionary]:
	return _tick_trace_events.duplicate(true)


# ============================================================================== УПРАВЛЕНИЕ ОКНАМИ АТАКИ (§§16-18, 25, 28, 40)
func open_attack_window(
	attack_instance_id: int,
	window_id: String,
	event_driven: bool = false,
	event_norm_time: float = -1.0,
	event_geom_info: Dictionary = {}
) -> bool:
	var inst: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if inst == null or inst._cleaned_up or not inst.is_running() or inst.definition == null:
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

	var occ_id: int = inst.allocate_window_occurrence_id()
	inst.active_window_occurrences[window_id] = occ_id
	inst.active_window_ids[window_id] = {
		"window": win,
		"opened_at": inst.elapsed_time,
		"event_driven": event_driven,
		"occurrence_id": occ_id,
	}

	# Ref-counted активация связанных хитбоксов (перекрывающиеся окна одного Hitbox! §28)
	if win.is_hitbox_window():
		var linked_ids: Array[String] = _get_window_hitbox_ids(inst.definition, win)
		for hbid in linked_ids:
			var owners: Array = inst.active_hitbox_owners.get(hbid, []) as Array
			if not owners.has(window_id):
				owners.append(window_id)
			inst.active_hitbox_owners[hbid] = owners
			inst.active_hitbox_ids[hbid] = window_id

	# Записываем переход в журнал окон ДО внешних сигналов, если окно управляется анимационными событиями (§§16-18)
	if event_driven:
		var ev_t_in_tick: float = float(event_geom_info.get("event_time_in_tick", -1.0))
		var norm_t: float = event_norm_time if event_norm_time >= 0.0 else (
			clampf(ev_t_in_tick / _current_tick_gp_dt, 0.0, 1.0) if (ev_t_in_tick >= 0.0 and _current_tick_gp_dt > 0.00001) else 0.0
		)
		inst.record_window_transition(
			window_id, occ_id, "OPEN", combat_time.get_combat_tick(),
			ev_t_in_tick, norm_t,
			String(event_geom_info.get("source", "unavailable")),
			bool(event_geom_info.get("valid", false)),
			event_geom_info.get("pose", {}) as Dictionary
		)

	# Реентрантно-безопасная выдача тегов окна (§25):
	# Предварительно регистрируем массив в `inst.window_tag_handles[window_id]` и добавляем каждый handle СРАЗУ!
	var asc := get_ability_system()
	if asc != null and not win.granted_tags.is_empty():
		var handles: Array[int] = []
		inst.window_tag_handles[window_id] = handles
		for gt in win.granted_tags:
			if inst._cleaned_up or not inst.is_running() or not inst.active_window_ids.has(window_id):
				# Окно/атака отменены реентрантно на предыдущем теге -> немедленно откатываем все выданные handles!
				if not handles.is_empty():
					asc.tags.remove_tag_handles(handles)
					handles.clear()
				inst.window_tag_handles.erase(window_id)
				return false
			var th: int = asc.tags.add_tag_owned(String(gt), "win:" + window_id, "attack_window", "%s:win:%s:%d" % [inst.owner_token, window_id, occ_id])
			if th > 0:
				handles.append(th)
			# Проверяем повторно ПОСЛЕ возможного реентрантного обработчика сигнала `tag_added`!
			if inst._cleaned_up or not inst.is_running() or not inst.active_window_ids.has(window_id):
				if not handles.is_empty():
					asc.tags.remove_tag_handles(handles)
					handles.clear()
				inst.window_tag_handles.erase(window_id)
				return false

	# Команда движения окна с составным owner_token (§27)
	if win.window_type == PFAttackWindow.WindowType.MOVEMENT and win.movement_velocity.length() > 0.01:
		var mv: Vector2 = _orient_combat_velocity(win.movement_velocity)
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.ATTACK_MOVEMENT, inst.owner_token, mv, maxf(0.01, win.end_time_sec - win.start_time_sec), 20)
		if inst._cleaned_up or not inst.is_running() or not inst.active_window_ids.has(window_id):
			return false

	_add_tick_trace(maxf(0.0, event_norm_time) * _current_tick_gp_dt if event_norm_time >= 0.0 else 0.0, "window_opened", "Window '%s' #%d (atk=%d)" % [window_id, occ_id, attack_instance_id])
	attack_window_opened.emit(inst, win)
	return not inst._cleaned_up and inst.is_running() and inst.active_window_ids.has(window_id)


func close_attack_window(
	attack_instance_id: int,
	window_id: String,
	event_norm_time: float = -1.0,
	event_geom_info: Dictionary = {}
) -> bool:
	var inst: PFAttackInstance = _active_attacks.get(attack_instance_id, null) as PFAttackInstance
	if inst == null or not inst.active_window_ids.has(window_id):
		return false
	var rec: Dictionary = inst.active_window_ids[window_id] as Dictionary
	var win: PFAttackWindow = rec.get("window", null) as PFAttackWindow
	var occ_id: int = int(rec.get("occurrence_id", inst.get_window_occurrence_id(window_id)))
	var was_event_driven: bool = bool(rec.get("event_driven", false))

	inst.active_window_ids.erase(window_id)
	inst.active_window_occurrences.erase(window_id)

	# Ref-counted снятие хитбоксов: закрываем Hitbox ТОЛЬКО когда у него не осталось других активных окон (§28)!
	for hbid in inst.active_hitbox_owners.keys().duplicate():
		var owners: Array = inst.active_hitbox_owners[hbid] as Array
		if owners.has(window_id):
			owners.erase(window_id)
			if owners.is_empty():
				inst.active_hitbox_owners.erase(hbid)
				inst.active_hitbox_ids.erase(hbid)
			else:
				inst.active_hitbox_owners[hbid] = owners
				inst.active_hitbox_ids[hbid] = String(owners[owners.size() - 1])
	# Fallback для ручной правки active_hitbox_ids (обратная совместимость)
	for hbid in inst.active_hitbox_ids.keys().duplicate():
		if not inst.active_hitbox_owners.has(hbid) and String(inst.active_hitbox_ids[hbid]) == window_id:
			inst.active_hitbox_ids.erase(hbid)

	# Освобождаем все теги окна ДО отправки сигнала attack_window_closed!
	var asc := get_ability_system()
	if inst.window_tag_handles.has(window_id):
		var hs: Array = inst.window_tag_handles[window_id] as Array
		inst.window_tag_handles.erase(window_id)
		if asc != null and is_instance_valid(asc) and not hs.is_empty():
			asc.tags.remove_tag_handles(hs)

	if was_event_driven or event_norm_time >= 0.0:
		var ev_t_in_tick: float = float(event_geom_info.get("event_time_in_tick", -1.0))
		var norm_t: float = event_norm_time if event_norm_time >= 0.0 else (
			clampf(ev_t_in_tick / _current_tick_gp_dt, 0.0, 1.0) if (ev_t_in_tick >= 0.0 and _current_tick_gp_dt > 0.00001) else 1.0
		)
		inst.record_window_transition(
			window_id, occ_id, "CLOSE", combat_time.get_combat_tick(),
			ev_t_in_tick, norm_t,
			String(event_geom_info.get("source", "unavailable")),
			bool(event_geom_info.get("valid", false)),
			event_geom_info.get("pose", {}) as Dictionary
		)

	_add_tick_trace(maxf(0.0, event_norm_time) * _current_tick_gp_dt if event_norm_time >= 0.0 else _current_tick_gp_dt, "window_closed", "Window '%s' #%d (atk=%d)" % [window_id, occ_id, attack_instance_id])
	if win != null:
		attack_window_closed.emit(inst, win)
	return true


func _get_window_hitbox_ids(def: PFAttackDefinition, win: PFAttackWindow) -> Array[String]:
	var ids: Array[String] = []
	if def == null or win == null:
		return ids
	if win.associated_hitbox_ids.is_empty():
		for hb in def.hitboxes:
			if hb != null and (hb.activation_window_id == "" or hb.activation_window_id == win.window_id):
				if not ids.has(hb.hitbox_id):
					ids.append(hb.hitbox_id)
	else:
		for hbid in win.associated_hitbox_ids:
			var s := String(hbid)
			if not ids.has(s):
				ids.append(s)
	return ids


# ============================================================================== ВНУТРЕННИЙ ЖИЗНЕННЫЙ ЦИКЛ АТАКИ (§§26-29, 52)
func _begin_attack_from_ability(
	attack_def: PFAttackDefinition,
	ability_inst: PFAbilityInstance,
	gctx: PFGameplayContext,
	anim_playback_id: int,
	anim_supports_instance_id: bool = false
) -> PFAttackInstance:
	var asc := get_ability_system()
	var owner_n := get_owner_actor()
	var atk_id: int = _next_attack_instance_id
	_next_attack_instance_id += 1
	var owner_iid: int = owner_n.get_instance_id() if (owner_n != null and is_instance_valid(owner_n)) else get_instance_id()
	var gen: int = _owner_token_generation
	_owner_token_generation += 1

	var inst := PFAttackInstance.new()
	inst.attack_instance_id = atk_id
	inst.ability_activation_id = ability_inst.activation_id if ability_inst != null else 0
	inst.animation_playback_instance_id = anim_playback_id
	inst.has_registered_playback_instance = anim_supports_instance_id and anim_playback_id > 0
	inst.owner_token = PFCombatMovementAdapter.make_owner_token("attack", atk_id, owner_iid, gen)
	inst.definition = attack_def
	inst.ability_instance = ability_inst
	inst.committed = ability_inst.committed if ability_inst != null else false
	inst.start_time = combat_time.get_gameplay_time()
	inst.created_on_tick = combat_time.get_combat_tick()
	inst.created_mid_tick = _in_combat_tick
	inst.creation_remainder_dt = 0.0 if _in_combat_tick else -1.0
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

	# КРИТИЧНО (§26): привязываем `attack_instance_id` и регистрируем экземпляр ДО ЛЮБЫХ внешних событий/сигналов!
	_active_attacks[atk_id] = inst
	_active_attack_order.append(atk_id)
	if ability_inst != null:
		ability_inst.set_runtime_var("attack_instance_id", atk_id)

	# Захватываем начальную геометрию хитбоксов до любых внешних обработчиков
	_snapshot_hitbox_geometries(inst)

	# Блокировки движения/направления и pose overrides с составным owner_token (`attack:<id>:<actor>:<gen>`, §27)
	if attack_def.lock_movement_during_attack:
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.MOVEMENT_LOCK, inst.owner_token, Vector2.ZERO, attack_def.get_total_duration(), 20)
		if inst._cleaned_up or not _active_attacks.has(atk_id):
			return inst
	if attack_def.attack_movement_velocity.length() > 0.01:
		var mv := _orient_combat_velocity(attack_def.attack_movement_velocity)
		movement_adapter.issue_command(PFCombatMovementAdapter.CommandKind.ATTACK_MOVEMENT, inst.owner_token, mv, attack_def.startup_duration + attack_def.active_duration, 20)
		if inst._cleaned_up or not _active_attacks.has(atk_id):
			return inst
	if attack_def.ik_weight_override >= 0.0 and animation_adapter != null:
		animation_adapter.push_pose_override(inst.owner_token, {"ik_master_weight": attack_def.ik_weight_override})

	_add_tick_trace(0.0, "attack_started", "Attack #%d '%s' (mid_tick=%s)" % [atk_id, attack_def.attack_id, str(inst.created_mid_tick)])

	# Событие начала атаки и опциональный Swing Cue (проверяем выживаемость после каждого внешнего вызова! §26)
	if asc != null:
		asc.send_gameplay_event("event.combat.attack.started", 1.0, inst.get_debug_dict(), inst.combat_context.sync_to_gameplay_context())
		if inst._cleaned_up or not _active_attacks.has(atk_id):
			return inst
		if attack_def.swing_cue_tag != "":
			asc.execute_gameplay_cue(attack_def.swing_cue_tag, inst.combat_context.gameplay_context)
			if inst._cleaned_up or not _active_attacks.has(atk_id):
				return inst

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
	inst.pending_natural_completion = false
	inst.pending_animation_complete = false

	# 1. Закрываем ВСЕ открытые окна, хитбоксы и теги окон ДО отправки событий!
	for wid in inst.active_window_ids.keys().duplicate():
		close_attack_window(attack_instance_id, String(wid))
	# Гарантированно подчищаем любые остаточные tag handles на случай частичного открытия
	var asc := get_ability_system()
	if asc != null and is_instance_valid(asc) and not inst.window_tag_handles.is_empty():
		for wk in inst.window_tag_handles.keys().duplicate():
			var hs: Array = inst.window_tag_handles[wk] as Array
			if not hs.is_empty():
				asc.tags.remove_tag_handles(hs)
		inst.window_tag_handles.clear()
	inst.active_hitbox_ids.clear()
	inst.active_hitbox_owners.clear()

	# 2. Освобождаем команды движения и pose overrides строго по составному `owner_token` (§27)!
	movement_adapter.cancel_for_owner(inst.owner_token)
	if animation_adapter != null:
		animation_adapter.pop_pose_override(inst.owner_token)

	var old_p: PFAttackInstance.Phase = inst.current_phase
	inst.previous_phase = old_p
	inst.current_phase = terminal_phase
	inst.cancellation_reason = reason

	_active_attacks.erase(attack_instance_id)
	_active_attack_order.erase(attack_instance_id)

	var snap: Dictionary = inst.get_debug_dict()
	_attack_history.append(snap)
	while _attack_history.size() > MAX_ATTACK_HISTORY:
		_attack_history.pop_front()

	var was_interrupted: bool = (terminal_phase == PFAttackInstance.Phase.INTERRUPTED)
	combo_controller.notify_attack_ended(combat_time.get_gameplay_time(), was_interrupted)
	_add_tick_trace(_current_tick_gp_dt, "attack_ended", "Attack #%d -> %s (%s)" % [attack_instance_id, inst.get_phase_name(), reason])

	if asc != null and is_instance_valid(asc):
		var ev_tag: String = "event.combat.attack.completed" if terminal_phase == PFAttackInstance.Phase.COMPLETED else "event.combat.attack.cancelled"
		asc.send_gameplay_event(ev_tag, float(inst.hit_count), snap, inst.combat_context.gameplay_context if inst.combat_context != null else null)
		if inst.ability_instance != null and inst.ability_instance.is_active():
			var ab_state := PFAbilityInstance.State.ENDED if terminal_phase == PFAttackInstance.Phase.COMPLETED else (
				PFAbilityInstance.State.INTERRUPTED if was_interrupted else PFAbilityInstance.State.CANCELLED
			)
			asc._finish_ability_instance(inst.ability_instance, ab_state, reason)

	attack_phase_changed.emit(inst, int(old_p), int(terminal_phase))
	attack_ended.emit(inst, reason)


# ============================================================================== ПОФАЗНЫЙ БОЕВОЙ ТИК (ЛОКАЛЬНЫЙ И COORDINATED, §§13-22, 30-35)
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or simulation_mode != CombatSimulationMode.PHYSICS_PROCESS:
		return
	step_combat_tick(delta)


## Фаза 1: шаг времени, захват снимков Hurtbox (если не выполнен координатором), защита, реакции, движение, комбо, ввод.
func begin_combat_tick(
	raw_dt: float,
	skip_hurtbox_capture: bool = false,
	world_tick_start: float = -1.0,
	world_tick: int = -1
) -> Dictionary:
	_tick_start_usec = Time.get_ticks_usec()
	_last_tick_physics_queries = 0
	_last_tick_sweep_samples = 0
	_last_sweep_traces.clear()
	_last_rejected_candidates.clear()
	_last_accepted_candidates.clear()
	_tick_trace_events.clear()

	if raw_dt <= 0.0 or is_nan(raw_dt) or is_inf(raw_dt):
		_current_tick_gp_dt = 0.0
		_current_tick_phys_dt = 0.0
		return {"gameplay_dt": 0.0, "physics_dt": 0.0}

	_in_combat_tick = true
	var tick_start: float = combat_time.get_gameplay_time()
	var td: Dictionary = combat_time.step(raw_dt, world_tick_start, world_tick)
	var gp_dt: float = float(td["gameplay_dt"])
	var phys_dt: float = float(td["physics_dt"])
	_current_tick_start_time = tick_start
	_current_tick_gp_dt = gp_dt
	_current_tick_phys_dt = phys_dt

	# Захватываем снимки собственных Hurtboxes (для Relative Motion Sweep)
	if not skip_hurtbox_capture:
		capture_hurtbox_snapshots(_pending_discontinuity, _pending_discontinuity_reason, combat_time.get_combat_tick())

	if gp_dt <= 0.0:
		_add_tick_trace(0.0, "tick_frozen", "Gameplay frozen (hitstop=%s, paused=%s)" % [str(combat_time.is_hitstop_active()), str(combat_time.is_paused)])
		return td

	# Обновляем защиту (с точным tick_start для истории интервалов [start, end) §§22-23!), реакции, движение, комбо, буфер ввода
	defense_controller.step(gp_dt, tick_start)
	reaction_controller.step(gp_dt)
	movement_adapter.step(phys_dt)
	combo_controller.step(combat_time.get_gameplay_time(), not _active_attack_order.is_empty())
	_process_buffered_inputs()
	return td


## Фаза 2: продвижение активных Attack Instances, реконструкция всех окон (time + multi-transition events) и сбор PFHitRequest!
## НЕ завершает естественно закончившиеся атаки — помечает их `pending_natural_completion`, чтобы финальные попадания разрешились! (§§13-15)
func advance_attacks_and_collect_candidates(external_hurtbox_snapshots: Array = []) -> Array[PFHitRequest]:
	var pending_requests: Array[PFHitRequest] = []
	if _current_tick_gp_dt <= 0.0:
		return pending_requests

	var owner_n := get_owner_actor()
	var space: PhysicsDirectSpaceState2D = owner_n.get_world_2d().direct_space_state if (owner_n != null and is_instance_valid(owner_n) and owner_n.is_inside_tree()) else null
	var has_anim: bool = animation_adapter != null and animation_adapter.has_animation_backend()
	var snap_pool: Array = external_hurtbox_snapshots
	var snap_pool_ready: bool = not external_hurtbox_snapshots.is_empty()
	var move_disc: Dictionary = movement_adapter.consume_discontinuity()
	var explicit_weapon_disc: bool = _pending_discontinuity or bool(move_disc.get("discontinuity", false))
	_pending_discontinuity = false
	_pending_discontinuity_reason = ""
	var cur_tick: int = combat_time.get_combat_tick()

	for aid in _active_attack_order.duplicate():
		if not _active_attacks.has(aid):
			continue
		var inst: PFAttackInstance = _active_attacks[aid] as PFAttackInstance
		if inst == null or inst._cleaned_up or not inst.is_running() or inst.definition == null:
			continue
		if inst.ability_instance != null:
			inst.committed = inst.ability_instance.committed

		var def: PFAttackDefinition = inst.definition
		var eff_dt: float = _current_tick_gp_dt * def.get_effective_time_scale()
		var sub_time_offset_01: float = 0.0
		var sub_time_scale_01: float = 1.0

		# Атака, созданная в середине текущего тика (§52): не «съедает» прошедший dt предыдущего действия!
		if inst.created_mid_tick and inst.created_on_tick == cur_tick:
			inst.created_mid_tick = false
			if inst.creation_remainder_dt >= 0.0:
				eff_dt = inst.creation_remainder_dt * def.get_effective_time_scale()
			else:
				eff_dt = 0.0
			inst.creation_remainder_dt = -1.0
			if eff_dt <= 0.000001:
				_snapshot_hitbox_geometries(inst)
				continue

		# Фаза CHARGING с точным остатком времени при авто-выпуске (§53)
		if inst.current_phase == PFAttackInstance.Phase.CHARGING:
			var prev_ch: float = inst.charge_elapsed
			var next_ch: float = prev_ch + eff_dt
			if def.max_charge_sec > 0.001 and next_ch >= def.max_charge_sec:
				var consumed_ch: float = maxf(0.0, def.max_charge_sec - prev_ch)
				var rem_dt: float = maxf(0.0, eff_dt - consumed_ch)
				inst.charge_elapsed = def.max_charge_sec
				if not release_charged_attack(aid) or inst._cleaned_up or not _active_attacks.has(aid):
					continue
				if eff_dt > 0.000001:
					sub_time_offset_01 = clampf(consumed_ch / eff_dt, 0.0, 1.0)
					sub_time_scale_01 = clampf(1.0 - sub_time_offset_01, 0.0, 1.0)
				eff_dt = rem_dt
				if eff_dt <= 0.000001:
					_snapshot_hitbox_geometries(inst)
					continue
			else:
				inst.charge_elapsed = next_ch
				_snapshot_hitbox_geometries(inst)
				continue

		inst.previous_elapsed_time = inst.elapsed_time
		inst.elapsed_time += eff_dt

		# Обновляем фазу атаки (STARTUP -> ACTIVE -> RECOVERY -> pending COMPLETED)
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
			if inst._cleaned_up or not _active_attacks.has(aid):
				continue

		# EXPLICIT_TASK commit policy при входе в ACTIVE (или пересечении активной фазы в короткой атаке!)
		var asc_for_commit := get_ability_system()
		if asc_for_commit != null and (new_phase == PFAttackInstance.Phase.ACTIVE or new_phase == PFAttackInstance.Phase.RECOVERY or new_phase == PFAttackInstance.Phase.COMPLETED) \
		and inst.ability_instance != null and not inst.ability_instance.committed \
		and inst.ability_instance.definition != null and inst.ability_instance.definition.commit_policy == PFGameplayAbility.CommitPolicy.EXPLICIT_TASK:
			var cr_act: PFActivationResult = asc_for_commit.commit_ability_instance_ex(inst.ability_instance)
			if not cr_act.success:
				cancel_attack(aid, "active_commit_failed:" + cr_act.get_reason_name())
				continue
			inst.committed = true

		# 2a. Обрабатываем ВСЕ окна (time-driven + multi-transition animation-event-driven! §§13-18)
		var crossed_hitbox_windows: Array[Dictionary] = []
		var aborted_mid_window: bool = false
		for w in def.get_effective_windows():
			if w == null:
				continue
			if inst._cleaned_up or not _active_attacks.has(aid):
				aborted_mid_window = true
				break
			if w.is_time_authoritative(has_anim):
				var sub: Dictionary = w.compute_active_subinterval(inst.previous_elapsed_time, inst.elapsed_time)
				if bool(sub["crossed"]):
					if not inst.is_window_open(w.window_id):
						if not open_attack_window(aid, w.window_id, false):
							if inst._cleaned_up or not _active_attacks.has(aid):
								aborted_mid_window = true
								break
							continue
					var occ_id: int = inst.get_window_occurrence_id(w.window_id)
					if w.is_hitbox_window():
						var map_t0: float = clampf(sub_time_offset_01 + float(sub["t0"]) * sub_time_scale_01, 0.0, 1.0)
						var map_t1: float = clampf(sub_time_offset_01 + float(sub["t1"]) * sub_time_scale_01, map_t0, 1.0)
						crossed_hitbox_windows.append({
							"window": w,
							"t0": map_t0,
							"t1": map_t1,
							"occurrence_id": occ_id,
							"intermediate_poses": [],
						})
					if not bool(sub["still_open"]):
						close_attack_window(aid, w.window_id)
						if inst._cleaned_up or not _active_attacks.has(aid):
							aborted_mid_window = true
							break
				elif inst.is_window_open(w.window_id):
					close_attack_window(aid, w.window_id)
					if inst._cleaned_up or not _active_attacks.has(aid):
						aborted_mid_window = true
						break
			elif w.is_hitbox_window():
				# Реконструируем ВСЕ [t0, t1] интервалы event-driven окна из журнала переходов (§§16-18)!
				var ev_intervals: Array[Dictionary] = _reconstruct_event_window_intervals(inst, w, _current_tick_gp_dt)
				for seg_iv in ev_intervals:
					crossed_hitbox_windows.append(seg_iv)

		if aborted_mid_window or inst._cleaned_up or not _active_attacks.has(aid):
			continue

		# 2b. Проверяем все активные / пересечённые Hitboxes (Swept + Relative Motion + Discrete)
		if space != null and not crossed_hitbox_windows.is_empty():
			# Лениво собираем локальные снимки Hurtbox только если у атаки есть активные swept-хитбоксы (экономия на 100 акторах!)
			if not snap_pool_ready and not force_discrete_hitboxes:
				var needs_swept_snaps: bool = false
				for hb_chk in def.hitboxes:
					if hb_chk != null and hb_chk.enable_swept_detection:
						needs_swept_snaps = true
						break
				if needs_swept_snaps:
					snap_pool = _gather_local_hurtbox_snapshots()
					snap_pool_ready = true
			var hit_cands: Array[PFHitCandidate] = _collect_attack_hit_candidates(inst, space, crossed_hitbox_windows, snap_pool, explicit_weapon_disc)
			if not hit_cands.is_empty():
				var src_key: String = get_stable_actor_key()
				for hc in hit_cands:
					hc.attack_priority = def.priority
					hc.source_stable_id = src_key
				var sorted_c: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
					PFHitResolver.sort_candidates_deterministic(hit_cands, def.priority),
					def.allow_multi_hurtbox_hits_same_target,
					def.hit_repeat_policy
				)
				for c in sorted_c:
					_last_accepted_candidates.append(c.get_debug_dict())
					pending_requests.append(_build_hit_request_for_candidate(inst, c))

		# Обновляем сохранённую геометрию для следующего тика
		_snapshot_hitbox_geometries(inst)

		# Помечаем естественное завершение ОТЛОЖЕННЫМ, чтобы попадания этого тика разрешились до `_end_attack_instance` (§13)!
		if new_phase == PFAttackInstance.Phase.COMPLETED or inst.pending_animation_complete:
			inst.pending_natural_completion = true
			if inst.natural_completion_reason == "":
				inst.natural_completion_reason = "animation_completed" if inst.pending_animation_complete else "completed"

	return pending_requests


## Фаза 3 (локальная) — разрешение массива PFHitRequest данного компонента (координатор разрешает объединённый список всех акторов).
func resolve_pending_requests(pending_requests: Array[PFHitRequest]) -> void:
	for req in pending_requests:
		if req == null:
			continue
		var asc_alive := get_ability_system()
		if asc_alive != null and asc_alive.has_tag("state.dead"):
			break
		if req.attack_instance != null and req.attack_instance.is_terminated() and not req.allow_natural_completion_grace:
			continue
		var hres: PFHitResult = PFHitResolver.resolve_hit(req)
		_last_hit_result = hres
		if not hres.is_accepted_hit() and not hres.is_defended() and hres.rejection_code != "":
			_add_tick_trace(hres.estimated_contact_time - _current_tick_start_time, "hit_rejected", "Code=%s (%s)" % [hres.rejection_code, hres.failure_reason])


## Фаза 4: пост-разрешение буфера ввода (Hit Confirm!), финализация естественно завершённых атак, очистка снарядов и Frame Inspector.
func finalize_combat_tick() -> void:
	# 1. Буферизованные команды (теперь учитывают Hit Confirm / Block Confirm, полученные в Фазе 3!)
	if _current_tick_gp_dt > 0.0:
		_process_buffered_inputs()

	# 2. Завершаем естественно дошедшие до конца атаки (если они ещё не были отменены/прерваны в Фазе 3!) (§§13-15, 20)
	for aid in _active_attack_order.duplicate():
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst != null and not inst._cleaned_up and inst.pending_natural_completion:
			var end_reason: String = inst.natural_completion_reason if inst.natural_completion_reason != "" else "completed"
			_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, end_reason)

	# 3. Пруним удалённые снаряды
	for i in range(_active_projectiles.size() - 1, -1, -1):
		var p: PFProjectile2D = _active_projectiles[i]
		if p == null or not is_instance_valid(p) or p.is_despawned:
			_active_projectiles.remove_at(i)

	_in_combat_tick = false
	_last_tick_cpu_usec = Time.get_ticks_usec() - _tick_start_usec

	# 4. Записываем снимок в Frame Inspector (если включён, §66)
	if enable_frame_inspector:
		frame_inspector.record_frame(get_combat_snapshot())


## Полный локальный боевой тик одного актора (автономный режим без PFCombatCoordinator2D).
func step_combat_tick(raw_dt: float) -> void:
	if raw_dt <= 0.0 or is_nan(raw_dt) or is_inf(raw_dt):
		return
	var td: Dictionary = begin_combat_tick(raw_dt, false)
	if float(td.get("gameplay_dt", 0.0)) <= 0.0:
		_in_combat_tick = false
		_last_tick_cpu_usec = Time.get_ticks_usec() - _tick_start_usec
		if enable_frame_inspector:
			frame_inspector.record_frame(get_combat_snapshot())
		return
	var pending: Array[PFHitRequest] = advance_attacks_and_collect_candidates([])
	resolve_pending_requests(pending)
	finalize_combat_tick()


## Реконструирует все активные подинтервалы [t0, t1] animation-event-driven окна внутри текущего тика (§§16-18).
## Не сливает два отдельных Open/Close (`[0.20, 0.40]` + `[0.60, 0.80]`) в один `[0.20, 0.80]`!
func _reconstruct_event_window_intervals(inst: PFAttackInstance, win: PFAttackWindow, gp_dt: float) -> Array[Dictionary]:
	var intervals: Array[Dictionary] = []
	var unconsumed: Array[Dictionary] = []
	for tr in inst.window_transitions:
		if String(tr.get("window_id", "")) == win.window_id and not bool(tr.get("consumed_by_tick", false)):
			unconsumed.append(tr)
			tr["consumed_by_tick"] = true

	if unconsumed.is_empty():
		if inst.is_window_open(win.window_id):
			intervals.append({
				"window": win,
				"t0": 0.0,
				"t1": 1.0,
				"occurrence_id": inst.get_window_occurrence_id(win.window_id),
				"intermediate_poses": [],
			})
		return intervals

	unconsumed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("event_sequence", 0)) < int(b.get("event_sequence", 0))
	)

	var is_open: bool = false
	var cur_t0: float = 0.0
	var cur_occ: int = 0
	var cur_poses: Array[Dictionary] = []

	for idx in unconsumed.size():
		var tr: Dictionary = unconsumed[idx]
		var ttype: String = String(tr.get("transition_type", ""))
		var norm_t: float = float(tr.get("normalized_event_time", 0.0))
		var ev_t_sec: float = float(tr.get("event_time_in_tick", -1.0))
		if ev_t_sec >= 0.0 and gp_dt > 0.00001 and (norm_t <= 0.00001 or norm_t >= 0.99999):
			norm_t = clampf(ev_t_sec / gp_dt, 0.0, 1.0)
		norm_t = clampf(norm_t, 0.0, 1.0)
		var occ: int = int(tr.get("window_occurrence_id", 0))
		var g_valid: bool = bool(tr.get("event_geometry_validity", false))
		var g_pose: Dictionary = tr.get("event_geometry_pose", {}) as Dictionary

		if idx == 0 and ttype == "CLOSE":
			# Окно было открыто на предыдущем тике и закрылось в этом тике!
			is_open = true
			cur_t0 = 0.0
			cur_occ = occ
			cur_poses = []

		if ttype == "OPEN":
			if is_open:
				# Закрываем предыдущий непарный интервал (защитная ветка)
				intervals.append({
					"window": win,
					"t0": cur_t0,
					"t1": maxf(cur_t0, norm_t),
					"occurrence_id": cur_occ,
					"intermediate_poses": cur_poses.duplicate(),
				})
			is_open = true
			cur_t0 = norm_t
			cur_occ = occ
			cur_poses = []
			if g_valid and not g_pose.is_empty():
				cur_poses.append({"t": norm_t, "pose": g_pose})
		elif ttype == "CLOSE":
			if is_open:
				if g_valid and not g_pose.is_empty():
					cur_poses.append({"t": norm_t, "pose": g_pose})
				intervals.append({
					"window": win,
					"t0": cur_t0,
					"t1": maxf(cur_t0, norm_t),
					"occurrence_id": cur_occ if cur_occ > 0 else occ,
					"intermediate_poses": cur_poses.duplicate(),
				})
				is_open = false
				cur_poses = []

	if is_open:
		intervals.append({
			"window": win,
			"t0": cur_t0,
			"t1": 1.0,
			"occurrence_id": cur_occ,
			"intermediate_poses": cur_poses.duplicate(),
		})
	return intervals


func _extract_hitbox_intermediate_poses(raw_poses: Array, hitbox_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rp_v in raw_poses:
		var rp := rp_v as Dictionary
		var t_val: float = float(rp.get("t", 0.0))
		var pose_d: Dictionary = rp.get("pose", {}) as Dictionary
		if pose_d.has("hitboxes") and (pose_d["hitboxes"] as Dictionary).has(hitbox_id):
			var seg_d: Dictionary = (pose_d["hitboxes"] as Dictionary)[hitbox_id] as Dictionary
			if seg_d.has("start") and seg_d.has("end"):
				out.append({"t": t_val, "start": seg_d["start"], "end": seg_d["end"]})
		elif pose_d.has("start") and pose_d.has("end"):
			out.append({"t": t_val, "start": pose_d["start"], "end": pose_d["end"]})
	return out


func _collect_attack_hit_candidates(
	inst: PFAttackInstance,
	space: PhysicsDirectSpaceState2D,
	crossed_windows: Array[Dictionary],
	hurtbox_snapshots: Array,
	explicit_discontinuity: bool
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
		var occ_id: int = int(cw.get("occurrence_id", inst.get_window_occurrence_id(win.window_id)))
		var raw_poses: Array = cw.get("intermediate_poses", []) as Array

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
			var fvec: Vector2 = get_facing_direction() if projection_mode == 1 else Vector2.ZERO
			var cur_xf: Dictionary = PFHitbox2D.compute_world_transform(hb, owner_n, animation_adapter, fsign, fvec)
			var rej_local: Array[PFHitCandidate] = []

			# Поддерживаем непрерывный swept + relative motion для Segment, Swept Socket Pair, Procedural Limb,
			# а также Circle и Capsule хитбоксов при включённом enable_swept_detection!
			var has_seg_endpoints: bool = cur_xf.has("start") and cur_xf.has("end")
			var synth_a: Vector2 = Vector2.ZERO
			var synth_b: Vector2 = Vector2.ZERO
			var can_synth_capsule: bool = false
			if not has_seg_endpoints and hb.enable_swept_detection and not force_discrete_hitboxes:
				if hb.shape_type == PFHitboxDefinition.ShapeType.CIRCLE and cur_xf.has("center"):
					synth_a = cur_xf["center"] as Vector2
					synth_b = synth_a
					can_synth_capsule = true
				elif hb.shape_type == PFHitboxDefinition.ShapeType.CAPSULE and cur_xf.has("transform"):
					var xf_c: Transform2D = cur_xf["transform"] as Transform2D
					var hseg: float = maxf(0.0, (hb.capsule_height_px - hb.radius_px * 2.0) * 0.5)
					synth_a = xf_c * Vector2(0.0, -hseg)
					synth_b = xf_c * Vector2(0.0, hseg)
					can_synth_capsule = true

			var use_swept: bool = (
				hb.enable_swept_detection
				and not force_discrete_hitboxes
				and (
					has_seg_endpoints
					and (
						hb.attachment_mode == PFHitboxDefinition.AttachmentMode.SWEPT_SOCKET_PAIR
						or hb.attachment_mode == PFHitboxDefinition.AttachmentMode.PROCEDURAL_LIMB
						or hb.shape_type == PFHitboxDefinition.ShapeType.SEGMENT
					)
					or can_synth_capsule
				)
			)

			if use_swept:
				var curr_a: Vector2 = (cur_xf["start"] as Vector2) if has_seg_endpoints else synth_a
				var curr_b: Vector2 = (cur_xf["end"] as Vector2) if has_seg_endpoints else synth_b
				var prev_rec: Dictionary = inst.prev_hitbox_geometry.get(hb.hitbox_id, {}) as Dictionary
				var prev_a: Vector2 = prev_rec.get("start", curr_a) as Vector2
				var prev_b: Vector2 = prev_rec.get("end", curr_b) as Vector2
				var prev_facing: float = float(prev_rec.get("facing", fsign))
				var prev_fk: String = String(prev_rec.get("frame_key", cur_frame_key))
				var flipped: bool = (prev_facing * fsign) < 0.0
				var swapped: bool = (prev_fk != cur_frame_key)
				var inter_poses: Array[Dictionary] = _extract_hitbox_intermediate_poses(raw_poses, hb.hitbox_id)

				var sw: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
					space, hb, prev_a, prev_b, curr_a, curr_b, t0, t1,
					owner_n, asc, win.window_id, String(cur_xf.get("source", "logical_pose")),
					force_discrete_hitboxes, hb.radius_px, "", "", -999999, -1.0,
					flipped, swapped, hurtbox_snapshots, inter_poses, explicit_discontinuity, occ_id
				)
				var tr: Dictionary = sw["trace"] as Dictionary
				_record_sweep_trace(tr)
				_last_tick_sweep_samples += int(tr.get("sample_count", 0))
				_last_tick_physics_queries += int(tr.get("sample_count", 0)) + 1
				for c in (sw["candidates"] as Array):
					var hc_s := c as PFHitCandidate
					if hc_s.window_occurrence_id <= 0:
						hc_s.window_occurrence_id = occ_id
					all_cands.append(hc_s)
				for rc in (sw["rejected"] as Array):
					_last_rejected_candidates.append((rc as PFHitCandidate).get_debug_dict())

				# Multi-Segment Attacks (копьё, хлыст, хвост, цепь — без отдельных Ability Instances!)
				for seg_i in hb.extra_segments.size():
					var es: Dictionary = hb.extra_segments[seg_i]
					var s_id: String = String(es.get("hitbox_id", "%s_seg_%d" % [hb.hitbox_id, seg_i]))
					var s0_info: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_start", "")), hb.geometry_source_policy) if animation_adapter != null else {"valid": false}
					var s1_info: Dictionary = animation_adapter.get_logical_socket_world(String(es.get("socket_end", "")), hb.geometry_source_policy) if animation_adapter != null else {"valid": false}
					if bool(s0_info.get("valid", false)) and bool(s1_info.get("valid", false)):
						var ea1: Vector2 = s0_info["position"] as Vector2
						var eb1: Vector2 = s1_info["position"] as Vector2
						var eprev: Dictionary = inst.prev_hitbox_geometry.get(s_id, {}) as Dictionary
						var e_inter: Array[Dictionary] = _extract_hitbox_intermediate_poses(raw_poses, s_id)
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
							flipped, swapped, hurtbox_snapshots, e_inter, explicit_discontinuity, occ_id
						)
						var tr_e: Dictionary = sw_e["trace"] as Dictionary
						_record_sweep_trace(tr_e)
						_last_tick_sweep_samples += int(tr_e.get("sample_count", 0))
						_last_tick_physics_queries += int(tr_e.get("sample_count", 0)) + 1
						for ce in (sw_e["candidates"] as Array):
							var hce := ce as PFHitCandidate
							if hce.window_occurrence_id <= 0:
								hce.window_occurrence_id = occ_id
							all_cands.append(hce)
			else:
				# Дискретная проверка формы (Rectangle / Polygon / Static / forced_discrete)
				var sh: Shape2D = hb.build_godot_shape(float(cur_xf.get("seg_len", -1.0)))
				_last_tick_physics_queries += 1
				var acc_lbl: String = "discrete_single_pose_fallback" if force_discrete_hitboxes else "exact_discrete"
				var cands_d: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(
					space, sh, cur_xf["transform"] as Transform2D, hb, owner_n, asc,
					cur_xf.get("direction", get_facing_direction()) as Vector2,
					win.window_id, t1, String(cur_xf.get("source", "attached_local")),
					acc_lbl, 1, 0.0, rej_local
				)
				if cur_xf.has("start") and cur_xf.has("end"):
					_record_sweep_trace({
						"hitbox_id": hb.hitbox_id,
						"prev_start": cur_xf["start"], "prev_end": cur_xf["end"],
						"curr_start": cur_xf["start"], "curr_end": cur_xf["end"],
						"broad_aabb": PFSweptHitbox2D.compute_broad_phase_aabb(cur_xf["start"] as Vector2, cur_xf["end"] as Vector2, cur_xf["start"] as Vector2, cur_xf["end"] as Vector2, hb.radius_px),
						"broad_skipped": false,
						"samples": [{"start": cur_xf["start"], "end": cur_xf["end"], "t": t1}],
						"sample_count": 1, "planned_steps": 1,
						"requested_intervals": 0, "actual_intervals": 0, "sampling_budget": maxi(1, hb.max_sweep_substeps),
						"radius": hb.radius_px, "accuracy": acc_lbl,
						"error_px": 0.0, "guaranteed_error_bound_px": 0.0 if not force_discrete_hitboxes else -1.0,
						"sampling_error_within_tolerance": not force_discrete_hitboxes,
						"guaranteed_coverage": not force_discrete_hitboxes,
						"sub_t0": t0, "sub_t1": t1,
					})
				for c in cands_d:
					c.window_occurrence_id = occ_id
					c.guaranteed_error_bound_px = 0.0 if not force_discrete_hitboxes else -1.0
					c.sampling_error_within_tolerance = not force_discrete_hitboxes
					c.guaranteed_coverage = not force_discrete_hitboxes
					all_cands.append(c)
				for rc in rej_local:
					_last_rejected_candidates.append(rc.get_debug_dict())

	return all_cands


func _snapshot_hitbox_geometries(inst: PFAttackInstance) -> void:
	if inst == null or inst.definition == null:
		return
	var owner_n := get_owner_actor()
	var fsign: float = get_facing_sign()
	var fvec: Vector2 = get_facing_direction() if projection_mode == 1 else Vector2.ZERO
	var fk: String = animation_adapter.get_current_frame_key() if animation_adapter != null else "static"
	for hb in inst.definition.hitboxes:
		if hb == null:
			continue
		var xf: Dictionary = PFHitbox2D.compute_world_transform(hb, owner_n, animation_adapter, fsign, fvec)
		if xf.has("start") and xf.has("end"):
			inst.prev_hitbox_geometry[hb.hitbox_id] = {
				"start": xf["start"],
				"end": xf["end"],
				"facing": fsign,
				"frame_key": fk,
			}
		elif hb.shape_type == PFHitboxDefinition.ShapeType.CIRCLE and xf.has("center"):
			inst.prev_hitbox_geometry[hb.hitbox_id] = {
				"start": xf["center"],
				"end": xf["center"],
				"facing": fsign,
				"frame_key": fk,
			}
		elif hb.shape_type == PFHitboxDefinition.ShapeType.CAPSULE and xf.has("transform"):
			var xfc: Transform2D = xf["transform"] as Transform2D
			var hseg: float = maxf(0.0, (hb.capsule_height_px - hb.radius_px * 2.0) * 0.5)
			inst.prev_hitbox_geometry[hb.hitbox_id] = {
				"start": xfc * Vector2(0.0, -hseg),
				"end": xfc * Vector2(0.0, hseg),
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
	req.window_occurrence_id = cand.window_occurrence_id
	req.attack_priority = inst.definition.priority
	req.source_stable_id = get_stable_actor_key()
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
	var cur_combat_tick: int = combat_time.get_combat_tick()
	req.simulation_tick = cur_combat_tick

	# Точное разделение мирового и локальных доменов времени контакта (§3.1, §21)!
	# - `source_local_gameplay_time`: в локальных часах атакующего
	# - `world_contact_fraction` / `world_contact_time`: в едином мировом домене тика (с учётом частичного Hit Stop!)
	# - `target_local_gameplay_time`: проекция `world_contact_fraction` в локальные часы ЗАЩИТНИКА (для Defense Window History!)
	var local_frac: float = clampf(cand.contact_time_01, 0.0, 1.0)
	var tick_end_t: float = _current_tick_start_time + _current_tick_gp_dt
	var src_local_t: float = _current_tick_start_time + _current_tick_gp_dt * local_frac
	var world_frac: float = combat_time.local_fraction_to_world_fraction(local_frac)
	var world_ct: float = combat_time.world_fraction_to_world_time(world_frac)

	req.tick_start_time = _current_tick_start_time
	req.tick_duration = _current_tick_gp_dt
	req.contact_time_01 = local_frac
	req.detection_time = tick_end_t
	req.estimated_contact_time = src_local_t
	req.resolution_time = tick_end_t
	req.event_time = src_local_t
	req.world_simulation_tick = combat_time.get_last_world_tick()
	req.world_contact_fraction = world_frac
	req.world_contact_time = world_ct
	req.has_world_contact_time = true
	req.compute_world_contact_quantized_key()
	req.source_local_gameplay_time = src_local_t

	if cand.target_combat is PFCombatComponent and is_instance_valid(cand.target_combat):
		var tcc := cand.target_combat as PFCombatComponent
		req.target_local_gameplay_time = tcc.combat_time.world_fraction_to_local_time(world_frac)
		req.has_target_local_gameplay_time = true
	else:
		req.target_local_gameplay_time = src_local_t
		req.has_target_local_gameplay_time = false

	if cand.sweep_sample_count > 1:
		req.contact_time_accuracy = "swept_interpolated"
	elif cand.contact_time_01 < 0.9999:
		req.contact_time_accuracy = "subinterval_interpolated"
	else:
		req.contact_time_accuracy = "discrete_tick_end"
	req.valid_until_tick = cur_combat_tick
	req.allow_natural_completion_grace = true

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


# ============================================================================== БУФЕР ВВОДА, КОМБО И БЕЗОПАСНАЯ ЗАМЕНА ДЕЙСТВИЯ (§§50-51)
func _process_buffered_inputs() -> void:
	var asc := get_ability_system()
	if asc == null or asc.has_tag("state.dead"):
		return
	var now: float = combat_time.get_gameplay_time()
	var cmds: Array[Dictionary] = input_buffer.get_candidate_commands(now)
	if cmds.is_empty():
		return

	for cmd in cmds:
		var cid: int = int(cmd["command_id"])
		# Реентрантная защита (§51): переводим команду AVAILABLE -> PROCESSING ДО любых активаций!
		if not input_buffer.begin_processing(cid):
			continue

		var aid: String = String(cmd["action_id"])
		var dir: Vector2 = cmd.get("direction", get_facing_direction()) as Vector2
		var active_atk: PFAttackInstance = get_primary_active_attack()
		var executed: bool = false

		if aid == "defense.dodge":
			var can_c: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.dodge"]), asc)
			if bool(can_c["allowed"]):
				var dodge_ab_id: String = "combat_dodge" if asc.has_ability("combat_dodge") else ("dash" if asc.has_ability("dash") else "")
				if dodge_ab_id != "":
					# Проверяем Stamina/Cooldown/Tags ДО отмены текущей атаки! (§50)
					var pre_d: PFActivationResult = asc.can_activate_ability_replacing(dodge_ab_id, active_atk.ability_activation_id if (active_atk != null and active_atk.is_running()) else 0)
					if pre_d.success:
						if active_atk != null and active_atk.is_running():
							cancel_attack(active_atk.attack_instance_id, "cancelled_by_dodge")
						executed = asc.try_activate_ability(dodge_ab_id).success
				else:
					if defense_controller.dodge_phase == PFDefenseController.DodgePhase.IDLE and not asc.has_tag("state.stunned"):
						if active_atk != null and active_atk.is_running():
							cancel_attack(active_atk.attack_instance_id, "cancelled_by_dodge")
						executed = defense_controller.start_dodge(dir)
		elif aid == "defense.parry":
			var can_p: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.parry"]), asc)
			if bool(can_p["allowed"]):
				if asc.has_ability("combat_parry"):
					var pre_p: PFActivationResult = asc.can_activate_ability_replacing("combat_parry", active_atk.ability_activation_id if (active_atk != null and active_atk.is_running()) else 0)
					if pre_p.success:
						if active_atk != null and active_atk.is_running():
							cancel_attack(active_atk.attack_instance_id, "cancelled_by_parry")
						executed = asc.try_activate_ability("combat_parry").success
				else:
					if defense_controller.parry_phase == PFDefenseController.ParryPhase.IDLE and not asc.has_tag("state.guard_broken") and not asc.has_tag("state.staggered") and not asc.has_tag("state.stunned"):
						if active_atk != null and active_atk.is_running():
							cancel_attack(active_atk.attack_instance_id, "cancelled_by_parry")
						executed = defense_controller.start_parry(dir)
		elif aid == "defense.block":
			if active_atk == null or not active_atk.is_running():
				executed = defense_controller.start_block(dir)
		else:
			var tr: Dictionary = combo_controller.resolve_action_transition(aid, active_atk, asc)
			if not tr.is_empty():
				var r_tr: PFActivationResult = try_start_attack(
					String(tr["attack_id"]), null, String(tr["node_id"]),
					bool(tr.get("is_cycle", false)), bool(tr.get("cancel_current", false))
				)
				executed = r_tr.success
			elif _registered_attacks.has(aid):
				executed = try_start_attack(aid).success
			elif asc.has_ability(aid):
				var can_a: Dictionary = combo_controller.can_cancel_attack_into(active_atk, PackedStringArray(["ability.attack"]), asc)
				if bool(can_a["allowed"]):
					var pre_a: PFActivationResult = asc.can_activate_ability_replacing(aid, active_atk.ability_activation_id if (active_atk != null and active_atk.is_running()) else 0)
					if pre_a.success:
						if active_atk != null and active_atk.is_running():
							cancel_attack(active_atk.attack_instance_id, "cancelled_by:" + aid)
						executed = asc.try_activate_ability(aid).success

		input_buffer.finish_processing(cid, executed)
		if executed:
			return


# ============================================================================== КОЛБЭКИ ЗАЩИТЫ, РЕАКЦИЙ, ПРЕЗЕНТАЦИИ И СОБЫТИЙ
func evaluate_incoming_defense_plan(req: PFHitRequest) -> Dictionary:
	return defense_controller.evaluate_defense_plan(req, get_facing_direction())


func commit_incoming_defense_side_effects(def_plan: Dictionary) -> void:
	defense_controller.commit_defense_side_effects(def_plan)


func evaluate_incoming_defense(req: PFHitRequest) -> Dictionary:
	return defense_controller.evaluate_defense(req, get_facing_direction())


func apply_incoming_hit_reaction(res: PFHitResult, req: PFHitRequest) -> PFHitReactionProfile:
	var prof: PFHitReactionProfile = reaction_controller.apply_hit_reaction(res, req, self, get_facing_direction())
	if prof != null:
		hit_reaction_applied.emit(prof, res)
	return prof


func on_attack_parried(req: PFHitRequest, res: PFHitResult) -> void:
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
		var p_tok: String = movement_adapter.allocate_owner_token("reaction")
		reaction_controller.active_reaction_owner_token = p_tok
		var asc := get_ability_system()
		if asc != null:
			for gt in parry_stag.granted_tags:
				var th: int = asc.tags.add_tag_owned(String(gt), "parry_stagger", "hit_reaction", p_tok)
				if th > 0:
					reaction_controller._reaction_tag_handles.append(th)
		_add_tick_trace(res.estimated_contact_time - _current_tick_start_time, "attack_parried", "Attack #%d parried -> stagger %.2fs" % [req.attack_instance_id, dur])
	var _r: PFHitResult = res


func _on_resolved_hit_as_attacker(res: PFHitResult, req: PFHitRequest) -> void:
	_last_hit_result = res
	_hit_history.append(res.to_dict())
	while _hit_history.size() > MAX_HIT_HISTORY:
		_hit_history.pop_front()
	_add_tick_trace(res.estimated_contact_time - _current_tick_start_time, "hit_resolved", "Target=%s Outcome=%s Dmg=%.1f (HP=%.1f Sh=%.1f)" % [
		res.target_name, res.get_outcome_name(), res.actual_total_damage, res.actual_health_damage, res.actual_shield_damage
	], {"hit_id": res.hit_id, "outcome": res.get_outcome_name(), "contact_time": res.estimated_contact_time})
	hit_resolved.emit(res)
	if OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active():
		var atk_n: Node = get_owner_actor()
		var atk_id_num: int = atk_n.get_instance_id() if (atk_n != null and is_instance_valid(atk_n)) else get_instance_id()
		var atk_path: String = String(atk_n.get_path()) if (atk_n != null and is_instance_valid(atk_n) and atk_n.is_inside_tree()) else String(res.source_name)
		var tgt_n: Node = req.target_actor if (req != null and req.target_actor != null and is_instance_valid(req.target_actor)) else null
		var tgt_id_num: int = tgt_n.get_instance_id() if tgt_n != null else 0
		var tgt_path: String = String(tgt_n.get_path()) if (tgt_n != null and tgt_n.is_inside_tree()) else String(res.target_name)
		EngineDebugger.send_message("pixel_forge:combat_hit", [{
			"hit_id": res.hit_id,
			"attacker": res.source_name, "target": res.target_name, "attack_id": res.attack_id,
			"attacker_instance_id": atk_id_num, "target_instance_id": tgt_id_num,
			"attacker_path": atk_path, "target_path": tgt_path,
			"actor_key": "%d:%s" % [atk_id_num, atk_path],
			"attack_instance_id": res.attack_instance_id,
			"outcome": res.get_outcome_name(), "rejection_code": res.rejection_code,
			"final_damage": res.actual_health_damage, "shield_absorbed": res.actual_shield_damage,
			"poise_damage": res.poise_damage, "world_tick": res.world_simulation_tick,
			"world_contact_time": res.world_contact_time, "geometry_accuracy": res.geometry_accuracy,
			"estimated_error_px": res.estimated_geom_error_px, "guaranteed_coverage": res.guaranteed_coverage,
		}])

	var dp: PFDamageProfile = req.damage_profile
	var prof_id: String = _pick_presentation_profile_id(res, dp)
	var pprof: PFCombatPresentationProfile = presentation_profiles.get(prof_id, null) as PFCombatPresentationProfile
	var asc := get_ability_system()
	var cues_on: bool = PFGameplayCueManager.global_cues_enabled and (asc == null or asc.cue_manager == null or asc.cue_manager.cues_enabled)

	if dp != null and dp.hit_stop_sec > 0.0001 and (res.is_accepted_hit() or res.parried or res.blocked):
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
	_add_tick_trace(res.estimated_contact_time - _current_tick_start_time, "incoming_hit", "From=%s Outcome=%s Dmg=%.1f" % [
		res.source_name, res.get_outcome_name(), res.actual_total_damage
	], {"hit_id": res.hit_id, "outcome": res.get_outcome_name(), "contact_time": res.estimated_contact_time})
	if res.is_defended() or res.guard_broken:
		defense_triggered.emit(res)
	hit_resolved.emit(res)
	if OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active():
		var def_n: Node = get_owner_actor()
		var def_id_num: int = def_n.get_instance_id() if (def_n != null and is_instance_valid(def_n)) else get_instance_id()
		var def_path: String = String(def_n.get_path()) if (def_n != null and is_instance_valid(def_n) and def_n.is_inside_tree()) else String(res.target_name)
		var src_n: Node = req.source_actor if (req != null and req.source_actor != null and is_instance_valid(req.source_actor)) else null
		var src_id_num: int = src_n.get_instance_id() if src_n != null else 0
		var src_path: String = String(src_n.get_path()) if (src_n != null and src_n.is_inside_tree()) else String(res.source_name)
		EngineDebugger.send_message("pixel_forge:combat_hit", [{
			"hit_id": res.hit_id,
			"attacker": res.source_name, "target": res.target_name, "attack_id": res.attack_id,
			"attacker_instance_id": src_id_num, "target_instance_id": def_id_num,
			"attacker_path": src_path, "target_path": def_path,
			"actor_key": "%d:%s" % [def_id_num, def_path],
			"attack_instance_id": res.attack_instance_id,
			"outcome": res.get_outcome_name(), "rejection_code": res.rejection_code,
			"final_damage": res.actual_health_damage, "shield_absorbed": res.actual_shield_damage,
			"poise_damage": res.poise_damage, "world_tick": res.world_simulation_tick,
			"world_contact_time": res.world_contact_time, "geometry_accuracy": res.geometry_accuracy,
			"estimated_error_px": res.estimated_geom_error_px, "guaranteed_coverage": res.guaranteed_coverage,
		}])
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


## Обработка анимационных событий с Hit Stop gating (§57), строгой проверкой Playback Instance ID (§19),
## временной фиксацией переходов (§§16-18) и отложенным завершением атаки (§20)!
func _on_animation_event(event_name: String, playback_instance_id: int, payload: Dictionary) -> void:
	# Hit Stop gating (§57): при замороженном игровом домене анимационные события НЕ открывают игровые окна!
	if combat_time.is_gameplay_frozen():
		_add_tick_trace(0.0, "anim_event_frozen", "Suppressed anim event '%s' during gameplay freeze" % event_name)
		return

	var ev_norm_t: float = float(payload.get("normalized_event_time", payload.get("normalized_tick_time", payload.get("event_time_01", -1.0))))
	var ev_time_in_tick: float = float(payload.get("event_time_in_tick", -1.0))

	for aid in _active_attack_order.duplicate():
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst == null or inst._cleaned_up or not inst.is_running() or inst.definition == null:
			continue

		# Строгое сопоставление Playback Instance ID (§19):
		# Если у атаки зарегистрирован playback_instance_id (>0), чужой ID И ID == 0 СТРОГО отклоняются!
		if inst.has_registered_playback_instance or inst.animation_playback_instance_id > 0:
			if playback_instance_id <= 0 or playback_instance_id != inst.animation_playback_instance_id:
				_add_tick_trace(0.0, "anim_event_rejected", "Code=ANIMATION_INSTANCE_MISMATCH (ev='%s', got=%d, expected=%d)" % [event_name, playback_instance_id, inst.animation_playback_instance_id])
				continue

		var geom_info: Dictionary = _build_event_geometry_info(inst, payload, ev_time_in_tick)
		for w in inst.definition.get_effective_windows():
			if w == null or w.time_source != PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN:
				continue
			if w.open_event_name != "" and event_name == w.open_event_name:
				open_attack_window(aid, w.window_id, true, ev_norm_t, geom_info)
				if inst._cleaned_up or not _active_attacks.has(aid):
					break
			elif w.close_event_name != "" and event_name == w.close_event_name:
				close_attack_window(aid, w.window_id, ev_norm_t, geom_info)
				if inst._cleaned_up or not _active_attacks.has(aid):
					break

		if inst._cleaned_up or not _active_attacks.has(aid):
			continue
		if event_name == "attack_end":
			if _has_unconsumed_hitbox_transitions(inst) or _in_combat_tick:
				inst.pending_animation_complete = true
				inst.pending_natural_completion = true
				inst.natural_completion_reason = "anim_event_end"
			else:
				_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, "anim_event_end")


func _on_animation_playback_ended(_layer_name: String, _clip_name: String, playback_instance_id: int) -> void:
	if combat_time.is_gameplay_frozen():
		return
	for aid in _active_attack_order.duplicate():
		var inst: PFAttackInstance = _active_attacks.get(aid, null) as PFAttackInstance
		if inst == null or inst._cleaned_up or not inst.is_running():
			continue
		if inst.has_registered_playback_instance or inst.animation_playback_instance_id > 0:
			if playback_instance_id <= 0 or inst.animation_playback_instance_id != playback_instance_id:
				continue
		elif playback_instance_id != inst.animation_playback_instance_id:
			continue

		# Закрываем все открытые event-driven окна (это запишет их CLOSE-переходы в журнал окна!)
		var had_open_hitbox_win: bool = false
		for wid in inst.active_window_ids.keys().duplicate():
			var rec: Dictionary = inst.active_window_ids[wid] as Dictionary
			if bool(rec.get("event_driven", false)):
				var w_ref: PFAttackWindow = rec.get("window", null) as PFAttackWindow
				if w_ref != null and w_ref.is_hitbox_window():
					had_open_hitbox_win = true
				close_attack_window(aid, String(wid), 1.0, {})

		if inst._cleaned_up or not _active_attacks.has(aid):
			continue
		if inst.definition != null and inst.definition.end_on_animation_complete:
			# Отложенное завершение при наличии неразрешённых активных окон текущего тика (§20)!
			if had_open_hitbox_win or _has_unconsumed_hitbox_transitions(inst) or _in_combat_tick:
				inst.pending_animation_complete = true
				inst.pending_natural_completion = true
				inst.natural_completion_reason = "animation_completed"
			else:
				_end_attack_instance(aid, PFAttackInstance.Phase.COMPLETED, "animation_completed")


func _has_unconsumed_hitbox_transitions(inst: PFAttackInstance) -> bool:
	if inst == null or inst.definition == null:
		return false
	for tr in inst.window_transitions:
		if not bool(tr.get("consumed_by_tick", false)):
			var wid: String = String(tr.get("window_id", ""))
			for w in inst.definition.get_effective_windows():
				if w != null and w.window_id == wid and w.is_hitbox_window():
					return true
	return false


func _build_event_geometry_info(inst: PFAttackInstance, payload: Dictionary, ev_time_in_tick: float) -> Dictionary:
	# 1. Явно переданная event-time geometry из адаптера анимации (Hybrid/AnimationPlayer v4.2.1!)
	if payload.has("event_geometry_pose") and (payload["event_geometry_pose"] is Dictionary):
		return {
			"source": String(payload.get("event_geometry_source", "event_time_geometry")),
			"valid": bool(payload.get("event_geometry_validity", true)),
			"pose": (payload["event_geometry_pose"] as Dictionary).duplicate(true),
			"event_time_in_tick": ev_time_in_tick,
		}
	if payload.has("weapon_start") and payload.has("weapon_end"):
		return {
			"source": String(payload.get("event_geometry_source", "event_time_geometry")),
			"valid": true,
			"pose": {"start": payload["weapon_start"], "end": payload["weapon_end"]},
			"event_time_in_tick": ev_time_in_tick,
		}
	# 2. Пер-кадровые сокеты PFLayeredAnimator2D (frame-by-frame event-time geometry)
	if inst != null and inst.definition != null and animation_adapter != null and animation_adapter.layered_animator != null and is_instance_valid(animation_adapter.layered_animator):
		var ev_hb_poses: Dictionary = {}
		for hb in inst.definition.hitboxes:
			if hb == null or hb.socket_start_name == "" or hb.socket_end_name == "":
				continue
			if animation_adapter.layered_animator.has_socket(hb.socket_start_name) and animation_adapter.layered_animator.has_socket(hb.socket_end_name):
				ev_hb_poses[hb.hitbox_id] = {
					"start": animation_adapter.layered_animator.get_socket_world_pos(hb.socket_start_name),
					"end": animation_adapter.layered_animator.get_socket_world_pos(hb.socket_end_name),
				}
		if not ev_hb_poses.is_empty():
			return {
				"source": "sprite_clip_event_sockets",
				"valid": true,
				"pose": {"hitboxes": ev_hb_poses},
				"event_time_in_tick": ev_time_in_tick,
			}
	# 3. Честный Final-Pose Fallback: если доступна только текущая поза тика
	if inst != null and inst.definition != null and animation_adapter != null and animation_adapter.get_backend_kind() != "none":
		var hb_poses: Dictionary = {}
		var owner_n := get_owner_actor()
		var fsign: float = get_facing_sign()
		var fvec: Vector2 = get_facing_direction() if projection_mode == 1 else Vector2.ZERO
		for hb in inst.definition.hitboxes:
			if hb == null:
				continue
			var xf: Dictionary = PFHitbox2D.compute_world_transform(hb, owner_n, animation_adapter, fsign, fvec)
			if xf.has("start") and xf.has("end"):
				hb_poses[hb.hitbox_id] = {"start": xf["start"], "end": xf["end"]}
		if not hb_poses.is_empty():
			return {
				"source": "final_pose_fallback",
				"valid": false,
				"pose": {"hitboxes": hb_poses},
				"event_time_in_tick": ev_time_in_tick,
			}
	return {"source": "unavailable", "valid": false, "pose": {}, "event_time_in_tick": ev_time_in_tick}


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


func _add_tick_trace(rel_time: float, kind: String, detail: String, extra: Dictionary = {}) -> void:
	var rec := {
		"tick": combat_time.get_combat_tick(),
		"time": _current_tick_start_time + maxf(0.0, rel_time),
		"rel_time": maxf(0.0, rel_time),
		"kind": kind,
		"detail": detail,
	}
	if not extra.is_empty():
		rec["extra"] = extra
	_tick_trace_events.append(rec)
	while _tick_trace_events.size() > MAX_TICK_TRACE_EVENTS:
		_tick_trace_events.pop_front()


func get_combat_snapshot() -> Dictionary:
	var asc := get_ability_system()
	var owner_n := get_owner_actor()
	var active_list: Array[Dictionary] = []
	for inst in get_active_attacks():
		active_list.append(inst.get_debug_dict())
	var hb_list: Array[Dictionary] = []
	for h in get_registered_hurtboxes():
		var snap: PFHurtboxSnapshot = _hurtbox_snapshots.get(h.get_instance_id(), null) as PFHurtboxSnapshot
		hb_list.append({
			"id": h.hurtbox_id,
			"region": h.body_region,
			"enabled": h.is_hurtbox_active(),
			"dmg_mul": h.damage_multiplier,
			"bounds": h.get_world_bounds(),
			"prev_bounds": snap.prev_bounds if (snap != null and snap.has_previous) else h.get_world_bounds(),
			"swept_bounds": snap.get_swept_bounds() if (snap != null and snap.has_previous) else h.get_world_bounds(),
			"discontinuity": snap.discontinuity if snap != null else false,
		})
	var attr_snap: Dictionary = {}
	if asc != null:
		for aid in ["health", "max_health", "stamina", "max_stamina", "poise", "max_poise", "shield"]:
			if asc.has_attribute(aid):
				attr_snap[aid] = asc.get_attribute_value(aid)
	return {
		"actor_name": owner_n.name if owner_n != null else name,
		"stable_actor_key": get_stable_actor_key(),
		"simulation_mode": int(simulation_mode),
		"tick": combat_time.get_combat_tick(),
		"game_time": combat_time.get_gameplay_time(),
		"tick_start_time": _current_tick_start_time,
		"tick_duration": _current_tick_gp_dt,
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
		"tick_events": _tick_trace_events.duplicate(true),
		"last_hit_result": _last_hit_result.to_dict() if _last_hit_result != null else {},
		"attributes": attr_snap,
		"active_projectiles": _active_projectiles.size(),
		"cpu_usec": _last_tick_cpu_usec,
		"physics_queries": _last_tick_physics_queries,
		"sweep_samples": _last_tick_sweep_samples,
	}
