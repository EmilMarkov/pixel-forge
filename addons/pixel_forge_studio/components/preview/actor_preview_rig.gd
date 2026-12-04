@tool
class_name PFStudioActorPreviewRig
extends RefCounted
## Полноценный изолированный художественный предпросмотр персонажа (Mira, Watchman и др., §§5, 29-31, 42, 82).
##
## КРИТИЧЕСКОЕ ИСПРАВЛЕНИЕ v1.0.1:
## - Создаёт и связывает ВСЕ реальные компоненты: PFPixelSkeleton2D + PFPixelSkin2D + PFLayeredAnimator2D + PFAnimationController2D;
## - Загружает реальные художественные спрайты (`art_manifest_path` -> `PFSpriteSheetAdapter`) и
##   реальные многослойные части тела / Angle Atlas (`PFSkinPartConfig` / `HybridRigAssets`);
## - НИКОГДА не имитирует режимы отображения: честно отключает Full Sprite, если у клипа нет спрайт-кадров,
##   и Hybrid Parts, если у PFPixelSkin2D нет привязанных частей тела!

const MIRA_DEFAULT_MANIFEST := "res://game/assets/orig/anim/mira/mira.json"
const WATCHMAN_DEFAULT_MANIFEST := "res://game/assets/orig/anim/enemies/watchman.json"
const MIRA_DEFAULT_RIG := "res://game/resources/profiles/mira_rig_profile.tres"
const WATCHMAN_DEFAULT_RIG := "res://game/resources/profiles/watchman_rig_profile.tres"
const MIRA_DEFAULT_MAP := {
	"idle": "idle", "start_walk": "run:0..2", "walk": "run", "start_run": "run:0..2", "run": "run",
	"stop": "run_stop", "turn": "turn", "crouch": "land_hard:2",
	"jump_takeoff": "jump:0", "jump_rise": "jump:1..2", "jump_apex": "jump:3",
	"fall": "fall", "soft_landing": "land", "heavy_landing": "land_hard",
	"dash": "dash", "dash_recovery": "run_stop:1..3", "strike": "attack", "strike_air": "attack_air",
	"interaction": "interact", "hurt": "land_hard:0..1", "death": "death",
}
const MIRA_DEFAULT_EVENTS := {
	"step": "footstep", "hit_on": "strike_hit",
	"heavy_landing:land": "heavy_land", "soft_landing:land": "land_contact", "dash": "dash_burst",
}
const WATCHMAN_DEFAULT_MAP := {
	"idle": "idle", "walk": "walk", "run": "walk", "start_walk": "walk:0..2", "start_run": "walk:0..2",
	"stop": "idle:0..2", "turn": "turn", "attack_anticipation": "windup", "attack_action": "attack",
	"attack_recovery": "recover", "strike": "attack", "hurt": "block", "stagger": "block", "death": "death",
}

var rig_root: Node2D = null
var skeleton: Node2D = null
var skin: Node2D = null
var animator: Node2D = null
var controller: Node2D = null

var actor_label: String = ""
var current_clip_name: String = "idle"
var current_display_mode: int = 0 # 0=FULL_SPRITE, 1=HYBRID_PARTS, 2=PROCEDURAL
var art_clips_attached: int = 0
var hybrid_parts_bound: int = 0

var _module_bridge: PFStudioModuleBridge = null
var _custom_clip_override: Resource = null
var _active_clip_res: Resource = null


func build_in_sandbox(sandbox: PFStudioPreviewSandbox, bridge: PFStudioModuleBridge, actor_ctx: Dictionary = {}, preset_fallback: String = "mira") -> bool:
	dispose()
	_module_bridge = bridge
	if sandbox == null or bridge == null:
		return false
	var root_2d: Node2D = sandbox.get_preview_root()
	if root_2d == null:
		return false

	var sk_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_skeleton_2d.gd")
	var skin_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_skin_2d.gd")
	var anim_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/sprite_animator/pf_layered_animator_2d.gd")
	var ctrl_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_animation_controller_2d.gd")
	var prof_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_rig_profile.gd")
	if sk_scr == null or skin_scr == null or anim_scr == null or ctrl_scr == null:
		return false

	# Определяем конфигурацию из реального выделенного актора или выбранного пресета (Mira / Watchman)
	var use_actor: bool = bool(actor_ctx.get("valid", false))
	var actor_key: String = _resolve_actor_key(actor_ctx, preset_fallback)
	actor_label = String(actor_ctx.get("actor_name", "")) if use_actor else ("Mira" if actor_key == "mira" else "Watchman")

	var src_profile: Resource = actor_ctx.get("rig_profile", null) as Resource if use_actor else null
	if src_profile == null:
		var p_path: String = WATCHMAN_DEFAULT_RIG if actor_key == "watchman" else MIRA_DEFAULT_RIG
		if FileAccess.file_exists(p_path):
			src_profile = ResourceLoader.load(p_path)
	var prof_copy: Resource = src_profile.duplicate(true) if src_profile != null else (prof_scr.new() as Resource if prof_scr != null else null)

	var manifest_path: String = String(actor_ctx.get("art_manifest_path", "")) if use_actor else ""
	var clip_map: Dictionary = (actor_ctx.get("art_clip_map", {}) as Dictionary).duplicate(true) if use_actor else {}
	var event_map: Dictionary = (actor_ctx.get("art_event_map", {}) as Dictionary).duplicate(true) if use_actor else {}
	var move_style: String = String(actor_ctx.get("movement_style", "default")) if use_actor else ("heavy_watchman" if actor_key == "watchman" else "agile_tuner")

	if manifest_path == "":
		if actor_key == "watchman" and FileAccess.file_exists(WATCHMAN_DEFAULT_MANIFEST):
			manifest_path = WATCHMAN_DEFAULT_MANIFEST
		elif FileAccess.file_exists(MIRA_DEFAULT_MANIFEST):
			manifest_path = MIRA_DEFAULT_MANIFEST

	if clip_map.is_empty():
		if actor_key == "watchman" or manifest_path.find("watchman") >= 0:
			clip_map = WATCHMAN_DEFAULT_MAP.duplicate(true)
		else:
			clip_map = MIRA_DEFAULT_MAP.duplicate(true)
	if event_map.is_empty() and manifest_path.find("mira") >= 0:
		event_map = MIRA_DEFAULT_EVENTS.duplicate(true)

	# Создаём полностью изолированное поддерево в World2D песочницы!
	rig_root = Node2D.new()
	rig_root.name = "IsolatedCharacterPreview"
	rig_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root_2d.add_child(rig_root)

	skeleton = sk_scr.new() as Node2D
	skeleton.name = "PreviewSkeleton"
	skeleton.set("manual_pipeline_mode", true)
	skeleton.set("preview_idle_in_editor", false)
	skeleton.set("secondary_motion_scale", 0.0)
	if prof_copy != null:
		skeleton.set("profile", prof_copy)
	rig_root.add_child(skeleton)

	# ВАЖНО (§5): создаём и подключаем РЕАЛЬНЫЙ PFPixelSkin2D!
	skin = skin_scr.new() as Node2D
	skin.name = "PreviewSkin"
	skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	skin.set("profile_preset", "custom")
	skin.set("manual_pipeline_mode", true)
	skin.set("outline_enabled", false)
	if prof_copy != null:
		skin.set("profile", prof_copy)
	# Копируем визуальные настройки релайта/рендера с исходного скина актора, если есть
	var src_skin: Node = actor_ctx.get("skin", null) as Node if use_actor else null
	if src_skin != null and is_instance_valid(src_skin):
		for sp_prop in ["render_mode", "relight_key_amt", "relight_front_amt", "relight_rim_amt", "relight_shade_amt"]:
			if src_skin.get(sp_prop) != null:
				skin.set(sp_prop, src_skin.get(sp_prop))
	skin.set("skeleton_path", NodePath("../PreviewSkeleton"))
	rig_root.add_child(skin)

	# Привязываем РЕАЛЬНЫЕ художественные части тела / Angle Atlas (Hybrid Parts)!
	hybrid_parts_bound = _ensure_hybrid_parts(skin, actor_key)

	animator = anim_scr.new() as Node2D
	animator.name = "PreviewAnimator"
	animator.set("manual_pipeline_mode", true)
	animator.set("skeleton_path", NodePath("../PreviewSkeleton"))
	rig_root.add_child(animator)

	controller = ctrl_scr.new() as Node2D
	controller.name = "PreviewController"
	# КРИТИЧНО: переводим контроллер в ручной пошаговый режим, чтобы _process() контроллера
	# НЕ гонял клип сам в фоне мимо PreviewSandbox (иначе Stop не останавливает цикл, а оверлеи замирают!)
	controller.set("manual_step_mode", true)
	controller.set("paused", false)
	controller.set("auto_locomotion_enabled", false)
	controller.set("auto_load_standard_library", false)
	controller.set("movement_style", move_style)
	controller.set("animator_path", NodePath("../PreviewAnimator"))
	controller.set("skeleton_path", NodePath("../PreviewSkeleton"))
	controller.set("skin_path", NodePath("../PreviewSkin"))
	rig_root.add_child(controller)

	# Связываем полный конвейер: Animator + Skeleton + РЕАЛЬНЫЙ Skin!
	controller.call("rebind_components", animator, skeleton, skin)
	controller.call("setup_standard_library", move_style)

	# Подключаем РЕАЛЬНЫЕ спрайт-кадры манифеста (Full Sprite)!
	art_clips_attached = 0
	if manifest_path != "" and FileAccess.file_exists(manifest_path) and not clip_map.is_empty():
		var ss_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_sprite_sheet_adapter.gd")
		if ss_scr != null and ss_scr.has_method("attach_manifest_to_animator"):
			art_clips_attached = int(ss_scr.call("attach_manifest_to_animator", animator, manifest_path, clip_map, prof_copy, event_map))

	# Выбираем лучший реально доступный режим отображения (приоритет: режим актора -> Full Sprite -> Hybrid Parts -> Procedural)
	var desired_mode: int = int(actor_ctx.get("display_mode", 0)) if use_actor else 0
	select_clip(current_clip_name)
	var avail: Dictionary = get_mode_availability()
	if desired_mode == 0 and not bool(avail["full_sprite"]["available"]):
		desired_mode = 1 if bool(avail["hybrid_parts"]["available"]) else 2
	elif desired_mode == 1 and not bool(avail["hybrid_parts"]["available"]):
		desired_mode = 0 if bool(avail["full_sprite"]["available"]) else 2
	set_display_mode(desired_mode)
	sample_at(0.0)
	return true


func bind_edited_clip_resource(clip_res: Resource) -> void:
	sync_edited_clip_resource(clip_res)


## Ресинхронизирует изменённый ресурс PFPixelPoseClip в живой предпросмотр без сброса текущего времени!
func sync_edited_clip_resource(clip_res: Resource) -> void:
	_custom_clip_override = clip_res
	if clip_res == null or animator == null or not is_instance_valid(animator):
		return
	var cname: String = String(clip_res.get("clip_name"))
	if cname == "":
		cname = current_clip_name if current_clip_name != "" else "edited_clip"
	# Если редактируемый .tres не содержит встроенных sprite_frames, аккуратно сохраняем
	# уже загруженные sprite_frames из манифеста актёра с тем же именем клипа (не меняя исходный .tres!)
	var existing: Resource = animator.call("get_pose_clip", cname) as Resource if animator.has_method("get_pose_clip") else null
	var clip_copy: Resource = clip_res.duplicate(true)
	if existing != null:
		var sf_new: Variant = clip_copy.get("sprite_frames")
		var sf_old: Variant = existing.get("sprite_frames")
		if (not (sf_new is Array) or (sf_new as Array).is_empty()) and (sf_old is Array and not (sf_old as Array).is_empty()):
			clip_copy.set("sprite_frames", (sf_old as Array).duplicate(true))
	animator.call("register_pose_clip", clip_copy)
	current_clip_name = cname
	_active_clip_res = clip_copy
	animator.call("play_pose", cname, "base", 0.0, false, "ease_out", true)


func select_clip(clip_name: String) -> Resource:
	if animator == null or not is_instance_valid(animator):
		return null
	_custom_clip_override = null
	var target_name: String = clip_name
	var found: Resource = animator.call("get_pose_clip", target_name) as Resource if animator.has_method("get_pose_clip") else null
	if found == null:
		var names_v: Variant = animator.call("get_pose_clip_names") if animator.has_method("get_pose_clip_names") else PackedStringArray()
		if names_v is PackedStringArray and not (names_v as PackedStringArray).is_empty():
			target_name = String((names_v as PackedStringArray)[0])
			found = animator.call("get_pose_clip", target_name) as Resource
	current_clip_name = target_name
	_active_clip_res = found
	if found != null:
		animator.call("play_pose", target_name, "base", 0.0, false, "ease_out", true)
	return found


func get_available_clip_names() -> PackedStringArray:
	if animator == null or not is_instance_valid(animator) or not animator.has_method("get_pose_clip_names"):
		return PackedStringArray()
	var arr: Array[String] = []
	for s in animator.call("get_pose_clip_names"):
		arr.append(String(s))
	arr.sort()
	var out := PackedStringArray()
	for s in arr:
		out.append(s)
	return out


func get_active_clip_resource() -> Resource:
	return _custom_clip_override if _custom_clip_override != null else _active_clip_res


func get_active_clip_duration() -> float:
	var c: Resource = get_active_clip_resource()
	if c == null:
		return 0.5
	return maxf(0.05, float(c.get("duration")))


func is_active_clip_looping() -> bool:
	var c: Resource = get_active_clip_resource()
	if c == null:
		return true
	return bool(c.get("loop"))


## Возвращает актуальную мировую позицию сокета (Rendered Pose / SpriteFrameMeta в Full Sprite, иначе логический сустав).
func get_socket_world(socket_name: String) -> Vector2:
	if controller != null and is_instance_valid(controller) and controller.has_method("get_visual_socket_world"):
		var has_vis: bool = bool(controller.call("has_visual_socket", socket_name)) if controller.has_method("has_visual_socket") else false
		if has_vis or current_display_mode == 0:
			return controller.call("get_visual_socket_world", socket_name) as Vector2
	if skeleton != null and is_instance_valid(skeleton) and skeleton.has_method("get_joint_world"):
		return skeleton.call("get_joint_world", socket_name) as Vector2
	return Vector2.ZERO


## Возвращает актуальную мировую позицию точки контакта стопы.
func get_contact_world(is_near: bool) -> Vector2:
	var c_name: String = "sole_n" if is_near else "sole_f"
	var j_name: String = "ankle_n" if is_near else "ankle_f"
	if controller != null and is_instance_valid(controller) and controller.has_method("get_visual_contact_world"):
		var pos: Vector2 = controller.call("get_visual_contact_world", c_name) as Vector2
		if pos != Vector2.ZERO:
			return pos
	if skeleton != null and is_instance_valid(skeleton) and skeleton.has_method("get_joint_world"):
		return skeleton.call("get_joint_world", j_name) as Vector2
	return Vector2.ZERO


## Создаёт глубокую копию текущей позы скелета (используется для вставки нового ключа позы!).
func sample_current_pose_copy() -> Resource:
	if skeleton != null and is_instance_valid(skeleton):
		var cp: Resource = skeleton.get("current_pose") as Resource
		if cp != null:
			return cp.duplicate(true)
	if _module_bridge != null:
		var pose_scr: Script = _module_bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_pose.gd")
		if pose_scr != null:
			return pose_scr.new() as Resource
	return null


## Честная проверка доступности каждого художественного режима (§30, §82 — ZERO фейковых режимов!).
func get_mode_availability() -> Dictionary:
	var has_skin: bool = skin != null and is_instance_valid(skin)
	var has_frames: bool = false
	if _active_clip_res != null and _active_clip_res.has_method("has_sprite_frames"):
		has_frames = bool(_active_clip_res.call("has_sprite_frames"))
	var has_parts: bool = false
	if has_skin:
		var p: Resource = skin.get("profile") as Resource
		if p != null and p.get("part_configs") is Dictionary:
			has_parts = not (p.get("part_configs") as Dictionary).is_empty()
	return {
		"full_sprite": {
			"available": has_skin and has_frames,
			"reason": "" if (has_skin and has_frames) else PFStudioL10n.tr_key("anim.unavailable_no_frames"),
		},
		"hybrid_parts": {
			"available": has_skin and has_parts,
			"reason": "" if (has_skin and has_parts) else PFStudioL10n.tr_key("anim.unavailable_no_parts"),
		},
		"procedural": {
			"available": has_skin and skeleton != null and is_instance_valid(skeleton),
			"reason": "",
		},
	}


func set_display_mode(mode_idx: int) -> bool:
	var m: int = clampi(mode_idx, 0, 2)
	var avail: Dictionary = get_mode_availability()
	if m == 0 and not bool(avail["full_sprite"]["available"]):
		return false
	if m == 1 and not bool(avail["hybrid_parts"]["available"]):
		return false
	current_display_mode = m
	if controller != null and is_instance_valid(controller):
		controller.set("display_mode", m)
	return true


## Детерминированный шаг предпросмотра на точное время t_sec (ZERO двойного обновления и ZERO дрейфа времени!).
func sample_at(t_sec: float) -> void:
	var dur: float = get_active_clip_duration()
	sample_normalized(clampf(t_sec / dur, 0.0, 1.0))


## Детерминированный шаг предпросмотра по нормализованной фазе u_01 (0..1) — удобно для синхронизации атаки с длительностью PFAttackDefinition!
func sample_normalized(u_01: float) -> void:
	if controller == null or not is_instance_valid(controller) or animator == null or not is_instance_valid(animator):
		return
	var active_nm: String = String(animator.call("get_active_pose_clip_name", "base")) if animator.has_method("get_active_pose_clip_name") else ""
	var is_pl: bool = bool(animator.call("is_pose_layer_playing", "base")) if animator.has_method("is_pose_layer_playing") else true
	if current_clip_name != "" and ((not is_pl) or active_nm != current_clip_name):
		animator.call("play_pose", current_clip_name, "base", 0.0, false, "ease_out", true)
	var u: float = clampf(u_01, 0.0, 1.0)
	if animator.has_method("scrub_pose_layer"):
		animator.call("scrub_pose_layer", "base", u)
	if controller.has_method("step_pipeline"):
		controller.call("step_pipeline", 0.0)
	if skin != null and is_instance_valid(skin):
		skin.queue_redraw()


## Вычисляет реальные визуальные границы персонажа для Fit Character (§31).
func compute_character_bounds() -> Rect2:
	var h: float = 44.0
	var w: float = 34.0
	if skeleton != null and is_instance_valid(skeleton):
		var prof: Resource = skeleton.get("profile") as Resource
		if prof != null and prof.get("canvas_size") is Vector2i:
			var cs: Vector2i = prof.get("canvas_size") as Vector2i
			w = maxf(28.0, float(cs.x) * 0.78)
			h = maxf(38.0, float(cs.y) * 0.82)
	return Rect2(-w * 0.5, -h, w, h + 4.0)


## Возвращает честную диагностику фактического рендера (для Preview QA §82!).
func get_render_diagnostics() -> Dictionary:
	var has_skin: bool = skin != null and is_instance_valid(skin)
	var parts_cnt: int = 0
	var override_tex_valid: bool = false
	var sel_tex_cnt: int = 0
	var redraws: int = 0
	if has_skin:
		var prof: Resource = skin.get("profile") as Resource
		if prof != null and prof.get("part_configs") is Dictionary:
			parts_cnt = (prof.get("part_configs") as Dictionary).size()
		override_tex_valid = bool(skin.get("_rp_override_active")) and (skin.get("_rp_override_tex") != null)
		var st: Variant = skin.get("_rp_selected_textures")
		if st is Dictionary:
			sel_tex_cnt = (st as Dictionary).size()
		redraws = int(skin.get("diag_redraw_count"))
	return {
		"has_skin": has_skin,
		"display_mode": current_display_mode,
		"art_clips_attached": art_clips_attached,
		"hybrid_parts_count": parts_cnt,
		"full_sprite_texture_active": override_tex_valid,
		"hybrid_selected_textures_count": sel_tex_cnt,
		"skin_redraw_count": redraws,
		"clip_name": current_clip_name,
	}


func dispose() -> void:
	if rig_root != null and is_instance_valid(rig_root):
		rig_root.queue_free()
	rig_root = null
	skeleton = null
	skin = null
	animator = null
	controller = null
	_active_clip_res = null
	_custom_clip_override = null


func _ensure_hybrid_parts(skin_node: Node2D, actor_key: String) -> int:
	if skin_node == null:
		return 0
	var prof: Resource = skin_node.get("profile") as Resource
	if prof != null and prof.get("part_configs") is Dictionary and not (prof.get("part_configs") as Dictionary).is_empty():
		return (prof.get("part_configs") as Dictionary).size()
	if _module_bridge == null:
		return 0
	var h_scr: Script = _module_bridge.load_optional_script("res://game/scripts/hybrid_rig_assets.gd")
	if h_scr == null:
		return 0
	if actor_key == "watchman" and h_scr.has_method("apply_watchman_hybrid_parts"):
		return int(h_scr.call("apply_watchman_hybrid_parts", skin_node))
	elif h_scr.has_method("apply_mira_hybrid_parts"):
		return int(h_scr.call("apply_mira_hybrid_parts", skin_node))
	return 0


static func _resolve_actor_key(actor_ctx: Dictionary, preset_fallback: String) -> String:
	var nm: String = String(actor_ctx.get("actor_name", "")).to_lower()
	var sc: String = String(actor_ctx.get("scene_file_path", "")).to_lower()
	var mf: String = String(actor_ctx.get("art_manifest_path", "")).to_lower()
	if nm.find("watchman") >= 0 or sc.find("watchman") >= 0 or mf.find("watchman") >= 0:
		return "watchman"
	if nm.find("hero") >= 0 or nm.find("mira") >= 0 or sc.find("hero") >= 0 or mf.find("mira") >= 0:
		return "mira"
	return "watchman" if preset_fallback.to_lower().find("watchman") >= 0 else "mira"
