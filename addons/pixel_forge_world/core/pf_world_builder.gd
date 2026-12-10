@tool
class_name PFWorldBuilder
extends RefCounted
## Room JSON -> Playable Godot 4 Scene Builder (Pixel Forge World v2.0).
##
## Compiles any `PFRoomData` JSON (plus `PFTerrainRuleSet` autotile rules) into a real
## Godot 4 `.tscn` scene with:
## - `TileMapLayer` per active tile layer (`Ground`, `Walls`, `OneWay`, `Water`, `Hazards`, `Decor`, `Overhead`)
## - Real `TileSet` + `TileSetAtlasSource` (from custom PNG tileset or crisp generated placeholder atlas)
## - Automatic physics collision polygons on solid layers (and one-way collision on `OneWay`)
## - `YSortEntities` (`y_sort_enabled = true` for `top_down`) containing `Spawns`, `Exits` (`Area2D`), and `Entities` (`Marker2D` with metadata)
## - `CameraBounds` metadata for `PFCinematicCamera2D` / `PFJuiceCamera2D`.

static func build_room_node(room: PFRoomData, ruleset: PFTerrainRuleSet = null, biome_info: Dictionary = {}) -> Node2D:
	var rs: PFTerrainRuleSet = ruleset if ruleset != null else PFTerrainRuleSet.create_default(room.tile_size_px)
	var root := Node2D.new()
	root.name = _sanitize_node_name(room.room_id)
	root.set_meta("room_id", room.room_id)
	root.set_meta("room_title", room.title)
	root.set_meta("biome", room.biome)
	root.set_meta("projection", room.projection)
	root.set_meta("grid_size", Vector2i(room.grid_w, room.grid_h))
	root.set_meta("tile_size_px", room.tile_size_px)
	root.set_meta("camera_bounds", room.camera_bounds)
	root.set_meta("flags", room.flags.duplicate(true))
	if not biome_info.is_empty():
		root.set_meta("biome_color", biome_info.get("color", Color("#304860")))

	var tileset: TileSet = _build_tileset(room, rs)

	# 1. TileMapLayer stack
	var layers_root := Node2D.new()
	layers_root.name = "TileLayers"
	root.add_child(layers_root)
	layers_root.owner = root

	var z_map := {
		"ground": -20,
		"water": -15,
		"walls": -10,
		"oneway": -8,
		"hazards": -6,
		"elevation": -5,
		"decor": -2,
		"overhead": 20,
	}

	for lname in PFRoomData.LAYER_ORDER:
		if not room.layers.has(lname) or room.count_non_zero_cells(lname) == 0:
			continue
		var tml := TileMapLayer.new()
		tml.name = lname.capitalize() + "Layer"
		tml.tile_set = tileset
		tml.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tml.z_index = int(z_map.get(lname, 0))
		if lname == "walls" and room.projection == "top_down":
			tml.y_sort_enabled = true
		var grid: Array = room.layers[lname] as Array
		var use_autotile: bool = (lname == "ground" or lname == "walls")
		for y in room.grid_h:
			var row: Array = grid[y] as Array
			for x in room.grid_w:
				var tid: int = int(row[x])
				if tid <= 0:
					continue
				var atlas_c: Vector2i
				if use_autotile and rs.tileset_texture_path != "":
					atlas_c = rs.resolve_atlas_coords(grid, x, y, true)
				else:
					atlas_c = Vector2i(clampi(tid - 1, 0, 7), _layer_atlas_row(lname))
				tml.set_cell(Vector2i(x, y), 0, atlas_c)
		layers_root.add_child(tml)
		tml.owner = root

	# 2. Entities, Spawns & Exits container (Y-sorted in Top-Down!)
	var entities_root := Node2D.new()
	entities_root.name = "YSortEntities" if room.projection == "top_down" else "Entities"
	entities_root.y_sort_enabled = (room.projection == "top_down")
	root.add_child(entities_root)
	entities_root.owner = root

	var spawns_root := Node2D.new()
	spawns_root.name = "Spawns"
	entities_root.add_child(spawns_root)
	spawns_root.owner = root
	for sp in room.spawns:
		var m := Marker2D.new()
		m.name = _sanitize_node_name("Spawn_" + String(sp.get("id", "default")))
		m.position = Vector2(
			(float(sp.get("x", 0)) + 0.5) * float(room.tile_size_px),
			(float(sp.get("y", 0)) + (1.0 if room.projection == "side_view" else 0.5)) * float(room.tile_size_px)
		)
		m.set_meta("spawn_id", String(sp.get("id", "default")))
		m.set_meta("facing", String(sp.get("facing", "right")))
		spawns_root.add_child(m)
		m.owner = root

	var exits_root := Node2D.new()
	exits_root.name = "Exits"
	entities_root.add_child(exits_root)
	exits_root.owner = root
	for ex in room.exits:
		var area := Area2D.new()
		area.name = _sanitize_node_name("Exit_" + String(ex.get("id", "door")))
		area.collision_layer = 0
		area.collision_mask = 0xFFFFFFFF
		area.monitoring = true
		area.monitorable = false
		area.add_to_group(&"pf_world_exit")
		var ex_w: float = maxf(1.0, float(ex.get("w", 1))) * float(room.tile_size_px)
		var ex_h: float = maxf(1.0, float(ex.get("h", 2))) * float(room.tile_size_px)
		area.position = Vector2(
			float(ex.get("x", 0)) * float(room.tile_size_px) + ex_w * 0.5,
			float(ex.get("y", 0)) * float(room.tile_size_px) + ex_h * 0.5
		)
		area.set_meta("exit_id", String(ex.get("id", "")))
		area.set_meta("edge", String(ex.get("edge", "")))
		area.set_meta("to_room", String(ex.get("to_room", "")))
		area.set_meta("to_spawn", String(ex.get("to_spawn", "")))
		area.set_meta("requires_ability", String(ex.get("requires_ability", "")))
		area.set_meta("requires_flag", String(ex.get("requires_flag", "")))
		area.set_meta("one_way", bool(ex.get("one_way", false)))
		var cs := CollisionShape2D.new()
		cs.name = "Shape"
		var rect_s := RectangleShape2D.new()
		rect_s.size = Vector2(ex_w, ex_h)
		cs.shape = rect_s
		area.add_child(cs)
		exits_root.add_child(area)
		area.owner = root
		cs.owner = root

	var props_root := Node2D.new()
	props_root.name = "PlacedEntities"
	props_root.y_sort_enabled = (room.projection == "top_down")
	entities_root.add_child(props_root)
	props_root.owner = root
	for ent in room.entities:
		var em := Marker2D.new()
		em.name = _sanitize_node_name(String(ent.get("id", "entity")))
		em.position = Vector2(
			(float(ent.get("x", 0.0)) + 0.5) * float(room.tile_size_px),
			(float(ent.get("y", 0.0)) + (1.0 if room.projection == "side_view" else 0.5)) * float(room.tile_size_px)
		)
		em.set_meta("entity_id", String(ent.get("id", "")))
		em.set_meta("kind", String(ent.get("kind", "prop")))
		em.set_meta("props", (ent.get("props", {}) as Dictionary).duplicate(true))
		props_root.add_child(em)
		em.owner = root

	return root


static func build_and_save_room_scene(room: PFRoomData, target_scene_path: String = "", ruleset: PFTerrainRuleSet = null, biome_info: Dictionary = {}) -> Dictionary:
	var out_path: String = target_scene_path if target_scene_path != "" else room.scene_path
	if out_path == "":
		var base_dir: String = room.source_path.get_base_dir() if room.source_path != "" else "res://scenes/rooms"
		out_path = base_dir.path_join(room.room_id + ".tscn")
	var parent_dir: String = out_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent_dir):
		DirAccess.make_dir_recursive_absolute(parent_dir)

	var node: Node2D = build_room_node(room, ruleset, biome_info)
	var ps := PackedScene.new()
	var pack_err: Error = ps.pack(node)
	node.free()
	if pack_err != OK:
		return {"ok": false, "error": "pack_failed:%d" % pack_err, "path": out_path}
	var save_err: Error = ResourceSaver.save(ps, out_path)
	if save_err != OK:
		return {"ok": false, "error": "save_failed:%d" % save_err, "path": out_path}
	return {"ok": true, "path": out_path}


static func build_all_world_scenes(world: PFWorldData) -> Dictionary:
	var built: Array[String] = []
	var failed: Array[Dictionary] = []
	for re in world.room_entries:
		var rid: String = String(re.get("id", ""))
		var room: PFRoomData = world.get_room(rid)
		if room == null:
			failed.append({"room_id": rid, "error": "room_not_loaded"})
			continue
		var target: String = String(re.get("scene_path", room.scene_path))
		if target == "":
			target = world.base_dir.path_join("scenes/" + rid + ".tscn")
		var binfo: Dictionary = world.biomes.get(room.biome, {}) as Dictionary
		var res: Dictionary = build_and_save_room_scene(room, target, world.terrain_ruleset, binfo)
		if bool(res.get("ok", false)):
			built.append(String(res["path"]))
		else:
			failed.append({"room_id": rid, "error": String(res.get("error", "unknown"))})
	return {"ok": failed.is_empty(), "built": built, "failed": failed}


static func _layer_atlas_row(lname: String) -> int:
	match lname:
		"ground": return 0
		"walls": return 1
		"oneway": return 2
		"water": return 3
		"hazards": return 4
		"decor": return 5
		"overhead": return 6
		_: return 0


static func _build_tileset(room: PFRoomData, rs: PFTerrainRuleSet) -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(room.tile_size_px, room.tile_size_px)
	ts.add_physics_layer(0)

	var src := TileSetAtlasSource.new()
	src.texture_region_size = Vector2i(room.tile_size_px, room.tile_size_px)

	var tex: Texture2D = null
	if rs != null and rs.tileset_texture_path != "" and ResourceLoader.exists(rs.tileset_texture_path):
		tex = ResourceLoader.load(rs.tileset_texture_path) as Texture2D

	if tex == null:
		tex = _make_procedural_atlas(room.tile_size_px, rs)

	src.texture = tex
	ts.add_source(src, 0)
	var cols: int = maxi(1, int(tex.get_width()) / room.tile_size_px)
	var rows: int = maxi(1, int(tex.get_height()) / room.tile_size_px)
	var half: float = float(room.tile_size_px) * 0.5
	var full_poly := PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half),
		Vector2(half, half), Vector2(-half, half),
	])
	var oneway_poly := PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half),
		Vector2(half, -half + 4.0), Vector2(-half, -half + 4.0),
	])

	for ry in rows:
		for rx in cols:
			var coord := Vector2i(rx, ry)
			src.create_tile(coord)
			var td: TileData = src.get_tile_data(coord, 0)
			if td == null:
				continue
			# Solid collision on ground (side_view) and walls (both projections)
			var is_solid_row: bool = (ry == 1) or (ry == 0 and room.projection == "side_view")
			if is_solid_row:
				td.add_collision_polygon(0)
				td.set_collision_polygon_points(0, 0, full_poly)
			elif ry == 2:
				td.add_collision_polygon(0)
				td.set_collision_polygon_points(0, 0, oneway_poly)
				td.set_collision_polygon_one_way(0, 0, true)

	return ts


static func _make_procedural_atlas(tile_px: int, rs: PFTerrainRuleSet) -> ImageTexture:
	var cols: int = 8
	var rows: int = 7
	var img := Image.create(cols * tile_px, rows * tile_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var row_colors: Array[Color] = [
		Color("#48586e"), # 0: ground
		Color("#5a5158"), # 1: walls
		Color("#8a6a46"), # 2: oneway
		Color(0.18, 0.48, 0.68, 0.72), # 3: water
		Color("#c94248"), # 4: hazards
		Color("#567c6a"), # 5: decor
		Color(0.28, 0.34, 0.44, 0.85), # 6: overhead
	]
	for ry in rows:
		for rx in cols:
			var base_c: Color = row_colors[ry]
			if rs != null and ry <= 1 and rs.terrains.has(rx + 1):
				base_c = rs.get_terrain_color(rx + 1)
			else:
				base_c = base_c.lightened((float(rx) - 1.0) * 0.05)
			var ox: int = rx * tile_px
			var oy: int = ry * tile_px
			var hi_c: Color = base_c.lightened(0.18)
			var lo_c: Color = base_c.darkened(0.25)
			for py in tile_px:
				for px in tile_px:
					var c: Color = base_c
					if ry == 2 and py >= 5:
						continue
					if py == 0 or px == 0:
						c = hi_c
					elif py == tile_px - 1 or px == tile_px - 1:
						c = lo_c
					img.set_pixel(ox + px, oy + py, c)
	return ImageTexture.create_from_image(img)


static func _sanitize_node_name(raw: String) -> String:
	var out: String = raw.strip_edges()
	for bad in [".", ":", "@", "/", "\"", "%", " "]:
		out = out.replace(bad, "_")
	return out if out != "" else "Room"
