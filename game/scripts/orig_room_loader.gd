class_name OrigRoomLoader
extends RefCounted
## Сборщик оригинальных комнат «Ниже звона» (c1_pier, c1_bridge, c1_workshop)
## напрямую из оригинальных JSON-карт, 4×4 автотайлсетов и ручных спрайтов,
## с нативной интеграцией модулей Pixel Forge (TileMapLayer, PFParallaxRig2D, PFLight2D, PFMaterialSprite2D).

const CELL := 16
const SRC_MAIN := 0
const SRC_ALT := 1
const SRC_ONEWAY := 2
const SRC_DECO_MAIN := 3
const SRC_DECO_ALT := 4
const SRC_TOP_MAIN := 5
const SRC_TOP_ALT := 6
const SRC_FILL_MAIN := 7
const SRC_FILL_ALT := 8

const GLOW_SETS := [
	"lamp_gas", "tower_light", "lighthouse_beam", "lantern_reflection",
	"puddle", "candle", "steam_vent", "memory_shard",
]

const METAL_PROPS := ["bollard", "anchor", "workbench_vise", "bell_small_rack", "bell_stand", "shelf_forks"]
const WOOD_PROPS := ["crate", "crate_big", "fish_crates", "barrel", "barrel_stack", "table_tools", "stool", "pier_post", "oars", "boat", "tool_board"]

static var _tileset_cache: Dictionary = {}


static func load_room_json(room_id: String) -> Dictionary:
	var path := "%s/rooms/%s.json" % [OrigSheetLoader.ORIG_ROOT, room_id]
	if not FileAccess.file_exists(path):
		push_error("OrigRoomLoader: missing room json %s" % path)
		return {}
	var txt: String = FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(txt) != OK or not (j.data is Dictionary):
		push_error("OrigRoomLoader: invalid json %s" % path)
		return {}
	return j.data as Dictionary


static func build_tileset(main_name: String, alt_name: String, oneway_name: String) -> Dictionary:
	var key := "%s|%s|%s" % [main_name, alt_name, oneway_name]
	if _tileset_cache.has(key):
		return _tileset_cache[key] as Dictionary
	var ts := TileSet.new()
	ts.tile_size = Vector2i(CELL, CELL)
	_add_grid_source(ts, SRC_MAIN, _tile_tex(main_name, ""), 4, 4)
	_add_grid_source(ts, SRC_ALT, _tile_tex(alt_name if alt_name != "" else main_name, ""), 4, 4)
	_add_grid_source(ts, SRC_ONEWAY, _tile_tex(oneway_name, "_oneway"), 3, 1)
	var res := {
		"tileset": ts,
		"deco_main": _add_strip(ts, SRC_DECO_MAIN, main_name, "_deco"),
		"deco_alt": _add_strip(ts, SRC_DECO_ALT, alt_name, "_deco"),
		"top_main": _add_strip(ts, SRC_TOP_MAIN, main_name, "_top"),
		"top_alt": _add_strip(ts, SRC_TOP_ALT, alt_name, "_top"),
		"fill_main": _add_strip(ts, SRC_FILL_MAIN, main_name, "_fill"),
		"fill_alt": _add_strip(ts, SRC_FILL_ALT, alt_name, "_fill"),
	}
	_tileset_cache[key] = res
	return res


static func _tile_tex(name: String, suffix: String) -> Texture2D:
	return OrigSheetLoader.load_tex("%s/art/tiles/%s%s.png" % [OrigSheetLoader.ORIG_ROOT, name, suffix])


static func _add_strip(ts: TileSet, src_id: int, name: String, suffix: String) -> int:
	if name == "":
		return 0
	var tex: Texture2D = _tile_tex(name, suffix)
	if tex == null:
		return 0
	var n: int = int(tex.get_width() / CELL)
	if n <= 0:
		return 0
	_add_grid_source(ts, src_id, tex, n, 1)
	return n


static func _add_grid_source(ts: TileSet, src_id: int, tex: Texture2D, cols: int, rows: int) -> void:
	if tex == null:
		return
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(CELL, CELL)
	ts.add_source(src, src_id)
	var mc: int = mini(cols, int(tex.get_width() / CELL))
	var mr: int = mini(rows, int(tex.get_height() / CELL))
	for y in mr:
		for x in mc:
			src.create_tile(Vector2i(x, y))


static func cell_pos(cell: Array) -> Vector2:
	return Vector2(float(cell[0]) * CELL + 8.0, float(cell[1]) * CELL + 16.0)


static func _char_at(rows: PackedStringArray, sz: Vector2i, cx: int, cy: int) -> String:
	if cx < 0 or cy < 0 or cx >= sz.x or cy >= sz.y:
		return "#"
	return rows[cy].substr(cx, 1)


static func _is_solid(rows: PackedStringArray, sz: Vector2i, cx: int, cy: int) -> bool:
	var c: String = _char_at(rows, sz, cx, cy)
	return c == "#" or c == "%"


static func _deep(rows: PackedStringArray, sz: Vector2i, cx: int, cy: int) -> bool:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if not _is_solid(rows, sz, cx + dx, cy + dy):
				return false
	return true


static func _hash_cell(cx: int, cy: int) -> int:
	return absi((cx * 73856093) ^ (cy * 19349663))


## Собирает основу оригинальной комнаты (фон в PFParallaxRig2D, реальный TileMapLayer,
## точные пропсы, анимированные фонари, PFLight2D и метаданные интерактивных объектов).
static func build_room_base(parent: Node2D, room_id: String, options: Dictionary = {}) -> Dictionary:
	var data: Dictionary = load_room_json(room_id)
	if data.is_empty():
		return {}

	var sz_arr: Array = data.get("size", [30, 17]) as Array
	var size_cells := Vector2i(int(sz_arr[0]), int(sz_arr[1]))
	var size_px := Vector2(float(size_cells.x * CELL), float(size_cells.y * CELL))

	var map_rows := PackedStringArray()
	var raw_map: Array = data.get("map", []) as Array
	for y in size_cells.y:
		var rstr: String = String(raw_map[y]) if y < raw_map.size() else ""
		if rstr.length() < size_cells.x:
			rstr += ".".repeat(size_cells.x - rstr.length())
		elif rstr.length() > size_cells.x:
			rstr = rstr.substr(0, size_cells.x)
		map_rows.append(rstr)

	var ambient_col: Color = Color.from_string(String(data.get("ambient_color", "#9aa8c2")), Color("#9aa8c2"))
	var light_env := PFLightEnvironment.new()
	light_env.name = "RoomLightEnv"
	light_env.mood = "custom"
	light_env.ambient_color = ambient_col
	light_env.global_energy_mult = float(options.get("energy_mult", 1.0))
	light_env.bounce_light_mult = 0.85
	parent.add_child(light_env)

	# 1. Параллакс-фон через PFParallaxRig2D (точное совпадение слоёв BG + Clouds + Mid!)
	var rig := PFParallaxRig2D.new()
	rig.name = "RoomParallaxRig"
	rig.preset_name = "custom"
	rig.anchor_camera_pos = Vector2(240.0, 135.0)
	rig.aerial_haze_strength = 0.0
	rig.z_index = -20
	parent.add_child(rig)

	var bg_scroll: Array = data.get("background_scroll", [1.0, 1.0]) as Array
	var bg_depth: float = float(bg_scroll[0]) if bg_scroll.size() >= 1 else 1.0
	var bg_layer := PFParallaxLayer2D.new()
	bg_layer.name = "BgLayer"
	bg_layer.depth_factor = bg_depth
	bg_layer.vertical_factor = 1.0
	bg_layer.aerial_override = 0.0
	bg_layer.z_index = 0
	var bg_tex: Texture2D = OrigSheetLoader.load_tex("%s/art/backgrounds/%s.png" % [OrigSheetLoader.ORIG_ROOT, room_id])
	if bg_tex != null:
		var bg_sp := Sprite2D.new()
		bg_sp.name = "BgImage"
		bg_sp.centered = false
		bg_sp.texture = bg_tex
		PFGrid.apply_nearest(bg_sp)
		bg_layer.add_child(bg_sp)
	rig.add_child(bg_layer)

	# Лёгкие дрейфующие облака в открытых локациях (используют оригинальный clouds_c1.png!)
	if bool(options.get("add_clouds", false)):
		var cloud_tex: Texture2D = OrigSheetLoader.load_tex("%s/art/backgrounds/clouds_c1.png" % OrigSheetLoader.ORIG_ROOT)
		if cloud_tex != null:
			var cl_layer := PFParallaxLayer2D.new()
			cl_layer.name = "DriftingClouds"
			cl_layer.depth_factor = 0.28
			cl_layer.vertical_factor = 1.0
			cl_layer.auto_scroll_px_s = Vector2(2.6, 0.0)
			cl_layer.wrap_width_px = 480.0
			cl_layer.aerial_override = 0.0
			cl_layer.base_tint = Color(0.84, 0.90, 0.98, 0.24)
			cl_layer.z_index = 1
			for tile_i in 3:
				var csp := Sprite2D.new()
				csp.centered = false
				csp.texture = cloud_tex
				csp.position = Vector2(float(tile_i - 1) * 480.0, 0.0)
				PFGrid.apply_nearest(csp)
				cl_layer.add_child(csp)
			rig.add_child(cl_layer)

	var mid_layers: Dictionary = {"bg": bg_layer}
	var mids: Variant = data.get("mid", [])
	if mids is Array:
		var mz: int = 2
		for m_v in (mids as Array):
			if not (m_v is Dictionary):
				continue
			var m: Dictionary = m_v as Dictionary
			var mtex: Texture2D = OrigSheetLoader.load_tex(String(m.get("texture", "")))
			if mtex == null:
				continue
			var msc: Array = m.get("scroll", [1.0, 1.0]) as Array
			var ml := PFParallaxLayer2D.new()
			ml.name = String(m.get("name", "Mid%d" % mz))
			ml.depth_factor = float(msc[0]) if msc.size() >= 1 else 1.0
			ml.vertical_factor = float(msc[1]) if msc.size() >= 2 else 1.0
			ml.aerial_override = 0.0
			ml.z_index = mz
			var msp := Sprite2D.new()
			msp.centered = false
			msp.texture = mtex
			PFGrid.apply_nearest(msp)
			ml.add_child(msp)
			rig.add_child(ml)
			mid_layers[ml.name] = ml
			mz += 1
	rig.sync_layers()

	# 2. Слои декора и реальный TileMapLayer Godot 4 (4×4 автотайлинг + top/fill/deco/oneway!)
	var back_layer := Node2D.new()
	back_layer.name = "DecorBack"
	back_layer.z_index = 2
	parent.add_child(back_layer)

	var ts_main: String = String(data.get("tileset", "c1_stone"))
	var ts_alt: String = String(data.get("tileset_alt", "c1_wood"))
	var ts_oneway: String = String(data.get("oneway_tileset", ts_alt if ts_alt != "" else ts_main))
	var built_ts: Dictionary = build_tileset(ts_main, ts_alt, ts_oneway)

	var tile_layer := TileMapLayer.new()
	tile_layer.name = "RoomTiles"
	tile_layer.tile_set = built_ts["tileset"] as TileSet
	tile_layer.collision_enabled = false
	tile_layer.z_index = 0
	PFGrid.apply_nearest(tile_layer)
	parent.add_child(tile_layer)

	var deco_main: int = int(built_ts["deco_main"])
	var deco_alt: int = int(built_ts["deco_alt"])
	var top_main: int = int(built_ts["top_main"])
	var top_alt: int = int(built_ts["top_alt"])
	var fill_main: int = int(built_ts["fill_main"])
	var fill_alt: int = int(built_ts["fill_alt"])

	var water_rects: Array[Rect2] = []
	for cy in size_cells.y:
		var wx_start: int = -1
		for cx in size_cells.x:
			var c: String = _char_at(map_rows, size_cells, cx, cy)
			if c == "#" or c == "%":
				var mask: int = 0
				if _is_solid(map_rows, size_cells, cx, cy - 1): mask |= 1
				if _is_solid(map_rows, size_cells, cx + 1, cy): mask |= 2
				if _is_solid(map_rows, size_cells, cx, cy + 1): mask |= 4
				if _is_solid(map_rows, size_cells, cx - 1, cy): mask |= 8
				var is_main: bool = (c == "#")
				var src: int = SRC_MAIN if is_main else SRC_ALT
				var coords := Vector2i(mask % 4, int(mask / 4))
				var hh: int = _hash_cell(cx, cy)
				var topn: int = top_main if is_main else top_alt
				var filln: int = fill_main if is_main else fill_alt
				var dcount: int = deco_main if is_main else deco_alt
				if mask == 14 and topn > 0 and hh % 2 == 0:
					src = SRC_TOP_MAIN if is_main else SRC_TOP_ALT
					coords = Vector2i(int(hh / 2) % topn, 0)
				elif mask == 15 and filln > 0 and _deep(map_rows, size_cells, cx, cy):
					src = SRC_FILL_MAIN if is_main else SRC_FILL_ALT
					coords = Vector2i(int(hh / 3) % filln, 0)
				elif mask == 15 and dcount > 0 and hh % 5 == 0:
					src = SRC_DECO_MAIN if is_main else SRC_DECO_ALT
					coords = Vector2i(int(hh / 5) % dcount, 0)
				tile_layer.set_cell(Vector2i(cx, cy), src, coords)
			elif c == "=":
				var has_l: bool = _char_at(map_rows, size_cells, cx - 1, cy) == "="
				var has_r: bool = _char_at(map_rows, size_cells, cx + 1, cy) == "="
				var idx: int = 1
				if has_r and not has_l:
					idx = 0
				elif has_l and not has_r:
					idx = 2
				tile_layer.set_cell(Vector2i(cx, cy), SRC_ONEWAY, Vector2i(idx, 0))

			# Собираем непрерывные полосы верхней кромки воды '~'
			if c == "~" and _char_at(map_rows, size_cells, cx, cy - 1) != "~":
				if wx_start < 0:
					wx_start = cx
			elif wx_start >= 0:
				water_rects.append(Rect2(float(wx_start * CELL), float(cy * CELL + 4), float((cx - wx_start) * CELL), float((size_cells.y - cy) * CELL - 4)))
				wx_start = -1
		if wx_start >= 0:
			water_rects.append(Rect2(float(wx_start * CELL), float(cy * CELL + 4), float((size_cells.x - wx_start) * CELL), float((size_cells.y - cy) * CELL - 4)))

	var entities_layer := Node2D.new()
	entities_layer.name = "Entities"
	entities_layer.z_index = 5
	parent.add_child(entities_layer)

	var lights_layer := Node2D.new()
	lights_layer.name = "RoomLights"
	lights_layer.z_index = 4
	parent.add_child(lights_layer)

	var front_layer := Node2D.new()
	front_layer.name = "DecorFront"
	front_layer.z_index = 14
	parent.add_child(front_layer)

	var spawns: Dictionary = {}
	var lights: Array[PFLight2D] = []
	var material_sprites: Array[PFMaterialSprite2D] = []
	var breakables: Array[Dictionary] = []
	var hanging_lamps: Array[Dictionary] = []
	var gates: Array[Dictionary] = []
	var bronze_plates: Array[Dictionary] = []
	var bronze_platforms: Array[Dictionary] = []
	var resonant_switches: Array[Dictionary] = []
	var puddle_positions: Array[Vector2] = []
	var skip_types: Array = options.get("skip_types", []) as Array

	var entities: Array = data.get("entities", []) as Array
	for ei in entities.size():
		var e: Dictionary = entities[ei] as Dictionary
		var etype: String = String(e.get("type", ""))
		if skip_types.has(etype):
			continue
		var props: Dictionary = (e.get("props", {}) as Dictionary).duplicate(true)
		var pos := Vector2.ZERO
		if e.has("rect"):
			var rr: Array = e["rect"] as Array
			pos = Vector2(float(rr[0]) * CELL, float(rr[1]) * CELL)
		elif e.has("cell"):
			pos = cell_pos(e["cell"] as Array)
		if e.has("px"):
			var pxa: Array = e["px"] as Array
			pos = Vector2(float(pxa[0]), float(pxa[1]))

		var off_arr: Variant = props.get("offset", null)
		var off := Vector2(float((off_arr as Array)[0]), float((off_arr as Array)[1])) if (off_arr is Array and (off_arr as Array).size() >= 2) else Vector2.ZERO

		if etype == "spawn":
			spawns[String(e.get("id", "spawn%d" % ei))] = {"pos": pos, "facing": int(props.get("facing", 1))}
		elif etype == "decor":
			_spawn_decor(props, pos + off, ambient_col, mid_layers, back_layer, entities_layer, front_layer, material_sprites, puddle_positions)
		elif etype == "light":
			var lt: PFLight2D = _spawn_light(props, pos + off, mid_layers, lights_layer)
			if lt != null:
				lights.append(lt)
		elif etype == "breakable":
			breakables.append({"kind": String(props.get("kind", "crate")), "pos": pos + off})
		elif etype == "hanging_lamp":
			var hl: Dictionary = _spawn_hanging_lamp(props, pos, ambient_col, back_layer, lights_layer)
			if not hl.is_empty():
				hanging_lamps.append(hl)
				if hl.has("light") and hl["light"] != null:
					lights.append(hl["light"] as PFLight2D)
		elif etype == "gate":
			var gd: Dictionary = _spawn_gate(props, pos, entities_layer)
			if not gd.is_empty():
				gates.append(gd)
		elif etype == "bronze_plate":
			var bp: Dictionary = _spawn_bronze_plate(props, pos, entities_layer)
			if not bp.is_empty():
				bronze_plates.append(bp)
		elif etype == "bronze_platform":
			var bpl: Dictionary = _spawn_bronze_platform(props, pos, entities_layer)
			if not bpl.is_empty():
				bronze_platforms.append(bpl)
		elif etype == "resonant_switch":
			var rs: Dictionary = _spawn_resonant_switch(props, pos, entities_layer)
			if not rs.is_empty():
				resonant_switches.append(rs)

	return {
		"data": data,
		"size_cells": size_cells,
		"size_px": size_px,
		"map_rows": map_rows,
		"ambient_color": ambient_col,
		"light_env": light_env,
		"parallax_rig": rig,
		"bg_layer": bg_layer,
		"tile_layer": tile_layer,
		"back_layer": back_layer,
		"entities_layer": entities_layer,
		"front_layer": front_layer,
		"lights": lights,
		"material_sprites": material_sprites,
		"breakables": breakables,
		"hanging_lamps": hanging_lamps,
		"gates": gates,
		"bronze_plates": bronze_plates,
		"bronze_platforms": bronze_platforms,
		"resonant_switches": resonant_switches,
		"puddle_positions": puddle_positions,
		"water_rects": water_rects,
		"spawns": spawns,
	}


static func _spawn_decor(
	props: Dictionary,
	pos: Vector2,
	ambient_col: Color,
	mid_layers: Dictionary,
	back_layer: Node2D,
	entities_layer: Node2D,
	front_layer: Node2D,
	material_sprites: Array[PFMaterialSprite2D],
	puddle_positions: Array[Vector2]
) -> void:
	var spr_str: String = String(props.get("sprite", ""))
	if spr_str == "":
		return
	var holder := Node2D.new()
	holder.position = PFGrid.snap_vec2(pos)

	var parent_name: String = String(props.get("parent", ""))
	var layer_name: String = String(props.get("layer", "back"))
	var target_parent: Node2D = back_layer
	if parent_name != "" and mid_layers.has(parent_name):
		target_parent = mid_layers[parent_name] as Node2D
		holder.z_as_relative = true
		holder.z_index = int(props.get("z", 1))
	else:
		if layer_name == "front":
			target_parent = front_layer
		elif layer_name == "mid":
			target_parent = entities_layer
		if props.has("z"):
			var raw_z: int = int(props["z"])
			# Оригинальные z=-15..-21 (лодки/фонарщик позади настила, но впереди BG=-20)
			holder.z_as_relative = false
			holder.z_index = -2 if raw_z <= -15 else clampi(raw_z, -10, 15)

	var visual: CanvasItem = null
	var is_glow := bool(props.get("glow", false))

	if spr_str.begins_with("anim:"):
		var parts: PackedStringArray = spr_str.split(":")
		if parts.size() >= 3:
			var set_name: String = parts[1]
			var anim_name: String = parts[2]
			if set_name == "puddle":
				puddle_positions.append(pos)
			var mp: String = OrigSheetLoader.resolve_anim_manifest(set_name)
			if mp != "":
				var asp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, StringName(anim_name), bool(props.get("flip", false)))
				if asp != null:
					if props.has("speed"):
						asp.speed_scale = float(props["speed"])
					var fc: int = asp.sprite_frames.get_frame_count(asp.animation) if asp.sprite_frames != null else 0
					if fc > 1 and props.has("phase"):
						asp.frame = int(float(props["phase"]) * float(fc)) % fc
					if fc > 1 and props.has("frame"):
						asp.frame = int(props["frame"]) % fc
					visual = asp
					if GLOW_SETS.has(set_name) and not props.has("glow"):
						is_glow = true
	else:
		var tex: Texture2D = OrigSheetLoader.load_tex(spr_str)
		if tex != null:
			var base_name: String = spr_str.get_file().get_basename()
			var flip_h: bool = bool(props.get("flip", false))
			# Ключевые реквизиты на сцене улучшаем через PFMaterialSprite2D (реальная реакция на свет и сырость!)
			if layer_name != "front" and parent_name == "" and (METAL_PROPS.has(base_name) or WOOD_PROPS.has(base_name)):
				var msp := PFMaterialSprite2D.new()
				msp.centered = false
				msp.albedo_texture = tex
				msp.flip_h = flip_h
				msp.offset = Vector2.ZERO if bool(props.get("top_left", false)) else Vector2(-float(tex.get_width()) * 0.5, -float(tex.get_height()))
				if METAL_PROPS.has(base_name):
					msp.material_preset = "forged_metal"
					msp.metallic = 0.68
					msp.roughness = 0.42
					msp.spec_intensity = 0.65
				else:
					msp.material_preset = "aged_wood"
					msp.metallic = 0.08
					msp.roughness = 0.72
					msp.spec_intensity = 0.45
				visual = msp
				material_sprites.append(msp)
			else:
				var sp := Sprite2D.new()
				sp.texture = tex
				sp.centered = false
				sp.offset = Vector2.ZERO if bool(props.get("top_left", false)) else Vector2(-float(tex.get_width()) * 0.5, -float(tex.get_height()))
				sp.flip_h = flip_h
				PFGrid.apply_nearest(sp)
				visual = sp

	if visual == null:
		return

	var col: Color = Color.from_string(String(props.get("tint", "#ffffff")), Color.WHITE)
	col.a *= float(props.get("alpha", 1.0))
	if is_glow:
		var k: float = float(props.get("glow_k", 0.72))
		col.r *= lerpf(1.0, 1.0 / maxf(ambient_col.r, 0.12), k)
		col.g *= lerpf(1.0, 1.0 / maxf(ambient_col.g, 0.12), k)
		col.b *= lerpf(1.0, 1.0 / maxf(ambient_col.b, 0.12), k)
	visual.modulate = col
	holder.add_child(visual)
	target_parent.add_child(holder)


static func _spawn_light(props: Dictionary, pos: Vector2, mid_layers: Dictionary, lights_layer: Node2D) -> PFLight2D:
	var lt := PFLight2D.new()
	lt.preset_name = "custom"
	lt.light_color = Color.from_string(String(props.get("color", "#F0C27A")), Color("#F0C27A"))
	# Бережная калибровка энергии Pixel Forge под оригинальный ambient (исключаем пересвет!)
	lt.energy = clampf(float(props.get("energy", 0.35)) * 1.12, 0.16, 0.72)
	lt.radius_px = clampi(int(roundf(float(props.get("radius", 90.0)))), 28, 160)
	lt.falloff_steps = 8
	lt.dither_falloff = true
	lt.cast_shadows = false
	var fl: float = float(props.get("flicker", 0.0))
	lt.flicker_mode = "candle" if fl > 0.01 else "none"
	lt.flicker_amount = clampf(fl * 0.45, 0.0, 0.16)
	lt.flicker_speed = 6.5
	lt.bounce_enabled = false
	lt.position = PFGrid.snap_vec2(pos)

	var pname: String = String(props.get("parent", ""))
	if pname != "" and mid_layers.has(pname):
		(mid_layers[pname] as Node2D).add_child(lt)
	else:
		lights_layer.add_child(lt)
	return lt


static func _spawn_hanging_lamp(props: Dictionary, pos: Vector2, ambient_col: Color, back_layer: Node2D, lights_layer: Node2D) -> Dictionary:
	var lamp_pos := PFGrid.snap_vec2(Vector2(pos.x, pos.y + float(props.get("drop", 0.0)) - 16.0))
	var set_name: String = String(props.get("set", "hanging_lamp"))
	var mp: String = OrigSheetLoader.resolve_anim_manifest(set_name)
	var sp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, &"idle", false) if mp != "" else null
	if sp != null:
		sp.position = lamp_pos
		var k: float = 0.35
		sp.modulate = Color(
			lerpf(1.0, 1.0 / maxf(ambient_col.r, 0.12), k),
			lerpf(1.0, 1.0 / maxf(ambient_col.g, 0.12), k),
			lerpf(1.0, 1.0 / maxf(ambient_col.b, 0.12), k)
		)
		back_layer.add_child(sp)

	var lt := PFLight2D.new()
	lt.preset_name = "cathedral_candle"
	lt.light_color = Color.from_string(String(props.get("color", "#F0C27A")), Color("#F0C27A"))
	lt.energy = clampf(float(props.get("energy", 0.72)) * 0.62, 0.25, 0.62)
	lt.radius_px = clampi(int(roundf(float(props.get("radius", 90.0)))), 48, 128)
	lt.falloff_steps = 8
	lt.dither_falloff = true
	lt.cast_shadows = false
	lt.flicker_mode = "candle"
	lt.flicker_amount = 0.08
	lt.position = lamp_pos + Vector2(0.0, 32.0)
	lights_layer.add_child(lt)
	return {"sprite": sp, "light": lt, "pos": lamp_pos}


static func _spawn_gate(props: Dictionary, pos: Vector2, entities_layer: Node2D) -> Dictionary:
	var mp: String = OrigSheetLoader.resolve_anim_manifest("gate")
	var sp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, &"closed", false) if mp != "" else null
	if sp != null:
		sp.position = PFGrid.snap_vec2(pos)
		entities_layer.add_child(sp)
	return {
		"pos": pos,
		"sprite": sp,
		"height": int(props.get("height", 3)),
		"open": false,
		"open_flag": String(props.get("open_flag", "")),
		"requires": props.get("requires", []),
	}


static func _spawn_bronze_plate(props: Dictionary, pos: Vector2, entities_layer: Node2D) -> Dictionary:
	var mp: String = OrigSheetLoader.resolve_anim_manifest("bronze_plate")
	var sp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, &"off", false) if mp != "" else null
	if sp != null:
		sp.position = PFGrid.snap_vec2(pos)
		entities_layer.add_child(sp)
	return {"pos": pos, "sprite": sp, "channel": String(props.get("channel", "")), "pressed": false}


static func _spawn_bronze_platform(props: Dictionary, pos: Vector2, entities_layer: Node2D) -> Dictionary:
	var mp: String = OrigSheetLoader.resolve_anim_manifest("bronze_platform")
	var sp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, &"on", false) if mp != "" else null
	if sp != null:
		sp.position = PFGrid.snap_vec2(pos)
		entities_layer.add_child(sp)
	return {
		"pos": pos,
		"sprite": sp,
		"width": int(props.get("width", 3)),
		"channel": String(props.get("channel", "")),
	}


static func _spawn_resonant_switch(props: Dictionary, pos: Vector2, entities_layer: Node2D) -> Dictionary:
	var mp: String = OrigSheetLoader.resolve_anim_manifest("resonant_switch")
	var sp: AnimatedSprite2D = OrigSheetLoader.make_anim_sprite(mp, &"off", false) if mp != "" else null
	if sp != null:
		sp.position = PFGrid.snap_vec2(pos)
		entities_layer.add_child(sp)
	return {"pos": pos, "sprite": sp, "channel": String(props.get("channel", "")), "activated": false}
