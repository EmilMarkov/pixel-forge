@tool
class_name PFPixelUiModule
extends PFSubPlugin
## Независимый модуль Д10: Pixel UI Engine.

const BASE_DIR := "res://addons/pixel_forge/ui/"


func _init() -> void:
	module_id = "pixel_ui"
	display_name = "Pixel UI Engine"
	category = "UI"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Анимированный пиксельный интерфейс: пружинные кнопки PFAnimatedButton, печатная машинка с эффектами PFTypewriterLabel и переходы PFUiPanelTransition."
	node_types = [
		{"name": "PFAnimatedButton", "base": "Button", "script": BASE_DIR + "pf_animated_button.gd", "icon": "Button"},
		{"name": "PFTypewriterLabel", "base": "Control", "script": BASE_DIR + "pf_typewriter_label.gd", "icon": "Label"},
		{"name": "PFUiPanelTransition", "base": "Control", "script": BASE_DIR + "pf_ui_panel_transition.gd", "icon": "PanelContainer"},
	]
	preset_ids = ["jade_resonance", "cathedral_brass", "blood_gothic", "clean_retro"]


func create_preset(id: String) -> PFPreset:
	return PFUiPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFAnimatedButton or target is PFTypewriterLabel
