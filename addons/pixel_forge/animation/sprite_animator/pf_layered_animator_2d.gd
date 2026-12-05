@tool
class_name PFLayeredAnimator2D
extends Node2D
## Покадровый многослойный спрайтовый аниматор Pixel Forge v2.0 (Side-View & Top-Down 4/8-dir).
##
## Чистый, детерминированный, без скелетного скиннинга:
## - управляет одним или несколькими `Sprite2D` слоями (например, `body`, `weapon`, `overlay`, `fx`);
## - нативно поддерживает `SIDE_FLIP_H` (боковой вид), `FOUR_DIR` (down/up/left/right) и `EIGHT_DIR` (s/se/e/ne/n/nw/w/sw);
## - выдаёт lifecycle-сигналы с `instance_id` (`clip_started`, `clip_completed`, `clip_interrupted`) и покадровые события (`frame_event`, `categorized_event`);
## - вычисляет мировые позиции сокетов (`get_socket_world`) и активные хитбоксы (`get_active_hitboxes`) с учётом направления взгляда;
## - загружает листы и метаданные напрямую из `tools/pixel_kit/` через `load_from_strip_json()`.

signal frame_event(layer_name: String, clip_name: String, frame_idx: int, event_name: String)
signal categorized_event(event_info: Dictionary)
signal clip_finished(layer_name: String, clip_name: String)
signal clip_started(layer_name: String, clip_name: String, instance_id: int)
signal clip_interrupted(layer_name: String, clip_name: String, instance_id: int, reason: String)
signal clip_completed(layer_name: String, clip_name: String, instance_id: int)

enum DirectionMode {
	SIDE_FLIP_H = 0,
	FOUR_DIR = 1,
	EIGHT_DIR = 2,
}

enum InstanceState {
	UNKNOWN,
	PLAYING,
	COMPLETED,
	INTERRUPTED,
	CANCELLED,
	STOPPED,
}

const INSTANCE_STATE_NAMES: PackedStringArray = [
	"UNKNOWN", "PLAYING", "COMPLETED", "INTERRUPTED", "CANCELLED", "STOPPED",
]

@export_enum("custom", "action_hero", "pixel_boss", "stealth_ninja", "npc_idle_loop") var preset_name: String = "action_hero":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFAnimatorPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_group("Projection & Direction")
@export var direction_mode: DirectionMode = DirectionMode.SIDE_FLIP_H
@export var default_layer_name: String = "base"
@export var target_sprite_path: NodePath = NodePath("")

@export_group("Transitions & Timing")
@export_range(0.0, 0.5, 0.02) var default_transition_sec: float = 0.08
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var default_ease_curve: String = "stepped"
@export var snap_offsets_to_pixel: bool = true
@export_range(-1.0, 60.0, 1.0) var global_fps_override: float = -1.0
@export var manual_pipeline_mode: bool = false

@export_group("Onion Skin Debug")
@export var onion_skin_enabled: bool = false:
	set(v):
		onion_skin_enabled = v
		queue_redraw()
@export var onion_layer_name: String = "base":
	set(v):
		onion_layer_name = v
		queue_redraw()
@export_range(1, 3, 1) var onion_prev_count: int = 2
@export_range(0, 3, 1) var onion_next_count: int = 1
@export var onion_prev_color: Color = Color(0.28, 0.88, 1.0, 0.48)
@export var onion_next_color: Color = Color(1.0, 0.36, 0.80, 0.44)

@export var clips: Array[PFSpriteClip] = []

var _clip_map: Dictionary = {}        # clip_name -> PFSpriteClip
var _layers: Dictionary = {}          # layer_name -> Dictionary state
var _layer_order: Array[String] = []
var _socket_nodes: Dictionary = {}    # socket_name -> Node2D
var _facing_dir: Vector2 = Vector2.RIGHT
var _paused: bool = false
var _applying_preset: bool = false
var _preset_applied: bool = false
var _next_instance_id: int = 1
var _instance_records: Dictionary = {}
var _loaded_sprite_frames: SpriteFrames = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFAnimatorPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	for c in clips:
		if c != null:
			_clip_map[c.clip_name] = c
	_auto_bind_default_sprite()


func _auto_bind_default_sprite() -> void:
	if _layers.has(default_layer_name):
		return
	var sp: Sprite2D = null
	if target_sprite_path != NodePath("") and has_node(target_sprite_path):
		sp = get_node(target_sprite_path) as Sprite2D
	if sp == null:
		for ch in get_children():
			if ch is Sprite2D:
				sp = ch as Sprite2D
				break
	if sp == null and get_parent() != null:
		for sib in get_parent().get_children():
			if sib is Sprite2D:
				sp = sib as Sprite2D
				break
	if sp != null:
		add_layer(default_layer_name, sp, 0)


func register_clip(clip: PFSpriteClip) -> void:
	if clip == null or clip.clip_name == "":
		return
	_clip_map[clip.clip_name] = clip
	if not clips.has(clip):
		clips.append(clip)


func get_clip(clip_name: String) -> PFSpriteClip:
	return _clip_map.get(clip_name, null) as PFSpriteClip


func get_clip_names() -> Array[String]:
	var out: Array[String] = []
	for k in _clip_map.keys():
		out.append(String(k))
	out.sort()
	return out


func has_clip(clip_name: String) -> bool:
	return _clip_map.has(clip_name)


func load_from_strip_json(json_path: String) -> Dictionary:
	var loaded: Dictionary = PFSpriteClip.load_sheet_json(json_path)
	var cmap: Dictionary = loaded.get("clips", {}) as Dictionary
	for cname in cmap.keys():
		register_clip(cmap[cname] as PFSpriteClip)
	_loaded_sprite_frames = loaded.get("sprite_frames", null) as SpriteFrames
	var meta: Dictionary = loaded.get("meta", {}) as Dictionary
	var proj: String = String(meta.get("projection", ""))
	if proj == "topdown_4dir":
		direction_mode = DirectionMode.FOUR_DIR
	elif proj == "topdown_8dir":
		direction_mode = DirectionMode.EIGHT_DIR
	elif proj == "side_view":
		direction_mode = DirectionMode.SIDE_FLIP_H
	return loaded


func get_loaded_sprite_frames() -> SpriteFrames:
	return _loaded_sprite_frames


func add_layer(layer_name: String, target_sprite: Sprite2D = null, priority: int = 0) -> void:
	if layer_name == "":
		return
	var base_pos: Vector2 = target_sprite.position if target_sprite != null else Vector2.ZERO
	var base_scale: Vector2 = target_sprite.scale if target_sprite != null else Vector2.ONE
	var base_rot: float = target_sprite.rotation if target_sprite != null else 0.0
	_layers[layer_name] = {
		"name": layer_name,
		"sprite": target_sprite,
		"priority": priority,
		"base_pos": base_pos,
		"base_scale": base_scale,
		"base_rot": base_rot,
		"clip": null,
		"clip_name": "",
		"instance_id": 0,
		"frame_idx": 0,
		"frame_elapsed": 0.0,
		"speed_scale": 1.0,
		"weight": 1.0,
		"playing": false,
		"oneshot": false,
		"return_clip": "",
		"fired_frame": -1,
	}
	if not _layer_order.has(layer_name):
		_layer_order.append(layer_name)
	_layer_order.sort_custom(func(a: String, b: String) -> bool:
		return int((_layers[a] as Dictionary)["priority"]) < int((_layers[b] as Dictionary)["priority"])
	)


func bind_socket_node(socket_name: String, node: Node2D) -> void:
	if socket_name != "" and node != null:
		_socket_nodes[socket_name] = node


func set_facing_direction(dir: Vector2) -> void:
	if dir.length_squared() < 0.0001:
		return
	_facing_dir = dir.normalized()
	_refresh_all_layers_visuals()


func set_facing_left(left: bool) -> void:
	_facing_dir = Vector2.LEFT if left else Vector2.RIGHT
	_refresh_all_layers_visuals()


func get_facing_direction() -> Vector2:
	return _facing_dir


func get_facing_sign() -> float:
	return -1.0 if _facing_dir.x < -0.05 else 1.0


func get_direction_key() -> String:
	match direction_mode:
		DirectionMode.SIDE_FLIP_H:
			return "left" if _facing_dir.x < -0.05 else "right"
		DirectionMode.FOUR_DIR:
			if absf(_facing_dir.x) >= absf(_facing_dir.y):
				return "left" if _facing_dir.x < 0.0 else "right"
			return "up" if _facing_dir.y < 0.0 else "down"
		DirectionMode.EIGHT_DIR:
			var ang: float = fposmod(rad_to_deg(_facing_dir.angle()) + 360.0, 360.0)
			# 0° = East (right), 90° = South (down), 180° = West (left), 270° = North (up)
			var sector: int = int(floorf((ang + 22.5) / 45.0)) % 8
			const NAMES_8 := ["e", "se", "s", "sw", "w", "nw", "n", "ne"]
			return NAMES_8[sector]
	return "right"


func play(clip_name: String, layer_name: String = "", speed_scale: float = 1.0, restart_if_same: bool = false) -> int:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	_ensure_layer_exists(lname)
	var clip: PFSpriteClip = _clip_map.get(clip_name, null) as PFSpriteClip
	if clip == null:
		return 0
	var st: Dictionary = _layers[lname] as Dictionary
	if not restart_if_same and bool(st["playing"]) and String(st["clip_name"]) == clip_name and not bool(st["oneshot"]):
		st["speed_scale"] = speed_scale
		return int(st["instance_id"])

	var prev_iid: int = int(st["instance_id"])
	if prev_iid > 0 and bool(st["playing"]):
		_finish_instance(prev_iid, lname, String(st["clip_name"]), InstanceState.INTERRUPTED, "replaced_by:" + clip_name)

	var iid: int = _alloc_instance(lname, clip_name)
	st["clip"] = clip
	st["clip_name"] = clip_name
	st["instance_id"] = iid
	st["frame_idx"] = 0
	st["frame_elapsed"] = 0.0
	st["speed_scale"] = speed_scale
	st["playing"] = true
	st["oneshot"] = not clip.loop
	st["fired_frame"] = -1
	_apply_layer_frame(st)
	_emit_events_for_current_frame(st)
	clip_started.emit(lname, clip_name, iid)
	return iid


func play_oneshot(clip_name: String, layer_name: String = "", speed_scale: float = 1.0, return_clip: String = "") -> int:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	_ensure_layer_exists(lname)
	var st: Dictionary = _layers[lname] as Dictionary
	var prev_clip: String = return_clip if return_clip != "" else (String(st["clip_name"]) if not bool(st["oneshot"]) else String(st["return_clip"]))
	var iid: int = play(clip_name, lname, speed_scale, true)
	if iid > 0:
		st["oneshot"] = true
		st["return_clip"] = prev_clip
	return iid


func stop_layer(layer_name: String = "", reason: String = "stopped") -> bool:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return false
	var st: Dictionary = _layers[lname] as Dictionary
	var iid: int = int(st["instance_id"])
	if iid > 0 and bool(st["playing"]):
		_finish_instance(iid, lname, String(st["clip_name"]), InstanceState.STOPPED, reason)
	st["playing"] = false
	return true


func stop_instance(instance_id: int, layer_name: String = "", reason: String = "cancelled") -> bool:
	var targets: Array[String] = [layer_name] if (layer_name != "" and _layers.has(layer_name)) else _layer_order
	for ln in targets:
		var st: Dictionary = _layers[ln] as Dictionary
		if int(st["instance_id"]) == instance_id and bool(st["playing"]):
			_finish_instance(instance_id, ln, String(st["clip_name"]), InstanceState.CANCELLED, reason)
			st["playing"] = false
			var ret: String = String(st.get("return_clip", ""))
			if ret != "" and _clip_map.has(ret):
				st["return_clip"] = ""
				play(ret, ln, 1.0, true)
			return true
	return false


func set_layer_speed(layer_name: String, speed_scale: float) -> bool:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return false
	(_layers[lname] as Dictionary)["speed_scale"] = maxf(0.0, speed_scale)
	return true


func set_layer_weight(layer_name: String, weight: float) -> bool:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return false
	(_layers[lname] as Dictionary)["weight"] = clampf(weight, 0.0, 1.0)
	return true


func is_instance_active(instance_id: int) -> bool:
	var rec: Dictionary = _instance_records.get(instance_id, {}) as Dictionary
	return int(rec.get("state", InstanceState.UNKNOWN)) == InstanceState.PLAYING


func get_instance_state(instance_id: int) -> Dictionary:
	if not _instance_records.has(instance_id):
		return {
			"valid": false, "exists": false, "instance_id": instance_id,
			"state_name": "UNKNOWN", "is_active": false, "is_completed": false,
			"is_cancelled": false, "is_terminated": true,
		}
	var rec: Dictionary = _instance_records[instance_id] as Dictionary
	var st_i: int = int(rec.get("state", InstanceState.UNKNOWN))
	return {
		"valid": true,
		"exists": true,
		"instance_id": instance_id,
		"layer_name": String(rec.get("layer", "")),
		"clip_name": String(rec.get("clip", "")),
		"state": st_i,
		"state_name": INSTANCE_STATE_NAMES[clampi(st_i, 0, INSTANCE_STATE_NAMES.size() - 1)],
		"is_active": st_i == InstanceState.PLAYING,
		"is_completed": st_i == InstanceState.COMPLETED,
		"is_cancelled": st_i == InstanceState.CANCELLED or st_i == InstanceState.INTERRUPTED,
		"is_terminated": st_i != InstanceState.PLAYING,
	}


func get_active_clip_name(layer_name: String = "") -> String:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return ""
	return String((_layers[lname] as Dictionary).get("clip_name", ""))


func get_current_clip_name(layer_name: String = "") -> String:
	return get_active_clip_name(layer_name)


func get_active_frame_index(layer_name: String = "") -> int:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return 0
	return int((_layers[lname] as Dictionary).get("frame_idx", 0))


func get_current_frame(layer_name: String = "") -> int:
	return get_active_frame_index(layer_name)


func is_facing_left() -> bool:
	return get_facing_sign() < 0.0


func get_active_sprite(layer_name: String = "") -> Sprite2D:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return null
	return (_layers[lname] as Dictionary).get("sprite", null) as Sprite2D


func has_socket(socket_name: String, layer_name: String = "") -> bool:
	return bool(get_socket_world(socket_name, layer_name).get("found", false))


func get_socket_world_pos(socket_name: String, layer_name: String = "") -> Vector2:
	return get_socket_world(socket_name, layer_name).get("world_pos", global_position) as Vector2


func get_socket_world(socket_name: String, layer_name: String = "") -> Dictionary:
	if _socket_nodes.has(socket_name):
		var sn: Node2D = _socket_nodes[socket_name] as Node2D
		if sn != null and is_instance_valid(sn):
			return {"found": true, "world_pos": sn.global_position, "rotation_deg": rad_to_deg(sn.global_rotation), "source": "socket_node"}
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if _layers.has(lname):
		var st: Dictionary = _layers[lname] as Dictionary
		var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
		if clip != null:
			var fi: int = int(st["frame_idx"])
			var dkey: String = get_direction_key()
			var sp: Vector3 = clip.get_socket_pose(socket_name, fi, dkey)
			if sp != Vector3.ZERO:
				var loc := Vector2(sp.x, sp.y)
				if direction_mode == DirectionMode.SIDE_FLIP_H and get_facing_sign() < 0.0:
					loc.x = -loc.x
				return {"found": true, "world_pos": to_global(loc), "rotation_deg": sp.z, "source": "clip_socket"}
	return {"found": false, "world_pos": global_position, "rotation_deg": 0.0, "source": "fallback_origin"}


func get_active_hitboxes(layer_name: String = "") -> Array:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	if not _layers.has(lname):
		return []
	var st: Dictionary = _layers[lname] as Dictionary
	var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
	if clip == null:
		return []
	return clip.get_hitboxes_at(int(st["frame_idx"]))


func get_final_snapshot(layer_name: String = "") -> Dictionary:
	var lname: String = layer_name if layer_name != "" else default_layer_name
	var st: Dictionary = _layers.get(lname, {}) as Dictionary
	return {
		"layer": lname,
		"active_clip": String(st.get("clip_name", "")),
		"frame_index": int(st.get("frame_idx", 0)),
		"direction_key": get_direction_key(),
		"facing_direction": _facing_dir,
		"instance_id": int(st.get("instance_id", 0)),
		"playing": bool(st.get("playing", false)),
	}


func set_paused(p: bool) -> void:
	_paused = p


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or manual_pipeline_mode or _paused:
		return
	step(clampf(delta, 0.0, 0.05))


func step(dt: float) -> void:
	if dt <= 0.0 or _paused:
		return
	var dkey: String = get_direction_key()
	for lname in _layer_order:
		var st: Dictionary = _layers[lname] as Dictionary
		if not bool(st["playing"]):
			continue
		var clip: PFSpriteClip = st["clip"] as PFSpriteClip
		if clip == null:
			continue
		var count: int = clip.get_frame_count(dkey)
		var speed: float = maxf(0.0, float(st["speed_scale"]))
		if speed <= 0.0001:
			continue
		var fi: int = int(st["frame_idx"])
		var fdur: float = (1.0 / global_fps_override) if global_fps_override > 0.0 else clip.get_frame_duration_sec(fi)
		st["frame_elapsed"] = float(st["frame_elapsed"]) + dt * speed

		while float(st["frame_elapsed"]) >= fdur and bool(st["playing"]):
			st["frame_elapsed"] = float(st["frame_elapsed"]) - fdur
			fi += 1
			if fi >= count:
				if clip.loop and not bool(st["oneshot"]):
					fi = 0
					st["frame_idx"] = fi
					st["fired_frame"] = -1
					_apply_layer_frame(st)
					_emit_events_for_current_frame(st)
				else:
					fi = count - 1
					st["frame_idx"] = fi
					st["playing"] = false
					var iid: int = int(st["instance_id"])
					var cname: String = String(st["clip_name"])
					_finish_instance(iid, lname, cname, InstanceState.COMPLETED, "completed")
					clip_finished.emit(lname, cname)
					var ret: String = String(st.get("return_clip", ""))
					if ret != "" and _clip_map.has(ret):
						st["return_clip"] = ""
						play(ret, lname, 1.0, true)
					break
			else:
				st["frame_idx"] = fi
				_apply_layer_frame(st)
				_emit_events_for_current_frame(st)
			fdur = (1.0 / global_fps_override) if global_fps_override > 0.0 else clip.get_frame_duration_sec(fi)

	_sync_socket_nodes()
	if onion_skin_enabled:
		queue_redraw()


func _ensure_layer_exists(layer_name: String) -> void:
	if _layers.has(layer_name):
		return
	_auto_bind_default_sprite()
	if not _layers.has(layer_name):
		add_layer(layer_name, null, _layers.size())


func _alloc_instance(layer_name: String, clip_name: String) -> int:
	var iid: int = _next_instance_id
	_next_instance_id += 1
	_instance_records[iid] = {"layer": layer_name, "clip": clip_name, "state": InstanceState.PLAYING}
	if _instance_records.size() > 256:
		var oldest_k: int = int(_instance_records.keys()[0])
		_instance_records.erase(oldest_k)
	return iid


func _finish_instance(iid: int, layer_name: String, clip_name: String, final_state: InstanceState, reason: String) -> void:
	if _instance_records.has(iid):
		(_instance_records[iid] as Dictionary)["state"] = final_state
	if final_state == InstanceState.COMPLETED:
		clip_completed.emit(layer_name, clip_name, iid)
	else:
		clip_interrupted.emit(layer_name, clip_name, iid, reason)


func _refresh_all_layers_visuals() -> void:
	for lname in _layer_order:
		_apply_layer_frame(_layers[lname] as Dictionary)
	_sync_socket_nodes()


func _apply_layer_frame(st: Dictionary) -> void:
	var sp: Sprite2D = st.get("sprite", null) as Sprite2D
	var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
	if sp == null or not is_instance_valid(sp) or clip == null:
		return
	var fi: int = int(st["frame_idx"])
	var dkey: String = get_direction_key()
	var res: Dictionary = clip.resolve_direction_textures(dkey)
	var arr: Array = res.get("textures", []) as Array
	var mirror_x: bool = bool(res.get("mirror_x", false))
	if direction_mode == DirectionMode.SIDE_FLIP_H:
		mirror_x = get_facing_sign() < 0.0

	if not arr.is_empty():
		var tex: Texture2D = arr[clampi(fi, 0, arr.size() - 1)] as Texture2D
		if tex != null:
			sp.texture = tex
			if clip.origin_px != Vector2.ZERO:
				var fsz: Vector2 = tex.get_size()
				sp.centered = false
				sp.offset = Vector2(-(fsz.x - clip.origin_px.x), -clip.origin_px.y) if mirror_x else Vector2(-clip.origin_px.x, -clip.origin_px.y)
	sp.flip_h = mirror_x

	var xf: Dictionary = clip.get_frame_transform(fi)
	var off: Vector2 = xf["offset"] as Vector2
	if mirror_x:
		off.x = -off.x
	var target_pos: Vector2 = (st["base_pos"] as Vector2) + off
	sp.position = PFGrid.snap_vec2(target_pos) if snap_offsets_to_pixel else target_pos
	sp.scale = (st["base_scale"] as Vector2) * (xf["scale"] as Vector2)
	sp.rotation = float(st["base_rot"]) + deg_to_rad(float(xf["rotation_deg"]) * (-1.0 if mirror_x else 1.0))


func _emit_events_for_current_frame(st: Dictionary) -> void:
	var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
	if clip == null:
		return
	var fi: int = int(st["frame_idx"])
	if int(st["fired_frame"]) == fi:
		return
	st["fired_frame"] = fi
	var evs: Array = clip.get_events_at(fi)
	var lname: String = String(st["name"])
	var cname: String = String(st["clip_name"])
	var iid: int = int(st["instance_id"])
	for ev in evs:
		var ev_name: String = String(ev) if not (ev is Dictionary) else String((ev as Dictionary).get("name", ""))
		var payload: Dictionary = (ev as Dictionary).duplicate(true) if ev is Dictionary else {}
		payload["event_name"] = ev_name
		payload["name"] = ev_name
		payload["layer"] = lname
		payload["clip"] = cname
		payload["frame_index"] = fi
		payload["instance_id"] = iid
		payload["direction_key"] = get_direction_key()
		payload["world_pos"] = global_position
		frame_event.emit(lname, cname, fi, ev_name)
		categorized_event.emit(payload)


func _sync_socket_nodes() -> void:
	if _socket_nodes.is_empty():
		return
	for sname in _socket_nodes.keys():
		var n: Node2D = _socket_nodes[sname] as Node2D
		if n == null or not is_instance_valid(n):
			continue
		var info: Dictionary = get_socket_world(String(sname))
		if bool(info.get("found", false)):
			n.global_position = info["world_pos"] as Vector2
			n.rotation = deg_to_rad(float(info.get("rotation_deg", 0.0)))


func _draw() -> void:
	if not onion_skin_enabled or not _layers.has(onion_layer_name):
		return
	var st: Dictionary = _layers[onion_layer_name] as Dictionary
	var clip: PFSpriteClip = st.get("clip", null) as PFSpriteClip
	if clip == null:
		return
	var dkey: String = get_direction_key()
	var res: Dictionary = clip.resolve_direction_textures(dkey)
	var arr: Array = res.get("textures", []) as Array
	if arr.is_empty():
		return
	var fi: int = int(st["frame_idx"])
	var cnt: int = arr.size()
	for k in range(1, onion_prev_count + 1):
		var pi: int = (fi - k + cnt) % cnt if clip.loop else maxi(0, fi - k)
		var tex: Texture2D = arr[pi] as Texture2D
		if tex != null:
			var c := onion_prev_color
			c.a *= 1.0 / float(k)
			draw_texture(tex, -clip.origin_px, c)
	for k in range(1, onion_next_count + 1):
		var ni: int = (fi + k) % cnt if clip.loop else mini(cnt - 1, fi + k)
		var tex2: Texture2D = arr[ni] as Texture2D
		if tex2 != null:
			var c2 := onion_next_color
			c2.a *= 1.0 / float(k)
			draw_texture(tex2, -clip.origin_px, c2)
