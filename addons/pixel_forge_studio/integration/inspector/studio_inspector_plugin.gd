@tool
class_name PFStudioInspectorPlugin
extends EditorInspectorPlugin
## Нативное расширение штатного Godot Inspector для ресурсов и акторов Pixel Forge (§§13-16, §53).
##
## НЕ создаёт второй Inspector — встраивает прямо в стандартный Godot Inspector:
## - Контекстные кнопки действий (Edit in Animation / Gameplay / Combat, Edit Bones/IK/Sockets/Hitboxes, Open Timeline, Validate);
## - Компактный инлайн-блок предупреждений валидации (появляется только при наличии ошибок/предупреждений!);
## - Специализированный Gameplay Tag Picker (`PFStudioTagPickerProperty`) для всех PackedStringArray тегов.

const TAG_PROPERTY_NAMES: PackedStringArray = [
	"ability_tags", "required_tags", "blocked_tags", "granted_tags_while_active",
	"target_required_tags", "target_blocked_tags", "cancel_abilities_with_tags",
	"block_abilities_with_tags", "cooldown_tags", "cooldown_group_tags",
	"trigger_event_tags", "asset_tags", "granted_tags", "initial_tags",
	"removal_tags", "cancel_on_tags", "block_on_tags",
]

var _core: PFStudioCore = null


func setup(core: PFStudioCore) -> void:
	_core = core


func _can_handle(object: Object) -> bool:
	if object == null:
		return false
	# 1. Ресурсы Pixel Forge (Gameplay / Combat / Animation / Proxies)
	for cls in [
		"PFGameplayAbility", "PFCombatAbility", "PFRangedCombatAbility", "PFPassiveRegenerationAbility",
		"PFGameplayEffect", "PFAttributeDefinition", "PFGameplayTagRegistry",
		"PFAttackDefinition", "PFAttackWindow", "PFComboDefinition", "PFDamageProfile",
		"PFDefenseProfile", "PFHitboxDefinition", "PFHitReactionProfile",
		"PFPixelPoseClip", "PFRigProfile", "PFSkinPreset", "PFSpriteFrameMeta",
		"PFStudioComboNodeProxy",
		"PFAnimationController2D", "PFPixelSkeleton2D", "PFPixelSkin2D", "PFLayeredAnimator2D",
		"PFAbilitySystemComponent", "PFCombatComponent", "PFHurtbox2D",
	]:
		if PFStudioModuleBridge.is_script_class(object, cls):
			return true
	# 2. Персонажи сцены (например Hero / Watchman), содержащие компоненты Pixel Forge (§73)!
	if object is Node:
		var act: Dictionary = PFStudioActorContextResolver.resolve_from_node(object as Node)
		if bool(act.get("valid", false)) and act.get("actor_node") == object:
			return true
	return false


func _parse_begin(object: Object) -> void:
	if object == null or _core == null:
		return

	var actions: Array[Dictionary] = _collect_contextual_actions(object)
	var issues: Array[Dictionary] = []
	if object is Resource and _core.ctx != null:
		issues = _core.ctx.validation_service.validate_resource(object as Resource)

	if actions.is_empty() and issues.is_empty():
		return

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	# 1. Контекстные кнопки действий в нативном стиле Godot (§15)
	if not actions.is_empty():
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 4)
		flow.add_theme_constant_override("v_separation", 4)
		box.add_child(flow)
		for act in actions:
			var b := Button.new()
			b.text = String(act["label"])
			b.tooltip_text = String(act.get("tooltip", b.text))
			var ic_id: String = String(act.get("icon", ""))
			if ic_id != "":
				b.icon = PFStudioEditorStyle.get_pf_icon(ic_id, b)
			b.pressed.connect(act["cb"] as Callable)
			flow.add_child(b)

	# 2. Инлайн-валидация (показываем только если есть ошибки или предупреждения, §53)
	if not issues.is_empty():
		var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
		if int(cnts["errors"]) > 0 or int(cnts["warnings"]) > 0:
			var pc := PanelContainer.new()
			box.add_child(pc)
			var vb := VBoxContainer.new()
			vb.add_theme_constant_override("separation", 2)
			pc.add_child(vb)
			var hdr := Label.new()
			hdr.text = PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])]
			hdr.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_ERROR if int(cnts["errors"]) > 0 else PFStudioEditorStyle.ROLE_WARNING)
			vb.add_child(hdr)
			var shown: int = 0
			for iss in issues:
				var sev: String = String(iss.get("severity", "info"))
				if sev == "info":
					continue
				var lbl := Label.new()
				lbl.text = "• [%s] %s" % [String(iss.get("code", "")), String(iss.get("message", ""))]
				lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				lbl.add_theme_color_override("font_color", PFStudioEditorStyle.ROLE_ERROR if sev == "error" else PFStudioEditorStyle.ROLE_WARNING)
				vb.add_child(lbl)
				shown += 1
				if shown >= 4:
					break

	add_custom_control(box)


func _parse_property(
	_object: Object,
	type: Variant.Type,
	name: String,
	_hint_type: PropertyHint,
	_hint_string: String,
	_usage_flags: int,
	_wide: bool
) -> bool:
	if type == TYPE_PACKED_STRING_ARRAY and TAG_PROPERTY_NAMES.has(name):
		add_property_editor(name, PFStudioTagPickerProperty.new())
		return true
	return false


func _collect_contextual_actions(object: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []

	# Ресурсы Gameplay (§15)
	if PFStudioModuleBridge.is_script_class(object, "PFGameplayAbility") or PFStudioModuleBridge.is_script_class(object, "PFGameplayEffect") or PFStudioModuleBridge.is_script_class(object, "PFAttributeDefinition"):
		var res: Resource = object as Resource
		out.append({"label": PFStudioL10n.tr_key("act.edit_gameplay", "Edit in Gameplay"), "icon": "gameplay_tab", "cb": func() -> void: _core.open_native_editor("gameplay", res)})
		out.append({"label": PFStudioL10n.tr_key("act.validate", "Validate"), "icon": "validate", "cb": func() -> void: _validate_and_toast(res)})
		return out

	# Ресурсы Combat (§15)
	if PFStudioModuleBridge.is_script_class(object, "PFAttackDefinition") or PFStudioModuleBridge.is_script_class(object, "PFComboDefinition") or PFStudioModuleBridge.is_script_class(object, "PFDamageProfile") or PFStudioModuleBridge.is_script_class(object, "PFDefenseProfile"):
		var res_c: Resource = object as Resource
		out.append({"label": PFStudioL10n.tr_key("act.edit_combat", "Edit in Combat"), "icon": "combat_tab", "cb": func() -> void: _core.open_native_editor("combat", res_c)})
		if PFStudioModuleBridge.is_script_class(object, "PFAttackDefinition"):
			out.append({"label": PFStudioL10n.tr_key("act.open_timeline", "Open Timeline"), "icon": "timeline", "cb": func() -> void: _core.reveal_bottom_timeline("combat", res_c)})
		out.append({"label": PFStudioL10n.tr_key("act.validate", "Validate"), "icon": "validate", "cb": func() -> void: _validate_and_toast(res_c)})
		return out

	# Ресурсы Animation (§15)
	if PFStudioModuleBridge.is_script_class(object, "PFPixelPoseClip") or PFStudioModuleBridge.is_script_class(object, "PFRigProfile"):
		var res_a: Resource = object as Resource
		out.append({"label": PFStudioL10n.tr_key("act.edit_animation", "Edit in Animation"), "icon": "animation_tab", "cb": func() -> void: _core.open_native_editor("animation", res_a)})
		if PFStudioModuleBridge.is_script_class(object, "PFPixelPoseClip"):
			out.append({"label": PFStudioL10n.tr_key("act.open_timeline", "Open Timeline"), "icon": "timeline", "cb": func() -> void: _core.reveal_bottom_timeline("animation", res_a)})
		out.append({"label": PFStudioL10n.tr_key("act.validate", "Validate"), "icon": "validate", "cb": func() -> void: _validate_and_toast(res_a)})
		return out

	# Узлы скелета / контроллера анимации (§15)
	if PFStudioModuleBridge.is_script_class(object, "PFPixelSkeleton2D") or PFStudioModuleBridge.is_script_class(object, "PFAnimationController2D") or PFStudioModuleBridge.is_script_class(object, "PFPixelSkin2D"):
		var nd_a: Node = object as Node
		out.append({"label": PFStudioL10n.tr_key("act.edit_animation", "Edit in Animation"), "icon": "animation_tab", "cb": func() -> void: _core.open_native_editor("animation", nd_a)})
		out.append({"label": PFStudioL10n.tr_key("act.edit_bones", "Edit Bones"), "icon": "bones", "cb": func() -> void: _core.request_canvas_tool("bones", nd_a)})
		out.append({"label": PFStudioL10n.tr_key("act.edit_ik", "Edit IK"), "icon": "ik", "cb": func() -> void: _core.request_canvas_tool("ik", nd_a)})
		out.append({"label": PFStudioL10n.tr_key("act.edit_sockets", "Edit Sockets"), "icon": "sockets", "cb": func() -> void: _core.request_canvas_tool("sockets", nd_a)})
		return out

	# Узлы Gameplay / Combat
	if PFStudioModuleBridge.is_script_class(object, "PFAbilitySystemComponent"):
		var nd_g: Node = object as Node
		out.append({"label": PFStudioL10n.tr_key("act.edit_gameplay", "Edit in Gameplay"), "icon": "gameplay_tab", "cb": func() -> void: _core.open_native_editor("gameplay", nd_g)})
		return out
	if PFStudioModuleBridge.is_script_class(object, "PFCombatComponent"):
		var nd_c: Node = object as Node
		out.append({"label": PFStudioL10n.tr_key("act.edit_combat", "Edit in Combat"), "icon": "combat_tab", "cb": func() -> void: _core.open_native_editor("combat", nd_c)})
		out.append({"label": PFStudioL10n.tr_key("act.edit_hitboxes", "Edit Hitboxes"), "icon": "hitboxes", "cb": func() -> void: _core.request_canvas_tool("hitboxes", nd_c)})
		return out
	if PFStudioModuleBridge.is_script_class(object, "PFHurtbox2D"):
		var nd_h: Node = object as Node
		out.append({"label": PFStudioL10n.tr_key("act.edit_hurtboxes", "Edit Hurtboxes"), "icon": "hurtboxes", "cb": func() -> void: _core.request_canvas_tool("hurtboxes", nd_h)})
		out.append({"label": PFStudioL10n.tr_key("act.edit_combat", "Edit in Combat"), "icon": "combat_tab", "cb": func() -> void: _core.open_native_editor("combat", nd_h)})
		return out

	# Корневой персонаж сцены (Hero / Watchman — Golden Workflow A, §73!)
	if object is Node:
		var act_ctx: Dictionary = PFStudioActorContextResolver.resolve_from_node(object as Node)
		if bool(act_ctx.get("valid", false)):
			var nd_r: Node = object as Node
			if act_ctx.get("anim_controller") != null or act_ctx.get("skeleton") != null or act_ctx.get("skin") != null:
				out.append({"label": PFStudioL10n.tr_key("act.edit_animation", "Edit in Animation"), "icon": "animation_tab", "cb": func() -> void: _core.open_native_editor("animation", nd_r)})
			if act_ctx.get("ability_system") != null:
				out.append({"label": PFStudioL10n.tr_key("act.edit_gameplay", "Edit in Gameplay"), "icon": "gameplay_tab", "cb": func() -> void: _core.open_native_editor("gameplay", nd_r)})
			if act_ctx.get("combat_component") != null or not (act_ctx.get("hurtboxes", []) as Array).is_empty() or act_ctx.get("ability_system") != null:
				out.append({"label": PFStudioL10n.tr_key("act.edit_combat", "Edit in Combat"), "icon": "combat_tab", "cb": func() -> void: _core.open_native_editor("combat", nd_r)})
			if act_ctx.get("skeleton") != null:
				out.append({"label": PFStudioL10n.tr_key("act.edit_bones", "Bones"), "icon": "bones", "cb": func() -> void: _core.request_canvas_tool("bones", nd_r)})
				out.append({"label": PFStudioL10n.tr_key("act.edit_sockets", "Sockets"), "icon": "sockets", "cb": func() -> void: _core.request_canvas_tool("sockets", nd_r)})
	return out


func _validate_and_toast(res: Resource) -> void:
	if _core == null or _core.ctx == null or res == null:
		return
	var issues: Array[Dictionary] = _core.ctx.validation_service.validate_resource(res)
	var cnts: Dictionary = PFStudioValidationService.count_by_severity(issues)
	var msg: String = PFStudioL10n.tr_key("val.ok") if int(cnts["errors"]) == 0 and int(cnts["warnings"]) == 0 else (PFStudioL10n.tr_key("val.issues_fmt") % [int(cnts["errors"]), int(cnts["warnings"]), int(cnts["info"])])
	_core.ctx.diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "Validation", "resource.validated",
		res.resource_name if res.resource_name != "" else res.resource_path.get_file(),
		res.get_instance_id(), "error" if int(cnts["errors"]) > 0 else ("warning" if int(cnts["warnings"]) > 0 else "info"), msg
	)
	if Engine.is_editor_hint() and EditorInterface != null:
		var toaster: EditorToaster = EditorInterface.get_editor_toaster()
		if toaster != null:
			toaster.push_toast("Pixel Forge: %s — %s" % [res.resource_path.get_file(), msg])
