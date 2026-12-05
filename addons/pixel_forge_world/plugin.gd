@tool
extends EditorPlugin
## Pixel Forge World Viewer & Builder (v2.0) — Main Screen EditorPlugin.
##
## Designed as an AI-first visual world viewer & inspector (not a heavy mouse-painting editor):
## - Automatically discovers `res://worlds/*/world.json`;
## - Watches JSON files on disk and live-reloads when AI edits rooms/worlds;
## - Visualizes interconnected worlds, biomes, multi-layer tiles, entities, progression gates & channels;
## - Validates room reachability/exits/floating props and compiles room JSON into playable Godot 4 `.tscn` scenes.

const WORLD_VIEWER_SCRIPT := preload("res://addons/pixel_forge_world/editor/pf_world_viewer.gd")

var _viewer: Control = null


func _enter_tree() -> void:
	_viewer = WORLD_VIEWER_SCRIPT.new()
	_viewer.name = "PFWorldViewer"
	_viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer.visible = false
	if _viewer.has_method("set_editor_interface_ref"):
		_viewer.call("set_editor_interface_ref", get_editor_interface())
	get_editor_interface().get_editor_main_screen().add_child(_viewer)
	_make_visible(false)


func _exit_tree() -> void:
	if _viewer != null and is_instance_valid(_viewer):
		_viewer.queue_free()
	_viewer = null


func _has_main_screen() -> bool:
	return true


func _make_visible(visible_flag: bool) -> void:
	if _viewer != null and is_instance_valid(_viewer):
		_viewer.visible = visible_flag
		if visible_flag and _viewer.has_method("on_viewer_shown"):
			_viewer.call("on_viewer_shown")


func _get_plugin_name() -> String:
	return "World"


func _get_plugin_icon() -> Texture2D:
	return get_editor_interface().get_editor_theme().get_icon("GridMap", "EditorIcons")
