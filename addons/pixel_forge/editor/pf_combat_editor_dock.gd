@tool
class_name PFCombatEditorDock
extends VBoxContainer
## Тонкая обёртка Godot Editor Dock вокруг переиспользуемого `PFCombatEditorPanel` (Pixel Forge v5.1.1, §§82-85).
## Логика таймлайна, контракта данных и preview-режима полностью отделена от Godot dock host,
## что позволяет без изменений переиспользовать панель в будущем Pixel Forge Studio v1.0.

var panel: PFCombatEditorPanel = null


func _ready() -> void:
	custom_minimum_size = Vector2(0.0, 210.0)
	if panel == null:
		panel = PFCombatEditorPanel.new()
		panel.name = "CombatEditorPanel"
		add_child(panel)


func set_undo_redo(ur: EditorUndoRedoManager) -> void:
	if panel == null:
		panel = PFCombatEditorPanel.new()
		panel.name = "CombatEditorPanel"
		add_child(panel)
	panel.set_undo_redo(ur)


func inspect_selection(nodes: Array[Node]) -> void:
	if panel != null:
		panel.inspect_selection(nodes)


func get_timeline_contract() -> Dictionary:
	return panel.get_timeline_contract() if panel != null else {}
