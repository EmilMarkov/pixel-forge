@tool
extends EditorPlugin
## Pixel Forge — главный плагин модульной экосистемы для 2D пиксельных игр в Godot 4.

const REGISTRY_SCRIPT := preload("res://addons/pixel_forge/core/pf_registry.gd")
const DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_studio_dock.gd")
const INSPECTOR_SCRIPT := preload("res://addons/pixel_forge/editor/pf_inspector_plugin.gd")
const ANIM_DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_animation_timeline_dock.gd")

var _registry: PFRegistry = null
var _dock: PFStudioDock = null
var _inspector: PFInspectorPlugin = null
var _anim_dock: PFAnimationTimelineDock = null


func _enter_tree() -> void:
	_registry = REGISTRY_SCRIPT.new()
	_registry.build_catalog()
	_registry.register_all_enabled(self)

	_dock = DOCK_SCRIPT.new()
	add_control_to_dock(EditorPlugin.DOCK_SLOT_RIGHT_UL, _dock)
	_dock.setup(self, _registry)

	_inspector = INSPECTOR_SCRIPT.new()
	add_inspector_plugin(_inspector)

	_anim_dock = ANIM_DOCK_SCRIPT.new()
	add_control_to_bottom_panel(_anim_dock, "PF Animator")

	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and not sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.connect(_on_editor_selection_changed)


func _on_editor_selection_changed() -> void:
	if _anim_dock == null:
		return
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel == null:
		return
	var nodes: Array[Node] = sel.get_selected_nodes()
	var found: PFLayeredAnimator2D = null
	for n in nodes:
		if n is PFLayeredAnimator2D:
			found = n as PFLayeredAnimator2D
			break
	_anim_dock.bind_animator(found)


func _exit_tree() -> void:
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.disconnect(_on_editor_selection_changed)
	if _anim_dock != null:
		remove_control_from_bottom_panel(_anim_dock)
		_anim_dock.queue_free()
		_anim_dock = null
	if _inspector != null:
		remove_inspector_plugin(_inspector)
		_inspector = null
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
	if _registry != null:
		_registry.unregister_all(self)
		_registry = null
