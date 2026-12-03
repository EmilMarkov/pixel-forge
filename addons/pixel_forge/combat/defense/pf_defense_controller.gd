@tool
class_name PFDefenseController
extends RefCounted
## Контроллер защитных состояний и временных окон на базе GAS (Pixel Forge v5.1, §§35-39).
##
## ВАЖНО:
## - Все состояния транслируются через owned Gameplay Tags в PFAbilitySystemComponent
##   (`state.defending`, `state.blocking`, `state.parrying`, `state.dodging`, `state.invulnerable`, `state.guard_broken`);
## - Завершение уклонения снимает ТОЛЬКО собственные tag handles — внешняя неуязвимость остаётся нетронутой (§38)!
## - Успешность парирования определяется СТРОГО по авторитетному игровому времени защитного окна, не по VFX (§37)!

var profile: PFDefenseProfile = null
var asc: PFAbilitySystemComponent = null
var owner_actor: Node = null

# Активный блок
var is_blocking: bool = false
var block_facing: Vector2 = Vector2.RIGHT
var _block_tag_handles: Array[int] = []

# Активное окно парирования (startup -> active -> recovery в игровом времени!)
enum ParryPhase { IDLE = 0, STARTUP = 1, ACTIVE = 2, RECOVERY = 3 }
var parry_phase: ParryPhase = ParryPhase.IDLE
var parry_elapsed: float = 0.0
var parry_facing: Vector2 = Vector2.RIGHT
var _parry_tag_handles: Array[int] = []

# Активное окно уклонения (startup -> iframes -> recovery)
enum DodgePhase { IDLE = 0, STARTUP = 1, IFRAMES = 2, RECOVERY = 3 }
var dodge_phase: DodgePhase = DodgePhase.IDLE
var dodge_elapsed: float = 0.0
var dodge_direction: Vector2 = Vector2.RIGHT
var _dodge_tag_handles: Array[int] = []
var _dodge_iframe_handle: int = 0

# Guard Break таймер
var guard_break_remaining: float = 0.0
var _guard_break_tag_handles: Array[int] = []
var block_stun_remaining: float = 0.0


func _init() -> void:
	profile = PFDefenseProfile.new()


func _add_owned_tag(tag: String, bucket: Array[int], source: String) -> int:
	if asc == null or not is_instance_valid(asc):
		return 0
	var h: int = asc.tags.add_tag_owned(tag, source, "combat_defense", "defense:" + source)
	if h > 0:
		bucket.append(h)
	return h


func _clear_tag_bucket(bucket: Array[int]) -> void:
	if asc != null and is_instance_valid(asc) and not bucket.is_empty():
		asc.tags.remove_tag_handles(bucket)
	bucket.clear()


func start_block(facing_dir: Vector2) -> bool:
	if asc == null or not is_instance_valid(asc):
		return false
	if asc.has_tag("state.dead") or asc.has_tag("state.guard_broken") or asc.has_tag("state.staggered") or asc.has_tag("state.stunned"):
		return false
	block_facing = facing_dir.normalized() if facing_dir.length() > 0.001 else Vector2.RIGHT
	if is_blocking:
		return true
	is_blocking = true
	_add_owned_tag("state.defending", _block_tag_handles, "block")
	_add_owned_tag("state.blocking", _block_tag_handles, "block")
	return true


func stop_block() -> void:
	if not is_blocking and _block_tag_handles.is_empty():
		return
	is_blocking = false
	_clear_tag_bucket(_block_tag_handles)


func start_parry(facing_dir: Vector2) -> bool:
	if asc == null or not is_instance_valid(asc) or profile == null:
		return false
	if asc.has_tag("state.dead") or asc.has_tag("state.guard_broken") or asc.has_tag("state.staggered") or asc.has_tag("state.stunned"):
		return false
	if parry_phase != ParryPhase.IDLE:
		return false
	stop_block()
	parry_facing = facing_dir.normalized() if facing_dir.length() > 0.001 else Vector2.RIGHT
	parry_elapsed = 0.0
	if profile.parry_startup_sec <= 0.00001:
		parry_phase = ParryPhase.ACTIVE
		_add_owned_tag("state.defending", _parry_tag_handles, "parry")
		_add_owned_tag("state.parrying", _parry_tag_handles, "parry")
	else:
		parry_phase = ParryPhase.STARTUP
		_add_owned_tag("state.defending", _parry_tag_handles, "parry")
	return true


func cancel_parry() -> void:
	parry_phase = ParryPhase.IDLE
	parry_elapsed = 0.0
	_clear_tag_bucket(_parry_tag_handles)


func start_dodge(dir: Vector2) -> bool:
	if asc == null or not is_instance_valid(asc) or profile == null:
		return false
	if asc.has_tag("state.dead") or asc.has_tag("state.stunned"):
		return false
	stop_block()
	cancel_parry()
	dodge_direction = dir.normalized() if dir.length() > 0.001 else Vector2.RIGHT
	dodge_elapsed = 0.0
	_add_owned_tag("state.dodging", _dodge_tag_handles, "dodge")
	if profile.dodge_startup_sec <= 0.00001:
		dodge_phase = DodgePhase.IFRAMES
		_dodge_iframe_handle = _add_owned_tag("state.invulnerable", _dodge_tag_handles, "dodge_iframe")
	else:
		dodge_phase = DodgePhase.STARTUP
		_dodge_iframe_handle = 0
	return true


func cancel_dodge() -> void:
	dodge_phase = DodgePhase.IDLE
	dodge_elapsed = 0.0
	_dodge_iframe_handle = 0
	_clear_tag_bucket(_dodge_tag_handles)


func trigger_guard_break(duration_override: float = -1.0) -> void:
	stop_block()
	cancel_parry()
	var dur: float = duration_override if duration_override > 0.0 else (profile.guard_break_duration_sec if profile != null else 0.9)
	guard_break_remaining = maxf(guard_break_remaining, dur)
	if _guard_break_tag_handles.is_empty():
		var gb_tag: String = profile.guard_break_vulnerability_tag if (profile != null and profile.guard_break_vulnerability_tag != "") else "state.guard_broken"
		_add_owned_tag(gb_tag, _guard_break_tag_handles, "guard_break")


func clear_all_defenses() -> void:
	stop_block()
	cancel_parry()
	cancel_dodge()
	guard_break_remaining = 0.0
	block_stun_remaining = 0.0
	_clear_tag_bucket(_guard_break_tag_handles)


func is_parry_window_active() -> bool:
	return parry_phase == ParryPhase.ACTIVE or (asc != null and is_instance_valid(asc) and asc.has_tag("state.parrying"))


func is_perfect_parry_active() -> bool:
	if parry_phase != ParryPhase.ACTIVE or profile == null:
		return false
	var in_active: float = parry_elapsed - profile.parry_startup_sec
	return in_active >= -0.00001 and in_active <= profile.perfect_parry_window_sec + 0.00001


func is_dodge_iframe_active() -> bool:
	return dodge_phase == DodgePhase.IFRAMES


func is_perfect_dodge_active() -> bool:
	if dodge_phase != DodgePhase.IFRAMES or profile == null or not profile.enable_perfect_dodge:
		return false
	var in_iframe: float = dodge_elapsed - profile.dodge_startup_sec
	return in_iframe >= -0.00001 and in_iframe <= profile.perfect_dodge_window_sec + 0.00001


func step(dt: float) -> void:
	if dt <= 0.0 or profile == null:
		return

	# Смерть немедленно снимает активную защиту (§91: смерть во время защиты!)
	if asc != null and is_instance_valid(asc) and asc.has_tag("state.dead"):
		if is_blocking or parry_phase != ParryPhase.IDLE or dodge_phase != DodgePhase.IDLE:
			clear_all_defenses()
		return

	if block_stun_remaining > 0.0:
		block_stun_remaining = maxf(0.0, block_stun_remaining - dt)

	if guard_break_remaining > 0.0:
		guard_break_remaining = maxf(0.0, guard_break_remaining - dt)
		if guard_break_remaining <= 0.00001:
			_clear_tag_bucket(_guard_break_tag_handles)

	# 1. Продвижение окна парирования в авторитетном игровом времени
	if parry_phase != ParryPhase.IDLE:
		parry_elapsed += dt
		var t_active_start: float = profile.parry_startup_sec
		var t_active_end: float = t_active_start + profile.parry_active_window_sec
		var t_total: float = t_active_end + profile.parry_recovery_sec
		if parry_elapsed >= t_total - 0.00001:
			cancel_parry()
		elif parry_elapsed >= t_active_end - 0.00001:
			if parry_phase != ParryPhase.RECOVERY:
				parry_phase = ParryPhase.RECOVERY
				# Снимаем state.parrying сразу по окончании активного окна!
				_clear_tag_bucket(_parry_tag_handles)
		elif parry_elapsed >= t_active_start - 0.00001:
			if parry_phase != ParryPhase.ACTIVE:
				parry_phase = ParryPhase.ACTIVE
				_add_owned_tag("state.parrying", _parry_tag_handles, "parry")

	# 2. Продвижение окна уклонения и i-frames (снимает ТОЛЬКО свой _dodge_iframe_handle!)
	if dodge_phase != DodgePhase.IDLE:
		dodge_elapsed += dt
		var d_if_start: float = profile.dodge_startup_sec
		var d_if_end: float = d_if_start + profile.dodge_iframe_duration_sec
		var d_total: float = d_if_end + profile.dodge_recovery_sec
		if dodge_elapsed >= d_total - 0.00001:
			cancel_dodge()
		elif dodge_elapsed >= d_if_end - 0.00001:
			if dodge_phase != DodgePhase.RECOVERY:
				dodge_phase = DodgePhase.RECOVERY
				if _dodge_iframe_handle > 0 and asc != null and is_instance_valid(asc):
					asc.tags.remove_tag_handle(_dodge_iframe_handle)
					_dodge_tag_handles.erase(_dodge_iframe_handle)
					_dodge_iframe_handle = 0
		elif dodge_elapsed >= d_if_start - 0.00001:
			if dodge_phase != DodgePhase.IFRAMES:
				dodge_phase = DodgePhase.IFRAMES
				if _dodge_iframe_handle <= 0:
					_dodge_iframe_handle = _add_owned_tag("state.invulnerable", _dodge_tag_handles, "dodge_iframe")


## Разрешает защиту цели против входящего PFHitRequest.
## Возвращает { "outcome": PFHitResult.HitOutcome, "damage_scale": float, "poise_scale": float, "knockback_scale": float,
##              "guard_broken": bool, "perfect_parry": bool, "perfect_dodge": bool, "guard_delta": float, "reason": String }
func evaluate_defense(req: PFHitRequest, defender_facing: Vector2) -> Dictionary:
	var dp: PFDamageProfile = req.damage_profile
	var cand: PFHitCandidate = req.candidate
	var attack_dir: Vector2 = cand.attack_direction if cand != null else Vector2.RIGHT
	var dir_to_attacker: Vector2 = Vector2.ZERO
	if owner_actor is Node2D and req.source_entity is Node2D and is_instance_valid(owner_actor) and is_instance_valid(req.source_entity):
		dir_to_attacker = (req.source_entity as Node2D).global_position - (owner_actor as Node2D).global_position
	elif cand != null:
		dir_to_attacker = cand.contact_normal

	# 0. Пользовательская политика защиты
	if profile != null and profile.custom_defense_policy.is_valid():
		var custom_d: Variant = profile.custom_defense_policy.call(profile, req, self)
		if custom_d is Dictionary and not (custom_d as Dictionary).is_empty():
			return custom_d as Dictionary

	# 1. Dodge I-Frames (с опциональным Perfect Dodge)
	if is_dodge_iframe_active() and (dp == null or dp.can_be_dodged):
		var perf_d: bool = is_perfect_dodge_active()
		if perf_d and profile != null and profile.perfect_dodge_stamina_restore > 0.0 and asc != null and asc.has_attribute("stamina"):
			asc.modify_attribute_base_value("stamina", profile.perfect_dodge_stamina_restore, "perfect_dodge")
		return {
			"outcome": PFHitResult.HitOutcome.DODGED,
			"damage_scale": 0.0,
			"poise_scale": 0.0,
			"knockback_scale": 0.0,
			"guard_broken": false,
			"perfect_parry": false,
			"perfect_dodge": perf_d,
			"guard_delta": 0.0,
			"reason": "perfect_dodge" if perf_d else "dodge_iframes",
		}

	# 2. Общая неуязвимость из любого источника (state.invulnerable или иммунитет Hurtbox к типу урона)
	if asc != null and is_instance_valid(asc) and asc.has_tag("state.invulnerable"):
		return {
			"outcome": PFHitResult.HitOutcome.IMMUNE,
			"damage_scale": 0.0,
			"poise_scale": 0.0,
			"knockback_scale": 0.0,
			"guard_broken": false,
			"perfect_parry": false,
			"perfect_dodge": false,
			"guard_delta": 0.0,
			"reason": "state_invulnerable",
		}
	if req.hurtbox != null and dp != null and req.hurtbox.is_immune_to_damage_type(dp.damage_type_tag):
		return {
			"outcome": PFHitResult.HitOutcome.IMMUNE,
			"damage_scale": 0.0,
			"poise_scale": 0.0,
			"knockback_scale": 0.0,
			"guard_broken": false,
			"perfect_parry": false,
			"perfect_dodge": false,
			"guard_delta": 0.0,
			"reason": "hurtbox_damage_type_immune",
		}

	# 3. Parry (проверяем до Block; строго по авторитетному активному окну и направлению!)
	if is_parry_window_active() and profile != null and (dp == null or dp.can_be_parried):
		var p_face: Vector2 = parry_facing if parry_facing.length() > 0.001 else defender_facing
		if profile.is_direction_protected(p_face, attack_dir, dir_to_attacker, profile.parry_direction_mode, profile.parry_half_angle_deg):
			var is_perf: bool = is_perfect_parry_active()
			return {
				"outcome": PFHitResult.HitOutcome.PARRIED,
				"damage_scale": 0.0,
				"poise_scale": 0.0,
				"knockback_scale": 0.0,
				"guard_broken": false,
				"perfect_parry": is_perf,
				"perfect_dodge": false,
				"guard_delta": 0.0,
				"reason": "perfect_parry" if is_perf else "parry_success",
			}

	# 4. Block (направленное или всестороннее блокирование + расход Stamina/Guard + Guard Break!)
	var blocking_now: bool = is_blocking or (asc != null and is_instance_valid(asc) and asc.has_tag("state.blocking"))
	if blocking_now and profile != null and (dp == null or dp.can_be_blocked):
		var b_face: Vector2 = block_facing if is_blocking else defender_facing
		if profile.is_direction_protected(b_face, attack_dir, dir_to_attacker, profile.block_direction_mode, profile.block_half_angle_deg):
			var g_dmg: float = (dp.guard_damage if dp != null else 15.0) * (req.hurtbox.guard_multiplier if req.hurtbox != null else 1.0)
			var g_attr: String = ""
			match profile.guard_resource_mode:
				PFDefenseProfile.GuardResourceMode.STAMINA:
					g_attr = "stamina"
					g_dmg *= profile.block_stamina_cost_per_guard_dmg
				PFDefenseProfile.GuardResourceMode.GUARD_ATTRIBUTE:
					g_attr = profile.guard_attribute_id
				PFDefenseProfile.GuardResourceMode.POISE:
					g_attr = "poise"
			var broke: bool = false
			var actual_g_delta: float = 0.0
			if g_attr != "" and asc != null and asc.has_attribute(g_attr) and g_dmg > 0.0001:
				var before_g: float = asc.get_attribute_value(g_attr)
				var after_g: float = asc.modify_attribute_base_value(g_attr, -g_dmg, "block_guard_dmg")
				actual_g_delta = after_g - before_g
				if before_g + 0.0001 < g_dmg or after_g <= asc.attributes.get_effective_min_value(g_attr) + 0.0001:
					broke = true
			if broke:
				trigger_guard_break()
				return {
					"outcome": PFHitResult.HitOutcome.GUARD_BREAK,
					"damage_scale": 1.0 - (profile.block_damage_reduction * 0.5),
					"poise_scale": 1.0,
					"knockback_scale": 1.0,
					"guard_broken": true,
					"perfect_parry": false,
					"perfect_dodge": false,
					"guard_delta": actual_g_delta,
					"reason": "guard_broken",
				}
			block_stun_remaining = maxf(block_stun_remaining, profile.block_stun_duration_sec)
			var chip_scale: float = (1.0 - profile.block_damage_reduction) if (dp == null or dp.block_chip_multiplier_override < 0.0) else clampf(dp.block_chip_multiplier_override, 0.0, 1.0)
			return {
				"outcome": PFHitResult.HitOutcome.BLOCKED,
				"damage_scale": chip_scale,
				"poise_scale": 1.0 - profile.block_poise_reduction,
				"knockback_scale": profile.block_knockback_scale,
				"guard_broken": false,
				"perfect_parry": false,
				"perfect_dodge": false,
				"guard_delta": actual_g_delta,
				"reason": "blocked",
			}

	# 5. Прямое попадание без активной защиты
	return {
		"outcome": PFHitResult.HitOutcome.HIT,
		"damage_scale": 1.0,
		"poise_scale": 1.0,
		"knockback_scale": 1.0,
		"guard_broken": false,
		"perfect_parry": false,
		"perfect_dodge": false,
		"guard_delta": 0.0,
		"reason": "",
	}


func get_debug_dict() -> Dictionary:
	return {
		"blocking": is_blocking,
		"parry_phase": int(parry_phase),
		"parry_active": is_parry_window_active(),
		"perfect_parry_active": is_perfect_parry_active(),
		"dodge_phase": int(dodge_phase),
		"dodge_iframes": is_dodge_iframe_active(),
		"guard_break_remaining": guard_break_remaining,
		"block_stun_remaining": block_stun_remaining,
	}
