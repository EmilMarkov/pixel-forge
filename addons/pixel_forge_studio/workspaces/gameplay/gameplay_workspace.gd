@tool
class_name PFStudioGameplayWorkspace
extends PFStudioWorkspaceBase
## Рабочее пространство Gameplay (§§50-53, S15, Golden Workflow A).
##
## Редактирует реальные GAS Resources (`PFGameplayAbility`, `PFGameplayEffect`, `PFAttributeDefinition`)
## с Undo/Redo, Save, Validation, иерархическим Gameplay Tag Browser (поиск, дочерние теги, поиск использований)
## и read-only Dependency Graph!

@onready var _header_lbl: Label = $TopBar/HeaderLabel
@onready var _save_btn: Button = $TopBar/SaveBtn
@onready var _val_btn: Button = $TopBar/ValidateBtn
@onready var _editor_box: VBoxContainer = $CenterTabs/ResourceEditor/EditorBox
@onready var _tag_search: LineEdit = $CenterTabs/TagBrowser/TagBar/TagSearch
@onready var _find_usage_btn: Button = $CenterTabs/TagBrowser/TagBar/FindUsageBtn
@onready var _tag_tree: Tree = $CenterTabs/TagBrowser/TagSplit/TagTree
@onready var _tag_detail: RichTextLabel = $CenterTabs/TagBrowser/TagSplit/TagDetailRTL
@onready var _dep_graph: PFStudioGraphEditor = $CenterTabs/DependencyGraph

var _active_doc: PFStudioDocument = null
var _tag_registry: Object = null
var _selected_tag: String = ""
var _bottom_panel: RichTextLabel = null


func _ready() -> void:
	if _save_btn != null:
		_save_btn.pressed.connect(func() -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null and _active_doc != null:
				ctx.document_manager.save_document(_active_doc.document_id)
		)
	if _val_btn != null:
		_val_btn.pressed.connect(func() -> void:
			var ctx: PFStudioContext = studio_context as PFStudioContext
			if ctx != null and _active_doc != null:
				ctx.validate_document(_active_doc)
		)
	if _tag_search != null:
		_tag_search.text_changed.connect(func(_s: String) -> void: _rebuild_tag_tree())
	if _tag_tree != null:
		_tag_tree.set_column_title(0, "Tag Hierarchy")
		_tag_tree.set_column_title(1, "Full Tag")
		_tag_tree.item_selected.connect(_on_tag_selected)
	if _find_usage_btn != null:
		_find_usage_btn.pressed.connect(_on_find_tag_usages)


func setup_workspace(ctx: Object, desc: PFStudioWorkspaceDescriptor) -> void:
	super.setup_workspace(ctx, desc)
	var sctx: PFStudioContext = ctx as PFStudioContext
	if sctx != null and sctx.module_bridge != null:
		var reg_scr: Script = sctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/tags/pf_gameplay_tag_registry.gd")
		if reg_scr != null and reg_scr.has_method("create_default_registry"):
			_tag_registry = reg_scr.call("create_default_registry") as Object
	if _dep_graph != null and sctx != null:
		_dep_graph.setup(sctx)
	_bottom_panel = RichTextLabel.new()
	_bottom_panel.name = "GameplayValidationSummary"
	_bottom_panel.bbcode_enabled = true
	_bottom_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bottom_panel.text = "Gameplay Validation & Summary: open a PFGameplayAbility or PFGameplayEffect resource."


func on_activate() -> void:
	super.on_activate()
	_rebuild_tag_tree()
	if _active_doc == null:
		_auto_open_first_gameplay_resource()
	_rebuild_resource_editor()


func on_dispose() -> void:
	super.on_dispose()
	if _bottom_panel != null and is_instance_valid(_bottom_panel):
		if _bottom_panel.get_parent() != null:
			_bottom_panel.get_parent().remove_child(_bottom_panel)
		_bottom_panel.queue_free()
	_bottom_panel = null


func get_bottom_panel_control() -> Control:
	return _bottom_panel


func open_document(doc: Object) -> bool:
	var sdoc: PFStudioDocument = doc as PFStudioDocument
	if sdoc == null or sdoc.resource == null:
		return false
	_active_doc = sdoc
	active_document_id = sdoc.document_id
	_rebuild_resource_editor()
	if _dep_graph != null:
		_dep_graph.load_dependency_graph(sdoc.resource)
	return true


func on_validation_updated(issues: Array[Dictionary]) -> void:
	if _bottom_panel == null:
		return
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	var lines: Array[String] = [
		"[b]Gameplay Validation[/b] — Errors: %d | Warnings: %d | Info: %d" % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
	]
	for it in issues:
		lines.append("  [%s] %s: %s" % [String(it["severity"]).to_upper(), String(it["code"]), String(it["message"])])
	if issues.is_empty():
		lines.append("[color=#57d48b]OK — 0 validation issues.[/color]")
	_bottom_panel.text = "\n".join(lines)


func refresh_workspace() -> void:
	_rebuild_resource_editor()


func _auto_open_first_gameplay_resource() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if ctx == null:
		return
	var found: Array[Dictionary] = ctx.resource_index.query("", "Gameplay")
	if not found.is_empty():
		var d: PFStudioDocument = ctx.document_manager.open_resource_path(String(found[0]["path"]), "gameplay")
		if d != null:
			open_document(d)


func _rebuild_resource_editor() -> void:
	if _editor_box == null:
		return
	for ch in _editor_box.get_children():
		ch.queue_free()
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _active_doc == null or _active_doc.resource == null or ctx == null:
		if _header_lbl != null:
			_header_lbl.text = "Gameplay Workspace — Open an Ability, Effect, or Attribute from Resource Library"
		var hint := Label.new()
		hint.text = "Double-click any PFGameplayAbility, PFGameplayEffect, or PFAttributeDefinition in the left Resource Library."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD
		_editor_box.add_child(hint)
		return

	var res: Resource = _active_doc.resource
	var cls: String = _active_doc.resource_type
	if _header_lbl != null:
		_header_lbl.text = "%s — %s (%s)" % [cls, _active_doc.display_name, _active_doc.resource_path]

	var ro: bool = _active_doc.is_read_only or _active_doc.is_imported
	var ur: PFStudioUndoRedoService = ctx.undo_redo
	var on_mod := func() -> void:
		ctx.document_manager.mark_dirty(_active_doc.document_id, true)
		ctx.validate_document(_active_doc)
		if _dep_graph != null:
			_dep_graph.load_dependency_graph(res)

	var known_tags: PackedStringArray = _tag_registry.call("search", "") as PackedStringArray if (_tag_registry != null and _tag_registry.has_method("search")) else PackedStringArray()

	if PFStudioModuleBridge.is_script_class(res, "PFGameplayAbility"):
		_add_heading("Ability Structure & Activation (§51)")
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Ability ID", res, &"ability_id", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Display Name", res, &"display_name", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_number_row("Cooldown (s)", res, &"cooldown_sec", ur, 0.0, 120.0, 0.05, "s", false, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_number_row("Duration (s)", res, &"duration_sec", ur, 0.0, 120.0, 0.05, "s", false, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_enum_row("Commit Policy", res, &"commit_policy", ["On Activation", "Explicit Task", "On Event"], ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_enum_row("Refund Policy", res, &"refund_policy", ["No Refund", "Full On Cancel", "Custom Refund"], ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_enum_row("Retrigger Policy", res, &"retrigger_policy", ["Reject Active", "Cancel & Restart", "Allow Parallel"], ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_costs_dict_editor("Ability Costs (Attributes)", res, &"costs", ur, ro, on_mod))

		_add_heading("Tags, Animation & Cues")
		_editor_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Cooldown Tags", res, &"cooldown_tags", known_tags, ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Required Source Tags", res, &"required_tags", known_tags, ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Blocked Source Tags", res, &"blocked_tags", known_tags, ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Granted Active Tags", res, &"granted_tags_while_active", known_tags, ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Cue On Activate", res, &"cue_tag_on_activate", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Cue On Trigger", res, &"cue_tag_on_trigger", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Animation Clip", res, &"animation_clip", ur, ro, "", on_mod))
	elif PFStudioModuleBridge.is_script_class(res, "PFGameplayEffect"):
		_add_heading("Gameplay Effect Configuration")
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Effect ID", res, &"effect_id", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_string_row("Display Name", res, &"display_name", ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_enum_row("Duration Policy", res, &"duration_policy", ["Instant", "Has Duration", "Infinite"], ur, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_number_row("Duration (s)", res, &"duration_sec", ur, 0.0, 600.0, 0.05, "s", false, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_number_row("Period (s)", res, &"period_sec", ur, 0.0, 60.0, 0.05, "s", false, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_number_row("Max Stacks", res, &"max_stacks", ur, 1, 99, 1, "", true, ro, "", on_mod))
		_editor_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Granted Tags", res, &"granted_tags", known_tags, ur, ro, "", on_mod))
	else:
		var lbl := Label.new()
		lbl.text = "Use the right-hand Context Inspector to edit properties of %s." % cls
		_editor_box.add_child(lbl)


func _rebuild_tag_tree() -> void:
	if _tag_tree == null or _tag_registry == null or not _tag_registry.has_method("search"):
		return
	_tag_tree.clear()
	var root: TreeItem = _tag_tree.create_item()
	var q: String = _tag_search.text.strip_edges().to_lower() if _tag_search != null else ""
	var tags: PackedStringArray = _tag_registry.call("search", q) as PackedStringArray
	var by_path: Dictionary = {}
	for full_t in tags:
		var parts: PackedStringArray = String(full_t).split(".")
		var parent: TreeItem = root
		var acc: String = ""
		for i in parts.size():
			var seg: String = String(parts[i])
			acc = seg if i == 0 else (acc + "." + seg)
			if not by_path.has(acc):
				var it: TreeItem = _tag_tree.create_item(parent)
				it.set_text(0, seg)
				it.set_text(1, acc)
				it.set_metadata(0, acc)
				by_path[acc] = it
			parent = by_path[acc] as TreeItem


func _on_tag_selected() -> void:
	if _tag_tree == null or _tag_detail == null:
		return
	var sel: TreeItem = _tag_tree.get_selected()
	if sel == null:
		return
	_selected_tag = String(sel.get_metadata(0))
	var children_tags: Array[String] = []
	if _tag_registry != null and _tag_registry.has_method("search"):
		var all_t: PackedStringArray = _tag_registry.call("search", _selected_tag + ".") as PackedStringArray
		for ct in all_t:
			children_tags.append(String(ct))
	var lines: Array[String] = [
		"[b]Selected Tag:[/b] [color=#5bc0eb]%s[/color]" % _selected_tag,
		"[b]Registration Source:[/b] Default PFGameplayTagRegistry",
		"[b]Child Tags (%d):[/b] %s" % [children_tags.size(), ", ".join(children_tags) if not children_tags.is_empty() else "None"],
		"",
		"Click [b]Find Usages[/b] to scan indexed project .tres files for references to this tag.",
	]
	_tag_detail.text = "\n".join(lines)


func _on_find_tag_usages() -> void:
	var ctx: PFStudioContext = studio_context as PFStudioContext
	if _selected_tag == "" or _tag_detail == null or ctx == null:
		return
	var hits: Array[String] = []
	for e in ctx.resource_index.get_all_entries():
		var p: String = String(e["path"])
		var fa := FileAccess.open(p, FileAccess.READ)
		if fa == null:
			continue
		var txt: String = fa.get_as_text()
		fa.close()
		if txt.find(_selected_tag) >= 0:
			hits.append("  • [%s] %s (%s)" % [String(e["type_name"]), String(e["display_name"]), p])
	var header: String = "[b]Usages of '%s' across %d indexed resources: %d matches[/b]\n" % [
		_selected_tag, ctx.resource_index.get_all_entries().size(), hits.size()
	]
	_tag_detail.text = header + ("\n".join(hits) if not hits.is_empty() else "  No indexed .tres references found.")


func _add_heading(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", PFStudioTheme.COL_ACCENT)
	_editor_box.add_child(lbl)


static func _has_prop(obj: Object, prop_name: String) -> bool:
	for p in obj.get_property_list():
		if String(p.get("name", "")) == prop_name:
			return true
	return false
