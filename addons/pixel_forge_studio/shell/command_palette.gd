@tool
class_name PFStudioCommandPalette
extends PanelContainer
## Command Palette Pixel Forge Studio (§34, S11): поиск команд, ресурсов, Workspaces и недавних документов.

signal palette_closed()

@onready var _query_edit: LineEdit = $VBox/QueryEdit
@onready var _results: ItemList = $VBox/ResultsList
@onready var _close_btn: Button = $VBox/HeaderRow/CloseBtn

var _ctx: PFStudioContext = null
var _items: Array[Dictionary] = []


func _ready() -> void:
	add_theme_stylebox_override("panel", PFStudioTheme.make_panel_style(PFStudioTheme.COL_BG_HEADER, PFStudioTheme.COL_ACCENT, 10, 5))
	if _query_edit != null:
		_query_edit.text_changed.connect(func(_s: String) -> void: _rebuild_results())
		_query_edit.text_submitted.connect(func(_s: String) -> void: execute_selected())
		_query_edit.gui_input.connect(_on_query_gui_input)
	if _results != null:
		_results.item_activated.connect(func(_idx: int) -> void: execute_selected())
	if _close_btn != null:
		_close_btn.pressed.connect(close_palette)


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx


func open_palette(initial_query: String = "") -> void:
	visible = true
	if _query_edit != null:
		_query_edit.text = initial_query
		_query_edit.grab_focus()
		_query_edit.caret_column = initial_query.length()
	_rebuild_results()


func close_palette() -> void:
	visible = false
	palette_closed.emit()


func _rebuild_results() -> void:
	if _results == null or _ctx == null:
		return
	_results.clear()
	_items.clear()
	var q: String = _query_edit.text.strip_edges() if _query_edit != null else ""
	var active_ws: String = _ctx.workspace_manager.get_active_workspace_id()

	# 1. Команды из CommandRegistry
	for cmd in _ctx.command_registry.search(q, active_ws):
		var sc: String = String(cmd.get("shortcut", ""))
		var label: String = "[CMD · %s] %s%s" % [String(cmd["category"]), String(cmd["display_name"]), ("   (%s)" % sc) if sc != "" else ""]
		_items.append({"kind": "command", "id": String(cmd["command_id"]), "enabled": bool(cmd["enabled"])})
		var idx: int = _results.add_item(label)
		_results.set_item_disabled(idx, not bool(cmd["enabled"]))

	# 2. Проиндексированные ресурсы
	var res_hits: Array[Dictionary] = _ctx.resource_index.query(q)
	var limit: int = mini(25, res_hits.size())
	for i in limit:
		var e: Dictionary = res_hits[i]
		_items.append({"kind": "resource", "path": String(e["path"])})
		_results.add_item("[RES · %s] %s — %s" % [String(e["category"]), String(e["display_name"]), String(e["path"])])

	if _results.item_count > 0:
		_results.select(0)


func execute_selected() -> bool:
	if _results == null or _ctx == null:
		return false
	var sel: PackedInt32Array = _results.get_selected_items()
	if sel.is_empty():
		return false
	var idx: int = sel[0]
	if idx < 0 or idx >= _items.size():
		return false
	var it: Dictionary = _items[idx]
	close_palette()
	if String(it["kind"]) == "command":
		var res: Dictionary = _ctx.command_registry.execute(String(it["id"]), _ctx.workspace_manager.get_active_workspace_id())
		return bool(res.get("ok", false))
	elif String(it["kind"]) == "resource":
		return _ctx.open_resource_in_studio(String(it["path"])) != null
	return false


func _on_query_gui_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not (ev as InputEventKey).pressed:
		return
	var ke: InputEventKey = ev as InputEventKey
	if ke.keycode == KEY_ESCAPE:
		close_palette()
		accept_event()
	elif ke.keycode == KEY_DOWN and _results != null and _results.item_count > 0:
		var sel: PackedInt32Array = _results.get_selected_items()
		var next_i: int = mini(_results.item_count - 1, (sel[0] + 1) if not sel.is_empty() else 0)
		_results.select(next_i)
		_results.ensure_current_is_visible()
		accept_event()
	elif ke.keycode == KEY_UP and _results != null and _results.item_count > 0:
		var sel: PackedInt32Array = _results.get_selected_items()
		var prev_i: int = maxi(0, (sel[0] - 1) if not sel.is_empty() else 0)
		_results.select(prev_i)
		_results.ensure_current_is_visible()
		accept_event()
