@tool
class_name PFDecalManager2D
extends Node2D
## Модуль Д6: Dynamic Decals — Центральный пул пиксельных декалей (следы ног, грязь, трещины, ожоги, руны).
## Кольцевой буфер с пошаговым растворением без размытия и строгой привязкой к целой сетке пикселей.

enum DecalKind {
	FOOTPRINT_WET,
	FOOTPRINT_MUD,
	CRACK_IMPACT,
	SCORCH_MARK,
	RESONANCE_SIGIL,
	WOOD_SPLINTERS,
	CUSTOM_TEX,
}

@export_enum("custom", "wet_harbor_stone", "cathedral_battlefield", "muddy_forest") var preset_name: String = "wet_harbor_stone":
	set(v):
		preset_name = v
		if v != "custom":
			PFDecalPreset.builtin(v).apply_to(self)

@export_range(16, 256, 8) var max_decals: int = 128
@export_range(2.0, 120.0, 1.0) var default_lifetime_sec: float = 18.0
@export_range(0.05, 0.8, 0.05) var fade_fraction: float = 0.28

@export_group("Default Palette")
@export var footprint_color: Color = Color("#152333")
@export var scorch_color: Color = Color("#17121a")
@export var crack_color: Color = Color("#0e131b")
@export var sigil_color: Color = Color("#6ce6dc")

var _decals: Array[Dictionary] = []


static func find(tree: SceneTree) -> PFDecalManager2D:
	if tree == null:
		return null
	for n in tree.get_nodes_in_group(&"pf_decal_managers"):
		if n is PFDecalManager2D and is_instance_valid(n):
			return n as PFDecalManager2D
	return null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if not is_in_group(&"pf_decal_managers"):
		add_to_group(&"pf_decal_managers")
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFDecalPreset.builtin(preset_name).apply_to(self)


func add_decal(
	world_pos: Vector2,
	kind: DecalKind = DecalKind.FOOTPRINT_WET,
	facing_dir: float = 1.0,
	scale_px: float = 1.0,
	color_override: Color = Color(0.0, 0.0, 0.0, 0.0),
	lifetime: float = -1.0,
	custom_tex: Texture2D = null
) -> void:
	var col: Color = color_override
	if col.a <= 0.01:
		match kind:
			DecalKind.FOOTPRINT_WET:
				col = footprint_color
			DecalKind.FOOTPRINT_MUD:
				col = Color("#3b2a1f")
			DecalKind.CRACK_IMPACT:
				col = crack_color
			DecalKind.SCORCH_MARK:
				col = scorch_color
			DecalKind.RESONANCE_SIGIL:
				col = sigil_color
			DecalKind.WOOD_SPLINTERS:
				col = Color("#4a3322")
			_:
				col = Color.WHITE

	_decals.append({
		"world_pos": PFGrid.snap_vec2(world_pos),
		"kind": kind,
		"dir": -1.0 if facing_dir < 0.0 else 1.0,
		"scale": clampf(scale_px, 0.5, 3.0),
		"color": col,
		"age": 0.0,
		"life": lifetime if lifetime > 0.1 else default_lifetime_sec,
		"seed": randi() % 997,
		"tex": custom_tex,
	})
	while _decals.size() > max_decals:
		_decals.pop_front()
	queue_redraw()


func clear_decals() -> void:
	_decals.clear()
	queue_redraw()


func get_decal_count() -> int:
	return _decals.size()


func _process(delta: float) -> void:
	if _decals.is_empty():
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	var alive: Array[Dictionary] = []
	var changed := false
	for d in _decals:
		var a: float = float(d["age"]) + dt
		if a < float(d["life"]):
			d["age"] = a
			alive.append(d)
			if a / float(d["life"]) >= (1.0 - fade_fraction):
				changed = true
		else:
			changed = true
	_decals = alive
	if changed:
		queue_redraw()


func _draw() -> void:
	if _decals.is_empty():
		return
	for d in _decals:
		var u: float = clampf(float(d["age"]) / maxf(0.1, float(d["life"])), 0.0, 1.0)
		var fade_start: float = clampf(1.0 - fade_fraction, 0.1, 0.95)
		var alpha: float = 1.0 if u < fade_start else clampf(1.0 - (u - fade_start) / maxf(0.05, fade_fraction), 0.0, 1.0)
		# Ступенчатое пиксельное затухание (4 шага)
		alpha = ceilf(alpha * 4.0) / 4.0
		if alpha <= 0.01:
			continue

		var p: Vector2 = PFGrid.snap_vec2(to_local(d["world_pos"] as Vector2))
		var base_c: Color = d["color"] as Color
		var col := Color(base_c.r, base_c.g, base_c.b, base_c.a * alpha * 0.85)
		var dir: float = float(d["dir"])
		var sc: float = float(d["scale"])
		var sd: int = int(d["seed"])

		match int(d["kind"]):
			DecalKind.FOOTPRINT_WET:
				draw_rect(Rect2(p + Vector2(-2.0 * dir, -1.0), Vector2(4.0, 2.0)), col)
				draw_rect(Rect2(p + Vector2(2.0 * dir, -1.0), Vector2(2.0, 1.0)), Color(0.55, 0.80, 0.94, alpha * 0.42))
			DecalKind.FOOTPRINT_MUD:
				draw_rect(Rect2(p + Vector2(-2.0, -1.0), Vector2(5.0, 2.0)), col)
				draw_rect(Rect2(p + Vector2(-1.0, 0.0), Vector2(2.0, 1.0)), col.darkened(0.25))
			DecalKind.CRACK_IMPACT:
				var w: float = roundf(10.0 * sc)
				draw_line(p + Vector2(-w * 0.5, 0.0), p + Vector2(-w * 0.15, 2.0), col, 1.0)
				draw_line(p + Vector2(-w * 0.15, 2.0), p + Vector2(w * 0.2, 0.0), col, 1.0)
				draw_line(p + Vector2(w * 0.2, 0.0), p + Vector2(w * 0.5, 2.0), col, 1.0)
				draw_rect(Rect2(p + Vector2(-1.0, 1.0), Vector2(3.0, 1.0)), Color(0.45, 0.52, 0.62, alpha * 0.35))
			DecalKind.SCORCH_MARK:
				var rw: float = roundf(12.0 * sc)
				draw_rect(Rect2(p - Vector2(rw * 0.5, 1.0), Vector2(rw, 3.0)), Color(col.r, col.g, col.b, alpha * 0.72))
				draw_rect(Rect2(p - Vector2(rw * 0.3, 1.0), Vector2(rw * 0.6, 2.0)), Color(col.r, col.g, col.b, alpha * 0.92))
			DecalKind.RESONANCE_SIGIL:
				var rw2: float = roundf(10.0 * sc)
				draw_line(p + Vector2(-rw2 * 0.5, 0.0), p + Vector2(rw2 * 0.5, 0.0), Color(col.r, col.g, col.b, alpha * 0.78), 1.0)
				draw_rect(Rect2(p + Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), Color(0.92, 1.0, 0.98, alpha * 0.85))
			DecalKind.WOOD_SPLINTERS:
				var c2: Color = col.lightened(0.22)
				draw_rect(Rect2(p + Vector2(-5.0 + float(sd % 3), -1.0), Vector2(4.0, 1.0)), col)
				draw_rect(Rect2(p + Vector2(1.0, 0.0), Vector2(3.0, 1.0)), c2)
				draw_rect(Rect2(p + Vector2(-2.0, 0.0), Vector2(2.0, 1.0)), col.darkened(0.2))
			DecalKind.CUSTOM_TEX:
				var tx: Texture2D = d["tex"] as Texture2D
				if tx != null:
					var tsz: Vector2 = tx.get_size()
					draw_texture(tx, PFGrid.snap_vec2(p - tsz * 0.5), Color(1.0, 1.0, 1.0, alpha))
