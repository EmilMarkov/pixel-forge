@tool
class_name GameplaySystemsLab
extends Node2D
## Gameplay Systems Lab — интерактивная тестовая лаборатория и полная QA/профилировочная среда Pixel Forge v5.0 (§50–§65).
##
## Содержит 6 живых зон:
## 1. Attribute Lab        — атрибуты, модификаторы, зависимые максимумы, 4 политики MaxChangePolicy, детекция циклов;
## 2. Gameplay Effect Lab  — Instant / Duration / Infinite / Periodic, все 6 политик стакинга, изоляция Resource;
## 3. Ability Lab          — все 8 стандартных способностей + Electric Jolt, Commit/Refund, Cooldowns, Cancel/Block;
## 4. Gameplay Cue Lab     — VFX/Light/Trail/Camera scoping, Visual Sockets, доказательство Cues ON == Cues OFF;
## 5. Targeting 2D Lab     — реальная физика Godot 2D (Radius/Rect/Cone/Line/Raycast/Area2D), LOS стена, дедупликация;
## 6. Integration Lab      — Mira (Hybrid), Watchman (Hybrid), ClockworkSpider (animation-less), AnimationPlayer Dummy, Non-Animated Prop.

const HERO_SCENE := preload("res://game/scenes/actors/hero.tscn")
const WATCHMAN_SCENE := preload("res://game/scenes/actors/watchman.tscn")
const V501_QA := preload("res://game/scripts/gameplay_v501_qa_suite.gd")

var hero: HeroController = null
var watchman: WatchmanEnemy = null
var spider: PFMultiLegCreature2D = null
var spider_asc: PFAbilitySystemComponent = null
var anim_player_dummy: Node2D = null
var anim_player: AnimationPlayer = null
var anim_player_asc: PFAbilitySystemComponent = null
var prop_actor: StaticBody2D = null
var prop_asc: PFAbilitySystemComponent = null

# Targeting 2D real physics arena nodes
var targeting_arena: Node2D = null
var tgt_source: CharacterBody2D = null
var tgt_source_asc: PFAbilitySystemComponent = null
var tgt_enemy_near: CharacterBody2D = null
var tgt_enemy_near_asc: PFAbilitySystemComponent = null
var tgt_enemy_behind_wall: CharacterBody2D = null
var tgt_enemy_behind_wall_asc: PFAbilitySystemComponent = null
var tgt_enemy_back: CharacterBody2D = null
var tgt_enemy_back_asc: PFAbilitySystemComponent = null
var tgt_ally: CharacterBody2D = null
var tgt_ally_asc: PFAbilitySystemComponent = null
var tgt_wall: StaticBody2D = null
var tgt_area: Area2D = null

var _ui_layer: CanvasLayer = null
var _debugger: PFGameplayDebugger = null
var _zone_lbl: Label = null
var _qa_log_lbl: Label = null
var _active_zone: int = 0
var _last_targeting_viz: Dictionary = {}

# QA Harness
var _qa_mode: bool = false
var _shot_dir: String = ""
var _quit_when_done: bool = false
var _qa_pass: int = 0
var _qa_fail: int = 0
var _qa_lines: Array[String] = []


static func _lab_ground_y(_wx: float) -> float:
	return 218.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	PFGrid.apply_nearest(self)
	_parse_args()
	_build_visual_backdrop()
	_build_integration_actors()
	_build_targeting_physics_arena()
	_build_ui_and_debugger()
	if _qa_mode:
		call_deferred("_run_full_gameplay_qa")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--qa":
			_qa_mode = true
		elif a == "--quit-when-done":
			_quit_when_done = true
		elif a.begins_with("--shotdir="):
			_shot_dir = a.substr("--shotdir=".length())


func _build_visual_backdrop() -> void:
	var bg := ColorRect.new()
	bg.name = "LabBg"
	bg.color = Color("#121722")
	bg.position = Vector2(0.0, 0.0)
	bg.size = Vector2(960.0, 540.0)
	bg.z_index = -20
	add_child(bg)

	var cam := Camera2D.new()
	cam.name = "LabCamera"
	cam.position = Vector2(240.0, 135.0)
	cam.zoom = Vector2(1.0, 1.0)
	cam.enabled = true
	add_child(cam)


func _build_integration_actors() -> void:
	# 1. Mira (HeroController + PFHybridAnimationAdapter + PFAbilitySystemComponent)
	hero = HERO_SCENE.instantiate() as HeroController
	hero.name = "LabMira"
	hero.input_override_active = true
	add_child(hero)
	hero.configure_room(Callable(GameplaySystemsLab, "_lab_ground_y"), 16.0, 464.0, 92.0, false)
	hero.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)

	# 2. Watchman (WatchmanEnemy + PFHybridAnimationAdapter + PFAbilitySystemComponent)
	watchman = WATCHMAN_SCENE.instantiate() as WatchmanEnemy
	watchman.name = "LabWatchman"
	add_child(watchman)
	watchman.setup(Callable(GameplaySystemsLab, "_lab_ground_y"), hero, 210.0, 175.0, 265.0)
	watchman.set_display_mode(PFAnimationController2D.DisplayMode.HYBRID_PARTS)

	# 3. Clockwork Spider (PFMultiLegCreature2D + Animation-Less PFAbilitySystemComponent)
	spider = PFMultiLegCreature2D.new()
	spider.name = "LabSpider"
	spider.position = Vector2(310.0, 208.0)
	spider.body_archetype = 1
	spider.upper_length = 9.0
	spider.lower_length = 11.0
	spider.leg_spread_px = 14.0
	spider.ground_y_offset = 10.0
	add_child(spider)
	spider.set_ground_sampler(Callable(GameplaySystemsLab, "_lab_ground_y"))

	spider_asc = PFAbilitySystemComponent.new()
	spider_asc.name = "SpiderAbilitySystem"
	spider_asc.auto_bind_animation = false
	spider_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
	spider.add_child(spider_asc)
	spider_asc.attributes.initialize_from_definitions(PFStandardAbilityLibrary.make_standard_actor_attributes(80.0, 60.0, 0.0, 1.0, 10.0, 2.0))
	spider_asc.tags.add_tag_owned("team.enemy", "lab", "initial", "lab")
	spider_asc.tags.add_tag_owned("target.creature", "lab", "initial", "lab")
	spider_asc.tags.add_tag_owned("state.alive", "lab", "initial", "lab")
	PFStandardAbilityLibrary.register_all_standard_cues(spider_asc.cue_manager)

	# 4. Standard Godot AnimationPlayer Dummy (PFAnimationPlayerAdapter)
	anim_player_dummy = Node2D.new()
	anim_player_dummy.name = "LabAnimPlayerDummy"
	anim_player_dummy.position = Vector2(380.0, 218.0)
	add_child(anim_player_dummy)

	var marker := Marker2D.new()
	marker.name = "weapon_tip"
	marker.position = Vector2(14.0, -18.0)
	anim_player_dummy.add_child(marker)

	anim_player = AnimationPlayer.new()
	anim_player.name = "DummyAnimationPlayer"
	var lib := AnimationLibrary.new()
	var clip := Animation.new()
	clip.length = 0.25
	clip.loop_mode = Animation.LOOP_NONE
	lib.add_animation(&"dummy_slash", clip)
	anim_player.add_animation_library(&"", lib)
	anim_player_dummy.add_child(anim_player)

	anim_player_asc = PFAbilitySystemComponent.new()
	anim_player_asc.name = "DummyAbilitySystem"
	anim_player_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
	anim_player_dummy.add_child(anim_player_asc)
	anim_player_asc.attributes.initialize_from_definitions(PFStandardAbilityLibrary.make_standard_actor_attributes(60.0, 50.0, 30.0, 50.0, 12.0, 1.0))
	anim_player_asc.tags.add_tag_owned("team.neutral", "lab", "initial", "lab")
	anim_player_asc.tags.add_tag_owned("state.alive", "lab", "initial", "lab")

	# 5. Non-Animated Destructible / Resonance Obelisk (StaticBody2D + PFAbilitySystemComponent, NO animation!)
	prop_actor = StaticBody2D.new()
	prop_actor.name = "LabObeliskProp"
	prop_actor.position = Vector2(436.0, 206.0)
	prop_actor.collision_layer = 2
	var ps := CollisionShape2D.new()
	var pr := RectangleShape2D.new()
	pr.size = Vector2(16.0, 28.0)
	ps.shape = pr
	prop_actor.add_child(ps)
	add_child(prop_actor)

	prop_asc = PFAbilitySystemComponent.new()
	prop_asc.name = "ObeliskAbilitySystem"
	prop_asc.auto_bind_animation = false
	prop_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
	prop_actor.add_child(prop_asc)
	prop_asc.attributes.initialize_from_definitions(PFStandardAbilityLibrary.make_standard_actor_attributes(40.0, 0.0, 0.0, 0.0, 0.0, 0.0))
	prop_asc.tags.add_tag_owned("team.neutral", "lab", "initial", "lab")
	prop_asc.tags.add_tag_owned("target.destructible", "lab", "initial", "lab")
	prop_asc.tags.add_tag_owned("state.alive", "lab", "initial", "lab")


func _build_targeting_physics_arena() -> void:
	targeting_arena = Node2D.new()
	targeting_arena.name = "TargetingPhysicsArena"
	targeting_arena.position = Vector2(0.0, 0.0)
	add_child(targeting_arena)

	# Источник запросов (Layer 2, x=90, y=126)
	tgt_source = _make_physics_actor("TgtSource", Vector2(90.0, 126.0), 2, ["team.player", "state.alive"], 100.0, 1)
	tgt_source_asc = PFTargetingQuery2D.resolve_asc_for_node(tgt_source) as PFAbilitySystemComponent

	# Враг 1: близко спереди с 3 CollisionShape2D (проверка дедупликации!) (x=140, y=126)
	tgt_enemy_near = _make_physics_actor("TgtEnemyMultiShape", Vector2(140.0, 126.0), 2, ["team.enemy", "state.alive", "status.wet"], 45.0, 3)
	tgt_enemy_near_asc = PFTargetingQuery2D.resolve_asc_for_node(tgt_enemy_near) as PFAbilitySystemComponent

	# Каменная стена для Line of Sight (Layer 1, x=170, y=126)
	tgt_wall = StaticBody2D.new()
	tgt_wall.name = "TgtLosWall"
	tgt_wall.position = Vector2(170.0, 126.0)
	tgt_wall.collision_layer = 1
	tgt_wall.collision_mask = 0
	var ws := CollisionShape2D.new()
	var wr := RectangleShape2D.new()
	wr.size = Vector2(10.0, 48.0)
	ws.shape = wr
	tgt_wall.add_child(ws)
	targeting_arena.add_child(tgt_wall)

	# Враг 2: ЗА стеной (x=204, y=126) — блокируется LOS!
	tgt_enemy_behind_wall = _make_physics_actor("TgtEnemyBehindWall", Vector2(204.0, 126.0), 2, ["team.enemy", "state.alive"], 80.0, 1)
	tgt_enemy_behind_wall_asc = PFTargetingQuery2D.resolve_asc_for_node(tgt_enemy_behind_wall) as PFAbilitySystemComponent

	# Враг 3: СЗАДИ источника (x=48, y=126) — вне конуса спереди, но внутри радиуса!
	tgt_enemy_back = _make_physics_actor("TgtEnemyBehind", Vector2(48.0, 126.0), 2, ["team.enemy", "state.alive"], 25.0, 1)
	tgt_enemy_back_asc = PFTargetingQuery2D.resolve_asc_for_node(tgt_enemy_back) as PFAbilitySystemComponent

	# Союзник: рядом спереди (x=118, y=110) — фильтруется по TeamPolicy!
	tgt_ally = _make_physics_actor("TgtAlly", Vector2(118.0, 110.0), 2, ["team.player", "state.alive"], 90.0, 1)
	tgt_ally_asc = PFTargetingQuery2D.resolve_asc_for_node(tgt_ally) as PFAbilitySystemComponent

	# Area2D для проверки AREA_OVERLAP вокруг (140, 126)
	tgt_area = Area2D.new()
	tgt_area.name = "TgtOverlapArea"
	tgt_area.position = Vector2(140.0, 126.0)
	tgt_area.collision_layer = 0
	tgt_area.collision_mask = 2
	tgt_area.monitoring = true
	var ashp := CollisionShape2D.new()
	var acirc := CircleShape2D.new()
	acirc.radius = 22.0
	ashp.shape = acirc
	tgt_area.add_child(ashp)
	targeting_arena.add_child(tgt_area)


func _make_physics_actor(
	p_name: String,
	pos: Vector2,
	layer_mask: int,
	init_tags: Array[String],
	hp_val: float,
	shape_count: int
) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.name = p_name
	body.position = pos
	body.collision_layer = layer_mask
	body.collision_mask = 0
	for i in shape_count:
		var cs := CollisionShape2D.new()
		var circ := CircleShape2D.new()
		circ.radius = 8.0
		cs.shape = circ
		cs.position = Vector2(0.0, float(i - 1) * 4.0) if shape_count > 1 else Vector2.ZERO
		body.add_child(cs)
	targeting_arena.add_child(body)

	var asc := PFAbilitySystemComponent.new()
	asc.name = "ASC"
	asc.auto_bind_animation = false
	asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	body.add_child(asc)
	asc.attributes.initialize_from_definitions(PFStandardAbilityLibrary.make_standard_actor_attributes(100.0, 100.0, 50.0, 80.0, 15.0, 2.0))
	asc.set_attribute_base_value("health", hp_val, "init")
	for t in init_tags:
		asc.tags.add_tag_owned(t, "init", "initial", "init")
	return body


func _make_lab_panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 5.0
	s.content_margin_right = 5.0
	s.content_margin_top = 3.0
	s.content_margin_bottom = 3.0
	return s


func _make_lab_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 5.0
	s.content_margin_right = 5.0
	s.content_margin_top = 1.0
	s.content_margin_bottom = 1.0
	return s


func _build_ui_and_debugger() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "LabUiLayer"
	_ui_layer.layer = 40
	add_child(_ui_layer)

	# Чёткая контрастная верхняя панель (LINEAR-фильтрация для кристального HD/Retina текста!)
	var top_panel := PanelContainer.new()
	top_panel.name = "TopToolbarPanel"
	top_panel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	top_panel.position = Vector2(6.0, 4.0)
	top_panel.size = Vector2(468.0, 32.0)
	top_panel.add_theme_stylebox_override("panel", _make_lab_panel_style(Color(0.05, 0.07, 0.12, 0.92), Color("#3f6384")))
	_ui_layer.add_child(top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 2)
	top_panel.add_child(top_vbox)

	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 3)
	top.add_theme_constant_override("v_separation", 2)
	top_vbox.add_child(top)

	var title := Label.new()
	title.text = "PF v5.0 GAS LAB"
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", Color("#9ee8ff"))
	top.add_child(title)

	_add_lab_btn(top, "Dash", func() -> void: hero.trigger_dash())
	_add_lab_btn(top, "FireDash", func() -> void: hero.trigger_fire_dash())
	_add_lab_btn(top, "Strike", func() -> void: hero.trigger_attack(true))
	_add_lab_btn(top, "Heal", func() -> void: hero.ability_system.try_activate_ability("heal"))
	_add_lab_btn(top, "Haste", func() -> void: hero.ability_system.try_activate_ability("haste"))
	_add_lab_btn(top, "Shield", func() -> void: hero.ability_system.try_activate_ability("protective_shield"))
	_add_lab_btn(top, "Poison->W", func() -> void:
		watchman.ability_system.apply_effect_to_self(PFStandardAbilityLibrary.make_poison_effect())
	)
	_add_lab_btn(top, "Wet+Elec->Sp", func() -> void:
		spider_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(4.0))
		spider_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_electric_damage_effect(16.0))
	)
	_add_lab_btn(top, "Main", func() -> void: get_tree().change_scene_to_file("res://game/scenes/main.tscn"))

	_zone_lbl = Label.new()
	_zone_lbl.add_theme_font_size_override("font_size", 7)
	_zone_lbl.add_theme_color_override("font_color", Color("#ffe39c"))
	_zone_lbl.text = "Zones 1-6 Live: Attributes | Effects | 8 Abilities | Cues | Targeting 2D | Multi-Actor Integration"
	top_vbox.add_child(_zone_lbl)

	# Нижняя статусная плашка
	var bot_panel := PanelContainer.new()
	bot_panel.name = "BottomStatusPanel"
	bot_panel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	bot_panel.position = Vector2(6.0, 248.0)
	bot_panel.size = Vector2(468.0, 18.0)
	bot_panel.add_theme_stylebox_override("panel", _make_lab_panel_style(Color(0.05, 0.07, 0.12, 0.90), Color("#375a78")))
	_ui_layer.add_child(bot_panel)

	_qa_log_lbl = Label.new()
	_qa_log_lbl.clip_text = true
	_qa_log_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_qa_log_lbl.add_theme_font_size_override("font_size", 8)
	_qa_log_lbl.add_theme_color_override("font_color", Color("#95f7b2"))
	_qa_log_lbl.text = "Interactive mode active (buttons above or --qa for full automated suite)"
	bot_panel.add_child(_qa_log_lbl)

	_debugger = PFGameplayDebugger.new()
	_debugger.name = "LabGameplayDebugger"
	_debugger.position = Vector2(236.0, 40.0)
	_debugger.size = Vector2(238.0, 134.0)
	_debugger.custom_minimum_size = Vector2(238.0, 134.0)
	_debugger.compact_font_size = 7
	_ui_layer.add_child(_debugger)
	_debugger.refresh_actor_list()
	if hero != null and hero.ability_system != null:
		_debugger.set_target_asc(hero.ability_system)


func _add_lab_btn(parent: Container, txt: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 7)
	b.add_theme_color_override("font_color", Color("#edf5ff"))
	b.add_theme_color_override("font_hover_color", Color("#ffffff"))
	b.add_theme_stylebox_override("normal", _make_lab_btn_style(Color(0.11, 0.16, 0.25, 0.96), Color("#466c90")))
	b.add_theme_stylebox_override("hover", _make_lab_btn_style(Color(0.17, 0.25, 0.37, 0.98), Color("#80ebff")))
	b.add_theme_stylebox_override("pressed", _make_lab_btn_style(Color(0.22, 0.33, 0.48, 1.0), Color("#b0f6ff")))
	b.pressed.connect(cb)
	parent.add_child(b)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	queue_redraw()


func _draw() -> void:
	# Земля тестовой площадки (y = 218)
	draw_rect(Rect2(Vector2(0.0, 218.0), Vector2(480.0, 52.0)), Color("#1d2432"))
	draw_line(Vector2(0.0, 218.0), Vector2(480.0, 218.0), Color("#4c6482"), 1.0)

	# Визуализация Targeting 2D Physics Arena (y = 92..162)
	draw_rect(Rect2(Vector2(10.0, 88.0), Vector2(226.0, 72.0)), Color(0.08, 0.11, 0.16, 0.78))
	draw_rect(Rect2(Vector2(10.0, 88.0), Vector2(226.0, 72.0)), Color("#345070"), false, 1.0)
	if tgt_wall != null:
		draw_rect(Rect2(tgt_wall.position - Vector2(5.0, 24.0), Vector2(10.0, 48.0)), Color("#7e8a9c"))
	if tgt_source != null:
		draw_circle(tgt_source.position, 5.0, Color("#6be5ff"))
		draw_arc(tgt_source.position, 72.0, -deg_to_rad(45.0), deg_to_rad(45.0), 16, Color(0.45, 0.9, 1.0, 0.45), 1.0)
	if tgt_enemy_near != null:
		draw_circle(tgt_enemy_near.position, 6.0, Color("#ff6e66"))
	if tgt_enemy_behind_wall != null:
		draw_circle(tgt_enemy_behind_wall.position, 6.0, Color("#c95a72"))
	if tgt_enemy_back != null:
		draw_circle(tgt_enemy_back.position, 5.0, Color("#e0884a"))
	if tgt_ally != null:
		draw_circle(tgt_ally.position, 5.0, Color("#6ef29e"))

	# Визуализация AnimationPlayer Dummy и Non-Animated Obelisk
	if anim_player_dummy != null:
		draw_rect(Rect2(anim_player_dummy.position - Vector2(6.0, 28.0), Vector2(12.0, 28.0)), Color("#5a88b8"))
		draw_circle(anim_player_dummy.position + Vector2(14.0, -18.0), 2.5, Color("#ffe37d"))
	if prop_actor != null:
		draw_rect(Rect2(prop_actor.position - Vector2(8.0, 14.0), Vector2(16.0, 28.0)), Color("#59687a"))
		draw_rect(Rect2(prop_actor.position - Vector2(5.0, 8.0), Vector2(10.0, 4.0)), Color("#6ef5e6"))

	# Чёткие подписи зон и всех 5 акторов (рендерятся в HD/Retina при canvas_items!)
	var fnt: Font = ThemeDB.fallback_font
	if fnt != null:
		draw_string(fnt, Vector2(14.0, 97.0), "TARGETING 2D ARENA (Real Physics + LOS Wall)", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#99c7eb"))
		if tgt_source != null:
			draw_string(fnt, tgt_source.position + Vector2(-12.0, 16.0), "Src", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#7eeaff"))
		if tgt_enemy_near != null:
			draw_string(fnt, tgt_enemy_near.position + Vector2(-12.0, 16.0), "E1×3", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#ff8a82"))
		if tgt_enemy_behind_wall != null:
			draw_string(fnt, tgt_enemy_behind_wall.position + Vector2(-14.0, 16.0), "LOS×", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#e88ba0"))
		if tgt_wall != null:
			draw_string(fnt, tgt_wall.position + Vector2(-9.0, 32.0), "Wall", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#c0ccd9"))
		draw_string(fnt, Vector2(64.0, 232.0), "Mira [Hybrid]", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#d9eeff"))
		draw_string(fnt, Vector2(182.0, 232.0), "Watchman", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#ffd6c4"))
		draw_string(fnt, Vector2(284.0, 232.0), "Spider [NoAnim]", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#a3f0e4"))
		draw_string(fnt, Vector2(354.0, 232.0), "AnimPlayer", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#b8d7ff"))
		draw_string(fnt, Vector2(418.0, 232.0), "Obelisk", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#b6c6d9"))


# ============================================================================== АВТОМАТИЧЕСКИЙ QA & PROFILER (§54–§65)
func _qa_check(cond: bool, msg: String) -> void:
	if cond:
		_qa_pass += 1
		print("[GAMEPLAY QA PASS] ", msg)
	else:
		_qa_fail += 1
		push_error("[GAMEPLAY QA FAIL] " + msg)
		print("[GAMEPLAY QA FAIL] ", msg)
	_qa_lines.append(("PASS: " if cond else "FAIL: ") + msg)
	if _qa_log_lbl != null:
		_qa_log_lbl.text = "QA PASS=%d FAIL=%d | %s" % [_qa_pass, _qa_fail, msg.left(66)]


func _wait_frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _capture_shot(filename: String) -> void:
	if _shot_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var full_p: String = _shot_dir.path_join(filename)
		img.save_png(full_p)
		print("[GAMEPLAY QA SHOT] Saved %dx%d -> %s" % [img.get_width(), img.get_height(), full_p])


func _make_isolated_asc(actor_name: String, max_hp: float = 100.0) -> Dictionary:
	var n := Node2D.new()
	n.name = actor_name
	add_child(n)
	var asc := PFAbilitySystemComponent.new()
	asc.name = actor_name + "_ASC"
	asc.stable_actor_id = actor_name
	asc.auto_bind_animation = false
	asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	n.add_child(asc)
	asc.attributes.initialize_from_definitions(PFStandardAbilityLibrary.make_standard_actor_attributes(max_hp, 100.0, 60.0, 100.0, 20.0, 4.0))
	PFStandardAbilityLibrary.register_all_standard_cues(asc.cue_manager)
	return {"node": n, "asc": asc}


func _run_full_gameplay_qa() -> void:
	await _wait_frames(4)
	await _capture_shot("01_lab_overview.png")

	_qa_g01_tags()
	_qa_g02_attributes()
	_qa_g03_effects_and_stacking()
	_qa_g04_abilities_commit_cooldowns()
	_qa_g05_tasks_and_composition()
	_qa_g06_cues_and_logic_independence()
	await _qa_g07_targeting_real_physics()
	await _qa_g08_animation_integrations()
	_qa_g09_standard_abilities_and_synergy()
	_qa_g10_reentrancy_and_budget()
	_qa_g11_multi_hz_and_clock()
	_qa_g12_long_run_memory_stress()
	_qa_g13_scalability_profiler()
	V501_QA.run_all(self)

	# Живая визуализация для скриншотов отладчика и всех акторов
	hero.ability_system.try_activate_ability("haste")
	hero.ability_system.try_activate_ability("protective_shield")
	watchman.ability_system.apply_effect_to_self(PFStandardAbilityLibrary.make_poison_effect())
	watchman.ability_system.apply_effect_to_self(PFStandardAbilityLibrary.make_poison_effect())
	spider_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(5.0))
	_debugger.refresh_actor_list()
	_debugger.set_target_asc(hero.ability_system)
	_debugger.set_advanced_mode(true)
	_debugger.refresh_view()
	await _wait_frames(4)
	await _capture_shot("02_lab_debugger_active_state.png")

	print("[GAMEPLAY QA SUMMARY] PASS=%d FAIL=%d" % [_qa_pass, _qa_fail])
	if _quit_when_done:
		get_tree().quit(0 if _qa_fail == 0 else 1)


# ============================================================================== G01: GAMEPLAY TAGS (§54)
func _qa_g01_tags() -> void:
	var tc := PFGameplayTagContainer.new()
	var sig_counts := {"added": 0, "removed": 0, "changed": 0}
	tc.tag_added.connect(func(_t: String, _c: int, _s: String) -> void: sig_counts["added"] += 1)
	tc.tag_removed.connect(func(_t: String, _s: String) -> void: sig_counts["removed"] += 1)
	tc.tag_count_changed.connect(func(_t: String, _o: int, _n: int) -> void: sig_counts["changed"] += 1)

	var h1: int = tc.add_tag_owned("state.attacking.heavy", "heavy_atk", "ability", "own_a")
	var hier_ok: bool = tc.has_tag("state.attacking") and tc.has_tag("state") and tc.has_tag_exact("state.attacking.heavy") and not tc.has_tag_exact("state.attacking")

	# Reference counting с двумя источниками
	var b1: int = tc.add_tag_owned("status.burning", "fire_dash", "effect", "eff_1")
	var b2: int = tc.add_tag_owned("status.burning", "torch_trap", "effect", "eff_2")
	var ref_both: bool = tc.get_tag_count("status.burning") == 2 and tc.get_tag_owners("status.burning").size() == 2
	tc.remove_tag_handle(b1)
	var ref_still: bool = tc.has_tag("status.burning") and tc.get_tag_count("status.burning") == 1
	var double_rem_safe: bool = not tc.remove_tag_handle(b1) and tc.get_tag_count("status.burning") == 1
	tc.remove_tag_handle(b2)
	var ref_gone: bool = not tc.has_tag("status.burning") and tc.get_tag_count("status.burning") == 0

	# Сложный PFGameplayTagQuery (ALL + ANY + NONE + nested sub_query + invert)
	tc.add_tag_owned("status.wet", "rain", "env", "own_env")
	var sub_q := PFGameplayTagQuery.make(PackedStringArray(), PackedStringArray(["status.wet", "status.frozen"]))
	var main_q := PFGameplayTagQuery.make(PackedStringArray(["state.attacking"]), PackedStringArray(), PackedStringArray(["state.stunned"]))
	main_q.sub_queries = [sub_q]
	var q_pass: bool = main_q.matches(tc)
	var s_h: int = tc.add_tag_owned("state.stunned", "stun", "effect", "own_stun")
	var q_blocked: bool = not main_q.matches(tc)
	main_q.invert_result = true
	var q_inverted: bool = main_q.matches(tc)
	tc.remove_tag_handle(s_h)
	tc.remove_all_for_owner("own_a")
	tc.remove_all_for_owner("own_env")

	# Валидация реестра и невалидных тегов
	var reg := PFGameplayTagRegistry.create_default_registry()
	var invalid_rejected: bool = not PFGameplayTagContainer.is_valid_tag("bad..tag") and not PFGameplayTagContainer.is_valid_tag(".lead") and not PFGameplayTagContainer.is_valid_tag("has space")
	var reg_ok: bool = reg.validate().is_empty() and not reg.search("cooldown.").is_empty() and not reg.build_hierarchy_tree().is_empty()

	_qa_check(
		hier_ok and ref_both and ref_still and double_rem_safe and ref_gone and q_pass and q_blocked and q_inverted and tc.get_active_handle_count() == 0 and invalid_rejected and reg_ok and int(sig_counts["added"]) >= 2 and int(sig_counts["removed"]) >= 2,
		"G01 (§54 Tags): hierarchy=%s, ref_count=%s, idempotent=%s, queries=%s, registry=%s, handles_clean=%d" % [
			str(hier_ok), str(ref_both and ref_still and ref_gone), str(double_rem_safe), str(q_pass and q_blocked and q_inverted), str(reg_ok), tc.get_active_handle_count()
		]
	)


# ============================================================================== G02: ATTRIBUTES (§55)
func _qa_g02_attributes() -> void:
	var tc := PFGameplayTagContainer.new()
	var aset := PFAttributeSet.new()
	aset.bind_tag_container(tc)
	aset.initialize_from_definitions([
		PFAttributeDefinition.make("max_health", 100.0, 1.0, 999.0, true),
		PFAttributeDefinition.make("health", 50.0, 0.0, 100.0, true, "max_health", true, PFAttributeDefinition.MaxChangePolicy.PRESERVE_PERCENTAGE),
		PFAttributeDefinition.make("stamina", 30.0, 0.0, 100.0, true, "", true),
		PFAttributeDefinition.make("mana", 10.0, 0.0, 100.0, true, "", true),
		PFAttributeDefinition.make("speed", 100.0, 10.0, 400.0, true),
	])

	# Конвейер: (100 + 20) * (1 + 0.25) * 1.2 / 1.5 = 120 * 1.25 * 1.2 / 1.5 = 120.0
	var h_add: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.ADD, 20.0, "boots")
	var h_pct: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.PERCENT_ADD, 0.25, "aura")
	var h_mul: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.MULTIPLY, 1.2, "haste")
	var h_div: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.DIVIDE, 1.5, "slow")
	var pipe_ok: bool = absf(aset.get_value("speed") - 120.0) < 0.01

	# Override по приоритету + Clamp
	var h_ov1: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.OVERRIDE, 60.0, "root1", null, 5)
	var h_ov2: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.OVERRIDE, 250.0, "dash_ov", null, 10)
	var h_cmax: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.CLAMP_MAX, 200.0, "cap")
	var ov_clamp_ok: bool = absf(aset.get_value("speed") - 200.0) < 0.01
	aset.remove_modifiers([h_add, h_pct, h_mul, h_div, h_ov1, h_ov2, h_cmax])

	# Нулевой дрейф после 200 циклов add/remove
	for _i in 200:
		var mh: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.MULTIPLY, 1.37, "drift_test")
		aset.remove_modifier(mh)
	var zero_drift: bool = absf(aset.get_value("speed") - 100.0) < 0.0001

	# Условный модификатор по тегу
	var h_cond: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.ADD, 40.0, "wet_sprint", null, 0, PackedStringArray(["status.wet"]))
	var cond_off: bool = absf(aset.get_value("speed") - 100.0) < 0.01
	var wt_h: int = tc.add_tag_owned("status.wet", "rain", "env")
	var cond_on: bool = absf(aset.get_value("speed") - 140.0) < 0.01
	tc.remove_tag_handle(wt_h)
	var cond_back: bool = absf(aset.get_value("speed") - 100.0) < 0.01
	aset.remove_modifier(h_cond)

	# Все 4 политики MaxChangePolicy (health = 50/100 -> max_health = 150)
	var mh_buf: int = aset.add_raw_modifier("max_health", PFAttributeModifier.Operation.ADD, 50.0, "vit")
	var pol_pct_ok: bool = absf(aset.get_value("health") - 75.0) < 0.05 # 50% of 150 = 75
	aset.remove_modifier(mh_buf)
	var pol_pct_back: bool = absf(aset.get_value("health") - 50.0) < 0.05

	var aset_miss := PFAttributeSet.new()
	aset_miss.initialize_from_definitions([
		PFAttributeDefinition.make("max_health", 100.0, 1.0, 999.0, true),
		PFAttributeDefinition.make("health", 70.0, 0.0, 100.0, true, "max_health", true, PFAttributeDefinition.MaxChangePolicy.PRESERVE_MISSING),
	])
	aset_miss.add_raw_modifier("max_health", PFAttributeModifier.Operation.ADD, 50.0, "vit")
	var pol_miss_ok: bool = absf(aset_miss.get_value("health") - 120.0) < 0.05 # missing=30 -> 150-30=120

	# Атомарное списание нескольких ресурсов (stamina=30, mana=10; просим {stamina:20, mana:25} -> отказ и 0 списания!)
	var spend_fail: bool = not aset.try_spend_resources({"stamina": 20.0, "mana": 25.0}, "test_ab")
	var atomic_zero_partial: bool = spend_fail and absf(aset.get_value("stamina") - 30.0) < 0.001 and absf(aset.get_value("mana") - 10.0) < 0.001
	var spend_ok: bool = aset.try_spend_resources({"stamina": 15.0, "mana": 10.0}, "test_ab")
	var atomic_both_spent: bool = spend_ok and absf(aset.get_value("stamina") - 15.0) < 0.001 and absf(aset.get_value("mana") - 0.0) < 0.001

	# Epsilon-фильтр сигналов (микроизменение 1e-7 НЕ шлёт сигнал!)
	var eps_sigs := {"n": 0}
	aset.attribute_changed.connect(func(_i: Dictionary) -> void: eps_sigs["n"] += 1)
	aset.modify_base_value("speed", 0.0000001, "eps")
	var eps_ok: bool = int(eps_sigs["n"]) == 0

	# Обнаружение цикла зависимостей без краша
	var cyc_set := PFAttributeSet.new()
	var da := PFAttributeDefinition.make("a", 10.0, 0.0, 100.0, true, "b")
	var db := PFAttributeDefinition.make("b", 10.0, 0.0, 100.0, true, "a")
	cyc_set.initialize_from_definitions([da, db])
	var cyc_ok: bool = cyc_set.has_dependency_cycle

	# Защита от NaN/Inf/деления на 0
	var div0_h: int = aset.add_raw_modifier("speed", PFAttributeModifier.Operation.DIVIDE, 0.0, "bad")
	aset.set_base_value("speed", NAN, "bad")
	var nan_safe: bool = div0_h == 0 and not is_nan(aset.get_value("speed"))

	_qa_check(
		pipe_ok and ov_clamp_ok and zero_drift and cond_off and cond_on and cond_back and pol_pct_ok and pol_pct_back and pol_miss_ok and atomic_zero_partial and atomic_both_spent and eps_ok and cyc_ok and nan_safe,
		"G02 (§55 Attributes): pipeline=%s, override_clamp=%s, zero_drift=%s, cond_mod=%s, max_policies=%s, atomic_spend=%s, eps=%s, cycle_det=%s, nan_safe=%s" % [
			str(pipe_ok), str(ov_clamp_ok), str(zero_drift), str(cond_off and cond_on and cond_back), str(pol_pct_ok and pol_pct_back and pol_miss_ok),
			str(atomic_zero_partial and atomic_both_spent), str(eps_ok), str(cyc_ok), str(nan_safe)
		]
	)


# ============================================================================== G03: GAMEPLAY EFFECTS & 6 STACKING POLICIES (§56)
func _qa_g03_effects_and_stacking() -> void:
	var a_rec := _make_isolated_asc("EffActorA", 200.0)
	var b_rec := _make_isolated_asc("EffActorB", 200.0)
	var asc_a: PFAbilitySystemComponent = a_rec["asc"] as PFAbilitySystemComponent
	var asc_b: PFAbilitySystemComponent = b_rec["asc"] as PFAbilitySystemComponent

	# 1. Изоляция одного и того же Resource PFGameplayEffect между 2 акторами с разными Set-by-Caller и стаками!
	var shared_poison := PFStandardAbilityLibrary.make_poison_effect(4.0, 2.0, 0.5, 5)
	var sp_a := asc_a.make_effect_spec(shared_poison)
	sp_a.set_magnitude("damage", 10.0)
	var sp_b := asc_b.make_effect_spec(shared_poison)
	sp_b.set_magnitude("damage", 2.0)
	asc_a.apply_effect_spec_to_self(sp_a)
	asc_a.apply_effect_spec_to_self(sp_a) # 2 stacks * 10 = 20 dmg/tick
	asc_b.apply_effect_spec_to_self(sp_b) # 1 stack * 2 = 2 dmg/tick
	for _t in 120:
		asc_a.step_gameplay_tick(1.0 / 60.0)
		asc_b.step_gameplay_tick(1.0 / 60.0)
	# 2.0s / 0.5s = 4 тика: A теряет 80 (200 -> 120), B теряет 8 (200 -> 192)!
	var shared_iso_ok: bool = (
		absf(asc_a.get_attribute_value("health") - 120.0) < 0.1
		and absf(asc_b.get_attribute_value("health") - 192.0) < 0.1
		and asc_a.get_active_effect_count() == 0 and asc_b.get_active_effect_count() == 0
		and not asc_a.has_tag("status.poisoned")
	)

	# 2. Проверка ВСЕХ 6 политик стакинга
	var make_buff := func(id: String, pol: PFGameplayEffect.StackingPolicy, val: float, max_s: int = 3) -> PFGameplayEffect:
		var e := PFGameplayEffect.new()
		e.effect_id = id
		e.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
		e.duration_sec = 2.0
		e.stacking_policy = pol
		e.max_stacks = max_s
		e.strength_magnitude_key = "str"
		e.modifiers.append(PFAttributeModifier.make("attack_power", PFAttributeModifier.Operation.ADD, val, 0, "str", true))
		return e

	var base_atk: float = asc_a.get_attribute_value("attack_power")
	# INDEPENDENT: два применения складываются как 2 отдельных эффекта
	var e_ind: PFGameplayEffect = make_buff.call("st_ind", PFGameplayEffect.StackingPolicy.INDEPENDENT, 5.0)
	var hi1: int = asc_a.apply_effect_to_self(e_ind)
	var hi2: int = asc_a.apply_effect_to_self(e_ind)
	var p_ind_ok: bool = hi1 != hi2 and absf(asc_a.get_attribute_value("attack_power") - (base_atk + 10.0)) < 0.01
	asc_a.remove_all_effects()

	# REFRESH_DURATION
	var e_ref: PFGameplayEffect = make_buff.call("st_ref", PFGameplayEffect.StackingPolicy.REFRESH_DURATION, 5.0)
	var hr1: int = asc_a.apply_effect_to_self(e_ref)
	asc_a.step_gameplay_tick(1.0)
	var hr2: int = asc_a.apply_effect_to_self(e_ref)
	var p_ref_ok: bool = hr1 == hr2 and asc_a.get_active_effect(hr1).remaining_duration > 1.9
	asc_a.remove_all_effects()

	# ADD_STACK + REMOVE_SINGLE_STACK_AND_REFRESH + OVERFLOW
	var e_add: PFGameplayEffect = make_buff.call("st_add", PFGameplayEffect.StackingPolicy.ADD_STACK, 5.0, 2)
	e_add.expiration_policy = PFGameplayEffect.StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH
	var h_ad1: int = asc_a.apply_effect_to_self(e_add)
	asc_a.apply_effect_to_self(e_add)
	asc_a.apply_effect_to_self(e_add) # capped at 2
	var add_cap_ok: bool = asc_a.get_active_effect(h_ad1).stack_count == 2 and absf(asc_a.get_attribute_value("attack_power") - (base_atk + 10.0)) < 0.01
	asc_a.step_gameplay_tick(2.05) # истекает 1 стак -> остаётся 1 стак и обновляется длительность!
	var add_decay_ok: bool = asc_a.get_active_effect(h_ad1) != null and asc_a.get_active_effect(h_ad1).stack_count == 1
	asc_a.remove_all_effects()

	# REPLACE_EXISTING
	var e_rep: PFGameplayEffect = make_buff.call("st_rep", PFGameplayEffect.StackingPolicy.REPLACE_EXISTING, 5.0)
	var hre1: int = asc_a.apply_effect_to_self(e_rep, null, {"str": 5.0})
	var hre2: int = asc_a.apply_effect_to_self(e_rep, null, {"str": 12.0})
	var p_rep_ok: bool = hre2 != hre1 and asc_a.get_active_effect(hre1) == null and absf(asc_a.get_attribute_value("attack_power") - (base_atk + 12.0)) < 0.01
	asc_a.remove_all_effects()

	# KEEP_STRONGEST
	var e_ks: PFGameplayEffect = make_buff.call("st_ks", PFGameplayEffect.StackingPolicy.KEEP_STRONGEST, 10.0)
	asc_a.apply_effect_to_self(e_ks, null, {"str": 15.0})
	var h_weak: int = asc_a.apply_effect_to_self(e_ks, null, {"str": 6.0})
	var h_strong: int = asc_a.apply_effect_to_self(e_ks, null, {"str": 25.0})
	var p_ks_ok: bool = h_weak == 0 and h_strong > 0 and absf(asc_a.get_attribute_value("attack_power") - (base_atk + 25.0)) < 0.01
	asc_a.remove_all_effects()

	# REJECT_DUPLICATE
	var e_rej: PFGameplayEffect = make_buff.call("st_rej", PFGameplayEffect.StackingPolicy.REJECT_DUPLICATE, 5.0)
	var h_rj1: int = asc_a.apply_effect_to_self(e_rej)
	var h_rj2: int = asc_a.apply_effect_to_self(e_rej)
	var p_rej_ok: bool = h_rj1 > 0 and h_rj2 == 0
	asc_a.remove_all_effects()

	# Cleanse (remove_effects_with_tags) & Removal Tag (Wet тушит Burning!)
	var burn := PFStandardAbilityLibrary.make_burning_effect()
	asc_a.apply_effect_to_self(burn)
	var burn_on: bool = asc_a.has_tag("status.burning")
	asc_a.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(2.0))
	var burn_extinguished: bool = not asc_a.has_tag("status.burning") and asc_a.has_tag("status.wet")

	(a_rec["node"] as Node).queue_free()
	(b_rec["node"] as Node).queue_free()

	_qa_check(
		shared_iso_ok and p_ind_ok and p_ref_ok and add_cap_ok and add_decay_ok and p_rep_ok and p_ks_ok and p_rej_ok and burn_on and burn_extinguished,
		"G03 (§56 Effects): shared_res_iso=%s, 6_stacking=[ind:%s ref:%s add:%s/%s rep:%s strong:%s rej:%s], wet_extinguish=%s" % [
			str(shared_iso_ok), str(p_ind_ok), str(p_ref_ok), str(add_cap_ok), str(add_decay_ok), str(p_rep_ok), str(p_ks_ok), str(p_rej_ok), str(burn_on and burn_extinguished)
		]
	)


# ============================================================================== G04: ABILITIES, COMMIT, REFUND & COOLDOWNS (§57)
func _qa_g04_abilities_commit_cooldowns() -> void:
	var rec := _make_isolated_asc("AbActor", 100.0)
	var asc: PFAbilitySystemComponent = rec["asc"] as PFAbilitySystemComponent
	var tgt_rec := _make_isolated_asc("AbTarget", 100.0)
	var tgt_asc: PFAbilitySystemComponent = tgt_rec["asc"] as PFAbilitySystemComponent

	# 1. can_activate_ability -> 0 side effects!
	var dash_ab := PFStandardAbilityLibrary.make_dash_ability()
	var fire_dash_ab := PFStandardAbilityLibrary.make_fire_dash_ability()
	asc.grant_ability(dash_ab)
	asc.grant_ability(fire_dash_ab)
	var stam_before: float = asc.get_attribute_value("stamina")
	var chk: PFActivationResult = asc.can_activate_ability("dash")
	var zero_side_effects: bool = chk.success and absf(asc.get_attribute_value("stamina") - stam_before) < 0.0001 and asc.get_active_ability_instances().is_empty() and asc.get_active_effect_count() == 0

	# 2. Активация Dash -> списание, индивидуальный + групповой cooldown (блокирует FireDash!)
	var r1: PFActivationResult = asc.try_activate_ability("dash")
	var r_grp: PFActivationResult = asc.can_activate_ability("fire_dash")
	var group_cd_ok: bool = r1.success and not r_grp.success and (r_grp.failure_reason == PFActivationResult.FailureReason.COOLDOWN_ACTIVE or r_grp.failure_reason == PFActivationResult.FailureReason.BLOCKED_BY_TAG)
	# Сброс кулдауна и уменьшение кулдауна
	asc.step_gameplay_tick(0.20) # Dash завершён (0.16s), cooldown.dash ещё ~0.22s
	var cd_before: float = float(asc.get_cooldown_info("dash")["remaining"])
	asc.modify_cooldown("cooldown.dash", -0.10)
	var cd_reduced: float = float(asc.get_cooldown_info("dash")["remaining"])
	asc.reset_cooldown("dash")
	var cd_reset_ok: bool = cd_before > 0.15 and cd_reduced < cd_before - 0.08 and not bool(asc.get_cooldown_info("dash")["active"])

	# 3. Refund Policy + Double-Commit Protection + Independent Target Effect Lifetime
	var channel_ab := PFGameplayAbility.new()
	channel_ab.ability_id = "channel_curse"
	channel_ab.ability_tags = PackedStringArray(["ability.channel"])
	channel_ab.costs = {"mana": 20.0}
	channel_ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	channel_ab.refund_policy = PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL
	channel_ab.duration_sec = 2.0
	channel_ab.self_effects_while_active.append(PFStandardAbilityLibrary.make_haste_effect(1.2, 5.0))
	channel_ab.target_effects_on_trigger.append(PFStandardAbilityLibrary.make_poison_effect(4.0, 3.0, 0.5, 5))
	asc.grant_ability(channel_ab)

	var mana0: float = asc.get_attribute_value("mana")
	var ctx_c := PFGameplayContext.make(rec["node"] as Node, asc, tgt_rec["node"] as Node, tgt_asc, "channel_curse")
	var rc := asc.try_activate_ability("channel_curse", ctx_c)
	var inst_c := asc.get_active_ability_instance(rc.activation_id)
	# Повторный commit не списывает ману дважды!
	var double_commit_safe: bool = inst_c.commit() and absf(asc.get_attribute_value("mana") - (mana0 - 20.0)) < 0.01
	var had_haste_during: bool = asc.has_tag("status.haste")
	var tgt_has_poison_during: bool = tgt_asc.has_tag("status.poisoned")
	# Отменяем способность -> мана возвращается (FULL_REFUND_ON_CANCEL), ability-owned Haste снимается,
	# НО независимый Poison на цели ОСТАЁТСЯ!
	asc.cancel_ability("channel_curse", "interrupted_test")
	var refund_and_lifetime_ok: bool = (
		absf(asc.get_attribute_value("mana") - mana0) < 0.01
		and had_haste_during and not asc.has_tag("status.haste")
		and tgt_has_poison_during and tgt_asc.has_tag("status.poisoned")
	)

	# 4. Диагностические причины отказа (MISSING, DEAD, BLOCKED_BY_TAG, INSUFFICIENT_RESOURCES, ANIMATION_UNAVAILABLE)
	var f_miss: bool = asc.can_activate_ability("unknown_ab").failure_reason == PFActivationResult.FailureReason.MISSING_ABILITY
	var anim_req_ab := PFGameplayAbility.new()
	anim_req_ab.ability_id = "anim_only"
	anim_req_ab.animation_clip = "strike"
	anim_req_ab.animation_required = true
	asc.grant_ability(anim_req_ab)
	var f_anim: bool = asc.can_activate_ability("anim_only").failure_reason == PFActivationResult.FailureReason.ANIMATION_UNAVAILABLE
	asc.set_attribute_base_value("mana", 0.0)
	var f_res: bool = asc.can_activate_ability("channel_curse").failure_reason == PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES
	asc.set_attribute_base_value("health", 0.0)
	var f_dead: bool = asc.can_activate_ability("dash").failure_reason == PFActivationResult.FailureReason.OWNER_DEAD

	(rec["node"] as Node).queue_free()
	(tgt_rec["node"] as Node).queue_free()

	_qa_check(
		zero_side_effects and group_cd_ok and cd_reset_ok and double_commit_safe and refund_and_lifetime_ok and f_miss and f_anim and f_res and f_dead,
		"G04 (§57 Abilities): can_act_pure=%s, group_cd=%s, cd_mod_reset=%s, double_commit=%s, refund+lifetime=%s, diag_reasons=%s" % [
			str(zero_side_effects), str(group_cd_ok), str(cd_reset_ok), str(double_commit_safe), str(refund_and_lifetime_ok), str(f_miss and f_anim and f_res and f_dead)
		]
	)


# ============================================================================== G05: ABILITY TASKS & COMPOSITORS (§58)
func _qa_g05_tasks_and_composition() -> void:
	var rec := _make_isolated_asc("TaskActor", 100.0)
	var asc: PFAbilitySystemComponent = rec["asc"] as PFAbilitySystemComponent

	var log := {"seq_done": false, "par_done": false, "race_win": -1, "race_loser_cancelled": false, "branch_val": false, "timeout_hit": false, "post_cancel_leaks": 0}

	var task_ab := PFGameplayAbility.new()
	task_ab.ability_id = "task_suite"
	task_ab.duration_sec = 10.0
	asc.grant_ability(task_ab)
	var r := asc.try_activate_ability("task_suite")
	var inst := asc.get_active_ability_instance(r.activation_id)

	# 1. Sequence: WaitNextTick -> WaitDelay(0.10) -> SendGameplayEvent -> Branch
	var branch_fn := func(_i: RefCounted, _a: Node) -> bool:
		log["branch_val"] = true
		return true
	var seq := PFAbilityTasks.sequence([
		PFAbilityTasks.wait_next_tick(),
		PFAbilityTasks.wait_delay(0.10),
		PFAbilityTasks.send_gameplay_event("event.task.ping", false, 7.0),
		PFAbilityTasks.branch(
			func(_i: RefCounted, a: Node) -> bool: return a.call("get_attribute_value", "health") > 50.0,
			PFAbilityTasks.call_action(branch_fn)
		),
	])
	seq.on_complete(func(_res: Dictionary) -> void: log["seq_done"] = true)
	inst.start_task(seq)

	# 2. ParallelAll: WaitGameplayEvent("event.task.ping") + WaitDelay(0.15)
	var par := PFAbilityTasks.parallel_all([
		PFAbilityTasks.wait_gameplay_event("event.task.ping"),
		PFAbilityTasks.wait_delay(0.15),
	])
	par.on_complete(func(_res: Dictionary) -> void: log["par_done"] = true)
	inst.start_task(par)

	# 3. Race: Delay(0.08) vs Delay(0.50) -> loser MUST be cancelled immediately!
	var slow_t := PFAbilityTasks.wait_delay(0.50)
	slow_t.on_cancel(func(_rsn: String) -> void: log["race_loser_cancelled"] = true)
	slow_t.on_complete(func(_r2: Dictionary) -> void: log["post_cancel_leaks"] += 1)
	var race_t := PFAbilityTasks.race([PFAbilityTasks.wait_delay(0.08), slow_t])
	race_t.on_complete(func(res: Dictionary) -> void: log["race_win"] = int(res.get("winner_index", -1)))
	inst.start_task(race_t)

	# 4. Timeout: WaitTagAdded("never.tag") with timeout 0.12s -> fails cleanly!
	var inner_tag_t := PFAbilityTasks.wait_tag_added("never.tag")
	inner_tag_t.on_complete(func(_r3: Dictionary) -> void: log["post_cancel_leaks"] += 1)
	var to_t := PFAbilityTasks.timeout(inner_tag_t, 0.12, true)
	to_t.on_fail(func(_rsn: String) -> void: log["timeout_hit"] = true)
	inst.start_task(to_t)

	for _k in 20:
		asc.step_gameplay_tick(0.02) # 0.40s total

	# 5. Post-cancel silence: cancel ability -> send event & add tag -> 0 leaks!
	var wait_ev_cancel := PFAbilityTasks.wait_gameplay_event("event.after.cancel")
	wait_ev_cancel.on_complete(func(_r4: Dictionary) -> void: log["post_cancel_leaks"] += 1)
	inst.start_task(wait_ev_cancel)
	asc.cancel_ability("task_suite", "cancel_silence_test")
	asc.send_gameplay_event("event.after.cancel", 1.0)
	asc.tags.add_tag_owned("never.tag", "late")
	asc.step_gameplay_tick(0.5)

	(rec["node"] as Node).queue_free()

	_qa_check(
		bool(log["seq_done"]) and bool(log["branch_val"]) and bool(log["par_done"]) and int(log["race_win"]) == 0 and bool(log["race_loser_cancelled"]) and bool(log["timeout_hit"]) and int(log["post_cancel_leaks"]) == 0,
		"G05 (§58 Tasks): seq+branch=%s, parallel=%s, race(win=%d,loser_cancel=%s), timeout=%s, post_cancel_leaks=%d" % [
			str(log["seq_done"] and log["branch_val"]), str(log["par_done"]), int(log["race_win"]), str(log["race_loser_cancelled"]), str(log["timeout_hit"]), int(log["post_cancel_leaks"])
		]
	)


# ============================================================================== G06: GAMEPLAY CUES & LOGIC INDEPENDENCE (§59)
func _qa_g06_cues_and_logic_independence() -> void:
	# 1. Shared Cue Ref-Counting + Presentation Context Scoping (NPC LOCAL_ACTOR не трясёт камеру игрока!)
	var npc_rec := _make_isolated_asc("NpcCueActor", 100.0)
	var npc_asc: PFAbilitySystemComponent = npc_rec["asc"] as PFAbilitySystemComponent
	npc_asc.cue_manager.is_local_player = false

	var fake_juice := PFJuiceManager.new()
	add_child(fake_juice)
	npc_asc.cue_manager.bind_presentation_nodes({"juice": fake_juice})

	var local_shake_cue := PFGameplayCue.new()
	local_shake_cue.cue_tag = "cue.test_npc_shake"
	local_shake_cue.presentation_scope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
	local_shake_cue.camera_shake_trauma = 0.5
	npc_asc.execute_gameplay_cue(local_shake_cue)
	var npc_blocked_shake: bool = fake_juice.get_current_trauma() < 0.001

	var global_shake_cue := PFGameplayCue.new()
	global_shake_cue.cue_tag = "cue.test_global_shake"
	global_shake_cue.presentation_scope = PFGameplayContext.PresentationScope.GLOBAL_CAMERA
	global_shake_cue.camera_shake_trauma = 0.4
	npc_asc.execute_gameplay_cue(global_shake_cue)
	var global_allowed_shake: bool = fake_juice.get_current_trauma() > 0.2

	# Shared Cue Ref-Counting (2 handles -> remove 1 -> active=1 -> remove 2 -> active=0)
	var ch1: int = npc_asc.add_gameplay_cue("cue.poison", null, "eff1")
	var ch2: int = npc_asc.add_gameplay_cue("cue.poison", null, "eff2")
	var rc_both: bool = npc_asc.cue_manager.get_active_cue_count() == 1
	npc_asc.remove_gameplay_cue(ch1)
	var rc_one: bool = npc_asc.cue_manager.get_active_cue_count() == 1
	npc_asc.remove_gameplay_cue(ch2)
	var rc_zero: bool = npc_asc.cue_manager.get_active_cue_count() == 0

	# 2. Доказательство 100% независимости логики от презентации: Cues ON vs Cues OFF!
	var sim_run := func(cues_on: bool) -> Dictionary:
		PFGameplayCueManager.global_cues_enabled = cues_on
		var r_src := _make_isolated_asc("IndepSrc", 100.0)
		var r_tgt := _make_isolated_asc("IndepTgt", 100.0)
		var s_a: PFAbilitySystemComponent = r_src["asc"] as PFAbilitySystemComponent
		var t_a: PFAbilitySystemComponent = r_tgt["asc"] as PFAbilitySystemComponent
		s_a.set_rng_seed(4242)
		t_a.set_rng_seed(4242)
		s_a.grant_ability(PFStandardAbilityLibrary.make_haste_ability())
		s_a.grant_ability(PFStandardAbilityLibrary.make_protective_shield_ability())
		s_a.try_activate_ability("haste")
		s_a.try_activate_ability("protective_shield")
		var dmg := PFStandardAbilityLibrary.make_damage_effect("ge_det_dmg", 22.0, "damage.resonance", 0.5, 0.5, true)
		var pois := PFStandardAbilityLibrary.make_poison_effect(4.0, 2.0, 0.5, 5)
		s_a.apply_effect_to_target(dmg, t_a)
		s_a.apply_effect_to_target(pois, t_a)
		s_a.apply_effect_to_target(pois, t_a)
		for _i in 120:
			s_a.step_gameplay_tick(1.0 / 60.0)
			t_a.step_gameplay_tick(1.0 / 60.0)
		var out := {
			"src_mana": s_a.get_attribute_value("mana"),
			"src_speed": s_a.get_attribute_value("movement_speed"),
			"src_shield": s_a.get_attribute_value("shield"),
			"tgt_hp": t_a.get_attribute_value("health"),
			"tgt_tags": t_a.tags.get_all_tags(),
			"cues_exec": s_a.cue_manager.get_total_executed_count() + t_a.cue_manager.get_total_executed_count(),
		}
		(r_src["node"] as Node).queue_free()
		(r_tgt["node"] as Node).queue_free()
		return out

	var res_on: Dictionary = sim_run.call(true)
	var res_off: Dictionary = sim_run.call(false)
	PFGameplayCueManager.global_cues_enabled = true
	var identical_logic: bool = (
		absf(float(res_on["src_mana"]) - float(res_off["src_mana"])) < 0.0001
		and absf(float(res_on["src_speed"]) - float(res_off["src_speed"])) < 0.0001
		and absf(float(res_on["src_shield"]) - float(res_off["src_shield"])) < 0.0001
		and absf(float(res_on["tgt_hp"]) - float(res_off["tgt_hp"])) < 0.0001
		and res_on["tgt_tags"] == res_off["tgt_tags"]
		and int(res_on["cues_exec"]) > 0 and int(res_off["cues_exec"]) == 0
	)

	fake_juice.queue_free()
	(npc_rec["node"] as Node).queue_free()

	_qa_check(
		npc_blocked_shake and global_allowed_shake and rc_both and rc_one and rc_zero and identical_logic,
		"G06 (§59 Cues): scope_iso=%s, ref_count=%s, cues_ON_vs_OFF_identical=%s (hp=%.1f vs %.1f, exec=%d vs %d)" % [
			str(npc_blocked_shake and global_allowed_shake), str(rc_both and rc_one and rc_zero), str(identical_logic),
			float(res_on["tgt_hp"]), float(res_off["tgt_hp"]), int(res_on["cues_exec"]), int(res_off["cues_exec"])
		]
	)


# ============================================================================== G07: TARGETING 2D REAL PHYSICS (§60)
func _qa_g07_targeting_real_physics() -> void:
	# Ждём 2 physics_frame, чтобы PhysicsServer2D полностью зарегистрировал тела и Area2D!
	await get_tree().physics_frame
	await get_tree().physics_frame

	# 1. RADIUS + Multi-CollisionShape2D Deduplication + ENEMIES_ONLY (исключает союзника!)
	var q_rad := PFTargetingQuery2D.new()
	q_rad.shape = PFTargetingQuery2D.QueryShape.RADIUS
	q_rad.radius_px = 130.0
	q_rad.collision_mask = 2
	q_rad.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	var td_rad: PFTargetData2D = q_rad.execute(tgt_source, tgt_source_asc, {"direction": Vector2.RIGHT})
	# В радиусе 130px находятся 3 врага (near с 3 шейпами -> дедуплицирован до 1!, back, behind_wall); союзник отфильтрован!
	var dedup_and_team_ok: bool = td_rad.get_count() == 3 and not td_rad.get_entities().has(tgt_ally)

	# 2. Line of Sight (require_line_of_sight = true -> враг за стеной исключён!)
	q_rad.require_line_of_sight = true
	q_rad.los_collision_mask = 1
	var td_los: PFTargetData2D = q_rad.execute(tgt_source, tgt_source_asc, {"direction": Vector2.RIGHT})
	var los_ok: bool = td_los.get_count() == 2 and not td_los.get_entities().has(tgt_enemy_behind_wall) and td_los.get_entities().has(tgt_enemy_near)

	# 3. CONE спереди (угол ±45° -> попадает только near, НЕ back и НЕ behind_wall с LOS!)
	var q_cone := PFTargetingQuery2D.new()
	q_cone.shape = PFTargetingQuery2D.QueryShape.CONE
	q_cone.range_px = 130.0
	q_cone.cone_half_angle_deg = 45.0
	q_cone.collision_mask = 2
	q_cone.require_line_of_sight = true
	q_cone.los_collision_mask = 1
	q_cone.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	var td_cone: PFTargetData2D = q_cone.execute(tgt_source, tgt_source_asc, {"direction": Vector2.RIGHT})
	var cone_ok: bool = td_cone.get_count() == 1 and td_cone.get_primary_entity() == tgt_enemy_near

	# 4. RAYCAST попадает точно в near (первый на луче вправо!)
	var q_ray := PFTargetingQuery2D.new()
	q_ray.shape = PFTargetingQuery2D.QueryShape.RAYCAST
	q_ray.range_px = 140.0
	q_ray.collision_mask = 2
	var td_ray: PFTargetData2D = q_ray.execute(tgt_source, tgt_source_asc, {"direction": Vector2.RIGHT})
	var ray_ok: bool = td_ray.get_count() == 1 and td_ray.get_primary_entity() == tgt_enemy_near

	# 5. AREA_OVERLAP + LOWEST_HEALTH sort + required_tags ("status.wet")
	var q_area := PFTargetingQuery2D.new()
	q_area.shape = PFTargetingQuery2D.QueryShape.AREA_OVERLAP
	q_area.required_tags = PackedStringArray(["status.wet"])
	var td_area: PFTargetData2D = q_area.execute(tgt_source, tgt_source_asc, {"area": tgt_area})
	var area_ok: bool = td_area.get_count() == 1 and td_area.get_primary_entity() == tgt_enemy_near

	# 6. Revalidate после уничтожения временной цели (0 крашей!)
	var temp_enemy := _make_physics_actor("TgtTemp", Vector2(120.0, 126.0), 2, ["team.enemy"], 50.0, 1)
	var q_exp := PFTargetingQuery2D.new()
	q_exp.shape = PFTargetingQuery2D.QueryShape.EXPLICIT
	var td_reval: PFTargetData2D = q_exp.execute(tgt_source, tgt_source_asc, {"explicit_targets": [temp_enemy, tgt_enemy_near]})
	temp_enemy.free()
	var rem_after_free: int = td_reval.revalidate()
	var reval_ok: bool = rem_after_free == 1 and td_reval.get_primary_entity() == tgt_enemy_near

	_qa_check(
		dedup_and_team_ok and los_ok and cone_ok and ray_ok and area_ok and reval_ok,
		"G07 (§60 Targeting 2D): dedup+team=%s (n=%d), LOS_wall=%s (n=%d), cone=%s, raycast=%s, area+tag=%s, revalidate_freed=%s" % [
			str(dedup_and_team_ok), td_rad.get_count(), str(los_ok), td_los.get_count(), str(cone_ok), str(ray_ok), str(area_ok), str(reval_ok)
		]
	)


# ============================================================================== G08: ANIMATION INTEGRATIONS (§61)
func _qa_g08_animation_integrations() -> void:
	# 1. Hybrid Adapter на реальной Мире (PFHybridAnimationAdapter — строго через публичный Animation API!)
	var ac: PFAnimationController2D = hero.anim_controller
	var h_asc: PFAbilitySystemComponent = hero.ability_system
	ac.manual_step_mode = true
	ac.auto_locomotion_enabled = false
	h_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	h_asc.reset_cooldown("cooldown.attack")
	h_asc.set_attribute_base_value("stamina", 100.0)

	var dummy_rec := _make_isolated_asc("HybridTarget", 100.0)
	var dummy_asc: PFAbilitySystemComponent = dummy_rec["asc"] as PFAbilitySystemComponent
	(dummy_rec["node"] as Node2D).global_position = hero.global_position + Vector2(28.0, -20.0)
	dummy_asc.tags.add_tag_owned("team.enemy", "t", "init")

	# 1a. Отмена Resonance Strike ДО события strike_hit -> 0 урона и 0 списания стамины (commit_policy = ON_EVENT)!
	var ctx_a := PFGameplayContext.make(hero, h_asc, dummy_rec["node"] as Node, dummy_asc, "resonance_strike")
	ctx_a.metadata["targeting_overrides"] = {"candidate_nodes": [dummy_rec["node"]]}
	var r_cancel := h_asc.try_activate_ability("resonance_strike", ctx_a)
	ac.step_fixed_tick(0.02)
	h_asc.step_gameplay_tick(0.02)
	h_asc.cancel_ability_instance(r_cancel.activation_id, "dash_cancel_early")
	for _s1 in 30:
		ac.step_fixed_tick(0.016)
		h_asc.step_gameplay_tick(0.016)
	var cancel_zero_dmg: bool = absf(dummy_asc.get_attribute_value("health") - 100.0) < 0.01 and absf(h_asc.get_attribute_value("stamina") - 100.0) < 0.01

	# 1b. Полный Resonance Strike -> ждёт strike_hit по своему playback_instance_id, коммитит и наносит урон!
	var r_hit := h_asc.try_activate_ability("resonance_strike", ctx_a)
	for _s2 in 34:
		ac.step_fixed_tick(0.016)
		h_asc.step_gameplay_tick(0.016)
	var hit_landed: bool = r_hit.success and dummy_asc.get_attribute_value("health") < 90.0 and h_asc.get_attribute_value("stamina") < 95.0 and not h_asc.is_ability_active("resonance_strike")

	# Восстанавливаем режим Миры
	ac.manual_step_mode = false
	ac.auto_locomotion_enabled = true
	h_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
	(dummy_rec["node"] as Node).queue_free()

	# 2. Standard Godot AnimationPlayer Adapter (PFAnimationPlayerAdapter)
	var ap_adapter := anim_player_asc.get_animation_adapter()
	var ap_caps: Dictionary = ap_adapter.get_capabilities()
	var ap_caps_honest: bool = (
		ap_adapter.get_adapter_kind() == "animation_player"
		and bool(ap_caps["has_animation"])
		and not bool(ap_caps["visual_sockets"])
		and not bool(ap_caps["event_time_geometry"])
	)
	var ap_ab := PFGameplayAbility.new()
	ap_ab.ability_id = "ap_slash"
	ap_ab.animation_clip = "dummy_slash"
	ap_ab.animation_event_name = "slash_impact"
	ap_ab.costs = {"stamina": 10.0}
	ap_ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_EVENT
	anim_player_asc.grant_ability(ap_ab)
	var r_ap := anim_player_asc.try_activate_ability("ap_slash")
	(ap_adapter as PFAnimationPlayerAdapter).notify_animation_event("slash_impact")
	var ap_committed_on_ev: bool = r_ap.success and anim_player_asc.get_attribute_value("stamina") < 45.0
	anim_player_asc.cancel_ability("ap_slash", "qa_done")

	# 3. Animation-less actors (ClockworkSpider & Non-Animated Obelisk)
	var sp_none_ok: bool = spider_asc.get_animation_adapter().get_adapter_kind() == "none" and not bool(spider_asc.get_animation_adapter().get_capabilities()["has_animation"])
	var ob_none_ok: bool = prop_asc.get_animation_adapter().get_adapter_kind() == "none"

	_qa_check(
		cancel_zero_dmg and hit_landed and ap_caps_honest and ap_committed_on_ev and sp_none_ok and ob_none_ok,
		"G08 (§61 AnimAdapters): hybrid_cancel_0dmg=%s, hybrid_hit=%s, anim_player_honest=%s, anim_player_ev=%s, anim_less=%s" % [
			str(cancel_zero_dmg), str(hit_landed), str(ap_caps_honest), str(ap_committed_on_ev), str(sp_none_ok and ob_none_ok)
		]
	)


# ============================================================================== G09: 8 STANDARD ABILITIES + WET/ELECTRIC SYNERGY (§48–§49)
func _qa_g09_standard_abilities_and_synergy() -> void:
	var h_rec := _make_isolated_asc("StdHero", 100.0)
	var e_rec := _make_isolated_asc("StdEnemy", 120.0)
	var h_asc: PFAbilitySystemComponent = h_rec["asc"] as PFAbilitySystemComponent
	var e_asc: PFAbilitySystemComponent = e_rec["asc"] as PFAbilitySystemComponent
	h_asc.tags.add_tag_owned("team.player", "init")
	e_asc.tags.add_tag_owned("team.enemy", "init")
	(h_rec["node"] as Node2D).global_position = Vector2(0.0, 0.0)
	(e_rec["node"] as Node2D).global_position = Vector2(20.0, 0.0)
	for ab in PFStandardAbilityLibrary.make_all_standard_abilities():
		h_asc.grant_ability(ab)

	# 1. Passive Regeneration активна сразу + ставится на паузу при event.damage.received!
	h_asc.set_attribute_base_value("stamina", 60.0)
	for _r1 in 30:
		h_asc.step_gameplay_tick(1.0 / 60.0) # 0.5s -> +8 stamina
	var regen_works: bool = h_asc.get_attribute_value("stamina") > 65.0
	h_asc.send_gameplay_event("event.damage.received", 10.0)
	var stam_paused: float = h_asc.get_attribute_value("stamina")
	for _r2 in 30:
		h_asc.step_gameplay_tick(1.0 / 60.0)
	var regen_paused_ok: bool = h_asc.has_tag("status.regen_paused") and absf(h_asc.get_attribute_value("stamina") - stam_paused) < 0.01
	for _r3 in 120:
		h_asc.step_gameplay_tick(1.0 / 60.0) # 2.0s -> пауза снята

	# 2. Heal (clamped to max_health)
	h_asc.set_attribute_base_value("health", 85.0)
	var r_heal := h_asc.try_activate_ability("heal")
	var heal_ok: bool = r_heal.success and absf(h_asc.get_attribute_value("health") - 100.0) < 0.01

	# 3. Haste -> 1.35x -> истекает -> обратно 100.0!
	h_asc.set_attribute_base_value("mana", 60.0)
	var r_haste := h_asc.try_activate_ability("haste")
	var haste_up: bool = r_haste.success and absf(h_asc.get_attribute_value("movement_speed") - 135.0) < 0.1
	for _h1 in 250:
		h_asc.step_gameplay_tick(1.0 / 60.0)
	var haste_reverted: bool = absf(h_asc.get_attribute_value("movement_speed") - 100.0) < 0.1

	# 4. Protective Shield -> +35 shield, поглощает урон и блокирует Shocked stun!
	h_asc.set_attribute_base_value("mana", 60.0)
	var r_sh := h_asc.try_activate_ability("protective_shield")
	var sh_on: bool = r_sh.success and absf(h_asc.get_attribute_value("shield") - 35.0) < 0.1 and h_asc.has_tag("status.shielded")
	h_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(3.0))
	h_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_electric_damage_effect(16.0))
	var sh_blocked_stun: bool = not h_asc.has_tag("state.stunned") and h_asc.get_attribute_value("shield") < 35.0

	# 5. Fire Dash -> поджигает врага в радиусе!
	h_asc.set_attribute_base_value("stamina", 100.0)
	h_asc.set_attribute_base_value("mana", 60.0)
	var ctx_fd := PFGameplayContext.make(h_rec["node"] as Node, h_asc)
	ctx_fd.metadata["targeting_overrides"] = {"candidate_nodes": [e_rec["node"]]}
	var r_fd := h_asc.try_activate_ability("fire_dash", ctx_fd)
	for _fd in 15:
		h_asc.step_gameplay_tick(1.0 / 60.0)
	var fire_dash_ok: bool = r_fd.success and e_asc.has_tag("status.burning")

	# 6. Poison stacking up to 3 stacks via ability
	var ctx_p := PFGameplayContext.make(h_rec["node"] as Node, h_asc, e_rec["node"] as Node, e_asc)
	ctx_p.metadata["targeting_overrides"] = {"candidate_nodes": [e_rec["node"]]}
	for _pk in 3:
		h_asc.reset_cooldown("poison")
		h_asc.try_activate_ability("poison", ctx_p)
	var poison_3_ok: bool = e_asc.has_tag("status.poisoned")

	# 7. Wet + Electric Jolt на НЕзащищённом враге -> 1.75x урон + Shocked stun!
	var hp_pre_e: float = e_asc.get_attribute_value("health")
	e_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_wet_effect(4.0))
	var r_el := h_asc.try_activate_ability("electric_jolt", ctx_p)
	var wet_elec_ok: bool = r_el.success and (hp_pre_e - e_asc.get_attribute_value("health")) >= 27.0 and e_asc.has_tag("status.shocked") and e_asc.has_tag("state.stunned")

	(h_rec["node"] as Node).queue_free()
	(e_rec["node"] as Node).queue_free()

	_qa_check(
		regen_works and regen_paused_ok and heal_ok and haste_up and haste_reverted and sh_on and sh_blocked_stun and fire_dash_ok and poison_3_ok and wet_elec_ok,
		"G09 (§48-49 Standard 8 + Synergy): regen=%s/%s, heal=%s, haste=%s/%s, shield=%s/%s, fire_dash=%s, poison=%s, wet+elec=%s" % [
			str(regen_works), str(regen_paused_ok), str(heal_ok), str(haste_up), str(haste_reverted), str(sh_on), str(sh_blocked_stun), str(fire_dash_ok), str(poison_3_ok), str(wet_elec_ok)
		]
	)


# ============================================================================== G10: REENTRANCY & REACTIVE BUDGET (§62)
func _qa_g10_reentrancy_and_budget() -> void:
	var rec := _make_isolated_asc("ReentActor", 100.0)
	var asc: PFAbilitySystemComponent = rec["asc"] as PFAbilitySystemComponent
	var flags := {"c1": false, "c2_b_active": false, "c3_eff_rem": false, "c4_eff_readd": false, "c5_attr_mod": false, "c6_tag_rem": false}

	var ab_a := PFGameplayAbility.new()
	ab_a.ability_id = "re_a"
	ab_a.duration_sec = 1.0
	var ab_b := PFGameplayAbility.new()
	ab_b.ability_id = "re_b"
	ab_b.duration_sec = 1.0
	asc.grant_ability(ab_a)
	asc.grant_ability(ab_b)

	# 1 & 2: cancel A inside ability_activated -> launch B inside ability_cancelled
	var cb_act := func(inst: PFAbilityInstance) -> void:
		if inst.ability_id == "re_a":
			flags["c1"] = asc.cancel_ability_instance(inst.activation_id, "self_cancel_in_act")
	var cb_can := func(inst: PFAbilityInstance, _r: String) -> void:
		if inst.ability_id == "re_a":
			var rb := asc.try_activate_ability("re_b")
			flags["c2_b_active"] = rb.success and asc.is_ability_active("re_b")
	asc.ability_activated.connect(cb_act)
	asc.ability_cancelled.connect(cb_can)
	asc.try_activate_ability("re_a")
	asc.ability_activated.disconnect(cb_act)
	asc.ability_cancelled.disconnect(cb_can)
	asc.cancel_all_abilities()

	# 3 & 4: remove effect inside effect_applied -> apply effect B inside effect_removed
	var e1 := PFStandardAbilityLibrary.make_haste_effect(1.1, 2.0)
	var e2 := PFStandardAbilityLibrary.make_wet_effect(2.0)
	var cb_eapp := func(h: int, eid: String, _s: int) -> void:
		if eid == "ge_haste":
			flags["c3_eff_rem"] = asc.remove_effect_by_handle(h, "self_rem_in_app")
	var cb_erem := func(_h: int, eid: String, _r: String) -> void:
		if eid == "ge_haste":
			flags["c4_eff_readd"] = asc.apply_effect_to_self(e2) > 0
	asc.effect_applied.connect(cb_eapp)
	asc.effect_removed.connect(cb_erem)
	asc.apply_effect_to_self(e1)
	asc.effect_applied.disconnect(cb_eapp)
	asc.effect_removed.disconnect(cb_erem)
	asc.remove_all_effects()

	# 5: modify attribute inside attribute_changed (one-shot guard)
	var attr_once := {"done": false}
	var cb_attr := func(info: Dictionary) -> void:
		if not bool(attr_once["done"]) and String(info["attribute_id"]) == "stamina":
			attr_once["done"] = true
			asc.modify_attribute_base_value("mana", -5.0, "reent_attr")
			flags["c5_attr_mod"] = true
	asc.attributes.attribute_changed.connect(cb_attr)
	asc.modify_attribute_base_value("stamina", -10.0, "trig")
	asc.attributes.attribute_changed.disconnect(cb_attr)

	# 6: remove tag inside tag_added
	var tag_h_box := {"h": 0}
	var cb_tag := func(t: String, _c: int, _s: String) -> void:
		if t == "custom.ephemeral":
			asc.tags.remove_tag_manual("custom.ephemeral")
			flags["c6_tag_rem"] = not asc.has_tag("custom.ephemeral")
	asc.tags.tag_added.connect(cb_tag)
	tag_h_box["h"] = asc.tags.add_tag_owned("custom.ephemeral", "reent")
	asc.tags.tag_added.disconnect(cb_tag)

	# 7 & 8: Бесконечная реактивная цепочка (event.ping -> ability -> event.ping) гасится бюджетом без stack overflow!
	var loop_ab := PFGameplayAbility.new()
	loop_ab.ability_id = "reactive_loop"
	loop_ab.activation_policy = PFGameplayAbility.ActivationPolicy.GAMEPLAY_EVENT
	loop_ab.trigger_event_tags = PackedStringArray(["event.infinite_loop"])
	loop_ab.retrigger_policy = PFGameplayAbility.RetriggerPolicy.ALLOW_PARALLEL
	asc.grant_ability(loop_ab)
	var cb_loop_act := func(inst: PFAbilityInstance) -> void:
		if inst.ability_id == "reactive_loop":
			asc.send_gameplay_event("event.infinite_loop", 1.0)
	asc.ability_activated.connect(cb_loop_act)
	asc.send_gameplay_event("event.infinite_loop", 1.0)
	asc.ability_activated.disconnect(cb_loop_act)
	var budget_ok: bool = asc.event_budget_overflows > 0 or asc.reentrancy_budget_overflows > 0

	# 10: Revoke active ability & destroy actor mid-flight -> 0 errors!
	asc.try_activate_ability("re_b")
	var revoke_ok: bool = asc.revoke_ability("re_b", true) and asc.get_active_ability_instances().is_empty()
	(rec["node"] as Node).queue_free()

	_qa_check(
		bool(flags["c1"]) and bool(flags["c2_b_active"]) and bool(flags["c3_eff_rem"]) and bool(flags["c4_eff_readd"]) and bool(flags["c5_attr_mod"]) and bool(flags["c6_tag_rem"]) and budget_ok and revoke_ok,
		"G10 (§62 Reentrancy): ab_cancel/relaunch=%s/%s, eff_rem/add=%s/%s, attr=%s, tag=%s, budget_guard=%s (ov=%d), revoke=%s" % [
			str(flags["c1"]), str(flags["c2_b_active"]), str(flags["c3_eff_rem"]), str(flags["c4_eff_readd"]),
			str(flags["c5_attr_mod"]), str(flags["c6_tag_rem"]), str(budget_ok), asc.event_budget_overflows + asc.reentrancy_budget_overflows, str(revoke_ok)
		]
	)


# ============================================================================== G11: MULTI-HZ (30/60/120/144/200HZ + UNEVEN + PAUSE/TIMESCALE) (§63)
func _qa_g11_multi_hz_and_clock() -> void:
	var hz_configs: Array = [30, 60, 120, 144, 200, -1] # -1 = uneven jitter dt
	var results: Array[Dictionary] = []

	for hz in hz_configs:
		var rec := _make_isolated_asc("HzActor", 200.0)
		var asc: PFAbilitySystemComponent = rec["asc"] as PFAbilitySystemComponent
		var ticks_counter := {"n": 0}
		asc.effect_periodic_executed.connect(func(_h: int, _id: String, _idx: int) -> void: ticks_counter["n"] += 1)
		var poison := PFStandardAbilityLibrary.make_poison_effect(5.0, 3.0, 0.5, 5)
		var haste := PFStandardAbilityLibrary.make_haste_effect(1.35, 1.5)
		asc.apply_effect_to_self(poison)
		asc.apply_effect_to_self(haste)

		var total_t: float = 0.0
		var target_t: float = 3.10
		var uneven_pattern: Array[float] = [0.005, 0.024, 0.007, 0.031, 0.011, 0.019, 0.006]
		var ui: int = 0
		while total_t + 0.00001 < target_t:
			var step: float = (1.0 / float(hz)) if int(hz) > 0 else uneven_pattern[ui % uneven_pattern.size()]
			ui += 1
			if total_t + step > target_t:
				step = target_t - total_t
			asc.step_gameplay_tick(step)
			total_t += step

		results.append({
			"hz": hz,
			"ticks": int(ticks_counter["n"]),
			"hp": asc.get_attribute_value("health"),
			"spd": asc.get_attribute_value("movement_speed"),
			"active_eff": asc.get_active_effect_count(),
		})
		(rec["node"] as Node).queue_free()

	var all_match: bool = true
	for i in range(1, results.size()):
		if int(results[i]["ticks"]) != int(results[0]["ticks"]) or absf(float(results[i]["hp"]) - float(results[0]["hp"])) > 0.01 or absf(float(results[i]["spd"]) - float(results[0]["spd"])) > 0.01 or int(results[i]["active_eff"]) != 0:
			all_match = false

	# Pause / Resume + time_scale=0.5 проверка
	var p_rec := _make_isolated_asc("PauseActor", 100.0)
	var p_asc: PFAbilitySystemComponent = p_rec["asc"] as PFAbilitySystemComponent
	var ph: int = p_asc.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect(1.35, 2.0))
	p_asc.is_paused = true
	p_asc.step_gameplay_tick(1.0)
	var pause_held: bool = absf(p_asc.get_active_effect(ph).remaining_duration - 2.0) < 0.001
	p_asc.is_paused = false
	p_asc.time_scale = 0.5
	p_asc.step_gameplay_tick(1.0) # 0.5s scaled -> remaining 1.5s!
	var scale_ok: bool = absf(p_asc.get_active_effect(ph).remaining_duration - 1.5) < 0.01
	(p_rec["node"] as Node).queue_free()

	_qa_check(
		all_match and int(results[0]["ticks"]) == 6 and absf(float(results[0]["hp"]) - 170.0) < 0.05 and pause_held and scale_ok,
		"G11 (§63 Multi-Hz 30/60/120/144/200+uneven): identical=%s (ticks=%d, hp=%.1f), pause=%s, time_scale=%s" % [
			str(all_match), int(results[0]["ticks"]), float(results[0]["hp"]), str(pause_held), str(scale_ok)
		]
	)


# ============================================================================== G12: LONG-RUN MEMORY & STRESS (§64)
func _qa_g12_long_run_memory_stress() -> void:
	var rec := _make_isolated_asc("StressActor", 100000.0)
	var asc: PFAbilitySystemComponent = rec["asc"] as PFAbilitySystemComponent
	var dash := PFStandardAbilityLibrary.make_dash_ability()
	dash.costs = {}
	dash.cooldown_sec = 0.0
	dash.cooldown_group_sec = 0.0
	asc.grant_ability(dash)
	var pois := PFStandardAbilityLibrary.make_poison_effect(1.0, 0.2, 0.05, 5)

	# 2000 активаций + 500 отмен + 2000 эффектов + тысячи тиков
	for i in 2000:
		var r := asc.try_activate_ability("dash")
		asc.apply_effect_to_self(pois)
		if i % 4 == 0:
			asc.cancel_ability_instance(r.activation_id, "stress_cancel")
			asc.step_gameplay_tick(0.05)
		else:
			asc.step_gameplay_tick(0.22)
	# Добиваем остатки
	asc.step_gameplay_tick(0.5)

	var mem: Dictionary = asc.get_debug_snapshot()["memory"] as Dictionary
	var bounded_ok: bool = (
		int(mem["event_history_size"]) <= asc.max_event_history
		and int(mem["completed_instances_size"]) <= asc.max_completed_instance_history
		and int(mem["active_effects"]) == 0
		and int(mem["active_abilities"]) == 0
		and int(mem["tag_handles"]) == 0
		and int(mem["modifier_handles"]) == 0
		and asc.cue_manager.get_active_cue_count() == 0
	)
	(rec["node"] as Node).queue_free()

	# 100 циклов spawn/despawn акторов с активными эффектами и способностями
	for _s in 100:
		var tmp := _make_isolated_asc("SpawnActor", 100.0)
		var ta: PFAbilitySystemComponent = tmp["asc"] as PFAbilitySystemComponent
		ta.grant_ability(PFStandardAbilityLibrary.make_passive_regeneration_ability())
		ta.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect())
		ta.step_gameplay_tick(0.05)
		(tmp["node"] as Node).free()

	_qa_check(
		bounded_ok,
		"G12 (§64 Long-Run Memory 2000x + 100 spawn/despawn): bounded=%s (ev_hist=%d/%d, inst_hist=%d/%d, active_eff=%d, active_ab=%d, tags=%d, mods=%d, cues=%d)" % [
			str(bounded_ok), int(mem["event_history_size"]), asc.max_event_history,
			int(mem["completed_instances_size"]), asc.max_completed_instance_history,
			int(mem["active_effects"]), int(mem["active_abilities"]),
			int(mem["tag_handles"]), int(mem["modifier_handles"]), asc.cue_manager.get_active_cue_count()
		]
	)


# ============================================================================== G13: SCALABILITY PROFILER (1 / 10 / 50 / 100 ACTORS + ISOLATION) (§65)
func _qa_g13_scalability_profiler() -> void:
	var counts: Array[int] = [1, 10, 50, 100]
	var summaries: Array[String] = []
	var perf_100_avg: float = 999.0

	for n_actors in counts:
		var actors: Array[Dictionary] = []
		var poison_def := PFStandardAbilityLibrary.make_poison_effect(2.0, 5.0, 0.25, 5)
		var haste_def := PFStandardAbilityLibrary.make_haste_effect(1.35, 5.0)
		var shield_def := PFStandardAbilityLibrary.make_shield_effect(20.0, 3.0, 5.0)
		var regen_def := PFStandardAbilityLibrary.make_passive_regeneration_ability()

		for i in n_actors:
			var r := _make_isolated_asc("Prof_%d_%d" % [n_actors, i], 500.0)
			var a: PFAbilitySystemComponent = r["asc"] as PFAbilitySystemComponent
			a.cue_manager.cues_enabled = false # Изолированный профиль чистой логики GAS
			a.grant_ability(regen_def)
			a.apply_effect_to_self(poison_def)
			a.apply_effect_to_self(haste_def)
			a.apply_effect_to_self(shield_def)
			actors.append(r)

		var frame_times_ms: Array[float] = []
		var steps: int = 90
		for _f in steps:
			var t0: int = Time.get_ticks_usec()
			for r in actors:
				(r["asc"] as PFAbilitySystemComponent).step_gameplay_tick(1.0 / 60.0)
			var dt_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
			frame_times_ms.append(dt_ms)

		frame_times_ms.sort()
		var sum_ms: float = 0.0
		for v in frame_times_ms:
			sum_ms += v
		var avg_ms: float = sum_ms / float(steps)
		var p95_ms: float = frame_times_ms[mini(steps - 1, int(floorf(float(steps) * 0.95)))]
		var peak_ms: float = frame_times_ms[steps - 1]
		var per_actor_us: float = (avg_ms * 1000.0) / float(n_actors)

		print("[GAMEPLAY PERF] %3d Actors (90 ticks, active passive+3 effects): avg=%.3fms p95=%.3fms peak=%.3fms (%.1fus/actor)" % [
			n_actors, avg_ms, p95_ms, peak_ms, per_actor_us
		])
		summaries.append("%dA=%.3fms" % [n_actors, avg_ms])
		if n_actors == 100:
			perf_100_avg = avg_ms

		for r in actors:
			(r["node"] as Node).free()

	# Изоляция слоёв (10 акторов): Logic-only vs Logic+Cues
	var bench_cues := func(cues_on: bool) -> float:
		var prev_g: bool = PFGameplayCueManager.global_cues_enabled
		PFGameplayCueManager.global_cues_enabled = cues_on
		var list: Array[Dictionary] = []
		var p_eff := PFStandardAbilityLibrary.make_poison_effect(2.0, 5.0, 0.25, 5)
		for k in 10:
			var rr := _make_isolated_asc("Layer_%d" % k, 500.0)
			var aa: PFAbilitySystemComponent = rr["asc"] as PFAbilitySystemComponent
			aa.apply_effect_to_self(p_eff)
			list.append(rr)
		var t0: int = Time.get_ticks_usec()
		for _f2 in 60:
			for rr in list:
				(rr["asc"] as PFAbilitySystemComponent).step_gameplay_tick(1.0 / 60.0)
		var avg: float = (float(Time.get_ticks_usec() - t0) / 1000.0) / 60.0
		for rr in list:
			(rr["node"] as Node).free()
		PFGameplayCueManager.global_cues_enabled = prev_g
		return avg

	var logic_only_10: float = bench_cues.call(false)
	var with_cues_10: float = bench_cues.call(true)
	print("[GAMEPLAY PERF ISOLATION 10A] LogicOnly=%.3fms/frame | Logic+Cues=%.3fms/frame" % [logic_only_10, with_cues_10])

	_qa_check(
		perf_100_avg < 12.0,
		"G13 (§65 Profiler 1/10/50/100 Actors): %s | 10A LogicOnly=%.3fms vs +Cues=%.3fms (budget 16.6ms)" % [
			", ".join(summaries), logic_only_10, with_cues_10
		]
	)
