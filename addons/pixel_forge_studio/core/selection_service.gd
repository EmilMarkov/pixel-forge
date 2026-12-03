@tool
class_name PFStudioSelectionService
extends RefCounted
## Единая нативная модель контекста выбора и синхронизации со штатным Godot Inspector (§17, §81).
##
## Явно различает четыре сущности:
## 1. active_edited_resource  — основной редактируемый ресурс (Attack, Ability, Clip, Combo и т.д.);
## 2. selected_scene_node     — выбранный узел в Scene Tree (обычно персонаж или его компонент);
## 3. selected_sub_element    — выбранный подэлемент (PFAttackWindow, Ability Task, Event/Combo Proxy);
## 4. active_editor_context   — активный редактор ("2d", "animation", "gameplay", "combat").
##
## Гарантирует защиту от циклических уведомлений и прямую синхронизацию с
## `EditorInterface.inspect_object()` без автопереключения главных вкладок при случайном клике.

signal selection_changed(selection: Dictionary)
signal inspector_object_synced(obj: Object, source: String)

var _primary: Variant = null
var _multi: Array = []
var _kind: String = "none"
var _source: String = ""
var _workspace_id: String = ""
var _document_id: String = ""
var _payload: Dictionary = {}

# Разделённый контекст (§17)
var active_edited_resource: Resource = null
var selected_scene_node: Node = null
var selected_sub_element: Object = null
var active_editor_context: String = "2d"
var last_inspected_object: Object = null

var _editor_selection: EditorSelection = null
var _dispatching: bool = false
var _revision: int = 0
var _suppressed_cycles: int = 0


func bind_editor_selection(ed_sel: EditorSelection) -> void:
	if _editor_selection == ed_sel:
		return
	unbind_editor_selection()
	_editor_selection = ed_sel
	if _editor_selection != null and not _editor_selection.selection_changed.is_connected(_on_godot_selection_changed):
		_editor_selection.selection_changed.connect(_on_godot_selection_changed)


func unbind_editor_selection() -> void:
	if _editor_selection != null and is_instance_valid(_editor_selection):
		if _editor_selection.selection_changed.is_connected(_on_godot_selection_changed):
			_editor_selection.selection_changed.disconnect(_on_godot_selection_changed)
	_editor_selection = null


func set_active_editor_context(editor_kind: String) -> void:
	active_editor_context = editor_kind
	_workspace_id = editor_kind


func set_selected_scene_node(node: Node, source: String = "scene_tree") -> void:
	selected_scene_node = node if (node != null and is_instance_valid(node)) else null
	if selected_scene_node != null:
		select(selected_scene_node, "scene_node", source, active_editor_context)


func select_resource(res: Resource, editor_kind: String = "", sync_inspector: bool = true, source: String = "studio") -> bool:
	active_edited_resource = res
	selected_sub_element = null
	if editor_kind != "":
		active_editor_context = editor_kind
	var ok: bool = select(res, "resource", source, active_editor_context)
	if sync_inspector and res != null:
		inspect_in_godot_inspector(res, source)
	return ok


func select_sub_element(sub_obj: Object, kind: String = "sub_element", sync_inspector: bool = true, source: String = "studio", payload: Dictionary = {}) -> bool:
	selected_sub_element = sub_obj
	var ok: bool = select(sub_obj, kind, source, active_editor_context, _document_id, payload)
	if sync_inspector and sub_obj != null and is_instance_valid(sub_obj):
		inspect_in_godot_inspector(sub_obj, source)
	return ok


## Синхронизирует выбранный объект (Resource, Node или Sub-Element Proxy) со ШТАТНЫМ Godot Inspector (§13, §16, §17).
func inspect_in_godot_inspector(obj: Object, source: String = "studio") -> bool:
	if obj == null or not is_instance_valid(obj):
		return false
	last_inspected_object = obj
	if Engine.is_editor_hint() and EditorInterface != null:
		var insp: EditorInspector = EditorInterface.get_inspector()
		if insp != null and insp.get_edited_object() == obj:
			inspector_object_synced.emit(obj, source)
			return true
		if obj is Node:
			EditorInterface.edit_node(obj as Node)
		elif obj is Resource:
			EditorInterface.edit_resource(obj as Resource)
			# На случай если активный SceneTree узел задерживает переключение, синхронизируем инспектор напрямую
			if insp != null and insp.get_edited_object() != obj:
				EditorInterface.inspect_object(obj, "", true)
		else:
			EditorInterface.inspect_object(obj, "", true)
	inspector_object_synced.emit(obj, source)
	return true


## Возвращает фактический объект, отображаемый штатным Inspector Godot (или last_inspected_object в headless/standalone QA).
func get_actual_inspected_object() -> Object:
	if Engine.is_editor_hint() and EditorInterface != null:
		var insp: EditorInspector = EditorInterface.get_inspector()
		if insp != null:
			var ed_obj: Object = insp.get_edited_object()
			if ed_obj != null:
				return ed_obj
	return last_inspected_object if (last_inspected_object != null and is_instance_valid(last_inspected_object)) else null


func select(
	primary_item: Variant,
	kind: String = "resource",
	source: String = "studio",
	workspace_id: String = "",
	document_id: String = "",
	payload: Dictionary = {},
	multi_items: Array = []
) -> bool:
	if _dispatching:
		_suppressed_cycles += 1
		return false

	if _is_same_selection(primary_item, kind, document_id, payload) and multi_items.is_empty():
		return false

	_dispatching = true
	_primary = primary_item
	_multi = multi_items.duplicate() if not multi_items.is_empty() else ([primary_item] if primary_item != null else [])
	_kind = kind
	_source = source
	if workspace_id != "":
		_workspace_id = workspace_id
		active_editor_context = workspace_id
	if document_id != "":
		_document_id = document_id
	_payload = payload.duplicate(true)
	_revision += 1

	if primary_item is Resource:
		active_edited_resource = primary_item as Resource
	elif primary_item is Node and is_instance_valid(primary_item):
		selected_scene_node = primary_item as Node

	if _editor_selection != null and source == "explicit_scene_select" and primary_item is Node and is_instance_valid(primary_item):
		var nd: Node = primary_item as Node
		if nd.is_inside_tree():
			_editor_selection.clear()
			_editor_selection.add_node(nd)

	var snap: Dictionary = get_selection()
	selection_changed.emit(snap)
	_dispatching = false
	return true


func clear(source: String = "studio") -> void:
	if _dispatching:
		_suppressed_cycles += 1
		return
	_dispatching = true
	_primary = null
	_multi.clear()
	_kind = "none"
	_source = source
	_payload.clear()
	selected_sub_element = null
	_revision += 1
	selection_changed.emit(get_selection())
	_dispatching = false


func get_selection() -> Dictionary:
	return {
		"primary": _primary,
		"multi": _multi.duplicate(),
		"kind": _kind,
		"source": _source,
		"workspace_id": _workspace_id,
		"active_editor_context": active_editor_context,
		"active_edited_resource": active_edited_resource,
		"selected_scene_node": selected_scene_node if (selected_scene_node != null and is_instance_valid(selected_scene_node)) else null,
		"selected_sub_element": selected_sub_element if (selected_sub_element != null and is_instance_valid(selected_sub_element)) else null,
		"document_id": _document_id,
		"payload": _payload.duplicate(true),
		"revision": _revision,
	}


func get_primary() -> Variant:
	return _primary


func get_kind() -> String:
	return _kind


func get_revision() -> int:
	return _revision


func get_suppressed_cycle_count() -> int:
	return _suppressed_cycles


func _on_godot_selection_changed() -> void:
	if _dispatching or _editor_selection == null:
		return
	var nodes: Array[Node] = _editor_selection.get_selected_nodes()
	if nodes.is_empty():
		return
	selected_scene_node = nodes[0]
	last_inspected_object = nodes[0]
	select(nodes[0], "scene_node", "godot_editor", active_editor_context, _document_id, {"node_count": nodes.size()}, nodes)


func _is_same_selection(item: Variant, kind: String, doc_id: String, payload: Dictionary) -> bool:
	if _kind != kind or _document_id != doc_id:
		return false
	if typeof(_primary) != typeof(item):
		return false
	if _primary != item:
		return false
	return _payload == payload
