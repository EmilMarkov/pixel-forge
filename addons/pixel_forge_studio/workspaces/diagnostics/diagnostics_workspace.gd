@tool
class_name PFStudioDiagnosticsWorkspace
extends PFStudioWorkspaceBase
## Единое рабочее пространство Diagnostics (§§62-64, S18).
##
## Чётко различает Static Editor Data, Isolated Preview Simulation, Running Game (Disconnected без фиктивных метрик!)
## и Recorded Snapshot. Ограничивает историю событий (MAX_EVENTS = 500).

@onready var _source_status: Label = $SourceBanner/Row/SourceStatus
@onready var _pause_btn: Button = $SourceBanner/Row/PauseBtn
@onready var _clear_btn: Button = $SourceBanner/Row/ClearBtn
@onready var _copy_btn: Button = $SourceBanner/Row/CopyBtn
@onready var _src_opt: OptionButton = $FilterBar/SourceFilter
@onready var _mod_opt: OptionButton = $FilterBar/ModuleFilter
@onready var _search_edit: LineEdit = $FilterBar/SearchEdit
@onready var _events_tree: Tree = $MainTabs/EventInspector/EventsTree
@onready var _details_rtl: RichTextLabel = $MainTabs/EventInspector/DetailsRTL
@onready var _run_val_btn: Button = $MainTabs/ValidationSummary/ValActionRow/RunValBtn
@onready var _val_rtl: RichTextLabel = $MainTabs/ValidationSummary/ValRTL

var _sources: Array[String] = [
	"All",
	PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR,
	PFStudioDiagnosticsBus.SOURCE_ISOLATED_PREVIEW,
	PFStudioDiagnosticsBus.SOURCE_RUNNING_GAME,
	PFStudioDiagnosticsBus.SOURCE_RECORDED_SNAPSHOT,
]
var _modules: Array[String] = ["All", "StudioCore", "Documents", "Validation", "CombatPreview", "AnimationPreview", "Gameplay"]
var _selected_event: Dictionary = {}


func _ready() -> void:
	if _events_tree != null:
		_events_tree.set_column_title(0, "Time")
		_events_tree.set_column_title(1, "Data Source")
		_events_tree.set_column_title(2, "Module")
		_events_tree.set_column_title(3, "Event Type")
		_events_tree.set_column_title(4, "Entity")
		_events_tree.set_column_title(5, "Result")
		_events_tree.item_selected.connect(_on_event_selected)
	if _src_opt != null:
		_src_opt.clear()
		for s in _sources:
			_src_opt.add_item(s)
		_src_opt.item_selected.connect(func(_i: int) -> void: _refresh_events())
	if _mod_opt != null:
		_mod_opt.clear()
		for m in _modules:
			_mod_opt.add_item(m)
		_mod_opt.item_selected.connect(func(_i: int) -> void: _refresh_events())
	if _search_edit != null:
		_search_edit.text_changed.connect(func(_s: String) -> void: _refresh_events())
	if _pause_btn != null:
		_pause_btn.toggled.connect(func(on: bool) -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null:
				ctx.diagnostics_bus.set_paused(on)
		)
	if _clear_btn != null:
		_clear_btn.pressed.connect(func() -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null:
				ctx.diagnostics_bus.clear()
				_refresh_events()
		)
	if _copy_btn != null:
		_copy_btn.pressed.connect(func() -> void:
			if not _selected_event.is_empty():
				DisplayServer.clipboard_set(JSON.stringify(_selected_event, "  "))
		)
	if _run_val_btn != null:
		_run_val_btn.pressed.connect(_on_run_project_validation)


func setup_workspace(ctx: Object, desc: PFStudioWorkspaceDescriptor) -> void:
	super.setup_workspace(ctx, desc)
	var sctx: PFStudioContext = ctx as PFStudioContext
	if sctx != null and sctx.diagnostics_bus != null:
		if not sctx.diagnostics_bus.event_recorded.is_connected(_on_bus_event_recorded):
			sctx.diagnostics_bus.event_recorded.connect(_on_bus_event_recorded)


func on_activate() -> void:
	super.on_activate()
	refresh_workspace()


func refresh_workspace() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	if _source_status != null:
		var rg: String = "Connected" if ctx.diagnostics_bus.is_running_game_connected() else "Disconnected (EditorDebuggerPlugin ready — 0 fake metrics)"
		_source_status.text = "Static Editor: Active · Isolated Preview: On-Demand · Running Game: %s · Events: %d/%d" % [
			rg, ctx.diagnostics_bus.get_event_count(), PFStudioDiagnosticsBus.MAX_EVENTS
		]
	_refresh_events()
	_refresh_validation_summary()


func _on_bus_event_recorded(_entry: Dictionary) -> void:
	if is_workspace_active:
		refresh_workspace()


func _refresh_events() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _events_tree == null or ctx == null:
		return
	_events_tree.clear()
	var root: TreeItem = _events_tree.create_item()
	var sf: String = _sources[clampi(_src_opt.selected, 0, _sources.size() - 1)] if _src_opt != null else "All"
	var mf: String = _modules[clampi(_mod_opt.selected, 0, _modules.size() - 1)] if _mod_opt != null else "All"
	var q: String = _search_edit.text if _search_edit != null else ""
	var evs: Array[Dictionary] = ctx.diagnostics_bus.get_events(sf, mf, "", q)

	for i in range(evs.size() - 1, -1, -1):
		var e: Dictionary = evs[i]
		var it: TreeItem = _events_tree.create_item(root)
		it.set_text(0, String(e["timestamp"]))
		it.set_text(1, String(e["data_source"]))
		it.set_text(2, String(e["module"]))
		it.set_text(3, String(e["event_type"]))
		it.set_text(4, String(e["entity"]))
		it.set_text(5, String(e["result"]))
		it.set_metadata(0, e)
		var cat: String = String(e.get("category", "info"))
		if cat == "error":
			it.set_custom_color(3, PFStudioTheme.ROLE_ERROR)
		elif cat == "warning":
			it.set_custom_color(3, PFStudioTheme.ROLE_WARNING)


func _on_event_selected() -> void:
	if _events_tree == null or _details_rtl == null:
		return
	var sel: TreeItem = _events_tree.get_selected()
	if sel == null:
		return
	var meta: Variant = sel.get_metadata(0)
	if meta is Dictionary:
		_selected_event = meta as Dictionary
		_details_rtl.text = "[b]Event #%d[/b] (%s · %s)\n[b]Module:[/b] %s | [b]Type:[/b] %s | [b]Entity:[/b] %s (id=%d)\n[b]Result:[/b] %s\n[b]Payload:[/b] %s" % [
			int(_selected_event.get("seq", 0)),
			String(_selected_event.get("timestamp", "")),
			String(_selected_event.get("data_source", "")),
			String(_selected_event.get("module", "")),
			String(_selected_event.get("event_type", "")),
			String(_selected_event.get("entity", "")),
			int(_selected_event.get("instance_id", 0)),
			String(_selected_event.get("result", "")),
			str(_selected_event.get("data", {})),
		]


func _on_run_project_validation() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	ctx.validation_service.validate_indexed_project(ctx.resource_index)
	_refresh_validation_summary()


func _refresh_validation_summary() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _val_rtl == null or ctx == null:
		return
	var issues: Array[Dictionary] = ctx.validation_service.get_last_project_issues()
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	var lines: Array[String] = [
		"[b]Project Validation Summary[/b] — Errors: %d | Warnings: %d | Info: %d" % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
	]
	for it in issues:
		lines.append("  [%s] %s (%s): %s" % [
			String(it["severity"]).to_upper(), String(it["code"]),
			String(it.get("source_path", "")).get_file(), String(it["message"])
		])
	if issues.is_empty():
		lines.append("[color=#57d48b]0 project validation issues (run button above to scan all indexed resources).[/color]")
	_val_rtl.text = "\n".join(lines)
