@tool
class_name PFWorldMapRuntime
extends Node
## In-Game World State, Room Discovery & Progression Tracker (inspired by MetSys).
##
## Tracks visited rooms, discovered tile chunks, unlocked abilities & story flags,
## and evaluates exit lock conditions (`requires_ability` / `requires_flag`).
## Designed to feed `PFMinimapWidget` and save-game serialization seamlessly.

signal room_entered(room_id: String, first_visit: bool)
signal ability_unlocked(ability_id: String)
signal world_flag_changed(flag_key: String, value: Variant)

@export var world_manifest_path: String = ""

var world_data: PFWorldData = null
var current_room_id: String = ""
var player_tile_pos: Vector2i = Vector2i.ZERO

var visited_rooms: Dictionary = {}       # room_id -> true
var unlocked_abilities: Dictionary = {}  # ability_id -> true
var world_flags: Dictionary = {}         # flag_key -> Variant


func _ready() -> void:
	add_to_group(&"pf_world_map_runtime")
	if world_manifest_path != "" and not Engine.is_editor_hint():
		load_world(world_manifest_path)


static func find(tree: SceneTree) -> PFWorldMapRuntime:
	if tree == null:
		return null
	var nodes: Array[Node] = tree.get_nodes_in_group(&"pf_world_map_runtime")
	return nodes[0] as PFWorldMapRuntime if not nodes.is_empty() else null


func load_world(manifest_path: String) -> bool:
	world_manifest_path = manifest_path
	world_data = PFWorldData.load_from_json(manifest_path)
	if world_data == null:
		return false
	for fk in world_data.global_flags.keys():
		if not world_flags.has(fk):
			world_flags[fk] = world_data.global_flags[fk]
	if current_room_id == "" and world_data.start_room_id != "":
		enter_room(world_data.start_room_id)
	return true


func enter_room(room_id: String) -> void:
	if room_id == "":
		return
	var first: bool = not visited_rooms.has(room_id)
	visited_rooms[room_id] = true
	current_room_id = room_id
	room_entered.emit(room_id, first)


func is_room_visited(room_id: String) -> bool:
	return visited_rooms.has(room_id)


func unlock_ability(ability_id: String) -> void:
	if ability_id == "" or unlocked_abilities.has(ability_id):
		return
	unlocked_abilities[ability_id] = true
	ability_unlocked.emit(ability_id)


func has_ability(ability_id: String) -> bool:
	return unlocked_abilities.has(ability_id)


func set_flag(flag_key: String, value: Variant = true) -> void:
	world_flags[flag_key] = value
	world_flag_changed.emit(flag_key, value)


func get_flag(flag_key: String, default_val: Variant = false) -> Variant:
	return world_flags.get(flag_key, default_val)


func can_use_exit(exit_dict: Dictionary) -> bool:
	var req_ab: String = String(exit_dict.get("requires_ability", ""))
	if req_ab != "" and not has_ability(req_ab):
		return false
	var req_fl: String = String(exit_dict.get("requires_flag", ""))
	if req_fl != "" and not bool(get_flag(req_fl, false)):
		return false
	return true


func update_player_world_pos(pixel_pos: Vector2) -> void:
	var ts: float = float(world_data.tile_size_px) if world_data != null else 16.0
	player_tile_pos = Vector2i(int(floorf(pixel_pos.x / maxf(1.0, ts))), int(floorf(pixel_pos.y / maxf(1.0, ts))))


func get_completion_ratio() -> float:
	if world_data == null or world_data.rooms.is_empty():
		return 0.0
	return float(visited_rooms.size()) / float(world_data.rooms.size())


func serialize_state() -> Dictionary:
	return {
		"current_room_id": current_room_id,
		"visited_rooms": visited_rooms.keys(),
		"unlocked_abilities": unlocked_abilities.keys(),
		"world_flags": world_flags.duplicate(true),
	}


func deserialize_state(data: Dictionary) -> void:
	visited_rooms.clear()
	unlocked_abilities.clear()
	world_flags.clear()
	for r in (data.get("visited_rooms", []) as Array):
		visited_rooms[String(r)] = true
	for a in (data.get("unlocked_abilities", []) as Array):
		unlocked_abilities[String(a)] = true
	if data.get("world_flags", {}) is Dictionary:
		world_flags = (data["world_flags"] as Dictionary).duplicate(true)
	current_room_id = String(data.get("current_room_id", current_room_id))
