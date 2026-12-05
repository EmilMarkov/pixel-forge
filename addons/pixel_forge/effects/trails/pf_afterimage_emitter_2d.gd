@tool
class_name PFAfterimageEmitter2D
extends Node2D
## 3.3 Advanced Trails 2D — Генератор пиксельных Afterimage-силуэтов.
## Работает без GPU->CPU readback с PFLayeredAnimator2D, Sprite2D и AnimatedSprite2D:
## пул спрайтов-призраков с шейдером pf_pixel_trail.gdshader
## (укрупнение пикселей 1->3px, 3-цветный градиент и Bayer 4x4 растворение).

const TRAIL_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_trail.gdshader"

@export_enum("custom", "jade_dash_ghost", "crimson_blood_echo", "golden_resonance_arc", "shadow_blade_ribbon", "comet_energy_tail") var preset_name: String = "jade_dash_ghost":
	set(v):
		preset_name = v
		if v != "custom":
			PFTrailPreset.builtin(v).apply_to(self)

@export var target_path: NodePath = NodePath("")
@export var emitting: bool = false
@export_range(4, 32, 1) var max_ghosts: int = 12
@export_range(0.05, 1.5, 0.01) var ghost_lifetime: float = 0.26
@export_range(0.01, 0.25, 0.005) var emit_interval_sec: float = 0.032
@export_range(0.0, 48.0, 1.0) var min_distance_px: float = 7.0

@export_group("Pixelation & Dissolve")
@export_range(1.0, 4.0, 1.0) var pixelate_start_px: float = 1.0
@export_range(1.0, 6.0, 1.0) var pixelate_end_px: float = 3.0
@export_range(0.0, 1.0, 0.05) var dissolve_strength: float = 0.88
@export_range(0.1, 1.0, 0.05) var base_opacity: float = 0.72
@export var unshaded: bool = true

@export_group("Color Gradient")
@export var color_start: Color = Color("#d8fff8")
@export var color_mid: Color = Color("#58dcd0")
@export var color_end: Color = Color("#244c7c")

@export_group("Editor Preview")
@export var editor_preview: bool = false

var _target_animator: PFLayeredAnimator2D = null
var _target_sprite: Sprite2D = null
var _target_anim_sprite: AnimatedSprite2D = null

var _sprite_pool: Array[Dictionary] = []
var _emit_timer: float = 0.0
var _last_spawn_world: Vector2 = Vector2(INF, INF)


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if unshaded:
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = m
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFTrailPreset.builtin(preset_name).apply_to(self)
	_bind_target()


func bind_target(node: Node) -> void:
	_target_animator = node as PFLayeredAnimator2D
	_target_sprite = node as Sprite2D
	_target_anim_sprite = node as AnimatedSprite2D


func _bind_target() -> void:
	if _target_animator != null and is_instance_valid(_target_animator):
		return
	if _target_sprite != null and is_instance_valid(_target_sprite):
		return
	if _target_anim_sprite != null and is_instance_valid(_target_anim_sprite):
		return

	var candidate: Node = null
	if target_path != NodePath("") and has_node(target_path):
		candidate = get_node(target_path)
	elif get_parent() != null:
		for sib in get_parent().get_children():
			if sib is PFLayeredAnimator2D:
				candidate = sib
				break
		if candidate == null:
			for sib in get_parent().get_children():
				if sib is Sprite2D or sib is AnimatedSprite2D:
					candidate = sib
					break
		if candidate == null and (get_parent() is PFLayeredAnimator2D or get_parent() is Sprite2D or get_parent() is AnimatedSprite2D):
			candidate = get_parent()

	if candidate != null:
		bind_target(candidate)


func set_emitting(on: bool) -> void:
	if on and not emitting:
		_emit_timer = emit_interval_sec
		_last_spawn_world = Vector2(INF, INF)
	emitting = on


func spawn_ghost() -> bool:
	_bind_target()
	var tex: Texture2D = null
	var flip_h := false
	var flip_v := false
	var centered := true
	var offset := Vector2.ZERO
	var region_en := false
	var region_rect := Rect2()
	var wpos := global_position
	var wrot := global_rotation
	var wscale := global_scale

	if _target_animator != null and is_instance_valid(_target_animator):
		var active_sp: Sprite2D = _target_animator.get_active_sprite()
		if active_sp != null and active_sp.texture != null:
			tex = active_sp.texture
			flip_h = active_sp.flip_h
			flip_v = active_sp.flip_v
			centered = active_sp.centered
			offset = active_sp.offset
			region_en = active_sp.region_enabled
			region_rect = active_sp.region_rect
			wpos = active_sp.global_position
			wrot = active_sp.global_rotation
			wscale = active_sp.global_scale
	elif _target_sprite != null and is_instance_valid(_target_sprite) and _target_sprite.texture != null:
		tex = _target_sprite.texture
		flip_h = _target_sprite.flip_h
		flip_v = _target_sprite.flip_v
		centered = _target_sprite.centered
		offset = _target_sprite.offset
		region_en = _target_sprite.region_enabled
		region_rect = _target_sprite.region_rect
		wpos = _target_sprite.global_position
		wrot = _target_sprite.global_rotation
		wscale = _target_sprite.global_scale
	elif _target_anim_sprite != null and is_instance_valid(_target_anim_sprite) and _target_anim_sprite.sprite_frames != null:
		tex = _target_anim_sprite.sprite_frames.get_frame_texture(_target_anim_sprite.animation, _target_anim_sprite.frame)
		flip_h = _target_anim_sprite.flip_h
		flip_v = _target_anim_sprite.flip_v
		centered = _target_anim_sprite.centered
		offset = _target_anim_sprite.offset
		wpos = _target_anim_sprite.global_position
		wrot = _target_anim_sprite.global_rotation
		wscale = _target_anim_sprite.global_scale

	if tex == null:
		return false

	var slot: Dictionary = _acquire_sprite_slot()
	var sp: Sprite2D = slot["sprite"] as Sprite2D
	sp.texture = tex
	sp.flip_h = flip_h
	sp.flip_v = flip_v
	sp.centered = centered
	sp.offset = offset
	sp.region_enabled = region_en
	sp.region_rect = region_rect
	sp.global_position = PFGrid.snap_vec2(wpos)
	sp.global_rotation = wrot
	sp.global_scale = wscale
	sp.visible = true
	slot["active"] = true
	slot["age"] = 0.0
	slot["life"] = maxf(0.05, ghost_lifetime)
	slot["world_pos"] = PFGrid.snap_vec2(wpos)
	_last_spawn_world = wpos
	return true


func _acquire_sprite_slot() -> Dictionary:
	for s in _sprite_pool:
		if not bool(s["active"]):
			return s
	if _sprite_pool.size() >= max_ghosts:
		var oldest: Dictionary = _sprite_pool[0]
		var max_a: float = -1.0
		for s in _sprite_pool:
			if float(s["age"]) > max_a:
				max_a = float(s["age"])
				oldest = s
		return oldest

	var sp := Sprite2D.new()
	sp.name = "_GhostStamp%d" % _sprite_pool.size()
	sp.top_level = true
	sp.z_index = z_index - 1
	PFGrid.apply_nearest(sp)
	var mat: ShaderMaterial = PFShaderUtil.make_material(TRAIL_SHADER)
	if mat != null:
		mat.set_shader_parameter("trail_mode", 0)
	sp.material = mat
	add_child(sp)
	var entry := {"sprite": sp, "mat": mat, "active": false, "age": 0.0, "life": 0.25, "world_pos": Vector2.ZERO}
	_sprite_pool.append(entry)
	return entry


func get_active_ghost_count() -> int:
	var cnt: int = 0
	for s in _sprite_pool:
		if bool(s["active"]):
			cnt += 1
	return cnt


func clear_ghosts() -> void:
	for s in _sprite_pool:
		s["active"] = false
		var sp: Sprite2D = s["sprite"] as Sprite2D
		if is_instance_valid(sp):
			sp.visible = false
	queue_redraw()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	var should_emit: bool = emitting or (Engine.is_editor_hint() and editor_preview)
	if should_emit:
		_emit_timer += dt
		var cur_pos: Vector2 = _get_tracked_world_pos()
		var dist_ok: bool = (not is_finite(_last_spawn_world.x)) or (cur_pos.distance_to(_last_spawn_world) >= min_distance_px) or (Engine.is_editor_hint() and editor_preview)
		if _emit_timer >= maxf(0.01, emit_interval_sec) and dist_ok:
			_emit_timer = 0.0
			spawn_ghost()

	for s in _sprite_pool:
		if not bool(s["active"]):
			continue
		var a: float = float(s["age"]) + dt
		var l: float = maxf(0.05, float(s["life"]))
		var sp: Sprite2D = s["sprite"] as Sprite2D
		if a >= l or not is_instance_valid(sp):
			s["active"] = false
			if is_instance_valid(sp):
				sp.visible = false
			continue
		s["age"] = a
		var u: float = clampf(a / l, 0.0, 1.0)
		var mat: ShaderMaterial = s["mat"] as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("age_norm", u)
			mat.set_shader_parameter("pixel_step_px", roundf(lerpf(pixelate_start_px, pixelate_end_px, u)))
			mat.set_shader_parameter("dissolve_strength", dissolve_strength)
			mat.set_shader_parameter("opacity", base_opacity)
			mat.set_shader_parameter("color_start", color_start)
			mat.set_shader_parameter("color_mid", color_mid)
			mat.set_shader_parameter("color_end", color_end)


func _get_tracked_world_pos() -> Vector2:
	if _target_animator != null and is_instance_valid(_target_animator):
		return _target_animator.global_position
	if _target_sprite != null and is_instance_valid(_target_sprite):
		return _target_sprite.global_position
	if _target_anim_sprite != null and is_instance_valid(_target_anim_sprite):
		return _target_anim_sprite.global_position
	return global_position
