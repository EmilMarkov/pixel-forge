@tool
class_name PFRoomData
extends RefCounted
## Multi-Layer 2D Room Data Model (Pixel Forge World v2.0 — Side-View & Top-Down).
##
## Inspired by LDtk Levels + Tiled Layers + MetSys Room Definitions.
## Supports both compact 2D int grids (`rows[y][x]`) AND sparse cell arrays (`[[x, y, id], ...]`).

const LAYER_ORDER: PackedStringArray = [
	"ground",
	"walls",
	"oneway",
	"water",
	"hazards",
	"elevation",
	"decor",
	"overhead",
]

var room_id: String = ""
var title: String = ""
var biome: String = "default"
var projection: String = "side_view" ## "side_view" | "top_down"
var grid_w: int = 30
var grid_h: int = 17
var tile_size_px: int = 16
var source_path: String = ""
var scene_path: String = ""

## layer_name -> Array of rows (each row is Array[int] of length grid_w)
var layers: Dictionary = {}

## Structured room elements:
## spawns:   [{ "id": String, "x": int, "y": int, "facing": String }]
## exits:    [{ "id": String, "x": int, "y": int, "w": int, "h": int, "to_room": String, "to_spawn": String, "requires_ability": String, "requires_flag": String, "one_way": bool, "label": String }]
## entities: [{ "id": String, "kind": String, "x": float, "y": float, "grounded": bool, "layer": String, "props": Dictionary }]
## channels: [{ "id": String, "source": String, "target": String, "kind": String }]
var spawns: Array[Dictionary] = []
var exits: Array[Dictionary] = []
var entities: Array[Dictionary] = []
var channels: Array[Dictionary] = []
var flags: Dictionary = {}
var camera_bounds: Rect2 = Rect2()
var custom_meta: Dictionary = {}


func get_pixel_size() -> Vector2:
	return Vector2(float(grid_w * tile_size_px), float(grid_h * tile_size_px))


func ensure_layer(layer_name: String) -> Array:
	if not layers.has(layer_name):
		var g: Array = []
		for _y in grid_h:
			var row: Array = []
			row.resize(grid_w)
			row.fill(0)
			g.append(row)
		layers[layer_name] = g
	return layers[layer_name] as Array


func get_cell(layer_name: String, x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= grid_w or y >= grid_h or not layers.has(layer_name):
		return 0
	var g: Array = layers[layer_name] as Array
	if y >= g.size():
		return 0
	var row: Array = g[y] as Array
	if x >= row.size():
		return 0
	return int(row[x])


func set_cell(layer_name: String, x: int, y: int, val: int) -> void:
	if x < 0 or y < 0 or x >= grid_w or y >= grid_h:
		return
	var g: Array = ensure_layer(layer_name)
	(g[y] as Array)[x] = val


func is_solid_at(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= grid_w or y >= grid_h:
		return true
	if projection == "top_down":
		return get_cell("walls", x, y) > 0
	return get_cell("ground", x, y) > 0 or get_cell("walls", x, y) > 0


func is_oneway_at(x: int, y: int) -> bool:
	return get_cell("oneway", x, y) > 0


func is_walkable_topdown(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= grid_w or y >= grid_h:
		return false
	if get_cell("walls", x, y) > 0 or get_cell("hazards", x, y) > 0:
		return false
	if layers.has("ground"):
		return get_cell("ground", x, y) > 0
	return true


func find_spawn(spawn_id: String) -> Dictionary:
	for sp in spawns:
		if String(sp.get("id", "")) == spawn_id:
			return sp
	return {}


func find_entity(entity_id: String) -> Dictionary:
	for ent in entities:
		if String(ent.get("id", "")) == entity_id:
			return ent
	return {}


func count_non_zero_cells(layer_name: String) -> int:
	if not layers.has(layer_name):
		return 0
	var cnt: int = 0
	var g: Array = layers[layer_name] as Array
	for row_v in g:
		for c in (row_v as Array):
			if int(c) > 0:
				cnt += 1
	return cnt


static func from_dict(data: Dictionary, path: String = "") -> PFRoomData:
	var r := PFRoomData.new()
	r.source_path = path
	r.room_id = String(data.get("room_id", data.get("id", "room")))
	r.title = String(data.get("title", r.room_id))
	r.biome = String(data.get("biome", "default"))
	r.projection = String(data.get("projection", "side_view"))
	r.grid_w = clampi(int(data.get("grid_w", data.get("width", 30))), 4, 512)
	r.grid_h = clampi(int(data.get("grid_h", data.get("height", 17))), 4, 512)
	r.tile_size_px = clampi(int(data.get("tile_size_px", data.get("tile_size", 16))), 4, 64)
	r.scene_path = String(data.get("scene_path", ""))

	# Parse layers: accepts either dense 2D arrays OR sparse [[x,y,val], ...] OR ASCII string rows!
	var raw_layers: Dictionary = data.get("layers", {}) as Dictionary
	for lname in raw_layers.keys():
		var ldata: Variant = raw_layers[lname]
		var grid: Array = r.ensure_layer(String(lname))
		if ldata is Array:
			var arr: Array = ldata as Array
			if not arr.is_empty():
				if arr[0] is String:
					# Compact ASCII string rows: "." or " " = 0, "1".."9" = int, "#" = 1, "=" = 3, "~" = 4, "^" = 5
					for y in mini(r.grid_h, arr.size()):
						var line: String = String(arr[y])
						var row: Array = grid[y] as Array
						for x in mini(r.grid_w, line.length()):
							var ch: String = line.substr(x, 1)
							row[x] = _ascii_char_to_tile(ch)
				elif arr[0] is Array:
					var first_row: Array = arr[0] as Array
					# Detect sparse list [[x, y, id], ...] vs dense 2D grid
					var is_sparse: bool = (arr.size() != r.grid_h and first_row.size() == 3)
					if is_sparse:
						for tup_v in arr:
							var tup: Array = tup_v as Array
							if tup.size() >= 3:
								r.set_cell(String(lname), int(tup[0]), int(tup[1]), int(tup[2]))
					else:
						for y in mini(r.grid_h, arr.size()):
							var srow: Array = arr[y] as Array
							var drow: Array = grid[y] as Array
							for x in mini(r.grid_w, srow.size()):
								drow[x] = int(srow[x])

	# Spawns, exits, entities, channels
	for sp_v in (data.get("spawns", []) as Array):
		if sp_v is Dictionary:
			r.spawns.append((sp_v as Dictionary).duplicate(true))
	for ex_v in (data.get("exits", []) as Array):
		if ex_v is Dictionary:
			r.exits.append((ex_v as Dictionary).duplicate(true))
	for en_v in (data.get("entities", []) as Array):
		if en_v is Dictionary:
			r.entities.append((en_v as Dictionary).duplicate(true))
	for ch_v in (data.get("channels", []) as Array):
		if ch_v is Dictionary:
			r.channels.append((ch_v as Dictionary).duplicate(true))

	if data.get("flags", {}) is Dictionary:
		r.flags = (data["flags"] as Dictionary).duplicate(true)
	if data.get("meta", {}) is Dictionary:
		r.custom_meta = (data["meta"] as Dictionary).duplicate(true)

	var cb: Variant = data.get("camera_bounds", null)
	if cb is Dictionary:
		var cbd: Dictionary = cb as Dictionary
		r.camera_bounds = Rect2(
			float(cbd.get("x", 0.0)), float(cbd.get("y", 0.0)),
			float(cbd.get("w", r.grid_w * r.tile_size_px)), float(cbd.get("h", r.grid_h * r.tile_size_px))
		)
	else:
		r.camera_bounds = Rect2(Vector2.ZERO, r.get_pixel_size())
	return r


static func _ascii_char_to_tile(ch: String) -> int:
	match ch:
		".", " ", "0": return 0
		"#": return 1
		"B", "W": return 2
		"=", "-": return 3
		"~": return 4
		"^", "!": return 5
		_:
			if ch.is_valid_int():
				return int(ch)
			return 1


func to_dict() -> Dictionary:
	return {
		"room_id": room_id,
		"title": title,
		"biome": biome,
		"projection": projection,
		"grid_w": grid_w,
		"grid_h": grid_h,
		"tile_size_px": tile_size_px,
		"scene_path": scene_path,
		"layers": layers,
		"spawns": spawns,
		"exits": exits,
		"entities": entities,
		"channels": channels,
		"flags": flags,
		"camera_bounds": {
			"x": camera_bounds.position.x,
			"y": camera_bounds.position.y,
			"w": camera_bounds.size.x,
			"h": camera_bounds.size.y,
		},
		"meta": custom_meta,
	}


static func load_from_json(path: String) -> PFRoomData:
	if not FileAccess.file_exists(path):
		return null
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return from_dict(parsed as Dictionary, path)
	return null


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
