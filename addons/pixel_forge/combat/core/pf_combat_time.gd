@tool
class_name PFCombatTime
extends RefCounted
## Управление доменами боевого времени и локальным Hit Stop (Pixel Forge v5.1, §§60, 67).
##
## Строго разделяет:
## - gameplay_time      (GAS таймеры, cooldowns, periodic effects, окна атаки)
## - animation_time     (шаг анимации и клипов)
## - presentation_time  (частицы, свет, камера, UI — продолжают обновляться при локальном Hit Stop!)
## - physics_time       (физический шаг контроллера)
##
## НИКОГДА не меняет бесконтрольно Engine.time_scale.
## Декоративный Hit Stop (freeze_policy = PRESENTATION_ONLY) не продлевает активное окно хитбокса и не влияет на исход боя.

enum FreezePolicy {
	PRESENTATION_ONLY = 0,       ## Замораживает только визуал/анимацию; логика боя и окна идут без искажений (100% Cue independence!)
	ACTOR_COMBAT_FREEZE = 1,     ## Замораживает анимацию и боевой таймер конкретного актора (явная игровая политика Hit Stop!)
	FULL_ACTOR_FREEZE = 2,       ## Замораживает боевой, анимационный и физический домены актора (UI/камера/частицы идут)
}

enum StackingPolicy {
	MAX_DURATION = 0,            ## Берётся максимум из оставшегося и нового Hit Stop
	REPLACE = 1,                 ## Заменяет текущий Hit Stop новым
	ADDITIVE_CLAMPED = 2,        ## Складывает длительности с верхним порогом max_hitstop_sec
	IGNORE_IF_ACTIVE = 3,        ## Игнорирует новый Hit Stop, пока активен текущий
}

var freeze_policy: FreezePolicy = FreezePolicy.PRESENTATION_ONLY
var stacking_policy: StackingPolicy = StackingPolicy.MAX_DURATION
var max_hitstop_sec: float = 0.25
var time_scale: float = 1.0
var is_paused: bool = false

var _hitstop_remaining: float = 0.0
var _hitstop_intensity: float = 1.0
var _hitstop_active_policy: FreezePolicy = FreezePolicy.PRESENTATION_ONLY
var _hitstop_source_id: int = 0
var _gameplay_time: float = 0.0
var _animation_time: float = 0.0
var _presentation_time: float = 0.0
var _world_time: float = 0.0
var _combat_tick: int = 0
var _last_world_tick: int = 0
var _last_tick_start_time: float = 0.0
var _last_tick_duration: float = 0.0
var _last_raw_dt: float = 0.0
var _last_world_tick_start: float = 0.0
var _last_frozen_world_fraction: float = 0.0
var _last_frozen_rate: float = 1.0
var _last_free_rate: float = 1.0


func is_hitstop_active() -> bool:
	return _hitstop_remaining > 0.00001


## Возвращает true, если домен игрового времени заморожен (Pause или ACTOR_COMBAT_FREEZE / FULL_ACTOR_FREEZE, §57).
func is_gameplay_frozen() -> bool:
	if is_paused or time_scale <= 0.00001:
		return true
	if is_hitstop_active() and (_hitstop_active_policy == FreezePolicy.ACTOR_COMBAT_FREEZE or _hitstop_active_policy == FreezePolicy.FULL_ACTOR_FREEZE):
		return _hitstop_intensity >= 0.999
	return false


func get_last_tick_start_time() -> float:
	return _last_tick_start_time


func get_last_tick_duration() -> float:
	return _last_tick_duration


func get_world_time() -> float:
	return _world_time


func get_last_world_tick() -> int:
	return _last_world_tick


func get_last_world_tick_start() -> float:
	return _last_world_tick_start


func get_last_raw_dt() -> float:
	return _last_raw_dt


## Преобразует долю внутри локального игрового тика [0..1] в долю внутри мирового тика [0..1],
## корректно учитывая частичный Hit Stop внутри тика (§3.1)!
func local_fraction_to_world_fraction(local_frac: float) -> float:
	var lf: float = clampf(local_frac, 0.0, 1.0)
	if _last_raw_dt <= 0.000001 or _last_tick_duration <= 0.000001:
		return lf
	if _last_frozen_world_fraction <= 0.000001:
		return lf
	var gp_target: float = lf * _last_tick_duration
	var frozen_world_dt: float = _last_raw_dt * _last_frozen_world_fraction
	var gp_in_frozen: float = frozen_world_dt * _last_frozen_rate
	if gp_target <= gp_in_frozen + 0.0000001 and _last_frozen_rate > 0.000001:
		var w_dt: float = gp_target / _last_frozen_rate
		return clampf(w_dt / _last_raw_dt, 0.0, _last_frozen_world_fraction)
	var rem_gp: float = maxf(0.0, gp_target - gp_in_frozen)
	if _last_free_rate > 0.000001:
		var w_dt2: float = frozen_world_dt + rem_gp / _last_free_rate
		return clampf(w_dt2 / _last_raw_dt, _last_frozen_world_fraction, 1.0)
	return clampf(_last_frozen_world_fraction, 0.0, 1.0)


## Преобразует долю внутри мирового тика [0..1] в точное локальное gameplay_time данного актора (§3.1)!
func world_fraction_to_local_time(world_frac: float) -> float:
	var wf: float = clampf(world_frac, 0.0, 1.0)
	if _last_raw_dt <= 0.000001 or _last_tick_duration <= 0.000001:
		return _gameplay_time
	if _last_frozen_world_fraction <= 0.000001:
		return _last_tick_start_time + _last_tick_duration * wf
	if wf <= _last_frozen_world_fraction:
		return _last_tick_start_time + (_last_raw_dt * wf) * _last_frozen_rate
	var gp_in_frozen: float = (_last_raw_dt * _last_frozen_world_fraction) * _last_frozen_rate
	var gp_in_free: float = (_last_raw_dt * (wf - _last_frozen_world_fraction)) * _last_free_rate
	return _last_tick_start_time + minf(_last_tick_duration, gp_in_frozen + gp_in_free)


func world_fraction_to_world_time(world_frac: float) -> float:
	return _last_world_tick_start + _last_raw_dt * clampf(world_frac, 0.0, 1.0)


func get_hitstop_remaining() -> float:
	return _hitstop_remaining


func get_hitstop_policy() -> FreezePolicy:
	return _hitstop_active_policy


func get_gameplay_time() -> float:
	return _gameplay_time


func get_combat_tick() -> int:
	return _combat_tick


func trigger_hitstop(
	duration_sec: float,
	policy: int = -1,
	intensity: float = 1.0,
	source_hit_id: int = 0
) -> bool:
	if is_nan(duration_sec) or is_inf(duration_sec) or duration_sec <= 0.00001:
		return false
	var clamped_dur: float = minf(duration_sec, max_hitstop_sec)
	var eff_policy: FreezePolicy = freeze_policy if policy < 0 else (policy as FreezePolicy)
	if is_hitstop_active():
		match stacking_policy:
			StackingPolicy.IGNORE_IF_ACTIVE:
				return false
			StackingPolicy.MAX_DURATION:
				if clamped_dur > _hitstop_remaining:
					_hitstop_remaining = clamped_dur
					_hitstop_active_policy = eff_policy
					_hitstop_intensity = clampf(intensity, 0.0, 1.0)
					_hitstop_source_id = source_hit_id
			StackingPolicy.REPLACE:
				_hitstop_remaining = clamped_dur
				_hitstop_active_policy = eff_policy
				_hitstop_intensity = clampf(intensity, 0.0, 1.0)
				_hitstop_source_id = source_hit_id
			StackingPolicy.ADDITIVE_CLAMPED:
				_hitstop_remaining = minf(max_hitstop_sec, _hitstop_remaining + clamped_dur)
				_hitstop_active_policy = eff_policy
				_hitstop_intensity = maxf(_hitstop_intensity, clampf(intensity, 0.0, 1.0))
				_hitstop_source_id = source_hit_id
	else:
		_hitstop_remaining = clamped_dur
		_hitstop_active_policy = eff_policy
		_hitstop_intensity = clampf(intensity, 0.0, 1.0)
		_hitstop_source_id = source_hit_id
	return true


func clear_hitstop() -> void:
	_hitstop_remaining = 0.0
	_hitstop_intensity = 1.0
	_hitstop_source_id = 0


## Возвращает шаги времени для 4 независимых доменов на основе входного raw_dt.
## world_tick_start / world_tick позволяют синхронизировать локальные часы актора с общим мировым доменом (§3.1).
func step(raw_dt: float, world_tick_start: float = -1.0, world_tick: int = -1) -> Dictionary:
	if is_nan(raw_dt) or is_inf(raw_dt) or raw_dt <= 0.0:
		return {
			"raw_dt": 0.0,
			"gameplay_dt": 0.0,
			"animation_dt": 0.0,
			"presentation_dt": 0.0,
			"physics_dt": 0.0,
			"hitstop_active": is_hitstop_active(),
			"combat_tick": _combat_tick,
			"world_tick": _last_world_tick,
			"world_tick_start": _last_world_tick_start,
			"world_tick_end": _world_time,
		}

	var w_start: float = world_tick_start if world_tick_start >= 0.0 else _world_time
	_last_world_tick_start = w_start
	_last_raw_dt = raw_dt
	_world_time = w_start + raw_dt
	_last_world_tick = world_tick if world_tick >= 0 else (_last_world_tick + 1)

	var pres_dt: float = raw_dt
	_presentation_time += pres_dt
	if is_paused:
		_last_tick_start_time = _gameplay_time
		_last_tick_duration = 0.0
		_last_frozen_world_fraction = 1.0
		_last_frozen_rate = 0.0
		_last_free_rate = 0.0
		return {
			"raw_dt": raw_dt,
			"gameplay_dt": 0.0,
			"animation_dt": 0.0,
			"presentation_dt": pres_dt,
			"physics_dt": 0.0,
			"hitstop_active": is_hitstop_active(),
			"combat_tick": _combat_tick,
			"world_tick": _last_world_tick,
			"world_tick_start": w_start,
			"world_tick_end": _world_time,
		}

	var eff_scale: float = maxf(0.0, time_scale)
	var scaled_dt: float = raw_dt * eff_scale
	var gp_dt: float = scaled_dt
	var anim_dt: float = scaled_dt
	var phys_dt: float = scaled_dt
	var hs_active: bool = false
	var gp_frozen_frac: float = 0.0
	var gp_frozen_rate: float = eff_scale
	var gp_free_rate: float = eff_scale

	if _hitstop_remaining > 0.00001:
		hs_active = true
		var frozen_slice: float = minf(scaled_dt, _hitstop_remaining)
		var free_slice: float = maxf(0.0, scaled_dt - frozen_slice)
		_hitstop_remaining = maxf(0.0, _hitstop_remaining - frozen_slice)
		var slow_factor: float = clampf(1.0 - _hitstop_intensity, 0.0, 1.0)
		var world_frozen_frac: float = clampf(frozen_slice / maxf(0.000001, scaled_dt), 0.0, 1.0) if scaled_dt > 0.000001 else 1.0
		match _hitstop_active_policy:
			FreezePolicy.PRESENTATION_ONLY:
				# Декоративный Hit Stop: боевое и физическое время идут полностью без искажений!
				anim_dt = frozen_slice * slow_factor + free_slice
			FreezePolicy.ACTOR_COMBAT_FREEZE:
				gp_dt = frozen_slice * slow_factor + free_slice
				anim_dt = frozen_slice * slow_factor + free_slice
				gp_frozen_frac = world_frozen_frac
				gp_frozen_rate = eff_scale * slow_factor
			FreezePolicy.FULL_ACTOR_FREEZE:
				gp_dt = frozen_slice * slow_factor + free_slice
				anim_dt = frozen_slice * slow_factor + free_slice
				phys_dt = frozen_slice * slow_factor + free_slice
				gp_frozen_frac = world_frozen_frac
				gp_frozen_rate = eff_scale * slow_factor

	var tick_start: float = _gameplay_time
	_gameplay_time += gp_dt
	_animation_time += anim_dt
	_last_tick_start_time = tick_start
	_last_tick_duration = gp_dt
	_last_frozen_world_fraction = gp_frozen_frac
	_last_frozen_rate = gp_frozen_rate
	_last_free_rate = gp_free_rate
	if gp_dt > 0.0:
		_combat_tick += 1

	return {
		"raw_dt": raw_dt,
		"gameplay_dt": gp_dt,
		"animation_dt": anim_dt,
		"presentation_dt": pres_dt,
		"physics_dt": phys_dt,
		"hitstop_active": hs_active,
		"combat_tick": _combat_tick,
		"world_tick": _last_world_tick,
		"world_tick_start": w_start,
		"world_tick_end": _world_time,
		"tick_start_time": tick_start,
		"tick_end_time": _gameplay_time,
	}


func get_debug_dict() -> Dictionary:
	return {
		"paused": is_paused,
		"time_scale": time_scale,
		"hitstop_active": is_hitstop_active(),
		"hitstop_remaining": _hitstop_remaining,
		"hitstop_policy": int(_hitstop_active_policy),
		"gameplay_time": _gameplay_time,
		"combat_tick": _combat_tick,
	}
