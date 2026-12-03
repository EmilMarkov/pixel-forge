@tool
class_name PFTimelineAdapter
extends RefCounted
## Узкий контракт между Shared Timeline Editor и конкретным Godot Resource (§44).

var source_resource: Resource = null
var studio_context: PFStudioContext = null


func bind(res: Resource, ctx: PFStudioContext = null) -> void:
	source_resource = res
	studio_context = ctx


func build_model() -> PFTimelineModel:
	return PFTimelineModel.new()


func resolve_selection(item: Dictionary) -> Variant:
	var sr: Variant = item.get("source_ref", null)
	return sr if sr != null else item


func validate_edit(_item_id: String, new_start: float, new_end: float) -> Dictionary:
	if new_start < 0.0 or new_end < new_start:
		return {"ok": false, "reason": "invalid_time_range"}
	return {"ok": true}


func capture_edit_snapshot(_item_id: String) -> Variant:
	return {}


func apply_edit_snapshot(_item_id: String, _snapshot: Variant) -> void:
	pass


func preview_edit(_item_id: String, _new_start: float, _new_end: float) -> Variant:
	return {}


func get_edit_action_name(item_id: String) -> String:
	return "Timeline Edit: " + item_id
