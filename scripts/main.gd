extends Node2D
## Pixel Forge 2D Game Template — Clean Starter Entrypoint.
##
## Replace or extend this scene when starting your game.
## Demonstrates booting `PFWorldMapRuntime`, `PFWorldBuilder`, and `PFMinimapWidget`
## directly from `res://worlds/template_world/world.json`.

const TEMPLATE_WORLD_PATH := "res://worlds/template_world/world.json"

var world_runtime: PFWorldMapRuntime = null
var active_room_node: Node2D = null
var minimap: PFMinimapWidget = null


func _ready() -> void:
	PFGrid.apply_nearest(self)

	# Clean dark atmospheric backdrop behind the starter room
	var bg := ColorRect.new()
	bg.name = "Backdrop"
	bg.color = Color("#111722")
	bg.position = Vector2.ZERO
	bg.size = Vector2(480, 270)
	bg.z_index = -100
	add_child(bg)

	world_runtime = PFWorldMapRuntime.new()
	world_runtime.name = "WorldMapRuntime"
	add_child(world_runtime)

	if FileAccess.file_exists(TEMPLATE_WORLD_PATH) and world_runtime.load_world(TEMPLATE_WORLD_PATH):
		var start_room: PFRoomData = world_runtime.world_data.get_room(world_runtime.current_room_id)
		if start_room != null:
			active_room_node = PFWorldBuilder.build_room_node(
				start_room,
				world_runtime.world_data.terrain_ruleset,
				world_runtime.world_data.biomes.get(start_room.biome, {}) as Dictionary
			)
			add_child(active_room_node)
			if not start_room.spawns.is_empty():
				var sp0: Dictionary = start_room.spawns[0]
				world_runtime.player_tile_pos = Vector2i(int(sp0.get("x", 4)), int(sp0.get("y", 14)))

	var hud := CanvasLayer.new()
	hud.name = "TemplateHUD"
	add_child(hud)

	var pill := ColorRect.new()
	pill.color = Color(0.05, 0.08, 0.13, 0.85)
	pill.position = Vector2(8, 6)
	pill.size = Vector2(262, 18)
	hud.add_child(pill)

	var lbl := Label.new()
	lbl.text = "Pixel Forge v2.0 Template  |  Open 'World' tab"
	lbl.position = Vector2(13, 7)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color("#cde8f5"))
	hud.add_child(lbl)

	minimap = PFMinimapWidget.new()
	minimap.name = "Minimap"
	minimap.reveal_all_rooms = true
	minimap.pixels_per_tile = 1.25
	minimap.position = Vector2(364, 6)
	minimap.size = Vector2(110, 62)
	minimap.bind_runtime(world_runtime)
	hud.add_child(minimap)
