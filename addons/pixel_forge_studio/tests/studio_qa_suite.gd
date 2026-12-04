extends Control
## Полная QA-сюита Pixel Forge Studio v1.0.1 — Native Editor Integration & UX Redesign (§§80-87).
##
## Покрывает:
## - S01: Multi-Plugin Architecture (Animation / Gameplay / Combat Main Screens, NO monolithic Studio tab, shared PFStudioCore)
## - S02: Monolithic Shell Removal & Legacy Dock Handoff (§65, §66)
## - S03: Actor-First Context Resolver (Hero/Mira & Watchman)
## - S04: Real Artistic Character Preview QA (Full Sprite + Hybrid Parts + Procedural + Fit Character + Isolation, §82)
## - S05: Inspector Synchronization QA (8-step Ability->Task->Combat->Window->Animation->Event->2D->Node + ComboNode, §81)
## - S06: Canvas Editing QA (Contextual Toolbar + Bones/IK/Sockets/Hitboxes/Hurtboxes + Undo/Redo + Escape + Zoom/Pan safety, §83)
## - S07: Feature Profile 2D & Safe Restore (§60-61)
## - S08: Resource Editing, Compound Undo/Redo, Selection Cycle Guard & External Conflicts (§84)
## - S09: Native Bottom Panel Timelines (PF Animation & PF Combat, Window CRUD + Snap + Read-Only Guard)
## - S10: Native Gameplay Editor & Golden Workflow E (Flow, Sandbox Sim, Save->Runtime ASC)
## - S11: Native Combat Editor & Golden Workflow D (Animated Preview, Isolated Swept Sim, Combo Graph)
## - S12: Native Godot Debugger Integration & Golden Workflow F (Honest Disconnected + Live IPC + Validation)
## - S13: Validation Service & EN/RU Localization Cleanliness (§58 — 0 prompt leakage)
## - S14: Optional Dependencies & Parse-Level Decoupling (0 hard preloads in core/editors)
## - S15: Resource Index Performance Benchmark (100 / 1000 / 5000 .tres files)
## - S16: Playback Stop/Loop Accuracy, Overlay Follow, ScrubBar Removal & Live Animation Authoring
## - S17: Combat Loop/Timeline Sync & Full-Studio Undo/Redo Integrity (Proxies, Graph, Timelines, 2D Canvas)

const ANIM_ED_SCENE := preload("res://addons/pixel_forge_studio/editors/animation/animation_main_editor.tscn")
const GP_ED_SCENE := preload("res://addons/pixel_forge_studio/editors/gameplay/gameplay_main_editor.tscn")
const CMB_ED_SCENE := preload("res://addons/pixel_forge_studio/editors/combat/combat_main_editor.tscn")

var _pass_count: int = 0
var _fail_count: int = 0
var _quit_when_done: bool = false
var _tmp_root: String = ""
var _metrics: Dictionary = {}


func _ready() -> void:
	var win: Window = get_window()
	if win != null:
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		win.content_scale_factor = 1.0
	var run_qa: bool = false
	for a in OS.get_cmdline_user_args():
		if a == "--qa":
			run_qa = true
		elif a == "--quit-when-done":
			_quit_when_done = true
	_tmp_root = OS.get_temp_dir().path_join("pf_studio_v101_qa_%d" % Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	if run_qa:
		call_deferred("_run_full_suite")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass_count += 1
		print("[STUDIO v1.0.2 QA PASS] " + label)
	else:
		_fail_count += 1
		printerr("[STUDIO v1.0.2 QA FAIL] " + label)


func _wait_frames(n: int = 2) -> void:
	for _i in n:
		await get_tree().process_frame


func _run_full_suite() -> void:
	await _qa_s01_multi_plugin_and_shared_core()
	await _qa_s02_shell_removal_and_legacy_handoff()
	await _qa_s03_actor_first_context_resolver()
	await _qa_s04_real_artistic_preview_and_isolation()
	await _qa_s05_inspector_synchronization()
	await _qa_s06_canvas_editing_tools()
	await _qa_s07_feature_profile_2d()
	await _qa_s08_resource_editing_and_compound_undo()
	await _qa_s09_native_bottom_timelines()
	await _qa_s10_gameplay_editor_and_workflow_e()
	await _qa_s11_combat_editor_and_workflow_d()
	await _qa_s12_debugger_integration_and_workflow_f()
	await _qa_s13_validation_and_l10n_cleanliness()
	await _qa_s14_optional_deps_and_parse_decoupling()
	await _qa_s15_performance_benchmark()
	await _qa_s16_playback_overlays_and_animation_editing()
	await _qa_s17_combat_loop_sync_and_undo_integrity()
	await _qa_s18_zero_showcase_leaks_and_preview_provider()
	await _qa_s19_universal_actor_context_and_pin_lifecycle()
	await _qa_s20_incomplete_preview_and_empty_resources()
	await _qa_s21_empty_clip_drag_cancel_and_delete_last_key()
	await _qa_s22_proxy_lifetime_100plus_and_stable_identity()
	await _qa_s23_multi_actor_debugger_and_honest_gameplay_tester()
	await _qa_s24_five_plugin_lifecycle_and_open_close_perf()

	print("[STUDIO v1.0.2 QA METRICS] " + JSON.stringify(_metrics))
	print("[STUDIO v1.0.2 QA SUMMARY] PASS=%d FAIL=%d" % [_pass_count, _fail_count])

	PFStudioCore.reset_for_tests()
	await _wait_frames(2)
	_remove_dir_recursive(_tmp_root)
	if _quit_when_done:
		get_tree().quit(0 if _fail_count == 0 else 1)


# ============================================================================== S01: MULTI-PLUGIN & SHARED CORE (§10, §11, §80)
func _qa_s01_multi_plugin_and_shared_core() -> void:
	var core_src: String = (load("res://addons/pixel_forge_studio/plugin.gd") as Script).source_code
	var no_monolith: bool = core_src.find("return false") >= 0 and core_src.find("return \"Studio\"") < 0

	var sub_ok: bool = true
	for pair in [["pixel_forge_animation", "Animation"], ["pixel_forge_gameplay", "Gameplay"], ["pixel_forge_combat", "Combat"]]:
		var cfg := ConfigFile.new()
		var p_cfg: String = "res://addons/%s/plugin.cfg" % String(pair[0])
		var p_gd: String = "res://addons/%s/plugin.gd" % String(pair[0])
		if cfg.load(p_cfg) != OK or not FileAccess.file_exists(p_gd):
			sub_ok = false
			continue
		var s: String = (load(p_gd) as Script).source_code
		if s.find("return true") < 0 or s.find("return \"%s\"" % String(pair[1])) < 0:
			sub_ok = false

	# 3x циклы acquire/release общего PFStudioCore (строго ОДИН shared Context для всех владельцев!)
	var cycles_ok: bool = true
	for c in 3:
		var o1 := RefCounted.new()
		var o2 := RefCounted.new()
		var o3 := RefCounted.new()
		var c1: PFStudioCore = PFStudioCore.acquire(o1, _tmp_root.path_join("s01_%d" % c))
		var c2: PFStudioCore = PFStudioCore.acquire(o2)
		var c3: PFStudioCore = PFStudioCore.acquire(o3)
		if c1 != c2 or c2 != c3 or c1.ctx != c3.ctx:
			cycles_ok = false
		PFStudioCore.release(o1)
		PFStudioCore.release(o2)
		if PFStudioCore.get_shared() == null:
			cycles_ok = false
		PFStudioCore.release(o3)
		if PFStudioCore.get_shared() != null:
			cycles_ok = false

	_check(
		no_monolith and sub_ok and cycles_ok,
		"S01 (Native Multi-Plugin & Shared Core): no_monolith=%s 3_main_screens=%s 3x_shared_lifecycle=%s" % [str(no_monolith), str(sub_ok), str(cycles_ok)]
	)


# ============================================================================== S02: SHELL REMOVAL & LEGACY HANDOFF (§65, §66)
func _qa_s02_shell_removal_and_legacy_handoff() -> void:
	var removed_ok: bool = (
		not FileAccess.file_exists("res://addons/pixel_forge_studio/shell/studio_main_screen.tscn")
		and not FileAccess.file_exists("res://addons/pixel_forge_studio/components/inspector/shared_inspector.tscn")
		and not FileAccess.file_exists("res://addons/pixel_forge_studio/components/resource_browser/resource_browser.tscn")
		and not FileAccess.file_exists("res://addons/pixel_forge_studio/themes/studio_theme.gd")
		and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://addons/pixel_forge_studio/workspaces"))
	)
	var sub_owner := RefCounted.new()
	var core_owner := RefCounted.new()
	# Суб-плагин сам по себе НЕ скрывает legacy-доки; скрытие включает только Studio Core plugin!
	PFStudioCore.acquire(sub_owner, _tmp_root.path_join("s02_state"), false)
	var sub_keeps_legacy: bool = not (Engine.has_meta(&"pf_studio_native_active") and bool(Engine.get_meta(&"pf_studio_native_active")))
	PFStudioCore.acquire(core_owner, "", true)
	var active_flag: bool = Engine.has_meta(&"pf_studio_native_active") and bool(Engine.get_meta(&"pf_studio_native_active"))
	PFStudioCore.release(core_owner, true)
	var restored_while_sub_alive: bool = not Engine.has_meta(&"pf_studio_native_active")
	PFStudioCore.release(sub_owner, false)
	_check(
		removed_ok and sub_keeps_legacy and active_flag and restored_while_sub_alive,
		"S02 (Shell Removal & Legacy Dock Handoff): old_shell_deleted=%s sub_keeps_legacy=%s core_override_on=%s restored_on_core_disable=%s" % [
			str(removed_ok), str(sub_keeps_legacy), str(active_flag), str(restored_while_sub_alive)
		]
	)


# ============================================================================== S03: ACTOR-FIRST CONTEXT RESOLVER (§28, §35, §41)
func _qa_s03_actor_first_context_resolver() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s03_state"))
	var hero_inst: Node = (load("res://game/scenes/actors/hero.tscn") as PackedScene).instantiate()
	add_child(hero_inst)
	var watch_inst: Node = (load("res://game/scenes/actors/watchman.tscn") as PackedScene).instantiate()
	add_child(watch_inst)
	await _wait_frames(1)

	var r_hero: Dictionary = PFStudioActorContextResolver.resolve_from_node(hero_inst.get_node("HeroSkeleton"))
	var r_watch: Dictionary = PFStudioActorContextResolver.resolve_from_node(watch_inst)
	var hero_ok: bool = (
		bool(r_hero["valid"])
		and r_hero["actor_node"] == hero_inst
		and r_hero["anim_controller"] != null
		and r_hero["skin"] != null
		and r_hero["ability_system"] != null
		and String(r_hero["art_manifest_path"]).find("mira.json") >= 0
	)
	var watch_ok: bool = bool(r_watch["valid"]) and r_watch["combat_component"] != null and not (r_watch["hurtboxes"] as Array).is_empty()
	var clips: Array[Dictionary] = PFStudioActorContextResolver.get_actor_clips(r_hero, core.ctx.resource_index)
	var abils: Array[Dictionary] = PFStudioActorContextResolver.get_actor_abilities(r_hero, core.ctx.resource_index)
	var cmbs: Dictionary = PFStudioActorContextResolver.get_actor_combat_resources(r_hero, core.ctx.resource_index)

	hero_inst.queue_free()
	watch_inst.queue_free()
	PFStudioCore.release(owner)
	_check(
		hero_ok and watch_ok and clips.size() >= 5 and abils.size() >= 3 and (cmbs["attacks"] as Array).size() >= 4,
		"S03 (Actor-First Context Resolver): hero=%s watchman=%s clips=%d abilities=%d attacks=%d" % [
			str(hero_ok), str(watch_ok), clips.size(), abils.size(), (cmbs["attacks"] as Array).size()
		]
	)


# ============================================================================== S04: REAL ARTISTIC CHARACTER PREVIEW QA (§5, §82)
func _qa_s04_real_artistic_preview_and_isolation() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s04_state"))
	var hero_inst: Node = (load("res://game/scenes/actors/hero.tscn") as PackedScene).instantiate()
	add_child(hero_inst)
	await _wait_frames(1)

	var anim_ed: PFStudioAnimationMainEditor = ANIM_ED_SCENE.instantiate() as PFStudioAnimationMainEditor
	add_child(anim_ed)
	anim_ed.setup(core)
	anim_ed.open_target(hero_inst)
	anim_ed.set_editor_visible(true)
	await _wait_frames(3)

	var rig: PFStudioActorPreviewRig = anim_ed.get_preview_rig()
	var sb: PFStudioPreviewSandbox = anim_ed.get_preview_sandbox()

	# 1. Full Sprite mode: проверяем РЕАЛЬНУЮ текстуру спрайта (не пустой скелет!)
	var fs_ok: bool = rig.set_display_mode(0)
	rig.select_clip("walk")
	rig.sample_at(0.12)
	await _wait_frames(2)
	var diag_fs: Dictionary = rig.get_render_diagnostics()

	# 2. Hybrid Parts mode: проверяем РЕАЛЬНЫЙ PFPixelSkin2D + многослойные части тела / Angle Atlas!
	var hp_ok: bool = rig.set_display_mode(1)
	rig.sample_at(0.18)
	await _wait_frames(2)
	var diag_hp: Dictionary = rig.get_render_diagnostics()

	# 3. Procedural mode
	var pr_ok: bool = rig.set_display_mode(2)
	rig.sample_at(0.08)
	await _wait_frames(1)

	# 4. Fit Character + World2D Isolation + Suspension when hidden
	var fit_z: int = sb.fit_bounds(rig.compute_character_bounds())
	var iso_ok: bool = sb.get_sandbox_world_2d() != get_world_2d() and is_equal_approx(Engine.time_scale, 1.0)
	anim_ed.set_editor_visible(false)
	var hidden_stopped: bool = not sb.is_viewport_actively_updating()

	anim_ed.dispose()
	anim_ed.queue_free()
	hero_inst.queue_free()
	PFStudioCore.release(owner)
	await _wait_frames(1)

	var real_art_ok: bool = (
		bool(diag_fs["has_skin"])
		and fs_ok and bool(diag_fs["full_sprite_texture_active"]) and int(diag_fs["art_clips_attached"]) >= 15
		and hp_ok and int(diag_hp["hybrid_parts_count"]) >= 10 and int(diag_hp["hybrid_selected_textures_count"]) >= 3
		and pr_ok and fit_z >= 3 and iso_ok and hidden_stopped
	)
	_check(
		real_art_ok,
		"S04 (Real Artistic Preview QA): skin=%s full_sprite_tex=%s art_clips=%d hybrid_parts=%d rendered_tex=%d fit_zoom=%dx isolated=%s stopped_hidden=%s" % [
			str(diag_fs["has_skin"]), str(diag_fs["full_sprite_texture_active"]), int(diag_fs["art_clips_attached"]),
			int(diag_hp["hybrid_parts_count"]), int(diag_hp["hybrid_selected_textures_count"]), fit_z, str(iso_ok), str(hidden_stopped)
		]
	)


# ============================================================================== S05: INSPECTOR SYNCHRONIZATION QA (8-STEP §81)
func _qa_s05_inspector_synchronization() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s05_state"))
	var sel: PFStudioSelectionService = core.ctx.selection_service

	var gp_ed: PFStudioGameplayMainEditor = GP_ED_SCENE.instantiate() as PFStudioGameplayMainEditor
	var cmb_ed: PFStudioCombatMainEditor = CMB_ED_SCENE.instantiate() as PFStudioCombatMainEditor
	var anim_ed: PFStudioAnimationMainEditor = ANIM_ED_SCENE.instantiate() as PFStudioAnimationMainEditor
	var cmb_bot := PFStudioNativeCombatTimelineHost.new()
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	var hero_inst: Node = (load("res://game/scenes/actors/hero.tscn") as PackedScene).instantiate()
	add_child(gp_ed); add_child(cmb_ed); add_child(anim_ed); add_child(cmb_bot); add_child(anim_bot); add_child(hero_inst)
	gp_ed.setup(core); cmb_ed.setup(core); anim_ed.setup(core); cmb_bot.setup(core); anim_bot.setup(core)
	await _wait_frames(1)

	# 1. Open Ability -> Inspector == PFGameplayAbility
	var ab: Resource = ResourceLoader.load("res://game/resources/gameplay/mira_resonance_strike_ability.tres").duplicate(true)
	gp_ed.open_target(ab)
	var step1_ok: bool = sel.get_actual_inspected_object() == ab

	# 2. Select Ability Task -> Inspector == AbilityTaskStepProxy (and editing updates real ab with Undo!)
	var task_proxy: Resource = gp_ed.select_ability_task_step("timing")
	var step2_ok: bool = sel.get_actual_inspected_object() == task_proxy
	var orig_dur: float = float(ab.get("duration_sec"))
	task_proxy.set("duration_sec", 0.42)
	var task_mut_ok: bool = is_equal_approx(float(ab.get("duration_sec")), 0.42)
	core.ctx.undo_redo.undo()
	var task_undo_ok: bool = is_equal_approx(float(ab.get("duration_sec")), orig_dur)

	# 3. Switch to Combat -> Open Attack -> Inspector == PFAttackDefinition
	var atk: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true)
	cmb_ed.open_target(atk)
	var step3_ok: bool = sel.get_actual_inspected_object() == atk

	# 4. Select Attack Window on Combat Timeline -> Inspector == exact PFAttackWindow Resource!
	cmb_bot.bind_attack(atk)
	var win_iid: String = ""
	for it in cmb_bot.get_timeline_editor().get_model().items:
		if String(it["item_id"]).begins_with("win:"):
			win_iid = String(it["item_id"]); break
	var sel_win: Variant = cmb_bot.get_timeline_editor().select_item_by_id(win_iid, true)
	var step4_ok: bool = sel_win is Resource and PFStudioModuleBridge.is_script_class(sel_win as Object, "PFAttackWindow") and sel.get_actual_inspected_object() == sel_win

	# 5. Switch to Animation -> Open Pose Clip -> Inspector == PFPixelPoseClip
	var clip: Resource = ResourceLoader.load("res://game/resources/animation/mira_strike_clip.tres").duplicate(true)
	anim_ed.open_target(clip)
	var step5_ok: bool = sel.get_actual_inspected_object() == clip

	# 6. Select Animation Event on Timeline -> Inspector == AnimEventProxy (edits real clip.events + Undo!)
	anim_bot.bind_clip(clip)
	var ev_iid: String = ""
	for it2 in anim_bot.get_timeline_editor().get_model().items:
		if String(it2["item_id"]).begins_with("ev:"):
			ev_iid = String(it2["item_id"]); break
	var sel_ev: Variant = anim_bot.get_timeline_editor().select_item_by_id(ev_iid, true)
	var step6_ok: bool = sel_ev is PFStudioSubElementProxies.AnimEventProxy and sel.get_actual_inspected_object() == sel_ev
	var old_ev_t: float = float(((clip.get("events") as Array)[0] as Dictionary)["time"])
	(sel_ev as Resource).set("normalized_time", 0.77)
	var ev_mut_ok: bool = is_equal_approx(float(((clip.get("events") as Array)[0] as Dictionary)["time"]), 0.77)
	core.ctx.undo_redo.undo()
	var ev_undo_ok: bool = is_equal_approx(float(((clip.get("events") as Array)[0] as Dictionary)["time"]), old_ev_t)

	# 7. Return to 2D -> Select Scene Node (Hero) -> Inspector == Hero
	core.inspect_object_natively(hero_inst, "2d_scene_tree")
	var step7_ok: bool = sel.get_actual_inspected_object() == hero_inst

	gp_ed.dispose(); cmb_ed.dispose(); anim_ed.dispose()
	gp_ed.queue_free(); cmb_ed.queue_free(); anim_ed.queue_free(); cmb_bot.queue_free(); anim_bot.queue_free(); hero_inst.queue_free()
	PFStudioCore.release(owner)
	await _wait_frames(1)

	var all_ok: bool = step1_ok and step2_ok and task_mut_ok and task_undo_ok and step3_ok and step4_ok and step5_ok and step6_ok and ev_mut_ok and ev_undo_ok and step7_ok
	_check(
		all_ok,
		"S05 (Inspector Synchronization 8-Step QA): ab=%s task+undo=%s atk=%s win=%s clip=%s ev+undo=%s node=%s" % [
			str(step1_ok), str(step2_ok and task_mut_ok and task_undo_ok), str(step3_ok), str(step4_ok), str(step5_ok), str(step6_ok and ev_mut_ok and ev_undo_ok), str(step7_ok)
		]
	)


# ============================================================================== S06: CANVAS EDITING TOOLS QA (§23-26, §75, §83)
func _qa_s06_canvas_editing_tools() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s06_state"))
	var tools := PFStudioCanvasEditingTools.new()
	tools.setup(core)
	var tb := PFStudioCanvasToolbar.new()
	add_child(tb)

	# 1. Contextual toolbar hides on plain Sprite2D, shows on Watchman (has Skeleton + Hurtboxes + Combat!)
	var plain_sp := Sprite2D.new()
	add_child(plain_sp)
	tb.set_contextual_visibility(PFStudioActorContextResolver.resolve_from_node(plain_sp))
	var hidden_on_plain: bool = not tb.visible

	var watch_inst: Node2D = (load("res://game/scenes/actors/watchman.tscn") as PackedScene).instantiate() as Node2D
	add_child(watch_inst)
	await _wait_frames(2)
	var sk: Node2D = watch_inst.get_node("WatchmanSkeleton") as Node2D
	if sk.has_method("solve"):
		sk.call("solve")
	var w_ctx: Dictionary = PFStudioActorContextResolver.resolve_from_node(watch_inst)
	# Используем дубликаты профиля и атаки, чтобы не мутировать .tres на диске!
	var dup_prof: Resource = (w_ctx["rig_profile"] as Resource).duplicate(true)
	sk.set("profile", dup_prof)
	w_ctx["rig_profile"] = dup_prof
	var dup_atk: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true)

	tb.set_contextual_visibility(w_ctx)
	var shown_on_actor: bool = tb.visible
	tools.set_actor_context(w_ctx)
	tools.set_active_attack(dup_atk)
	var xf := Transform2D.IDENTITY

	# 2. Select pass-through & Zoom/Pan never blocked
	tools.set_mode("select")
	var mb_mid := InputEventMouseButton.new()
	mb_mid.button_index = MOUSE_BUTTON_MIDDLE; mb_mid.pressed = true
	var passthrough_ok: bool = not tools.forward_gui_input(mb_mid)

	# 3. Bone Drag + Escape Cancel + Undo/Redo
	tools.set_mode("bones")
	var hand_w: Vector2 = sk.call("get_joint_world", "hand_n") as Vector2
	var orig_arm: Vector2 = (sk.get("current_pose") as Resource).get("arm_near") as Vector2
	var b_beg: bool = tools.begin_drag_at_screen(hand_w, xf)
	tools.update_drag_to_screen(hand_w + Vector2(14.0, -8.0), xf)
	tools.cancel_active_drag()
	var esc_bone_ok: bool = b_beg and (sk.get("current_pose") as Resource).get("arm_near") == orig_arm
	tools.begin_drag_at_screen(hand_w, xf)
	tools.update_drag_to_screen(hand_w + Vector2(12.0, -6.0), xf)
	tools.finish_drag()
	var moved_arm: Vector2 = (sk.get("current_pose") as Resource).get("arm_near") as Vector2
	core.ctx.undo_redo.undo()
	var bone_undo_ok: bool = moved_arm != orig_arm and (sk.get("current_pose") as Resource).get("arm_near") == orig_arm

	# 4. Socket Drag (item_tip — Golden Workflow C, §75!) + Inspector sync + Undo/Redo
	tools.set_mode("sockets")
	var tip_w: Vector2 = sk.call("get_joint_world", "item_tip") as Vector2
	var orig_wlen: float = float(dup_prof.get("weapon_length"))
	var s_beg: bool = tools.begin_drag_at_screen(tip_w, xf)
	tools.update_drag_to_screen(tip_w + Vector2(10.0, 0.0), xf)
	tools.finish_drag()
	var new_wlen: float = float(dup_prof.get("weapon_length"))
	var sock_insp_ok: bool = core.ctx.selection_service.get_actual_inspected_object() == dup_prof
	core.ctx.undo_redo.undo()
	var sock_ok: bool = s_beg and not is_equal_approx(new_wlen, orig_wlen) and is_equal_approx(float(dup_prof.get("weapon_length")), orig_wlen) and sock_insp_ok

	# 5. Hitbox Resize + Undo/Redo
	tools.set_mode("hitboxes")
	var hb0: Resource = (dup_atk.get("hitboxes") as Array)[0] as Resource
	var orig_rad: float = float(hb0.get("radius_px"))
	var hb_off: Vector2 = hb0.get("local_offset") as Vector2
	var rim_p: Vector2 = watch_inst.global_position + hb_off + Vector2(orig_rad, 0.0)
	var h_beg: bool = tools.begin_drag_at_screen(rim_p, xf)
	tools.update_drag_to_screen(rim_p + Vector2(9.0, 0.0), xf)
	tools.finish_drag()
	var new_rad: float = float(hb0.get("radius_px"))
	core.ctx.undo_redo.undo()
	var hb_ok: bool = h_beg and new_rad > orig_rad + 5.0 and is_equal_approx(float(hb0.get("radius_px")), orig_rad)

	# 6. Hurtbox Move + Undo/Redo
	tools.set_mode("hurtboxes")
	var hu0: Node2D = (w_ctx["hurtboxes"] as Array)[0] as Node2D
	var cs0: CollisionShape2D = PFStudioCanvasEditingTools._find_collision_shape(hu0)
	var orig_hpos: Vector2 = cs0.position
	var cen_hu: Vector2 = hu0.global_position + orig_hpos
	var hu_beg: bool = tools.begin_drag_at_screen(cen_hu, xf)
	tools.update_drag_to_screen(cen_hu + Vector2(6.0, -4.0), xf)
	tools.finish_drag()
	var moved_hpos: Vector2 = cs0.position
	core.ctx.undo_redo.undo()
	var hu_ok: bool = hu_beg and moved_hpos != orig_hpos and cs0.position.is_equal_approx(orig_hpos)

	tb.queue_free(); plain_sp.queue_free(); watch_inst.queue_free()
	PFStudioCore.release(owner)
	await _wait_frames(1)

	_check(
		hidden_on_plain and shown_on_actor and passthrough_ok and esc_bone_ok and bone_undo_ok and sock_ok and hb_ok and hu_ok,
		"S06 (Canvas Editing QA): ctx_tb=%s pass=%s bone+esc+undo=%s socket+insp+undo=%s hitbox=%s hurtbox=%s" % [
			str(hidden_on_plain and shown_on_actor), str(passthrough_ok), str(esc_bone_ok and bone_undo_ok), str(sock_ok), str(hb_ok), str(hu_ok)
		]
	)


# ============================================================================== S07: FEATURE PROFILE 2D (§60-61)
func _qa_s07_feature_profile_2d() -> void:
	var pdir: String = _tmp_root.path_join("s07_profiles")
	var fpm := PFStudioFeatureProfileManager.new()
	fpm.setup(null, _tmp_root.path_join("s07_state.cfg"))
	fpm.set_test_override(pdir, "UserOrig")
	var en_r: Dictionary = fpm.enable_pixel_forge_2d_profile(true)
	var fa := FileAccess.open(String(en_r.get("path", "")), FileAccess.READ)
	var parsed: Variant = JSON.parse_string(fa.get_as_text()) if fa != null else null
	if fa != null: fa.close()
	var dis: Array = (parsed as Dictionary).get("disabled_features", []) as Array if parsed is Dictionary else []
	var profile_ok: bool = dis.has("3d") and not dis.has("script") and not dis.has("filesystem_dock")
	var r1: Dictionary = fpm.on_studio_disabled()
	var restore_ok: bool = bool(r1.get("restored", false)) and fpm.get_current_profile_name() == "UserOrig"
	fpm.enable_pixel_forge_2d_profile(false)
	fpm.set_test_override(pdir, "ManualSwitch")
	var r2: Dictionary = fpm.on_studio_disabled()
	var manual_ok: bool = (not bool(r2.get("restored", true))) and fpm.get_current_profile_name() == "ManualSwitch"
	fpm.restore_default_godot_profile()
	var def_ok: bool = fpm.get_current_profile_name() == ""
	_check(profile_ok and restore_ok and manual_ok and def_ok, "S07 (Feature Profile 2D & Safe Restore): hides_3d=%s restore_prev=%s respect_manual=%s default=%s" % [str(profile_ok), str(restore_ok), str(manual_ok), str(def_ok)])


# ============================================================================== S08: RESOURCE EDITING, COMPOUND UNDO & CYCLE GUARD (§84)
func _qa_s08_resource_editing_and_compound_undo() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s08_state"))
	var dm: PFStudioDocumentManager = core.ctx.document_manager
	var ur: PFStudioUndoRedoService = core.ctx.undo_redo

	var wp: String = _tmp_root.path_join("s08_atk.tres")
	ResourceSaver.save(ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true), wp)
	var d1: PFStudioDocument = dm.open_resource_path(wp, "combat")
	var orig_act: float = float(d1.resource.get("active_duration"))
	var c_before: int = ur.get_committed_action_count()
	ur.begin_compound_edit("Compound Drag", d1.resource, func(v: Variant) -> void: d1.resource.set("active_duration", float(v)), orig_act)
	for i in 15:
		ur.preview_compound_edit(orig_act + float(i + 1) * 0.01)
	ur.commit_compound_edit(orig_act + 0.15)
	var comp_1: bool = ur.get_committed_action_count() == c_before + 1 and is_equal_approx(float(d1.resource.get("active_duration")), orig_act + 0.15)
	ur.undo()
	var undo_ok: bool = is_equal_approx(float(d1.resource.get("active_duration")), orig_act)
	ur.redo()
	dm.mark_dirty(d1.document_id, true)
	var guard_unsaved: bool = not bool(dm.close_document(d1.document_id, false).get("closed", true))
	var saved_ok: bool = bool(dm.save_document(d1.document_id).get("ok", false))
	d1.disk_modified_time -= 5
	dm.mark_dirty(d1.document_id, true)
	var conflict_ok: bool = false
	for ev in dm.check_external_changes():
		if String(ev["kind"]) == "conflict_dirty":
			conflict_ok = true
	var reload_ok: bool = bool(dm.reload_document_from_disk(d1.document_id).get("ok", false))
	var uniq_ok: bool = dm.make_unique_copy(d1.document_id).resource != d1.resource
	# Cycle guard
	var sel := PFStudioSelectionService.new()
	var hits := {"n": 0}
	sel.selection_changed.connect(func(s: Dictionary) -> void:
		hits["n"] = int(hits["n"]) + 1
		sel.select(s["primary"], "resource", "loop")
	)
	sel.select(d1.resource, "resource", "test")
	var cyc_ok: bool = int(hits["n"]) == 1 and sel.get_suppressed_cycle_count() >= 1

	PFStudioCore.release(owner)
	_check(
		comp_1 and undo_ok and guard_unsaved and saved_ok and conflict_ok and reload_ok and uniq_ok and cyc_ok,
		"S08 (Resource Editing & Compound Undo): comp_1=%s undo=%s unsaved_guard=%s ext_conflict=%s reload=%s unique=%s cycle_guard=%s" % [
			str(comp_1), str(undo_ok), str(guard_unsaved), str(conflict_ok), str(reload_ok), str(uniq_ok), str(cyc_ok)
		]
	)


# ============================================================================== S09: NATIVE BOTTOM PANEL TIMELINES (§33, §43, §45-47)
func _qa_s09_native_bottom_timelines() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s09_state"))
	var cmb_bot := PFStudioNativeCombatTimelineHost.new()
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	add_child(cmb_bot); add_child(anim_bot)
	cmb_bot.setup(core); anim_bot.setup(core)

	var atk: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true)
	cmb_bot.bind_attack(atk)
	var orig_wc: int = (atk.get("attack_windows") as Array).size()
	cmb_bot._on_add_window()
	var add_ok: bool = (atk.get("attack_windows") as Array).size() == orig_wc + 1
	core.ctx.undo_redo.undo()
	var undo_add_ok: bool = (atk.get("attack_windows") as Array).size() == orig_wc

	var tl: PFStudioTimelineEditor = cmb_bot.get_timeline_editor()
	var win_iid: String = ""
	for it in tl.get_model().items:
		if String(it["item_id"]).begins_with("win:"):
			win_iid = String(it["item_id"]); break
	var w0: Dictionary = tl.get_model().find_item(win_iid)
	tl.set_snap_mode("time_10ms")
	var edit_ok: bool = tl.perform_item_edit(win_iid, float(w0["start_time"]), float(w0["end_time"]) + 0.064, true)
	core.ctx.undo_redo.undo()
	var undo_edit_ok: bool = is_equal_approx(float(tl.get_model().find_item(win_iid)["end_time"]), float(w0["end_time"]))

	var clip: Resource = ResourceLoader.load("res://game/resources/animation/mira_strike_clip.tres").duplicate(true)
	anim_bot.bind_clip(clip)
	var orig_ec: int = (clip.get("events") as Array).size()
	anim_bot._on_add_event_at_playhead()
	var add_ev_ok: bool = (clip.get("events") as Array).size() == orig_ec + 1

	cmb_bot.queue_free(); anim_bot.queue_free()
	PFStudioCore.release(owner)
	_check(add_ok and undo_add_ok and edit_ok and undo_edit_ok and add_ev_ok, "S09 (Native Bottom Timelines): add_win+undo=%s edit+snap+undo=%s add_anim_ev=%s" % [str(add_ok and undo_add_ok), str(edit_ok and undo_edit_ok), str(add_ev_ok)])


# ============================================================================== S10: NATIVE GAMEPLAY EDITOR & WORKFLOW E (§34-39, §77)
func _qa_s10_gameplay_editor_and_workflow_e() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s10_state"))
	var gp_ed: PFStudioGameplayMainEditor = GP_ED_SCENE.instantiate() as PFStudioGameplayMainEditor
	add_child(gp_ed)
	gp_ed.setup(core)

	var ab_p: String = _tmp_root.path_join("wf_e_ab.tres")
	ResourceSaver.save(ResourceLoader.load("res://game/resources/gameplay/mira_resonance_strike_ability.tres").duplicate(true), ab_p)
	var ab: Resource = ResourceLoader.load(ab_p, "", ResourceLoader.CACHE_MODE_IGNORE)
	gp_ed.open_target(ab)
	var proxy: Resource = gp_ed.select_ability_task_step("costs")
	proxy.set("cooldown_sec", 1.75)
	var sim_r: Dictionary = gp_ed.run_isolated_ability_simulation()
	gp_ed._on_save_pressed()

	var fresh: PFGameplayAbility = ResourceLoader.load(ab_p, "", ResourceLoader.CACHE_MODE_IGNORE) as PFGameplayAbility
	var ok: bool = bool(sim_r.get("ok", false)) and float(sim_r.get("cooldown_remaining", 0.0)) >= 1.70 and is_equal_approx(fresh.cooldown_sec, 1.75)
	gp_ed.dispose(); gp_ed.queue_free()
	PFStudioCore.release(owner)
	_check(ok, "S10 (Gameplay Editor & Workflow E): sim_ok=%s stam=%.1f cd=%.2fs saved=%.2fs" % [str(sim_r.get("ok", false)), float(sim_r.get("stamina_after", 0.0)), float(sim_r.get("cooldown_remaining", 0.0)), fresh.cooldown_sec])


# ============================================================================== S11: NATIVE COMBAT EDITOR & WORKFLOW D (§40-44, §76)
func _qa_s11_combat_editor_and_workflow_d() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s11_state"))
	var cmb_ed: PFStudioCombatMainEditor = CMB_ED_SCENE.instantiate() as PFStudioCombatMainEditor
	add_child(cmb_ed)
	cmb_ed.setup(core)
	cmb_ed.set_editor_visible(true)
	await _wait_frames(2)

	var atk: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true)
	cmb_ed.open_target(atk)
	var rig_ok: bool = bool(cmb_ed.get_preview_rig().get_render_diagnostics()["has_skin"])
	var sim_r: Dictionary = cmb_ed.run_isolated_simulation_burst()
	var combo: Resource = ResourceLoader.load("res://game/resources/combat/mira_combo.tres")
	cmb_ed.open_target(combo)
	var graph_ok: bool = cmb_ed.get_combo_graph().get_node_count() >= 9 and cmb_ed.get_combo_graph().get_connection_count() >= 4
	var sel_n: Object = cmb_ed.get_combo_graph().select_node_by_id("light_1")
	var node_sync_ok: bool = sel_n is PFStudioSubElementProxies.ComboNodeProxy and core.ctx.selection_service.get_actual_inspected_object() == sel_n

	cmb_ed.dispose(); cmb_ed.queue_free()
	PFStudioCore.release(owner)
	_check(rig_ok and bool(sim_r.get("ok", false)) and graph_ok and node_sync_ok, "S11 (Combat Editor & Workflow D): artistic_rig=%s sim_steps=%d combo_graph=%s node_inspector_sync=%s" % [str(rig_ok), int(sim_r.get("steps", 0)), str(graph_ok), str(node_sync_ok)])


# ============================================================================== S12: DEBUGGER INTEGRATION & WORKFLOW F (§48-53, §78)
func _qa_s12_debugger_integration_and_workflow_f() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s12_state"))
	var dbg_scr: Script = load("res://addons/pixel_forge_studio/integration/debugger/studio_debugger_plugin.gd") as Script
	var has_cap_src: bool = dbg_scr != null and dbg_scr.source_code.find("func _has_capture") >= 0 and dbg_scr.source_code.find("func _capture") >= 0
	var bus: PFStudioDiagnosticsBus = core.ctx.diagnostics_bus
	var honest_disconn: bool = not bus.is_running_game_connected()
	bus.set_running_game_connected(true, "TestSession#1")
	bus.record_event(PFStudioDiagnosticsBus.SOURCE_RUNNING_GAME, "Combat", "runtime.combat_hit", "Mira", 42, "info", "HIT 22.0")
	var live_evs: Array[Dictionary] = bus.get_events(PFStudioDiagnosticsBus.SOURCE_RUNNING_GAME)
	bus.set_running_game_connected(false, "")
	PFStudioCore.release(owner)
	_check(has_cap_src and honest_disconn and live_evs.size() == 1, "S12 (Debugger Integration & Workflow F): debugger_ipc=%s honest_disconnected=%s captured_live_hit=%d" % [str(has_cap_src), str(honest_disconn), live_evs.size()])


# ============================================================================== S13: VALIDATION & L10N CLEANLINESS (§53, §58)
func _qa_s13_validation_and_l10n_cleanliness() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s13_state"))
	var bad_ab: Resource = ResourceLoader.load("res://game/resources/gameplay/mira_resonance_strike_ability.tres").duplicate(true)
	bad_ab.set("ability_id", "")
	bad_ab.set("cooldown_sec", -1.0)
	bad_ab.set("required_tags", PackedStringArray(["custom.unknown.tag"]))
	var iss: Array[Dictionary] = core.ctx.validation_service.validate_resource(bad_ab)
	var codes: Array[String] = []
	for it in iss: codes.append(String(it["code"]))
	var val_ok: bool = codes.has("ABILITY_MISSING_ID") and codes.has("ABILITY_INVALID_COOLDOWN") and codes.has("UNKNOWN_GAMEPLAY_TAG")

	# Проверяем EN/RU локализацию и отсутствие утечки технических промпт-строк («§51», «0 fake metrics»)
	PFStudioL10n.set_language_override("en")
	var en_s: String = PFStudioL10n.tr_key("tab.combat")
	PFStudioL10n.set_language_override("ru")
	var ru_s: String = PFStudioL10n.tr_key("tab.combat")
	PFStudioL10n.set_language_override("")
	var l10n_ok: bool = en_s == "Combat" and ru_s == "Бой"
	var clean_ui: bool = true
	for fpath in [
		"res://addons/pixel_forge_studio/editors/gameplay/gameplay_main_editor.gd",
		"res://addons/pixel_forge_studio/editors/combat/combat_main_editor.gd",
		"res://addons/pixel_forge_studio/editors/animation/animation_main_editor.gd",
		"res://addons/pixel_forge_studio/integration/debugger/studio_debugger_plugin.gd",
	]:
		var fa := FileAccess.open(fpath, FileAccess.READ)
		if fa != null:
			var t: String = fa.get_as_text()
			fa.close()
			if t.find("(§51)") >= 0 or t.find("0 fake metrics") >= 0:
				clean_ui = false
	PFStudioCore.release(owner)
	_check(val_ok and l10n_ok and clean_ui, "S13 (Validation & L10n Cleanliness): validators=%s en_ru=%s zero_prompt_leakage=%s" % [str(val_ok), str(l10n_ok), str(clean_ui)])


# ============================================================================== S14: OPTIONAL DEPS & PARSE DECOUPLING (§68)
func _qa_s14_optional_deps_and_parse_decoupling() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s14_state"))
	core.ctx.module_bridge.set_simulated_module_disabled("combat_framework", true)
	var disabled_ok: bool = not core.ctx.module_bridge.is_module_available("combat_framework") and core.ctx.module_bridge.is_module_available("gameplay_core")
	core.ctx.module_bridge.clear_simulated_overrides()
	var restored_ok: bool = core.ctx.module_bridge.is_module_available("combat_framework")

	var leaks: Array[String] = []
	for dir_rel in ["core", "editors/animation", "editors/gameplay", "editors/combat"]:
		var d_path: String = "res://addons/pixel_forge_studio/" + dir_rel
		var da := DirAccess.open(d_path)
		if da == null: continue
		da.list_dir_begin()
		var fn: String = da.get_next()
		while fn != "":
			if fn.ends_with(".gd"):
				var fa := FileAccess.open(d_path.path_join(fn), FileAccess.READ)
				if fa != null:
					if fa.get_as_text().find("preload(\"res://addons/pixel_forge/") >= 0:
						leaks.append(dir_rel + "/" + fn)
					fa.close()
			fn = da.get_next()
		da.list_dir_end()
	PFStudioCore.release(owner)
	_check(disabled_ok and restored_ok and leaks.is_empty(), "S14 (Optional Deps & Parse Decoupling): opt_disable=%s core_editors_preload_leaks=%d" % [str(disabled_ok and restored_ok), leaks.size()])


# ============================================================================== S15: PERFORMANCE BENCHMARK 100/1000/5000 (§87)
func _qa_s15_performance_benchmark() -> void:
	var bench: Dictionary = {}
	for n_files in [100, 1000, 5000]:
		var bdir: String = _tmp_root.path_join("bench_%d" % n_files)
		DirAccess.make_dir_recursive_absolute(bdir)
		for i in n_files:
			var fa := FileAccess.open(bdir.path_join("r_%04d.tres" % i), FileAccess.WRITE)
			if fa != null:
				var cls: String = ["PFAttackDefinition", "PFGameplayAbility", "PFPixelPoseClip"][i % 3]
				fa.store_string("[gd_resource type=\"Resource\" script_class=\"%s\" format=3]\n\n[resource]\nresource_name = \"Item_%d\"\n" % [cls, i])
				fa.close()
		var idx := PFStudioResourceIndex.new()
		idx.set_root_directories(PackedStringArray([bdir]))
		var cnt: int = idx.rebuild_index()
		var t_q0: int = Time.get_ticks_usec()
		var hits: Array[Dictionary] = idx.query("Item_42")
		bench[str(n_files)] = {"count": cnt, "scan_ms": snappedf(idx.get_last_scan_ms(), 0.1), "search_ms": snappedf(float(Time.get_ticks_usec() - t_q0) * 0.001, 0.01), "hits": hits.size()}
		_remove_dir_recursive(bdir)
	_metrics["index_benchmark"] = bench
	var ok: bool = int(bench["100"]["count"]) == 100 and int(bench["1000"]["count"]) == 1000 and int(bench["5000"]["count"]) == 5000
	_check(ok, "S15 (Performance Scaling): 100=%.1fms | 1000=%.1fms | 5000=%.1fms (search_5k=%.2fms)" % [
		float(bench["100"]["scan_ms"]), float(bench["1000"]["scan_ms"]), float(bench["5000"]["scan_ms"]), float(bench["5000"]["search_ms"])
	])


# ============================================================================== S16: PLAYBACK STOP/LOOP, OVERLAYS, NO DUP SCRUBBAR & ANIMATION EDITING
func _qa_s16_playback_overlays_and_animation_editing() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s16_state"))
	var anim_ed: PFStudioAnimationMainEditor = ANIM_ED_SCENE.instantiate() as PFStudioAnimationMainEditor
	var cmb_ed: PFStudioCombatMainEditor = CMB_ED_SCENE.instantiate() as PFStudioCombatMainEditor
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	add_child(anim_ed); add_child(cmb_ed); add_child(anim_bot)
	anim_ed.setup(core); cmb_ed.setup(core); anim_bot.setup(core)
	anim_ed.set_editor_visible(true)
	cmb_ed.set_editor_visible(true)
	await _wait_frames(2)

	# 1. Duplicate ScrubBar removed in both Animation and Combat editors
	var anim_scrub: Control = anim_ed.get_preview_sandbox().get_node_or_null("ScrubBar") as Control
	var cmb_scrub: Control = cmb_ed.get_preview_sandbox().get_node_or_null("ScrubBar") as Control
	var no_dup_scrub: bool = (anim_scrub != null and not anim_scrub.visible) and (cmb_scrub != null and not cmb_scrub.visible)

	# 2. Rig controller runs strictly in manual_step_mode (no background _process runaway!)
	var run_clip: Resource = ResourceLoader.load("res://game/resources/animation/mira_run_clip.tres").duplicate(true)
	anim_ed.open_target(run_clip)
	anim_bot.bind_clip(run_clip)
	await _wait_frames(2)
	var rig: PFStudioActorPreviewRig = anim_ed.get_preview_rig()
	var manual_ok: bool = rig.controller != null and bool(rig.controller.get("manual_step_mode"))

	# 3. Play looping run -> joints follow playback -> Stop freezes at t=0 and STAYS frozen across frames!
	var sb: PFStudioPreviewSandbox = anim_ed.get_preview_sandbox()
	var ankle_t0: Vector2 = rig.skeleton.call("get_joint_world", "ankle_n") as Vector2
	sb.play()
	await _wait_frames(8)
	var played_t: float = sb.preview_time
	var ankle_mid: Vector2 = rig.skeleton.call("get_joint_world", "ankle_n") as Vector2
	var moved_during_play: bool = played_t > 0.02 and ankle_mid.distance_to(ankle_t0) > 0.25

	sb.stop_and_reset()
	await _wait_frames(1)
	var ankle_after_stop: Vector2 = rig.skeleton.call("get_joint_world", "ankle_n") as Vector2
	await _wait_frames(8)
	var ankle_later: Vector2 = rig.skeleton.call("get_joint_world", "ankle_n") as Vector2
	var stop_stayed_stopped: bool = (not sb.is_playing) and is_zero_approx(sb.preview_time) and ankle_later.distance_to(ankle_after_stop) < 0.01

	# 4. Live Animation Editing: + Key Pose + PoseKeyframeProxy live sync + Undo/Redo + Contact + Delete + Pose Edit toggle
	var orig_k_cnt: int = (run_clip.get("keyframes") as Array).size()
	anim_bot.get_timeline_editor().set_playhead(0.25, true)
	var new_k_idx: int = anim_bot.add_keyframe_at_playhead()
	var add_key_ok: bool = new_k_idx >= 0 and (run_clip.get("keyframes") as Array).size() == orig_k_cnt + 1
	core.ctx.undo_redo.undo()
	var undo_key_ok: bool = (run_clip.get("keyframes") as Array).size() == orig_k_cnt

	# Select key:0 -> PoseKeyframeProxy -> edit lean_deg -> live skeleton updates immediately!
	anim_ed.set_display_mode(1) # Hybrid Parts so pose deformation is rendered live
	anim_bot.get_timeline_editor().set_playhead(0.0, true)
	var kproxy_v: Variant = anim_bot.get_timeline_editor().select_item_by_id("key:0", true)
	var proxy_ok: bool = kproxy_v is PFStudioPoseKeyframeProxy and core.ctx.selection_service.get_actual_inspected_object() == kproxy_v
	var old_lean: float = float((kproxy_v as Resource).get("lean_deg"))
	var target_lean: float = 28.0 if absf(old_lean - 28.0) > 5.0 else -20.0
	(kproxy_v as Resource).set("lean_deg", target_lean)
	await _wait_frames(1)
	var live_pose: Resource = rig.skeleton.get("current_pose") as Resource
	var live_sync_ok: bool = live_pose != null and absf(float(live_pose.get("lean_deg")) - target_lean) < 1.5
	core.ctx.undo_redo.undo()
	var undo_pose_ok: bool = absf(float((((run_clip.get("keyframes") as Array)[0] as Dictionary)["pose"] as Resource).get("lean_deg")) - old_lean) < 0.2

	# + Contact & Delete with Undo/Redo
	var orig_c_cnt: int = (run_clip.get("contact_windows_near") as Array).size()
	anim_bot.add_contact_at_playhead(false)
	var add_c_ok: bool = (run_clip.get("contact_windows_near") as Array).size() == orig_c_cnt + 1
	var del_c_ok: bool = anim_bot.delete_selected_item() and (run_clip.get("contact_windows_near") as Array).size() == orig_c_cnt

	# Pose Edit mode switches away from Full Sprite so drags deform Mira live
	anim_ed.set_display_mode(0)
	anim_ed.set_pose_edit_enabled(true)
	var pose_mode_ok: bool = anim_ed.is_pose_edit_enabled() and rig.current_display_mode != 0 and not sb.is_playing
	anim_ed.set_pose_edit_enabled(false)

	anim_ed.dispose(); cmb_ed.dispose()
	anim_ed.queue_free(); cmb_ed.queue_free(); anim_bot.queue_free()
	PFStudioCore.release(owner)
	await _wait_frames(1)

	var all_ok: bool = no_dup_scrub and manual_ok and moved_during_play and stop_stayed_stopped and add_key_ok and undo_key_ok and proxy_ok and live_sync_ok and undo_pose_ok and add_c_ok and del_c_ok and pose_mode_ok
	_check(
		all_ok,
		"S16 (Playback/Overlays/NoDupScrub/AnimEditing): no_scrub=%s manual=%s play_follow=%s stop_frozen=%s key_add+undo=%s proxy+live_sync+undo=%s contact+del=%s pose_edit=%s" % [
			str(no_dup_scrub), str(manual_ok), str(moved_during_play), str(stop_stayed_stopped),
			str(add_key_ok and undo_key_ok), str(proxy_ok and live_sync_ok and undo_pose_ok),
			str(add_c_ok and del_c_ok), str(pose_mode_ok)
		]
	)


# ============================================================================== S17: COMBAT LOOP/TIMELINE SYNC & STUDIO UNDO/REDO INTEGRITY
func _qa_s17_combat_loop_sync_and_undo_integrity() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s17_state"))
	var ur: PFStudioUndoRedoService = core.ctx.undo_redo
	var cmb_ed: PFStudioCombatMainEditor = CMB_ED_SCENE.instantiate() as PFStudioCombatMainEditor
	var cmb_bot := PFStudioNativeCombatTimelineHost.new()
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	add_child(cmb_ed); add_child(cmb_bot); add_child(anim_bot)
	cmb_ed.setup(core); cmb_bot.setup(core); anim_bot.setup(core)
	cmb_ed.set_editor_visible(true)
	await _wait_frames(2)

	# 1. Combat attack defaults Loop=OFF; Isolated Sim respects Loop=OFF (stops BOTH attack & timeline!) and Loop=ON (restarts attack cleanly!)
	var atk: Resource = ResourceLoader.load("res://game/resources/combat/mira_light_1.tres").duplicate(true)
	cmb_ed.open_target(atk)
	cmb_bot.bind_attack(atk)
	if not cmb_ed.playhead_changed.is_connected(cmb_bot._on_editor_playhead_changed):
		cmb_ed.playhead_changed.connect(cmb_bot._on_editor_playhead_changed)
	var csb: PFStudioPreviewSandbox = cmb_ed.get_preview_sandbox()
	var ctl: PFStudioTimelineEditor = cmb_bot.get_timeline_editor()
	var def_no_loop: bool = not csb.is_loop_enabled()

	csb.set_preview_mode(PFStudioPreviewSandbox.PreviewMode.ISOLATED_SIMULATION)
	csb.set_loop_enabled(false)
	csb.stop_and_reset()
	var reset_cnt := {"n": 0}
	csb.simulation_reset_requested.connect(func() -> void: reset_cnt["n"] = int(reset_cnt["n"]) + 1)
	csb.play()
	for _i in 45:
		csb._process(1.0 / 60.0)
	var stop_sync_ok: bool = (not csb.is_playing) and absf(csb.preview_time - csb.duration_sec) < 0.01 and absf(ctl.playhead_time - csb.duration_sec) < 0.01

	# Loop=ON must wrap AND fire simulation_reset_requested so attack actually replays!
	csb.set_loop_enabled(true)
	csb.play()
	var resets_before: int = int(reset_cnt["n"])
	for _i in 35:
		csb._process(1.0 / 60.0)
	var loop_restarted_ok: bool = int(reset_cnt["n"]) > resets_before and csb.simulation_time <= csb.duration_sec + 0.01
	csb.stop_and_reset()

	# 2. Typed Array preservation on Combat +Window Undo/Redo (exact PFAttackWindow reference preserved!)
	var w0_ref: Resource = (atk.get("attack_windows") as Array)[0] as Resource
	var orig_wc: int = (atk.get("attack_windows") as Array).size()
	cmb_bot._on_add_window()
	ur.undo()
	var win_ref_ok: bool = (atk.get("attack_windows") as Array).size() == orig_wc and (atk.get("attack_windows") as Array)[0] == w0_ref

	# 3. Combo Graph node move Undo/Redo + ComboNodeProxy Undo/Redo
	var combo: Resource = ResourceLoader.load("res://game/resources/combat/mira_combo.tres").duplicate(true)
	cmb_ed.open_target(combo)
	var cg: PFStudioGraphEditor = cmb_ed.get_combo_graph()
	var gn: GraphNode = cg._nodes_by_id.get("light_1", null) as GraphNode
	var orig_p: Vector2 = gn.position_offset
	cg._on_begin_node_move()
	gn.position_offset = orig_p + Vector2(60.0, 30.0)
	cg._on_end_node_move()
	ur.undo()
	var graph_move_undo_ok: bool = gn.position_offset.is_equal_approx(orig_p)

	# 4. Animation Timeline drag keyframe past neighbor + Undo restores exact original timestamps!
	var clip: Resource = ResourceLoader.load("res://game/resources/animation/mira_strike_clip.tres").duplicate(true)
	anim_bot.bind_clip(clip)
	var atl: PFStudioTimelineEditor = anim_bot.get_timeline_editor()
	var orig_k0_u: float = float(((clip.get("keyframes") as Array)[0] as Dictionary)["time"])
	var orig_k1_u: float = float(((clip.get("keyframes") as Array)[1] as Dictionary)["time"])
	atl._begin_drag("key:0", "move", 0.0, orig_k0_u * float(clip.get("duration")), -1.0)
	atl._update_drag(120.0)
	atl._update_drag(260.0)
	atl._commit_drag()
	ur.undo()
	var kf_drag_undo_ok: bool = is_equal_approx(float(((clip.get("keyframes") as Array)[0] as Dictionary)["time"]), orig_k0_u) and is_equal_approx(float(((clip.get("keyframes") as Array)[1] as Dictionary)["time"]), orig_k1_u)

	# 5. Proxy retention + nested is_committing_action guard present in PFStudioUndoRedoService
	var ur_src: String = (load("res://addons/pixel_forge_studio/core/undo_redo_service.gd") as Script).source_code
	var guard_ok: bool = ur_src.find("is_committing_action()") >= 0

	cmb_ed.dispose(); cmb_ed.queue_free(); cmb_bot.queue_free(); anim_bot.queue_free()
	PFStudioCore.release(owner)
	await _wait_frames(1)

	var all_ok: bool = def_no_loop and stop_sync_ok and loop_restarted_ok and win_ref_ok and graph_move_undo_ok and kf_drag_undo_ok and guard_ok
	_check(
		all_ok,
		"S17 (Combat Loop Sync & Undo Integrity): def_no_loop=%s sim_stop_sync=%s sim_loop_restart=%s win_refs=%s graph_move_undo=%s kf_drag_undo=%s nested_ur_guard=%s" % [
			str(def_no_loop), str(stop_sync_ok), str(loop_restarted_ok), str(win_ref_ok),
			str(graph_move_undo_ok), str(kf_drag_undo_ok), str(guard_ok)
		]
	)


# ============================================================================== S18: ZERO SHOWCASE LEAKS & OPTIONAL PREVIEW PROVIDER (v1.0.2 §§5-8)
func _qa_s18_zero_showcase_leaks_and_preview_provider() -> void:
	var forbidden := ["res://game/", "hybrid_rig_assets", "MIRA_DEFAULT_", "WATCHMAN_DEFAULT_", "\"Mira (Project", "\"Watchman (Project"]
	var leaks: Array[String] = []
	for addon_dir in ["addons/pixel_forge_studio", "addons/pixel_forge_animation", "addons/pixel_forge_gameplay", "addons/pixel_forge_combat"]:
		_scan_for_forbidden_strings("res://" + addon_dir, forbidden, leaks)

	# Проверяем работу PFStudioCore и PFStudioActorPreviewRig при 0 зарегистрированных провайдеров (симуляция чистого проекта!)
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s18_state"), true)
	for prov in core.get_preview_providers():
		core.unregister_preview_provider(prov.get_provider_id())
	var zero_presets: bool = core.get_all_preview_presets().is_empty()
	var sb_sc: PackedScene = load("res://addons/pixel_forge_studio/components/preview/preview_sandbox.tscn") as PackedScene
	var sb: PFStudioPreviewSandbox = sb_sc.instantiate() as PFStudioPreviewSandbox
	add_child(sb)
	var rig := PFStudioActorPreviewRig.new()
	var empty_built: bool = rig.build_in_sandbox(sb, core.ctx.module_bridge, {}, "mira", core)
	var clean_empty_state: bool = (not empty_built) and rig.rig_root == null and rig.preview_tier == "empty"
	rig.dispose(); sb.queue_free()
	PFStudioCore.release(owner, true)
	await _wait_frames(1)

	_check(
		leaks.is_empty() and zero_presets and clean_empty_state,
		"S18 (Zero Showcase Leaks & Clean Provider Decoupling): leaks=%d zero_presets=%s clean_empty_no_fallback=%s" % [
			leaks.size(), str(zero_presets), str(clean_empty_state)
		]
	)


static func _scan_for_forbidden_strings(dir_path: String, forbidden: Array, out_leaks: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fn: String = da.get_next()
	while fn != "":
		if not fn.begins_with("."):
			var fp: String = dir_path.path_join(fn)
			if da.current_is_dir():
				if fn != "tests":
					_scan_for_forbidden_strings(fp, forbidden, out_leaks)
			elif fn.ends_with(".gd") or fn.ends_with(".tscn"):
				var fa := FileAccess.open(fp, FileAccess.READ)
				if fa != null:
					var ln_no: int = 0
					while not fa.eof_reached():
						ln_no += 1
						var line: String = fa.get_line()
						var stripped: String = line.strip_edges()
						if stripped.begins_with("#"):
							continue
						for tok in forbidden:
							if line.find(String(tok)) >= 0:
								out_leaks.append("%s:%d:%s" % [fp, ln_no, String(tok)])
					fa.close()
		fn = da.get_next()
	da.list_dir_end()


# ============================================================================== S19: UNIVERSAL ACTOR CONTEXT (NESTED / MULTI-ACTOR / PIN / SCENE INVALIDATION, §§9-11)
func _qa_s19_universal_actor_context_and_pin_lifecycle() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s19_state"), true)

	# 1. Глубоко вложенный независимый персонаж LanternAcolyte (без Mira/Watchman!)
	var arena := Node2D.new(); arena.name = "ArenaRoot"; add_child(arena)
	var acolyte := Node2D.new(); acolyte.name = "LanternAcolyte"; arena.add_child(acolyte)
	var visuals := Node2D.new(); visuals.name = "Visuals"; acolyte.add_child(visuals)
	var sk := PFPixelSkeleton2D.new(); sk.name = "Skel"; visuals.add_child(sk)
	var anim := PFLayeredAnimator2D.new(); anim.name = "Anim"; visuals.add_child(anim)
	var ctrl := PFAnimationController2D.new(); ctrl.name = "Ctrl"
	ctrl.skeleton_path = NodePath("../Skel"); ctrl.animator_path = NodePath("../Anim")
	visuals.add_child(ctrl)
	var gp_box := Node.new(); gp_box.name = "Gameplay"; acolyte.add_child(gp_box)
	var asc := PFAbilitySystemComponent.new(); asc.name = "ASC"; gp_box.add_child(asc)
	var cmb := PFCombatComponent.new(); cmb.name = "Combat"
	cmb.ability_system_path = NodePath("../ASC"); gp_box.add_child(cmb)
	var custom_clip := PFPixelPoseClip.new(); custom_clip.clip_name = "lantern_sway"; custom_clip.duration = 0.7
	anim.pose_clips.append(custom_clip)

	# 2. Вложенный независимый актор Boss -> Turret (НЕ должны сливаться!)
	var boss := CharacterBody2D.new(); boss.name = "ClockworkBoss"; arena.add_child(boss)
	var boss_cmb := PFCombatComponent.new(); boss_cmb.name = "BossCombat"; boss.add_child(boss_cmb)
	var turret := Node2D.new(); turret.name = "ShoulderTurret"; boss.add_child(turret)
	var turret_cmb := PFCombatComponent.new(); turret_cmb.name = "TurretCombat"; turret.add_child(turret_cmb)

	await _wait_frames(1)
	var r_sk: Dictionary = PFStudioActorContextResolver.resolve_from_node(sk)
	var r_cmb: Dictionary = PFStudioActorContextResolver.resolve_from_node(cmb)
	var r_arena: Dictionary = PFStudioActorContextResolver.resolve_from_node(arena)
	var r_boss: Dictionary = PFStudioActorContextResolver.resolve_from_node(boss)
	var r_turret: Dictionary = PFStudioActorContextResolver.resolve_from_node(turret_cmb)
	var all_actors: Array[Dictionary] = PFStudioActorContextResolver.find_actors_in_scene(arena)

	var nested_ok: bool = (
		bool(r_sk["valid"]) and r_sk["actor_node"] == acolyte
		and r_sk["skeleton"] == sk and r_sk["combat_component"] == cmb and r_sk["ability_system"] == asc
		and r_cmb["actor_node"] == acolyte
	)
	var multi_sep_ok: bool = (
		not bool(r_arena["valid"])
		and r_boss["actor_node"] == boss and r_boss["combat_component"] == boss_cmb
		and r_turret["actor_node"] == turret and r_turret["combat_component"] == turret_cmb
		and all_actors.size() == 3
	)

	# Ownership separation: custom_clip помечен "actor", остальные из индекса — "project"
	var a_clips: Array[Dictionary] = PFStudioActorContextResolver.get_actor_clips(r_sk, core.ctx.resource_index, true, arena)
	var has_actor_own: bool = false
	var no_false_actor: bool = true
	for cd in a_clips:
		if cd.get("resource") == custom_clip and String(cd.get("ownership")) == "actor":
			has_actor_own = true
		elif cd.get("resource") != custom_clip and String(cd.get("ownership")) == "actor" and String(cd.get("source")) == "project":
			no_false_actor = false

	# Pin & Scene change invalidation
	core.update_active_actor_from_node(acolyte)
	core.pin_active_actor(true)
	core.set_selected_actor_from_nodes([boss])
	var pin_kept: bool = core.is_actor_pinned() and core.get_active_actor_context().get("actor_node") == acolyte and core.get_selected_actor_context().get("actor_node") == boss
	var empty_scene := Node2D.new(); empty_scene.name = "PlainScene"; add_child(empty_scene)
	core.on_scene_changed(empty_scene)
	var scene_cleared: bool = (not core.is_actor_pinned()) and (not bool(core.get_active_actor_context().get("valid", false)))

	arena.queue_free(); empty_scene.queue_free()
	PFStudioCore.release(owner, true)
	await _wait_frames(1)

	_check(
		nested_ok and multi_sep_ok and has_actor_own and no_false_actor and pin_kept and scene_cleared,
		"S19 (Universal Actor Context & Pin Lifecycle): nested=%s multi_actor_sep=%s ownership=%s pin=%s scene_invalidate=%s" % [
			str(nested_ok), str(multi_sep_ok), str(has_actor_own and no_false_actor), str(pin_kept), str(scene_cleared)
		]
	)


# ============================================================================== S20: INCOMPLETE PREVIEW CONFIGS & EMPTY RESOURCES (§14, §20)
func _qa_s20_incomplete_preview_and_empty_resources() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s20_state"), true)
	for prov in core.get_preview_providers():
		core.unregister_preview_provider(prov.get_provider_id())

	var sb_sc: PackedScene = load("res://addons/pixel_forge_studio/components/preview/preview_sandbox.tscn") as PackedScene
	var sb: PFStudioPreviewSandbox = sb_sc.instantiate() as PFStudioPreviewSandbox
	add_child(sb)

	# 1. Skeleton-Only actor (Rig + Animator WITHOUT PFPixelSkin2D)
	var sk_actor := Node2D.new(); sk_actor.name = "SkeletonOnlyActor"; add_child(sk_actor)
	var sk := PFPixelSkeleton2D.new(); sk.profile = PFRigProfile.new(); sk_actor.add_child(sk)
	var anim := PFLayeredAnimator2D.new(); sk_actor.add_child(anim)
	var rig := PFStudioActorPreviewRig.new()
	var sk_built: bool = rig.build_in_sandbox(sb, core.ctx.module_bridge, PFStudioActorContextResolver.resolve_from_node(sk_actor), "", core)
	var avail_sk: Dictionary = rig.get_mode_availability()
	var sk_only_ok: bool = (
		sk_built and rig.skin == null and rig.preview_tier == "skeleton_only"
		and not bool(avail_sk["full_sprite"]["available"])
		and not bool(avail_sk["hybrid_parts"]["available"])
		and bool(avail_sk["skeleton_only"]["available"])
	)

	# 2. Rig-Only actor (ONLY PFPixelSkeleton2D, 0 clips)
	var rig_actor := Node2D.new(); rig_actor.name = "RigOnlyActor"; add_child(rig_actor)
	var sk2 := PFPixelSkeleton2D.new(); sk2.profile = PFRigProfile.new(); rig_actor.add_child(sk2)
	var rig_built: bool = rig.build_in_sandbox(sb, core.ctx.module_bridge, PFStudioActorContextResolver.resolve_from_node(rig_actor), "", core)
	var rig_only_ok: bool = rig_built and rig.preview_tier == "rig_only" and rig.get_active_clip_resource() == null

	# 3. Plain non-Pixel-Forge Node2D -> honest empty state!
	var plain := Sprite2D.new(); plain.name = "PlainSprite"; add_child(plain)
	var plain_built: bool = rig.build_in_sandbox(sb, core.ctx.module_bridge, PFStudioActorContextResolver.resolve_from_node(plain), "", core)
	var plain_empty_ok: bool = (not plain_built) and rig.rig_root == null and rig.preview_tier == "empty"

	# 4. Empty valid resources produce 0 validation errors!
	var e_clip := PFPixelPoseClip.new(); e_clip.clip_name = "empty_clip"; e_clip.duration = 0.5
	var e_ab := PFGameplayAbility.new(); e_ab.ability_id = "empty_ab"
	var e_eff := PFGameplayEffect.new(); e_eff.effect_id = "empty_eff"
	var e_atk := PFAttackDefinition.new(); e_atk.attack_id = "empty_atk"
	var e_cmb := PFComboDefinition.new(); e_cmb.combo_id = "empty_cmb"
	var empty_err_total: int = 0
	for er in [e_clip, e_ab, e_eff, e_atk, e_cmb]:
		var cnts: Dictionary = PFStudioValidationService.count_by_severity(core.ctx.validation_service.validate_resource(er))
		empty_err_total += int(cnts["errors"])

	rig.dispose(); sb.queue_free(); sk_actor.queue_free(); rig_actor.queue_free(); plain.queue_free()
	PFStudioCore.release(owner, true)
	await _wait_frames(1)

	_check(
		sk_only_ok and rig_only_ok and plain_empty_ok and empty_err_total == 0,
		"S20 (Incomplete Preview & Empty Resources): skeleton_only=%s rig_only=%s plain_empty=%s empty_res_errors=%d" % [
			str(sk_only_ok), str(rig_only_ok), str(plain_empty_ok), empty_err_total
		]
	)


# ============================================================================== S21: EMPTY CLIP POSE DRAG CANCEL & DELETE LAST KEYFRAME (§19, §20)
func _qa_s21_empty_clip_drag_cancel_and_delete_last_key() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s21_state"), true)
	var anim_ed: PFStudioAnimationMainEditor = ANIM_ED_SCENE.instantiate() as PFStudioAnimationMainEditor
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	var actor := Node2D.new(); actor.name = "GenericAcolyte"
	var sk := PFPixelSkeleton2D.new(); sk.profile = PFRigProfile.new(); actor.add_child(sk)
	var anim := PFLayeredAnimator2D.new(); actor.add_child(anim)
	add_child(actor); add_child(anim_ed); add_child(anim_bot)
	anim_ed.setup(core); anim_bot.setup(core)
	anim_ed.open_target(actor)
	anim_ed.set_editor_visible(true)
	await _wait_frames(2)

	# 1. Создаём пустой клип (0 ключей) -> начинаем drag (автосоздаётся 1-й ключ) -> Esc (_cancel_pose_drag) -> 0 ключей!
	var clip: Resource = anim_ed.create_new_clip("scratch_empty")
	var start_empty: bool = clip != null and (clip.get("keyframes") as Array).is_empty()
	anim_ed.set_pose_edit_enabled(true)
	anim_ed._begin_pose_drag("hand_n")
	var auto_created: bool = (clip.get("keyframes") as Array).size() == 1
	anim_ed._apply_pose_drag_world(Vector2(14.0, -24.0))
	anim_ed._cancel_pose_drag()
	var cancel_restored_empty: bool = (clip.get("keyframes") as Array).is_empty()

	# 2. Добавляем 1 ключ в Timeline -> удаляем ПОСЛЕДНИЙ ключ -> 0 ключей -> Undo -> снова 1 ключ!
	anim_bot.bind_clip(clip)
	var idx_added: int = anim_bot.add_keyframe_at_playhead()
	var has_one: bool = idx_added == 0 and (clip.get("keyframes") as Array).size() == 1
	anim_bot.get_timeline_editor().select_item_by_id("key:0", false)
	var del_last_ok: bool = anim_bot.delete_selected_item() and (clip.get("keyframes") as Array).is_empty()
	anim_ed.get_preview_rig().sample_at(0.2) # 0-keyframe preview sampling must not crash
	core.ctx.undo_redo.undo()
	var undo_last_ok: bool = (clip.get("keyframes") as Array).size() == 1

	anim_ed.dispose(); anim_ed.queue_free(); anim_bot.queue_free(); actor.queue_free()
	PFStudioCore.release(owner, true)
	await _wait_frames(1)

	_check(
		start_empty and auto_created and cancel_restored_empty and has_one and del_last_ok and undo_last_ok,
		"S21 (Empty Clip Drag Cancel & Delete Last Keyframe): start_0=%s auto_1=%s esc_back_0=%s del_last_0=%s undo_1=%s" % [
			str(start_empty), str(auto_created), str(cancel_restored_empty), str(del_last_ok), str(undo_last_ok)
		]
	)


# ============================================================================== S22: PROXY LIFETIME (>100) & STABLE SUB-ELEMENT IDENTITY (§24, §25)
func _qa_s22_proxy_lifetime_100plus_and_stable_identity() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s22_state"), true)
	var ur: PFStudioUndoRedoService = core.ctx.undo_redo

	# 1. >100 выборов прокси НЕ вытесняют прокси #1 из памяти и Undo/Redo работает!
	var clip := PFPixelPoseClip.new(); clip.clip_name = "proxy_test"; clip.duration = 0.6
	var p0 := PFPixelPose.new(); p0.lean_deg = 5.0
	var p1 := PFPixelPose.new(); p1.lean_deg = 15.0
	clip.add_keyframe(0.0, p0)
	clip.add_keyframe(0.5, p1)

	var first_proxy := PFStudioPoseKeyframeProxy.new()
	first_proxy.bind(clip, 1, ur)
	first_proxy.lean_deg = 33.0
	for i in 110:
		var ep := PFStudioPoseKeyframeProxy.new()
		ep.bind(clip, 0, ur)
	var retained_ok: bool = ur.get_retained_proxy_count() >= 111 and is_instance_valid(first_proxy)
	ur.undo()
	var undo_after_110_ok: bool = is_equal_approx(float((clip.keyframes[1]["pose"] as PFPixelPose).lean_deg), 15.0)
	ur.redo()
	var redo_after_110_ok: bool = is_equal_approx(float((clip.keyframes[1]["pose"] as PFPixelPose).lean_deg), 33.0)

	# 2. Стабильная идентификация при вставке элемента ПЕРЕД связанным ключом (индекс сдвинулся 1 -> 2!)
	var p_ins := PFPixelPose.new(); p_ins.lean_deg = -10.0
	clip.add_keyframe(0.2, p_ins) # Теперь [0.0 (p0), 0.2 (p_ins), 0.5 (first_proxy's pose)]!
	first_proxy.lean_deg = 41.0
	var shifted_target_ok: bool = (
		is_equal_approx(float((clip.keyframes[1]["pose"] as PFPixelPose).lean_deg), -10.0)
		and is_equal_approx(float((clip.keyframes[2]["pose"] as PFPixelPose).lean_deg), 41.0)
	)

	# 3. Инвалидация при удалении связанного элемента (устаревший прокси НЕ портит соседа!)
	var rem_kfs: Array[Dictionary] = clip.keyframes.duplicate()
	rem_kfs.remove_at(2)
	clip.keyframes = rem_kfs
	var stale_detected: bool = first_proxy.is_proxy_stale()
	first_proxy.lean_deg = -44.0 # MUST be ignored!
	var stale_safe: bool = is_equal_approx(float((clip.keyframes[0]["pose"] as PFPixelPose).lean_deg), 5.0) and is_equal_approx(float((clip.keyframes[1]["pose"] as PFPixelPose).lean_deg), -10.0)

	# 4. То же для AnimEventProxy + ComboNodeProxy + ComboTransitionProxy
	clip.add_event(0.2, "ev_a", "gameplay")
	clip.add_event(0.6, "ev_b", "audio")
	var ev_proxy := PFStudioAnimEventProxy.new()
	ev_proxy.bind(clip, 1, ur)
	clip.events.remove_at(1)
	var ev_stale_ok: bool = ev_proxy.is_proxy_stale()
	ev_proxy.event_name = "CORRUPT"
	var ev_safe: bool = String(clip.events[0]["name"]) == "ev_a"

	var combo := PFComboDefinition.new(); combo.combo_id = "test_combo"
	combo.entry_nodes = [{"node_id": "n1", "attack_id": "a1", "action_id": "light", "priority": 10}, {"node_id": "n2", "attack_id": "a2", "action_id": "heavy", "priority": 5}]
	combo.transitions = [{"from_node_id": "n1", "to_node_id": "n2", "to_attack_id": "a2", "action_id": "light", "priority": 15, "require_combo_window": true}]
	var cn_proxy := PFStudioComboNodeProxy.new(); cn_proxy.bind_entry(combo, 1, ur)
	combo.entry_nodes.remove_at(0) # n2 сдвинулся с индекса 1 на 0!
	cn_proxy.priority = 99
	var cn_shift_ok: bool = int(combo.entry_nodes[0]["priority"]) == 99 and String(combo.entry_nodes[0]["node_id"]) == "n2"
	var ct_proxy := PFStudioComboTransitionProxy.new(); ct_proxy.bind(combo, 0, ur)
	combo.transitions.clear()
	var ct_stale_ok: bool = ct_proxy.is_proxy_stale()

	var retained_cnt: int = ur.get_retained_proxy_count()
	PFStudioCore.release(owner, true)
	_check(
		retained_ok and undo_after_110_ok and redo_after_110_ok and shifted_target_ok and stale_detected and stale_safe and ev_stale_ok and ev_safe and cn_shift_ok and ct_stale_ok,
		"S22 (Proxy Lifetime >100 & Stable Identity): retained=%d undo_110=%s shift_kf=%s stale_kf=%s stale_ev=%s shift_combo=%s stale_tr=%s" % [
			retained_cnt, str(undo_after_110_ok and redo_after_110_ok), str(shifted_target_ok),
			str(stale_detected and stale_safe), str(ev_stale_ok and ev_safe), str(cn_shift_ok), str(ct_stale_ok)
		]
	)


# ============================================================================== S23: MULTI-ACTOR DEBUGGER (20x SAME NAME) & HONEST ACTIVATION TESTER (§§35-45)
func _qa_s23_multi_actor_debugger_and_honest_gameplay_tester() -> void:
	var owner := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(owner, _tmp_root.path_join("s23_state"), true)
	var dbg_model := PFStudioDebuggerSessionModel.new(-1)

	var arena := Node2D.new(); arena.name = "SwarmArena"; add_child(arena)
	var drones: Array[Node2D] = []
	var zero_extra_ik_ok: bool = true
	var payload_rich_ok: bool = true

	var ab_ok := PFGameplayAbility.new()
	ab_ok.ability_id = "drone_pulse"; ab_ok.duration_sec = 1.0; ab_ok.cooldown_sec = 2.0
	var ab_fail := PFGameplayAbility.new()
	ab_fail.ability_id = "drone_overload"; ab_fail.required_tags = PackedStringArray(["state.charged"])
	var eff_buff := PFGameplayEffect.new()
	eff_buff.effect_id = "drone_shield"; eff_buff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION; eff_buff.duration_sec = 4.0
	eff_buff.granted_tags = PackedStringArray(["status.shielded"])

	for i in 20:
		var holder := Node2D.new(); holder.name = "Slot_%d" % i; arena.add_child(holder)
		var drone := Node2D.new(); drone.name = "Drone"; holder.add_child(drone) # ВСЕ 20 называются одинаково "Drone"!
		var asc := PFAbilitySystemComponent.new(); asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
		drone.add_child(asc)
		asc.attributes.register_definition(PFAttributeDefinition.make("health", 100.0, 0.0, 100.0, true, "", true))
		asc.attributes.register_definition(PFAttributeDefinition.make("stamina", 50.0, 0.0, 50.0, true, "", true))
		asc.add_tag_owned("team.enemy", "spawner")
		asc.apply_effect_to_self(eff_buff)
		asc.grant_ability(ab_ok)
		asc.grant_ability(ab_fail)
		asc.try_activate_ability("drone_pulse")
		asc.try_activate_ability("drone_overload") # намеренный отказ REQUIRED_TAG_MISSING
		asc.step_gameplay_tick(0.05)

		var sk := PFPixelSkeleton2D.new(); sk.manual_pipeline_mode = true; sk.profile = PFRigProfile.new(); drone.add_child(sk)
		var an := PFLayeredAnimator2D.new(); an.manual_pipeline_mode = true; drone.add_child(an)
		var ctrl := PFAnimationController2D.new(); ctrl.manual_step_mode = true; ctrl.auto_load_standard_library = false
		drone.add_child(ctrl)
		ctrl.rebind_components(an, sk, null)
		ctrl.setup_standard_library("default")
		ctrl.step_pipeline(0.016)

		var gp_payload: Dictionary = PFStudioRuntimeDebuggerBridge.build_gameplay_payload("Drone", asc)
		var solves_before: int = sk.diag_solve_count
		var an_payload: Dictionary = PFStudioRuntimeDebuggerBridge.build_animation_payload("Drone", ctrl)
		if sk.diag_solve_count != solves_before:
			zero_extra_ik_ok = false
		if i == 0:
			var attrs_d: Dictionary = gp_payload.get("attributes", {}) as Dictionary
			var has_base_cur: bool = attrs_d.has("health") and (attrs_d["health"] as Dictionary).has("base") and (attrs_d["health"] as Dictionary).has("current")
			var has_tag_srcs: bool = not (gp_payload.get("tag_sources", []) as Array).is_empty()
			var has_act_ab: bool = not (gp_payload.get("active_abilities", []) as Array).is_empty()
			var has_act_eff: bool = not (gp_payload.get("active_effects", []) as Array).is_empty()
			var has_cds: bool = not (gp_payload.get("cooldowns", []) as Array).is_empty()
			var has_fail: bool = not (gp_payload.get("last_activation_failure", {}) as Dictionary).is_empty()
			var has_an_layers: bool = not (an_payload.get("layers", []) as Array).is_empty()
			var has_log_socks: bool = not (an_payload.get("logical_sockets", {}) as Dictionary).is_empty()
			payload_rich_ok = has_base_cur and has_tag_srcs and has_act_ab and has_act_eff and has_cds and has_fail and has_an_layers and has_log_socks
		dbg_model.ingest_gameplay(gp_payload)
		dbg_model.ingest_animation(an_payload)
		drones.append(drone)

	var tracked_gp_20: bool = dbg_model.gp_actors.size() == 20
	var tracked_an_20: bool = dbg_model.anim_actors.size() == 20
	dbg_model.reset_session()
	var stop_cleared: bool = dbg_model.gp_actors.is_empty() and dbg_model.anim_actors.is_empty()

	# Честный Activation Tester в Gameplay Editor (показывает реальный код отказа и limitations_note!)
	var gp_ed: PFStudioGameplayMainEditor = GP_ED_SCENE.instantiate() as PFStudioGameplayMainEditor
	add_child(gp_ed); gp_ed.setup(core)
	gp_ed.open_target(ab_fail)
	var test_res: Dictionary = gp_ed.run_isolated_ability_simulation()
	var honest_tester_ok: bool = (
		not bool(test_res.get("ok", true))
		and String(test_res.get("reason_code", "")) == "REQUIRED_TAG_MISSING"
		and test_res.has("test_attributes_initial")
		and String(test_res.get("limitations_note", "")) != ""
	)

	gp_ed.dispose(); gp_ed.queue_free(); arena.queue_free()
	PFStudioCore.release(owner, true)
	await _wait_frames(1)

	_check(
		tracked_gp_20 and tracked_an_20 and payload_rich_ok and zero_extra_ik_ok and stop_cleared and honest_tester_ok,
		"S23 (Multi-Actor Debugger 20x Drone & Honest Gameplay Tester): gp_20=%s anim_20=%s real_fields=%s zero_extra_ik=%s stop_reset=%s honest_tester=%s" % [
			str(tracked_gp_20), str(tracked_an_20), str(payload_rich_ok), str(zero_extra_ik_ok), str(stop_cleared), str(honest_tester_ok)
		]
	)


# ============================================================================== S24: 5-PLUGIN LIFECYCLE ORDER & 20x OPEN/CLOSE PERF (§§47-49, §56)
func _qa_s24_five_plugin_lifecycle_and_open_close_perf() -> void:
	# 1. Core включён ПЕРВЫМ, затем поздняя регистрация Animation/Combat main editors -> Bottom Panels связываются автоматически!
	var core_o := RefCounted.new()
	var anim_o := RefCounted.new()
	var core: PFStudioCore = PFStudioCore.acquire(core_o, _tmp_root.path_join("s24_state"), true)
	var anim_bot := PFStudioNativeAnimationTimelineHost.new()
	add_child(anim_bot); anim_bot.setup(core)
	var late_reg_signal := {"fired": false}
	core.main_editor_registered.connect(func(k: String, _p: Object) -> void:
		if k == "animation": late_reg_signal["fired"] = true
	)
	PFStudioCore.acquire(anim_o, "", false)
	core.register_main_editor("animation", anim_o)
	var order_ok: bool = bool(late_reg_signal["fired"]) and core.is_studio_core_plugin_active()
	PFStudioCore.release(core_o, true)
	var core_off_restores_fw: bool = (not core.is_studio_core_plugin_active()) and (not Engine.has_meta(&"pf_studio_native_active"))
	anim_bot.queue_free()
	core.unregister_main_editor("animation", anim_o)
	PFStudioCore.release(anim_o, false)
	await _wait_frames(1)

	# 2. 20x циклов открытия/закрытия Animation + Combat + Gameplay редакторов без утечек дочерних узлов!
	var o2 := RefCounted.new()
	var c2: PFStudioCore = PFStudioCore.acquire(o2, _tmp_root.path_join("s24_perf"), true)
	var children_before: int = get_child_count()
	var t0_usec: int = Time.get_ticks_usec()
	for _r in 20:
		var ae: PFStudioAnimationMainEditor = ANIM_ED_SCENE.instantiate() as PFStudioAnimationMainEditor
		var ce: PFStudioCombatMainEditor = CMB_ED_SCENE.instantiate() as PFStudioCombatMainEditor
		var ge: PFStudioGameplayMainEditor = GP_ED_SCENE.instantiate() as PFStudioGameplayMainEditor
		add_child(ae); add_child(ce); add_child(ge)
		ae.setup(c2); ce.setup(c2); ge.setup(c2)
		ae.set_editor_visible(true); ce.set_editor_visible(true); ge.set_editor_visible(true)
		ae.set_editor_visible(false); ce.set_editor_visible(false); ge.set_editor_visible(false)
		ae.dispose(); ce.dispose(); ge.dispose()
		ae.free(); ce.free(); ge.free()
	var total_ms: float = float(Time.get_ticks_usec() - t0_usec) * 0.001
	var avg_cycle_ms: float = total_ms / 20.0
	var child_delta: int = get_child_count() - children_before
	PFStudioCore.release(o2, true)
	_metrics["open_close_20x"] = {"total_ms": snappedf(total_ms, 0.1), "avg_cycle_ms": snappedf(avg_cycle_ms, 0.2), "child_delta": child_delta}

	_check(
		order_ok and core_off_restores_fw and child_delta == 0 and avg_cycle_ms < 250.0,
		"S24 (5-Plugin Lifecycle & 20x Open/Close Perf): late_bind=%s core_off_restores_fw=%s child_delta=%d avg_cycle=%.2fms (20x=%.1fms)" % [
			str(order_ok), str(core_off_restores_fw), child_delta, avg_cycle_ms, total_ms
		]
	)


static func _remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path): return
	var da := DirAccess.open(path)
	if da == null: return
	da.list_dir_begin()
	var fn: String = da.get_next()
	while fn != "":
		if fn != "." and fn != "..":
			var p: String = path.path_join(fn)
			if da.current_is_dir(): _remove_dir_recursive(p)
			else: DirAccess.remove_absolute(p)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)
