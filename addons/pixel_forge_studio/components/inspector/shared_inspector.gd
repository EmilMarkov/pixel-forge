@tool
class_name PFStudioSharedInspector
extends VBoxContainer
## Контекстный Shared Inspector Pixel Forge Studio (§§31-32, §26).
##
## Отображает специализированные редакторы свойств для выбранного элемента (Resource, Ability, Effect,
## Attack Definition, Attack Window, Hitbox, Animation Clip, Keyframe, Timeline Item),
## предупреждает о Shared / Read-Only Resources и умеет открывать объект в стандартном Godot Inspector!

signal property_edited(target: Object, doc_id: String)

@onready var _title_lbl: Label = $HeaderRow/TitleLabel
@onready var _godot_btn: Button = $HeaderRow/GodotInspectBtn
@onready var _banner_box: PanelContainer = $BannerBox
@onready var _banner_lbl: Label = $BannerBox/BannerRow/BannerLabel
@onready var _make_unique_btn: Button = $BannerBox/BannerRow/MakeUniqueBtn
@onready var _props_box: VBoxContainer = $ModeTabs/Structured/PropsBox
@onready var _val_summary: Label = $ModeTabs/Validation/ValSummary
@onready var _val_tree: Tree = $ModeTabs/Validation/ValTree

var _ctx: PFStudioContext = null
var _current_obj: Object = null
var _current_doc: PFStudioDocument = null
var _rebuilding: bool = false


func _ready() -> void:
	if _godot_btn != null:
		_godot_btn.pressed.connect(func() -> void:
			if _ctx != null and _current_obj != null:
				_ctx.inspect_in_godot_inspector(_current_obj)
		)
	if _make_unique_btn != null:
		_make_unique_btn.pressed.connect(func() -> void:
			if _ctx != null and _current_doc != null:
				var copy_doc: PFStudioDocument = _ctx.document_manager.make_unique_copy(_current_doc.document_id)
				if copy_doc != null:
					_ctx.open_resource_in_studio(copy_doc.resource, copy_doc.workspace_id)
		)
	if _val_tree != null:
		_val_tree.set_column_title(0, "Severity / Code")
		_val_tree.set_column_title(1, "Details")
		_val_tree.set_column_expand(0, false)
		_val_tree.set_column_custom_minimum_width(0, 110)
		_val_tree.set_column_expand(1, true)


func setup(ctx: PFStudioContext) -> void:
	_ctx = ctx
	if not is_node_ready():
		await ready
	if _ctx != null and _ctx.selection_service != null:
		if not _ctx.selection_service.selection_changed.is_connected(_on_selection_changed):
			_ctx.selection_service.selection_changed.connect(_on_selection_changed)
	if _ctx != null and _ctx.validation_service != null:
		if not _ctx.validation_service.validation_completed.is_connected(_on_validation_completed):
			_ctx.validation_service.validation_completed.connect(_on_validation_completed)


func inspect_object(obj: Object, doc: PFStudioDocument = null) -> void:
	_current_obj = obj
	_current_doc = doc
	_rebuild_fields()


func refresh_validation(issues: Array[Dictionary]) -> void:
	if _val_tree == null or _val_summary == null:
		return
	_val_tree.clear()
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	_val_summary.text = "Errors: %d | Warnings: %d | Info: %d" % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
	if issues.is_empty():
		_val_summary.add_theme_color_override("font_color", PFStudioTheme.ROLE_OK)
		return
	_val_summary.add_theme_color_override("font_color", PFStudioTheme.ROLE_ERROR if int(cnts["errors"]) > 0 else PFStudioTheme.ROLE_WARNING)
	var root: TreeItem = _val_tree.create_item()
	for it in issues:
		var row: TreeItem = _val_tree.create_item(root)
		var sev: String = String(it.get("severity", "info"))
		row.set_text(0, "[%s] %s" % [sev.to_upper(), String(it.get("code", ""))])
		row.set_text(1, String(it.get("message", "")))
		row.set_tooltip_text(1, String(it.get("suggested_action", "")))
		row.set_custom_color(0, PFStudioTheme.color_for_role(sev))


func _on_selection_changed(sel: Dictionary) -> void:
	if _rebuilding:
		return
	var prim: Variant = sel.get("primary", null)
	var doc_id: String = String(sel.get("document_id", ""))
	var doc: PFStudioDocument = _ctx.document_manager.get_document(doc_id) if (_ctx != null and doc_id != "") else null
	if prim is Object and is_instance_valid(prim):
		inspect_object(prim as Object, doc)
		if doc != null:
			refresh_validation(doc.validation_issues)
	elif prim is Dictionary:
		_render_dictionary_selection(prim as Dictionary, doc)


func _on_validation_completed(_scope: String, issues: Array[Dictionary]) -> void:
	refresh_validation(issues)


func _rebuild_fields() -> void:
	if _props_box == null:
		return
	_rebuilding = true
	for ch in _props_box.get_children():
		ch.queue_free()

	if _current_obj == null or not is_instance_valid(_current_obj):
		if _title_lbl != null:
			_title_lbl.text = "Inspector — Nothing Selected"
		if _banner_box != null:
			_banner_box.visible = false
		var empty := Label.new()
		empty.text = "Select a Resource, Attack Window, Hitbox, Ability, or Timeline item to inspect."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD
		empty.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT_MUTED)
		_props_box.add_child(empty)
		_rebuilding = false
		return

	var cls_name: String = PFStudioModuleBridge.get_effective_class_name(_current_obj)
	if _title_lbl != null:
		_title_lbl.text = "Inspector — %s" % cls_name

	var read_only: bool = _current_doc != null and (_current_doc.is_read_only or _current_doc.is_imported)
	if _banner_box != null:
		if read_only:
			_banner_box.visible = true
			_banner_lbl.text = "Read-Only / Imported resource: direct edits are locked."
			_make_unique_btn.visible = true
		elif _current_doc != null and _current_doc.shared_reference_count > 1:
			_banner_box.visible = true
			_banner_lbl.text = "Shared Resource (refs=%d): edits affect all users unless made unique." % _current_doc.shared_reference_count
			_make_unique_btn.visible = true
		elif _current_doc != null and _current_doc.is_embedded_subresource:
			_banner_box.visible = true
			_banner_lbl.text = "Embedded SubResource (no standalone .tres path). Use Save As to externalize."
			_make_unique_btn.visible = false
		else:
			_banner_box.visible = false

	var ur: PFStudioUndoRedoService = _ctx.undo_redo if _ctx != null else PFStudioUndoRedoService.new()
	var on_mod := func() -> void:
		if _ctx != null and _current_doc != null:
			_ctx.document_manager.mark_dirty(_current_doc.document_id, true)
			_ctx.validate_document(_current_doc)
			property_edited.emit(_current_obj, _current_doc.document_id)

	var known_tags: PackedStringArray = _collect_known_tags()

	# Специализированные формы для ключевых типов Pixel Forge (§31-32, §51, §56)
	if PFStudioModuleBridge.is_script_class(_current_obj, "PFGameplayAbility"):
		_build_ability_fields(ur, known_tags, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFGameplayEffect"):
		_build_effect_fields(ur, known_tags, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFAttackDefinition"):
		_build_attack_fields(ur, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFAttackWindow"):
		_build_window_fields(ur, known_tags, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFHitboxDefinition"):
		_build_hitbox_fields(ur, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFDamageProfile"):
		_build_damage_profile_fields(ur, read_only, on_mod)
	elif PFStudioModuleBridge.is_script_class(_current_obj, "PFPixelPoseClip"):
		_build_pose_clip_fields(ur, read_only, on_mod)
	else:
		_build_generic_resource_fields(ur, read_only, on_mod)

	_rebuilding = false


func _build_ability_fields(ur: PFStudioUndoRedoService, tags: PackedStringArray, ro: bool, on_mod: Callable) -> void:
	_add_section("Identity & Cooldown")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Ability ID", _current_obj, &"ability_id", ur, ro, "Unique ability identifier", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Display Name", _current_obj, &"display_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Cooldown", _current_obj, &"cooldown_sec", ur, 0.0, 120.0, 0.05, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Duration", _current_obj, &"duration_sec", ur, 0.0, 120.0, 0.05, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_enum_row("Commit Policy", _current_obj, &"commit_policy", ["On Activation", "Explicit Task", "On Event"], ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_enum_row("Refund Policy", _current_obj, &"refund_policy", ["No Refund", "Full On Cancel", "Custom Refund"], ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_enum_row("Retrigger Policy", _current_obj, &"retrigger_policy", ["Reject Active", "Cancel & Restart", "Allow Parallel"], ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Refund CD", _current_obj, &"refund_cooldown_on_cancel", ur, ro, "", on_mod))

	_add_section("Costs & Gameplay Cues")
	_props_box.add_child(PFStudioPropertyEditors.create_costs_dict_editor("Resource Costs", _current_obj, &"costs", ur, ro, on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Cue Activate", _current_obj, &"cue_tag_on_activate", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Cue Trigger", _current_obj, &"cue_tag_on_trigger", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Anim Clip", _current_obj, &"animation_clip", ur, ro, "", on_mod))

	_add_section("Gameplay Tags")
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Cooldown Tags", _current_obj, &"cooldown_tags", tags, ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Required Source Tags", _current_obj, &"required_tags", tags, ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Blocked Source Tags", _current_obj, &"blocked_tags", tags, ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Granted Active Tags", _current_obj, &"granted_tags_while_active", tags, ur, ro, "", on_mod))


func _build_effect_fields(ur: PFStudioUndoRedoService, tags: PackedStringArray, ro: bool, on_mod: Callable) -> void:
	_add_section("Gameplay Effect")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Effect ID", _current_obj, &"effect_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Display Name", _current_obj, &"display_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_enum_row("Duration Policy", _current_obj, &"duration_policy", ["Instant", "Has Duration", "Infinite"], ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Duration", _current_obj, &"duration_sec", ur, 0.0, 600.0, 0.05, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Period", _current_obj, &"period_sec", ur, 0.0, 60.0, 0.05, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Max Stacks", _current_obj, &"max_stacks", ur, 1, 99, 1, "", true, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Granted Tags", _current_obj, &"granted_tags", tags, ur, ro, "", on_mod))


func _build_attack_fields(ur: PFStudioUndoRedoService, ro: bool, on_mod: Callable) -> void:
	_add_section("Attack Timing (Seconds)")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Attack ID", _current_obj, &"attack_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Display Name", _current_obj, &"display_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Startup", _current_obj, &"startup_duration", ur, 0.0, 5.0, 0.01, "s", false, ro, "Windup phase duration", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Active", _current_obj, &"active_duration", ur, 0.01, 5.0, 0.01, "s", false, ro, "Active hitbox duration", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Recovery", _current_obj, &"recovery_duration", ur, 0.0, 5.0, 0.01, "s", false, ro, "Follow-through duration", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Priority", _current_obj, &"priority", ur, 0, 100, 1, "", true, ro, "Tie-break priority in Coordinator", on_mod))
	_add_section("Animation & Damage")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Anim Clip", _current_obj, &"animation_clip", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("End On Anim", _current_obj, &"end_on_animation_complete", ur, ro, "", on_mod))
	var dp_paths: Array[String] = _find_paths_of_type("PFDamageProfile")
	_props_box.add_child(PFStudioPropertyEditors.create_resource_picker_row("Damage Profile", _current_obj, &"damage_profile", dp_paths, ur, ro, on_mod))
	var dp: Object = _current_obj.get("damage_profile") as Object
	if dp != null:
		_add_section("Inline Damage Profile")
		_props_box.add_child(PFStudioPropertyEditors.create_number_row("Base Damage", dp, &"base_damage", ur, 0.0, 9999.0, 1.0, "", false, ro, "", on_mod))
		_props_box.add_child(PFStudioPropertyEditors.create_number_row("Poise Damage", dp, &"poise_damage", ur, 0.0, 999.0, 1.0, "", false, ro, "", on_mod))
		_props_box.add_child(PFStudioPropertyEditors.create_number_row("Guard Damage", dp, &"guard_damage", ur, 0.0, 999.0, 1.0, "", false, ro, "", on_mod))


func _build_window_fields(ur: PFStudioUndoRedoService, tags: PackedStringArray, ro: bool, on_mod: Callable) -> void:
	_add_section("Attack Window")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Window ID", _current_obj, &"window_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Start Time", _current_obj, &"start_time_sec", ur, 0.0, 10.0, 0.01, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("End Time", _current_obj, &"end_time_sec", ur, 0.0, 10.0, 0.01, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_enum_row("Time Source", _current_obj, &"time_source", ["Time Driven", "Anim Event Driven", "Hybrid Driven"], ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Open Event", _current_obj, &"open_event_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Close Event", _current_obj, &"close_event_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_tag_list_row("Granted Tags", _current_obj, &"granted_tags", tags, ur, ro, "", on_mod))


func _build_hitbox_fields(ur: PFStudioUndoRedoService, ro: bool, on_mod: Callable) -> void:
	_add_section("Hitbox Definition")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Hitbox ID", _current_obj, &"hitbox_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Window ID", _current_obj, &"activation_window_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Radius", _current_obj, &"radius_px", ur, 1.0, 256.0, 0.5, "px", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Swept Enabled", _current_obj, &"enable_swept_detection", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Sweep Budget", _current_obj, &"max_sweep_substeps", ur, 1, 64, 1, "", true, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Max Error", _current_obj, &"max_geometric_error_px", ur, 0.25, 32.0, 0.25, "px", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Socket Start", _current_obj, &"socket_start_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Socket End", _current_obj, &"socket_end_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_vector2_row("Local Offset", _current_obj, &"local_offset", ur, ro, "", on_mod))


func _build_damage_profile_fields(ur: PFStudioUndoRedoService, ro: bool, on_mod: Callable) -> void:
	_add_section("Damage Profile")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Profile ID", _current_obj, &"profile_id", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Base Damage", _current_obj, &"base_damage", ur, 0.0, 9999.0, 1.0, "", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Damage Tag", _current_obj, &"damage_type_tag", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Poise Damage", _current_obj, &"poise_damage", ur, 0.0, 999.0, 1.0, "", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Guard Damage", _current_obj, &"guard_damage", ur, 0.0, 999.0, 1.0, "", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Knockback", _current_obj, &"knockback_strength", ur, 0.0, 1000.0, 5.0, "px", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Can Block", _current_obj, &"can_be_blocked", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Can Parry", _current_obj, &"can_be_parried", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Can Dodge", _current_obj, &"can_be_dodged", ur, ro, "", on_mod))


func _build_pose_clip_fields(ur: PFStudioUndoRedoService, ro: bool, on_mod: Callable) -> void:
	_add_section("Pixel Pose Clip")
	_props_box.add_child(PFStudioPropertyEditors.create_string_row("Clip Name", _current_obj, &"clip_name", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Duration", _current_obj, &"duration", ur, 0.05, 8.0, 0.02, "s", false, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("Loop", _current_obj, &"loop", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_number_row("Artistic FPS", _current_obj, &"animation_fps", ur, 0.0, 60.0, 1.0, "fps", false, ro, "0 = continuous; 8..60 = artistic quantization", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("IK Near", _current_obj, &"allowed_ik_near", ur, ro, "", on_mod))
	_props_box.add_child(PFStudioPropertyEditors.create_bool_row("IK Far", _current_obj, &"allowed_ik_far", ur, ro, "", on_mod))


func _build_generic_resource_fields(ur: PFStudioUndoRedoService, ro: bool, on_mod: Callable) -> void:
	_add_section("Properties")
	var shown: int = 0
	for prop in _current_obj.get_property_list():
		var usage: int = int(prop.get("usage", 0))
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		var pname: String = String(prop.get("name", ""))
		if pname == "" or pname.begins_with("_") or pname in ["script", "resource_local_to_scene", "resource_path"]:
			continue
		var t: int = int(prop.get("type", TYPE_NIL))
		match t:
			TYPE_STRING:
				_props_box.add_child(PFStudioPropertyEditors.create_string_row(pname.capitalize(), _current_obj, StringName(pname), ur, ro, "", on_mod))
				shown += 1
			TYPE_FLOAT:
				_props_box.add_child(PFStudioPropertyEditors.create_number_row(pname.capitalize(), _current_obj, StringName(pname), ur, -9999.0, 9999.0, 0.05, "", false, ro, "", on_mod))
				shown += 1
			TYPE_INT:
				_props_box.add_child(PFStudioPropertyEditors.create_number_row(pname.capitalize(), _current_obj, StringName(pname), ur, -9999, 9999, 1, "", true, ro, "", on_mod))
				shown += 1
			TYPE_BOOL:
				_props_box.add_child(PFStudioPropertyEditors.create_bool_row(pname.capitalize(), _current_obj, StringName(pname), ur, ro, "", on_mod))
				shown += 1
			TYPE_VECTOR2:
				_props_box.add_child(PFStudioPropertyEditors.create_vector2_row(pname.capitalize(), _current_obj, StringName(pname), ur, ro, "", on_mod))
				shown += 1
		if shown >= 18:
			break


func _render_dictionary_selection(d: Dictionary, doc: PFStudioDocument) -> void:
	_current_obj = null
	_current_doc = doc
	if _props_box == null:
		return
	for ch in _props_box.get_children():
		ch.queue_free()
	if _title_lbl != null:
		_title_lbl.text = "Inspector — %s" % String(d.get("label", d.get("item_id", "Item")))
	for k in d.keys():
		var r := HBoxContainer.new()
		var kl := Label.new()
		kl.text = String(k).capitalize()
		kl.custom_minimum_size = Vector2(104.0, 0.0)
		kl.add_theme_color_override("font_color", PFStudioTheme.COL_TEXT_MUTED)
		var vl := Label.new()
		vl.text = str(d[k])
		vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vl.autowrap_mode = TextServer.AUTOWRAP_WORD
		r.add_child(kl)
		r.add_child(vl)
		_props_box.add_child(r)


func _add_section(title: String) -> void:
	var sep := HSeparator.new()
	_props_box.add_child(sep)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", PFStudioTheme.COL_ACCENT)
	_props_box.add_child(lbl)


func _collect_known_tags() -> PackedStringArray:
	if _ctx == null or _ctx.module_bridge == null:
		return PackedStringArray()
	var reg_scr: Script = _ctx.module_bridge.load_optional_script("res://addons/pixel_forge/gameplay/tags/pf_gameplay_tag_registry.gd")
	if reg_scr != null and reg_scr.has_method("create_default_registry"):
		var reg: Variant = reg_scr.call("create_default_registry")
		if reg != null and reg.has_method("search"):
			return reg.call("search", "") as PackedStringArray
	return PackedStringArray(["state.stunned", "state.dead", "state.invulnerable", "state.hyper_armor", "damage.physical", "damage.fire"])


func _find_paths_of_type(type_name: String) -> Array[String]:
	var out: Array[String] = []
	if _ctx == null or _ctx.resource_index == null:
		return out
	for e in _ctx.resource_index.query("", "", type_name):
		out.append(String(e["path"]))
	return out


static func _has_prop(obj: Object, prop_name: String) -> bool:
	for p in obj.get_property_list():
		if String(p.get("name", "")) == prop_name:
			return true
	return false
