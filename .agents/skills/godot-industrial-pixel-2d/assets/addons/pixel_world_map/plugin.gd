@tool
extends EditorPlugin
## Pixel World Map — вкладка редактора Godot 4 для визуализации всех комнат,
## их связей (переходы, каналы, флаги Story) и автоматического аудита парящих объектов.

const ViewScript := preload("world_map_view.gd")

var _view: Control


func _enter_tree() -> void:
	_view = ViewScript.new()
	_view.editor_iface = get_editor_interface()
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	get_editor_interface().get_editor_main_screen().add_child(_view)
	_make_visible(false)


func _exit_tree() -> void:
	if _view != null and is_instance_valid(_view):
		_view.queue_free()
		_view = null


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if _view != null:
		_view.visible = visible
		if visible:
			_view.reload_rooms()


func _get_plugin_name() -> String:
	return "World Map"


func _get_plugin_icon() -> Texture2D:
	return get_editor_interface().get_editor_theme().get_icon(&"GridMap", &"EditorIcons")
