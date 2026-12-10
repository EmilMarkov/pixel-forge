@tool
class_name PFWorldData
extends RefCounted
## Interconnected World Manifest (Pixel Forge World v2.0 — MetSys + LDtk World Model).
##
## Holds the world layout graph, biome palette, room coordinates, global story flags,
## progression gates, and loaded `PFRoomData` instances + optional `PFTerrainRuleSet`.

var world_id: String = "world"
var title: String = "Untitled World"
var default_projection: String = "side_view" ## "side_view" | "top_down"
var tile_size_px: int = 16
var start_room_id: String = ""
var start_spawn_id: String = "default"
var source_path: String = ""
var base_dir: String = ""
var terrain_ruleset_path: String = ""

## biome_id -> { "name": String, "color": Color, "accent": Color, "ambient": Color }
var biomes: Dictionary = {}

## Ordered array of room manifest entries:
## { "id": String, "file": String, "world_pos": Vector2i, "biome": String, "scene_path": String, "tags": Array }
var room_entries: Array[Dictionary] = []

## room_id -> PFRoomData
var rooms: Dictionary = {}

## Global story flags & progression gate definitions
var global_flags: Dictionary = {}
var progression_abilities: Array[String] = []
var terrain_ruleset: PFTerrainRuleSet = null


static func discover_world_manifests(root_dir: String = "res://worlds") -> PackedStringArray:
	var found := PackedStringArray()
	if not DirAccess.dir_exists_absolute(root_dir):
		return found
	_scan_for_worlds(root_dir, found, 0)
	found.sort()
	return found


static func _scan_for_worlds(dir_path: String, out: PackedStringArray, depth: int) -> void:
	if depth > 3:
		return
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fn: String = da.get_next()
	while fn != "":
		if not fn.begins_with("."):
			var full: String = dir_path.path_join(fn)
			if da.current_is_dir():
				_scan_for_worlds(full, out, depth + 1)
			elif fn == "world.json":
				out.append(full)
		fn = da.get_next()
	da.list_dir_end()


static func load_from_json(path: String) -> PFWorldData:
	if not FileAccess.file_exists(path):
		return null
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return null
	var data: Dictionary = parsed as Dictionary
	var w := PFWorldData.new()
	w.source_path = path
	w.base_dir = path.get_base_dir()
	w.world_id = String(data.get("world_id", data.get("id", "world")))
	w.title = String(data.get("title", w.world_id))
	w.default_projection = String(data.get("default_projection", "side_view"))
	w.tile_size_px = clampi(int(data.get("tile_size_px", 16)), 4, 64)
	w.start_room_id = String(data.get("start_room_id", ""))
	w.start_spawn_id = String(data.get("start_spawn_id", "default"))
	w.terrain_ruleset_path = String(data.get("terrain_ruleset", ""))

	var raw_biomes: Dictionary = data.get("biomes", {}) as Dictionary
	for bid in raw_biomes.keys():
		var bd: Dictionary = raw_biomes[bid] as Dictionary
		w.biomes[String(bid)] = {
			"id": String(bid),
			"name": String(bd.get("name", String(bid))),
			"color": Color(String(bd.get("color", "#304860"))),
			"accent": Color(String(bd.get("accent", "#7cf0e4"))),
			"ambient": Color(String(bd.get("ambient", "#1a2230"))),
		}

	if data.get("global_flags", {}) is Dictionary:
		w.global_flags = (data["global_flags"] as Dictionary).duplicate(true)
	for ab in (data.get("progression_abilities", []) as Array):
		w.progression_abilities.append(String(ab))

	if w.terrain_ruleset_path != "":
		var resolved_ts: String = w.resolve_path(w.terrain_ruleset_path)
		w.terrain_ruleset = PFTerrainRuleSet.load_from_json(resolved_ts)
	else:
		w.terrain_ruleset = PFTerrainRuleSet.create_default(w.tile_size_px)

	for re_v in (data.get("rooms", []) as Array):
		if not (re_v is Dictionary):
			continue
		var re: Dictionary = re_v as Dictionary
		var wp_raw: Variant = re.get("world_pos", [0, 0])
		var wp := Vector2i.ZERO
		if wp_raw is Array and (wp_raw as Array).size() >= 2:
			wp = Vector2i(int((wp_raw as Array)[0]), int((wp_raw as Array)[1]))
		elif wp_raw is Dictionary:
			wp = Vector2i(int((wp_raw as Dictionary).get("x", 0)), int((wp_raw as Dictionary).get("y", 0)))
		var entry := {
			"id": String(re.get("id", "")),
			"file": String(re.get("file", "")),
			"world_pos": wp,
			"biome": String(re.get("biome", "")),
			"scene_path": String(re.get("scene_path", "")),
			"tags": (re.get("tags", []) as Array).duplicate(),
		}
		w.room_entries.append(entry)
		if entry["file"] != "":
			var rpath: String = w.resolve_path(String(entry["file"]))
			var room: PFRoomData = PFRoomData.load_from_json(rpath)
			if room != null:
				if entry["id"] != "":
					room.room_id = String(entry["id"])
				if entry["biome"] != "" and room.biome == "default":
					room.biome = String(entry["biome"])
				if entry["scene_path"] != "" and room.scene_path == "":
					room.scene_path = String(entry["scene_path"])
				w.rooms[room.room_id] = room

	if w.start_room_id == "" and not w.room_entries.is_empty():
		w.start_room_id = String(w.room_entries[0]["id"])
	return w


func resolve_path(rel_or_res: String) -> String:
	if rel_or_res.begins_with("res://") or rel_or_res.begins_with("user://") or rel_or_res.begins_with("/"):
		return rel_or_res
	return base_dir.path_join(rel_or_res)


func get_room(room_id: String) -> PFRoomData:
	return rooms.get(room_id, null) as PFRoomData


func get_room_entry(room_id: String) -> Dictionary:
	for re in room_entries:
		if String(re.get("id", "")) == room_id:
			return re
	return {}


func get_room_world_rect(room_id: String) -> Rect2i:
	var re: Dictionary = get_room_entry(room_id)
	var room: PFRoomData = get_room(room_id)
	var raw_pos: Variant = re.get("world_pos", Vector2i.ZERO)
	var pos := Vector2i.ZERO
	if raw_pos is Vector2i:
		pos = raw_pos
	elif raw_pos is Array and (raw_pos as Array).size() >= 2:
		var arr := raw_pos as Array
		pos = Vector2i(int(arr[0]), int(arr[1]))
	var sz := Vector2i(room.grid_w, room.grid_h) if room != null else Vector2i(30, 17)
	return Rect2i(pos, sz)


func set_room_world_pos(room_id: String, new_pos: Vector2i) -> void:
	for re in room_entries:
		if String(re.get("id", "")) == room_id:
			re["world_pos"] = new_pos
			return


func get_biome_color(biome_id: String) -> Color:
	if biomes.has(biome_id):
		return (biomes[biome_id] as Dictionary).get("color", Color("#304860")) as Color
	return Color("#304860")


func get_biome_accent(biome_id: String) -> Color:
	if biomes.has(biome_id):
		return (biomes[biome_id] as Dictionary).get("accent", Color("#7cf0e4")) as Color
	return Color("#7cf0e4")


func get_watched_file_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	if source_path != "":
		paths.append(source_path)
	if terrain_ruleset_path != "":
		paths.append(resolve_path(terrain_ruleset_path))
	for re in room_entries:
		var rf: String = String(re.get("file", ""))
		if rf != "":
			paths.append(resolve_path(rf))
	return paths


## Automatically arranges rooms by exit direction (BFS from start_room_id) without overlaps.
func auto_layout_rooms(gap_tiles: int = 4) -> void:
	if room_entries.is_empty():
		return
	var visited: Dictionary = {}
	var occupied: Array[Rect2i] = []
	var queue: Array[String] = []
	var start_id: String = start_room_id if rooms.has(start_room_id) else String(room_entries[0]["id"])
	set_room_world_pos(start_id, Vector2i.ZERO)
	visited[start_id] = true
	occupied.append(get_room_world_rect(start_id))
	queue.append(start_id)

	while not queue.is_empty():
		var cid: String = queue.pop_front()
		var croom: PFRoomData = get_room(cid)
		var crect: Rect2i = get_room_world_rect(cid)
		if croom == null:
			continue
		for ex in croom.exits:
			var tid: String = String(ex.get("to_room", ""))
			if tid == "" or not rooms.has(tid) or visited.has(tid):
				continue
			var troom: PFRoomData = get_room(tid)
			var ex_x: int = int(ex.get("x", 0))
			var ex_y: int = int(ex.get("y", 0))
			# Place neighbor along exit edge
			var cand: Vector2i
			if ex_x >= croom.grid_w - 3:
				cand = Vector2i(crect.position.x + crect.size.x + gap_tiles, crect.position.y)
			elif ex_x <= 2:
				cand = Vector2i(crect.position.x - troom.grid_w - gap_tiles, crect.position.y)
			elif ex_y <= 2:
				cand = Vector2i(crect.position.x, crect.position.y - troom.grid_h - gap_tiles)
			else:
				cand = Vector2i(crect.position.x, crect.position.y + crect.size.y + gap_tiles)
			# Resolve any overlap by nudging downward
			var cand_rect := Rect2i(cand, Vector2i(troom.grid_w, troom.grid_h))
			var tries: int = 0
			while _intersects_any(cand_rect, occupied) and tries < 24:
				cand.y += troom.grid_h + gap_tiles
				cand_rect = Rect2i(cand, Vector2i(troom.grid_w, troom.grid_h))
				tries += 1
			set_room_world_pos(tid, cand)
			visited[tid] = true
			occupied.append(cand_rect)
			queue.append(tid)

	# Place any disconnected rooms in a tidy bottom row
	var orphan_x: int = 0
	var max_y: int = 0
	for o in occupied:
		max_y = maxi(max_y, o.end.y)
	for re in room_entries:
		var rid: String = String(re["id"])
		if not visited.has(rid):
			var rm: PFRoomData = get_room(rid)
			var rw: int = rm.grid_w if rm != null else 30
			set_room_world_pos(rid, Vector2i(orphan_x, max_y + gap_tiles * 2))
			orphan_x += rw + gap_tiles


func _intersects_any(rect: Rect2i, list: Array[Rect2i]) -> bool:
	for other in list:
		if rect.intersects(other):
			return true
	return false


func to_dict() -> Dictionary:
	var b_out: Dictionary = {}
	for bid in biomes.keys():
		var bd: Dictionary = biomes[bid] as Dictionary
		b_out[bid] = {
			"name": String(bd.get("name", bid)),
			"color": "#" + (bd.get("color", Color("#304860")) as Color).to_html(false),
			"accent": "#" + (bd.get("accent", Color("#7cf0e4")) as Color).to_html(false),
			"ambient": "#" + (bd.get("ambient", Color("#1a2230")) as Color).to_html(false),
		}
	var r_out: Array[Dictionary] = []
	for re in room_entries:
		var wp: Vector2i = re.get("world_pos", Vector2i.ZERO) as Vector2i
		r_out.append({
			"id": String(re.get("id", "")),
			"file": String(re.get("file", "")),
			"world_pos": [wp.x, wp.y],
			"biome": String(re.get("biome", "")),
			"scene_path": String(re.get("scene_path", "")),
			"tags": re.get("tags", []),
		})
	return {
		"world_id": world_id,
		"title": title,
		"default_projection": default_projection,
		"tile_size_px": tile_size_px,
		"start_room_id": start_room_id,
		"start_spawn_id": start_spawn_id,
		"terrain_ruleset": terrain_ruleset_path,
		"biomes": b_out,
		"progression_abilities": progression_abilities,
		"global_flags": global_flags,
		"rooms": r_out,
	}


func save_to_json(path: String = "") -> Error:
	var target: String = path if path != "" else source_path
	if target == "":
		return ERR_INVALID_PARAMETER
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	source_path = target
	return OK
