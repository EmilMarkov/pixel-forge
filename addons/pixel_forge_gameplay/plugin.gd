@tool
extends EditorPlugin
## Независимый нативный Main Screen EditorPlugin «Gameplay» (§§10-11, §§34-39).

const EDITOR_SCENE_PATH := "res://addons/pixel_forge_studio/editors/gameplay/gameplay_main_editor.tscn"

var _core: PFStudioCore = null
var _editor_view: PFStudioGameplayMainEditor = null


func _enter_tree() -> void:
	_core = PFStudioCore.acquire(self)
	_core.register_main_editor("gameplay", self)
	var sc: PackedScene = load(EDITOR_SCENE_PATH) as PackedScene
	if sc == null:
		return
	_editor_view = sc.instantiate() as PFStudioGameplayMainEditor
	var main_vp: Control = get_editor_interface().get_editor_main_screen()
	if main_vp != null:
		main_vp.add_child(_editor_view)
	_editor_view.setup(_core)
	_make_visible(false)


func _exit_tree() -> void:
	if _editor_view != null and is_instance_valid(_editor_view):
		_editor_view.dispose()
		_editor_view.queue_free()
	_editor_view = null
	if _core != null:
		_core.unregister_main_editor("gameplay", self)
		PFStudioCore.release(self)
		_core = null


func _has_main_screen() -> bool:
	return true


func _get_plugin_name() -> String:
	return "Gameplay"


func _get_plugin_icon() -> Texture2D:
	return PFStudioEditorStyle.get_pf_icon("gameplay_tab")


func _make_visible(vis: bool) -> void:
	if _editor_view != null and is_instance_valid(_editor_view):
		_editor_view.set_editor_visible(vis)


func get_editor_view() -> PFStudioGameplayMainEditor:
	return _editor_view
