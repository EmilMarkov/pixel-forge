@tool
class_name PFDestructible2D
extends Node2D
## Модуль Д7: Destruction 2D — Разрушаемая пиксельная декорация:
## - Привязывается к любому PFMaterialSprite2D / Sprite2D (или создаёт собственный спрайт из prop_texture);
## - Реагирует на удары (вспышка, микровстряска, трещины на поверхности при повреждении);
## - При разрушении нарезает реальную текстуру пропса на физические пиксельные осколки (chunks)
##   с гравитацией, отскоком от рельефа (ground_sampler), трением и декалью обломков!

signal damaged(hp_left: int, max_hp: int)
signal shattered(world_pos: Vector2)

@export_enum("custom", "wooden_crate", "stone_urn", "resonant_glass") var preset_name: String = "wooden_crate":
	set(v):
		preset_name = v
		if v != "custom":
			PFDestructionPreset.builtin(v).apply_to(self)

@export var prop_texture: Texture2D = null:
	set(v):
		prop_texture = v
		_sync_visual_node()

@export var target_visual_path: NodePath = NodePath("")
@export_enum("Side-View", "Top-Down") var projection_mode: int = 0
@export_range(1, 20, 1) var max_hp: int = 1
@export_range(2, 8, 1) var chunk_size_px: int = 4
@export_range(80.0, 900.0, 10.0) var gravity_y: float = 390.0
@export_range(0.0, 0.85, 0.05) var bounce_restitution: float = 0.36
@export_range(20.0, 220.0, 4.0) var burst_speed: float = 86.0
@export_range(0.4, 8.0, 0.1) var shard_lifetime: float = 2.4
@export var hit_radius_px: float = 20.0
@export var debris_decal: PFDecalManager2D.DecalKind = PFDecalManager2D.DecalKind.WOOD_SPLINTERS
@export var shard_fallback_color: Color = Color("#6b4a30")

var hp: int = 1
var is_broken: bool = false

var _visual: CanvasItem = null
var _owned_sprite: PFMaterialSprite2D = null
var _shards: Array[Dictionary] = []
var _shake_t: float = 0.0
var _shake_amp: float = 0.0
var _ground_sampler: Callable = Callable()
var _base_visual_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	PFGrid.apply_nearest(self)
	hp = max_hp
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFDestructionPreset.builtin(preset_name).apply_to(self)
	_sync_visual_node()


func bind_visual(vis: CanvasItem) -> void:
	_visual = vis
	if _visual is Node2D:
		_base_visual_pos = (_visual as Node2D).position


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb


func _sync_visual_node() -> void:
	if _visual != null and is_instance_valid(_visual):
		return
	if target_visual_path != NodePath("") and has_node(target_visual_path):
		bind_visual(get_node(target_visual_path) as CanvasItem)
		return
	for ch in get_children():
		if ch is CanvasItem:
			bind_visual(ch as CanvasItem)
			return
	if prop_texture != null and _owned_sprite == null:
		_owned_sprite = PFMaterialSprite2D.new()
		_owned_sprite.name = "_PropSprite"
		_owned_sprite.albedo_texture = prop_texture
		_owned_sprite.material_preset = "aged_wood"
		add_child(_owned_sprite)
		bind_visual(_owned_sprite)


func take_damage(amount: int = 1, impulse_dir: Vector2 = Vector2(1.0, -0.4)) -> bool:
	if is_broken:
		return false
	hp = maxi(0, hp - maxi(1, amount))
	if hp <= 0:
		shatter(impulse_dir)
		return true
	_shake_t = 0.16
	_shake_amp = 2.5
	damaged.emit(hp, max_hp)
	queue_redraw()
	return true


func shatter(impulse_dir: Vector2 = Vector2(1.0, -0.4)) -> void:
	if is_broken:
		return
	is_broken = true
	hp = 0
	_sync_visual_node()

	var tex: Texture2D = prop_texture
	if tex == null and _visual is PFMaterialSprite2D:
		tex = (_visual as PFMaterialSprite2D).albedo_texture
	elif tex == null and _visual is Sprite2D:
		tex = (_visual as Sprite2D).texture

	if _visual != null and is_instance_valid(_visual):
		_visual.visible = false

	_spawn_texture_shards(tex, impulse_dir)

	# Декаль обломков на полу и микро-отдача камеры
	if not Engine.is_editor_hint():
		var dm: PFDecalManager2D = PFDecalManager2D.find(get_tree())
		if dm != null:
			var decal_pos: Vector2 = global_position if projection_mode == 1 else Vector2(global_position.x, _sample_ground_y(global_position.x))
			dm.add_decal(decal_pos, debris_decal, signf(impulse_dir.x if absf(impulse_dir.x) > 0.05 else 1.0), 1.15)
		var jm: PFJuiceManager = PFJuiceManager.find(get_tree())
		if jm != null:
			jm.add_shake(0.22, impulse_dir.normalized(), 3.0)

	shattered.emit(global_position)
	queue_redraw()


func restore() -> void:
	is_broken = false
	hp = max_hp
	_shards.clear()
	_shake_t = 0.0
	if _visual != null and is_instance_valid(_visual):
		_visual.visible = true
		if _visual is Node2D:
			(_visual as Node2D).position = _base_visual_pos
	queue_redraw()


func get_active_shard_count() -> int:
	return _shards.size()


func _spawn_texture_shards(tex: Texture2D, impulse_dir: Vector2) -> void:
	_shards.clear()
	var dir_n: Vector2 = impulse_dir.normalized() if impulse_dir.length_squared() > 0.01 else Vector2(0.7, -0.7)
	var step: int = clampi(chunk_size_px, 2, 8)
	var img: Image = tex.get_image() if tex != null else null

	if img != null and not img.is_empty():
		var w: int = img.get_width()
		var h: int = img.get_height()
		var half := Vector2(float(w) * 0.5, float(h) * 0.5)
		for y in range(0, h, step):
			for x in range(0, w, step):
				var sx: int = mini(w - 1, x + step / 2)
				var sy: int = mini(h - 1, y + step / 2)
				var c: Color = img.get_pixel(sx, sy)
				if c.a < 0.25:
					continue
				var lp := Vector2(float(x) - half.x + float(step) * 0.5, float(y) - half.y + float(step) * 0.5)
				var radial: Vector2 = lp.normalized() if lp.length_squared() > 0.5 else Vector2(randf_range(-1.0, 1.0), -1.0)
				var v: Vector2 = (dir_n * 0.65 + radial * 0.55).normalized() * randf_range(burst_speed * 0.45, burst_speed * 1.25)
				if projection_mode == 0:
					v.y -= randf_range(24.0, 68.0)
				_shards.append({
					"pos": global_position + lp,
					"vel": v,
					"z": randf_range(2.0, 10.0) if projection_mode == 1 else 0.0,
					"vz": randf_range(45.0, 110.0) if projection_mode == 1 else 0.0,
					"size": Vector2(float(mini(step, w - x)), float(mini(step, h - y))),
					"col": c,
					"age": 0.0,
					"life": randf_range(shard_lifetime * 0.72, shard_lifetime * 1.15),
				})
	else:
		for _i in 14:
			var lp := Vector2(randf_range(-8.0, 8.0), randf_range(-10.0, 8.0))
			var v: Vector2 = (dir_n + Vector2(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6) if projection_mode == 1 else -randf_range(0.3, 1.0))).normalized() * randf_range(burst_speed * 0.5, burst_speed * 1.2)
			_shards.append({
				"pos": global_position + lp,
				"vel": v,
				"z": randf_range(2.0, 10.0) if projection_mode == 1 else 0.0,
				"vz": randf_range(45.0, 110.0) if projection_mode == 1 else 0.0,
				"size": Vector2(float(step), float(maxi(2, step - 1))),
				"col": shard_fallback_color.lightened(randf_range(-0.15, 0.15)),
				"age": 0.0,
				"life": randf_range(shard_lifetime * 0.75, shard_lifetime),
			})


func _sample_ground_y(wx: float) -> float:
	if _ground_sampler.is_valid():
		var r: Variant = _ground_sampler.call(wx)
		if r is Dictionary:
			return float((r as Dictionary).get("y", global_position.y + 12.0))
		return float(r)
	return global_position.y + 12.0


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - dt)
		if _visual is Node2D and is_instance_valid(_visual):
			var off := Vector2(roundf(sin(_shake_t * 90.0) * _shake_amp), 0.0) if _shake_t > 0.0 else Vector2.ZERO
			(_visual as Node2D).position = _base_visual_pos + off

	if _shards.is_empty():
		return

	var alive: Array[Dictionary] = []
	for sh in _shards:
		var a: float = float(sh["age"]) + dt
		if a >= float(sh["life"]):
			continue
		sh["age"] = a
		var v: Vector2 = sh["vel"] as Vector2
		var p: Vector2 = sh["pos"] as Vector2
		if projection_mode == 1:
			# Top-Down 2.5D: осколки летят в плоскости пола (X, Y) с дугой по высоте z и отскоком!
			var z: float = float(sh.get("z", 0.0))
			var vz: float = float(sh.get("vz", 0.0)) - gravity_y * dt
			z += vz * dt
			p += v * dt
			if z <= 0.0:
				z = 0.0
				if absf(vz) > 22.0:
					vz = absf(vz) * bounce_restitution
					v *= 0.65
				else:
					vz = 0.0
					v = v.move_toward(Vector2.ZERO, 260.0 * dt)
			sh["z"] = z
			sh["vz"] = vz
		else:
			v.y += gravity_y * dt
			p += v * dt
			var gy: float = _sample_ground_y(p.x) - (sh["size"] as Vector2).y * 0.5
			if p.y >= gy:
				p.y = gy
				if absf(v.y) > 22.0:
					v.y = -absf(v.y) * bounce_restitution
					v.x *= 0.68
				else:
					v.y = 0.0
					v.x = move_toward(v.x, 0.0, 260.0 * dt)
		sh["pos"] = p
		sh["vel"] = v
		alive.append(sh)
	_shards = alive
	queue_redraw()


func _draw() -> void:
	# Трещины на повреждённой, но ещё не разрушенной декорации
	if not is_broken and hp < max_hp:
		var cr_c := Color(0.06, 0.06, 0.10, 0.85)
		draw_line(Vector2(-4.0, -5.0), Vector2(0.0, -1.0), cr_c, 1.0)
		draw_line(Vector2(0.0, -1.0), Vector2(3.0, 4.0), cr_c, 1.0)
		draw_line(Vector2(0.0, -1.0), Vector2(-3.0, 3.0), cr_c, 1.0)

	# Пиксельные физические осколки с 1px тёмным контуром для читаемости!
	for sh in _shards:
		var u: float = clampf(float(sh["age"]) / maxf(0.1, float(sh["life"])), 0.0, 1.0)
		var a: float = 1.0 if u < 0.72 else clampf(1.0 - (u - 0.72) / 0.28, 0.0, 1.0)
		var lp: Vector2 = PFGrid.snap_vec2(to_local(sh["pos"] as Vector2))
		var z_h: float = roundf(float(sh.get("z", 0.0)))
		var sz: Vector2 = sh["size"] as Vector2
		var c: Color = sh["col"] as Color
		var half: Vector2 = (sz * 0.5).floor()
		if projection_mode == 1 and z_h > 0.5:
			draw_rect(Rect2(lp - Vector2(half.x, 0.0), Vector2(sz.x, maxf(1.0, sz.y * 0.5))), Color(0.04, 0.05, 0.08, a * 0.35))
		var draw_p: Vector2 = lp - Vector2(0.0, z_h)
		draw_rect(Rect2(draw_p - half - Vector2.ONE, sz + Vector2(2.0, 2.0)), Color(0.08, 0.07, 0.11, a * 0.65))
		draw_rect(Rect2(draw_p - half, sz), Color(c.r, c.g, c.b, a))
