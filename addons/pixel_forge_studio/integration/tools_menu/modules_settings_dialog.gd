@tool
class_name PFStudioModulesDialog
extends AcceptDialog
## Нативное окно «Tools -> Pixel Forge -> Modules & Settings» (§12, §61, §64).
##
## Заменяет устаревшую главную вкладку Overview и дублирующий правый док Pixel Forge,
## предоставляя единое компактное окно для:
## 1. Обзора и управления 35 модулями Pixel Forge Framework;
## 2. Добровольного включения/восстановления профиля «Pixel Forge 2D Development»;
## 3. Общей проверки ресурсов проекта и сведений о версиях.

var _core: PFStudioCore = null
var _mod_tree: Tree = null
var _profile_status_lbl: Label = null
var _info_rtl: RichTextLabel = null


func setup(core: PFStudioCore) -> void:
	_core = core
	title = PFStudioL10n.tr_key("menu.modules_settings", "Pixel Forge Modules & Settings")
	min_size = Vector2i(PFStudioEditorStyle.px(660), PFStudioEditorStyle.px(500))
	_build_ui()
	refresh_contents()


func _build_ui() -> void:
	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)

	# 1. Modules
	var mod_box := VBoxContainer.new()
	mod_box.name = "Modules"
	mod_box.add_theme_constant_override("separation", 6)
	tabs.add_child(mod_box)

	var mod_hint := Label.new()
	mod_hint.text = "Registered Pixel Forge Framework modules (PFRegistry):"
	mod_box.add_child(mod_hint)

	_mod_tree = Tree.new()
	_mod_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mod_tree.columns = 4
	_mod_tree.column_titles_visible = true
	_mod_tree.hide_root = true
	_mod_tree.set_column_title(0, "Module")
	_mod_tree.set_column_title(1, "Category")
	_mod_tree.set_column_title(2, "Status")
	_mod_tree.set_column_title(3, "Dependencies")
	mod_box.add_child(_mod_tree)

	# 2. 2D Feature Profile (§60-61)
	var prof_box := VBoxContainer.new()
	prof_box.name = "Editor Profile (2D)"
	prof_box.add_theme_constant_override("separation", 8)
	tabs.add_child(prof_box)

	var prof_desc := Label.new()
	prof_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prof_desc.text = "Optional 'Pixel Forge 2D Development' EditorFeatureProfile hides 3D editor UI while keeping 2D, Script, Game, Scene Tree, Inspector, FileSystem, and Debugger fully active. Disabling the plugin restores your previous profile automatically unless changed manually."
	prof_box.add_child(prof_desc)

	_profile_status_lbl = Label.new()
	prof_box.add_child(_profile_status_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	prof_box.add_child(btn_row)

	var en_btn := Button.new()
	en_btn.text = PFStudioL10n.tr_key("menu.enable_2d_profile")
	en_btn.pressed.connect(func() -> void:
		if _core != null and _core.ctx != null:
			_core.ctx.feature_profiles.enable_pixel_forge_2d_profile(true)
			refresh_contents()
	)
	btn_row.add_child(en_btn)

	var prev_btn := Button.new()
	prev_btn.text = PFStudioL10n.tr_key("menu.restore_prev_profile")
	prev_btn.pressed.connect(func() -> void:
		if _core != null and _core.ctx != null:
			_core.ctx.feature_profiles.restore_previous_profile()
			refresh_contents()
	)
	btn_row.add_child(prev_btn)

	var def_btn := Button.new()
	def_btn.text = PFStudioL10n.tr_key("menu.restore_default_profile")
	def_btn.pressed.connect(func() -> void:
		if _core != null and _core.ctx != null:
			_core.ctx.feature_profiles.restore_default_godot_profile()
			refresh_contents()
	)
	btn_row.add_child(def_btn)

	# 3. Info & Validation
	var info_box := VBoxContainer.new()
	info_box.name = "About & Validation"
	info_box.add_theme_constant_override("separation", 6)
	tabs.add_child(info_box)

	_info_rtl = RichTextLabel.new()
	_info_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_rtl.bbcode_enabled = true
	info_box.add_child(_info_rtl)


func refresh_contents() -> void:
	if _core == null or _core.ctx == null:
		return
	var ctx: PFStudioContext = _core.ctx
	ctx.module_bridge.refresh()
	if _mod_tree != null:
		_mod_tree.clear()
		var root: TreeItem = _mod_tree.create_item()
		for m in ctx.module_bridge.get_modules():
			var it: TreeItem = _mod_tree.create_item(root)
			it.set_text(0, String(m.get("display_name", m.get("module_id", ""))))
			it.set_text(1, String(m.get("category", "")))
			var en: bool = bool(m.get("enabled", false))
			it.set_text(2, "Active" if en else "Disabled")
			it.set_custom_color(2, PFStudioEditorStyle.ROLE_OK if en else PFStudioEditorStyle.ROLE_MUTED)
			var deps: PackedStringArray = m.get("dependencies", PackedStringArray()) as PackedStringArray
			it.set_text(3, ", ".join(deps) if not deps.is_empty() else "—")
	if _profile_status_lbl != null:
		var st: Dictionary = ctx.feature_profiles.get_status_dict()
		var cur: String = String(st.get("current_profile", ""))
		_profile_status_lbl.text = "Active Godot Feature Profile: %s" % (cur if cur != "" else "Default Godot")
	if _info_rtl != null:
		var editors: PackedStringArray = _core.get_registered_main_editor_kinds()
		_info_rtl.text = "[b]Pixel Forge Studio:[/b] v1.0.1 (Native Godot Editor Integration)\n[b]Pixel Forge Framework:[/b] v%s (%d/%d modules active)\n[b]Godot Engine:[/b] %s (Scale: %.2fx)\n[b]Active Main Screen Editors:[/b] %s\n[b]Indexed Project Resources:[/b] %d (last scan %.1f ms)" % [
			ctx.module_bridge.get_framework_version(),
			ctx.module_bridge.get_enabled_module_count(),
			ctx.module_bridge.get_total_module_count(),
			ctx.module_bridge.get_godot_version_string(),
			PFStudioEditorStyle.get_editor_scale(),
			", ".join(editors) if not editors.is_empty() else "(none)",
			ctx.resource_index.get_all_entries().size(),
			ctx.resource_index.get_last_scan_ms(),
		]
