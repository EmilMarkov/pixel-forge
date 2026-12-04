@tool
class_name PFStudioGraphEditor
extends VBoxContainer
## Переиспользуемый графовый редактор поверх Godot GraphEdit/GraphNode (§44, §§46-47).
##
## - Полностью наследует тему Godot Editor (без чужеродных цветов);
## - Редактирует реальные `PFComboDefinition` с Undo/Redo, Fit Graph, Auto Layout и
##   прямой синхронизацией выбранного узла (ComboNodeProxy) / перехода со штатным Godot Inspector;
## - Отображает read-only граф зависимостей ресурсов с кликом -> Inspector!

signal graph_node_selected(node_data: Dictionary)
signal node_object_selected(obj: Object)
signal graph_modified(resource: Resource)

@onready var _title_lbl: Label = $HeaderBar/TitleLabel
@onready var _fit_btn: Button = $HeaderBar/FitGraphBtn
@onready var _auto_layout_btn: Button = $HeaderBar/AutoLayoutBtn
@onready var _validate_btn: Button = $HeaderBar/ValidateBtn
@onready var _graph: GraphEdit = $GraphEdit
@onready var _status_lbl: Label = $StatusLabel

var _ctx: PFStudioContext = null
var _combo_resource: Resource = null
var _read_only: bool = false
var _saved_positions: Dictionary = {} # node_id -> Vector2
var _nodes_by_id: Dictionary = {}
var _entry_index_by_node_id: Dictionary = {}
var _dep_res_by_node_id: Dictionary = {}
var _active_proxy: Resource = null
var _move_start_positions: Dictionary = {}


func _ready() -> void:
	if _fit_btn != null:
		_fit_btn.icon = PFStudioEditorStyle.get_pf_icon("fit", _fit_btn)
		_fit_btn.text = PFStudioL10n.tr_key("act.fit_graph", "Fit Graph")
		_fit_btn.pressed.connect(fit_graph)
	if _auto_layout_btn != null:
		_auto_layout_btn.text = PFStudioL10n.tr_key("act.auto_layout", "Auto Layout")
		_auto_layout_btn.pressed.connect(_auto_layout_nodes)
	if _validate_btn != null:
		_validate_btn.icon = PFStudioEditorStyle.get_pf_icon("validate", _validate_btn)
		_validate_btn.text = PFStudioL10n.tr_key("act.validate", "Validate")
		_validate_btn.pressed.connect(_validate_current_graph)
	if _graph != null:
		_graph.connection_request.connect(_on_connection_request)
		_graph.disconnection_request.connect(_on_disconnection_request)
		_graph.node_selected.connect(_on_graph_node_selected)
		_graph.begin_node_move.connect(_on_begin_node_move)
		_graph.end_node_move.connect(_on_end_node_move)


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx


func load_combo_definition(combo_res: Resource) -> void:
	_combo_resource = combo_res
	_read_only = false
	_clear_graph()
	if combo_res == null:
		_set_status("Select a PFComboDefinition resource to inspect its Combo Graph.")
		return
	if _title_lbl != null:
		_title_lbl.text = "Combo Graph — %s" % String(combo_res.get("combo_id"))

	var entries_v: Variant = combo_res.get("entry_nodes")
	var transitions_v: Variant = combo_res.get("transitions")
	var entry_arr: Array = entries_v as Array if entries_v is Array else []
	var trans_arr: Array = transitions_v as Array if transitions_v is Array else []

	var node_attack_map: Dictionary = {}
	var node_action_map: Dictionary = {}
	for i in entry_arr.size():
		if entry_arr[i] is Dictionary:
			var en: Dictionary = entry_arr[i] as Dictionary
			var nid: String = String(en.get("node_id", en.get("attack_id", "")))
			if nid != "":
				node_attack_map[nid] = String(en.get("attack_id", nid))
				node_action_map[nid] = String(en.get("action_id", ""))
				_entry_index_by_node_id[nid] = i
	for tr_v in trans_arr:
		if tr_v is Dictionary:
			var tr: Dictionary = tr_v as Dictionary
			var fn: String = String(tr.get("from_node_id", ""))
			var tn: String = String(tr.get("to_node_id", tr.get("to_attack_id", "")))
			if fn != "" and not node_attack_map.has(fn):
				node_attack_map[fn] = fn
			if tn != "":
				node_attack_map[tn] = String(tr.get("to_attack_id", tn))
				if not node_action_map.has(tn):
					node_action_map[tn] = String(tr.get("action_id", ""))

	var entry_gn := _create_node("ENTRY", "Combo Entry", ["Entries: %d" % entry_arr.size()], PFStudioEditorStyle.ROLE_OK, Vector2(24.0, 196.0), false, true)
	entry_gn.set_meta("node_data", {"kind": "entry", "entry_count": entry_arr.size()})

	# BFS-слои для читаемой раскладки без перекрытий (§44)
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
		var act_s: String = String(node_action_map.get(nid, ""))
		var layer: int = int(depths.get(nid, 2))
		var row: int = int(layer_rows.get(layer, 0))
		layer_rows[layer] = row + 1
		var def_pos := Vector2(24.0 + float(layer) * 265.0, 76.0 + float(row) * 102.0)
		var pos: Vector2 = _saved_positions.get(nid, def_pos) as Vector2
		var lines: Array[String] = ["Attack: " + atk_id]
		if act_s != "":
			lines.append("Input: " + act_s)
		var gn := _create_node(nid, nid, lines, PFStudioEditorStyle.ROLE_ACTIVE, pos, true, true)
		gn.set_meta("node_data", {"kind": "combo_node", "node_id": nid, "attack_id": atk_id})

	for en_v in entry_arr:
		if en_v is Dictionary:
			var target_nid: String = String((en_v as Dictionary).get("node_id", (en_v as Dictionary).get("attack_id", "")))
			if _nodes_by_id.has(target_nid):
				_graph.connect_node("ENTRY", 0, target_nid, 0)
	for tr_v in trans_arr:
		if tr_v is Dictionary:
			var from_n: String = String((tr_v as Dictionary).get("from_node_id", ""))
			var to_n: String = String((tr_v as Dictionary).get("to_node_id", (tr_v as Dictionary).get("to_attack_id", "")))
			if _nodes_by_id.has(from_n) and _nodes_by_id.has(to_n):
				_graph.connect_node(from_n, 0, to_n, 0)

	fit_graph()
	_set_status("Combo '%s': %d nodes, %d transitions. Click any node to edit in Godot Inspector." % [String(combo_res.get("combo_id")), node_attack_map.size(), trans_arr.size()])


func load_dependency_graph(root_res: Resource) -> void:
	_combo_resource = null
	_read_only = true
	_clear_graph()
	if root_res == null:
		_set_status("No resource selected for dependency graph.")
		return
	var rtype: String = PFStudioModuleBridge.get_effective_class_name(root_res)
	if _title_lbl != null:
		_title_lbl.text = "Dependencies (Read-Only) — %s" % rtype
	var root_nm: String = root_res.resource_name if root_res.resource_name != "" else root_res.resource_path.get_file()
	_create_node("ROOT", "%s (%s)" % [root_nm, rtype], [root_res.resource_path], PFStudioEditorStyle.ROLE_BONE, Vector2(36.0, 90.0), false, true)
	_dep_res_by_node_id["ROOT"] = root_res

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
			_create_node(did, "%s: %s" % [pname, dcls], [dr.resource_path if dr.resource_path != "" else "<Embedded>"], PFStudioEditorStyle.ROLE_COMBO, Vector2(340.0, 28.0 + float(dep_i) * 96.0), true, false)
			_dep_res_by_node_id[did] = dr
			_graph.connect_node("ROOT", 0, did, 0)
			dep_i += 1
		elif val is Array:
			for el in (val as Array):
				if el is Resource:
					var dr2: Resource = el as Resource
					var did2: String = "DEP_%d" % dep_i
					var dcls2: String = PFStudioModuleBridge.get_effective_class_name(dr2)
					_create_node(did2, "%s[]: %s" % [pname, dcls2], [dr2.resource_path if dr2.resource_path != "" else "<Embedded>"], PFStudioEditorStyle.ROLE_IK, Vector2(340.0, 28.0 + float(dep_i) * 96.0), true, false)
					_dep_res_by_node_id[did2] = dr2
					_graph.connect_node("ROOT", 0, did2, 0)
					dep_i += 1
	fit_graph()
	_set_status("Linked resources: %d. Click any node to open in Godot Inspector." % dep_i)


func fit_graph() -> void:
	if _graph == null or _nodes_by_id.is_empty():
		return
	var min_p := Vector2(1e6, 1e6)
	var max_p := Vector2(-1e6, -1e6)
	for gn_v in _nodes_by_id.values():
		var gn: GraphNode = gn_v as GraphNode
		if gn == null:
			continue
		var p: Vector2 = gn.position_offset
		var sz: Vector2 = gn.custom_minimum_size
		min_p = Vector2(minf(min_p.x, p.x), minf(min_p.y, p.y))
		max_p = Vector2(maxf(max_p.x, p.x + sz.x), maxf(max_p.y, p.y + sz.y))
	var span: Vector2 = (max_p - min_p).max(Vector2(240.0, 140.0))
	var avail: Vector2 = _graph.size if _graph.size.x > 120.0 else Vector2(820.0, 420.0)
	var z: float = clampf(minf((avail.x - 60.0) / span.x, (avail.y - 84.0) / span.y), 0.65, 1.15)
	_graph.zoom = z
	_graph.scroll_offset = min_p * z - Vector2(20.0, 58.0)


func get_node_count() -> int:
	return _nodes_by_id.size()


func get_connection_count() -> int:
	return _graph.get_connection_list().size() if _graph != null else 0


func select_node_by_id(nid: String) -> Object:
	if not _nodes_by_id.has(nid):
		return null
	var gn: GraphNode = _nodes_by_id[nid] as GraphNode
	if gn != null:
		gn.selected = true
		_on_graph_node_selected(gn)
		return _active_proxy if _active_proxy != null else _dep_res_by_node_id.get(nid, _combo_resource)
	return null


func _create_node(nid: String, title_txt: String, lines: Array[String], accent: Color, pos: Vector2, has_in: bool, has_out: bool) -> GraphNode:
	var gn := GraphNode.new()
	gn.name = nid
	gn.set_meta("pf_node_id", nid)
	gn.title = title_txt
	gn.position_offset = pos
	gn.custom_minimum_size = Vector2(PFStudioEditorStyle.px(210), PFStudioEditorStyle.px(74))
	for ln in lines:
		var l := Label.new()
		l.text = ln
		gn.add_child(l)
	if gn.get_child_count() == 0:
		var sp := Label.new(); sp.text = " "
		gn.add_child(sp)
	gn.set_slot(0, has_in, 0, accent, has_out, 0, accent)
	gn.position_offset_changed.connect(func() -> void: _saved_positions[nid] = gn.position_offset)
	_graph.add_child(gn)
	_nodes_by_id[nid] = gn
	return gn


func _on_begin_node_move() -> void:
	_move_start_positions.clear()
	for nid_v in _nodes_by_id.keys():
		var gn: GraphNode = _nodes_by_id[nid_v] as GraphNode
		if gn != null and is_instance_valid(gn):
			_move_start_positions[String(nid_v)] = gn.position_offset


func _on_end_node_move() -> void:
	if _move_start_positions.is_empty():
		return
	var end_positions: Dictionary = {}
	var any_changed: bool = false
	for nid_v in _move_start_positions.keys():
		var nid: String = String(nid_v)
		var gn: GraphNode = _nodes_by_id.get(nid, null) as GraphNode
		if gn != null and is_instance_valid(gn):
			end_positions[nid] = gn.position_offset
			if not (gn.position_offset as Vector2).is_equal_approx(_move_start_positions[nid] as Vector2):
				any_changed = true
	var start_copy: Dictionary = _move_start_positions.duplicate(true)
	_move_start_positions.clear()
	if not any_changed or _ctx == null or _ctx.undo_redo == null:
		return
	var ctx_obj: Object = _combo_resource if _combo_resource != null else self
	var apply_pos := func(pos_map: Dictionary) -> void:
		for k in pos_map.keys():
			var nid2: String = String(k)
			var p: Vector2 = pos_map[k] as Vector2
			_saved_positions[nid2] = p
			var gn2: GraphNode = _nodes_by_id.get(nid2, null) as GraphNode
			if gn2 != null and is_instance_valid(gn2):
				gn2.position_offset = p
	_ctx.undo_redo.commit_custom_action(
		"Move Graph Nodes",
		ctx_obj,
		func() -> void: apply_pos.call(end_positions),
		func() -> void: apply_pos.call(start_copy)
	)


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _read_only or _combo_resource == null or String(from_node) == String(to_node) or String(from_node) == "ENTRY":
		return
	var trans_raw: Variant = _combo_resource.get("transitions")
	var old_trans: Array[Dictionary] = _clone_dicts_typed(trans_raw)
	var new_trans: Array[Dictionary] = _clone_dicts_typed(trans_raw)
	for tr in new_trans:
		if String(tr.get("from_node_id", "")) == String(from_node) and String(tr.get("to_node_id", "")) == String(to_node):
			_set_status("Transition %s -> %s already exists." % [String(from_node), String(to_node)])
			return
	new_trans.append({
		"from_node_id": String(from_node), "to_node_id": String(to_node), "to_attack_id": String(to_node),
		"action_id": "attack.light", "hit_confirm": 0, "require_combo_window": true,
		"required_tags": PackedStringArray(), "blocked_tags": PackedStringArray(),
		"target_required_tags": PackedStringArray(), "priority": 10, "is_cycle_link": false,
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
	var old_trans: Array[Dictionary] = _clone_dicts_typed(trans_raw)
	var new_trans: Array[Dictionary] = []
	for tr in old_trans:
		if String(tr.get("from_node_id", "")) == String(from_node) and String(tr.get("to_node_id", "")) == String(to_node):
			continue
		new_trans.append(tr.duplicate(true))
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


static func _clone_dicts_typed(v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if v is Array:
		for d in (v as Array):
			if d is Dictionary:
				out.append((d as Dictionary).duplicate(true))
	return out


func _on_graph_node_selected(node: Node) -> void:
	if node == null:
		return
	var nid: String = String(node.get_meta("pf_node_id", String(node.name)))
	if node.has_meta("node_data"):
		var d: Dictionary = node.get_meta("node_data") as Dictionary
		graph_node_selected.emit(d)
	# Синхронизируем выбранный узел со ШТАТНЫМ Godot Inspector (§16, §44)!
	if _read_only and _dep_res_by_node_id.has(nid):
		var dep_r: Resource = _dep_res_by_node_id[nid] as Resource
		_active_proxy = dep_r
		node_object_selected.emit(dep_r)
		return
	if _combo_resource != null:
		if nid == "ENTRY":
			_active_proxy = _combo_resource
			node_object_selected.emit(_combo_resource)
		elif _entry_index_by_node_id.has(nid):
			var proxy := PFStudioSubElementProxies.ComboNodeProxy.new()
			proxy.bind_entry(_combo_resource, int(_entry_index_by_node_id[nid]), _ctx.undo_redo if _ctx != null else null, func() -> void:
				load_combo_definition(_combo_resource)
			)
			_active_proxy = proxy
			node_object_selected.emit(proxy)
		else:
			# Ищем переход, ведущий к этому узлу, чтобы можно было редактировать переход в Inspector!
			var trans_v: Variant = _combo_resource.get("transitions")
			if trans_v is Array:
				for i in (trans_v as Array).size():
					var tr: Dictionary = (trans_v as Array)[i] as Dictionary
					if String(tr.get("to_node_id", "")) == nid:
						var tproxy := PFStudioSubElementProxies.ComboTransitionProxy.new()
						tproxy.bind(_combo_resource, i, _ctx.undo_redo if _ctx != null else null, func() -> void:
							load_combo_definition(_combo_resource)
						)
						_active_proxy = tproxy
						node_object_selected.emit(tproxy)
						return
			node_object_selected.emit(_combo_resource)


func _auto_layout_nodes() -> void:
	_saved_positions.clear()
	if _combo_resource != null:
		load_combo_definition(_combo_resource)
	else:
		fit_graph()


func _validate_current_graph() -> void:
	if _combo_resource != null and _ctx != null:
		var issues: Array[Dictionary] = _ctx.validation_service.validate_resource(_combo_resource)
		_set_status("Graph Validation OK: 0 issues." if issues.is_empty() else "Graph Validation: %d issues found." % issues.size())
	else:
		_set_status("Dependency graph is read-only.")


func _clear_graph() -> void:
	_nodes_by_id.clear()
	_entry_index_by_node_id.clear()
	_dep_res_by_node_id.clear()
	_active_proxy = null
	if _graph == null:
		return
	_graph.clear_connections()
	for ch in _graph.get_children():
		if ch is GraphNode:
			_graph.remove_child(ch)
			ch.queue_free()


func _set_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
