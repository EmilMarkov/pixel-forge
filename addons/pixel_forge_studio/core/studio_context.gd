@tool
class_name PFStudioContext
extends RefCounted
## Центральный контекст сервисов Pixel Forge Studio v1.0 (§13, §74, §77).
##
## Не использует жёстких зависимостей от `addons/pixel_forge/` — все интеграции Framework
## подключаются через PFStudioModuleBridge и опциональные регистраторы!

signal status_message_posted(message: String, level: String)
signal resource_opened_in_workspace(doc: PFStudioDocument, workspace_id: String)

const SESSION_FORMAT_VERSION := 1

var editor_plugin: EditorPlugin = null
var editor_interface: Object = null

var module_bridge: PFStudioModuleBridge = null
var feature_profiles: PFStudioFeatureProfileManager = null
var workspace_registry: PFStudioWorkspaceRegistry = null
var workspace_manager: PFStudioWorkspaceManager = null
var layout_manager: PFStudioLayoutManager = null
var undo_redo: PFStudioUndoRedoService = null
var document_manager: PFStudioDocumentManager = null
var selection_service: PFStudioSelectionService = null
var resource_index: PFStudioResourceIndex = null
var command_registry: PFStudioCommandRegistry = null
var validation_service: PFStudioValidationService = null
var diagnostics_bus: PFStudioDiagnosticsBus = null

var _session_state_path: String = "user://pixel_forge_studio_session.cfg"
var _extra_resource_editors: Dictionary = {} # type_name -> Callable
var _timeline_adapters: Dictionary = {}      # type_name -> Callable
var _preview_adapters: Dictionary = {}       # type_name -> Callable
var _diagnostics_providers: Array[Callable] = []


func initialize(
	plugin: EditorPlugin = null,
	state_dir_override: String = ""
) -> void:
	editor_plugin = plugin
	editor_interface = plugin.get_editor_interface() if plugin != null else null
	var base_dir: String = state_dir_override if state_dir_override != "" else "user://"
	if not base_dir.ends_with("/"):
		base_dir += "/"
	_session_state_path = base_dir + "pixel_forge_studio_session.cfg"

	module_bridge = PFStudioModuleBridge.new()
	module_bridge.refresh()

	feature_profiles = PFStudioFeatureProfileManager.new()
	feature_profiles.setup(editor_interface, base_dir + "pixel_forge_studio_profile.cfg")

	workspace_registry = PFStudioWorkspaceRegistry.new()
	workspace_manager = PFStudioWorkspaceManager.new()

	layout_manager = PFStudioLayoutManager.new()
	layout_manager.setup(base_dir + "pixel_forge_studio_layouts.cfg")

	undo_redo = PFStudioUndoRedoService.new()
	undo_redo.setup(plugin.get_undo_redo() if plugin != null else null)

	document_manager = PFStudioDocumentManager.new()
	document_manager.setup(workspace_registry, undo_redo)

	selection_service = PFStudioSelectionService.new()
	if editor_interface != null and editor_interface.has_method("get_selection"):
		var ed_sel: Variant = editor_interface.call("get_selection")
		if ed_sel is EditorSelection:
			selection_service.bind_editor_selection(ed_sel as EditorSelection)

	resource_index = PFStudioResourceIndex.new()
	var ed_fs: EditorFileSystem = null
	if editor_interface != null and editor_interface.has_method("get_resource_filesystem"):
		ed_fs = editor_interface.call("get_resource_filesystem") as EditorFileSystem
	resource_index.setup(base_dir + "pixel_forge_studio_resources.cfg", ed_fs)

	command_registry = PFStudioCommandRegistry.new()
	validation_service = PFStudioValidationService.new()
	diagnostics_bus = PFStudioDiagnosticsBus.new()

	# Связываем ключевые события для диагностики и недавних ресурсов
	document_manager.document_opened.connect(_on_doc_opened)
	document_manager.document_saved.connect(_on_doc_saved)
	document_manager.document_external_conflict.connect(_on_doc_conflict)
	diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "StudioCore", "studio.initialized",
		"PixelForgeStudio", 0, "info",
		"Studio v%s | Framework v%s (%d/%d modules) | Godot %s" % [
			module_bridge.get_studio_version(),
			module_bridge.get_framework_version(),
			module_bridge.get_enabled_module_count(),
			module_bridge.get_total_module_count(),
			module_bridge.get_godot_version_string(),
		]
	)


# ============================================================================== COMPACT EXTENSIBILITY API (§74)
func register_workspace(desc: PFStudioWorkspaceDescriptor) -> bool:
	return workspace_registry.register_workspace(desc)


func register_resource_type(type_name: String, category: String, display_name: String, workspace_id: String, icon_name: String = "Resource") -> void:
	resource_index.register_resource_type(type_name, category, display_name, workspace_id, icon_name)


func register_validator(type_name: String, cb: Callable) -> void:
	validation_service.register_validator(type_name, cb)


func register_command(command_id: String, display_name: String, category: String, execute_cb: Callable, shortcut_text: String = "", keywords: PackedStringArray = PackedStringArray(), can_execute_cb: Callable = Callable(), ws_ctx: String = "") -> bool:
	return command_registry.register_command(command_id, display_name, category, execute_cb, shortcut_text, keywords, can_execute_cb, ws_ctx)


func register_timeline_adapter(type_name: String, factory_cb: Callable) -> void:
	_timeline_adapters[type_name] = factory_cb


func create_timeline_adapter_for(res: Resource) -> Object:
	if res == null:
		return null
	var cls: String = PFStudioModuleBridge.get_effective_class_name(res)
	if _timeline_adapters.has(cls) and (_timeline_adapters[cls] as Callable).is_valid():
		return (_timeline_adapters[cls] as Callable).call(res, self)
	return null


func register_preview_adapter(type_name: String, factory_cb: Callable) -> void:
	_preview_adapters[type_name] = factory_cb


func register_diagnostics_provider(cb: Callable) -> void:
	if cb.is_valid() and not _diagnostics_providers.has(cb):
		_diagnostics_providers.append(cb)


func get_diagnostics_providers() -> Array[Callable]:
	return _diagnostics_providers.duplicate()


# ============================================================================== HIGH-LEVEL ACTIONS
func post_status(message: String, level: String = "info") -> void:
	status_message_posted.emit(message, level)


func open_resource_in_studio(path_or_res: Variant, preferred_workspace: String = "") -> PFStudioDocument:
	var doc: PFStudioDocument = null
	if path_or_res is String:
		doc = document_manager.open_resource_path(String(path_or_res), preferred_workspace)
	elif path_or_res is Resource:
		doc = document_manager.open_resource(path_or_res as Resource, preferred_workspace)
	if doc == null:
		post_status("Unable to open resource.", "warning")
		return null

	var target_ws: String = preferred_workspace if preferred_workspace != "" else doc.workspace_id
	if target_ws != "" and workspace_registry.has_workspace(target_ws):
		var avail: Dictionary = workspace_manager.is_workspace_available(target_ws)
		if bool(avail.get("available", false)):
			workspace_manager.activate_workspace(target_ws)
			var ws_inst: PFStudioWorkspaceBase = workspace_manager.get_active_workspace()
			if ws_inst != null:
				ws_inst.open_document(doc)

	selection_service.select(doc.resource, "resource", "document_manager", target_ws, doc.document_id, {
		"resource_type": doc.resource_type,
		"resource_path": doc.resource_path,
	})
	validate_document(doc)
	resource_opened_in_workspace.emit(doc, target_ws)
	return doc


func validate_document(doc: PFStudioDocument) -> Array[Dictionary]:
	if doc == null or doc.resource == null:
		return []
	var issues: Array[Dictionary] = validation_service.validate_resource(doc.resource)
	doc.validation_issues = issues
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	if doc.resource_path != "":
		resource_index.set_validation_badge(doc.resource_path, int(cnts["errors"]), int(cnts["warnings"]))
	var ws_inst: PFStudioWorkspaceBase = workspace_manager.get_active_workspace()
	if ws_inst != null:
		ws_inst.on_validation_updated(issues)
	diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "Validation", "resource.validated",
		doc.display_name, doc.resource.get_instance_id(),
		"error" if int(cnts["errors"]) > 0 else ("warning" if int(cnts["warnings"]) > 0 else "info"),
		"Errors=%d Warnings=%d Info=%d" % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
	)
	return issues


func reveal_in_filesystem(path: String) -> bool:
	if path == "" or editor_interface == null:
		return false
	if editor_interface.has_method("select_file"):
		editor_interface.call("select_file", path)
		post_status("Revealed in FileSystem: " + path)
		return true
	return false


func inspect_in_godot_inspector(obj: Object) -> bool:
	if obj == null or editor_interface == null:
		return false
	if editor_interface.has_method("inspect_object"):
		editor_interface.call("inspect_object", obj)
		return true
	return false


func save_session() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "format_version", SESSION_FORMAT_VERSION)
	var ws_st: Dictionary = workspace_manager.save_all_states()
	cfg.set_value("session", "active_workspace_id", String(ws_st.get("active_workspace_id", "overview")))
	cfg.set_value("session", "workspaces", ws_st.get("workspaces", {}))
	cfg.set_value("session", "documents", document_manager.save_session_state())
	layout_manager.save_to_disk()
	return cfg.save(_session_state_path)


func restore_session() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(_session_state_path) != OK:
		return {"active_workspace_id": "overview"}
	var ws_states: Variant = cfg.get_value("session", "workspaces", {})
	if ws_states is Dictionary:
		workspace_manager.restore_all_states({"workspaces": ws_states})
	var doc_st: Variant = cfg.get_value("session", "documents", {})
	if doc_st is Dictionary:
		document_manager.restore_session_state(doc_st as Dictionary)
	return {
		"active_workspace_id": String(cfg.get_value("session", "active_workspace_id", "overview")),
	}


func shutdown() -> void:
	save_session()
	if selection_service != null:
		selection_service.unbind_editor_selection()
	if resource_index != null:
		resource_index.unbind_editor_filesystem()
	if workspace_manager != null:
		workspace_manager.dispose_all()
	if undo_redo != null:
		undo_redo.dispose()
	if command_registry != null:
		command_registry.clear()
	if validation_service != null:
		validation_service.clear_validators()
	if workspace_registry != null:
		workspace_registry.clear()
	_extra_resource_editors.clear()
	_timeline_adapters.clear()
	_preview_adapters.clear()
	_diagnostics_providers.clear()


func _on_doc_opened(doc: PFStudioDocument) -> void:
	if doc.resource_path != "" and doc.resource_path.begins_with("res://") and not doc.is_embedded_subresource:
		resource_index.record_recent(doc.resource_path)
	diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "Documents", "document.opened",
		doc.display_name, doc.resource.get_instance_id() if doc.resource != null else 0,
		"info", "%s (%s)" % [doc.resource_type, doc.resource_path]
	)


func _on_doc_saved(doc: PFStudioDocument) -> void:
	if doc.resource_path != "" and doc.resource_path.begins_with("res://"):
		resource_index.update_file(doc.resource_path)
		if editor_interface != null and editor_interface.has_method("get_resource_filesystem"):
			var efs: EditorFileSystem = editor_interface.call("get_resource_filesystem") as EditorFileSystem
			if efs != null and efs.has_method("update_file"):
				efs.update_file(doc.resource_path)
	validate_document(doc)
	post_status("Saved: " + doc.resource_path, "ok")
	diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "Documents", "document.saved",
		doc.display_name, doc.resource.get_instance_id() if doc.resource != null else 0,
		"info", doc.resource_path
	)


func _on_doc_conflict(doc: PFStudioDocument, reason: String) -> void:
	post_status("External change conflict on '%s': %s" % [doc.display_name, reason], "warning")
	diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "Documents", "document.external_conflict",
		doc.display_name, 0, "warning", reason
	)
