@tool
class_name PFDefenseController
extends RefCounted
## Контроллер защитных состояний и временных интервалов в авторитетном игровом времени (Pixel Forge v5.1.1, §§22-24, 35-39, 44, 46).
##
## Ключевые гарантии v5.1.1:
## - Записывает историю защитных интервалов внутри тика (`[start_time, end_time)` — полуоткрытый интервал, §§22-23):
##   если окно Parry или Dodge I-Frames было активно в момент фактического контакта внутри тика, оно срабатывает
##   даже если к концу тика фаза уже перешла в Recovery!
## - Различает источники неуязвимости (§24): Dodge выдаёт `state.invulnerable` с владельцем `"defense:dodge_iframe"`.
##   Атака с `can_be_dodged = false` пробивает Dodge I-Frames, но уважает внешнюю неуязвимость (`has_tag_from_other_owner`)!
## - НЕ подавляет многокомпонентный урон целиком при иммунитете Hurtbox только к основному damage_type (§46):
##   возвращает `IMMUNE` только если Hurtbox иммунна ко ВСЕМ компонентам урона!
## - Разделяет чистую оценку защиты (`evaluate_defense_plan`, без мутации ресурсов) и применение (`commit_defense_plan`,
##   совместно с транзакцией Shield/Health/Poise в PFHitResolver, §44)!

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

# Guard Break и Block Stun таймеры
var guard_break_remaining: float = 0.0
var _guard_break_tag_handles: Array[int] = []
var block_stun_remaining: float = 0.0

# История временных защитных окон (полуоткрытые интервалы [start, end) в gameplay_time, §§22-23)
const MAX_HISTORY_INTERVALS := 32
const TIME_EPS := 0.00001
var _current_game_time: float = 0.0
var _last_tick_start: float = 0.0
var _last_tick_end: float = 0.0
## Элемент: { "kind": String ("parry"|"perfect_parry"|"dodge_iframe"|"perfect_dodge"|"block"), "start": float, "end": float, "facing": Vector2 }
var _window_history: Array[Dictionary] = []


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


func _record_interval(kind: String, t_start: float, t_end: float, facing: Vector2 = Vector2.RIGHT) -> void:
	if t_end <= t_start + 0.000001:
		return
	_window_history.append({
		"kind": kind,
		"start": t_start,
		"end": t_end,
		"facing": facing,
	})
	while _window_history.size() > MAX_HISTORY_INTERVALS:
		_window_history.pop_front()


func _has_history_interval_at(kind: String, query_time: float) -> Dictionary:
	# Полуоткрытый интервал [start, end): inclusive start, exclusive end (§23)!
	for i in range(_window_history.size() - 1, -1, -1):
		var rec: Dictionary = _window_history[i]
		if String(rec["kind"]) != kind:
			continue
		var s: float = float(rec["start"])
		var e: float = float(rec["end"])
		if query_time >= s - TIME_EPS and query_time < e - TIME_EPS:
			return rec
	return {}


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
	if profile.parry_startup_sec <= TIME_EPS:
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
	if profile.dodge_startup_sec <= TIME_EPS:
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
	_window_history.clear()


func is_parry_window_active() -> bool:
	return parry_phase == ParryPhase.ACTIVE or (asc != null and is_instance_valid(asc) and asc.has_tag("state.parrying"))


func is_perfect_parry_active() -> bool:
	if parry_phase != ParryPhase.ACTIVE or profile == null:
		return false
	var in_active: float = parry_elapsed - profile.parry_startup_sec
	return in_active >= -TIME_EPS and in_active < profile.perfect_parry_window_sec - TIME_EPS


func is_dodge_iframe_active() -> bool:
	return dodge_phase == DodgePhase.IFRAMES


func is_perfect_dodge_active() -> bool:
	if dodge_phase != DodgePhase.IFRAMES or profile == null or not profile.enable_perfect_dodge:
		return false
	var in_iframe: float = dodge_elapsed - profile.dodge_startup_sec
	return in_iframe >= -TIME_EPS and in_iframe < profile.perfect_dodge_window_sec - TIME_EPS


## Продвигает таймеры защиты и записывает полуоткрытые интервалы [start, end) внутри тика (§§22-23).
func step(dt: float, tick_start_time: float = -1.0) -> void:
	if dt <= 0.0 or profile == null:
		return
	var t0: float = tick_start_time if tick_start_time >= 0.0 else _current_game_time
	var t1: float = t0 + dt
	_last_tick_start = t0
	_last_tick_end = t1
	_current_game_time = t1

	# Удаляем устаревшие интервалы старше последних 0.5 сек (защита памяти)
	while not _window_history.is_empty() and float(_window_history[0]["end"]) < t0 - 0.5:
		_window_history.pop_front()

	# Смерть немедленно снимает активную защиту (§91)
	if asc != null and is_instance_valid(asc) and asc.has_tag("state.dead"):
		if is_blocking or parry_phase != ParryPhase.IDLE or dodge_phase != DodgePhase.IDLE:
			clear_all_defenses()
		return

	if block_stun_remaining > 0.0:
		block_stun_remaining = maxf(0.0, block_stun_remaining - dt)

	if guard_break_remaining > 0.0:
		guard_break_remaining = maxf(0.0, guard_break_remaining - dt)
		if guard_break_remaining <= TIME_EPS:
			_clear_tag_bucket(_guard_break_tag_handles)

	if is_blocking:
		_record_interval("block", t0, t1, block_facing)

	# 1. Продвижение окна парирования + запись точных интервалов [active_start, active_end) и [perf_start, perf_end)!
	if parry_phase != ParryPhase.IDLE:
		var prev_el: float = parry_elapsed
		var next_el: float = prev_el + dt
		var t_act_s: float = profile.parry_startup_sec
		var t_act_e: float = t_act_s + profile.parry_active_window_sec
		var t_perf_e: float = t_act_s + minf(profile.perfect_parry_window_sec, profile.parry_active_window_sec)
		var t_total: float = t_act_e + profile.parry_recovery_sec

		# Записываем пересечение тика с [t_act_s, t_act_e) и [t_act_s, t_perf_e) в глобальном gameplay_time!
		var ov_lo: float = maxf(prev_el, t_act_s)
		var ov_hi: float = minf(next_el, t_act_e)
		if ov_hi > ov_lo + 0.000001:
			_record_interval("parry", t0 + (ov_lo - prev_el), t0 + (ov_hi - prev_el), parry_facing)
		var pv_hi: float = minf(next_el, t_perf_e)
		if pv_hi > ov_lo + 0.000001:
			_record_interval("perfect_parry", t0 + (ov_lo - prev_el), t0 + (pv_hi - prev_el), parry_facing)

		parry_elapsed = next_el
		if parry_elapsed >= t_total - TIME_EPS:
			cancel_parry()
		elif parry_elapsed >= t_act_e - TIME_EPS:
			if parry_phase != ParryPhase.RECOVERY:
				parry_phase = ParryPhase.RECOVERY
				_clear_tag_bucket(_parry_tag_handles)
		elif parry_elapsed >= t_act_s - TIME_EPS:
			if parry_phase != ParryPhase.ACTIVE:
				parry_phase = ParryPhase.ACTIVE
				_add_owned_tag("state.parrying", _parry_tag_handles, "parry")

	# 2. Продвижение окна уклонения и i-frames + запись интервалов [d_if_s, d_if_e) и [d_if_s, d_perf_e)!
	if dodge_phase != DodgePhase.IDLE:
		var prev_d: float = dodge_elapsed
		var next_d: float = prev_d + dt
		var d_if_s: float = profile.dodge_startup_sec
		var d_if_e: float = d_if_s + profile.dodge_iframe_duration_sec
		var d_perf_e: float = d_if_s + minf(profile.perfect_dodge_window_sec, profile.dodge_iframe_duration_sec)
		var d_total: float = d_if_e + profile.dodge_recovery_sec

		var dov_lo: float = maxf(prev_d, d_if_s)
		var dov_hi: float = minf(next_d, d_if_e)
		if dov_hi > dov_lo + 0.000001:
			_record_interval("dodge_iframe", t0 + (dov_lo - prev_d), t0 + (dov_hi - prev_d), dodge_direction)
		if profile.enable_perfect_dodge:
			var dpv_hi: float = minf(next_d, d_perf_e)
			if dpv_hi > dov_lo + 0.000001:
				_record_interval("perfect_dodge", t0 + (dov_lo - prev_d), t0 + (dpv_hi - prev_d), dodge_direction)

		dodge_elapsed = next_d
		if dodge_elapsed >= d_total - TIME_EPS:
			cancel_dodge()
		elif dodge_elapsed >= d_if_e - TIME_EPS:
			if dodge_phase != DodgePhase.RECOVERY:
				dodge_phase = DodgePhase.RECOVERY
				if _dodge_iframe_handle > 0 and asc != null and is_instance_valid(asc):
					asc.tags.remove_tag_handle(_dodge_iframe_handle)
					_dodge_tag_handles.erase(_dodge_iframe_handle)
					_dodge_iframe_handle = 0
		elif dodge_elapsed >= d_if_s - TIME_EPS:
			if dodge_phase != DodgePhase.IFRAMES:
				dodge_phase = DodgePhase.IFRAMES
				if _dodge_iframe_handle <= 0:
					_dodge_iframe_handle = _add_owned_tag("state.invulnerable", _dodge_tag_handles, "dodge_iframe")


## Проверяет состояние защиты на конкретный момент контакта `contact_time` (с учётом истории тика, §§22-23).
func _check_dodge_at_time(has_contact_t: bool, contact_t: float) -> Dictionary:
	if has_contact_t and not _window_history.is_empty() and contact_t >= _last_tick_start - TIME_EPS and contact_t < _last_tick_end - TIME_EPS:
		var hit_d: Dictionary = _has_history_interval_at("dodge_iframe", contact_t)
		if not hit_d.is_empty():
			var hit_pd: Dictionary = _has_history_interval_at("perfect_dodge", contact_t)
			return {"active": true, "perfect": not hit_pd.is_empty()}
		return {"active": false, "perfect": false}
	return {"active": is_dodge_iframe_active(), "perfect": is_perfect_dodge_active()}


func _check_parry_at_time(has_contact_t: bool, contact_t: float) -> Dictionary:
	if has_contact_t and not _window_history.is_empty() and contact_t >= _last_tick_start - TIME_EPS and contact_t < _last_tick_end - TIME_EPS:
		var hit_p: Dictionary = _has_history_interval_at("parry", contact_t)
		if not hit_p.is_empty():
			var hit_pp: Dictionary = _has_history_interval_at("perfect_parry", contact_t)
			return {"active": true, "perfect": not hit_pp.is_empty(), "facing": hit_p.get("facing", parry_facing)}
		# Внешний тег state.parrying (например из окна способности)
		if asc != null and is_instance_valid(asc) and asc.tags.has_tag_from_other_owner("state.parrying", "defense:parry"):
			return {"active": true, "perfect": false, "facing": parry_facing}
		return {"active": false, "perfect": false, "facing": parry_facing}
	return {"active": is_parry_window_active(), "perfect": is_perfect_parry_active(), "facing": parry_facing}


## Проверяет, иммунна ли Hurtbox ко ВСЕМ компонентам урона данного профиля (§46).
static func _is_hurtbox_immune_to_all_components(hb: PFHurtbox2D, dp: PFDamageProfile) -> bool:
	if hb == null or dp == null or hb.immune_damage_types.is_empty():
		return false
	var comps: Array[Dictionary] = dp.get_all_components()
	if comps.is_empty():
		return hb.is_immune_to_damage_type(dp.damage_type_tag)
	for comp in comps:
		var dt_tag: String = String(comp.get("damage_type", "damage.physical"))
		if not hb.is_immune_to_damage_type(dt_tag):
			return false
	return true


## Чистая оценка защиты БЕЗ немедленной мутации ресурсов (Guard/Stamina/Perfect Dodge Stamina, §44).
## Изменения применяются единой транзакцией через `commit_defense_plan()` / `asc.apply_resolved_damage()`!
func evaluate_defense_plan(req: PFHitRequest, defender_facing: Vector2) -> Dictionary:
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

	var has_ct: bool = req.tick_duration > 0.00001 or req.has_target_local_gameplay_time
	var contact_t: float = req.target_local_gameplay_time if req.has_target_local_gameplay_time else (req.estimated_contact_time if has_ct else req.event_time)

	# 1. Dodge I-Frames (оценка строго в локальном временном домене ЦЕЛИ и с учётом can_be_dodged, §3.1, §§22-24)
	var dodge_st: Dictionary = _check_dodge_at_time(has_ct, contact_t)
	if bool(dodge_st["active"]) and (dp == null or dp.can_be_dodged):
		var perf_d: bool = bool(dodge_st["perfect"])
		return {
			"outcome": PFHitResult.HitOutcome.DODGED,
			"damage_scale": 0.0,
			"poise_scale": 0.0,
			"knockback_scale": 0.0,
			"guard_broken": false,
			"perfect_parry": false,
			"perfect_dodge": perf_d,
			"guard_attribute": "",
			"guard_cost": 0.0,
			"guard_delta": 0.0,
			"stamina_restore": profile.perfect_dodge_stamina_restore if (perf_d and profile != null) else 0.0,
			"reason": "perfect_dodge" if perf_d else "dodge_iframes",
			"already_committed": false,
		}

	# 2. Общая неуязвимость: ВСЕГДА исключаем собственный тег Dodge ("defense:dodge_iframe"), чтобы историческая
	#    проверка Dodge из шага 1 не могла быть случайно обойдена тегом, выданным позже внутри того же тика (§3.5)!
	if asc != null and is_instance_valid(asc):
		var has_ext_invuln: bool = asc.tags.has_tag_from_other_owner("state.invulnerable", "defense:dodge_iframe", false)
		if has_ext_invuln:
			return {
				"outcome": PFHitResult.HitOutcome.IMMUNE,
				"damage_scale": 0.0,
				"poise_scale": 0.0,
				"knockback_scale": 0.0,
				"guard_broken": false,
				"perfect_parry": false,
				"perfect_dodge": false,
				"guard_attribute": "",
				"guard_cost": 0.0,
				"guard_delta": 0.0,
				"reason": "state_invulnerable",
				"already_committed": false,
			}

	# Иммунитет Hurtbox подавляет удар целиком ТОЛЬКО если цель иммунна ко ВСЕМ компонентам урона (§46)!
	if _is_hurtbox_immune_to_all_components(req.hurtbox, dp):
		return {
			"outcome": PFHitResult.HitOutcome.IMMUNE,
			"damage_scale": 0.0,
			"poise_scale": 0.0,
			"knockback_scale": 0.0,
			"guard_broken": false,
			"perfect_parry": false,
			"perfect_dodge": false,
			"guard_attribute": "",
			"guard_cost": 0.0,
			"guard_delta": 0.0,
			"reason": "hurtbox_all_damage_types_immune",
			"already_committed": false,
		}

	# 3. Parry (с учётом фактического времени контакта и направления, §§22-23)
	var parry_st: Dictionary = _check_parry_at_time(has_ct, contact_t)
	if bool(parry_st["active"]) and profile != null and (dp == null or dp.can_be_parried):
		var pf_raw: Vector2 = parry_st.get("facing", parry_facing) as Vector2
		var p_face: Vector2 = pf_raw if pf_raw.length() > 0.001 else defender_facing
		if profile.is_direction_protected(p_face, attack_dir, dir_to_attacker, profile.parry_direction_mode, profile.parry_half_angle_deg):
			var is_perf: bool = bool(parry_st["perfect"])
			return {
				"outcome": PFHitResult.HitOutcome.PARRIED,
				"damage_scale": 0.0,
				"poise_scale": 0.0,
				"knockback_scale": 0.0,
				"guard_broken": false,
				"perfect_parry": is_perf,
				"perfect_dodge": false,
				"guard_attribute": "",
				"guard_cost": 0.0,
				"guard_delta": 0.0,
				"reason": "perfect_parry" if is_perf else "parry_success",
				"already_committed": false,
			}

	# 4. Block (направленное/всестороннее блокирование + расчёт Guard Cost и прогноза Guard Break БЕЗ мутации, §44!)
	var blocking_at_t: bool = is_blocking or (asc != null and is_instance_valid(asc) and asc.has_tag("state.blocking"))
	if not blocking_at_t and has_ct and not _has_history_interval_at("block", contact_t).is_empty():
		blocking_at_t = true
	if blocking_at_t and profile != null and (dp == null or dp.can_be_blocked):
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
			var will_break: bool = false
			if g_attr != "" and asc != null and asc.has_attribute(g_attr) and g_dmg > 0.0001:
				var before_g: float = asc.get_attribute_value(g_attr)
				var min_g: float = asc.attributes.get_effective_min_value(g_attr)
				if before_g + 0.0001 < g_dmg or (before_g - g_dmg) <= min_g + 0.0001:
					will_break = true
			if will_break:
				return {
					"outcome": PFHitResult.HitOutcome.GUARD_BREAK,
					"damage_scale": 1.0 - (profile.block_damage_reduction * 0.5),
					"poise_scale": 1.0,
					"knockback_scale": 1.0,
					"guard_broken": true,
					"perfect_parry": false,
					"perfect_dodge": false,
					"guard_attribute": g_attr,
					"guard_cost": g_dmg,
					"guard_delta": 0.0,
					"reason": "guard_broken",
					"already_committed": false,
				}
			var chip_scale: float = (1.0 - profile.block_damage_reduction) if (dp == null or dp.block_chip_multiplier_override < 0.0) else clampf(dp.block_chip_multiplier_override, 0.0, 1.0)
			return {
				"outcome": PFHitResult.HitOutcome.BLOCKED,
				"damage_scale": chip_scale,
				"poise_scale": 1.0 - profile.block_poise_reduction,
				"knockback_scale": profile.block_knockback_scale,
				"guard_broken": false,
				"perfect_parry": false,
				"perfect_dodge": false,
				"guard_attribute": g_attr,
				"guard_cost": g_dmg,
				"guard_delta": 0.0,
				"apply_block_stun": true,
				"reason": "blocked",
				"already_committed": false,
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
		"guard_attribute": "",
		"guard_cost": 0.0,
		"guard_delta": 0.0,
		"reason": "",
		"already_committed": false,
	}


## Применяет побочные эффекты плана защиты (block stun, guard break тег, perfect dodge stamina restore) после транзакции!
func commit_defense_side_effects(def_plan: Dictionary) -> void:
	if def_plan.is_empty():
		return
	var stam_rest: float = float(def_plan.get("stamina_restore", 0.0))
	if stam_rest > 0.0001 and asc != null and is_instance_valid(asc) and asc.has_attribute("stamina"):
		asc.modify_attribute_base_value("stamina", stam_rest, "perfect_dodge")
	if bool(def_plan.get("guard_broken", false)):
		trigger_guard_break()
	elif bool(def_plan.get("apply_block_stun", false)) and profile != null:
		block_stun_remaining = maxf(block_stun_remaining, profile.block_stun_duration_sec)


## Обратная совместимость: немедленная оценка + применение (для прямых вызовов вне PFHitResolver).
func evaluate_defense(req: PFHitRequest, defender_facing: Vector2) -> Dictionary:
	var plan: Dictionary = evaluate_defense_plan(req, defender_facing)
	var g_attr: String = String(plan.get("guard_attribute", ""))
	var g_cost: float = float(plan.get("guard_cost", 0.0))
	if g_attr != "" and g_cost > 0.0001 and asc != null and is_instance_valid(asc) and asc.has_attribute(g_attr):
		var bg: float = asc.get_attribute_value(g_attr)
		var ag: float = asc.modify_attribute_base_value(g_attr, -g_cost, "block_guard_dmg")
		plan["guard_delta"] = ag - bg
	commit_defense_side_effects(plan)
	plan["already_committed"] = true
	return plan


func get_window_history() -> Array[Dictionary]:
	return _window_history.duplicate(true)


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
		"history_count": _window_history.size(),
	}
