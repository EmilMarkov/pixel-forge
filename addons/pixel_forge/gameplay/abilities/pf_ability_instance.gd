@tool
class_name PFAbilityInstance
extends RefCounted
## Изолированный runtime-экземпляр активации способности с детерминированным конечным автоматом (Pixel Forge v5.0).
##
## Состояния:
##   REQUESTED -> VALIDATING -> ACTIVATING -> ACTIVE -> ENDING -> ENDED
##                                         \-> CANCELLED / INTERRUPTED / FAILED
##
## Гарантии:
## - Уникальный activation_id для каждого запуска;
## - Гарантированная однократная очистка (`_cleaned_up`) всех задач, тегов, привязанных эффектов, Cues,
##   процедурных override'ов и собственных экземпляров анимации;
## - Независимые эффекты, наложенные на цели, НЕ удаляются при завершении или отмене способности.

enum State {
	REQUESTED = 0,
	VALIDATING = 1,
	ACTIVATING = 2,
	ACTIVE = 3,
	ENDING = 4,
	ENDED = 5,
	FAILED = 6,
	CANCELLED = 7,
	INTERRUPTED = 8,
}

const STATE_NAMES: Array[String] = [
	"REQUESTED", "VALIDATING", "ACTIVATING", "ACTIVE",
	"ENDING", "ENDED", "FAILED", "CANCELLED", "INTERRUPTED"
]

var activation_id: int = 0
var ability_handle: int = 0
var ability_id: String = ""
var spec: PFAbilitySpec = null
var definition: PFGameplayAbility = null
var source_asc: Node = null
var context: PFGameplayContext = null
var target_data: PFTargetData2D = null

var state: State = State.REQUESTED
var committed: bool = false
var spent_costs: Dictionary = {}
var start_game_time: float = 0.0
var end_game_time: float = -1.0
var elapsed_time: float = 0.0
var end_reason: String = ""

var active_tasks: Array[PFAbilityTask] = []
var owned_tag_handles: Array[int] = []
var owned_block_tags: PackedStringArray = PackedStringArray()
var owned_effects: Array[Dictionary] = []        # { "handle": int, "asc": Node }
var owned_cue_handles: Array[int] = []
var owned_anim_instances: Array[Dictionary] = [] # { "instance_id": int, "layer": String, "cancel_policy": String }
var owned_procedural_overrides: Array[String] = []
var runtime_vars: Dictionary = {}

var _cleaned_up: bool = false
var _next_task_id: int = 1


func get_state_name() -> String:
	return STATE_NAMES[clampi(int(state), 0, STATE_NAMES.size() - 1)]


func is_active() -> bool:
	return state == State.ACTIVATING or state == State.ACTIVE


func is_terminated() -> bool:
	return state == State.ENDED or state == State.FAILED or state == State.CANCELLED or state == State.INTERRUPTED


func set_runtime_var(key: String, val: Variant) -> void:
	runtime_vars[key] = val


func get_runtime_var(key: String, default_val: Variant = null) -> Variant:
	return runtime_vars.get(key, default_val)


func start_task(task: PFAbilityTask) -> PFAbilityTask:
	if task == null or not is_active():
		return null
	var tid: int = _next_task_id
	_next_task_id += 1
	active_tasks.append(task)
	task.start(self, source_asc, tid)
	_prune_finished_tasks()
	return task


func tick_tasks(dt: float) -> void:
	if not is_active():
		return
	elapsed_time += dt
	var snapshot: Array[PFAbilityTask] = active_tasks.duplicate()
	for t in snapshot:
		if not is_active():
			break
		if t != null and t.is_running():
			t.tick(dt)
	_prune_finished_tasks()


func _prune_finished_tasks() -> void:
	for i in range(active_tasks.size() - 1, -1, -1):
		if active_tasks[i] == null or active_tasks[i].is_finished():
			active_tasks.remove_at(i)


func register_owned_effect(effect_handle: int, target_asc: Node) -> void:
	if effect_handle > 0 and target_asc != null:
		owned_effects.append({"handle": effect_handle, "asc": target_asc})


func register_owned_cue(cue_handle: int) -> void:
	if cue_handle > 0:
		owned_cue_handles.append(cue_handle)


func register_owned_animation(inst_id: int, layer: String, cancel_policy: String = "suppress_pending") -> void:
	if inst_id > 0:
		owned_anim_instances.append({"instance_id": inst_id, "layer": layer, "cancel_policy": cancel_policy})


func get_last_owned_animation_id() -> int:
	if owned_anim_instances.is_empty():
		return 0
	return int(owned_anim_instances[owned_anim_instances.size() - 1]["instance_id"])


func register_owned_procedural_override(kind: String) -> void:
	if kind != "" and not owned_procedural_overrides.has(kind):
		owned_procedural_overrides.append(kind)


func commit() -> bool:
	if source_asc == null or not is_instance_valid(source_asc):
		return false
	return bool(source_asc.call("commit_ability_instance", self))


func end_ability(reason: String = "completed") -> void:
	if source_asc != null and is_instance_valid(source_asc):
		source_asc.call("_finish_ability_instance", self, State.ENDED, reason)


func cancel_ability(reason: String = "cancelled") -> void:
	if source_asc != null and is_instance_valid(source_asc):
		source_asc.call("_finish_ability_instance", self, State.CANCELLED, reason)


func interrupt_ability(reason: String = "interrupted") -> void:
	if source_asc != null and is_instance_valid(source_asc):
		source_asc.call("_finish_ability_instance", self, State.INTERRUPTED, reason)


func cleanup_all_owned_resources(was_cancelled: bool, reason: String) -> void:
	if _cleaned_up:
		return
	_cleaned_up = true

	# 1. Отменяем все ещё запущенные задачи (копия массива для защиты от реентрантности)
	var task_snap: Array[PFAbilityTask] = active_tasks.duplicate()
	active_tasks.clear()
	for t in task_snap:
		if t != null and t.is_running():
			t.cancel(reason)

	if source_asc != null and is_instance_valid(source_asc):
		# 2. Снимаем временные теги, выданные этой способностью
		var tc: PFGameplayTagContainer = source_asc.get("tags") as PFGameplayTagContainer
		if tc != null and not owned_tag_handles.is_empty():
			tc.remove_tag_handles(owned_tag_handles)
		owned_tag_handles.clear()

		# 3. Снимаем только привязанные к жизни способности эффекты (НЕ независимые эффекты на целях!)
		var eff_snap: Array[Dictionary] = owned_effects.duplicate()
		owned_effects.clear()
		for item in eff_snap:
			var t_asc: Variant = item.get("asc", null)
			var h: int = int(item.get("handle", 0))
			if h > 0 and t_asc is Node and is_instance_valid(t_asc) and (t_asc as Node).has_method("remove_effect_by_handle"):
				(t_asc as Node).call("remove_effect_by_handle", h)

		# 4. Снимаем привязанные длительные Gameplay Cues
		var cue_snap: Array[int] = owned_cue_handles.duplicate()
		owned_cue_handles.clear()
		for ch in cue_snap:
			if source_asc.has_method("remove_gameplay_cue"):
				source_asc.call("remove_gameplay_cue", ch)

		# 5. Останавливаем собственные незавершённые анимации (только если отменена и слой всё ещё наш!)
		var adapter: PFAbilityAnimationAdapter = source_asc.call("get_animation_adapter") as PFAbilityAnimationAdapter if source_asc.has_method("get_animation_adapter") else null
		if adapter != null and adapter.is_valid():
			var owner_id: String = "ability:%d" % activation_id
			for ov_kind in owned_procedural_overrides:
				adapter.clear_procedural_override(ov_kind, owner_id)
			if was_cancelled:
				for anim_rec in owned_anim_instances:
					var aiid: int = int(anim_rec["instance_id"])
					var alayer: String = String(anim_rec["layer"])
					var apol: String = String(anim_rec["cancel_policy"])
					if adapter.is_instance_active(aiid):
						adapter.interrupt_instance(aiid, alayer, reason, 0.03, apol)
		owned_procedural_overrides.clear()
		owned_anim_instances.clear()


func get_debug_dict() -> Dictionary:
	var t_names: Array[String] = []
	for t in active_tasks:
		if t != null:
			t_names.append("%s [%s]" % [t.task_name, t.get_state_name()])
	return {
		"activation_id": activation_id,
		"ability_id": ability_id,
		"state": get_state_name(),
		"committed": committed,
		"elapsed": elapsed_time,
		"end_reason": end_reason,
		"tasks": t_names,
		"owned_tags": owned_tag_handles.size(),
		"owned_effects": owned_effects.size(),
		"owned_cues": owned_cue_handles.size(),
	}
