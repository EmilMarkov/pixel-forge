@tool
class_name PFAbilityTasks
extends RefCounted
## Полная стандартная библиотека Ability Tasks и композиторов (Pixel Forge v5.0, §25).
##
## Категории:
## - Time: WaitDelay, WaitNextTick, WaitDuration, WaitUntil
## - Animation: PlayAnimation, WaitAnimationEvent, WaitAnimationCompleted, WaitAnimationInterrupted,
##              SetAnimationLayer, SetProceduralOverride
## - Effects & Commit: ApplyEffect, RemoveEffect, CommitAbility
## - Events & State: WaitGameplayEvent, WaitTagAdded, WaitTagRemoved, WaitAttributeThreshold, SendGameplayEvent
## - Targeting: AcquireTarget, ValidateTarget, WaitTargetLost
## - Cues: ExecuteCue, AddCue, RemoveCue
## - Action: CallAction
## - Composition: Sequence, ParallelAll, Race, Branch, Timeout


# ============================================================================== 1. TIME TASKS
class WaitDelayTask extends PFAbilityTask:
	var delay_sec: float = 0.0

	func _init(p_delay: float) -> void:
		task_name = "WaitDelay(%.2fs)" % p_delay
		delay_sec = maxf(0.0, p_delay)

	func _on_start() -> void:
		if delay_sec <= 0.00001:
			complete({"elapsed": 0.0})

	func _on_tick(_dt: float) -> void:
		if elapsed_time + 0.00001 >= delay_sec:
			leftover_dt = maxf(0.0, elapsed_time - delay_sec)
			complete({"elapsed": delay_sec, "leftover_dt": leftover_dt})


class WaitNextTickTask extends PFAbilityTask:
	var _ticks: int = 0

	func _init() -> void:
		task_name = "WaitNextTick"

	func _on_tick(_dt: float) -> void:
		_ticks += 1
		if _ticks >= 1:
			complete({"ticks": _ticks})


class WaitDurationTask extends PFAbilityTask:
	var duration_sec: float = 0.0
	var on_progress_cb: Callable = Callable()

	func _init(p_dur: float, p_progress_cb: Callable = Callable()) -> void:
		task_name = "WaitDuration(%.2fs)" % p_dur
		duration_sec = maxf(0.0, p_dur)
		on_progress_cb = p_progress_cb

	func _on_start() -> void:
		if duration_sec <= 0.00001:
			if on_progress_cb.is_valid():
				on_progress_cb.call(1.0, 0.0)
			complete({"progress": 1.0, "elapsed": 0.0})

	func _on_tick(dt: float) -> void:
		var prog: float = clampf(elapsed_time / maxf(0.0001, duration_sec), 0.0, 1.0)
		if on_progress_cb.is_valid():
			on_progress_cb.call(prog, dt)
		if elapsed_time + 0.00001 >= duration_sec:
			leftover_dt = maxf(0.0, elapsed_time - duration_sec)
			complete({"progress": 1.0, "elapsed": duration_sec, "leftover_dt": leftover_dt})


class WaitUntilTask extends PFAbilityTask:
	var predicate: Callable = Callable()
	var timeout_sec: float = -1.0

	func _init(p_pred: Callable, p_timeout: float = -1.0) -> void:
		task_name = "WaitUntil"
		predicate = p_pred
		timeout_sec = p_timeout

	func _on_start() -> void:
		if not predicate.is_valid():
			fail("invalid_predicate")
			return
		if bool(predicate.call()):
			complete({"elapsed": 0.0})

	func _on_tick(_dt: float) -> void:
		if predicate.is_valid() and bool(predicate.call()):
			complete({"elapsed": elapsed_time})
		elif timeout_sec > 0.0 and elapsed_time >= timeout_sec:
			fail("timeout")


# ============================================================================== 2. ANIMATION TASKS
class PlayAnimationTask extends PFAbilityTask:
	var clip_name: String = ""
	var layer_name: String = "upper"
	var loop_mode: bool = false
	var fade_sec: float = 0.04
	var speed_scale: float = 1.0
	var cancel_policy: String = "suppress_pending"
	var allow_mode_override: bool = true
	var wait_for_finish: bool = true
	var stop_on_cancel: bool = true
	var playback_instance_id: int = 0
	var _adapter: PFAbilityAnimationAdapter = null

	func _init(
		p_clip: String,
		p_layer: String = "upper",
		p_loop: bool = false,
		p_fade: float = 0.04,
		p_speed: float = 1.0,
		p_cancel_policy: String = "suppress_pending",
		p_allow_override: bool = true,
		p_wait_finish: bool = true,
		p_stop_on_cancel: bool = true
	) -> void:
		task_name = "PlayAnimation(%s@%s)" % [p_clip, p_layer]
		clip_name = p_clip
		layer_name = p_layer
		loop_mode = p_loop
		fade_sec = p_fade
		speed_scale = p_speed
		cancel_policy = p_cancel_policy
		allow_mode_override = p_allow_override
		wait_for_finish = p_wait_finish
		stop_on_cancel = p_stop_on_cancel

	func _on_start() -> void:
		if asc == null or not asc.has_method("get_animation_adapter"):
			fail("no_animation_adapter")
			return
		_adapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter
		if _adapter == null or not _adapter.is_valid():
			fail("animation_adapter_unavailable")
			return

		if loop_mode:
			playback_instance_id = _adapter.play_loop(clip_name, layer_name, fade_sec, speed_scale, allow_mode_override)
		else:
			playback_instance_id = _adapter.play_oneshot(clip_name, layer_name, fade_sec, speed_scale, cancel_policy, allow_mode_override)

		if playback_instance_id <= 0:
			fail("play_failed:" + clip_name)
			return

		# Защита от синхронной отмены способности/задачи прямо внутри play_oneshot()/play_loop() (v5.0.1 §11, §33)!
		if state != TaskState.RUNNING or ability_instance == null or not bool(ability_instance.call("is_active")):
			if _adapter != null and _adapter.is_valid() and _adapter.is_instance_active(playback_instance_id):
				_adapter.interrupt_instance(playback_instance_id, layer_name, "cancelled_during_anim_start", 0.03, cancel_policy)
			return

		if ability_instance.has_method("register_owned_animation"):
			var reg_ok: bool = bool(ability_instance.call("register_owned_animation", playback_instance_id, layer_name, cancel_policy))
			if not reg_ok:
				# Способность была отменена синхронно во время запуска анимации — компенсационная остановка уже выполнена!
				cancel("owner_terminated_during_anim_start")
				return

		# Защита от синхронного завершения/прерывания клипа прямо внутри play_oneshot() (v5.0.1 §33)!
		if not loop_mode and not _adapter.is_instance_active(playback_instance_id):
			var st: Dictionary = _adapter.get_instance_state(playback_instance_id)
			if bool(st.get("is_completed", false)) or not wait_for_finish:
				complete({"playback_instance_id": playback_instance_id, "clip": clip_name, "layer": layer_name, "completed": bool(st.get("is_completed", false)), "synchronous": true})
			else:
				fail("animation_terminated_synchronously:" + String(st.get("state_name", "")))
			return

		if not wait_for_finish or loop_mode:
			complete({"playback_instance_id": playback_instance_id, "clip": clip_name, "layer": layer_name})
			return

		_adapter.playback_completed.connect(_on_anim_completed)
		_adapter.playback_interrupted.connect(_on_anim_interrupted)

	func _on_anim_completed(_ln: String, _cn: String, iid: int) -> void:
		if state != TaskState.RUNNING or iid != playback_instance_id:
			return
		complete({"playback_instance_id": iid, "clip": clip_name, "layer": layer_name, "completed": true})

	func _on_anim_interrupted(_ln: String, _cn: String, iid: int, reason: String) -> void:
		if state != TaskState.RUNNING or iid != playback_instance_id:
			return
		fail("animation_interrupted:" + reason)

	func _on_cleanup() -> void:
		if _adapter != null:
			if _adapter.playback_completed.is_connected(_on_anim_completed):
				_adapter.playback_completed.disconnect(_on_anim_completed)
			if _adapter.playback_interrupted.is_connected(_on_anim_interrupted):
				_adapter.playback_interrupted.disconnect(_on_anim_interrupted)
			if state == TaskState.CANCELLED and stop_on_cancel and playback_instance_id > 0:
				_adapter.interrupt_instance(playback_instance_id, layer_name, "task_cancelled", 0.03, cancel_policy)


class WaitAnimationEventTask extends PFAbilityTask:
	var event_name: String = ""
	var playback_instance_id: int = 0
	var timeout_sec: float = -1.0
	var _adapter: PFAbilityAnimationAdapter = null

	func _init(p_event: String, p_inst_id: int = 0, p_timeout: float = -1.0) -> void:
		task_name = "WaitAnimEvent(%s#%d)" % [p_event, p_inst_id]
		event_name = p_event
		playback_instance_id = p_inst_id
		timeout_sec = p_timeout

	func _on_start() -> void:
		if asc == null or not asc.has_method("get_animation_adapter"):
			fail("no_animation_adapter")
			return
		_adapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter
		if _adapter == null or not _adapter.is_valid():
			fail("animation_adapter_unavailable")
			return
		if playback_instance_id <= 0 and ability_instance != null and ability_instance.has_method("get_last_owned_animation_id"):
			playback_instance_id = int(ability_instance.call("get_last_owned_animation_id"))
		_adapter.animation_event_received.connect(_on_anim_event)
		_adapter.playback_interrupted.connect(_on_anim_interrupted)
		_adapter.playback_completed.connect(_on_anim_completed)

	func _on_tick(_dt: float) -> void:
		if timeout_sec > 0.0 and elapsed_time >= timeout_sec:
			fail("timeout")

	func _on_anim_event(info: Dictionary) -> void:
		if state != TaskState.RUNNING:
			return
		var ev_inst: int = int(info.get("playback_instance_id", 0))
		if playback_instance_id > 0 and ev_inst != playback_instance_id:
			return
		var ev_nm: String = String(info.get("event", ""))
		if event_name != "" and ev_nm != event_name:
			return
		complete({"event_info": info.duplicate(true), "event": ev_nm, "playback_instance_id": ev_inst})

	func _on_anim_interrupted(_ln: String, _cn: String, iid: int, reason: String) -> void:
		if state != TaskState.RUNNING:
			return
		if playback_instance_id > 0 and iid == playback_instance_id:
			fail("animation_interrupted:" + reason)

	func _on_anim_completed(_ln: String, _cn: String, iid: int) -> void:
		if state != TaskState.RUNNING:
			return
		if playback_instance_id > 0 and iid == playback_instance_id:
			fail("animation_completed_before_event")

	func _on_cleanup() -> void:
		if _adapter != null:
			if _adapter.animation_event_received.is_connected(_on_anim_event):
				_adapter.animation_event_received.disconnect(_on_anim_event)
			if _adapter.playback_interrupted.is_connected(_on_anim_interrupted):
				_adapter.playback_interrupted.disconnect(_on_anim_interrupted)
			if _adapter.playback_completed.is_connected(_on_anim_completed):
				_adapter.playback_completed.disconnect(_on_anim_completed)


class WaitAnimationCompletedTask extends PFAbilityTask:
	var playback_instance_id: int = 0
	var _adapter: PFAbilityAnimationAdapter = null

	func _init(p_inst_id: int = 0) -> void:
		task_name = "WaitAnimCompleted(#%d)" % p_inst_id
		playback_instance_id = p_inst_id

	func _on_start() -> void:
		if asc == null or not asc.has_method("get_animation_adapter"):
			fail("no_animation_adapter")
			return
		_adapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter
		if _adapter == null or not _adapter.is_valid():
			fail("animation_adapter_unavailable")
			return
		if playback_instance_id <= 0 and ability_instance != null and ability_instance.has_method("get_last_owned_animation_id"):
			playback_instance_id = int(ability_instance.call("get_last_owned_animation_id"))
		if playback_instance_id > 0 and not _adapter.is_instance_active(playback_instance_id):
			var st: Dictionary = _adapter.get_instance_state(playback_instance_id)
			if bool(st.get("is_completed", false)):
				complete({"playback_instance_id": playback_instance_id})
			else:
				fail("already_terminated:" + String(st.get("state_name", "")))
			return
		_adapter.playback_completed.connect(_on_completed)
		_adapter.playback_interrupted.connect(_on_interrupted)

	func _on_completed(_ln: String, _cn: String, iid: int) -> void:
		if state == TaskState.RUNNING and (playback_instance_id <= 0 or iid == playback_instance_id):
			complete({"playback_instance_id": iid})

	func _on_interrupted(_ln: String, _cn: String, iid: int, reason: String) -> void:
		if state == TaskState.RUNNING and (playback_instance_id <= 0 or iid == playback_instance_id):
			fail("interrupted:" + reason)

	func _on_cleanup() -> void:
		if _adapter != null:
			if _adapter.playback_completed.is_connected(_on_completed):
				_adapter.playback_completed.disconnect(_on_completed)
			if _adapter.playback_interrupted.is_connected(_on_interrupted):
				_adapter.playback_interrupted.disconnect(_on_interrupted)


class WaitAnimationInterruptedTask extends PFAbilityTask:
	var playback_instance_id: int = 0
	var _adapter: PFAbilityAnimationAdapter = null

	func _init(p_inst_id: int = 0) -> void:
		task_name = "WaitAnimInterrupted(#%d)" % p_inst_id
		playback_instance_id = p_inst_id

	func _on_start() -> void:
		if asc == null or not asc.has_method("get_animation_adapter"):
			fail("no_animation_adapter")
			return
		_adapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter
		if _adapter == null or not _adapter.is_valid():
			fail("animation_adapter_unavailable")
			return
		if playback_instance_id <= 0 and ability_instance != null and ability_instance.has_method("get_last_owned_animation_id"):
			playback_instance_id = int(ability_instance.call("get_last_owned_animation_id"))
		_adapter.playback_interrupted.connect(_on_interrupted)
		_adapter.playback_completed.connect(_on_completed)

	func _on_interrupted(_ln: String, _cn: String, iid: int, reason: String) -> void:
		if state == TaskState.RUNNING and (playback_instance_id <= 0 or iid == playback_instance_id):
			complete({"playback_instance_id": iid, "reason": reason})

	func _on_completed(_ln: String, _cn: String, iid: int) -> void:
		if state == TaskState.RUNNING and (playback_instance_id <= 0 or iid == playback_instance_id):
			fail("completed_without_interrupt")

	func _on_cleanup() -> void:
		if _adapter != null:
			if _adapter.playback_interrupted.is_connected(_on_interrupted):
				_adapter.playback_interrupted.disconnect(_on_interrupted)
			if _adapter.playback_completed.is_connected(_on_completed):
				_adapter.playback_completed.disconnect(_on_completed)


class SetAnimationLayerTask extends PFAbilityTask:
	var layer_name: String = "upper"
	var weight: float = -1.0
	var speed: float = -1.0

	func _init(p_layer: String, p_weight: float = -1.0, p_speed: float = -1.0) -> void:
		task_name = "SetAnimLayer(%s)" % p_layer
		layer_name = p_layer
		weight = p_weight
		speed = p_speed

	func _on_start() -> void:
		var adapter: PFAbilityAnimationAdapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter if (asc != null and asc.has_method("get_animation_adapter")) else null
		if adapter != null and adapter.is_valid():
			if weight >= 0.0:
				adapter.set_layer_weight(layer_name, weight)
			if speed >= 0.0:
				adapter.set_layer_speed(layer_name, speed)
		complete({"layer": layer_name})


class SetProceduralOverrideTask extends PFAbilityTask:
	var override_kind: String = "ik_disabled"
	var override_value: Variant = true
	var auto_clear_on_ability_end: bool = true

	func _init(p_kind: String, p_val: Variant, p_auto_clear: bool = true) -> void:
		task_name = "SetProcOverride(%s)" % p_kind
		override_kind = p_kind
		override_value = p_val
		auto_clear_on_ability_end = p_auto_clear

	func _on_start() -> void:
		var adapter: PFAbilityAnimationAdapter = asc.call("get_animation_adapter") as PFAbilityAnimationAdapter if (asc != null and asc.has_method("get_animation_adapter")) else null
		var owner_id: String = "ability:%d" % int(ability_instance.get("activation_id")) if ability_instance != null else "task"
		var ok: bool = false
		if adapter != null and adapter.is_valid():
			ok = adapter.set_procedural_override(override_kind, override_value, owner_id)
			if ok and auto_clear_on_ability_end and ability_instance != null and ability_instance.has_method("register_owned_procedural_override"):
				ability_instance.call("register_owned_procedural_override", override_kind)
		complete({"applied": ok, "kind": override_kind})


# ============================================================================== 3. EFFECTS & COMMIT TASKS
class ApplyEffectTask extends PFAbilityTask:
	var effect: PFGameplayEffect = null
	var apply_to_targets: bool = false
	var bind_to_ability_lifetime: bool = false
	var set_by_caller: Dictionary = {}

	func _init(p_effect: PFGameplayEffect, p_to_targets: bool = false, p_bind_lifetime: bool = false, p_sbc: Dictionary = {}) -> void:
		task_name = "ApplyEffect(%s)" % (p_effect.effect_id if p_effect != null else "null")
		effect = p_effect
		apply_to_targets = p_to_targets
		bind_to_ability_lifetime = p_bind_lifetime
		set_by_caller = p_sbc.duplicate(true)

	func _on_start() -> void:
		if effect == null or asc == null:
			fail("invalid_effect_or_asc")
			return
		if ability_instance != null and not bool(ability_instance.call("is_active")):
			cancel("ability_not_active")
			return
		var handles: Array[int] = []
		var act_id: int = int(ability_instance.get("activation_id")) if ability_instance != null else 0
		var base_ctx: PFGameplayContext = ability_instance.get("context") as PFGameplayContext if ability_instance != null else null
		if apply_to_targets:
			var td: PFTargetData2D = ability_instance.get("target_data") as PFTargetData2D if ability_instance != null else null
			if td != null:
				for t_asc in td.get_ascs():
					if state != TaskState.RUNNING or (ability_instance != null and not bool(ability_instance.call("is_active"))):
						return
					var spec: PFGameplayEffectSpec = asc.call("make_effect_spec", effect, base_ctx) as PFGameplayEffectSpec
					spec.owner_ability_activation_id = act_id
					spec.bound_to_ability_lifetime = bind_to_ability_lifetime
					for k in set_by_caller.keys():
						spec.set_magnitude(String(k), float(set_by_caller[k]))
					var res: Dictionary = asc.call("apply_effect_spec_to_target_ex", spec, t_asc) as Dictionary
					var ah: int = int(res.get("active_effect_handle", 0))
					var lid: int = int(res.get("lease_id", 0))
					if bool(res.get("success", false)) and ah > 0:
						handles.append(ah)
						if bind_to_ability_lifetime and ability_instance != null and ability_instance.has_method("register_owned_effect"):
							ability_instance.call("register_owned_effect", ah, t_asc, lid)
		else:
			var spec: PFGameplayEffectSpec = asc.call("make_effect_spec", effect, base_ctx) as PFGameplayEffectSpec
			spec.owner_ability_activation_id = act_id
			spec.bound_to_ability_lifetime = bind_to_ability_lifetime
			for k in set_by_caller.keys():
				spec.set_magnitude(String(k), float(set_by_caller[k]))
			var res: Dictionary = asc.call("apply_effect_spec_to_self_ex", spec) as Dictionary
			var ah: int = int(res.get("active_effect_handle", 0))
			var lid: int = int(res.get("lease_id", 0))
			if bool(res.get("success", false)) and ah > 0:
				handles.append(ah)
				if bind_to_ability_lifetime and ability_instance != null and ability_instance.has_method("register_owned_effect"):
					ability_instance.call("register_owned_effect", ah, asc, lid)
		if state == TaskState.RUNNING:
			complete({"handles": handles, "count": handles.size()})


class RemoveEffectTask extends PFAbilityTask:
	var effect_handle: int = 0
	var effect_tag: String = ""

	func _init(p_handle: int = 0, p_tag: String = "") -> void:
		task_name = "RemoveEffect"
		effect_handle = p_handle
		effect_tag = p_tag

	func _on_start() -> void:
		if asc == null:
			fail("no_asc")
			return
		var removed: int = 0
		if effect_handle > 0:
			if bool(asc.call("remove_effect_by_handle", effect_handle)):
				removed = 1
		elif effect_tag != "":
			removed = int(asc.call("remove_effects_with_tags", PackedStringArray([effect_tag])))
		complete({"removed": removed})


class CommitAbilityTask extends PFAbilityTask:
	func _init() -> void:
		task_name = "CommitAbility"

	func _on_start() -> void:
		if ability_instance == null or not ability_instance.has_method("commit"):
			fail("no_ability_instance")
			return
		if bool(ability_instance.call("commit")):
			complete({"committed": true})
		else:
			fail("commit_failed")


# ============================================================================== 4. GAMEPLAY EVENTS & STATE TASKS
class WaitGameplayEventTask extends PFAbilityTask:
	var event_tag: String = ""
	var exact_match: bool = false
	var filter_cb: Callable = Callable()

	func _init(p_tag: String, p_exact: bool = false, p_filter: Callable = Callable()) -> void:
		task_name = "WaitGameplayEvent(%s)" % p_tag
		event_tag = p_tag
		exact_match = p_exact
		filter_cb = p_filter

	func _on_start() -> void:
		if asc == null:
			fail("no_asc")
			return
		asc.connect("gameplay_event_received", _on_event)

	func _on_event(ev: PFGameplayEvent) -> void:
		if state != TaskState.RUNNING or ev == null:
			return
		if event_tag != "" and not ev.matches_tag(event_tag, exact_match):
			return
		if filter_cb.is_valid() and not bool(filter_cb.call(ev)):
			return
		complete({"event": ev, "event_tag": ev.event_tag, "magnitude": ev.magnitude})

	func _on_cleanup() -> void:
		if asc != null and is_instance_valid(asc) and asc.is_connected("gameplay_event_received", _on_event):
			asc.disconnect("gameplay_event_received", _on_event)


class WaitTagAddedTask extends PFAbilityTask:
	var tag: String = ""
	var exact_match: bool = false
	var trigger_if_present: bool = false
	var _tags: PFGameplayTagContainer = null

	func _init(p_tag: String, p_exact: bool = false, p_if_present: bool = false) -> void:
		task_name = "WaitTagAdded(%s)" % p_tag
		tag = p_tag
		exact_match = p_exact
		trigger_if_present = p_if_present

	func _on_start() -> void:
		_tags = asc.get("tags") as PFGameplayTagContainer if asc != null else null
		if _tags == null:
			fail("no_tag_container")
			return
		var already: bool = _tags.has_tag_exact(tag) if exact_match else _tags.has_tag(tag)
		if trigger_if_present and already:
			complete({"tag": tag, "immediate": true})
			return
		_tags.tag_added.connect(_on_tag_added)

	func _on_tag_added(added_tag: String, _cnt: int, source_id: String) -> void:
		if state != TaskState.RUNNING:
			return
		var matched: bool = (added_tag == PFGameplayTagContainer.normalize_tag(tag)) if exact_match else PFGameplayTagContainer.tag_matches_hierarchy(added_tag, tag)
		if matched:
			complete({"tag": added_tag, "source_id": source_id})

	func _on_cleanup() -> void:
		if _tags != null and _tags.tag_added.is_connected(_on_tag_added):
			_tags.tag_added.disconnect(_on_tag_added)


class WaitTagRemovedTask extends PFAbilityTask:
	var tag: String = ""
	var exact_match: bool = false
	var trigger_if_absent: bool = false
	var _tags: PFGameplayTagContainer = null

	func _init(p_tag: String, p_exact: bool = false, p_if_absent: bool = false) -> void:
		task_name = "WaitTagRemoved(%s)" % p_tag
		tag = p_tag
		exact_match = p_exact
		trigger_if_absent = p_if_absent

	func _on_start() -> void:
		_tags = asc.get("tags") as PFGameplayTagContainer if asc != null else null
		if _tags == null:
			fail("no_tag_container")
			return
		var present: bool = _tags.has_tag_exact(tag) if exact_match else _tags.has_tag(tag)
		if trigger_if_absent and not present:
			complete({"tag": tag, "immediate": true})
			return
		_tags.tag_removed.connect(_on_tag_removed)

	func _on_tag_removed(rem_tag: String, source_id: String) -> void:
		if state != TaskState.RUNNING:
			return
		var still_present: bool = _tags.has_tag_exact(tag) if exact_match else _tags.has_tag(tag)
		if not still_present:
			complete({"tag": rem_tag, "source_id": source_id})

	func _on_cleanup() -> void:
		if _tags != null and _tags.tag_removed.is_connected(_on_tag_removed):
			_tags.tag_removed.disconnect(_on_tag_removed)


class WaitAttributeThresholdTask extends PFAbilityTask:
	var attribute_id: String = ""
	var threshold: float = 0.0
	var comparison: String = "<="
	var _attr_set: PFAttributeSet = null

	func _init(p_attr: String, p_thresh: float, p_cmp: String = "<=") -> void:
		task_name = "WaitAttr(%s%s%.1f)" % [p_attr, p_cmp, p_thresh]
		attribute_id = p_attr
		threshold = p_thresh
		comparison = p_cmp

	func _check(v: float) -> bool:
		match comparison:
			"<": return v < threshold
			"<=": return v <= threshold + 0.00001
			">": return v > threshold
			">=": return v >= threshold - 0.00001
			"==": return absf(v - threshold) <= 0.0001
		return false

	func _on_start() -> void:
		_attr_set = asc.get("attributes") as PFAttributeSet if asc != null else null
		if _attr_set == null:
			fail("no_attributes")
			return
		var cur: float = _attr_set.get_value(attribute_id)
		if _check(cur):
			complete({"attribute_id": attribute_id, "value": cur})
			return
		_attr_set.attribute_changed.connect(_on_attr_changed)

	func _on_attr_changed(info: Dictionary) -> void:
		if state != TaskState.RUNNING or String(info.get("attribute_id", "")) != attribute_id:
			return
		var v: float = float(info.get("new_value", 0.0))
		if _check(v):
			complete({"attribute_id": attribute_id, "value": v})

	func _on_cleanup() -> void:
		if _attr_set != null and _attr_set.attribute_changed.is_connected(_on_attr_changed):
			_attr_set.attribute_changed.disconnect(_on_attr_changed)


class SendGameplayEventTask extends PFAbilityTask:
	var event_tag: String = ""
	var send_to_targets: bool = false
	var magnitude: float = 0.0
	var payload: Dictionary = {}

	func _init(p_tag: String, p_to_targets: bool = false, p_mag: float = 0.0, p_payload: Dictionary = {}) -> void:
		task_name = "SendEvent(%s)" % p_tag
		event_tag = p_tag
		send_to_targets = p_to_targets
		magnitude = p_mag
		payload = p_payload.duplicate(true)

	func _on_start() -> void:
		if asc == null:
			fail("no_asc")
			return
		var ctx: PFGameplayContext = ability_instance.get("context") as PFGameplayContext if ability_instance != null else null
		if send_to_targets:
			var td: PFTargetData2D = ability_instance.get("target_data") as PFTargetData2D if ability_instance != null else null
			if td != null:
				for t_asc in td.get_ascs():
					t_asc.call("send_gameplay_event", event_tag, magnitude, payload, ctx)
		else:
			asc.call("send_gameplay_event", event_tag, magnitude, payload, ctx)
		complete({"event_tag": event_tag})


# ============================================================================== 5. TARGETING TASKS
class AcquireTargetTask extends PFAbilityTask:
	var query: PFTargetingQuery2D = null
	var overrides: Dictionary = {}
	var fail_if_empty: bool = false

	func _init(p_query: PFTargetingQuery2D, p_overrides: Dictionary = {}, p_fail_empty: bool = false) -> void:
		task_name = "AcquireTarget"
		query = p_query
		overrides = p_overrides.duplicate(true)
		fail_if_empty = p_fail_empty

	func _on_start() -> void:
		if query == null or asc == null:
			fail("invalid_query_or_asc")
			return
		var owner_n: Node = asc.call("get_owner_actor") as Node
		var td: PFTargetData2D = query.execute(owner_n, asc, overrides)
		if ability_instance != null:
			ability_instance.set("target_data", td)
		if fail_if_empty and not td.has_targets():
			fail("no_targets_found")
			return
		complete({"target_data": td, "count": td.get_count()})


class ValidateTargetTask extends PFAbilityTask:
	var max_distance_px: float = -1.0
	var required_tags: PackedStringArray = PackedStringArray()
	var blocked_tags: PackedStringArray = PackedStringArray(["state.dead"])
	var fail_if_empty: bool = true

	func _init(p_max_dist: float = -1.0, p_req: PackedStringArray = PackedStringArray(), p_blk: PackedStringArray = PackedStringArray(["state.dead"]), p_fail_empty: bool = true) -> void:
		task_name = "ValidateTarget"
		max_distance_px = p_max_dist
		required_tags = p_req
		blocked_tags = p_blk
		fail_if_empty = p_fail_empty

	func _on_start() -> void:
		var td: PFTargetData2D = ability_instance.get("target_data") as PFTargetData2D if ability_instance != null else null
		if td == null:
			if fail_if_empty:
				fail("no_target_data")
			else:
				complete({"remaining": 0})
			return
		var owner_n: Node = asc.call("get_owner_actor") as Node if asc != null else null
		var orig: Variant = (owner_n as Node2D).global_position if (owner_n is Node2D) else null
		var rem: int = td.revalidate(max_distance_px, orig, required_tags, blocked_tags)
		if fail_if_empty and rem <= 0:
			fail("targets_invalidated")
			return
		complete({"remaining": rem})


class WaitTargetLostTask extends PFAbilityTask:
	var max_distance_px: float = -1.0
	var blocked_tags: PackedStringArray = PackedStringArray(["state.dead"])

	func _init(p_max_dist: float = -1.0, p_blk: PackedStringArray = PackedStringArray(["state.dead"])) -> void:
		task_name = "WaitTargetLost"
		max_distance_px = p_max_dist
		blocked_tags = p_blk

	func _on_tick(_dt: float) -> void:
		var td: PFTargetData2D = ability_instance.get("target_data") as PFTargetData2D if ability_instance != null else null
		if td == null:
			complete({"reason": "no_target_data"})
			return
		var owner_n: Node = asc.call("get_owner_actor") as Node if asc != null else null
		var orig: Variant = (owner_n as Node2D).global_position if (owner_n is Node2D) else null
		if td.revalidate(max_distance_px, orig, PackedStringArray(), blocked_tags) <= 0:
			complete({"reason": "target_lost"})


# ============================================================================== 6. CUE & ACTION TASKS
class ExecuteCueTask extends PFAbilityTask:
	var cue_or_tag: Variant = null
	var params: Dictionary = {}

	func _init(p_cue: Variant, p_params: Dictionary = {}) -> void:
		task_name = "ExecuteCue"
		cue_or_tag = p_cue
		params = p_params.duplicate(true)

	func _on_start() -> void:
		if asc != null and asc.has_method("execute_gameplay_cue"):
			var ctx: PFGameplayContext = ability_instance.get("context") as PFGameplayContext if ability_instance != null else null
			asc.call("execute_gameplay_cue", cue_or_tag, ctx, params)
		complete({})


class AddCueTask extends PFAbilityTask:
	var cue_or_tag: Variant = null
	var params: Dictionary = {}
	var bind_lifetime: bool = true

	func _init(p_cue: Variant, p_params: Dictionary = {}, p_bind: bool = true) -> void:
		task_name = "AddCue"
		cue_or_tag = p_cue
		params = p_params.duplicate(true)
		bind_lifetime = p_bind

	func _on_start() -> void:
		var handle: int = 0
		if asc != null and asc.has_method("add_gameplay_cue"):
			var ctx: PFGameplayContext = ability_instance.get("context") as PFGameplayContext if ability_instance != null else null
			var owner_h: Variant = ("ability:%d" % int(ability_instance.get("activation_id"))) if (bind_lifetime and ability_instance != null) else null
			handle = int(asc.call("add_gameplay_cue", cue_or_tag, ctx, owner_h, params))
			if handle > 0 and bind_lifetime and ability_instance != null and ability_instance.has_method("register_owned_cue"):
				ability_instance.call("register_owned_cue", handle)
		complete({"cue_handle": handle})


class RemoveCueTask extends PFAbilityTask:
	var cue_handle: int = 0

	func _init(p_handle: int) -> void:
		task_name = "RemoveCue"
		cue_handle = p_handle

	func _on_start() -> void:
		var ok: bool = false
		if asc != null and asc.has_method("remove_gameplay_cue") and cue_handle > 0:
			ok = bool(asc.call("remove_gameplay_cue", cue_handle))
		complete({"removed": ok})


class CallActionTask extends PFAbilityTask:
	var action: Callable = Callable()

	func _init(p_action: Callable, p_label: String = "Action") -> void:
		task_name = "CallAction(%s)" % p_label
		action = p_action

	func _on_start() -> void:
		if not action.is_valid():
			fail("invalid_action")
			return
		var res: Variant = action.call(ability_instance, asc)
		if res is bool and not bool(res):
			fail("action_returned_false")
			return
		complete({"result": res})


	func _on_cleanup() -> void:
		action = Callable()


# ============================================================================== 7. COMPOSITION TASKS (§25.7)
class SequenceTask extends PFAbilityTask:
	var children: Array[PFAbilityTask] = []
	var _index: int = 0
	var _current: PFAbilityTask = null
	var _results: Array[Dictionary] = []

	func _init(p_tasks: Array[PFAbilityTask]) -> void:
		task_name = "Sequence(%d)" % p_tasks.size()
		children = p_tasks

	func _on_start() -> void:
		_index = 0
		_results.clear()
		_advance()

	func _advance() -> void:
		if state != TaskState.RUNNING:
			return
		while _index < children.size():
			var next_t: PFAbilityTask = children[_index]
			_index += 1
			if next_t == null:
				continue
			_current = next_t
			_current.task_completed.connect(_on_child_completed)
			_current.task_failed.connect(_on_child_failed)
			_current.task_cancelled.connect(_on_child_cancelled)
			_current.start(ability_instance, asc)
			if _current == null or _current.is_finished():
				# Синхронное завершение уже обработалось сигналом
				if state != TaskState.RUNNING:
					return
				continue
			return
		if state == TaskState.RUNNING:
			complete({"results": _results})

	func _on_tick(dt: float) -> void:
		var rem_dt: float = dt
		var step_guard: int = 0
		while state == TaskState.RUNNING and _current != null and _current.is_running() and rem_dt > 0.00001 and step_guard < 32:
			step_guard += 1
			var cur_ref: PFAbilityTask = _current
			cur_ref.tick(rem_dt)
			# Перенос остатка времени между последовательными задачами без искусственной задержки на лишний кадр (v5.0.1 §25)!
			if cur_ref.state == TaskState.COMPLETED and cur_ref.leftover_dt > 0.00001:
				rem_dt = cur_ref.leftover_dt
				cur_ref.leftover_dt = 0.0
				if state == TaskState.COMPLETED:
					leftover_dt = rem_dt
					break
			else:
				rem_dt = 0.0
				break

	func _detach_current() -> void:
		if _current != null:
			if _current.task_completed.is_connected(_on_child_completed):
				_current.task_completed.disconnect(_on_child_completed)
			if _current.task_failed.is_connected(_on_child_failed):
				_current.task_failed.disconnect(_on_child_failed)
			if _current.task_cancelled.is_connected(_on_child_cancelled):
				_current.task_cancelled.disconnect(_on_child_cancelled)

	func _on_child_completed(res: Dictionary) -> void:
		if state != TaskState.RUNNING:
			return
		_results.append(res)
		_detach_current()
		_current = null
		_advance()

	func _on_child_failed(reason: String) -> void:
		if state != TaskState.RUNNING:
			return
		_detach_current()
		_current = null
		fail(reason)

	func _on_child_cancelled(reason: String) -> void:
		if state != TaskState.RUNNING:
			return
		_detach_current()
		_current = null
		cancel(reason)

	func _on_cleanup() -> void:
		var c: PFAbilityTask = _current
		_detach_current()
		_current = null
		if c != null and c.is_running():
			c.cancel("sequence_cleanup")
		children.clear()


class ParallelAllTask extends PFAbilityTask:
	var children: Array[PFAbilityTask] = []
	var _completed_count: int = 0
	var _results: Array[Dictionary] = []
	var _bound_done_cbs: Array[Callable] = []

	func _init(p_tasks: Array[PFAbilityTask]) -> void:
		task_name = "ParallelAll(%d)" % p_tasks.size()
		children = p_tasks

	func _on_start() -> void:
		_completed_count = 0
		_results.clear()
		_bound_done_cbs.clear()
		var valid_children: Array[PFAbilityTask] = []
		for ch in children:
			if ch != null:
				valid_children.append(ch)
		children = valid_children
		if children.is_empty():
			complete({"results": []})
			return
		for i in children.size():
			_results.append({})
			_bound_done_cbs.append(_on_child_done.bind(i))
		for i in children.size():
			if state != TaskState.RUNNING:
				break
			var ch: PFAbilityTask = children[i]
			ch.task_completed.connect(_bound_done_cbs[i])
			ch.task_failed.connect(_on_child_fail)
			ch.start(ability_instance, asc)

	func _on_tick(dt: float) -> void:
		for ch in children:
			if state != TaskState.RUNNING:
				break
			if ch.is_running():
				ch.tick(dt)

	func _on_child_done(res: Dictionary, idx: int) -> void:
		if state != TaskState.RUNNING:
			return
		_results[idx] = res
		_completed_count += 1
		if _completed_count >= children.size():
			complete({"results": _results})

	func _on_child_fail(reason: String) -> void:
		if state != TaskState.RUNNING:
			return
		fail(reason)

	func _on_cleanup() -> void:
		for i in children.size():
			var ch: PFAbilityTask = children[i]
			if ch != null:
				if i < _bound_done_cbs.size() and ch.task_completed.is_connected(_bound_done_cbs[i]):
					ch.task_completed.disconnect(_bound_done_cbs[i])
				if ch.task_failed.is_connected(_on_child_fail):
					ch.task_failed.disconnect(_on_child_fail)
				if ch.is_running():
					ch.cancel("parallel_cleanup")
		_bound_done_cbs.clear()
		children.clear()


class RaceTask extends PFAbilityTask:
	var children: Array[PFAbilityTask] = []
	var winner_index: int = -1
	var _win_cbs: Array[Callable] = []
	var _fail_cbs: Array[Callable] = []

	func _init(p_tasks: Array[PFAbilityTask]) -> void:
		task_name = "Race(%d)" % p_tasks.size()
		children = p_tasks

	func _on_start() -> void:
		winner_index = -1
		_win_cbs.clear()
		_fail_cbs.clear()
		var valid: Array[PFAbilityTask] = []
		for ch in children:
			if ch != null:
				valid.append(ch)
		children = valid
		if children.is_empty():
			fail("empty_race")
			return
		for i in children.size():
			_win_cbs.append(_on_winner.bind(i))
			_fail_cbs.append(_on_branch_failed.bind(i))
		for i in children.size():
			if state != TaskState.RUNNING:
				break
			var ch: PFAbilityTask = children[i]
			ch.task_completed.connect(_win_cbs[i])
			ch.task_failed.connect(_fail_cbs[i])
			ch.start(ability_instance, asc)

	func _on_tick(dt: float) -> void:
		for ch in children:
			if state != TaskState.RUNNING:
				break
			if ch.is_running():
				ch.tick(dt)

	func _on_winner(res: Dictionary, idx: int) -> void:
		if state != TaskState.RUNNING:
			return
		winner_index = idx
		for i in children.size():
			if i != idx and children[i].is_running():
				children[i].cancel("race_lost")
		complete({"winner_index": idx, "winner_result": res})

	func _on_branch_failed(reason: String, _idx: int) -> void:
		if state != TaskState.RUNNING:
			return
		for ch in children:
			if ch.is_running():
				return
		fail("all_race_branches_failed:" + reason)

	func _on_cleanup() -> void:
		for i in children.size():
			var ch: PFAbilityTask = children[i]
			if ch != null:
				if i < _win_cbs.size() and ch.task_completed.is_connected(_win_cbs[i]):
					ch.task_completed.disconnect(_win_cbs[i])
				if i < _fail_cbs.size() and ch.task_failed.is_connected(_fail_cbs[i]):
					ch.task_failed.disconnect(_fail_cbs[i])
				if ch.is_running():
					ch.cancel("race_cleanup")
		_win_cbs.clear()
		_fail_cbs.clear()
		children.clear()


class BranchTask extends PFAbilityTask:
	var condition: Callable = Callable()
	var true_branch: PFAbilityTask = null
	var false_branch: PFAbilityTask = null
	var _active_branch: PFAbilityTask = null
	var _cond_val: bool = false

	func _init(p_cond: Callable, p_true: PFAbilityTask, p_false: PFAbilityTask = null) -> void:
		task_name = "Branch"
		condition = p_cond
		true_branch = p_true
		false_branch = p_false

	func _on_start() -> void:
		_cond_val = condition.is_valid() and bool(condition.call(ability_instance, asc))
		_active_branch = true_branch if _cond_val else false_branch
		if _active_branch == null:
			complete({"branch": _cond_val})
			return
		_active_branch.task_completed.connect(_on_br_complete)
		_active_branch.task_failed.connect(_on_br_fail)
		_active_branch.task_cancelled.connect(_on_br_cancel)
		_active_branch.start(ability_instance, asc)

	func _on_br_complete(r: Dictionary) -> void:
		if state == TaskState.RUNNING:
			complete({"branch": _cond_val, "result": r})

	func _on_br_fail(rsn: String) -> void:
		if state == TaskState.RUNNING:
			fail(rsn)

	func _on_br_cancel(rsn: String) -> void:
		if state == TaskState.RUNNING:
			cancel(rsn)

	func _on_tick(dt: float) -> void:
		if _active_branch != null and _active_branch.is_running():
			_active_branch.tick(dt)

	func _on_cleanup() -> void:
		if _active_branch != null:
			if _active_branch.task_completed.is_connected(_on_br_complete):
				_active_branch.task_completed.disconnect(_on_br_complete)
			if _active_branch.task_failed.is_connected(_on_br_fail):
				_active_branch.task_failed.disconnect(_on_br_fail)
			if _active_branch.task_cancelled.is_connected(_on_br_cancel):
				_active_branch.task_cancelled.disconnect(_on_br_cancel)
			if _active_branch.is_running():
				_active_branch.cancel("branch_cleanup")
		_active_branch = null
		true_branch = null
		false_branch = null
		condition = Callable()


class TimeoutTask extends PFAbilityTask:
	var inner_task: PFAbilityTask = null
	var timeout_sec: float = 1.0
	var fail_on_timeout: bool = true

	func _init(p_inner: PFAbilityTask, p_timeout: float, p_fail: bool = true) -> void:
		task_name = "Timeout(%.2fs)" % p_timeout
		inner_task = p_inner
		timeout_sec = maxf(0.0, p_timeout)
		fail_on_timeout = p_fail

	func _on_start() -> void:
		if inner_task == null:
			fail("null_inner_task")
			return
		inner_task.task_completed.connect(_on_inner_complete)
		inner_task.task_failed.connect(_on_inner_fail)
		inner_task.task_cancelled.connect(_on_inner_cancel)
		inner_task.start(ability_instance, asc)

	func _on_tick(dt: float) -> void:
		if inner_task != null and inner_task.is_running():
			inner_task.tick(dt)
		if state == TaskState.RUNNING and elapsed_time + 0.00001 >= timeout_sec:
			if inner_task != null:
				if inner_task.task_completed.is_connected(_on_inner_complete):
					inner_task.task_completed.disconnect(_on_inner_complete)
				if inner_task.task_failed.is_connected(_on_inner_fail):
					inner_task.task_failed.disconnect(_on_inner_fail)
				if inner_task.task_cancelled.is_connected(_on_inner_cancel):
					inner_task.task_cancelled.disconnect(_on_inner_cancel)
				if inner_task.is_running():
					inner_task.cancel("timeout")
			if fail_on_timeout:
				fail("timeout")
			else:
				complete({"timed_out": true})

	func _on_inner_complete(res: Dictionary) -> void:
		if state == TaskState.RUNNING:
			complete({"timed_out": false, "result": res})

	func _on_inner_fail(rsn: String) -> void:
		if state == TaskState.RUNNING:
			fail(rsn)

	func _on_inner_cancel(rsn: String) -> void:
		if state == TaskState.RUNNING:
			cancel(rsn)

	func _on_cleanup() -> void:
		if inner_task != null:
			if inner_task.task_completed.is_connected(_on_inner_complete):
				inner_task.task_completed.disconnect(_on_inner_complete)
			if inner_task.task_failed.is_connected(_on_inner_fail):
				inner_task.task_failed.disconnect(_on_inner_fail)
			if inner_task.task_cancelled.is_connected(_on_inner_cancel):
				inner_task.task_cancelled.disconnect(_on_inner_cancel)
			if inner_task.is_running():
				inner_task.cancel("timeout_cleanup")
		inner_task = null


# ============================================================================== УДОБНЫЕ ФАБРИКИ
static func wait_delay(sec: float) -> WaitDelayTask:
	return WaitDelayTask.new(sec)

static func wait_next_tick() -> WaitNextTickTask:
	return WaitNextTickTask.new()

static func wait_duration(sec: float, progress_cb: Callable = Callable()) -> WaitDurationTask:
	return WaitDurationTask.new(sec, progress_cb)

static func wait_until(pred: Callable, timeout_sec: float = -1.0) -> WaitUntilTask:
	return WaitUntilTask.new(pred, timeout_sec)

static func play_animation(clip: String, layer: String = "upper", loop: bool = false, fade_sec: float = 0.04, speed: float = 1.0, cancel_policy: String = "suppress_pending", allow_override: bool = true, wait_finish: bool = true) -> PlayAnimationTask:
	return PlayAnimationTask.new(clip, layer, loop, fade_sec, speed, cancel_policy, allow_override, wait_finish)

static func wait_animation_event(event_name: String, inst_id: int = 0, timeout_sec: float = -1.0) -> WaitAnimationEventTask:
	return WaitAnimationEventTask.new(event_name, inst_id, timeout_sec)

static func wait_animation_completed(inst_id: int = 0) -> WaitAnimationCompletedTask:
	return WaitAnimationCompletedTask.new(inst_id)

static func wait_animation_interrupted(inst_id: int = 0) -> WaitAnimationInterruptedTask:
	return WaitAnimationInterruptedTask.new(inst_id)

static func set_animation_layer(layer: String, weight: float = -1.0, speed: float = -1.0) -> SetAnimationLayerTask:
	return SetAnimationLayerTask.new(layer, weight, speed)

static func set_procedural_override(kind: String, value: Variant, auto_clear: bool = true) -> SetProceduralOverrideTask:
	return SetProceduralOverrideTask.new(kind, value, auto_clear)

static func apply_effect(effect: PFGameplayEffect, to_targets: bool = false, bind_lifetime: bool = false, sbc: Dictionary = {}) -> ApplyEffectTask:
	return ApplyEffectTask.new(effect, to_targets, bind_lifetime, sbc)

static func remove_effect(handle: int = 0, tag: String = "") -> RemoveEffectTask:
	return RemoveEffectTask.new(handle, tag)

static func commit_ability() -> CommitAbilityTask:
	return CommitAbilityTask.new()

static func wait_gameplay_event(event_tag: String, exact: bool = false, filter_cb: Callable = Callable()) -> WaitGameplayEventTask:
	return WaitGameplayEventTask.new(event_tag, exact, filter_cb)

static func wait_tag_added(tag: String, exact: bool = false, trigger_if_present: bool = false) -> WaitTagAddedTask:
	return WaitTagAddedTask.new(tag, exact, trigger_if_present)

static func wait_tag_removed(tag: String, exact: bool = false, trigger_if_absent: bool = false) -> WaitTagRemovedTask:
	return WaitTagRemovedTask.new(tag, exact, trigger_if_absent)

static func wait_attribute_threshold(attr_id: String, threshold: float, cmp: String = "<=") -> WaitAttributeThresholdTask:
	return WaitAttributeThresholdTask.new(attr_id, threshold, cmp)

static func send_gameplay_event(event_tag: String, to_targets: bool = false, mag: float = 0.0, payload: Dictionary = {}) -> SendGameplayEventTask:
	return SendGameplayEventTask.new(event_tag, to_targets, mag, payload)

static func acquire_target(query: PFTargetingQuery2D, overrides: Dictionary = {}, fail_empty: bool = false) -> AcquireTargetTask:
	return AcquireTargetTask.new(query, overrides, fail_empty)

static func validate_target(max_dist: float = -1.0, req: PackedStringArray = PackedStringArray(), blk: PackedStringArray = PackedStringArray(["state.dead"]), fail_empty: bool = true) -> ValidateTargetTask:
	return ValidateTargetTask.new(max_dist, req, blk, fail_empty)

static func wait_target_lost(max_dist: float = -1.0, blk: PackedStringArray = PackedStringArray(["state.dead"])) -> WaitTargetLostTask:
	return WaitTargetLostTask.new(max_dist, blk)

static func execute_cue(cue_or_tag: Variant, params: Dictionary = {}) -> ExecuteCueTask:
	return ExecuteCueTask.new(cue_or_tag, params)

static func add_cue(cue_or_tag: Variant, params: Dictionary = {}, bind_lifetime: bool = true) -> AddCueTask:
	return AddCueTask.new(cue_or_tag, params, bind_lifetime)

static func remove_cue(handle: int) -> RemoveCueTask:
	return RemoveCueTask.new(handle)

static func call_action(fn: Callable, label: String = "Action") -> CallActionTask:
	return CallActionTask.new(fn, label)

static func sequence(tasks: Array[PFAbilityTask]) -> SequenceTask:
	return SequenceTask.new(tasks)

static func parallel_all(tasks: Array[PFAbilityTask]) -> ParallelAllTask:
	return ParallelAllTask.new(tasks)

static func race(tasks: Array[PFAbilityTask]) -> RaceTask:
	return RaceTask.new(tasks)

static func branch(cond: Callable, true_task: PFAbilityTask, false_task: PFAbilityTask = null) -> BranchTask:
	return BranchTask.new(cond, true_task, false_task)

static func timeout(inner: PFAbilityTask, timeout_sec: float, fail_on_timeout: bool = true) -> TimeoutTask:
	return TimeoutTask.new(inner, timeout_sec, fail_on_timeout)
