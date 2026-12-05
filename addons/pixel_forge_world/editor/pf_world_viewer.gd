@tool
class_name PFWorldViewer
extends Control
## Main Screen AI-First World Viewer, Inspector & Scene Builder (Pixel Forge World v2.0).
##
## Features:
## - Auto-discovers `res://worlds/*/world.json`
## - Live disk watcher: automatically reloads when AI modifies world/room JSON files
## - Interactive pan/zoom `PFWorldCanvas` with Biome, Tile Layer, Entity, Exit/Lock, Channel, Terrain Mask, and Audit overlays
## - Right-hand Tabbed Inspector (`Room`, `World`, `Audit`, `Terrain`)
## - One-click `Validate`, `Auto-Layout`, `Rebuild Room .tscn`, `Rebuild All .tscn`, and `Export PNG`.

const WORLD_CANVAS_SCRIPT := preload("res://addons/pixel_forge_world/editor/pf_world_canvas.gd")

var _editor_interface: Variant = null
var _world: PFWorldData = null
var _report: Dictionary = {}
var _manifests: PackedStringArray = PackedStringArray()
var _watched_mtimes: Dictionary = {}
var _live_watch: bool = true
var _watch_accum: float = 0.0

# UI controls
var _world_picker: OptionButton = null
var _status_label: Label = null
var _canvas: PFWorldCanvas = null
var _tabs: TabContainer = null

# Inspector sub-controls
var _room_summary: RichTextLabel = null
var _layer_checks_box: VBoxContainer = null
var _room_items_tree: Tree = null
var _world_summary: RichTextLabel = null
var _audit_tree: Tree = null
var _terrain_summary: RichTextLabel = null


func set_editor_interface_ref(ei: Variant) -> void:
	_editor_interface = ei


func _ready() -> void:
	_build_ui()
	refresh_world_list(true)


func on_viewer_shown() -> void:
	refresh_world_list(false)
	if _canvas != null and _world != null:
		_canvas.call_deferred("fit_all")


func _build_ui() -> void:
	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 4)
	add_child(root_vbox)

	# 1. Top Toolbar
	var bar_panel := PanelContainer.new()
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = Color("#131a24")
	bar_style.border_width_bottom = 1
	bar_style.border_color = Color("#243247")
	bar_style.content_margin_left = 8
	bar_style.content_margin_right = 8
	bar_style.content_margin_top = 5
	bar_style.content_margin_bottom = 5
	bar_panel.add_theme_stylebox_override("panel", bar_style)
	root_vbox.add_child(bar_panel)

	var tb := HFlowContainer.new()
	tb.add_theme_constant_override("h_separation", 6)
	tb.add_theme_constant_override("v_separation", 4)
	bar_panel.add_child(tb)

	var brand := Label.new()
	brand.text = "PIXEL FORGE WORLD"
	brand.add_theme_color_override("font_color", Color("#7cf0e4"))
	tb.add_child(brand)

	_world_picker = OptionButton.new()
	_world_picker.custom_minimum_size = Vector2(210, 0)
	_world_picker.item_selected.connect(_on_world_selected)
	tb.add_child(_world_picker)

	_add_btn(tb, "Reload", func() -> void: reload_current_world())
	_add_btn(tb, "Fit All", func() -> void: _canvas.fit_all())
	_add_btn(tb, "Auto-Layout", _on_auto_layout)
	_add_btn(tb, "Validate", _on_validate_clicked)
	_add_btn(tb, "Rebuild Room .tscn", _on_rebuild_selected_room)
	_add_btn(tb, "Rebuild All .tscn", _on_rebuild_all_rooms)
	_add_btn(tb, "Export Map PNG", _on_export_map_png)

	var watch_cb := CheckBox.new()
	watch_cb.text = "Live Watch"
	watch_cb.button_pressed = _live_watch
	watch_cb.toggled.connect(func(v: bool) -> void: _live_watch = v)
	tb.add_child(watch_cb)

	# Overlay quick toggles row
	var ov_panel := PanelContainer.new()
	var ov_style := StyleBoxFlat.new()
	ov_style.bg_color = Color("#0f151f")
	ov_style.border_width_bottom = 1
	ov_style.border_color = Color("#1e293b")
	ov_style.content_margin_left = 8
	ov_style.content_margin_right = 8
	ov_style.content_margin_top = 3
	ov_style.content_margin_bottom = 3
	ov_panel.add_theme_stylebox_override("panel", ov_style)
	root_vbox.add_child(ov_panel)

	var ov_bar := HBoxContainer.new()
	ov_bar.add_theme_constant_override("separation", 8)
	ov_panel.add_child(ov_bar)

	var ov_lbl := Label.new()
	ov_lbl.text = "Overlays:"
	ov_lbl.add_theme_color_override("font_color", Color("#94a3b8"))
	ov_bar.add_child(ov_lbl)

	_add_toggle(ov_bar, "Biomes", true, func(v: bool) -> void: _canvas.show_biomes = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Tiles", true, func(v: bool) -> void: _canvas.show_tiles = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Entities", true, func(v: bool) -> void: _canvas.show_entities = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Exits & Locks", true, func(v: bool) -> void: _canvas.show_exits = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Channels", true, func(v: bool) -> void: _canvas.show_channels = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Terrain Masks", false, func(v: bool) -> void: _canvas.show_terrain_masks = v; _canvas.queue_redraw())
	_add_toggle(ov_bar, "Audit Badges", true, func(v: bool) -> void: _canvas.show_audit = v; _canvas.queue_redraw())

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ov_bar.add_child(spacer)

	_status_label = Label.new()
	_status_label.text = "Ready"
	_status_label.add_theme_color_override("font_color", Color("#a5f3fc"))
	ov_bar.add_child(_status_label)

	# 2. Main Split View: World Canvas (Left) + Inspector Tabs (Right)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(split)

	_canvas = WORLD_CANVAS_SCRIPT.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_stretch_ratio = 3.2
	_canvas.room_selected.connect(_on_room_selected)
	_canvas.room_moved.connect(_on_room_moved)
	_canvas.room_double_clicked.connect(_on_room_double_clicked)
	split.add_child(_canvas)

	var insp_panel := PanelContainer.new()
	var insp_style := StyleBoxFlat.new()
	insp_style.bg_color = Color("#111722")
	insp_style.border_width_left = 1
	insp_style.border_color = Color("#243247")
	insp_style.content_margin_left = 6
	insp_style.content_margin_right = 6
	insp_style.content_margin_top = 4
	insp_style.content_margin_bottom = 6
	insp_panel.add_theme_stylebox_override("panel", insp_style)
	insp_panel.custom_minimum_size = Vector2(310, 0)
	insp_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(insp_panel)

	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	insp_panel.add_child(_tabs)

	_build_room_tab()
	_build_world_tab()
	_build_audit_tab()
	_build_terrain_tab()


func _build_room_tab() -> void:
	var vb := VBoxContainer.new()
	vb.name = "Room"
	vb.add_theme_constant_override("separation", 6)
	_tabs.add_child(vb)

	_room_summary = RichTextLabel.new()
	_room_summary.bbcode_enabled = true
	_room_summary.fit_content = true
	_room_summary.custom_minimum_size = Vector2(0, 96)
	vb.add_child(_room_summary)

	var act_row := HBoxContainer.new()
	vb.add_child(act_row)
	_add_btn(act_row, "Focus Room", func() -> void:
		if _canvas.selected_room_id != "":
			_canvas.focus_on_room(_canvas.selected_room_id)
	)
	_add_btn(act_row, "Open Scene", _on_open_selected_scene)

	var l_hdr := Label.new()
	l_hdr.text = "Visible Tile Layers"
	l_hdr.add_theme_color_override("font_color", Color("#94a3b8"))
	vb.add_child(l_hdr)

	_layer_checks_box = VBoxContainer.new()
	var grid_l := GridContainer.new()
	grid_l.columns = 2
	_layer_checks_box.add_child(grid_l)
	for lname in PFRoomData.LAYER_ORDER:
		var cap_ln: String = lname
		var cb := CheckBox.new()
		cb.text = cap_ln
		cb.button_pressed = true
		cb.toggled.connect(func(v: bool) -> void:
			_canvas.visible_layers[cap_ln] = v
			_canvas.queue_redraw()
		)
		grid_l.add_child(cb)
	vb.add_child(_layer_checks_box)

	var e_hdr := Label.new()
	e_hdr.text = "Spawns, Exits & Entities"
	e_hdr.add_theme_color_override("font_color", Color("#94a3b8"))
	vb.add_child(e_hdr)

	_room_items_tree = Tree.new()
	_room_items_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_items_tree.hide_root = true
	vb.add_child(_room_items_tree)


func _build_world_tab() -> void:
	var vb := VBoxContainer.new()
	vb.name = "World"
	_tabs.add_child(vb)
	_world_summary = RichTextLabel.new()
	_world_summary.bbcode_enabled = true
	_world_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(_world_summary)


func _build_audit_tab() -> void:
	var vb := VBoxContainer.new()
	vb.name = "Audit"
	_tabs.add_child(vb)
	_audit_tree = Tree.new()
	_audit_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_audit_tree.hide_root = true
	_audit_tree.item_selected.connect(_on_audit_item_selected)
	vb.add_child(_audit_tree)


func _build_terrain_tab() -> void:
	var vb := VBoxContainer.new()
	vb.name = "Terrain"
	_tabs.add_child(vb)
	_terrain_summary = RichTextLabel.new()
	_terrain_summary.bbcode_enabled = true
	_terrain_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(_terrain_summary)


func _add_btn(parent: Control, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _add_toggle(parent: Control, txt: String, initial: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = txt
	c.button_pressed = initial
	c.toggled.connect(cb)
	parent.add_child(c)
	return c


func refresh_world_list(auto_load_first: bool = true) -> void:
	var prev_path: String = _world.source_path if _world != null else ""
	_manifests = PFWorldData.discover_world_manifests("res://worlds")
	_world_picker.clear()
	for i in _manifests.size():
		_world_picker.add_item(_manifests[i].replace("res://worlds/", ""), i)
	if _manifests.is_empty():
		_world_picker.add_item("(No res://worlds/*/world.json found)", 0)
		_set_status("No world.json found in res://worlds/")
		return
	var pick_idx: int = 0
	if prev_path != "":
		var found_i: int = _manifests.find(prev_path)
		if found_i >= 0:
			pick_idx = found_i
	_world_picker.select(pick_idx)
	if auto_load_first or _world == null:
		load_world_manifest(_manifests[pick_idx])


func load_world_manifest(path: String) -> bool:
	var loaded: PFWorldData = PFWorldData.load_from_json(path)
	if loaded == null:
		_set_status("Failed to load " + path)
		return false
	_world = loaded
	_snapshot_watched_mtimes()
	_report = PFWorldValidator.validate_world(_world)
	_canvas.set_world_data(_world, _report)
	if _canvas.selected_room_id == "" and _world.start_room_id != "":
		_canvas.selected_room_id = _world.start_room_id
	_refresh_all_inspector_tabs()
	_canvas.call_deferred("fit_all")
	var st: Dictionary = _report.get("stats", {}) as Dictionary
	_set_status("Loaded '%s' — %d rooms, %d errors, %d warnings" % [
		_world.title,
		int(st.get("room_count", 0)),
		int(st.get("error_count", 0)),
		int(st.get("warning_count", 0)),
	])
	return true


func reload_current_world() -> void:
	if _world != null and _world.source_path != "":
		load_world_manifest(_world.source_path)
	else:
		refresh_world_list(true)


func _process(delta: float) -> void:
	if not _live_watch or not visible or _world == null:
		return
	_watch_accum += delta
	if _watch_accum < 0.65:
		return
	_watch_accum = 0.0
	if _has_disk_changes():
		reload_current_world()


func _snapshot_watched_mtimes() -> void:
	_watched_mtimes.clear()
	if _world == null:
		return
	for p in _world.get_watched_file_paths():
		if FileAccess.file_exists(p):
			_watched_mtimes[p] = FileAccess.get_modified_time(p)


func _has_disk_changes() -> bool:
	if _world == null:
		return false
	for p in _world.get_watched_file_paths():
		if FileAccess.file_exists(p):
			var mt: int = FileAccess.get_modified_time(p)
			if int(_watched_mtimes.get(p, -1)) != mt:
				return true
	return false


func _on_world_selected(idx: int) -> void:
	if idx >= 0 and idx < _manifests.size():
		load_world_manifest(_manifests[idx])


func _on_room_selected(room_id: String) -> void:
	_refresh_room_tab(room_id)


func _on_room_moved(room_id: String, new_pos: Vector2i) -> void:
	if _world == null:
		return
	_world.set_room_world_pos(room_id, new_pos)
	_world.save_to_json()
	_snapshot_watched_mtimes()
	_report = PFWorldValidator.validate_world(_world)
	_canvas.set_validation_report(_report)
	_refresh_audit_tab()
	_set_status("Moved '%s' to (%d, %d) & saved world.json" % [room_id, new_pos.x, new_pos.y])


func _on_room_double_clicked(room_id: String) -> void:
	_canvas.focus_on_room(room_id)


func _on_auto_layout() -> void:
	if _world == null:
		return
	_world.auto_layout_rooms(4)
	_world.save_to_json()
	_snapshot_watched_mtimes()
	_report = PFWorldValidator.validate_world(_world)
	_canvas.set_world_data(_world, _report)
	_canvas.fit_all()
	_refresh_audit_tab()
	_set_status("Auto-layout applied & saved to world.json")


func _on_validate_clicked() -> void:
	if _world == null:
		return
	_report = PFWorldValidator.validate_world(_world)
	_canvas.set_validation_report(_report)
	_refresh_audit_tab()
	_tabs.current_tab = 2
	var st: Dictionary = _report.get("stats", {}) as Dictionary
	_set_status("Validation: %s (%d errors, %d warnings)" % [
		"PASS" if bool(_report.get("ok", false)) else "ISSUES FOUND",
		int(st.get("error_count", 0)),
		int(st.get("warning_count", 0)),
	])


func _on_rebuild_selected_room() -> void:
	if _world == null or _canvas.selected_room_id == "":
		return
	var room: PFRoomData = _world.get_room(_canvas.selected_room_id)
	if room == null:
		return
	var re: Dictionary = _world.get_room_entry(room.room_id)
	var target: String = String(re.get("scene_path", room.scene_path))
	if target == "":
		target = _world.base_dir.path_join("scenes/" + room.room_id + ".tscn")
	var res: Dictionary = PFWorldBuilder.build_and_save_room_scene(room, target, _world.terrain_ruleset, _world.biomes.get(room.biome, {}) as Dictionary)
	if bool(res.get("ok", false)):
		_set_status("Built room scene: " + String(res["path"]))
		if _editor_interface != null and _editor_interface.has_method("get_resource_filesystem"):
			_editor_interface.call("get_resource_filesystem").scan()
	else:
		_set_status("Build failed: " + String(res.get("error", "")))


func _on_rebuild_all_rooms() -> void:
	if _world == null:
		return
	var res: Dictionary = PFWorldBuilder.build_all_world_scenes(_world)
	var built: Array = res.get("built", []) as Array
	var failed: Array = res.get("failed", []) as Array
	_set_status("Built %d room scene(s) (%d failed)" % [built.size(), failed.size()])
	if _editor_interface != null and _editor_interface.has_method("get_resource_filesystem"):
		_editor_interface.call("get_resource_filesystem").scan()


func _on_export_map_png() -> void:
	if _world == null or get_viewport() == null:
		return
	var out_path: String = _world.base_dir.path_join(_world.world_id + "_overview.png")
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		_set_status("Export failed: no viewport image")
		return
	var rect: Rect2i = Rect2i(_canvas.get_global_rect())
	rect = rect.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if rect.size.x > 8 and rect.size.y > 8:
		img = img.get_region(rect)
	var err: Error = img.save_png(out_path)
	_set_status("Exported map PNG: " + out_path if err == OK else "PNG export failed: %d" % err)


func _on_open_selected_scene() -> void:
	if _world == null or _canvas.selected_room_id == "":
		return
	var room: PFRoomData = _world.get_room(_canvas.selected_room_id)
	if room == null:
		return
	var sp: String = room.scene_path
	if sp == "":
		sp = _world.base_dir.path_join("scenes/" + room.room_id + ".tscn")
	if _editor_interface != null and FileAccess.file_exists(sp):
		_editor_interface.call("open_scene_from_path", sp)
	else:
		_set_status("Scene not built yet (click Rebuild Room .tscn first)")


func _on_audit_item_selected() -> void:
	var item: TreeItem = _audit_tree.get_selected()
	if item == null:
		return
	var rid: String = String(item.get_metadata(0))
	if rid != "" and _world != null and _world.rooms.has(rid):
		_canvas.select_room(rid, true)
		_refresh_room_tab(rid)


func _refresh_all_inspector_tabs() -> void:
	_refresh_room_tab(_canvas.selected_room_id)
	_refresh_world_tab()
	_refresh_audit_tab()
	_refresh_terrain_tab()


func _refresh_room_tab(room_id: String) -> void:
	_room_items_tree.clear()
	if _world == null or not _world.rooms.has(room_id):
		_room_summary.text = "[color=#94a3b8]Select a room on the world canvas.[/color]"
		return
	var r: PFRoomData = _world.get_room(room_id)
	var wr: Rect2i = _world.get_room_world_rect(room_id)
	_room_summary.text = "[b][color=#7cf0e4]%s[/color][/b] (%s)\nBiome: [color=#fde68a]%s[/color] | Projection: [b]%s[/b]\nGrid: %dx%d (%dpx tiles) | World Pos: (%d, %d)" % [
		r.title, r.room_id, r.biome, r.projection, r.grid_w, r.grid_h, r.tile_size_px, wr.position.x, wr.position.y,
	]
	var root_it: TreeItem = _room_items_tree.create_item()
	var sp_branch := _room_items_tree.create_item(root_it)
	sp_branch.set_text(0, "Spawns (%d)" % r.spawns.size())
	for sp in r.spawns:
		var it := _room_items_tree.create_item(sp_branch)
		it.set_text(0, "%s  @ (%d, %d) [%s]" % [String(sp.get("id", "")), int(sp.get("x", 0)), int(sp.get("y", 0)), String(sp.get("facing", "right"))])
	var ex_branch := _room_items_tree.create_item(root_it)
	ex_branch.set_text(0, "Exits (%d)" % r.exits.size())
	for ex in r.exits:
		var lock: String = String(ex.get("requires_ability", ex.get("requires_flag", "")))
		var it2 := _room_items_tree.create_item(ex_branch)
		it2.set_text(0, "%s -> %s:%s%s" % [String(ex.get("id", "")), String(ex.get("to_room", "")), String(ex.get("to_spawn", "")), ("  [LOCK: %s]" % lock) if lock != "" else ""])
	var en_branch := _room_items_tree.create_item(root_it)
	en_branch.set_text(0, "Entities (%d)" % r.entities.size())
	for ent in r.entities:
		var it3 := _room_items_tree.create_item(en_branch)
		it3.set_text(0, "%s (%s) @ (%.1f, %.1f)" % [String(ent.get("id", "")), String(ent.get("kind", "")), float(ent.get("x", 0.0)), float(ent.get("y", 0.0))])
	if not r.channels.is_empty():
		var ch_branch := _room_items_tree.create_item(root_it)
		ch_branch.set_text(0, "Channels (%d)" % r.channels.size())
		for ch in r.channels:
			var it4 := _room_items_tree.create_item(ch_branch)
			it4.set_text(0, "%s: %s -> %s" % [String(ch.get("id", "")), String(ch.get("source", "")), String(ch.get("target", ""))])


func _refresh_world_tab() -> void:
	if _world == null:
		_world_summary.text = ""
		return
	var st: Dictionary = _report.get("stats", {}) as Dictionary
	var lines: PackedStringArray = [
		"[b][color=#7cf0e4]%s[/color][/b] (%s)" % [_world.title, _world.world_id],
		"Default Projection: [b]%s[/b] | Tile Size: %dpx" % [_world.default_projection, _world.tile_size_px],
		"Start Room: [color=#34d399]%s[/color] (spawn: %s)" % [_world.start_room_id, _world.start_spawn_id],
		"Rooms: %d | Reachable: %d (Ungated: %d)" % [int(st.get("room_count", 0)), int(st.get("reachable_rooms", 0)), int(st.get("ungated_rooms", 0))],
		"Exits: %d (Gated: %d) | Entities: %d" % [int(st.get("exit_count", 0)), int(st.get("gated_exit_count", 0)), int(st.get("entity_count", 0))],
		"\n[b]Biomes:[/b]",
	]
	for bid in _world.biomes.keys():
		var bd: Dictionary = _world.biomes[bid] as Dictionary
		var hex: String = "#" + (bd.get("accent", Color("#7cf0e4")) as Color).to_html(false)
		lines.append("  [color=%s]■[/color] %s (%s)" % [hex, String(bd.get("name", bid)), bid])
	if not _world.progression_abilities.is_empty():
		lines.append("\n[b]Progression Abilities:[/b] " + ", ".join(_world.progression_abilities))
	_world_summary.text = "\n".join(lines)


func _refresh_audit_tab() -> void:
	_audit_tree.clear()
	var root_it: TreeItem = _audit_tree.create_item()
	var errs: Array = _report.get("errors", []) as Array
	var warns: Array = _report.get("warnings", []) as Array
	if errs.is_empty() and warns.is_empty():
		var ok_it := _audit_tree.create_item(root_it)
		ok_it.set_text(0, "✓ All world checks passed (0 errors, 0 warnings)")
		ok_it.set_custom_color(0, Color("#34d399"))
		return
	for e_v in errs:
		var e: Dictionary = e_v as Dictionary
		var it := _audit_tree.create_item(root_it)
		it.set_text(0, "[ERR] [%s] %s" % [String(e.get("room_id", "world")), String(e.get("message", ""))])
		it.set_metadata(0, String(e.get("room_id", "")))
		it.set_custom_color(0, Color("#f87171"))
	for w_v in warns:
		var w: Dictionary = w_v as Dictionary
		var it2 := _audit_tree.create_item(root_it)
		it2.set_text(0, "[WARN] [%s] %s" % [String(w.get("room_id", "world")), String(w.get("message", ""))])
		it2.set_metadata(0, String(w.get("room_id", "")))
		it2.set_custom_color(0, Color("#fbbf24"))


func _refresh_terrain_tab() -> void:
	if _world == null or _world.terrain_ruleset == null:
		_terrain_summary.text = "[color=#94a3b8]No terrain ruleset loaded.[/color]"
		return
	var rs: PFTerrainRuleSet = _world.terrain_ruleset
	var lines: PackedStringArray = [
		"[b][color=#7cf0e4]%s[/color][/b]" % rs.ruleset_id,
		"Mode: [b]%s[/b] | Tile: %dpx | Atlas cols: %d" % [
			"47-Tile Blob (8-bit)" if rs.mask_mode == PFTerrainRuleSet.MaskMode.BLOB_47 else "16-Tile Cardinal (4-bit)",
			rs.tile_size_px,
			rs.atlas_columns,
		],
		"\n[b]Terrains & Peering Rules (Better-Terrain style):[/b]",
	]
	for tid in rs.terrains.keys():
		var rec: Dictionary = rs.terrains[tid] as Dictionary
		var hex: String = "#" + (rec.get("color", Color.WHITE) as Color).to_html(false)
		lines.append("  [color=%s]■[/color] #%d [b]%s[/b]  peers=%s  solid=%s" % [
			hex, int(tid), String(rec.get("name", "")), str(rec.get("peers_with", [])), str(rec.get("solid", true))
		])
	lines.append("\n[color=#94a3b8]Tip: toggle 'Terrain Masks' in toolbar and zoom in to inspect live autotile bitmasks per cell.[/color]")
	_terrain_summary.text = "\n".join(lines)


func _set_status(msg: String) -> void:
	if _status_label != null:
		_status_label.text = msg
