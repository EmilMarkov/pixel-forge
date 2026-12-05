@tool
class_name PFTopDownModule
extends PFSubPlugin
## Runtime Module: Top-Down 2D / 3/4 Kit.
## Provides 4/8-dir pixel-perfect movement, Y-sort foot anchors with contact shadows,
## and overhead canopy fade-out for roofs, arches, and foliage.

const BASE_DIR := "res://addons/pixel_forge/topdown/"


func _init() -> void:
	module_id = "topdown_2d"
	display_name = "Top-Down 2D / 3/4 Kit"
	category = "Top-Down"
	version = "2.0.0"
	stage = 2
	status = "implemented"
	description = "4/8-направленный пиксельный контроллер движения (PFTopDownController2D), Y-Sort опора стоп с тенью (PFYSortAnchor2D) и прозрачные навесы/крыши (PFOverheadCanopy2D)."
	node_types = [
		{"name": "PFTopDownController2D", "base": "CharacterBody2D", "script": BASE_DIR + "pf_topdown_controller_2d.gd", "icon": "CharacterBody2D"},
		{"name": "PFYSortAnchor2D", "base": "Node2D", "script": BASE_DIR + "pf_ysort_anchor_2d.gd", "icon": "Node2D"},
		{"name": "PFOverheadCanopy2D", "base": "Area2D", "script": BASE_DIR + "pf_overhead_canopy_2d.gd", "icon": "Area2D"},
	]


func matches_node(target: Node) -> bool:
	return (
		target is PFTopDownController2D
		or target is PFYSortAnchor2D
		or target is PFOverheadCanopy2D
	)
