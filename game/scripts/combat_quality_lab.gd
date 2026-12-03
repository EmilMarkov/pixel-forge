extends Node2D
## Pixel Forge v5.1 — Combat Quality Lab (scene-first: res://game/scenes/combat_quality_lab.tscn).
## Все акторы, арены, хёртбоксы и UI находятся прямо в .tscn сцене и редактируются в Godot Editor.
## Поддерживает:
## - Интерактивный режим (кнопки тулбара, клавиши J/K/L/U/Shift/P/O/F4/R);
## - Автоматический прогон Combat QA C01–C14 (--qa --quit-when-done);
## - Многокадровую визуальную фиксацию для §119 (--shotdir=<dir>).

const CombatV51QASuiteScript = preload("res://game/scripts/combat_v51_qa_suite.gd")
const CombatV511QASuiteScript = preload("res://game/scripts/combat_v511_qa_suite.gd")

@onready var lab_camera: Camera2D = $LabCamera
@onready var lab_mira: HeroController = $Actors/LabMira
@onready var lab_watchman: WatchmanEnemy = $Actors/LabWatchman
@onready var lab_dummy: Node2D = $Actors/LabDummy
@onready var lab_spider: PFMultiLegCreature2D = $Actors/LabSpider
@onready var lab_sentinel: Node2D = $Actors/LabSentinel
@onready var swept_arena: Node2D = $Arenas/SweptArena
@onready var projectile_wall: StaticBody2D = $Arenas/ProjectileWall
@onready var combat_debug_draw: PFCombatDebugDraw2D = $CombatDebugDraw
@onready var lab_debugger: PFCombatDebugger = $LabUiLayer/LabCombatDebugger
@onready var qa_log_label: Label = $LabUiLayer/BottomStatusPanel/QaLogLabel

@onready var btn_light: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnLight
@onready var btn_heavy: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnHeavy
@onready var btn_parry: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnParry
@onready var btn_block: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnBlock
@onready var btn_dodge: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnDodge
@onready var btn_spider_jab: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnSpiderJab
@onready var btn_sentinel_fire: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnSentinelFire
@onready var btn_swept_toggle: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnSweptToggle
@onready var btn_cues_toggle: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnCuesToggle
@onready var btn_pause: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnPause
@onready var btn_step: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnStep
@onready var btn_reset: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnReset
@onready var btn_main: Button = $LabUiLayer/TopToolbarPanel/TopVBox/ToolbarRow1/BtnMain

var _qa_mode: bool = false
var _quit_when_done: bool = false
var _shot_dir: String = ""
var _qa_pass: int = 0
var _qa_fail: int = 0
var _swept_enabled: bool = true
var _paused: bool = false
var _slowmo: bool = false
var _spider_combat: PFCombatComponent = null
var _spider_asc: PFAbilitySystemComponent = null


func _ready() -> void:
	_parse_args()
	_configure_scene_actors()
	_bind_toolbar()
	if lab_debugger != null:
		lab_debugger.bind_debug_draw(combat_debug_draw)
		lab_debugger.refresh_actor_list()
		if lab_mira != null and lab_mira.combat_component != null:
			lab_debugger.set_target_combat(lab_mira.combat_component)

	if _qa_mode:
		call_deferred("_run_combat_qa_and_captures")


func _parse_args() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for a in args:
		if a == "--qa":
			_qa_mode = true
		elif a == "--quit-when-done":
			_quit_when_done = true
		elif a.begins_with("--shotdir="):
			_shot_dir = a.substr("--shotdir=".length()).strip_edges()


func _configure_scene_actors() -> void:
	var ground_fn := func(_wx: float) -> float: return 224.0
	if lab_mira != null:
		lab_mira.configure_room(ground_fn, 16.0, 464.0, 102.0, false)
	if lab_watchman != null:
		lab_watchman.setup(ground_fn, lab_mira, 152.0, 134.0, 190.0)
		if lab_watchman.combat_component != null:
			lab_watchman.combat_component.set_facing_direction(Vector2.LEFT)
	if lab_spider != null:
		lab_spider.set_ground_sampler(ground_fn)
		_spider_asc = lab_spider.get_node_or_null("SpiderAbilitySystem") as PFAbilitySystemComponent
		_spider_combat = lab_spider.get_node_or_null("SpiderCombat") as PFCombatComponent
		if _spider_asc != null:
			_spider_asc.set_owner_actor(lab_spider)
			var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(80.0, 50.0, 0.0, 1.0, 10.0, 2.0, 24.0)
			_spider_asc.attributes.initialize_from_definitions(defs)
			_spider_asc.tags.add_tag_owned("team.enemy", "lab_init", "initial", "lab_init")
			_spider_asc.tags.add_tag_owned("state.alive", "lab_init", "initial", "lab_init")
		if _spider_combat != null:
			_spider_combat.set_ability_system(_spider_asc)
			_spider_combat.initialize_combat()
			var shb := lab_spider.get_node_or_null("SpiderHurtbox") as PFHurtbox2D
			if shb != null:
				_spider_combat.register_hurtbox(shb)
			PFStandardCombatLibrary.install_spider_combat_kit(_spider_combat)


func _bind_toolbar() -> void:
	if btn_light != null:
		btn_light.pressed.connect(func() -> void:
			if lab_mira != null:
				lab_mira.trigger_attack()
				_set_status("Mira: Light Combo input submitted (1 -> 2 -> 3)")
		)
	if btn_heavy != null:
		btn_heavy.pressed.connect(func() -> void:
			if lab_mira != null:
				lab_mira.trigger_heavy_attack()
				_set_status("Mira: Heavy Resonance Strike")
		)
	if btn_parry != null:
		btn_parry.pressed.connect(func() -> void:
			if lab_mira != null:
				lab_mira.trigger_parry()
				_set_status("Mira: Authoritative Parry window active")
		)
	if btn_block != null:
		btn_block.pressed.connect(func() -> void:
			if lab_mira != null and lab_mira.combat_component != null:
				var next_b: bool = not lab_mira.combat_component.defense_controller.is_blocking
				lab_mira.set_blocking(next_b)
				_set_status("Mira: Block %s" % ("ON" if next_b else "OFF"))
		)
	if btn_dodge != null:
		btn_dodge.pressed.connect(func() -> void:
			if lab_mira != null:
				lab_mira.trigger_dash()
				_set_status("Mira: Dodge / Dash i-frames")
		)
	if btn_spider_jab != null:
		btn_spider_jab.pressed.connect(func() -> void:
			if _spider_combat != null:
				_spider_combat.try_start_attack("spider_limb_strike")
				_set_status("ClockworkSpider: Solved-IK Limb Jab")
		)
	if btn_sentinel_fire != null:
		btn_sentinel_fire.pressed.connect(func() -> void:
			if lab_sentinel != null and lab_sentinel.has_method("fire_bolt"):
				lab_sentinel.call("fire_bolt", Vector2.LEFT)
				_set_status("RangedSentinel: Telegraph -> Swept Projectile")
		)
	if btn_swept_toggle != null:
		btn_swept_toggle.pressed.connect(_toggle_swept_mode)
	if btn_cues_toggle != null:
		btn_cues_toggle.pressed.connect(_toggle_cues_mode)
	if btn_pause != null:
		btn_pause.pressed.connect(_toggle_pause)
	if btn_step != null:
		btn_step.pressed.connect(_step_one_frame)
	if btn_reset != null:
		btn_reset.pressed.connect(_reset_lab_actors)
	if btn_main != null:
		btn_main.pressed.connect(func() -> void:
			get_tree().change_scene_to_file("res://game/scenes/main.tscn")
		)


func _toggle_swept_mode() -> void:
	_swept_enabled = not _swept_enabled
	if btn_swept_toggle != null:
		btn_swept_toggle.text = "Swept:ON" if _swept_enabled else "Swept:OFF"
	for node in get_tree().get_nodes_in_group("pf_combat_component"):
		var cc := node as PFCombatComponent
		if cc != null:
			cc.force_discrete_hitboxes = not _swept_enabled
	_set_status("Swept Hitboxes %s (Discrete comparison mode=%s)" % ["ENABLED" if _swept_enabled else "DISABLED", str(not _swept_enabled)])


func _toggle_cues_mode() -> void:
	PFGameplayCueManager.global_cues_enabled = not PFGameplayCueManager.global_cues_enabled
	if btn_cues_toggle != null:
		btn_cues_toggle.text = "Cues:ON" if PFGameplayCueManager.global_cues_enabled else "Cues:OFF"
	_set_status("Gameplay Cues %s (Combat logic remains 100%% identical)" % ("ON" if PFGameplayCueManager.global_cues_enabled else "OFF"))


func _toggle_pause() -> void:
	_paused = not _paused
	if btn_pause != null:
		btn_pause.text = "Resume" if _paused else "Pause"
	for node in get_tree().get_nodes_in_group("pf_combat_component"):
		var cc := node as PFCombatComponent
		if cc != null:
			cc.simulation_mode = PFCombatComponent.CombatSimulationMode.MANUAL if _paused else PFCombatComponent.CombatSimulationMode.PHYSICS_PROCESS
	_set_status("Combat simulation %s" % ("PAUSED (press +1F / O to step)" if _paused else "RUNNING"))


func _step_one_frame() -> void:
	if not _paused:
		_toggle_pause()
	for node in get_tree().get_nodes_in_group("pf_combat_component"):
		var cc := node as PFCombatComponent
		if cc != null:
			var asc := cc.get_ability_system()
			if asc != null:
				asc.step_gameplay_tick(1.0 / 60.0)
			cc.step_combat_tick(1.0 / 60.0)
	if lab_debugger != null:
		lab_debugger.refresh_view()
	_set_status("Stepped +1 combat frame (16.67 ms)")


func _reset_lab_actors() -> void:
	if lab_mira != null:
		lab_mira.global_position = Vector2(102.0, 224.0)
		lab_mira.facing_left = false
		lab_mira.velocity = Vector2.ZERO
		lab_mira.on_floor = true
		if lab_mira.ability_system != null:
			lab_mira.ability_system.remove_all_effects("reset")
			lab_mira.ability_system.tags.remove_all_for_source("combat_death")
			lab_mira.ability_system.tags.remove_all_for_source("health_zero")
			lab_mira.ability_system.tags.add_tag_owned("state.alive", "reset", "initial", "reset")
			var m_max_hp: float = lab_mira.ability_system.get_attribute_value("max_health", 5.0)
			lab_mira.ability_system.set_attribute_base_value("health", m_max_hp, "reset")
			lab_mira.ability_system.set_attribute_base_value("stamina", 100.0, "reset")
			lab_mira.ability_system.set_attribute_base_value("poise", 30.0, "reset")
		if lab_mira.combat_component != null:
			lab_mira.combat_component.cancel_attack(0, "reset")
			lab_mira.combat_component.reset_combo("reset")
			lab_mira.combat_component.clear_input_buffer()
			lab_mira.combat_component.defense_controller.clear_all_defenses()
			lab_mira.combat_component.reaction_controller.clear_active_reaction("reset")
			lab_mira.combat_component.notify_discontinuity("lab_reset")
	if lab_watchman != null:
		lab_watchman.global_position = Vector2(152.0, 224.0)
		lab_watchman.state = WatchmanEnemy.State.PATROL
		lab_watchman.hp = lab_watchman.max_hp
		if lab_watchman.ability_system != null:
			lab_watchman.ability_system.remove_all_effects("reset")
			lab_watchman.ability_system.tags.remove_all_for_source("combat_death")
			lab_watchman.ability_system.tags.remove_all_for_source("watchman_death")
			lab_watchman.ability_system.tags.remove_all_for_source("health_zero")
			lab_watchman.ability_system.tags.add_tag_owned("state.alive", "reset", "initial", "reset")
			lab_watchman.ability_system.set_attribute_base_value("health", float(lab_watchman.max_hp), "reset")
			lab_watchman.ability_system.set_attribute_base_value("poise", 40.0, "reset")
		if lab_watchman.combat_component != null:
			lab_watchman.combat_component.cancel_attack(0, "reset")
			lab_watchman.combat_component.clear_input_buffer()
			lab_watchman.combat_component.defense_controller.clear_all_defenses()
			lab_watchman.combat_component.reaction_controller.clear_active_reaction("reset")
			lab_watchman.combat_component.notify_discontinuity("lab_reset")
	if lab_dummy != null and lab_dummy.has_method("reset_dummy"):
		lab_dummy.call("reset_dummy")
	if combat_debug_draw != null:
		combat_debug_draw.clear_traces()
	_set_status("All Combat Quality Lab actors reset.")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = (event as InputEventKey).keycode
		if kc == KEY_F4 and lab_debugger != null:
			lab_debugger.visible = not lab_debugger.visible
		elif kc == KEY_P:
			_toggle_pause()
		elif kc == KEY_O:
			_step_one_frame()
		elif kc == KEY_R:
			_reset_lab_actors()
		elif kc == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://game/scenes/main.tscn")


func _set_status(msg: String) -> void:
	if qa_log_label != null:
		qa_log_label.text = msg


# ============================================================================== AUTOMATED QA + VISUAL CAPTURES (§119)
func _qa_check(cond: bool, msg: String) -> void:
	if cond:
		_qa_pass += 1
		print("[COMBAT QA PASS] %s" % msg)
	else:
		_qa_fail += 1
		push_error("[COMBAT QA FAIL] %s" % msg)
		print("[COMBAT QA FAIL] %s" % msg)


func _run_combat_qa_and_captures() -> void:
	await get_tree().process_frame
	await get_tree().physics_frame

	# 1. Полный прогон C01–C14 (v5.1) + C16–C27 (v5.1.1 Hardening)
	var suite: Variant = CombatV51QASuiteScript.new(self, Callable(self, "_qa_check"))
	await suite.run_all()
	var suite_v511: Variant = CombatV511QASuiteScript.new(self, Callable(self, "_qa_check"))
	await suite_v511.run_all()

	# 2. Живой E2E тест сцены Combat Quality Lab (реальная Мира бьёт Watchman & Dummy через PFCombatComponent!)
	_reset_lab_actors()
	if lab_mira != null and lab_watchman != null:
		lab_mira.global_position = Vector2(124.0, 224.0)
		lab_mira.facing_left = false
		lab_watchman.global_position = Vector2(150.0, 224.0)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var w_hp0: float = lab_watchman.ability_system.get_attribute_value("health") if lab_watchman.ability_system != null else float(lab_watchman.hp)
		var atk_ret: int = lab_mira.trigger_attack()
		for _f in 18:
			await get_tree().physics_frame
		var w_hp1: float = lab_watchman.ability_system.get_attribute_value("health") if lab_watchman.ability_system != null else float(lab_watchman.hp)
		if w_hp1 >= w_hp0:
			print("[C15 DIAG] atk_ret=%d mira_pos=%s mira_tags=%s watch_pos=%s watch_tags=%s traces=%d last_hit=%s" % [
				atk_ret, str(lab_mira.global_position), str(lab_mira.ability_system.tags.get_all_tags()),
				str(lab_watchman.global_position), str(lab_watchman.ability_system.tags.get_all_tags()),
				lab_mira.combat_component.get_last_sweep_traces().size(),
				str(lab_mira.combat_component.get_last_hit_result().to_dict() if lab_mira.combat_component.get_last_hit_result() != null else {})
			])
		_qa_check(w_hp1 < w_hp0, "C15 (Scene-First Lab Live E2E): Mira PFCombatComponent hit Watchman regional PFHurtbox2D (HP %.1f -> %.1f)" % [w_hp0, w_hp1])

	# 3. Если указан --shotdir, делаем многокадровую визуальную фиксацию (§119)!
	if _shot_dir != "":
		await _capture_visual_proofs()

	var summary: String = "PASS=%d FAIL=%d" % [_qa_pass, _qa_fail]
	print("[COMBAT QA SUMMARY] %s" % summary)
	_set_status("Combat QA complete: %s" % summary)

	if _quit_when_done:
		await get_tree().process_frame
		get_tree().quit(0 if _qa_fail == 0 else 1)


func _capture_viewport_image() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _build_contact_sheet(frames: Array[Image], cols: int, crop_rect: Rect2i = Rect2i()) -> Image:
	if frames.is_empty():
		return null
	var sample0: Image = frames[0]
	var use_crop: bool = crop_rect.size.x > 0 and crop_rect.size.y > 0
	var tw: int = crop_rect.size.x if use_crop else sample0.get_width()
	var th: int = crop_rect.size.y if use_crop else sample0.get_height()
	var rows: int = int(ceilf(float(frames.size()) / float(cols)))
	var pad: int = 4
	var out := Image.create(cols * tw + (cols + 1) * pad, rows * th + (rows + 1) * pad, false, Image.FORMAT_RGBA8)
	out.fill(Color("#0b101b"))
	for i in frames.size():
		var img: Image = frames[i]
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var r: int = i / cols
		var c: int = i % cols
		var dst := Vector2i(pad + c * (tw + pad), pad + r * (th + pad))
		var src_rect: Rect2i = crop_rect if use_crop else Rect2i(0, 0, img.get_width(), img.get_height())
		out.blit_rect(img, src_rect, dst)
	return out


func _capture_visual_proofs() -> void:
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	var vp_size: Vector2i = get_viewport().get_visible_rect().size
	var scale_x: float = float(vp_size.x) / 480.0
	var scale_y: float = float(vp_size.y) / 270.0

	# 1. Полный скриншот Combat Quality Lab + Combat Debugger + DebugDraw2D (берем реальный размер Image для HiDPI!)
	_reset_lab_actors()
	lab_mira.global_position = Vector2(100.0, 224.0)
	lab_watchman.global_position = Vector2(130.0, 224.0)
	lab_dummy.global_position = Vector2(198.0, 224.0)
	if lab_debugger != null:
		lab_debugger.visible = true
		lab_debugger.set_target_combat(lab_mira.combat_component)
	await get_tree().physics_frame
	lab_mira.trigger_attack()
	for _i in 6:
		await get_tree().physics_frame
	if lab_debugger != null:
		lab_debugger.refresh_view()
	var img_full: Image = await _capture_viewport_image()
	img_full.save_png(_shot_dir.path_join("01_combat_lab_full_debugger.png"))

	# Реальный масштаб физического изображения относительно логических 480x270 (учитывает Retina 2x!)
	var img_w: float = float(img_full.get_width())
	var img_h: float = float(img_full.get_height())
	var sx: float = img_w / 480.0
	var sy: float = img_h / 270.0

	# Снимок 2: Многокадровый Contact Sheet — Mira Moveset (Startup -> Active Swept -> Contact -> Light 2 -> Heavy -> Parry+Block)
	if lab_debugger != null:
		lab_debugger.visible = false
	_reset_lab_actors()
	lab_mira.global_position = Vector2(96.0, 224.0)
	lab_watchman.global_position = Vector2(132.0, 224.0)
	lab_dummy.global_position = Vector2(198.0, 224.0)
	await get_tree().physics_frame
	var crop_mira := Rect2i(
		int(44.0 * sx), int(146.0 * sy),
		int(184.0 * sx), int(92.0 * sy)
	)
	var mira_frames: Array[Image] = []
	# Кадры 1-3: Light 1 (Startup, Active Swept Hitbox, Recovery/Contact)
	lab_mira.trigger_attack()
	for k in [2, 4, 6]:
		for _s in k:
			await get_tree().physics_frame
		mira_frames.append(await _capture_viewport_image())
	# Кадр 4: Light 2 Combo Follow-up
	lab_mira.trigger_attack()
	for _s in 6:
		await get_tree().physics_frame
	mira_frames.append(await _capture_viewport_image())
	# Кадр 5: Heavy Resonance Strike
	for _s in 16:
		await get_tree().physics_frame
	lab_mira.trigger_heavy_attack()
	for _s in 10:
		await get_tree().physics_frame
	mira_frames.append(await _capture_viewport_image())
	# Кадр 6: Parry + Dummy Block/Regional Hurtbox view
	for _s in 18:
		await get_tree().physics_frame
	lab_mira.trigger_parry()
	var dummy_cc: PFCombatComponent = lab_dummy.get("combat_component") as PFCombatComponent
	if dummy_cc != null:
		dummy_cc.defense_controller.start_block(Vector2.LEFT)
	for _s in 3:
		await get_tree().physics_frame
	mira_frames.append(await _capture_viewport_image())
	var sheet_mira: Image = _build_contact_sheet(mira_frames, 3, crop_mira)
	if sheet_mira != null:
		sheet_mira.save_png(_shot_dir.path_join("02_mira_moveset_contact_sheet.png"))

	# Снимок 3: ClockworkSpider IK Strike + RangedSentinel Telegraph -> Swept Projectile
	_reset_lab_actors()
	if _spider_combat != null:
		_spider_combat.try_start_attack("spider_limb_strike")
	if lab_sentinel != null and lab_sentinel.has_method("fire_bolt"):
		lab_sentinel.call("fire_bolt", Vector2.LEFT)
	var crop_right := Rect2i(
		int(250.0 * sx), int(146.0 * sy),
		int(218.0 * sx), int(92.0 * sy)
	)
	var right_frames: Array[Image] = []
	for step_n in [5, 7, 8, 8]:
		for _s in step_n:
			await get_tree().physics_frame
		right_frames.append(await _capture_viewport_image())
	var sheet_right: Image = _build_contact_sheet(right_frames, 2, crop_right)
	if sheet_right != null:
		sheet_right.save_png(_shot_dir.path_join("03_spider_sentinel_combat_sheet.png"))

	# Снимок 4: Discrete vs Swept Comparison (LabMira striking LabDummy with DebugDraw2D)
	_reset_lab_actors()
	lab_mira.global_position = Vector2(166.0, 224.0)
	lab_dummy.global_position = Vector2(204.0, 224.0)
	var crop_sw := Rect2i(
		int(134.0 * sx), int(146.0 * sy),
		int(120.0 * sx), int(92.0 * sy)
	)
	var sw_frames: Array[Image] = []
	lab_mira.combat_component.force_discrete_hitboxes = true
	lab_mira.trigger_attack()
	for _s in 6:
		await get_tree().physics_frame
	sw_frames.append(await _capture_viewport_image())
	for _s in 18:
		await get_tree().physics_frame
	combat_debug_draw.clear_traces()
	lab_mira.combat_component.force_discrete_hitboxes = false
	lab_mira.trigger_attack()
	for _s in 6:
		await get_tree().physics_frame
	sw_frames.append(await _capture_viewport_image())
	var sheet_sw: Image = _build_contact_sheet(sw_frames, 2, crop_sw)
	if sheet_sw != null:
		sheet_sw.save_png(_shot_dir.path_join("04_discrete_vs_swept_sheet.png"))

	# Снимок 5: Нативное 480x270 пиксельное изображение (nearest integer scale check)
	if lab_debugger != null:
		lab_debugger.visible = true
	var native_img: Image = img_full.duplicate()
	native_img.resize(480, 270, Image.INTERPOLATE_NEAREST)
	native_img.save_png(_shot_dir.path_join("05_combat_lab_native_480x270.png"))
	print("[COMBAT VISUAL] Saved 5 visual verification images to %s (src=%dx%d)" % [_shot_dir, int(img_w), int(img_h)])
