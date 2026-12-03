@tool
class_name PFStudioGraphEditor
extends VBoxContainer
## Переиспользуемый фундамент графового редактора поверх Godot GraphEdit/GraphNode (§§46-47).
##
## НЕ создаёт отдельный графовый runtime:
## - Редактирует/отображает реальные `PFComboDefinition` (узлы, переходы, Hit-Confirm, валидация, позиции узлов);
## - Отображает read-only граф зависимостей ресурсов с честным указанием ограничений.

signal graph_node_selected(node_data: Dictionary)
signal graph_modified(resource: Resource)

@onready var _title_lbl: Label = $HeaderBar/TitleLabel
@onready var _auto_layout_btn: Button = $HeaderBar/AutoLayoutBtn
@onready var _validate_btn: Button = $HeaderBar/ValidateBtn
@onready var _graph: GraphEdit = $GraphEdit
@onready var _status_lbl: Label = $StatusLabel

var _ctx: PFStudioContext = null
var _combo_resource: Resource = null
var _read_only: bool = false
var _saved_positions: Dictionary = {} # node_id -> Vector2
var _nodes_by_id: Dictionary = {}


func _ready() -> void:
	if _auto_layout_btn != null:
		_auto_layout_btn.pressed.connect(_auto_layout_nodes)
	if _validate_btn != null:
		_validate_btn.pressed.connect(_validate_current_graph)
	if _graph != null:
		_graph.connection_request.connect(_on_connection_request)
		_graph.disconnection_request.connect(_on_disconnection_request)
		_graph.node_selected.connect(_on_graph_node_selected)


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx


## Загружает реальный `PFComboDefinition` для просмотра и редактирования переходов (§47).
func load_combo_definition(combo_res: Resource) -> void:
	_combo_resource = combo_res
	_read_only = false
	_clear_graph()
	if combo_res == null:
		_set_status("Select a PFComboDefinition resource to inspect its Combo Graph.")
		return
	if _title_lbl != null:
		_title_lbl.text = "Combo Graph — %s (Editable Transitions)" % String(combo_res.get("combo_id"))

	var entries_v: Variant = combo_res.get("entry_nodes")
	var transitions_v: Variant = combo_res.get("transitions")
	var entry_arr: Array = entries_v as Array if entries_v is Array else []
	var trans_arr: Array = transitions_v as Array if transitions_v is Array else []

	# Собираем уникальные узлы из реальных entry_nodes и transitions PFComboDefinition!
	var node_attack_map: Dictionary = {} # node_id -> attack_id
	for en_v in entry_arr:
		if en_v is Dictionary:
			var en: Dictionary = en_v as Dictionary
			var nid: String = String(en.get("node_id", en.get("attack_id", "")))
			if nid != "":
				node_attack_map[nid] = String(en.get("attack_id", nid))
	for tr_v in trans_arr:
		if tr_v is Dictionary:
			var tr: Dictionary = tr_v as Dictionary
			var fn: String = String(tr.get("from_node_id", ""))
			var tn: String = String(tr.get("to_node_id", tr.get("to_attack_id", "")))
			if fn != "" and not node_attack_map.has(fn):
				node_attack_map[fn] = fn
			if tn != "":
				node_attack_map[tn] = String(tr.get("to_attack_id", tn))

	# 1. Создаём стартовый узел Entry
	var entry_gn := _create_node("ENTRY", "Combo Entry", ["Entries: %d" % entry_arr.size()], Color("#4ec98b"), Vector2(20.0, 120.0), false, true)
	entry_gn.set_meta("node_data", {"kind": "entry", "entry_count": entry_arr.size()})

	# 2. Вычисляем слои (BFS-глубина от Entry), чтобы граф не перекрывался!
	var depths: Dictionary = {}
	var queue: Array[String] = []
	for en_v in entry_arr:
		if en_v is Dictionary:
			var enid: String = String((en_v as Dictionary).get("node_id", (en_v as Dictionary).get("attack_id", "")))
			if enid != "" and not depths.has(enid):
				depths[enid] = 1
				queue.append(enid)
	var qi: int = 0
	while qi < queue.size():
		var cur: String = queue[qi]
		qi += 1
		var dcur: int = int(depths[cur])
		for tr_v in trans_arr:
			if tr_v is Dictionary and String((tr_v as Dictionary).get("from_node_id", "")) == cur:
				var nxt: String = String((tr_v as Dictionary).get("to_node_id", (tr_v as Dictionary).get("to_attack_id", "")))
				if nxt != "" and not depths.has(nxt):
					depths[nxt] = dcur + 1
					queue.append(nxt)
	var layer_rows: Dictionary = {}
	for nid_v in node_attack_map.keys():
		var nid: String = String(nid_v)
		var atk_id: String = String(node_attack_map[nid_v])
		var layer: int = int(depths.get(nid, 2))
		var row: int = int(layer_rows.get(layer, 0))
		layer_rows[layer] = row + 1
		var def_pos := Vector2(20.0 + float(layer) * 245.0, 20.0 + float(row) * 92.0)
		var pos: Vector2 = _saved_positions.get(nid, def_pos) as Vector2
		var gn := _create_node(nid, nid, [atk_id], PFStudioTheme.ROLE_ACTIVE, pos, true, true)
		gn.set_meta("node_data", {"kind": "combo_node", "node_id": nid, "attack_id": atk_id})
	if _graph != null:
		_graph.zoom = 0.85
		_graph.scroll_offset = Vector2(-10.0, -10.0)

	# 3. Связи Entry -> Nodes
	for en_v in entry_arr:
		if en_v is Dictionary:
			var target_nid: String = String((en_v as Dictionary).get("node_id", (en_v as Dictionary).get("attack_id", "")))
			if _nodes_by_id.has(target_nid):
				_graph.connect_node("ENTRY", 0, target_nid, 0)

	# 4. Реальные переходы Combo Transitions
	for tr_v in trans_arr:
		if not (tr_v is Dictionary):
			continue
		var tr: Dictionary = tr_v as Dictionary
		var from_n: String = String(tr.get("from_node_id", ""))
		var to_n: String = String(tr.get("to_node_id", tr.get("to_attack_id", "")))
		if _nodes_by_id.has(from_n) and _nodes_by_id.has(to_n):
			_graph.connect_node(from_n, 0, to_n, 0)

	_set_status("Loaded Combo '%s': %d nodes, %d transitions." % [String(combo_res.get("combo_id")), node_attack_map.size(), trans_arr.size()])


## Отображает read-only граф зависимостей ресурса (Ability -> Effects / Attack -> DamageProfile & Hitboxes, §47).
func load_dependency_graph(root_res: Resource) -> void:
	_combo_resource = null
	_read_only = true
	_clear_graph()
	if root_res == null:
		_set_status("No resource selected for dependency graph.")
		return
	var rtype: String = PFStudioModuleBridge.get_effective_class_name(root_res)
	if _title_lbl != null:
		_title_lbl.text = "Dependency Graph [Read-Only] — %s" % rtype
	var root_nm: String = root_res.resource_name if root_res.resource_name != "" else root_res.resource_path.get_file()
	_create_node("ROOT", "%s (%s)" % [root_nm, rtype], [root_res.resource_path], PFStudioTheme.COL_ACCENT, Vector2(40.0, 90.0), false, true)

	var dep_i: int = 0
	for prop in root_res.get_property_list():
		var pname: String = String(prop.get("name", ""))
		if pname == "" or pname == "script":
			continue
		var val: Variant = root_res.get(pname)
		if val is Resource:
			var dr: Resource = val as Resource
			var did: String = "DEP_%d" % dep_i
			var dcls: String = PFStudioModuleBridge.get_effective_class_name(dr)
			_create_node(did, "%s: %s" % [pname, dcls], [dr.resource_path if dr.resource_path != "" else "<Embedded>"], PFStudioTheme.ROLE_VFX, Vector2(320.0, 30.0 + float(dep_i) * 95.0), true, false)
			_graph.connect_node("ROOT", 0, did, 0)
			dep_i += 1
		elif val is Array:
			for el in (val as Array):
				if el is Resource:
					var dr2: Resource = el as Resource
					var did2: String = "DEP_%d" % dep_i
					var dcls2: String = PFStudioModuleBridge.get_effective_class_name(dr2)
					_create_node(did2, "%s[]: %s" % [pname, dcls2], [dr2.resource_path if dr2.resource_path != "" else "<Embedded>"], PFStudioTheme.ROLE_ANIMATION, Vector2(320.0, 30.0 + float(dep_i) * 95.0), true, false)
					_graph.connect_node("ROOT", 0, did2, 0)
					dep_i += 1
	_set_status("Read-only dependency view: %d linked resources." % dep_i)


func get_node_count() -> int:
	return _nodes_by_id.size()


func get_connection_count() -> int:
	return _graph.get_connection_list().size() if _graph != null else 0


func _create_node(nid: String, title_txt: String, lines: Array[String], accent: Color, pos: Vector2, has_in: bool, has_out: bool) -> GraphNode:
	var gn := GraphNode.new()
	gn.name = nid
	gn.title = title_txt
	gn.position_offset = pos
	gn.custom_minimum_size = Vector2(180.0, 68.0)
	for ln in lines:
		var l := Label.new()
		l.text = ln
		l.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT)
		gn.add_child(l)
	if gn.get_child_count() == 0:
		var sp := Label.new(); sp.text = " "
		gn.add_child(sp)
	gn.set_slot(0, has_in, 0, accent, has_out, 0, accent)
	gn.position_offset_changed.connect(func() -> void: _saved_positions[nid] = gn.position_offset)
	_graph.add_child(gn)
	_nodes_by_id[nid] = gn
	return gn


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _read_only or _combo_resource == null or String(from_node) == String(to_node):
		return
	if String(from_node) == "ENTRY":
		return
	var trans_raw: Variant = _combo_resource.get("transitions")
	var old_trans: Array = (trans_raw as Array).duplicate(true) if trans_raw is Array else []
	var new_trans: Array = old_trans.duplicate(true)
	for tr in new_trans:
		if tr is Dictionary and String(tr.get("from_node_id", "")) == String(from_node) and String(tr.get("to_node_id", "")) == String(to_node):
			_set_status("Transition %s -> %s already exists." % [String(from_node), String(to_node)])
			return
	new_trans.append({
		"from_node_id": String(from_node),
		"to_node_id": String(to_node),
		"to_attack_id": String(to_node),
		"action_id": "attack.light",
		"hit_confirm": 0,
		"require_combo_window": true,
		"required_tags": PackedStringArray(),
		"blocked_tags": PackedStringArray(),
		"target_required_tags": PackedStringArray(),
		"priority": 10,
		"is_cycle_link": false,
	})
	if _ctx != null and _ctx.undo_redo != null:
		_ctx.undo_redo.commit_property_edit("Connect Combo %s->%s" % [String(from_node), String(to_node)], _combo_resource, &"transitions", old_trans, new_trans, func() -> void:
			load_combo_definition(_combo_resource)
			graph_modified.emit(_combo_resource)
		)
	else:
		_combo_resource.set("transitions", new_trans)
		_graph.connect_node(from_node, from_port, to_node, to_port)
		graph_modified.emit(_combo_resource)


func _on_disconnection_request(from_node: StringName, _from_port: int, to_node: StringName, _to_port: int) -> void:
	if _read_only or _combo_resource == null or String(from_node) == "ENTRY":
		return
	var trans_raw: Variant = _combo_resource.get("transitions")
	var old_trans: Array = (trans_raw as Array).duplicate(true) if trans_raw is Array else []
	var new_trans: Array = []
	for tr in old_trans:
		if tr is Dictionary and String(tr.get("from_node_id", "")) == String(from_node) and String(tr.get("to_node_id", "")) == String(to_node):
			continue
		new_trans.append(tr)
	if new_trans.size() == old_trans.size():
		return
	if _ctx != null and _ctx.undo_redo != null:
		_ctx.undo_redo.commit_property_edit("Disconnect Combo %s->%s" % [String(from_node), String(to_node)], _combo_resource, &"transitions", old_trans, new_trans, func() -> void:
			load_combo_definition(_combo_resource)
			graph_modified.emit(_combo_resource)
		)
	else:
		_combo_resource.set("transitions", new_trans)
		load_combo_definition(_combo_resource)
		graph_modified.emit(_combo_resource)


func _on_graph_node_selected(node: Node) -> void:
	if node != null and node.has_meta("node_data"):
		var d: Dictionary = node.get_meta("node_data") as Dictionary
		graph_node_selected.emit(d)


func _auto_layout_nodes() -> void:
	var idx: int = 0
	for nid in _nodes_by_id.keys():
		var gn: GraphNode = _nodes_by_id[nid] as GraphNode
		if nid == "ENTRY" or nid == "ROOT":
			gn.position_offset = Vector2(30.0, 90.0)
		else:
			gn.position_offset = Vector2(260.0 + float(idx % 3) * 230.0, 40.0 + float(idx / 3) * 140.0)
			idx += 1
		_saved_positions[nid] = gn.position_offset


func _validate_current_graph() -> void:
	if _combo_resource != null and _ctx != null:
		var issues: Array[Dictionary] = _ctx.validation_service.validate_resource(_combo_resource)
		if issues.is_empty():
			_set_status("Graph Validation OK: 0 issues.")
		else:
			_set_status("Graph Validation: %d issues found (see Inspector -> Validation)." % issues.size())
	else:
		_set_status("Dependency graph is read-only.")


func _clear_graph() -> void:
	if _graph == null:
		return
	_graph.clear_connections()
	for ch in _graph.get_children():
		if ch is GraphNode:
			_graph.remove_child(ch)
			ch.queue_free()
	_nodes_by_id.clear()


func _set_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
