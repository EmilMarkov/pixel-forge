@tool
class_name PFStudioResourceBrowser
extends VBoxContainer
## Единый браузер ресурсов Pixel Forge Studio (§§29-30, S08).
## Scene-First: структура определена в `resource_browser.tscn`.

signal resource_open_requested(path: String)
signal resource_selected(entry: Dictionary)

@onready var _refresh_btn: Button = $HeaderRow/RefreshBtn
@onready var _new_btn: MenuButton = $HeaderRow/NewBtn
@onready var _search_edit: LineEdit = $SearchRow/SearchEdit
@onready var _fav_btn: Button = $SearchRow/FavBtn
@onready var _category_opt: OptionButton = $FilterRow/CategoryOption
@onready var _folder_opt: OptionButton = $FilterRow/FolderOption
@onready var _view_tabs: TabBar = $ViewTabs
@onready var _tree: Tree = $ResourceTree
@onready var _footer_lbl: Label = $FooterLabel
@onready var _ctx_menu: PopupMenu = $ContextMenu

var _ctx: PFStudioContext = null
var _category_filter: String = "All"
var _folder_filter: String = ""
var _selected_path: String = ""
var _categories: Array[String] = ["All", "Gameplay", "Combat", "Animation"]
var _folders: Array[String] = [""]
var _new_templates: Array[Dictionary] = [
	{"label": "Gameplay Ability (.tres)", "script": "res://addons/pixel_forge/gameplay/abilities/pf_gameplay_ability.gd", "dir": "res://game/resources/gameplay", "prefix": "new_ability"},
	{"label": "Gameplay Effect (.tres)", "script": "res://addons/pixel_forge/gameplay/effects/pf_gameplay_effect.gd", "dir": "res://game/resources/gameplay", "prefix": "new_effect"},
	{"label": "Attack Definition (.tres)", "script": "res://addons/pixel_forge/combat/attacks/pf_attack_definition.gd", "dir": "res://game/resources/combat", "prefix": "new_attack"},
	{"label": "Combo Definition (.tres)", "script": "res://addons/pixel_forge/combat/combos/pf_combo_definition.gd", "dir": "res://game/resources/combat", "prefix": "new_combo"},
	{"label": "Damage Profile (.tres)", "script": "res://addons/pixel_forge/combat/resolution/pf_damage_profile.gd", "dir": "res://game/resources/combat", "prefix": "new_damage_profile"},
	{"label": "Defense Profile (.tres)", "script": "res://addons/pixel_forge/combat/defense/pf_defense_profile.gd", "dir": "res://game/resources/combat", "prefix": "new_defense_profile"},
	{"label": "Pixel Pose Clip (.tres)", "script": "res://addons/pixel_forge/animation/skinning/pf_pixel_pose_clip.gd", "dir": "res://game/resources/animation", "prefix": "new_pose_clip"},
]


func _ready() -> void:
	_setup_static_controls()


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx
	if not is_node_ready():
		await ready
	if _ctx != null and _ctx.resource_index != null:
		if not _ctx.resource_index.index_updated.is_connected(_on_index_updated):
			_ctx.resource_index.index_updated.connect(_on_index_updated)
		_ctx.resource_index.ensure_indexed()
	_rebuild_folders()
	refresh_list()


func set_default_category_for_workspace(workspace_id: String) -> void:
	var want: String = "All"
	match workspace_id:
		"gameplay": want = "Gameplay"
		"combat": want = "Combat"
		"animation": want = "Animation"
		_: want = "All"
	_category_filter = want
	if _category_opt != null:
		var idx: int = _categories.find(want)
		if idx >= 0:
			_category_opt.selected = idx
	refresh_list()


func refresh_list() -> void:
	if _tree == null or _ctx == null or _ctx.resource_index == null:
		return
	_tree.clear()
	var root: TreeItem = _tree.create_item()
	var search_q: String = _search_edit.text if _search_edit != null else ""
	var tab_idx: int = _view_tabs.current_tab if _view_tabs != null else 0
	var fav_only: bool = (_fav_btn != null and _fav_btn.button_pressed) or tab_idx == 2

	var entries: Array[Dictionary] = []
	if tab_idx == 1:
		# Вкладка Recent
		for p in _ctx.resource_index.get_recent_paths():
			var e: Dictionary = _ctx.resource_index.get_entry(p)
			if not e.is_empty():
				if search_q == "" or String(e["display_name"]).to_lower().find(search_q.to_lower()) >= 0:
					entries.append(e)
	else:
		entries = _ctx.resource_index.query(search_q, _category_filter, "", _folder_filter, fav_only)

	var cat_groups: Dictionary = {}
	for e in entries:
		var cat: String = String(e.get("category", "Other"))
		var parent_item: TreeItem = root
		if _category_filter == "All" and tab_idx == 0:
			if not cat_groups.has(cat):
				var grp: TreeItem = _tree.create_item(root)
				grp.set_text(0, cat)
				grp.set_text(1, "")
				grp.set_selectable(0, false)
				grp.set_selectable(1, false)
				grp.set_custom_color(0, PFStudioTheme.COL_ACCENT)
				cat_groups[cat] = grp
			parent_item = cat_groups[cat] as TreeItem

		var item: TreeItem = _tree.create_item(parent_item)
		var path_s: String = String(e.get("path", ""))
		var star: String = "★ " if _ctx.resource_index.is_favorite(path_s) else ""
		var errs: int = int(e.get("errors", 0))
		var warns: int = int(e.get("warnings", 0))
		var badge: String = ""
		if errs > 0:
			badge = " [E:%d]" % errs
		elif warns > 0:
			badge = " [W:%d]" % warns
		item.set_text(0, "%s%s%s" % [star, String(e.get("display_name", "")), badge])
		item.set_text(1, String(e.get("type_label", e.get("type_name", ""))))
		item.set_tooltip_text(0, "%s\n%s" % [String(e.get("type_name", "")), path_s])
		item.set_metadata(0, e)
		if errs > 0:
			item.set_custom_color(0, PFStudioTheme.ROLE_ERROR)
		elif warns > 0:
			item.set_custom_color(0, PFStudioTheme.ROLE_WARNING)
		if path_s == _selected_path:
			item.select(0)

	if _footer_lbl != null:
		_footer_lbl.text = "%d shown (scan %.1f ms)" % [entries.size(), _ctx.resource_index.get_last_scan_ms()]


func _setup_static_controls() -> void:
	if _tree != null:
		_tree.set_column_title(0, "Resource")
		_tree.set_column_title(1, "Type")
		_tree.set_column_expand(0, true)
		_tree.set_column_expand(1, false)
		_tree.set_column_custom_minimum_width(1, 86)
		_tree.item_selected.connect(_on_tree_item_selected)
		_tree.item_activated.connect(_on_tree_item_activated)
		_tree.item_mouse_selected.connect(_on_tree_mouse_selected)
		_tree.allow_rmb_select = true

	if _category_opt != null:
		_category_opt.clear()
		for c in _categories:
			_category_opt.add_item(c)
		_category_opt.item_selected.connect(func(i: int) -> void:
			_category_filter = _categories[clampi(i, 0, _categories.size() - 1)]
			refresh_list()
		)

	if _folder_opt != null:
		_folder_opt.item_selected.connect(func(i: int) -> void:
			_folder_filter = _folders[clampi(i, 0, _folders.size() - 1)]
			refresh_list()
		)

	if _search_edit != null:
		_search_edit.text_changed.connect(func(_s: String) -> void: refresh_list())
	if _fav_btn != null:
		_fav_btn.toggled.connect(func(_on: bool) -> void: refresh_list())
	if _view_tabs != null:
		_view_tabs.tab_changed.connect(func(_i: int) -> void: refresh_list())
	if _refresh_btn != null:
		_refresh_btn.pressed.connect(func() -> void:
			if _ctx != null and _ctx.resource_index != null:
				_ctx.resource_index.rebuild_index()
				_rebuild_folders()
				refresh_list()
		)

	if _new_btn != null:
		var pop: PopupMenu = _new_btn.get_popup()
		pop.clear()
		for i in _new_templates.size():
			pop.add_item(String(_new_templates[i]["label"]), i)
		if not pop.id_pressed.is_connected(_on_create_resource_template):
			pop.id_pressed.connect(_on_create_resource_template)

	if _ctx_menu != null:
		_ctx_menu.clear()
		_ctx_menu.add_item("Open in Studio", 0)
		_ctx_menu.add_item("Toggle Favorite (★)", 1)
		_ctx_menu.add_item("Duplicate Resource", 2)
		_ctx_menu.add_separator()
		_ctx_menu.add_item("Reveal in FileSystem", 3)
		_ctx_menu.add_item("Copy Resource Path", 4)
		_ctx_menu.add_item("Inspect in Godot Inspector", 5)
		_ctx_menu.id_pressed.connect(_on_context_menu_action)


func _rebuild_folders() -> void:
	if _folder_opt == null or _ctx == null or _ctx.resource_index == null:
		return
	_folder_opt.clear()
	_folders = [""]
	_folder_opt.add_item("All Folders")
	for f in _ctx.resource_index.get_folders():
		_folders.append(f)
		_folder_opt.add_item(f.replace("res://game/resources", "resources"))


func _on_index_updated(_total: int) -> void:
	_rebuild_folders()
	refresh_list()


func _on_tree_item_selected() -> void:
	var it: TreeItem = _tree.get_selected()
	if it == null:
		return
	var meta: Variant = it.get_metadata(0)
	if meta is Dictionary:
		var d: Dictionary = meta as Dictionary
		_selected_path = String(d.get("path", ""))
		resource_selected.emit(d)


func _on_tree_item_activated() -> void:
	var it: TreeItem = _tree.get_selected()
	if it == null:
		return
	var meta: Variant = it.get_metadata(0)
	if meta is Dictionary:
		var p: String = String((meta as Dictionary).get("path", ""))
		if p != "":
			resource_open_requested.emit(p)
			if _ctx != null:
				_ctx.open_resource_in_studio(p)


func _on_tree_mouse_selected(pos: Vector2, button_index: int) -> void:
	if button_index == MOUSE_BUTTON_RIGHT and _ctx_menu != null:
		_on_tree_item_selected()
		if _selected_path != "":
			_ctx_menu.position = Vector2i(_tree.get_screen_position() + pos)
			_ctx_menu.popup()


func _on_context_menu_action(id: int) -> void:
	if _selected_path == "" or _ctx == null:
		return
	match id:
		0:
			_ctx.open_resource_in_studio(_selected_path)
		1:
			_ctx.resource_index.toggle_favorite(_selected_path)
			refresh_list()
		2:
			_duplicate_resource(_selected_path)
		3:
			_ctx.reveal_in_filesystem(_selected_path)
		4:
			DisplayServer.clipboard_set(_selected_path)
			_ctx.post_status("Copied path: " + _selected_path)
		5:
			var r: Resource = ResourceLoader.load(_selected_path)
			if r != null:
				_ctx.inspect_in_godot_inspector(r)


func _duplicate_resource(src_path: String) -> void:
	if not ResourceLoader.exists(src_path):
		return
	var res: Resource = ResourceLoader.load(src_path)
	if res == null:
		return
	var dup: Resource = res.duplicate(true)
	var base: String = src_path.get_basename()
	var n: int = 1
	var dst: String = "%s_copy%d.tres" % [base, n]
	while FileAccess.file_exists(dst):
		n += 1
		dst = "%s_copy%d.tres" % [base, n]
	if ResourceSaver.save(dup, dst) == OK:
		_ctx.resource_index.update_file(dst)
		_ctx.open_resource_in_studio(dst)
		_ctx.post_status("Duplicated resource: " + dst, "ok")


func _on_create_resource_template(idx: int) -> void:
	if _ctx == null or idx < 0 or idx >= _new_templates.size():
		return
	var tmpl: Dictionary = _new_templates[idx]
	var scr: Script = _ctx.module_bridge.load_optional_script(String(tmpl["script"]))
	if scr == null:
		_ctx.post_status("Required Framework script missing: " + String(tmpl["script"]), "warning")
		return
	var inst: Variant = scr.new()
	if not (inst is Resource):
		return
	var res: Resource = inst as Resource
	var dir_p: String = String(tmpl["dir"])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	var n: int = 1
	var prefix: String = String(tmpl["prefix"])
	var dst: String = dir_p.path_join("%s_%02d.tres" % [prefix, n])
	while FileAccess.file_exists(dst):
		n += 1
		dst = dir_p.path_join("%s_%02d.tres" % [prefix, n])
	res.resource_name = dst.get_file().get_basename()
	if ResourceSaver.save(res, dst) == OK:
		_ctx.resource_index.update_file(dst)
		_ctx.open_resource_in_studio(dst)
		_ctx.post_status("Created new resource: " + dst, "ok")
