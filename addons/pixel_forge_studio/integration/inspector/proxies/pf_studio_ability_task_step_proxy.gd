@tool
class_name PFStudioAbilityTaskStepProxy
extends Resource
## Редакторский прокси-ресурс для этапа Ability Task / Timing внутри `PFGameplayAbility` (§16, §37).

var source_ability: Resource = null
var step_kind: String = "timing" # "timing" | "costs" | "cues"
var _ur_service: PFStudioUndoRedoService = null
var _on_changed_cb: Callable = Callable()
var _syncing: bool = false

@export var animation_clip: String = "":
	set(v):
		if _syncing or animation_clip == v:
			animation_clip = v
			return
		var old_v: String = animation_clip
		animation_clip = v
		_commit_prop("Edit Ability Animation Clip", &"animation_clip", old_v, v)

@export var animation_event_name: String = "":
	set(v):
		if _syncing or animation_event_name == v:
			animation_event_name = v
			return
		var old_v: String = animation_event_name
		animation_event_name = v
		_commit_prop("Edit Ability Trigger Event", &"animation_event_name", old_v, v)

@export_range(0.0, 60.0, 0.02) var duration_sec: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(duration_sec, v):
			duration_sec = v
			return
		var old_v: float = duration_sec
		duration_sec = v
		_commit_prop("Edit Ability Duration", &"duration_sec", old_v, v)

@export_range(0.0, 60.0, 0.05) var cooldown_sec: float = 0.0:
	set(v):
		if _syncing or is_equal_approx(cooldown_sec, v):
			cooldown_sec = v
			return
		var old_v: float = cooldown_sec
		cooldown_sec = v
		_commit_prop("Edit Ability Cooldown", &"cooldown_sec", old_v, v)

@export var costs: Dictionary = {}:
	set(v):
		if _syncing:
			costs = v
			return
		var old_v: Dictionary = costs.duplicate(true)
		costs = v
		_commit_prop("Edit Ability Costs", &"costs", old_v, v.duplicate(true))

@export var cue_tag_on_activate: String = "":
	set(v):
		if _syncing or cue_tag_on_activate == v:
			cue_tag_on_activate = v
			return
		var old_v: String = cue_tag_on_activate
		cue_tag_on_activate = v
		_commit_prop("Edit Activate Cue Tag", &"cue_tag_on_activate", old_v, v)

@export var cue_tag_on_trigger: String = "":
	set(v):
		if _syncing or cue_tag_on_trigger == v:
			cue_tag_on_trigger = v
			return
		var old_v: String = cue_tag_on_trigger
		cue_tag_on_trigger = v
		_commit_prop("Edit Trigger Cue Tag", &"cue_tag_on_trigger", old_v, v)


func bind(ability: Resource, kind: String = "timing", ur: PFStudioUndoRedoService = null, on_changed: Callable = Callable()) -> void:
	source_ability = ability
	step_kind = kind
	_ur_service = ur
	_on_changed_cb = on_changed
	if _ur_service != null:
		_ur_service.retain_proxy(self)
	refresh_from_source()


func refresh_from_source() -> void:
	if source_ability == null:
		return
	_syncing = true
	animation_clip = String(source_ability.get("animation_clip"))
	animation_event_name = String(source_ability.get("animation_event_name"))
	duration_sec = float(source_ability.get("duration_sec"))
	cooldown_sec = float(source_ability.get("cooldown_sec"))
	var cv: Variant = source_ability.get("costs")
	costs = (cv as Dictionary).duplicate(true) if cv is Dictionary else {}
	cue_tag_on_activate = String(source_ability.get("cue_tag_on_activate"))
	cue_tag_on_trigger = String(source_ability.get("cue_tag_on_trigger"))
	resource_name = "Ability Task (%s) — %s" % [step_kind, String(source_ability.get("ability_id"))]
	_syncing = false


func is_proxy_stale() -> bool:
	return source_ability == null or not is_instance_valid(source_ability)


func _commit_prop(action_name: String, prop: StringName, old_v: Variant, new_v: Variant) -> void:
	if is_proxy_stale():
		return
	var post_cb := func() -> void:
		if is_instance_valid(source_ability):
			source_ability.emit_changed()
		if _on_changed_cb.is_valid():
			_on_changed_cb.call()
	if _ur_service != null:
		_ur_service.commit_property_edit(action_name, source_ability, prop, old_v, new_v, post_cb, self)
	else:
		source_ability.set(prop, new_v)
		post_cb.call()
