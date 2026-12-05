@tool
class_name PFMinimapWidget
extends Control
## Crisp Pixel-Art In-Game Minimap HUD Widget (inspired by MetSys).
##
## Displays discovered rooms from `PFWorldMapRuntime`, color-coded by biome,
## with door notches, locked progression pips, and a live player cursor.

@export var runtime_path: NodePath = NodePath("")
@export var pixels_per_tile: float = 2.0
@export var reveal_all_rooms: bool = false
@export var bg_color: Color = Color(0.05, 0.07, 0.11, 0.86)
@export var border_color: Color = Color("#5a748c")
@export var active_room_border: Color = Color("#7cf0e4")
@export var player_dot_color: Color = Color("#fff4c4")
@export var locked_door_color: Color = Color("#f06c58")

var _runtime: PFWorldMapRuntime = null
var _pulse_t: float = 0.0


func _ready() -> void:
	clip_contents = true
	custom_minimum_size = Vector2(120, 72)
	if runtime_path != NodePath("") and has_node(runtime_path):
		_runtime = get_node(runtime_path) as PFWorldMapRuntime


func bind_runtime(rt: PFWorldMapRuntime) -> void:
	_runtime = rt
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_pulse_t += delta
	if _runtime == null or not is_instance_valid(_runtime):
		_runtime = PFWorldMapRuntime.find(get_tree())
	queue_redraw()


func _draw() -> void:
	if size.x < 4.0 or size.y < 4.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), bg_color, true)
	draw_rect(Rect2(Vector2.ZERO, size), border_color, false, 1.0)
	if _runtime == null or _runtime.world_data == null:
		return

	var w: PFWorldData = _runtime.world_data
	var cur_rect: Rect2i = w.get_room_world_rect(_runtime.current_room_id)
	var center_tile := Vector2(cur_rect.position) + Vector2(cur_rect.size) * 0.5
	var view_center: Vector2 = size * 0.5

	for re in w.room_entries:
		var rid: String = String(re["id"])
		if not reveal_all_rooms and not _runtime.is_room_visited(rid):
			continue
		var room: PFRoomData = w.get_room(rid)
		if room == null:
			continue
		var rrect: Rect2i = w.get_room_world_rect(rid)
		var pos_px: Vector2 = (Vector2(rrect.position) - center_tile) * pixels_per_tile + view_center
		var sz_px: Vector2 = Vector2(rrect.size) * pixels_per_tile
		var draw_r := Rect2(pos_px.round(), sz_px.round())
		if not draw_r.intersects(Rect2(Vector2.ONE, size - Vector2(2, 2))):
			continue

		var fill_c: Color = w.get_biome_color(room.biome)
		fill_c.a = 0.92 if rid == _runtime.current_room_id else 0.58
		draw_rect(draw_r, fill_c, true)
		var edge_c: Color = active_room_border if rid == _runtime.current_room_id else w.get_biome_accent(room.biome).darkened(0.35)
		draw_rect(draw_r, edge_c, false, 1.0)

		# Door pips
		for ex in room.exits:
			var ex_p := pos_px + Vector2(float(ex.get("x", 0)), float(ex.get("y", 0))) * pixels_per_tile
			var is_locked: bool = not _runtime.can_use_exit(ex)
			var pip_c: Color = locked_door_color if is_locked else Color("#dff6ff")
			draw_rect(Rect2(ex_p.round() - Vector2.ONE, Vector2(2.0, 2.0)), pip_c, true)

	# Player position dot inside current room
	if _runtime.current_room_id != "" and w.rooms.has(_runtime.current_room_id):
		var p_tile := Vector2(cur_rect.position + _runtime.player_tile_pos)
		var p_px: Vector2 = (p_tile - center_tile) * pixels_per_tile + view_center
		var pulse_r: float = 2.0 if fmod(_pulse_t, 0.7) < 0.4 else 1.5
		draw_rect(Rect2(p_px.round() - Vector2(pulse_r, pulse_r), Vector2(pulse_r * 2.0, pulse_r * 2.0)), player_dot_color, true)
