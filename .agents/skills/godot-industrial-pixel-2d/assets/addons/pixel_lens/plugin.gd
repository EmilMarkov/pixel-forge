@tool
extends EditorPlugin
## Pixel Lens — 2D-оверлей в редакторе Godot 4:
##   1. Grounding Audit — ловит «парящие» или утопленные в пол спрайты и показывает зазор в px;
##   2. Jump & Dash Arcs — рисует дугу прыжка (56/24 px) и рывка (64 px) от выбранного узла;
##   3. HUD Safe Zones 480×270 — показывает верхнюю полосу HUD и «неприкосновенную» зону ног;
##   4. 16×16 Pixel Grid & Top-Down Y-Sort Pivot Lines;
##   5. Кнопка «Snap Selected to Floor» — мгновенно сажает выбранный объект точно на опору!

var show_grid := true
var show_grounding := true
var show_metrics := true
var show_hud_safe := false
var show_ysort := false

var tile_size := 16.0
var jump_height := 56.0
var short_jump := 24.0
var dash_dist := 64.0
var run_speed := 112.0

var _dock: VBoxContainer
var _issues_list: ItemList
var _issue_nodes: Array[Node2D] = []
var _selected_node: Node2D = null


func _enter_tree() -> void:
	_build_dock()
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)
	get_editor_interface().get_selection().selection_changed.connect(_on_selection_changed)


func _exit_tree() -> void:
	var sel := get_editor_interface().get_selection()
	if sel != null and sel.selection_changed.is_connected(_on_selection_changed):
		sel.selection_changed.disconnect(_on_selection_changed)
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null


func _handles(object: Object) -> bool:
	return object is Node2D


func _edit(object: Object) -> void:
	_selected_node = object as Node2D if object is Node2D else null
	update_overlays()


func _on_selection_changed() -> void:
	var nodes := get_editor_interface().get_selection().get_selected_nodes()
	_selected_node = null
	for n in nodes:
		if n is Node2D:
			_selected_node = n as Node2D
			break
	update_overlays()


func _build_dock() -> void:
	_dock = VBoxContainer.new()
	_dock.name = "Pixel Lens"

	var title := Label.new()
	title.text = "Pixel Lens (480×270)"
	_dock.add_child(title)

	for item in [
		["16px Grid", show_grid, func(v: bool): show_grid = v; update_overlays()],
		["Grounding / Float Audit", show_grounding, func(v: bool): show_grounding = v; _scan_grounding(); update_overlays()],
		["Jump & Dash Arcs", show_metrics, func(v: bool): show_metrics = v; update_overlays()],
		["480×270 HUD Safe Zones", show_hud_safe, func(v: bool): show_hud_safe = v; update_overlays()],
		["Top-Down Y-Sort Lines", show_ysort, func(v: bool): show_ysort = v; update_overlays()],
	]:
		var cb := CheckBox.new()
		cb.text = item[0]
		cb.button_pressed = item[1]
		cb.toggled.connect(item[2])
		_dock.add_child(cb)

	var btn_scan := Button.new()
	btn_scan.text = "Scan Floating Sprites"
	btn_scan.pressed.connect(func(): _scan_grounding(); update_overlays())
	_dock.add_child(btn_scan)

	var btn_snap := Button.new()
	btn_snap.text = "Snap Selected to Floor"
	btn_snap.pressed.connect(_snap_selected_to_floor)
	_dock.add_child(btn_snap)

	_issues_list = ItemList.new()
	_issues_list.custom_minimum_size = Vector2(0, 140)
	_issues_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_issues_list.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < _issue_nodes.size() and is_instance_valid(_issue_nodes[idx]):
			var sel := get_editor_interface().get_selection()
			sel.clear()
			sel.add_node(_issue_nodes[idx])
			update_overlays())
	_dock.add_child(_issues_list)


func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null or not (root is Node2D):
		return
	var xform: Transform2D = (root as Node2D).get_viewport_transform()
	var font := ThemeDB.fallback_font

	# 1. Сетка 16×16
	if show_grid:
		var inv := xform.affine_inverse()
		var tl := inv * Vector2.ZERO
		var br := inv * overlay.size
		var step := tile_size
		var sx := floorf(tl.x / step) * step
		var sy := floorf(tl.y / step) * step
		var max_lines := 120
		var c_grid := Color(0.55, 0.78, 0.88, 0.14)
		var n := 0
		var x := sx
		while x <= br.x and n < max_lines:
			overlay.draw_line(xform * Vector2(x, tl.y), xform * Vector2(x, br.y), c_grid, 1.0)
			x += step
			n += 1
		n = 0
		var y := sy
		while y <= br.y and n < max_lines:
			overlay.draw_line(xform * Vector2(tl.x, y), xform * Vector2(br.x, y), c_grid, 1.0)
			y += step
			n += 1

	# 2. Зоны 480×270 и HUD
	if show_hud_safe:
		var base := Vector2.ZERO
		if _selected_node is Camera2D:
			base = _selected_node.global_position - Vector2(240.0, 135.0)
		var p0 := xform * base
		var p1 := xform * (base + Vector2(480.0, 270.0))
		overlay.draw_rect(Rect2(p0, p1 - p0), Color(0.4, 0.85, 0.8, 0.65), false, 1.5)
		# Верхняя полоса HUD (0..24)
		var h1 := xform * (base + Vector2(480.0, 24.0))
		overlay.draw_rect(Rect2(p0, h1 - p0), Color(0.4, 0.85, 0.8, 0.16), true)
		# «Неприкосновенная» полоса ног и пола (190..248)
		var pb0 := xform * (base + Vector2(0.0, 190.0))
		var pb1 := xform * (base + Vector2(480.0, 248.0))
		overlay.draw_rect(Rect2(pb0, pb1 - pb0), Color(0.95, 0.76, 0.41, 0.14), true)
		overlay.draw_rect(Rect2(pb0, pb1 - pb0), Color(0.95, 0.76, 0.41, 0.55), false, 1.0)

	# 3. Дуги прыжка и рывка от выбранного узла
	if show_metrics and _selected_node != null and is_instance_valid(_selected_node):
		var p := _selected_node.global_position
		_draw_jump_arc(overlay, xform, p, 1.0, jump_height, Color("#82dbd0"))
		_draw_jump_arc(overlay, xform, p, -1.0, jump_height, Color(0.51, 0.86, 0.82, 0.45))
		_draw_jump_arc(overlay, xform, p, 1.0, short_jump, Color("#ffe39c"))
		# отрезок рывка
		overlay.draw_line(xform * (p + Vector2(0, -16)), xform * (p + Vector2(dash_dist, -16)), Color("#e07a64"), 2.0)
		overlay.draw_string(font, xform * (p + Vector2(dash_dist * 0.5, -20)), "dash %dpx" % int(dash_dist), HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color("#e07a64"))

	# 4. Оверлей опор (Grounding Audit) и Y-sort линий
	if show_grounding or show_ysort:
		var floors := _collect_floor_rects(root)
		var items: Array[Node2D] = []
		_collect_ground_candidates(root, items)
		for n in items:
			var sp := xform * n.global_position
			if show_ysort:
				overlay.draw_line(sp + Vector2(-14, 0), sp + Vector2(14, 0), Color(0.4, 0.9, 0.9, 0.65), 1.0)
			if show_grounding:
				var gap := _measure_floor_gap(n.global_position, floors)
				if absf(gap) <= 1.5:
					overlay.draw_circle(sp, 3.0, Color("#6ce08e"))
				elif gap < 900.0:
					var fp := xform * (n.global_position + Vector2(0.0, gap))
					overlay.draw_line(sp, fp, Color("#e05246"), 2.0)
					overlay.draw_circle(sp, 4.0, Color("#e05246"))
					var tag := ("FLOAT +%dpx" % int(round(gap))) if gap > 0.0 else ("SUNK %dpx" % int(round(gap)))
					overlay.draw_string(font, sp + Vector2(6, -4), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#ff8a80"))


func _draw_jump_arc(overlay: Control, xform: Transform2D, origin: Vector2, dir: float, h_px: float, col: Color) -> void:
	var g := 1100.0
	var vy0 := sqrt(2.0 * g * h_px)
	var total_t := 2.0 * vy0 / g
	var pts := PackedVector2Array()
	for i in 19:
		var t := total_t * float(i) / 18.0
		var x := origin.x + dir * run_speed * t
		var y := origin.y - (vy0 * t - 0.5 * g * t * t)
		pts.append(xform * Vector2(x, y))
	overlay.draw_polyline(pts, col, 1.5, true)


func _collect_floor_rects(root: Node) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CollisionShape2D:
			var cs := cur as CollisionShape2D
			if not cs.disabled and cs.shape is RectangleShape2D:
				var sz: Vector2 = (cs.shape as RectangleShape2D).size
				rects.append(Rect2(cs.global_position - sz * 0.5, sz))
		elif cur is TileMapLayer:
			var tm := cur as TileMapLayer
			var ts_sz := Vector2(tm.tile_set.tile_size) if tm.tile_set != null else Vector2(16, 16)
			for cell in tm.get_used_cells():
				var p := tm.to_global(tm.map_to_local(cell) - ts_sz * 0.5)
				rects.append(Rect2(p, ts_sz))
		for c in cur.get_children():
			stack.append(c)
	return rects


func _collect_ground_candidates(root: Node, out: Array[Node2D]) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != root and cur is Node2D:
			var n2 := cur as Node2D
			var sup := String(n2.get_meta(&"support", ""))
			if sup == "air" or sup == "ceiling":
				continue
			var is_actor := (n2 is CharacterBody2D) or (n2 is AnimatedSprite2D) or (n2 is Sprite2D)
			# Игнорируем параллакс-фоны и дочерние спрайты внутри уже учтённого CharacterBody2D
			if is_actor and not (n2.get_parent() is Parallax2D) and not (n2.get_parent() is CharacterBody2D):
				out.append(n2)
		for c in cur.get_children():
			stack.append(c)


func _measure_floor_gap(pos: Vector2, floors: Array[Rect2]) -> float:
	var best := 9999.0
	for r in floors:
		if pos.x >= r.position.x - 2.0 and pos.x <= r.end.x + 2.0:
			var dy := r.position.y - pos.y
			if dy >= -6.0 and absf(dy) < absf(best):
				best = dy
	return best


func _scan_grounding() -> void:
	if _issues_list == null:
		return
	_issues_list.clear()
	_issue_nodes.clear()
	var root := get_editor_interface().get_edited_scene_root()
	if root == null or not (root is Node2D):
		return
	var floors := _collect_floor_rects(root)
	var items: Array[Node2D] = []
	_collect_ground_candidates(root, items)
	for n in items:
		var gap := _measure_floor_gap(n.global_position, floors)
		if gap < 900.0 and absf(gap) > 1.5:
			_issue_nodes.append(n)
			_issues_list.add_item("%s: %+d px" % [n.name, int(round(gap))])
	if _issue_nodes.is_empty():
		_issues_list.add_item("OK — парящих объектов не найдено")


func _snap_selected_to_floor() -> void:
	if _selected_node == null or not is_instance_valid(_selected_node):
		return
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		return
	var floors := _collect_floor_rects(root)
	var gap := _measure_floor_gap(_selected_node.global_position, floors)
	if gap < 900.0:
		_selected_node.global_position.y = roundf(_selected_node.global_position.y + gap)
		_selected_node.global_position.x = roundf(_selected_node.global_position.x)
		_scan_grounding()
		update_overlays()
