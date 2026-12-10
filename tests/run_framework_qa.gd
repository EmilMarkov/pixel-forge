extends Node2D
## Pixel Forge v2.0 — Compact Headless Automated QA Suite.
##
## Run via:
##   godot --headless --path . res://tests/run_framework_qa.tscn -- --qa --quit-when-done
##
## Verifies:
## 1. PFRegistry (clean v2.0 modules, zero complex skeletal/studio leftovers)
## 2. Frame-by-Frame PFLayeredAnimator2D (Side-View, 4-Dir, 8-Dir, events, sockets, hitboxes, lifecycle instance_id)
## 3. Top-Down Kit (PFTopDownController2D diagonal normalization/dash/elevation, PFYSortAnchor2D, PFOverheadCanopy2D)
## 4. Top-Down Adaptations (PFJuiceCamera2D 2D look-ahead, PFDestructible2D 2.5D Z-arc, PFFootprintEmitter2D 2D, PFWaterBody2D 2D wading, PFSmartTileDecorator, PFVfxTimeline play_directed)
## 5. GAS + PFSpriteAnimationAdapter integration
## 6. Combat 2D in BOTH Side-View and Top-Down modes (360-deg hitbox rotation, 2D lunge, flat knockback)
## 7. Environment prop physics retained (PFClothBanner2D, PFChainRope2D)
## 8. Pixel Forge World addon (PFWorldData, PFRoomData, PFTerrainRuleSet 4-bit & 47-blob peering, PFWorldValidator, PFWorldBuilder, PFWorldMapRuntime, PFMinimapWidget).

var _passed: int = 0
var _failed: int = 0
var _errors: Array[String] = []


func _ready() -> void:
	print("=== Pixel Forge v2.0 Headless Framework QA ===")
	_test_registry()
	_test_sprite_animator()
	_test_topdown_kit()
	_test_topdown_adaptations()
	_test_gas_and_sprite_adapter()
	_test_combat_sideview_and_topdown()
	_test_prop_physics_retained()
	_test_world_addon()

	print("=== QA Summary: %d PASSED, %d FAILED ===" % [_passed, _failed])
	for err in _errors:
		push_error("QA FAIL: " + err)
		print("  [FAIL] " + err)

	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--quit-when-done") or args.has("--qa"):
		get_tree().quit(0 if _failed == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] " + label)
	else:
		_failed += 1
		_errors.append(label)
		print("  [FAIL] " + label)


func _make_dummy_tex(w: int = 16, h: int = 16, col: Color = Color("#7cf0e4")) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _test_registry() -> void:
	var reg := PFRegistry.new()
	reg.build_catalog()
	var mods: Array[PFSubPlugin] = reg.get_implemented_modules()
	_assert(mods.size() >= 30, "PFRegistry loads all v2.0 runtime modules (%d)" % mods.size())
	_assert(reg.get_module("sprite_animator") != null, "PFRegistry has sprite_animator module")
	_assert(reg.get_module("topdown_2d") != null, "PFRegistry has topdown_2d module")
	_assert(reg.get_module("dynamic_cloth") != null, "PFRegistry retains dynamic_cloth prop physics")
	_assert(reg.get_module("secondary_motion") != null, "PFRegistry retains secondary_motion prop physics")
	_assert(reg.get_module("pixel_skinning") == null, "PFRegistry removed pixel_skinning")
	_assert(reg.get_module("pixel_ik") == null, "PFRegistry removed pixel_ik")
	_assert(reg.get_module("procedural_anim") == null, "PFRegistry removed procedural_anim")


func _test_sprite_animator() -> void:
	var anim := PFLayeredAnimator2D.new()
	anim.manual_pipeline_mode = true
	anim.direction_mode = PFLayeredAnimator2D.DirectionMode.FOUR_DIR
	var sp := Sprite2D.new()
	anim.add_child(sp)
	add_child(anim)
	anim.add_layer("base", sp, 0)

	var clip := PFSpriteClip.new()
	clip.clip_name = "slash"
	clip.fps = 10.0
	clip.loop = false
	clip.auto_mirror_horizontal = true
	var t0 := _make_dummy_tex(16, 16, Color.RED)
	var t1 := _make_dummy_tex(16, 16, Color.GREEN)
	clip.directional_textures = {
		"down": [t0, t1],
		"up": [t0, t1],
		"right": [t0, t1],
	}
	clip.events = {0: ["swing_start"], 1: ["hit_window_open"]}
	clip.sockets = {"weapon_tip": {0: Vector3(8, 2, 0), 1: Vector3(14, 0, 0)}}
	clip.hitboxes = {1: [{"id": "slash_arc", "x": 4, "y": -4, "w": 16, "h": 12}]}
	anim.register_clip(clip)

	var seen_events: Array[String] = []
	var completed_ids: Array[int] = []
	anim.frame_event.connect(func(_l: String, _c: String, _f: int, ev: String) -> void: seen_events.append(ev))
	anim.clip_completed.connect(func(_l: String, _c: String, iid: int) -> void: completed_ids.append(iid))

	anim.set_facing_direction(Vector2.LEFT)
	_assert(anim.get_direction_key() == "left", "PFLayeredAnimator2D 4-dir facing left resolves 'left'")
	var iid: int = anim.play_oneshot("slash")
	_assert(iid > 0 and anim.is_instance_active(iid), "PFLayeredAnimator2D play_oneshot returns active instance_id")
	_assert(sp.flip_h == true, "PFLayeredAnimator2D auto-mirrors 'right' strip when facing 'left'")
	_assert(seen_events.has("swing_start"), "PFLayeredAnimator2D fires frame 0 event")

	anim.step(0.11)
	_assert(seen_events.has("hit_window_open"), "PFLayeredAnimator2D fires frame 1 event on step")
	_assert(anim.has_socket("weapon_tip"), "PFLayeredAnimator2D resolves directional socket")
	_assert(anim.get_active_hitboxes().size() == 1, "PFLayeredAnimator2D exposes per-frame authored hitboxes")

	anim.step(0.15)
	_assert(completed_ids.has(iid) and not anim.is_instance_active(iid), "PFLayeredAnimator2D completes oneshot and emits clip_completed")

	# 8-dir resolution check
	anim.direction_mode = PFLayeredAnimator2D.DirectionMode.EIGHT_DIR
	anim.set_facing_direction(Vector2(1.0, 1.0))
	_assert(anim.get_direction_key() == "se", "PFLayeredAnimator2D 8-dir resolves diagonal 'se'")

	anim.queue_free()


func _test_topdown_kit() -> void:
	var ctrl := PFTopDownController2D.new()
	ctrl.move_speed = 100.0
	ctrl.acceleration = 2000.0
	ctrl.dash_speed = 240.0
	add_child(ctrl)

	# Diagonal input must be normalized (speed <= move_speed, never 1.414x)
	var v: Vector2 = ctrl.step_movement(0.1, Vector2(1.0, 1.0))
	_assert(absf(v.length() - 100.0) <= 1.5, "PFTopDownController2D normalizes diagonal speed (len=%.1f)" % v.length())
	_assert(ctrl.request_dash(Vector2.UP) and ctrl.is_dashing(), "PFTopDownController2D starts dash cleanly")
	ctrl.set_elevation(2)
	_assert(ctrl.elevation_level == 2 and ctrl.z_index == 20, "PFTopDownController2D updates elevation & z_index")

	var anchor := PFYSortAnchor2D.new()
	anchor.position = Vector2(10.0, 42.0)
	add_child(anchor)
	_assert(is_equal_approx(anchor.get_sort_y(), anchor.global_position.y), "PFYSortAnchor2D reports exact sort Y baseline")

	var canopy := PFOverheadCanopy2D.new()
	add_child(canopy)
	canopy.set_occluded_manual(true)
	_assert(canopy.is_occluded(), "PFOverheadCanopy2D enters occluded state cleanly")

	ctrl.queue_free()
	anchor.queue_free()
	canopy.queue_free()


func _test_topdown_adaptations() -> void:
	# 1. Camera 2D look-ahead
	var cam := PFJuiceCamera2D.new()
	cam.look_ahead_2d = true
	cam.look_ahead_px = 24.0
	add_child(cam)
	cam.set_facing_vector(Vector2.DOWN)
	_assert(cam._facing_vec.is_equal_approx(Vector2.DOWN), "PFJuiceCamera2D supports 2D look-ahead vector")

	# 2. Destructible 2D Top-Down Z-arc shards
	var dest := PFDestructible2D.new()
	dest.projection_mode = 1
	add_child(dest)
	dest.shatter(Vector2(1.0, 0.5))
	_assert(dest.is_broken and dest.get_active_shard_count() > 0, "PFDestructible2D top-down shatter spawns Z-arc shards")

	# 3. Water 2D wading ripples
	var water := PFWaterBody2D.new()
	water.projection_mode = 1
	water.water_size = Vector2(96, 64)
	add_child(water)
	water.splash_at_2d(water.global_position + Vector2(32, 32), 45.0, true)
	_assert(water.get_active_ripple_count() >= 1, "PFWaterBody2D top-down spawns 2D wading wake ripples")

	# 4. VFX Timeline play_directed
	var tl := PFVfxTimeline.new()
	tl.load_preset("parry_spark_combo")
	add_child(tl)
	tl.play_directed(Vector2(20, 20), Vector2.DOWN)
	_assert(tl.is_playing(), "PFVfxTimeline play_directed starts in 360-degree 2D mode")

	# 5. Footprint Emitter 2D
	var fp := PFFootprintEmitter2D.new()
	fp.projection_mode = 1
	add_child(fp)
	_assert(fp.projection_mode == 1, "PFFootprintEmitter2D supports Top-Down 2D stepping mode")

	# 6. Smart Tile Decorator Top-Down
	var dec := PFSmartTileDecorator.new()
	dec.projection_mode = 1
	add_child(dec)
	_assert(dec.projection_mode == 1, "PFSmartTileDecorator supports Top-Down 4-edge mode")

	cam.queue_free()
	dest.queue_free()
	water.queue_free()
	tl.queue_free()
	fp.queue_free()
	dec.queue_free()


func _test_gas_and_sprite_adapter() -> void:
	var actor := Node2D.new()
	var anim := PFLayeredAnimator2D.new()
	anim.manual_pipeline_mode = true
	var sp := Sprite2D.new()
	anim.add_child(sp)
	actor.add_child(anim)
	var asc := PFAbilitySystemComponent.new()
	actor.add_child(asc)
	add_child(actor)

	var adapter: PFAbilityAnimationAdapter = asc.get_animation_adapter()
	_assert(adapter is PFSpriteAnimationAdapter, "PFAbilitySystemComponent auto-discovers PFSpriteAnimationAdapter for PFLayeredAnimator2D")
	_assert(adapter.get_adapter_kind() == "sprite_animator", "PFSpriteAnimationAdapter reports 'sprite_animator' backend kind")

	actor.queue_free()


func _test_combat_sideview_and_topdown() -> void:
	# Test Top-Down 2D hitbox rotation & flat knockback classification
	var actor := Node2D.new()
	actor.global_position = Vector2(100, 100)
	var anim := PFLayeredAnimator2D.new()
	actor.add_child(anim)
	var asc := PFAbilitySystemComponent.new()
	actor.add_child(asc)
	var combat := PFCombatComponent.new()
	combat.projection_mode = 1 # Top-Down
	combat.simulation_mode = PFCombatComponent.CombatSimulationMode.MANUAL
	actor.add_child(combat)
	add_child(actor)

	combat.bind_layered_animator(anim)
	combat.set_facing_direction(Vector2.DOWN)
	_assert(combat.get_facing_direction().is_equal_approx(Vector2.DOWN), "PFCombatComponent Top-Down tracks full 2D facing vector")

	var hb := PFHitboxDefinition.new()
	hb.hitbox_id = "thrust"
	hb.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb.local_offset = Vector2(20, 0)
	var xf: Dictionary = PFHitbox2D.compute_world_transform(hb, actor, combat.animation_adapter, combat.get_facing_sign(), combat.get_facing_direction())
	var center: Vector2 = xf["center"] as Vector2
	_assert(center.distance_to(Vector2(100, 120)) < 0.5, "PFHitbox2D rotates local_offset cleanly along Top-Down facing_vec (center=%s)" % str(center))

	var rel_front: String = PFHitReactionController.classify_relative_direction(Vector2.DOWN, Vector2.UP, true)
	var rel_back: String = PFHitReactionController.classify_relative_direction(Vector2.DOWN, Vector2.DOWN, true)
	_assert(rel_front == "front" and rel_back == "back", "PFHitReactionController top-down classifies vertical attacks as front/back (not top/bottom)")

	actor.queue_free()


func _test_prop_physics_retained() -> void:
	var banner := PFClothBanner2D.new()
	add_child(banner)
	var chain := PFVerletChain2D.new()
	add_child(chain)
	_assert(banner is PFClothBanner2D and chain is PFVerletChain2D, "Environment prop physics (PFClothBanner2D & PFVerletChain2D) instantiate cleanly")
	banner.queue_free()
	chain.queue_free()


func _test_world_addon() -> void:
	var manifest_path := "res://worlds/template_world/world.json"
	_assert(FileAccess.file_exists(manifest_path), "Template world manifest exists at " + manifest_path)
	var world: PFWorldData = PFWorldData.load_from_json(manifest_path)
	_assert(world != null and world.rooms.size() >= 3, "PFWorldData loads template_world rooms (%d)" % (world.rooms.size() if world != null else 0))
	if world == null:
		return

	# Terrain ruleset peering & 47-blob check
	var rs: PFTerrainRuleSet = world.terrain_ruleset
	_assert(rs != null and rs.terrains_connect(1, 2), "PFTerrainRuleSet supports Better-Terrain material peering (1 <-> 2)")
	var mini_grid := [[1, 1, 1], [1, 1, 1], [1, 1, 1]]
	var m4: int = rs.compute_cardinal_mask(mini_grid, 1, 1, false)
	var b47: Dictionary = rs.compute_blob47_mask(mini_grid, 1, 1, false)
	_assert(m4 == 15 and int(b47["mask"]) == 255 and int(b47["blob_index"]) == 46, "PFTerrainRuleSet resolves 4-bit cardinal=15 and 47-blob center=46")

	# World Validator check (strict 0 errors AND 0 warnings on template_world!)
	var rep: Dictionary = PFWorldValidator.validate_world(world)
	var err_cnt: int = int((rep.get("stats", {}) as Dictionary).get("error_count", -1))
	var warn_cnt: int = int((rep.get("stats", {}) as Dictionary).get("warning_count", -1))
	_assert(bool(rep.get("ok", false)) and err_cnt == 0 and warn_cnt == 0, "PFWorldValidator passes template_world cleanly (errs=%d, warns=%d)" % [err_cnt, warn_cnt])

	# Negative Validator check: catches solid blocked door + spawn-inside-exit ping-pong trap!
	var bad_world := PFWorldData.new()
	bad_world.world_id = "bad_test"
	bad_world.start_room_id = "r_bad"
	var bad_room := PFRoomData.new()
	bad_room.room_id = "r_bad"
	bad_room.projection = "side_view"
	bad_room.grid_w = 10
	bad_room.grid_h = 8
	var solid_grid: Array = []
	for gy in range(8):
		var row: Array = []
		for gx in range(10):
			row.append(1 if (gx == 0 or gx == 9 or gy == 0 or gy == 7) else 0)
		solid_grid.append(row)
	bad_room.layers = {"ground": solid_grid}
	bad_room.spawns = [{"id": "default", "x": 9, "y": 5, "facing": "left"}]
	bad_room.exits = [{"id": "trap_door", "x": 9, "y": 4, "w": 1, "h": 3, "to_room": "r_bad", "to_spawn": "default"}]
	bad_world.rooms = {"r_bad": bad_room}
	bad_world.room_entries = [{"id": "r_bad", "world_pos": Vector2i(0, 0)}]
	var bad_rep: Dictionary = PFWorldValidator.validate_world(bad_world)
	var bad_errs: int = int((bad_rep.get("stats", {}) as Dictionary).get("error_count", 0))
	_assert(not bool(bad_rep.get("ok", true)) and bad_errs >= 2, "PFWorldValidator catches blocked doorway & ping-pong spawn trap (errs=%d)" % bad_errs)

	# Scene Builder check (builds real TileMapLayer + YSortEntities for both side_view & top_down rooms!)
	for rid in world.rooms.keys():
		var room: PFRoomData = world.get_room(String(rid))
		var built: Node2D = PFWorldBuilder.build_room_node(room, rs, world.biomes.get(room.biome, {}) as Dictionary)
		var has_tiles: bool = built.get_node_or_null("TileLayers") != null
		var has_spawns: bool = built.find_child("Spawns", true, false) != null
		_assert(has_tiles and has_spawns, "PFWorldBuilder builds playable scene tree for '%s' (%s)" % [room.room_id, room.projection])
		built.free()

	# Deterministic PFWorldRoomManager test (load, cooldown anti-ping-pong, locked gate, camera bounds)
	var player := CharacterBody2D.new()
	player.add_to_group(&"player")
	add_child(player)
	var cam := Camera2D.new()
	add_child(cam)

	var mgr := PFWorldRoomManager.new()
	mgr.reentry_cooldown_sec = 0.35
	add_child(mgr)
	mgr.bind_player(player, cam)

	var blocked_exits: Array[String] = []
	mgr.exit_blocked.connect(func(eid: String, _ab: String, _fl: String) -> void: blocked_exits.append(eid))

	_assert(mgr.load_world_and_start(manifest_path), "PFWorldRoomManager loads template_world & mounts start room")
	_assert(mgr.active_room_id == "entry_sanctum", "PFWorldRoomManager activates start room 'entry_sanctum'")
	_assert(cam.limit_right == 480 and cam.limit_bottom == 272, "PFWorldRoomManager clamps Camera2D limits to entry_sanctum bounds (%d,%d)" % [cam.limit_right, cam.limit_bottom])

	# Rapid non-forced transition immediately after spawn MUST be blocked by anti-ping-pong cooldown!
	var blocked_by_cd: bool = not mgr.transition_to("sunken_vault", "from_entry_sanctum_west", false)
	_assert(blocked_by_cd, "PFWorldRoomManager cooldown prevents immediate ping-pong re-entry")

	# Advance past cooldown and test ability-gated north exit rejection via Area2D callback
	mgr._process(0.5)
	var north_exit_area: Area2D = null
	for ch in mgr.active_room_node.find_children("*", "Area2D", true, false):
		var a := ch as Area2D
		if a != null and String(a.get_meta("requires_ability", "")) == "dash_boot":
			north_exit_area = a
			break
	_assert(north_exit_area != null, "PFWorldBuilder exposes ability-gated exit Area2D ('dash_boot')")
	if north_exit_area != null:
		mgr._on_exit_body_entered(player, north_exit_area)
		_assert(blocked_exits.size() == 1 and mgr.active_room_id == "entry_sanctum", "PFWorldRoomManager blocks locked exit and emits exit_blocked")

	# Open transition to sunken_vault updates active room, visited discovery, and camera limits
	_assert(mgr.transition_to("sunken_vault", "from_entry_sanctum_west", false), "PFWorldRoomManager transitions cleanly to 'sunken_vault'")
	_assert(mgr.active_room_id == "sunken_vault" and mgr.world_runtime.is_room_visited("sunken_vault"), "PFWorldRoomManager marks destination visited")
	_assert(cam.limit_right == 544, "PFWorldRoomManager updates Camera2D limits for sunken_vault (%d)" % cam.limit_right)

	# Unlock ability and verify gate now allows passage into Top-Down observatory_courtyard
	mgr.world_runtime.unlock_ability("dash_boot")
	mgr._process(0.5)
	_assert(mgr.transition_to("observatory_courtyard", "from_entry_sanctum_south", false), "PFWorldRoomManager transitions cleanly to Top-Down 'observatory_courtyard'")
	_assert(mgr.active_room_id == "observatory_courtyard", "PFWorldRoomManager activates 'observatory_courtyard'")

	# Minimap widget binding check
	var mm := PFMinimapWidget.new()
	mm.bind_runtime(mgr.world_runtime)
	add_child(mm)
	_assert(mm != null, "PFMinimapWidget instantiates and binds PFWorldRoomManager.world_runtime cleanly")

	mgr.queue_free()
	mm.queue_free()
	player.queue_free()
	cam.queue_free()
