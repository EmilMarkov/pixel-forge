extends Node2D
## Pixel Forge v2.1 — Clean Starter Entrypoint.
##
## Replace or extend this scene when starting your game.
## Demonstrates booting `PFWorldRoomManager` (deterministic room loader & transition
## orchestrator) together with `PFMinimapWidget` from `res://worlds/template_world/world.json`.

const TEMPLATE_WORLD_PATH := "res://worlds/template_world/world.json"

var room_manager: PFWorldRoomManager = null
var minimap: PFMinimapWidget = null
var status_label: Label = null


func _ready() -> void:
	PFGrid.apply_nearest(self)

	# Clean dark atmospheric backdrop behind the active room
	var bg := ColorRect.new()
	bg.name = "Backdrop"
	bg.color = Color("#111722")
	bg.position = Vector2.ZERO
	bg.size = Vector2(480, 270)
	bg.z_index = -100
	add_child(bg)

	room_manager = PFWorldRoomManager.new()
	room_manager.name = "WorldRoomManager"
	room_manager.world_manifest_path = TEMPLATE_WORLD_PATH
	add_child(room_manager)
	room_manager.room_loaded.connect(_on_room_loaded)

	var hud := CanvasLayer.new()
	hud.name = "TemplateHUD"
	add_child(hud)

	var pill := ColorRect.new()
	pill.color = Color(0.05, 0.08, 0.13, 0.85)
	pill.position = Vector2(8, 6)
	pill.size = Vector2(280, 18)
	hud.add_child(pill)

	status_label = Label.new()
	status_label.text = "Pixel Forge Template  |  Open 'World' tab"
	status_label.position = Vector2(13, 7)
	status_label.add_theme_font_size_override("font_size", 10)
	status_label.add_theme_color_override("font_color", Color("#cde8f5"))
	hud.add_child(status_label)

	minimap = PFMinimapWidget.new()
	minimap.name = "Minimap"
	minimap.reveal_all_rooms = true
	minimap.pixels_per_tile = 1.25
	minimap.position = Vector2(364, 6)
	minimap.size = Vector2(110, 62)
	hud.add_child(minimap)

	if FileAccess.file_exists(TEMPLATE_WORLD_PATH) and room_manager.load_world_and_start(TEMPLATE_WORLD_PATH):
		minimap.bind_runtime(room_manager.world_runtime)


func _on_room_loaded(_room_id: String, room_data: PFRoomData, _room_node: Node2D, spawn_pos: Vector2, _facing: String) -> void:
	if status_label != null and room_data != null:
		status_label.text = "Pixel Forge  |  %s (%s)" % [room_data.title, room_data.projection]
	if room_manager != null and room_manager.world_runtime != null:
		room_manager.world_runtime.update_player_world_pos(spawn_pos)
