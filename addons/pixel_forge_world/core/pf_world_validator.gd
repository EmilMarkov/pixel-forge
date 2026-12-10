@tool
class_name PFWorldValidator
extends RefCounted
## Automated World & Room QA Validator (Pixel Forge World v2.0).
##
## Audits interconnected worlds and individual rooms for both Side-View and Top-Down 2D:
## - Missing room files or missing start_room_id
## - Overlapping room rects on the world map layout
## - Broken exits (`to_room` missing, `to_spawn` missing, out-of-bounds exit rects)
## - Missing reciprocal exits (warning for non-one-way doors)
## - Floating floor entities in `side_view` rooms (entity has `grounded: true` with no solid/oneway beneath)
## - Orphan switch/gate channels (`source` or `target` entity not found)
## - World-level BFS reachability (both ungated and progression-gated)
## - Room-level internal walkability BFS (4-way floor walkability in `top_down`, jump-arc reachability in `side_view`)

const MAX_SIDEVIEW_JUMP_H := 4
const MAX_SIDEVIEW_JUMP_W := 6


static func validate_world(world: PFWorldData) -> Dictionary:
	var errors: Array[Dictionary] = []
	var warnings: Array[Dictionary] = []
	var per_room: Dictionary = {}

	if world == null:
		errors.append(_issue("ERROR", "", "World manifest is null"))
		return {"ok": false, "errors": errors, "warnings": warnings, "per_room": per_room, "stats": {}}

	# 1. Room presence & manifest sanity
	if world.room_entries.is_empty():
		errors.append(_issue("ERROR", "", "World has no room entries"))
	if world.start_room_id == "" or not world.rooms.has(world.start_room_id):
		errors.append(_issue("ERROR", world.start_room_id, "start_room_id '%s' does not match any loaded room" % world.start_room_id))

	var loaded_ids: Array[String] = []
	for re in world.room_entries:
		var rid: String = String(re.get("id", ""))
		if rid == "":
			errors.append(_issue("ERROR", "", "Room entry with empty id"))
			continue
		if not world.rooms.has(rid):
			errors.append(_issue("ERROR", rid, "Room JSON file missing or invalid: '%s'" % String(re.get("file", ""))))
			continue
		loaded_ids.append(rid)
		per_room[rid] = {"errors": [], "warnings": []}

	# 2. Overlapping room rectangles on the world canvas (ERROR — breaks Metroidvania spatial map!)
	for i in loaded_ids.size():
		var a_id: String = loaded_ids[i]
		var a_rect: Rect2i = world.get_room_world_rect(a_id)
		for j in range(i + 1, loaded_ids.size()):
			var b_id: String = loaded_ids[j]
			var b_rect: Rect2i = world.get_room_world_rect(b_id)
			if a_rect.intersects(b_rect):
				var msg: String = "World layout overlap between '%s' and '%s'" % [a_id, b_id]
				errors.append(_issue("ERROR", a_id, msg))
				(per_room[a_id]["errors"] as Array).append(msg)
				(per_room[b_id]["errors"] as Array).append(msg)

	# 3. Per-room validation (spawns, exits, entities, channels, internal reachability)
	var total_exits: int = 0
	var gated_exits: int = 0
	var total_entities: int = 0

	for rid in loaded_ids:
		var room: PFRoomData = world.get_room(rid)
		if room == null:
			continue
		total_exits += room.exits.size()
		total_entities += room.entities.size()

		if room.spawns.is_empty():
			_add_room_issue(warnings, per_room, "WARNING", rid, "Room has no spawn points")
		for sp in room.spawns:
			var sx: int = int(sp.get("x", -1))
			var sy: int = int(sp.get("y", -1))
			var sp_id: String = String(sp.get("id", ""))
			if sx < 0 or sy < 0 or sx >= room.grid_w or sy >= room.grid_h:
				_add_room_issue(errors, per_room, "ERROR", rid, "Spawn '%s' is out of room bounds (%d,%d)" % [sp_id, sx, sy])
			elif room.is_solid_at(sx, sy):
				_add_room_issue(errors, per_room, "ERROR", rid, "Spawn '%s' is embedded inside a solid tile (%d,%d)" % [sp_id, sx, sy])
			# Ping-pong trap check: spawn MUST NOT overlap any exit trigger!
			for ex_chk in room.exits:
				var ex_rx: int = int(ex_chk.get("x", 0))
				var ex_ry: int = int(ex_chk.get("y", 0))
				var ex_rw: int = maxi(1, int(ex_chk.get("w", 1)))
				var ex_rh: int = maxi(1, int(ex_chk.get("h", 1)))
				if sx >= ex_rx and sx < ex_rx + ex_rw and sy >= ex_ry and sy < ex_ry + ex_rh:
					_add_room_issue(errors, per_room, "ERROR", rid, "Ping-pong trap: spawn '%s' (%d,%d) overlaps exit '%s'" % [sp_id, sx, sy, String(ex_chk.get("id", ""))])

		for ex in room.exits:
			var ex_id: String = String(ex.get("id", "exit"))
			var to_r: String = String(ex.get("to_room", ""))
			var to_s: String = String(ex.get("to_spawn", ""))
			if String(ex.get("requires_ability", "")) != "" or String(ex.get("requires_flag", "")) != "":
				gated_exits += 1
			var ex_x: int = int(ex.get("x", 0))
			var ex_y: int = int(ex.get("y", 0))
			var ex_w: int = maxi(1, int(ex.get("w", 1)))
			var ex_h: int = maxi(1, int(ex.get("h", 1)))
			if ex_x < 0 or ex_y < 0 or ex_x >= room.grid_w or ex_y >= room.grid_h:
				_add_room_issue(errors, per_room, "ERROR", rid, "Exit '%s' lies outside room bounds" % ex_id)
			else:
				# Doorway clearance check: exit rect MUST NOT be blocked by solid tiles!
				var blocked_cnt: int = 0
				for ty in range(ex_y, mini(room.grid_h, ex_y + ex_h)):
					for tx in range(ex_x, mini(room.grid_w, ex_x + ex_w)):
						if room.is_solid_at(tx, ty):
							blocked_cnt += 1
				if blocked_cnt > 0:
					_add_room_issue(errors, per_room, "ERROR", rid, "Exit '%s' doorway has %d solid blocking tile(s)" % [ex_id, blocked_cnt])
				# Side-view horizontal doorway landing pad check
				if room.projection == "side_view" and (ex_x == 0 or ex_x + ex_w >= room.grid_w):
					var floor_y: int = ex_y + ex_h
					if floor_y < room.grid_h and not room.is_solid_at(ex_x, floor_y) and not room.is_oneway_at(ex_x, floor_y):
						_add_room_issue(warnings, per_room, "WARNING", rid, "Side-View exit '%s' has no landing floor directly beneath (y=%d)" % [ex_id, floor_y])
			if to_r == "" or not world.rooms.has(to_r):
				_add_room_issue(errors, per_room, "ERROR", rid, "Exit '%s' targets missing room '%s'" % [ex_id, to_r])
			else:
				var target_room: PFRoomData = world.get_room(to_r)
				if to_s != "" and target_room.find_spawn(to_s).is_empty():
					_add_room_issue(errors, per_room, "ERROR", rid, "Exit '%s' targets missing spawn '%s' in room '%s'" % [ex_id, to_s, to_r])
				if not bool(ex.get("one_way", false)):
					var has_back: bool = false
					for rev in target_room.exits:
						if String(rev.get("to_room", "")) == rid:
							has_back = true
							break
					if not has_back:
						_add_room_issue(warnings, per_room, "WARNING", rid, "Exit '%s' -> '%s' has no return exit (mark one_way=true if intentional)" % [ex_id, to_r])

		# Grounded entity check for side_view
		if room.projection == "side_view":
			for ent in room.entities:
				if not bool(ent.get("grounded", true)):
					continue
				var ex_i: int = int(floorf(float(ent.get("x", 0.0))))
				var ey_i: int = int(floorf(float(ent.get("y", 0.0))))
				if ex_i < 0 or ey_i < 0 or ex_i >= room.grid_w or ey_i >= room.grid_h:
					_add_room_issue(errors, per_room, "ERROR", rid, "Entity '%s' is out of bounds" % String(ent.get("id", "")))
				elif ey_i + 1 < room.grid_h and not room.is_solid_at(ex_i, ey_i + 1) and not room.is_oneway_at(ex_i, ey_i + 1):
					_add_room_issue(warnings, per_room, "WARNING", rid, "Grounded entity '%s' at (%d,%d) is floating (no floor tile below)" % [String(ent.get("id", "")), ex_i, ey_i])

		# Channel links check
		for ch in room.channels:
			var ch_id: String = String(ch.get("id", "channel"))
			var src_id: String = String(ch.get("source", ""))
			var tgt_id: String = String(ch.get("target", ""))
			if src_id != "" and room.find_entity(src_id).is_empty():
				_add_room_issue(errors, per_room, "ERROR", rid, "Channel '%s' source entity '%s' not found" % [ch_id, src_id])
			if tgt_id != "" and room.find_entity(tgt_id).is_empty():
				_add_room_issue(errors, per_room, "ERROR", rid, "Channel '%s' target entity '%s' not found" % [ch_id, tgt_id])

		# Internal room traversal check (spawn -> exits)
		var internal_issues: Array[String] = _validate_internal_reachability(room)
		for imsg in internal_issues:
			_add_room_issue(warnings, per_room, "WARNING", rid, imsg)

	# 4. World-graph reachability from start_room_id
	var reachable_all: Dictionary = {}
	var reachable_ungated: Dictionary = {}
	if world.rooms.has(world.start_room_id):
		reachable_all = _bfs_world_rooms(world, world.start_room_id, true)
		reachable_ungated = _bfs_world_rooms(world, world.start_room_id, false)
		for rid in loaded_ids:
			if not reachable_all.has(rid):
				_add_room_issue(errors, per_room, "ERROR", rid, "Room '%s' is unreachable from start_room '%s'" % [rid, world.start_room_id])

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"per_room": per_room,
		"stats": {
			"room_count": loaded_ids.size(),
			"biome_count": world.biomes.size(),
			"exit_count": total_exits,
			"gated_exit_count": gated_exits,
			"entity_count": total_entities,
			"reachable_rooms": reachable_all.size(),
			"ungated_rooms": reachable_ungated.size(),
			"error_count": errors.size(),
			"warning_count": warnings.size(),
		},
	}


static func _bfs_world_rooms(world: PFWorldData, start_id: String, allow_gated: bool) -> Dictionary:
	var vis: Dictionary = {start_id: true}
	var q: Array[String] = [start_id]
	while not q.is_empty():
		var cur: String = q.pop_front()
		var room: PFRoomData = world.get_room(cur)
		if room == null:
			continue
		for ex in room.exits:
			var is_gated: bool = (String(ex.get("requires_ability", "")) != "" or String(ex.get("requires_flag", "")) != "")
			if is_gated and not allow_gated:
				continue
			var nxt: String = String(ex.get("to_room", ""))
			if nxt != "" and world.rooms.has(nxt) and not vis.has(nxt):
				vis[nxt] = true
				q.append(nxt)
	return vis


static func _validate_internal_reachability(room: PFRoomData) -> Array[String]:
	var warns: Array[String] = []
	if room.spawns.is_empty() or room.exits.is_empty():
		return warns
	var sp0: Dictionary = room.spawns[0]
	var sx: int = clampi(int(sp0.get("x", 1)), 0, room.grid_w - 1)
	var sy: int = clampi(int(sp0.get("y", 1)), 0, room.grid_h - 1)

	if room.projection == "top_down":
		var vis: Dictionary = {}
		var start_k := Vector2i(sx, sy)
		if not room.is_walkable_topdown(sx, sy):
			warns.append("Top-Down spawn '%s' (%d,%d) is not on a walkable ground cell" % [String(sp0.get("id", "")), sx, sy])
			return warns
		vis[start_k] = true
		var q: Array[Vector2i] = [start_k]
		const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		while not q.is_empty():
			var c: Vector2i = q.pop_front()
			for d in DIRS:
				var nb: Vector2i = c + d
				if not vis.has(nb) and room.is_walkable_topdown(nb.x, nb.y):
					vis[nb] = true
					q.append(nb)
		for ex in room.exits:
			var ex_x: int = int(ex.get("x", 0))
			var ex_y: int = int(ex.get("y", 0))
			var ex_w: int = maxi(1, int(ex.get("w", 1)))
			var ex_h: int = maxi(1, int(ex.get("h", 1)))
			var reached: bool = false
			for ty in range(ex_y - 1, ex_y + ex_h + 1):
				for tx in range(ex_x - 1, ex_x + ex_w + 1):
					if vis.has(Vector2i(tx, ty)):
						reached = true
						break
				if reached:
					break
			if not reached:
				warns.append("Top-Down exit '%s' is not reachable on foot from spawn '%s'" % [String(ex.get("id", "")), String(sp0.get("id", ""))])
	else:
		# Side-view: find all standable floor cells reachable via walking + bounded jumps
		var standable: Dictionary = {}
		for y in range(room.grid_h - 1):
			for x in range(room.grid_w):
				if not room.is_solid_at(x, y) and (room.is_solid_at(x, y + 1) or room.is_oneway_at(x, y + 1)):
					standable[Vector2i(x, y)] = true
		# Snap spawn down to standable floor
		var cur_y: int = sy
		while cur_y < room.grid_h - 1 and not standable.has(Vector2i(sx, cur_y)):
			cur_y += 1
		var root := Vector2i(sx, cur_y)
		if not standable.has(root):
			return warns
		var vis_s: Dictionary = {root: true}
		var q_s: Array[Vector2i] = [root]
		while not q_s.is_empty():
			var p: Vector2i = q_s.pop_front()
			# Try landing anywhere within jump/drop envelope
			for dx in range(-MAX_SIDEVIEW_JUMP_W, MAX_SIDEVIEW_JUMP_W + 1):
				var nx: int = p.x + dx
				if nx < 0 or nx >= room.grid_w:
					continue
				for dy in range(-MAX_SIDEVIEW_JUMP_H, room.grid_h - p.y):
					var ny: int = p.y + dy
					var cand := Vector2i(nx, ny)
					if standable.has(cand) and not vis_s.has(cand):
						# Require simple horizontal clearance check for jumps
						if absi(dx) <= 1 or _has_headroom(room, p.x, p.y, nx, ny):
							vis_s[cand] = true
							q_s.append(cand)
		for ex in room.exits:
			var ex_x: int = int(ex.get("x", 0))
			var ex_y: int = int(ex.get("y", 0))
			var ex_w: int = maxi(1, int(ex.get("w", 1)))
			var ex_h: int = maxi(1, int(ex.get("h", 2)))
			var ok_ex: bool = false
			for ty in range(ex_y - 1, ex_y + ex_h + 2):
				for tx in range(ex_x - 2, ex_x + ex_w + 2):
					if vis_s.has(Vector2i(tx, ty)):
						ok_ex = true
						break
				if ok_ex:
					break
			if not ok_ex:
				warns.append("Side-View exit '%s' may exceed jump envelope from spawn '%s'" % [String(ex.get("id", "")), String(sp0.get("id", ""))])
	return warns


static func _has_headroom(room: PFRoomData, x0: int, y0: int, x1: int, y1: int) -> bool:
	var min_y: int = mini(y0, y1)
	var step: int = 1 if x1 >= x0 else -1
	var x: int = x0
	while x != x1:
		if room.is_solid_at(x, min_y):
			return false
		x += step
	return true


static func _issue(sev: String, rid: String, msg: String) -> Dictionary:
	return {"severity": sev, "room_id": rid, "message": msg}


static func _add_room_issue(list: Array[Dictionary], per_room: Dictionary, sev: String, rid: String, msg: String) -> void:
	list.append(_issue(sev, rid, msg))
	if per_room.has(rid):
		var bucket: String = "errors" if sev == "ERROR" else "warnings"
		(per_room[rid][bucket] as Array).append(msg)
