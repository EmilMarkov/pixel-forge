@tool
class_name PFStudioSelectionService
extends RefCounted
## Единая редакторская модель выбора с защитой от циклических уведомлений (§§27-28, S10).
##
## Может представлять: Scene Node, Resource, Ability, Effect, Tag, Attack Definition, Attack Window,
## Hitbox, Hurtbox, Animation Clip, Keyframe, Socket, Contact Marker, Timeline Event, Graph Node.

signal selection_changed(selection: Dictionary)

var _primary: Variant = null
var _multi: Array = []
var _kind: String = "none"
var _source: String = ""
var _workspace_id: String = ""
var _document_id: String = ""
var _payload: Dictionary = {}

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


func select(
	primary_item: Variant,
	kind: String = "resource",
	source: String = "studio",
	workspace_id: String = "",
	document_id: String = "",
	payload: Dictionary = {},
	multi_items: Array = []
) -> bool:
	# Защита от циклических уведомлений: Browser -> Inspector -> Selection -> Browser (§28)!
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
	if document_id != "":
		_document_id = document_id
	_payload = payload.duplicate(true)
	_revision += 1

	# Синхронизируем с EditorSelection ТОЛЬКО если выбран реальный Scene Node (не внутренний элемент Timeline! §27)
	if _editor_selection != null and source != "godot_editor" and primary_item is Node and is_instance_valid(primary_item):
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
	select(nodes[0], "scene_node", "godot_editor", _workspace_id, _document_id, {"node_count": nodes.size()}, nodes)


func _is_same_selection(item: Variant, kind: String, doc_id: String, payload: Dictionary) -> bool:
	if _kind != kind or _document_id != doc_id:
		return false
	if typeof(_primary) != typeof(item):
		return false
	if _primary != item:
		return false
	return _payload == payload
