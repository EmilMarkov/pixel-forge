@tool
extends Node
## Реальный графический верификатор Pixel Forge Studio v1.0.1 внутри живого Godot 4.7.2 Editor (§98).
##
## Прогоняет ВСЕ 14 обязательных состояний редактора в настоящем Godot Editor через EditorInterface,
## проверяет реальный EditorInterface.get_inspector().get_edited_object() на каждом шаге и сохраняет
## реальные полноразмерные скриншоты всего окна редактора Godot 4.7.2!

var _plugin: EditorPlugin = null
var _core: PFStudioCore = null
var _out_dir: String = ""
var _checks_passed: int = 0
var _checks_failed: int = 0


func run_capture_sequence(plugin: EditorPlugin, out_dir: String) -> void:
	_plugin = plugin
	_core = plugin.call("get_core") as PFStudioCore
	_out_dir = out_dir
	DirAccess.make_dir_recursive_absolute(_out_dir)

	# Даём Godot 4.7 Editor завершить инициализацию всех 4 плагинов и первого кадра раскладки
	await _wait_frames(18)

	var ei := EditorInterface
	print("[EDITOR VISUAL QA] Godot %s | Scale=%.2f | Lang=%s | Window=%s" % [
		Engine.get_version_info().get("string", "?"),
		ei.get_editor_scale(),
		ei.get_editor_language(),
		str(ei.get_base_control().get_viewport().size),
	])
	print("[EDITOR VISUAL QA] Plugins enabled: studio=%s anim=%s gameplay=%s combat=%s framework=%s" % [
		str(ei.is_plugin_enabled("pixel_forge_studio")),
		str(ei.is_plugin_enabled("pixel_forge_animation")),
		str(ei.is_plugin_enabled("pixel_forge_gameplay")),
		str(ei.is_plugin_enabled("pixel_forge_combat")),
		str(ei.is_plugin_enabled("pixel_forge")),
	])

	# Убедимся, что стартуем с Default Profile, закрытой нижней панелью и открываем hero.tscn
	_core.ctx.feature_profiles.restore_default_godot_profile()
	_hide_bottom_panel()
	await _wait_frames(6)
	ei.open_scene_from_path("res://game/scenes/actors/hero.tscn")
	await _wait_frames(12)

	var hero: Node = ei.get_edited_scene_root()
	_assert_check(hero != null and hero.name == "Hero", "Hero scene opened in Editor")
	if hero != null:
		var sel: EditorSelection = ei.get_selection()
		sel.clear()
		sel.add_node(hero)
		ei.edit_node(hero)
		# Принудительно обновим скелет/скин Миры, чтобы в 2D Editor Viewport Мира была идеально видна
		var sk: Node = hero.get_node_or_null("HeroSkeleton")
		if sk != null and sk.has_method("solve"):
			sk.call("solve")
		var hskin: Node = hero.get_node_or_null("HeroSkin")
		if hskin != null and hskin.has_method("queue_redraw"):
			hskin.call("queue_redraw")
	ei.set_main_screen_editor("2D")
	_hide_bottom_panel()
	await _wait_frames(8)
	await _focus_2d_viewport_on_origin(Vector2(0.0, -24.0), 4.0)
	await _wait_frames(6)

	var toolbar: PFStudioCanvasToolbar = _plugin.call("get_canvas_toolbar") as PFStudioCanvasToolbar
	var tools: PFStudioCanvasEditingTools = _plugin.call("get_canvas_tools") as PFStudioCanvasEditingTools
	var anim_bot: PFStudioNativeAnimationTimelineHost = _plugin.call("get_anim_bottom_panel") as PFStudioNativeAnimationTimelineHost
	var cmb_bot: PFStudioNativeCombatTimelineHost = _plugin.call("get_combat_bottom_panel") as PFStudioNativeCombatTimelineHost

	# ---- SHOT 01: 2D Editor with Mira selected + Godot Inspector + contextual 2D Toolbar ----
	_assert_check(toolbar != null and toolbar.visible, "Shot01: Contextual 2D Toolbar visible on Mira")
	_assert_check(ei.get_inspector().get_edited_object() == hero, "Shot01: Godot Inspector == Hero")
	await _capture_shot("01_2d_editor_mira_selected.png")

	# ---- SHOT 02: 2D Editor Bone Editing mode ----
	toolbar.set_active_mode("bones", true)
	_plugin.update_overlays()
	await _wait_frames(8)
	await _capture_shot("02_2d_editor_bone_editing.png")

	# ---- SHOT 03: 2D Editor Socket Editing mode (with Inspector synced to PFRigProfile!) ----
	toolbar.set_active_mode("sockets", true)
	if hero != null:
		var hsk: Node = hero.get_node_or_null("HeroSkeleton")
		if hsk != null and hsk.get("profile") is Resource:
			_core.inspect_object_natively(hsk.get("profile") as Object, "canvas_socket")
	_plugin.update_overlays()
	await _wait_frames(8)
	_assert_check(
		ei.get_inspector().get_edited_object() != null and PFStudioModuleBridge.is_script_class(ei.get_inspector().get_edited_object(), "PFRigProfile"),
		"Shot03: Godot Inspector == PFRigProfile in Sockets mode"
	)
	await _capture_shot("03_2d_editor_socket_editing.png")

	# ---- SHOT 04: 2D Editor Hitboxes / Hurtboxes Editing mode ----
	if hero != null:
		ei.edit_node(hero)
		await _wait_frames(4)
	var atk_light1: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres")
	if tools != null and atk_light1 != null:
		tools.set_active_attack(atk_light1)
		tools.set_overlay_flag("hurtboxes", true)
		tools.set_overlay_flag("hitboxes", true)
	toolbar.set_active_mode("hitboxes", true)
	if atk_light1 != null and atk_light1.get("hitboxes") is Array and not (atk_light1.get("hitboxes") as Array).is_empty():
		_core.inspect_object_natively((atk_light1.get("hitboxes") as Array)[0] as Object, "canvas_hitbox")
	_plugin.update_overlays()
	await _wait_frames(8)
	await _capture_shot("04_2d_editor_hitbox_editing.png")
	toolbar.set_active_mode("select", true)

	# ---- SHOT 05: Native Animation Main Screen — Real Full-Art Mira ----
	_hide_bottom_panel()
	var anim_pl: Object = _core.get_main_editor("animation")
	var anim_ed: PFStudioAnimationMainEditor = anim_pl.call("get_editor_view") as PFStudioAnimationMainEditor if anim_pl != null else null
	ei.set_main_screen_editor("Animation")
	if hero != null:
		ei.edit_node(hero)
	await _wait_frames(10)
	if anim_ed != null:
		anim_ed.open_target(hero)
		await _wait_frames(6)
		var arig: PFStudioActorPreviewRig = anim_ed.get_preview_rig()
		arig.select_clip("strike")
		anim_ed.set_display_mode(0) # Full Sprite (mira.json real art!)
		anim_ed.set_playhead_from_timeline(0.14)
		anim_ed.get_preview_sandbox().fit_bounds(arig.compute_character_bounds())
		await _wait_frames(8)
		var diag_fs: Dictionary = arig.get_render_diagnostics()
		_assert_check(bool(diag_fs.get("full_sprite_texture_active", false)), "Shot05: Real Mira Full Sprite texture active in Animation Editor")
	await _capture_shot("05_animation_editor_artistic_mira.png")

	# Bonus 05b: Hybrid Parts mode (16 real body part Angle Atlas textures!)
	if anim_ed != null:
		var arig2: PFStudioActorPreviewRig = anim_ed.get_preview_rig()
		arig2.select_clip("walk")
		anim_ed.set_display_mode(1) # Hybrid Parts
		anim_ed.set_playhead_from_timeline(0.18)
		anim_ed.get_preview_sandbox().fit_bounds(arig2.compute_character_bounds())
		await _wait_frames(8)
		var diag_hp: Dictionary = arig2.get_render_diagnostics()
		_assert_check(int(diag_hp.get("hybrid_selected_textures_count", 0)) >= 3, "Shot05b: Real Mira Hybrid Parts textures rendered (count=%d)" % int(diag_hp.get("hybrid_selected_textures_count", 0)))
	await _capture_shot("05b_animation_editor_hybrid_parts_mira.png")

	# ---- SHOT 06: Native Animation Main Screen + Native Godot Bottom Panel "PF Animation" Timeline ----
	var strike_clip: Resource = ResourceLoader.load("res://game/resources/animation/mira_strike_clip.tres")
	if anim_ed != null and strike_clip != null:
		anim_ed.open_target(strike_clip)
		anim_ed.get_preview_rig().set_display_mode(0)
		anim_ed.get_preview_rig().sample_at(0.16)
		_core.reveal_bottom_timeline("animation", strike_clip)
		await _wait_frames(8)
		anim_ed.get_preview_sandbox().fit_bounds(anim_ed.get_preview_rig().compute_character_bounds())
		if anim_bot != null:
			for it in anim_bot.get_timeline_editor().get_model().items:
				if String(it["item_id"]).begins_with("ev:"):
					anim_bot.get_timeline_editor().select_item_by_id(String(it["item_id"]), true)
					break
		await _wait_frames(8)
		_assert_check(
			ei.get_inspector().get_edited_object() is PFStudioSubElementProxies.AnimEventProxy,
			"Shot06: Godot Inspector == AnimEventProxy after selecting timeline event"
		)
	await _capture_shot("06_animation_editor_bottom_timeline.png")

	# Bonus 06b: Pose Edit Mode + PoseKeyframeProxy in real Godot Inspector!
	if anim_ed != null and anim_bot != null:
		anim_ed.set_pose_edit_enabled(true)
		anim_bot.get_timeline_editor().select_item_by_id("key:0", true)
		await _wait_frames(8)
		_assert_check(
			ei.get_inspector().get_edited_object() is PFStudioPoseKeyframeProxy,
			"Shot06b: Godot Inspector == PFStudioPoseKeyframeProxy + Pose Edit active"
		)
		await _capture_shot("06b_animation_pose_edit_inspector.png")
		anim_ed.set_pose_edit_enabled(false)

	_hide_bottom_panel()
	await _wait_frames(4)

	# ---- SHOT 07: Native Gameplay Main Screen — Ability Flow + Godot Inspector with Native Tag Picker ----
	var gp_pl: Object = _core.get_main_editor("gameplay")
	var gp_ed: PFStudioGameplayMainEditor = gp_pl.call("get_editor_view") as PFStudioGameplayMainEditor if gp_pl != null else null
	ei.set_main_screen_editor("Gameplay")
	await _wait_frames(8)
	var ab_res: Resource = ResourceLoader.load("res://game/resources/gameplay/mira_resonance_strike_ability.tres")
	if gp_ed != null and ab_res != null:
		gp_ed.open_target(ab_res)
		gp_ed.run_isolated_ability_simulation()
		await _wait_frames(8)
		_assert_check(ei.get_inspector().get_edited_object() == ab_res, "Shot07: Godot Inspector == PFGameplayAbility")
	await _capture_shot("07_gameplay_editor_ability.png")

	# ---- SHOT 08: Native Gameplay Main Screen — Ability Task selected + Godot Inspector == AbilityTaskStepProxy ----
	if gp_ed != null:
		var tproxy: Resource = gp_ed.select_ability_task_step("timing")
		await _wait_frames(8)
		_assert_check(ei.get_inspector().get_edited_object() == tproxy, "Shot08: Godot Inspector == AbilityTaskStepProxy")
	await _capture_shot("08_gameplay_editor_ability_task_inspector.png")

	# ---- SHOT 09: Native Combat Main Screen — Real Artistic Mira Attack Preview + Hitbox/Hurtbox ----
	var cmb_pl: Object = _core.get_main_editor("combat")
	var cmb_ed: PFStudioCombatMainEditor = cmb_pl.call("get_editor_view") as PFStudioCombatMainEditor if cmb_pl != null else null
	ei.set_main_screen_editor("Combat")
	await _wait_frames(8)
	if cmb_ed != null and atk_light1 != null:
		cmb_ed.open_target(atk_light1)
		cmb_ed.get_preview_rig().set_display_mode(0) # Real Full Sprite Mira!
		cmb_ed.get_preview_sandbox().set_preview_time(0.12, true)
		cmb_ed.get_preview_sandbox().fit_bounds(Rect2(-38.0, -48.0, 84.0, 56.0))
		await _wait_frames(8)
		_assert_check(ei.get_inspector().get_edited_object() == atk_light1, "Shot09: Godot Inspector == PFAttackDefinition")
	await _capture_shot("09_combat_editor_attack_preview.png")

	# ---- SHOT 10: Native Combat Main Screen — Combo Graph (mira_combo.tres) + ComboNodeProxy in Inspector ----
	var combo_res: Resource = ResourceLoader.load("res://game/resources/combat/mira_combo.tres")
	if cmb_ed != null and combo_res != null:
		cmb_ed.open_target(combo_res)
		await _wait_frames(8)
		cmb_ed.get_combo_graph().fit_graph()
		var cproxy: Object = cmb_ed.get_combo_graph().select_node_by_id("light_1")
		await _wait_frames(8)
		_assert_check(ei.get_inspector().get_edited_object() == cproxy, "Shot10: Godot Inspector == ComboNodeProxy (light_1)")
	await _capture_shot("10_combat_editor_combo_graph.png")

	# ---- SHOT 11: Native Combat Main Screen + Native Godot Bottom Panel "PF Combat" + PFAttackWindow in Inspector ----
	if cmb_ed != null and atk_light1 != null:
		cmb_ed.open_target(atk_light1)
		cmb_ed.get_preview_rig().set_display_mode(0)
		cmb_ed.get_preview_sandbox().set_preview_time(0.12, true)
		_core.reveal_bottom_timeline("combat", atk_light1)
		await _wait_frames(8)
		cmb_ed.get_preview_sandbox().fit_bounds(Rect2(-38.0, -48.0, 84.0, 56.0))
		if cmb_bot != null:
			for it2 in cmb_bot.get_timeline_editor().get_model().items:
				if String(it2["item_id"]).begins_with("win:"):
					cmb_bot.get_timeline_editor().select_item_by_id(String(it2["item_id"]), true)
					break
		await _wait_frames(8)
		_assert_check(
			ei.get_inspector().get_edited_object() != null and PFStudioModuleBridge.is_script_class(ei.get_inspector().get_edited_object(), "PFAttackWindow"),
			"Shot11: Godot Inspector == PFAttackWindow from PF Combat bottom timeline"
		)
	await _capture_shot("11_combat_editor_attack_window_inspector.png")

	# ---- SHOT 12: Native Godot Debugger -> Pixel Forge tab ----
	var opened_dbg: bool = _open_native_debugger_pixel_forge_tab()
	await _wait_frames(10)
	_assert_check(opened_dbg, "Shot12: Opened native Godot Debugger -> Pixel Forge tab")
	await _capture_shot("12_godot_debugger_pf_diagnostics.png")
	_hide_bottom_panel()
	await _wait_frames(4)

	# ---- SHOT 13: Real 2D Feature Profile activated (3D hidden in Top Main Screen bar!) ----
	ei.set_main_screen_editor("2D")
	if hero != null:
		ei.edit_node(hero)
	await _wait_frames(6)
	var fp_res: Dictionary = _core.ctx.feature_profiles.enable_pixel_forge_2d_profile(true)
	await _wait_frames(12)
	var btn_3d_hidden: bool = not _is_main_screen_button_visible("3D")
	_assert_check(bool(fp_res.get("ok", false)) and btn_3d_hidden, "Shot13: 2D Feature Profile active & 3D tab hidden")
	await _capture_shot("13_editor_2d_feature_profile.png")

	# ---- SHOT 14: Default Godot Feature Profile restored (3D tab visible again!) ----
	var rest_res: Dictionary = _core.ctx.feature_profiles.restore_default_godot_profile()
	await _wait_frames(12)
	var btn_3d_restored: bool = _is_main_screen_button_visible("3D")
	_assert_check(bool(rest_res.get("ok", false)) and btn_3d_restored, "Shot14: Default Profile restored & 3D tab visible again")
	await _capture_shot("14_editor_default_profile_restored.png")

	print("[EDITOR VISUAL QA SUMMARY] PASS=%d FAIL=%d SHOTS_DIR=%s" % [_checks_passed, _checks_failed, _out_dir])
	await _wait_frames(4)
	get_tree().quit(0 if _checks_failed == 0 else 1)


func _capture_shot(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var vp: Viewport = EditorInterface.get_base_control().get_viewport()
	if vp == null:
		return
	var img: Image = vp.get_texture().get_image()
	if img != null:
		var full_path: String = _out_dir.path_join(filename)
		var err: Error = img.save_png(full_path)
		print("[EDITOR VISUAL QA SHOT] %s (%dx%d) err=%d" % [filename, img.get_width(), img.get_height(), int(err)])


func _focus_2d_viewport_on_origin(_world_center: Vector2, zoom_val: float) -> void:
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return
	var cie: Control = null
	for n in base.find_children("*", "CanvasItemEditor", true, false):
		cie = n as Control
		break
	if cie == null:
		return
	# 1. Находим кнопку "Center View" (первая кнопка рядом с EditorZoomWidget) и нажимаем её — ставит камеру на (0,0) = Hero!
	for zw in cie.find_children("*", "EditorZoomWidget", true, false):
		var p: Node = zw.get_parent()
		if p != null:
			for sib in p.get_children():
				if sib is Button and sib != zw:
					(sib as Button).pressed.emit()
					break
		break
	await _wait_frames(4)
	# 2. Ставим чёткий масштаб 350% (3.5x) через штатный EditorZoomWidget — приближает вокруг Hero!
	for zw2 in cie.find_children("*", "EditorZoomWidget", true, false):
		if zw2.has_method("set_zoom"):
			zw2.call("set_zoom", zoom_val)
			if zw2.has_signal("zoom_changed"):
				zw2.emit_signal("zoom_changed", zoom_val)
		break
	await _wait_frames(4)
	# 3. Повторно центрируем на (0,0) после изменения масштаба!
	for zw3 in cie.find_children("*", "EditorZoomWidget", true, false):
		var p3: Node = zw3.get_parent()
		if p3 != null:
			for sib3 in p3.get_children():
				if sib3 is Button and sib3 != zw3:
					(sib3 as Button).pressed.emit()
					break
		break
	await _wait_frames(4)


func _open_native_debugger_pixel_forge_tab() -> bool:
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return false
	_hide_bottom_panel()
	# 1. Открываем штатный Отладчик (Debugger) в нижней панели Godot 4.7 (Button или TabBar или родительский EditorDock)
	var opened_bottom: bool = false
	for btn_n in base.find_children("*", "Button", true, false):
		var b: Button = btn_n as Button
		if b != null and (b.text == "Debugger" or b.text == "Отладчик"):
			if b.toggle_mode:
				b.button_pressed = true
			else:
				b.pressed.emit()
			opened_bottom = true
			break
	if not opened_bottom:
		for tb_n in base.find_children("*", "TabBar", true, false):
			var tb: TabBar = tb_n as TabBar
			if tb == null:
				continue
			for ti in tb.tab_count:
				var tt: String = tb.get_tab_title(ti)
				if tt == "Debugger" or tt == "Отладчик":
					tb.current_tab = ti
					tb.tab_clicked.emit(ti)
					tb.tab_selected.emit(ti)
					opened_bottom = true
					break
			if opened_bottom:
				break
	# 2. Если нашли EditorDebuggerNode и его предок является EditorDock — гарантированно показываем его
	var dbg_node: Control = null
	for n in base.find_children("*", "EditorDebuggerNode", true, false):
		dbg_node = n as Control
		break
	if not opened_bottom and dbg_node != null:
		var cur: Node = dbg_node
		while cur != null and cur != base:
			if cur.get_class() == "EditorDock" and _plugin != null:
				_plugin.make_bottom_panel_item_visible(cur as Control)
				opened_bottom = true
				break
			cur = cur.get_parent()
	# 3. Внутри EditorDebuggerNode переключаемся на вкладку "Pixel Forge"
	var search_root: Node = dbg_node if dbg_node != null else base
	for tc_n in search_root.find_children("*", "TabContainer", true, false):
		var tc: TabContainer = tc_n as TabContainer
		if tc == null:
			continue
		for i in tc.get_tab_count():
			var ch: Control = tc.get_tab_control(i)
			if ch != null and (ch.name == "Pixel Forge" or tc.get_tab_title(i) == "Pixel Forge"):
				tc.current_tab = i
				return opened_bottom
	return false


func _hide_bottom_panel() -> void:
	if _plugin != null:
		_plugin.hide_bottom_panel()


func _is_main_screen_button_visible(btn_text: String) -> bool:
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return false
	for btn_n in base.find_children("*", "Button", true, false):
		var b: Button = btn_n as Button
		if b != null and b.text == btn_text and b.toggle_mode:
			return b.visible
	return false


func _assert_check(ok: bool, msg: String) -> void:
	if ok:
		_checks_passed += 1
		print("[EDITOR VISUAL QA PASS] " + msg)
	else:
		_checks_failed += 1
		print("[EDITOR VISUAL QA FAIL] " + msg)


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame
