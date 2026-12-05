@tool
class_name PFTerrainRuleSet
extends RefCounted
## Autotile & Terrain Peering Ruleset (inspired by Better Terrain & LDtk Auto-Layers).
##
## Supports:
## - 4-bit cardinal mask (N=1, E=2, S=4, W=8 -> 16 compact tiles in a 4x4 atlas);
## - 8-bit 47-tile Blob mask (corner-gated N/NE/E/SE/S/SW/W/NW -> canonical 0..46 index);
## - Terrain peering rules (`terrain_id -> peers_with: Array[int]`) so different materials
##   (e.g. stone masonry + dirt + brick) connect seamlessly or stay cleanly separated!

enum MaskMode {
	CARDINAL_4BIT = 0, ## 16 tiles (4x4 atlas): bit0=N, bit1=E, bit2=S, bit3=W
	BLOB_47 = 1,       ## 47 canonical blob tiles (8x6 atlas) with gated diagonals
}

## Canonical 47 valid corner-gated 8-bit blob bitmasks (N=1, NE=2, E=4, SE=8, S=16, SW=32, W=64, NW=128).
const BLOB_47_MASKS: PackedInt32Array = [
	0, 1, 4, 5, 7, 16, 17, 20, 21, 23, 28, 29, 31, 64, 65, 68,
	69, 71, 80, 81, 84, 85, 87, 92, 93, 95, 112, 113, 116, 117, 119, 124,
	125, 127, 193, 197, 199, 209, 213, 215, 221, 223, 241, 245, 247, 253, 255,
]

var ruleset_id: String = "default_terrain"
var tile_size_px: int = 16
var mask_mode: MaskMode = MaskMode.CARDINAL_4BIT
var atlas_columns: int = 4
var tileset_texture_path: String = ""

## terrain_id (int) -> { "name": String, "color": Color, "peers_with": Array[int], "atlas_row_offset": int, "solid": bool }
var terrains: Dictionary = {}

## Optional explicit mask_value (int) -> Vector2i(atlas_x, atlas_y) overrides
var mask_to_atlas: Dictionary = {}

static var _blob_lookup: Dictionary = {}


static func _ensure_blob_lookup() -> void:
	if not _blob_lookup.is_empty():
		return
	for i in BLOB_47_MASKS.size():
		_blob_lookup[BLOB_47_MASKS[i]] = i


static func create_default(p_tile_size: int = 16) -> PFTerrainRuleSet:
	var rs := PFTerrainRuleSet.new()
	rs.tile_size_px = p_tile_size
	rs.mask_mode = MaskMode.CARDINAL_4BIT
	rs.atlas_columns = 4
	rs.register_terrain(1, "solid_stone", Color("#4e5c72"), [1, 2], 0, true)
	rs.register_terrain(2, "brick_wall", Color("#6b5a52"), [1, 2], 4, true)
	rs.register_terrain(3, "oneway_wood", Color("#8a6844"), [3], 8, false)
	rs.register_terrain(4, "water", Color("#2a688c"), [4], 12, false)
	rs.register_terrain(5, "hazard", Color("#c94248"), [5], 16, false)
	return rs


func register_terrain(
	terrain_id: int,
	tname: String,
	color: Color,
	peers_with: Array = [],
	atlas_row_offset: int = 0,
	is_solid: bool = true
) -> void:
	var p_arr: Array[int] = []
	for p in peers_with:
		p_arr.append(int(p))
	if not p_arr.has(terrain_id):
		p_arr.append(terrain_id)
	terrains[terrain_id] = {
		"id": terrain_id,
		"name": tname,
		"color": color,
		"peers_with": p_arr,
		"atlas_row_offset": atlas_row_offset,
		"solid": is_solid,
	}


func terrains_connect(terrain_a: int, terrain_b: int) -> bool:
	if terrain_a <= 0 or terrain_b <= 0:
		return false
	if terrain_a == terrain_b:
		return true
	if terrains.has(terrain_a):
		var rec: Dictionary = terrains[terrain_a] as Dictionary
		var peers: Array = rec.get("peers_with", []) as Array
		return peers.has(terrain_b)
	return false


func get_terrain_color(terrain_id: int) -> Color:
	if terrains.has(terrain_id):
		return (terrains[terrain_id] as Dictionary).get("color", Color("#556677")) as Color
	match terrain_id:
		1: return Color("#4e5c72")
		2: return Color("#6b5a52")
		3: return Color("#8a6844")
		4: return Color("#2a688c")
		5: return Color("#c94248")
		_: return Color("#6c7c8e")


## Computes 4-bit cardinal mask (N=1, E=2, S=4, W=8) on a 2D integer grid (`rows[y][x]`).
func compute_cardinal_mask(grid: Array, x: int, y: int, treat_oob_as_connected: bool = true) -> int:
	if grid.is_empty():
		return 0
	var h: int = grid.size()
	var w: int = (grid[0] as Array).size()
	var center: int = _cell_at(grid, x, y, w, h, -1)
	if center <= 0:
		return 0
	var m: int = 0
	if _matches_neighbor(center, _cell_at(grid, x, y - 1, w, h, -1), treat_oob_as_connected): m |= 1
	if _matches_neighbor(center, _cell_at(grid, x + 1, y, w, h, -1), treat_oob_as_connected): m |= 2
	if _matches_neighbor(center, _cell_at(grid, x, y + 1, w, h, -1), treat_oob_as_connected): m |= 4
	if _matches_neighbor(center, _cell_at(grid, x - 1, y, w, h, -1), treat_oob_as_connected): m |= 8
	return m


## Computes canonical corner-gated 8-bit Blob-47 mask (0..255) & index (0..46).
func compute_blob47_mask(grid: Array, x: int, y: int, treat_oob_as_connected: bool = true) -> Dictionary:
	_ensure_blob_lookup()
	if grid.is_empty():
		return {"mask": 0, "blob_index": 0}
	var h: int = grid.size()
	var w: int = (grid[0] as Array).size()
	var c: int = _cell_at(grid, x, y, w, h, -1)
	if c <= 0:
		return {"mask": 0, "blob_index": 0}
	var n: bool = _matches_neighbor(c, _cell_at(grid, x, y - 1, w, h, -1), treat_oob_as_connected)
	var e: bool = _matches_neighbor(c, _cell_at(grid, x + 1, y, w, h, -1), treat_oob_as_connected)
	var s: bool = _matches_neighbor(c, _cell_at(grid, x, y + 1, w, h, -1), treat_oob_as_connected)
	var w_n: bool = _matches_neighbor(c, _cell_at(grid, x - 1, y, w, h, -1), treat_oob_as_connected)
	var ne: bool = n and e and _matches_neighbor(c, _cell_at(grid, x + 1, y - 1, w, h, -1), treat_oob_as_connected)
	var se: bool = s and e and _matches_neighbor(c, _cell_at(grid, x + 1, y + 1, w, h, -1), treat_oob_as_connected)
	var sw: bool = s and w_n and _matches_neighbor(c, _cell_at(grid, x - 1, y + 1, w, h, -1), treat_oob_as_connected)
	var nw: bool = n and w_n and _matches_neighbor(c, _cell_at(grid, x - 1, y - 1, w, h, -1), treat_oob_as_connected)
	var mask: int = (1 if n else 0) | (2 if ne else 0) | (4 if e else 0) | (8 if se else 0) \
		| (16 if s else 0) | (32 if sw else 0) | (64 if w_n else 0) | (128 if nw else 0)
	var bidx: int = int(_blob_lookup.get(mask, 0))
	return {"mask": mask, "blob_index": bidx}


## Resolves the atlas coordinates `(col, row)` for a cell in a grid.
func resolve_atlas_coords(grid: Array, x: int, y: int, treat_oob_as_connected: bool = true) -> Vector2i:
	var h: int = grid.size()
	if h == 0:
		return Vector2i.ZERO
	var w: int = (grid[0] as Array).size()
	var tid: int = _cell_at(grid, x, y, w, h, 0)
	if tid <= 0:
		return Vector2i(-1, -1)
	var row_off: int = 0
	if terrains.has(tid):
		row_off = int((terrains[tid] as Dictionary).get("atlas_row_offset", 0))

	if mask_mode == MaskMode.BLOB_47:
		var info: Dictionary = compute_blob47_mask(grid, x, y, treat_oob_as_connected)
		var bidx: int = int(info["blob_index"])
		if mask_to_atlas.has(int(info["mask"])):
			var custom: Vector2i = mask_to_atlas[int(info["mask"])] as Vector2i
			return Vector2i(custom.x, custom.y + row_off)
		var cols: int = maxi(1, atlas_columns if atlas_columns >= 6 else 8)
		return Vector2i(bidx % cols, row_off + (bidx / cols))
	else:
		var m4: int = compute_cardinal_mask(grid, x, y, treat_oob_as_connected)
		if mask_to_atlas.has(m4):
			var custom4: Vector2i = mask_to_atlas[m4] as Vector2i
			return Vector2i(custom4.x, custom4.y + row_off)
		var cols4: int = maxi(1, atlas_columns)
		return Vector2i(m4 % cols4, row_off + (m4 / cols4))


func _matches_neighbor(center_id: int, neigh_id: int, oob_connects: bool) -> bool:
	if neigh_id == -1:
		return oob_connects
	return terrains_connect(center_id, neigh_id)


func _cell_at(grid: Array, x: int, y: int, w: int, h: int, oob_val: int) -> int:
	if x < 0 or y < 0 or x >= w or y >= h:
		return oob_val
	var row: Array = grid[y] as Array
	if x >= row.size():
		return 0
	return int(row[x])


func to_dict() -> Dictionary:
	var t_out: Dictionary = {}
	for k in terrains.keys():
		var rec: Dictionary = terrains[k] as Dictionary
		var col: Color = rec.get("color", Color.WHITE) as Color
		t_out[str(k)] = {
			"name": String(rec.get("name", "")),
			"color": "#" + col.to_html(false),
			"peers_with": rec.get("peers_with", []),
			"atlas_row_offset": int(rec.get("atlas_row_offset", 0)),
			"solid": bool(rec.get("solid", true)),
		}
	return {
		"ruleset_id": ruleset_id,
		"tile_size_px": tile_size_px,
		"mask_mode": "blob_47" if mask_mode == MaskMode.BLOB_47 else "cardinal_4bit",
		"atlas_columns": atlas_columns,
		"tileset_texture_path": tileset_texture_path,
		"terrains": t_out,
	}


static func from_dict(data: Dictionary) -> PFTerrainRuleSet:
	var rs := PFTerrainRuleSet.new()
	rs.ruleset_id = String(data.get("ruleset_id", "default_terrain"))
	rs.tile_size_px = clampi(int(data.get("tile_size_px", 16)), 4, 64)
	var mm: String = String(data.get("mask_mode", "cardinal_4bit"))
	rs.mask_mode = MaskMode.BLOB_47 if mm == "blob_47" else MaskMode.CARDINAL_4BIT
	rs.atlas_columns = maxi(1, int(data.get("atlas_columns", 8 if rs.mask_mode == MaskMode.BLOB_47 else 4)))
	rs.tileset_texture_path = String(data.get("tileset_texture_path", ""))
	var tmap: Dictionary = data.get("terrains", {}) as Dictionary
	for k in tmap.keys():
		var rec: Dictionary = tmap[k] as Dictionary
		rs.register_terrain(
			int(k),
			String(rec.get("name", "terrain_" + str(k))),
			Color(String(rec.get("color", "#556677"))),
			rec.get("peers_with", []) as Array,
			int(rec.get("atlas_row_offset", 0)),
			bool(rec.get("solid", true))
		)
	var m_ov: Dictionary = data.get("mask_to_atlas", {}) as Dictionary
	for mk in m_ov.keys():
		var pair: Array = m_ov[mk] as Array
		if pair.size() >= 2:
			rs.mask_to_atlas[int(mk)] = Vector2i(int(pair[0]), int(pair[1]))
	if rs.terrains.is_empty():
		return create_default(rs.tile_size_px)
	return rs


static func load_from_json(path: String) -> PFTerrainRuleSet:
	if not FileAccess.file_exists(path):
		return create_default()
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return from_dict(parsed as Dictionary)
	return create_default()
