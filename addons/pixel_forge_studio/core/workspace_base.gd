@tool
class_name PFStudioWorkspaceBase
extends Control
## Базовый класс рабочего пространства Pixel Forge Studio (§17).
##
## Жизненный цикл:
##   setup_workspace(ctx, desc) -> on_activate() -> [on_suspend() / on_resume()] -> on_deactivate() -> save_state() / restore_state() -> on_dispose()

var studio_context: Object = null
var descriptor: PFStudioWorkspaceDescriptor = null
var is_workspace_active: bool = false
var is_workspace_suspended: bool = false
var active_document_id: String = ""


func setup_workspace(ctx: Object, desc: PFStudioWorkspaceDescriptor) -> void:
	studio_context = ctx
	descriptor = desc


func on_activate() -> void:
	is_workspace_active = true
	is_workspace_suspended = false
	visible = true


func on_deactivate() -> void:
	is_workspace_active = false
	visible = false


func on_suspend() -> void:
	is_workspace_suspended = true


func on_resume() -> void:
	is_workspace_suspended = false


## Опциональные области (переопределяются конкретным Workspace, §15):
func get_bottom_panel_control() -> Control:
	return null


func get_inspector_extension_control() -> Control:
	return null


func get_toolbar_actions() -> Array[Dictionary]:
	return []


func open_document(doc: Object) -> bool:
	if doc != null:
		active_document_id = String(doc.get("document_id"))
		return true
	return false


func on_selection_changed(_selection: Dictionary) -> void:
	pass


func on_validation_updated(_issues: Array[Dictionary]) -> void:
	pass


func refresh_workspace() -> void:
	pass


func save_state() -> Dictionary:
	return {
		"active_document_id": active_document_id,
	}


func restore_state(state: Dictionary) -> void:
	active_document_id = String(state.get("active_document_id", ""))


func on_dispose() -> void:
	is_workspace_active = false
	is_workspace_suspended = true
