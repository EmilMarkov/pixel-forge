@tool
class_name PFWorldRoomManager
extends Node2D
## Deterministic Room Loader & Transition Orchestrator (Pixel Forge World v2.1).
##
## Eliminates ad-hoc room switching bugs:
## - Loads `PFWorldData` and mounts rooms (either prebuilt `.tscn` or dynamic `PFWorldBuilder.build_room_node`);
## - Auto-wires every `Exit_*` `Area2D` in the active room with strict cooldown & transition locking (ZERO ping-pong loops!);
## - Enforces progression gates (`requires_ability` / `requires_flag`) via `PFWorldMapRuntime.can_use_exit()`;
## - Places the player on the exact target `Marker2D` spawn, sets facing, notifies `PFCombatComponent.notify_discontinuity()`,
##   and clamps the active `Camera2D` to the room's `camera_bounds`.

signal room_loaded(room_id: String, room_data: PFRoomData, room_node: Node2D, spawn_pos: Vector2, spawn_facing: String)
signal transition_started(from_room: String, to_room: String, to_spawn: String)
signal exit_blocked(exit_id: String, requires_ability: String, requires_flag: String)

@export var world_manifest_path: String = ""
@export var reentry_cooldown_sec: float = 0.35
@export var prefer_prebuilt_scenes: bool = true
@export var auto_clamp_camera_limits: bool = true

var world_runtime: PFWorldMapRuntime = null
var active_room_id: String = ""
var active_room_data: PFRoomData = null
var active_room_node: Node2D = null

var _player_node: Node2D = null
var _camera_node: Camera2D = null
var _is_transitioning: bool = false
var _cooldown_remaining: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if world_runtime == null:
		world_runtime = PFWorldMapRuntime.find(get_tree())
		if world_runtime == null:
			world_runtime = PFWorldMapRuntime.new()
			world_runtime.name = "WorldMapRuntime"
			add_child(world_runtime)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)
	if _player_node != null and is_instance_valid(_player_node) and world_runtime != null:
		world_runtime.update_player_world_pos(_player_node.global_position)


func bind_runtime(rt: PFWorldMapRuntime) -> void:
	world_runtime = rt


func bind_player(player: Node2D, camera: Camera2D = null) -> void:
	_player_node = player
	if camera != null:
		_camera_node = camera


func load_world_and_start(manifest_path: String = "", start_room_override: String = "", start_spawn_override: String = "") -> bool:
	var path: String = manifest_path if manifest_path != "" else world_manifest_path
	if path == "":
		return false
	world_manifest_path = path
	if world_runtime == null:
		world_runtime = PFWorldMapRuntime.new()
		world_runtime.name = "WorldMapRuntime"
		add_child(world_runtime)
	if not world_runtime.load_world(path):
		return false
	var target_room: String = start_room_override if start_room_override != "" else world_runtime.world_data.start_room_id
	var target_spawn: String = start_spawn_override if start_spawn_override != "" else world_runtime.world_data.start_spawn_id
	return transition_to(target_room, target_spawn, true)


func transition_to(room_id: String, spawn_id: String = "default", force: bool = false) -> bool:
	if world_runtime == null or world_runtime.world_data == null:
		return false
	if not force and (_is_transitioning or _cooldown_remaining > 0.0):
		return false
	var w: PFWorldData = world_runtime.world_data
	var rdata: PFRoomData = w.get_room(room_id)
	if rdata == null:
		push_error("PFWorldRoomManager: missing room_id '%s'" % room_id)
		return false

	_is_transitioning = true
	var prev_id: String = active_room_id
	transition_started.emit(prev_id, room_id, spawn_id)

	# Tear down previous room cleanly
	if active_room_node != null and is_instance_valid(active_room_node):
		active_room_node.queue_free()
		active_room_node = null

	# Instantiate prebuilt .tscn if available, otherwise compile dynamically from JSON
	var built: Node2D = null
	var re: Dictionary = w.get_room_entry(room_id)
	var spath: String = String(re.get("scene_path", rdata.scene_path))
	if prefer_prebuilt_scenes and spath != "" and ResourceLoader.exists(spath):
		var ps: PackedScene = ResourceLoader.load(spath) as PackedScene
		if ps != null:
			built = ps.instantiate() as Node2D
	if built == null:
		built = PFWorldBuilder.build_room_node(rdata, w.terrain_ruleset, w.biomes.get(rdata.biome, {}) as Dictionary)

	add_child(built)
	active_room_id = room_id
	active_room_data = rdata
	active_room_node = built
	world_runtime.enter_room(room_id)

	# Wire all Exit Area2Ds in the mounted room
	_connect_room_exits(built)

	# Resolve target spawn position & facing
	var sp_info: Dictionary = _resolve_spawn_world(built, rdata, spawn_id)
	var sp_pos: Vector2 = sp_info["pos"] as Vector2
	var sp_facing: String = String(sp_info["facing"])

	if _player_node != null and is_instance_valid(_player_node):
		_player_node.global_position = sp_pos
		if _player_node is CharacterBody2D:
			(_player_node as CharacterBody2D).velocity = Vector2.ZERO
		if _player_node.has_method("set_facing_direction"):
			_player_node.call("set_facing_direction", _facing_str_to_vec(sp_facing))
		for ch in _player_node.get_children():
			if ch is PFCombatComponent:
				(ch as PFCombatComponent).notify_discontinuity("room_transition")

	if auto_clamp_camera_limits:
		_apply_camera_bounds(rdata.camera_bounds)

	_cooldown_remaining = maxf(0.05, reentry_cooldown_sec)
	_is_transitioning = false
	room_loaded.emit(room_id, rdata, built, sp_pos, sp_facing)
	return true


func _connect_room_exits(room_node: Node) -> void:
	for ch in room_node.find_children("*", "Area2D", true, false):
		var area := ch as Area2D
		if area == null or not area.has_meta("to_room"):
			continue
		var cb: Callable = _on_exit_body_entered.bind(area)
		if not area.body_entered.is_connected(cb):
			area.body_entered.connect(cb)


func _on_exit_body_entered(body: Node, exit_area: Area2D) -> void:
	if _is_transitioning or _cooldown_remaining > 0.0:
		return
	if not _is_player_body(body):
		return
	var exit_dict := {
		"id": String(exit_area.get_meta("exit_id", "")),
		"to_room": String(exit_area.get_meta("to_room", "")),
		"to_spawn": String(exit_area.get_meta("to_spawn", "default")),
		"requires_ability": String(exit_area.get_meta("requires_ability", "")),
		"requires_flag": String(exit_area.get_meta("requires_flag", "")),
	}
	if world_runtime != null and not world_runtime.can_use_exit(exit_dict):
		exit_blocked.emit(String(exit_dict["id"]), String(exit_dict["requires_ability"]), String(exit_dict["requires_flag"]))
		return
	call_deferred("transition_to", String(exit_dict["to_room"]), String(exit_dict["to_spawn"]), false)


func _is_player_body(body: Node) -> bool:
	if body == null:
		return false
	if _player_node != null and is_instance_valid(_player_node):
		return body == _player_node
	return body.is_in_group(&"player") or body is PFTopDownController2D


func _resolve_spawn_world(room_node: Node2D, rdata: PFRoomData, spawn_id: String) -> Dictionary:
	var fallback_marker: Marker2D = null
	for m_v in room_node.find_children("Spawn_*", "Marker2D", true, false):
		var m := m_v as Marker2D
		if m == null:
			continue
		if fallback_marker == null:
			fallback_marker = m
		if String(m.get_meta("spawn_id", "")) == spawn_id:
			return {"pos": m.global_position, "facing": String(m.get_meta("facing", "right"))}
	if fallback_marker != null:
		return {"pos": fallback_marker.global_position, "facing": String(fallback_marker.get_meta("facing", "right"))}
	if not rdata.spawns.is_empty():
		var sp0: Dictionary = rdata.spawns[0]
		var ts: float = float(rdata.tile_size_px)
		return {
			"pos": Vector2((float(sp0.get("x", 2)) + 0.5) * ts, (float(sp0.get("y", 2)) + 0.5) * ts),
			"facing": String(sp0.get("facing", "right")),
		}
	return {"pos": Vector2(48.0, 48.0), "facing": "right"}


func _apply_camera_bounds(bounds: Rect2) -> void:
	var cam: Camera2D = _camera_node
	if (cam == null or not is_instance_valid(cam)) and is_inside_tree() and get_viewport() != null:
		cam = get_viewport().get_camera_2d()
	if cam == null or not is_instance_valid(cam):
		return
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		cam.limit_left = int(floorf(bounds.position.x))
		cam.limit_top = int(floorf(bounds.position.y))
		cam.limit_right = int(ceilf(bounds.end.x))
		cam.limit_bottom = int(ceilf(bounds.end.y))


static func _facing_str_to_vec(f: String) -> Vector2:
	match f.to_lower():
		"left": return Vector2.LEFT
		"up": return Vector2.UP
		"down": return Vector2.DOWN
		_: return Vector2.RIGHT
