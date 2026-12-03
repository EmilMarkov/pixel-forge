@tool
class_name PFGameplayEditorDock
extends Control
## Нижняя панель редактора «PF Gameplay» (Pixel Forge v5.0, §46–§47):
## - Вкладка Tag Browser: иерархическое дерево Gameplay Tags, поиск, добавление пользовательских тегов и валидация;
## - Вкладка Resource Validator: проверка выбранного PFAbilitySystemComponent / PFGameplayAbility / PFGameplayEffect /
##   PFGameplayCue / PFAttributeDefinition / PFGameplayTagQuery без крашей;
## - Вкладка Actor Inspector: быстрый обзор атрибутов, тегов и способностей выделенного актора.

var _registry: PFGameplayTagRegistry = null
var _search_edit: LineEdit = null
var _new_tag_edit: LineEdit = null
var _tag_tree: Tree = null
var _tag_status: Label = null
var _validator_rtl: RichTextLabel = null
var _actor_rtl: RichTextLabel = null
var _selected_asc: PFAbilitySystemComponent = null


func _init() -> void:
	name = "PF Gameplay"
	custom_minimum_size = Vector2(360.0, 200.0)
	_registry = PFGameplayTagRegistry.create_default_registry()


func _ready() -> void:
	_build_ui()
	_rebuild_tag_tree()


func _build_ui() -> void:
	for ch in get_children():
		ch.queue_free()

	var tabs := TabContainer.new()
	tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(tabs)

	# --- Вкладка 1: Tag Browser ---
	var tag_tab := VBoxContainer.new()
	tag_tab.name = "Gameplay Tags"
	tabs.add_child(tag_tab)

	var top_bar := HBoxContainer.new()
	tag_tab.add_child(top_bar)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filter tags (e.g. status., cooldown., ability.)..."
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_changed.connect(func(_s: String) -> void: _rebuild_tag_tree())
	top_bar.add_child(_search_edit)

	_new_tag_edit = LineEdit.new()
	_new_tag_edit.placeholder_text = "new.custom.tag"
	_new_tag_edit.custom_minimum_size = Vector2(150.0, 0.0)
	top_bar.add_child(_new_tag_edit)

	var add_btn := Button.new()
	add_btn.text = "+ Add Tag"
	add_btn.pressed.connect(_on_add_custom_tag)
	top_bar.add_child(add_btn)

	var val_btn := Button.new()
	val_btn.text = "Validate"
	val_btn.pressed.connect(_on_validate_tags)
	top_bar.add_child(val_btn)

	_tag_tree = Tree.new()
	_tag_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tag_tree.hide_root = true
	_tag_tree.columns = 2
	_tag_tree.set_column_title(0, "Tag Hierarchy")
	_tag_tree.set_column_title(1, "Full Tag")
	_tag_tree.column_titles_visible = true
	tag_tab.add_child(_tag_tree)

	_tag_status = Label.new()
	_tag_status.text = "Default Pixel Forge Tag Registry loaded (%d tags)." % _registry.entries.size()
	tag_tab.add_child(_tag_status)

	# --- Вкладка 2: Resource Validator ---
	var val_tab := VBoxContainer.new()
	val_tab.name = "Validator"
	tabs.add_child(val_tab)

	_validator_rtl = RichTextLabel.new()
	_validator_rtl.bbcode_enabled = true
	_validator_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_validator_rtl.text = "Select a [b]PFAbilitySystemComponent[/b] or gameplay [b]Resource[/b] in the Scene/Inspector to validate."
	val_tab.add_child(_validator_rtl)

	# --- Вкладка 3: Actor Inspector ---
	var act_tab := VBoxContainer.new()
	act_tab.name = "Actor Overview"
	tabs.add_child(act_tab)

	_actor_rtl = RichTextLabel.new()
	_actor_rtl.bbcode_enabled = true
	_actor_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_actor_rtl.text = "Select an actor containing [b]PFAbilitySystemComponent[/b]."
	act_tab.add_child(_actor_rtl)


func _rebuild_tag_tree() -> void:
	if _tag_tree == null or _registry == null:
		return
	_tag_tree.clear()
	var root: TreeItem = _tag_tree.create_item()
	var filter_txt: String = _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var tags: PackedStringArray = _registry.search(filter_txt)
	var nodes_by_path: Dictionary = {}

	for full_tag in tags:
		var parts: PackedStringArray = String(full_tag).split(".")
		var parent_item: TreeItem = root
		var acc_path: String = ""
		for i in parts.size():
			var seg: String = String(parts[i])
			acc_path = seg if i == 0 else (acc_path + "." + seg)
			if not nodes_by_path.has(acc_path):
				var item: TreeItem = _tag_tree.create_item(parent_item)
				item.set_text(0, seg)
				item.set_text(1, acc_path)
				nodes_by_path[acc_path] = item
			parent_item = nodes_by_path[acc_path] as TreeItem


func _on_add_custom_tag() -> void:
	if _new_tag_edit == null or _registry == null:
		return
	var raw: String = _new_tag_edit.text.strip_edges()
	if not PFGameplayTagContainer.is_valid_tag(raw):
		_tag_status.text = "Invalid tag syntax: '%s' (use lowercase dot-separated segments a-z, 0-9, _, -)." % raw
		return
	_registry.register_tag(raw, "Custom tag")
	_new_tag_edit.text = ""
	_rebuild_tag_tree()
	_tag_status.text = "Registered tag '%s' (total=%d)." % [PFGameplayTagContainer.normalize_tag(raw), _registry.entries.size()]


func _on_validate_tags() -> void:
	if _registry == null:
		return
	var errs: Array[String] = _registry.validate()
	if errs.is_empty():
		_tag_status.text = "OK: All %d registered tags are valid (0 syntax errors, 0 duplicates)." % _registry.entries.size()
	else:
		_tag_status.text = "Found %d issues: %s" % [errs.size(), "; ".join(errs)]


func inspect_selection(nodes: Array[Node]) -> void:
	_selected_asc = null
	for n in nodes:
		if n is PFAbilitySystemComponent:
			_selected_asc = n as PFAbilitySystemComponent
			break
		for ch in n.get_children():
			if ch is PFAbilitySystemComponent:
				_selected_asc = ch as PFAbilitySystemComponent
				break
		if _selected_asc != null:
			break
	_refresh_selected_views()


func inspect_object(obj: Object) -> void:
	if obj is PFAbilitySystemComponent:
		_selected_asc = obj as PFAbilitySystemComponent
		_refresh_selected_views()
		return
	if _validator_rtl == null or obj == null:
		return
	if obj.has_method("validate"):
		var errs: Array = obj.call("validate") as Array
		if errs.is_empty():
			_validator_rtl.text = "[color=#7ef59e]OK: %s passed validation with 0 warnings.[/color]" % obj.get_class()
		else:
			_validator_rtl.text = "[color=#ff9580]Validation issues (%d):[/color]\n- %s" % [errs.size(), "\n- ".join(errs)]


func _refresh_selected_views() -> void:
	if _validator_rtl == null or _actor_rtl == null:
		return
	if _selected_asc == null or not is_instance_valid(_selected_asc):
		_validator_rtl.text = "Select a [b]PFAbilitySystemComponent[/b] or gameplay [b]Resource[/b] to validate."
		_actor_rtl.text = "Select an actor containing [b]PFAbilitySystemComponent[/b]."
		return

	var errs: Array[String] = []
	for d in _selected_asc.initial_attributes:
		if d != null:
			errs.append_array(d.validate())
	for t in _selected_asc.initial_tags:
		if not PFGameplayTagContainer.is_valid_tag(String(t)):
			errs.append("Invalid initial tag: '%s'" % String(t))
	for ab in _selected_asc.initial_abilities:
		if ab != null:
			errs.append_array(ab.validate())

	if errs.is_empty():
		_validator_rtl.text = "[color=#7ef59e]OK: '%s' configuration valid (%d attrs, %d initial tags, %d initial abilities).[/color]" % [
			_selected_asc.name,
			_selected_asc.initial_attributes.size(),
			_selected_asc.initial_tags.size(),
			_selected_asc.initial_abilities.size(),
		]
	else:
		_validator_rtl.text = "[color=#ff9580]Validation issues on '%s' (%d):[/color]\n- %s" % [_selected_asc.name, errs.size(), "\n- ".join(errs)]

	var lines: Array[String] = []
	lines.append("[b][color=#9ee8ff]Component:[/color][/b] %s (SimMode=%d, FixedTimestep=%s)" % [
		_selected_asc.name, int(_selected_asc.simulation_mode), str(_selected_asc.use_fixed_timestep)
	])
	lines.append("[b]Initial Attributes (%d):[/b]" % _selected_asc.initial_attributes.size())
	for d in _selected_asc.initial_attributes:
		if d != null:
			lines.append("  %s = %.1f (min=%.1f, max=%s)" % [d.attribute_id, d.default_value, d.min_value, d.max_attribute_id if d.max_attribute_id != "" else ("%.1f" % d.max_value)])
	lines.append("[b]Initial Tags (%d):[/b] %s" % [_selected_asc.initial_tags.size(), ", ".join(_selected_asc.initial_tags)])
	lines.append("[b]Initial Abilities (%d):[/b]" % _selected_asc.initial_abilities.size())
	for ab in _selected_asc.initial_abilities:
		if ab != null:
			lines.append("  %s (%s) cd=%.2fs costs=%s" % [ab.ability_id, ab.display_name, ab.cooldown_sec, str(ab.costs)])
	_actor_rtl.text = "\n".join(lines)
