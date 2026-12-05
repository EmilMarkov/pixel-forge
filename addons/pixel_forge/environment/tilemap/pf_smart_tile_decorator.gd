@tool
class_name PFSmartTileDecorator
extends Node2D
## Модуль Д8: Smart TileMap — Автоматическая детализация тайлов и поверхностей:
## - Работает с нативным TileMapLayer Godot 4 (анализирует заполненные ячейки и соседние кромки)
##   ИЛИ с процедурным рельефом (set_terrain_sampler(cb, min_x, max_x, tile_px));
## - Детерминированно добавляет трещины кладки, свисающий мох по кромке пола, гальку/заклёпки и потёки
##   строго по твёрдым граням без парящих элементов!

@export_enum("custom", "harbor_masonry", "cathedral_ruins", "mossy_cavern", "wooden_docks") var preset_name: String = "harbor_masonry":
	set(v):
		preset_name = v
		if v != "custom":
			PFSmartTilePreset.builtin(v).apply_to(self)

@export var tilemap_layer_path: NodePath = NodePath("")
@export_enum("Side-View", "Top-Down") var projection_mode: int = 0:
	set(v):
		projection_mode = v
		rebuild_details()
@export_range(8, 32, 2) var tile_size_px: int = 16:
	set(v):
		tile_size_px = clampi(v, 8, 32)
		rebuild_details()

@export var detail_seed: int = 108:
	set(v):
		detail_seed = v
		rebuild_details()

@export_group("Detail Densities")
@export_range(0.0, 1.0, 0.05) var crack_density: float = 0.40
@export_range(0.0, 1.0, 0.05) var moss_density: float = 0.45
@export_range(0.0, 1.0, 0.05) var pebble_density: float = 0.30
@export_range(0.0, 1.0, 0.05) var drip_density: float = 0.22

@export_group("Palette")
@export var crack_color: Color = Color("#0b1018")
@export var moss_dark: Color = Color("#1b3438")
@export var moss_light: Color = Color("#477875")
@export var pebble_color: Color = Color("#546478")
@export var accent_rivet_color: Color = Color("#8f7c58")

var _terrain_sampler: Callable = Callable()
var _sample_min_x: float = 0.0
var _sample_max_x: float = 0.0
var _details: Array[Dictionary] = []  # { "kind": String, "pos": Vector2, "w": float, "h": float, "variant": int }


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFSmartTilePreset.builtin(preset_name).apply_to(self)
	else:
		rebuild_details()


## Подключение процедурного рельефа для сцен без TileMapLayer (side-view).
func set_terrain_sampler(cb: Callable, min_x: float, max_x: float) -> void:
	_terrain_sampler = cb
	_sample_min_x = min_x
	_sample_max_x = max_x
	rebuild_details()


func get_detail_count() -> int:
	return _details.size()


func rebuild_details() -> void:
	_details.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = detail_seed

	# Режим 1: чтение реального TileMapLayer (анализируем открытые верхние/нижние кромки)
	var tml: TileMapLayer = null
	if tilemap_layer_path != NodePath("") and has_node(tilemap_layer_path):
		tml = get_node(tilemap_layer_path) as TileMapLayer
	if tml != null:
		var used: Array[Vector2i] = tml.get_used_cells()
		var cell_set: Dictionary = {}
		for c in used:
			cell_set[c] = true
		var ts: float = float(tile_size_px)
		for cell in used:
			var has_top: bool = cell_set.has(cell + Vector2i(0, -1))
			var has_bot: bool = cell_set.has(cell + Vector2i(0, 1))
			var local_center: Vector2 = to_local(tml.to_global(tml.map_to_local(cell)))
			var top_left: Vector2 = PFGrid.snap_vec2(local_center - Vector2(ts * 0.5, ts * 0.5))
			if projection_mode == 1:
				# Top-Down: декорируем внутреннюю поверхность пола (трещины/галька) и все 4 открытых края!
				var has_left: bool = cell_set.has(cell + Vector2i(-1, 0))
				var has_right: bool = cell_set.has(cell + Vector2i(1, 0))
				if rng.randf() < crack_density * 0.5:
					_details.append({
						"kind": "crack",
						"pos": top_left + Vector2(float(rng.randi_range(2, maxi(3, int(ts) - 5))), float(rng.randi_range(2, maxi(3, int(ts) - 5)))),
						"w": float(rng.randi_range(3, 6)),
						"h": float(rng.randi_range(2, 4)),
						"variant": rng.randi() % 2,
					})
				if rng.randf() < pebble_density * 0.55:
					_details.append({
						"kind": "pebble",
						"pos": top_left + Vector2(float(rng.randi_range(2, maxi(3, int(ts) - 3))), float(rng.randi_range(2, maxi(3, int(ts) - 3)))),
						"w": float(rng.randi_range(1, 3)),
						"h": 1.0,
						"variant": rng.randi() % 2,
					})
				if (not has_top or not has_bot or not has_left or not has_right) and rng.randf() < moss_density * 0.65:
					var mx: float = 0.0 if not has_left else (ts - 4.0 if not has_right else float(rng.randi_range(2, maxi(3, int(ts) - 6))))
					var my: float = 0.0 if not has_top else (ts - 3.0 if not has_bot else float(rng.randi_range(2, maxi(3, int(ts) - 5))))
					_details.append({
						"kind": "moss",
						"pos": top_left + Vector2(mx, my),
						"w": float(rng.randi_range(3, 6)),
						"h": 2.0,
						"variant": rng.randi() % 3,
					})
			else:
				if not has_top:
					_populate_top_edge(top_left, ts, rng)
				if not has_bot and rng.randf() < drip_density:
					_details.append({
						"kind": "drip",
						"pos": top_left + Vector2(rng.randi_range(2, int(ts) - 3), ts),
						"w": 1.0,
						"h": float(rng.randi_range(3, 6)),
						"variant": rng.randi() % 3,
					})
		queue_redraw()
		return

	# Режим 2: процедурный рельеф по ground_sampler с шагом tile_size_px
	if _terrain_sampler.is_valid() and _sample_max_x > _sample_min_x:
		var ts: float = float(tile_size_px)
		var x: float = _sample_min_x
		while x < _sample_max_x - ts * 0.5:
			var r0: Variant = _terrain_sampler.call(x + 2.0)
			var r1: Variant = _terrain_sampler.call(x + ts - 2.0)
			var y0: float = float((r0 as Dictionary).get("y", 216.0)) if r0 is Dictionary else float(r0)
			var y1: float = float((r1 as Dictionary).get("y", 216.0)) if r1 is Dictionary else float(r1)
			# Декорируем только ровные участки камня (без висячих элементов на перепаде ступени!)
			if absf(y0 - y1) <= 1.0 and y0 < 9000.0:
				var lp: Vector2 = PFGrid.snap_vec2(to_local(Vector2(x, y0)))
				_populate_top_edge(lp, ts, rng)
			x += ts
	queue_redraw()


func _populate_top_edge(edge_left: Vector2, ts: float, rng: RandomNumberGenerator) -> void:
	if rng.randf() < moss_density:
		_details.append({
			"kind": "moss",
			"pos": edge_left + Vector2(float(rng.randi_range(1, maxi(2, int(ts) - 8))), 0.0),
			"w": float(rng.randi_range(4, 8)),
			"h": float(rng.randi_range(2, 4)),
			"variant": rng.randi() % 3,
		})
	if rng.randf() < crack_density:
		_details.append({
			"kind": "crack",
			"pos": edge_left + Vector2(float(rng.randi_range(3, maxi(4, int(ts) - 4))), float(rng.randi_range(2, 6))),
			"w": float(rng.randi_range(4, 7)),
			"h": float(rng.randi_range(3, 5)),
			"variant": rng.randi() % 2,
		})
	if rng.randf() < pebble_density:
		_details.append({
			"kind": "pebble",
			"pos": edge_left + Vector2(float(rng.randi_range(2, maxi(3, int(ts) - 3))), -1.0),
			"w": float(rng.randi_range(1, 3)),
			"h": 1.0,
			"variant": rng.randi() % 2,
		})
	if rng.randf() < drip_density * 0.6:
		_details.append({
			"kind": "rivet",
			"pos": edge_left + Vector2(float(rng.randi_range(2, maxi(3, int(ts) - 3))), 3.0),
			"w": 2.0,
			"h": 2.0,
			"variant": 0,
		})


func _draw() -> void:
	for d in _details:
		var p: Vector2 = PFGrid.snap_vec2(d["pos"] as Vector2)
		var w: float = float(d["w"])
		var h: float = float(d["h"])
		var kind: String = String(d["kind"])
		match kind:
			"moss":
				# Свисающий с кромки камня мох (2 тона, строго примыкает к y=0 кромки)
				draw_rect(Rect2(p, Vector2(w, 2.0)), moss_dark)
				draw_rect(Rect2(p + Vector2(1.0, 0.0), Vector2(maxf(2.0, w - 2.0), 1.0)), moss_light)
				if h >= 3.0:
					draw_rect(Rect2(p + Vector2(1.0, 2.0), Vector2(2.0, h - 2.0)), moss_dark)
					if w >= 6.0:
						draw_rect(Rect2(p + Vector2(w - 2.0, 2.0), Vector2(1.0, maxf(1.0, h - 3.0))), moss_dark)
			"crack":
				var v: int = int(d["variant"])
				var mid := p + Vector2(roundf(w * 0.5), roundf(h * 0.5))
				draw_line(p, mid, crack_color, 1.0)
				draw_line(mid, p + Vector2(w if v == 0 else w * 0.7, h), crack_color, 1.0)
				draw_rect(Rect2(mid + Vector2(1.0, 0.0), Vector2(1.0, 1.0)), Color(pebble_color.r, pebble_color.g, pebble_color.b, 0.45))
			"pebble":
				draw_rect(Rect2(p, Vector2(w, h)), pebble_color)
				if w >= 2.0:
					draw_rect(Rect2(p, Vector2(1.0, 1.0)), pebble_color.lightened(0.25))
			"rivet":
				draw_rect(Rect2(p, Vector2(2.0, 2.0)), crack_color)
				draw_rect(Rect2(p, Vector2(1.0, 1.0)), accent_rivet_color)
			"drip":
				draw_line(p, p + Vector2(0.0, h), Color(moss_light.r, moss_light.g, moss_light.b, 0.55), 1.0)
