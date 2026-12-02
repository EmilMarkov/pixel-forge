@tool
class_name PFLayeredAnimator2D
extends Node2D
## Расширенный многослойный аниматор спрайтов (Модуль 2.4 Advanced Sprite Animator):
## - Независимые слои анимации с приоритетами (base, upper_body, cape и др.);
## - Автопереходы на уровне трансформаций (offset, scale, rotation) по кривым;
## - Точки крепления (sockets) с учётом flip_h и пиксельной привязки;
## - Покадровые события (frame_event) и живой режим Onion Skin в редакторе и игре.

signal frame_event(layer_name: String, clip_name: String, frame_idx: int, event_name: String)
signal clip_finished(layer_name: String, clip_name: String)

@export_enum("custom", "action_hero", "pixel_boss", "stealth_ninja", "npc_idle_loop") var preset_name: String = "action_hero":
	set(v):
		preset_name = v
		if v != "custom" and is_inside_tree():
			PFAnimatorPreset.builtin(v).apply_to(self)

@export_group("Transitions & Grid")
@export_range(0.0, 0.5, 0.02) var default_transition_sec: float = 0.08
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var default_ease_curve: String = "snappy_overshoot"
@export var snap_offsets_to_pixel: bool = true

@export_group("Onion Skin")
@export var onion_skin_enabled: bool = false:
	set(v):
		onion_skin_enabled = v
		queue_redraw()
@export var onion_layer_name: String = "upper_body":
	set(v):
		onion_layer_name = v
		queue_redraw()
@export_range(1, 3, 1) var onion_prev_count: int = 2:
	set(v):
		onion_prev_count = v
		queue_redraw()
@export_range(0, 3, 1) var onion_next_count: int = 1:
	set(v):
		onion_next_count = v
		queue_redraw()
@export var onion_prev_color: Color = Color(0.28, 0.88, 1.0, 0.52)
@export var onion_next_color: Color = Color(1.0, 0.36, 0.80, 0.48)

@export var clips: Array[PFSpriteClip] = []
@export var skeleton_path: NodePath = NodePath("")

var _clip_map: Dictionary = {}
var _pose_clip_map: Dictionary = {}
var _layers: Dictionary = {}        # layer_name -> Dictionary state (спрайты)
var _pose_layers: Dictionary = {}   # layer_name -> Dictionary state (скелетные позы с масками!)
var _socket_nodes: Dictionary = {}  # socket_name -> Node2D
var _base_transforms: Dictionary = {} # Sprite2D -> {"pos", "scale", "rot"}
var _paused: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	if preset_name != "custom":
		PFAnimatorPreset.builtin(preset_name).apply_to(self)
	for c in clips:
		if c != null:
			_clip_map[c.clip_name] = c


func register_clip(clip: PFSpriteClip) -> void:
	if clip == null or clip.clip_name == "":
		return
	_clip_map[clip.clip_name] = clip
	if not clips.has(clip):
		clips.append(clip)


func register_pose_clip(clip: PFPixelPoseClip) -> void:
	if clip == null or clip.clip_name == "":
		return
	_pose_clip_map[clip.clip_name] = clip


func add_pose_layer(layer_name: String, priority: int = 0, mask: int = PFPixelPose.MASK_ALL) -> void:
	if layer_name == "":
		return
	_pose_layers[layer_name] = {
		"priority": priority,
		"mask": mask,
		"clip": null,
		"clip_name": "",
		"time": 0.0,
		"weight": 0.0,
		"target_weight": 0.0,
		"fade_speed": 14.0,
		"playing": false,
	}


func play_pose(clip_name: String, layer_name: String = "base", fade_sec: float = 0.08) -> void:
	if not _pose_layers.has(layer_name) or not _pose_clip_map.has(clip_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	var clip: PFPixelPoseClip = _pose_clip_map[clip_name] as PFPixelPoseClip
	st["clip"] = clip
	st["clip_name"] = clip_name
	st["time"] = 0.0
	st["playing"] = true
	st["target_weight"] = 1.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if fade_sec <= 0.005:
		st["weight"] = 1.0


func stop_pose_layer(layer_name: String, fade_sec: float = 0.10) -> void:
	if not _pose_layers.has(layer_name):
		return
	var st: Dictionary = _pose_layers[layer_name] as Dictionary
	st["target_weight"] = 0.0
	st["fade_speed"] = 1.0 / maxf(0.015, fade_sec) if fade_sec > 0.005 else 999.0
	if fade_sec <= 0.005:
		st["weight"] = 0.0
		st["playing"] = false


func is_pose_layer_playing(layer_name: String) -> bool:
	if not _pose_layers.has(layer_name):
		return false
	return bool((_pose_layers[layer_name] as Dictionary).get("playing", false))


func add_layer(layer_name: String, target_sprite: Sprite2D, priority: int = 0) -> void:
	if layer_name == "" or target_sprite == null:
		return
	if not _base_transforms.has(target_sprite):
		_base_transforms[target_sprite] = {
			"pos": target_sprite.position,
			"scale": target_sprite.scale,
			"rot": target_sprite.rotation,
		}
	_layers[layer_name] = {
		"sprite": target_sprite,
		"priority": priority,
		"clip": null,
		"clip_name": "",
		"time": 0.0,
		"frame": 0,
		"playing": false,
		"trans_dur": 0.0,
		"trans_elapsed": 0.0,
		"from_off": Vector2.ZERO,
		"from_scale": Vector2.ONE,
		"from_rot_deg": 0.0,
		"cur_off": Vector2.ZERO,
		"cur_scale": Vector2.ONE,
		"cur_rot_deg": 0.0,
	}


func register_socket_node(socket_name: String, node: Node2D) -> void:
	if socket_name != "" and node != null:
		_socket_nodes[socket_name] = node


func get_layer_names() -> Array[String]:
	var out: Array[String] = []
	for k in _layers.keys():
		out.append(String(k))
	out.sort()
	return out


func get_clip_names() -> Array[String]:
	var out: Array[String] = []
	for k in _clip_map.keys():
		out.append(String(k))
	out.sort()
	return out


func get_layer_state(layer_name: String) -> Dictionary:
	if _layers.has(layer_name):
		return _layers[layer_name] as Dictionary
	return {}


func set_paused(on: bool) -> void:
	_paused = on


func is_paused() -> bool:
	return _paused


func play(clip_name: String, layer_name: String = "base", transition_sec: float = -1.0) -> void:
	if not _layers.has(layer_name) or not _clip_map.has(clip_name):
		return
	var st: Dictionary = _layers[layer_name] as Dictionary
	var clip: PFSpriteClip = _clip_map[clip_name] as PFSpriteClip
	var td: float = default_transition_sec if transition_sec < 0.0 else maxf(0.0, transition_sec)

	st["from_off"] = st["cur_off"]
	st["from_scale"] = st["cur_scale"]
	st["from_rot_deg"] = float(st["cur_rot_deg"])
	st["trans_dur"] = td
	st["trans_elapsed"] = 0.0
	st["clip"] = clip
	st["clip_name"] = clip_name
	st["time"] = 0.0
	st["frame"] = -1
	st["playing"] = true
	_paused = false
	_apply_layer_frame(layer_name, st, 0, true)


func stop_layer(layer_name: String) -> void:
	if not _layers.has(layer_name):
		return
	var st: Dictionary = _layers[layer_name] as Dictionary
	st["playing"] = false


func scrub_frame(layer_name: String, frame_idx: int) -> void:
	if not _layers.has(layer_name):
		return
	var st: Dictionary = _layers[layer_name] as Dictionary
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	if clip == null:
		return
	var fc: int = clip.get_frame_count()
	var f: int = clampi(frame_idx, 0, fc - 1)
	st["trans_elapsed"] = float(st["trans_dur"])
	st["time"] = float(f) / maxf(1.0, clip.fps)
	_apply_layer_frame(layer_name, st, f, false)
	queue_redraw()


func get_socket_pose(socket_name: String) -> Dictionary:
	var best_prio: int = -9999
	var found: bool = false
	var pose := Vector3.ZERO
	var flip_x: bool = false
	var layer_pos: Vector2 = Vector2.ZERO

	for ln in _layers.keys():
		var st: Dictionary = _layers[ln] as Dictionary
		var clip: PFSpriteClip = st["clip"] as PFSpriteClip
		var sp: Sprite2D = st["sprite"] as Sprite2D
		if clip == null or not clip.sockets.has(socket_name):
			continue
		var pr: int = int(st["priority"])
		if not found or pr >= best_prio:
			best_prio = pr
			found = true
			pose = clip.get_socket_pose(socket_name, int(st["frame"]))
			if sp != null:
				flip_x = sp.flip_h
				layer_pos = sp.position
	if not found:
		return {"valid": false, "position": Vector2.ZERO, "rotation_deg": 0.0}
	var px: float = -pose.x if flip_x else pose.x
	var rdeg: float = -pose.z if flip_x else pose.z
	var out_pos: Vector2 = layer_pos + Vector2(px, pose.y)
	if snap_offsets_to_pixel:
		out_pos = PFGrid.snap_vec2(out_pos)
	return {"valid": true, "position": out_pos, "rotation_deg": rdeg, "flip_h": flip_x}


func _process(delta: float) -> void:
	if _paused:
		return
	var dt: float = minf(delta, 0.05)
	for ln in _layers.keys():
		var st: Dictionary = _layers[ln] as Dictionary
		var clip: PFSpriteClip = st["clip"] as PFSpriteClip
		if clip == null or not bool(st["playing"]):
			continue

		if float(st["trans_elapsed"]) < float(st["trans_dur"]):
			st["trans_elapsed"] = minf(float(st["trans_dur"]), float(st["trans_elapsed"]) + dt)

		var fc: int = clip.get_frame_count()
		st["time"] = float(st["time"]) + dt
		var raw_f: int = int(floor(float(st["time"]) * clip.fps))
		var target_f: int = 0
		if clip.loop:
			target_f = raw_f % fc
		else:
			if raw_f >= fc:
				target_f = fc - 1
				st["playing"] = false
				_apply_layer_frame(String(ln), st, target_f, true)
				clip_finished.emit(String(ln), clip.clip_name)
				continue
			target_f = raw_f
		_apply_layer_frame(String(ln), st, target_f, true)

	_step_pose_layers(dt)
	_sync_all_sockets()
	if onion_skin_enabled:
		queue_redraw()


func _step_pose_layers(dt: float) -> void:
	if _pose_layers.is_empty():
		return
	var sk: PFPixelSkeleton2D = get_node_or_null(skeleton_path) as PFPixelSkeleton2D if skeleton_path != NodePath("") else null
	if sk == null:
		return

	var ordered: Array[Dictionary] = []
	for ln in _pose_layers.keys():
		var st: Dictionary = _pose_layers[ln] as Dictionary
		st["_name"] = String(ln)
		ordered.append(st)
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["priority"]) < int(b["priority"]))

	var blended: PFPixelPose = null
	for st in ordered:
		var clip: PFPixelPoseClip = st["clip"] as PFPixelPoseClip
		if clip == null:
			continue
		var w: float = float(st["weight"])
		var tw: float = float(st["target_weight"])
		var spd: float = float(st["fade_speed"])
		w = move_toward(w, tw, spd * dt)
		st["weight"] = w
		if w <= 0.001 and tw <= 0.001:
			st["playing"] = false
			continue

		if bool(st["playing"]):
			var dur: float = maxf(0.04, clip.duration)
			var prev_u: float = clampf(float(st["time"]) / dur, 0.0, 1.0)
			st["time"] = float(st["time"]) + dt
			var wrapped: bool = false
			if float(st["time"]) >= dur:
				if clip.loop:
					st["time"] = fposmod(float(st["time"]), dur)
					wrapped = true
				else:
					st["time"] = dur
					st["playing"] = false
					st["target_weight"] = 0.0
					var final_evs: Array[String] = clip.collect_events(prev_u, 1.0, false)
					for ev_nm in final_evs:
						frame_event.emit(String(st["_name"]), clip.clip_name, 0, ev_nm)
					clip_finished.emit(String(st["_name"]), clip.clip_name)
			var cur_u: float = clampf(float(st["time"]) / dur, 0.0, 1.0)
			if bool(st["playing"]):
				var evs: Array[String] = clip.collect_events(prev_u, cur_u, wrapped)
				for ev_nm in evs:
					frame_event.emit(String(st["_name"]), clip.clip_name, int(roundf(cur_u * 10.0)), ev_nm)

		var sample_u: float = clampf(float(st["time"]) / maxf(0.04, clip.duration), 0.0, 1.0)
		var sampled: PFPixelPose = clip.sample(sample_u)
		if blended == null:
			blended = sampled
		else:
			blended = PFPixelPose.blend(blended, sampled, w, int(st["mask"]))

	if blended != null:
		sk.set_target_pose(blended, false)


func _apply_layer_frame(layer_name: String, st: Dictionary, f_idx: int, fire_events: bool) -> void:
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	var sp: Sprite2D = st["sprite"] as Sprite2D
	if clip == null or sp == null:
		return

	var prev_f: int = int(st["frame"])
	st["frame"] = f_idx

	var f_tex: Texture2D = clip.get_frame_texture(f_idx)
	if f_tex != null:
		if sp is PFNormalSprite2D:
			var ns: PFNormalSprite2D = sp as PFNormalSprite2D
			if ns.albedo_texture != f_tex:
				ns.albedo_texture = f_tex
		else:
			sp.texture = f_tex
	elif f_idx < clip.frames.size() and sp.hframes * sp.vframes > 1:
		sp.frame = clip.frames[f_idx]

	var tr: Dictionary = clip.get_frame_transform(f_idx)
	var tgt_off: Vector2 = tr["offset"] as Vector2
	var tgt_scale: Vector2 = tr["scale"] as Vector2
	var tgt_rot: float = float(tr["rotation_deg"])

	var dur: float = float(st["trans_dur"])
	var blend: float = 1.0
	if dur > 0.001:
		var u: float = clampf(float(st["trans_elapsed"]) / dur, 0.0, 1.0)
		var curve_nm: String = clip.ease_curve if clip.ease_curve != "" else default_ease_curve
		blend = PFSpriteClip.eval_curve(u, curve_nm)

	var cur_off: Vector2 = (st["from_off"] as Vector2).lerp(tgt_off, blend)
	var cur_scale: Vector2 = (st["from_scale"] as Vector2).lerp(tgt_scale, blend)
	var cur_rot: float = lerpf(float(st["from_rot_deg"]), tgt_rot, blend)
	st["cur_off"] = cur_off
	st["cur_scale"] = cur_scale
	st["cur_rot_deg"] = cur_rot

	var base_tf: Dictionary = _base_transforms.get(sp, {"pos": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0}) as Dictionary
	var mirror_off := Vector2(-cur_off.x if sp.flip_h else cur_off.x, cur_off.y)
	var mirror_rot: float = -cur_rot if sp.flip_h else cur_rot
	var final_pos: Vector2 = (base_tf["pos"] as Vector2) + mirror_off
	if snap_offsets_to_pixel:
		final_pos = PFGrid.snap_vec2(final_pos)
	sp.position = final_pos
	sp.scale = (base_tf["scale"] as Vector2) * cur_scale
	sp.rotation = float(base_tf["rot"]) + deg_to_rad(mirror_rot)

	if fire_events and f_idx != prev_f:
		for ev in clip.get_events_at(f_idx):
			frame_event.emit(layer_name, clip.clip_name, f_idx, String(ev))


func _sync_all_sockets() -> void:
	for sname in _socket_nodes.keys():
		var node: Node2D = _socket_nodes[sname] as Node2D
		if node == null or not is_instance_valid(node):
			continue
		var p: Dictionary = get_socket_pose(String(sname))
		if bool(p.get("valid", false)):
			node.position = p["position"] as Vector2
			node.rotation = deg_to_rad(float(p["rotation_deg"]))


func _draw() -> void:
	if not onion_skin_enabled:
		return
	var target_layer: String = onion_layer_name
	if not _layers.has(target_layer):
		var names: Array[String] = get_layer_names()
		if names.is_empty():
			return
		target_layer = names[0]

	var st: Dictionary = _layers[target_layer] as Dictionary
	var clip: PFSpriteClip = st["clip"] as PFSpriteClip
	var sp: Sprite2D = st["sprite"] as Sprite2D
	if clip == null or sp == null:
		return

	var fc: int = clip.get_frame_count()
	var cur_f: int = int(st["frame"])
	var base_tf: Dictionary = _base_transforms.get(sp, {"pos": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0}) as Dictionary

	for step_p in range(onion_prev_count, 0, -1):
		var idx_p: int = cur_f - step_p
		if idx_p < 0:
			if clip.loop:
				idx_p = (idx_p + fc * 4) % fc
			else:
				continue
		var col_p := Color(onion_prev_color.r, onion_prev_color.g, onion_prev_color.b, onion_prev_color.a / float(step_p))
		_draw_ghost_frame(clip, sp, base_tf, idx_p, col_p, Vector2(float(-step_p * 5), 0.0))

	for step_n in range(1, onion_next_count + 1):
		var idx_n: int = cur_f + step_n
		if idx_n >= fc:
			if clip.loop:
				idx_n = idx_n % fc
			else:
				continue
		var col_n := Color(onion_next_color.r, onion_next_color.g, onion_next_color.b, onion_next_color.a / float(step_n))
		_draw_ghost_frame(clip, sp, base_tf, idx_n, col_n, Vector2(float(step_n * 5), 0.0))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_ghost_frame(
	clip: PFSpriteClip,
	sp: Sprite2D,
	base_tf: Dictionary,
	f_idx: int,
	ghost_col: Color,
	onion_nudge: Vector2
) -> void:
	var tex: Texture2D = clip.get_frame_texture(f_idx)
	if tex == null:
		if sp is PFNormalSprite2D and (sp as PFNormalSprite2D).albedo_texture != null:
			tex = (sp as PFNormalSprite2D).albedo_texture
		else:
			tex = sp.texture
	if tex == null:
		return

	var tr: Dictionary = clip.get_frame_transform(f_idx)
	var off: Vector2 = tr["offset"] as Vector2
	var sc: Vector2 = tr["scale"] as Vector2
	var rot_deg: float = float(tr["rotation_deg"])
	var m_off := Vector2(-off.x if sp.flip_h else off.x, off.y)
	var m_rot: float = -rot_deg if sp.flip_h else rot_deg

	var world_pos: Vector2 = sp.get_parent().to_global((base_tf["pos"] as Vector2) + m_off + onion_nudge)
	var local_pos: Vector2 = PFGrid.snap_vec2(to_local(world_pos))
	var draw_sc := (base_tf["scale"] as Vector2) * sc
	if sp.flip_h:
		draw_sc.x = -absf(draw_sc.x)
	draw_set_transform(local_pos, deg_to_rad(m_rot), draw_sc)
	var tex_sz: Vector2 = tex.get_size()
	var orig: Vector2 = sp.offset - (tex_sz * 0.5 if sp.centered else Vector2.ZERO)
	draw_texture(tex, orig, ghost_col)
