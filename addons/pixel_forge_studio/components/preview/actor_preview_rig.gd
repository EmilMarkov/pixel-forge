@tool
class_name PFStudioActorPreviewRig
extends RefCounted
## Универсальный изолированный предпросмотр любого 2D-персонажа Pixel Forge (v1.0.2, §§12-16).
##
## Принципы v1.0.2:
## - ZERO хардкода showcase-путей (`res://game/`), Mira, Watchman, Hero или `hybrid_rig_assets.gd`;
## - Строит изолированный предпросмотр строго по реальным компонентам переданного актора
##   (либо опционального зарегистрированного PFStudioPreviewProvider);
## - Честно поддерживает неполные конфигурации (§14):
##   * Full Artistic (Rig + Skin + Animator/Controller);
##   * Skeleton-Only (Rig + Animator/Controller БЕЗ PFPixelSkin2D — без имитации скина!);
##   * Rig-Only (только PFPixelSkeleton2D / PFRigProfile — без клипов или контроллера);
##   * 0-clip актор (чистая стартовая поза, готов к созданию первого клипа);
##   * Empty State (нет актора и нет пресета -> rig_root == null, ZERO падений и ZERO подстановки Mira!);
## - 100% изоляция от открытой сцены: глубокое копирование профиля и клипов, отдельный World2D.

var rig_root: Node2D = null
var skeleton: Node2D = null
var skin: Node2D = null
var animator: Node2D = null
var controller: Node2D = null

var actor_label: String = ""
var preview_tier: String = "empty" # "full" | "skeleton_only" | "rig_only" | "empty"
var current_clip_name: String = ""
var current_display_mode: int = 2  # 0=FULL_SPRITE, 1=HYBRID_PARTS, 2=PROCEDURAL
var art_clips_attached: int = 0
var hybrid_parts_bound: int = 0

var _module_bridge: PFStudioModuleBridge = null
var _custom_clip_override: Resource = null
var _active_clip_res: Resource = null


func build_in_sandbox(
	sandbox: PFStudioPreviewSandbox,
	bridge: PFStudioModuleBridge,
	actor_ctx: Dictionary = {},
	preset_fallback: String = "",
	core_override: PFStudioCore = null
) -> bool:
	dispose()
	_module_bridge = bridge
	if sandbox == null or bridge == null:
		return false
	var root_2d: Node2D = sandbox.get_preview_root()
	if root_2d == null:
		return false

	var core_ref: PFStudioCore = core_override if core_override != null else PFStudioCore.get_shared()

	# Если передан пустой actor_ctx, пробуем опциональный пресет только если он явно запрошен и зарегистрирован провайдером!
	var effective_ctx: Dictionary = actor_ctx
	if not bool(effective_ctx.get("valid", false)):
		if preset_fallback != "" and core_ref != null:
			effective_ctx = core_ref.resolve_preview_preset(preset_fallback)
		if not bool(effective_ctx.get("valid", false)):
			preview_tier = "empty"
			actor_label = ""
			return false

	var sk_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_skeleton_2d.gd")
	var skin_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_pixel_skin_2d.gd")
	var anim_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/sprite_animator/pf_layered_animator_2d.gd")
	var ctrl_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_animation_controller_2d.gd")
	var prof_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_rig_profile.gd")
	if sk_scr == null or anim_scr == null or ctrl_scr == null:
		preview_tier = "empty"
		return false

	var caps: Dictionary = PFStudioActorContextResolver.get_actor_capabilities(effective_ctx)
	var is_preset: bool = bool(effective_ctx.get("is_preview_preset", false))
	var has_src_skin: bool = bool(caps.get("has_skin", false))
	var has_src_rig: bool = bool(caps.get("has_rig", false)) or is_preset
	var has_src_anim: bool = bool(caps.get("has_animator", false)) or bool(caps.get("has_controller", false)) or is_preset

	# Если у актора нет ни рига, ни скина, ни анимации (например только Combat/ASC) — не рисуем фальшивого персонажа!
	if not has_src_rig and not has_src_skin and not has_src_anim:
		preview_tier = "empty"
		actor_label = String(effective_ctx.get("actor_name", ""))
		return false

	actor_label = String(effective_ctx.get("actor_name", "Actor"))

	var src_profile: Resource = effective_ctx.get("rig_profile", null) as Resource
	var prof_copy: Resource = src_profile.duplicate(true) if src_profile != null else (prof_scr.new() as Resource if prof_scr != null else null)

	var manifest_path: String = String(effective_ctx.get("art_manifest_path", ""))
	var clip_map: Dictionary = (effective_ctx.get("art_clip_map", {}) as Dictionary).duplicate(true)
	var event_map: Dictionary = (effective_ctx.get("art_event_map", {}) as Dictionary).duplicate(true)
	var move_style: String = String(effective_ctx.get("movement_style", "default"))
	var load_std_lib: bool = bool(effective_ctx.get("auto_load_standard_library", false))

	# Создаём полностью изолированное поддерево в World2D песочницы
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

	# Создаём PFPixelSkin2D ТОЛЬКО если у актора действительно есть скин (честный Skeleton-Only режим без скина, §14!)
	hybrid_parts_bound = 0
	if has_src_skin and skin_scr != null:
		skin = skin_scr.new() as Node2D
		skin.name = "PreviewSkin"
		skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		skin.set("profile_preset", "custom")
		skin.set("manual_pipeline_mode", true)
		skin.set("outline_enabled", false)
		if prof_copy != null:
			skin.set("profile", prof_copy)
		var src_skin: Node = effective_ctx.get("skin", null) as Node
		if src_skin != null and is_instance_valid(src_skin):
			for sp_prop in ["render_mode", "relight_key_amt", "relight_front_amt", "relight_rim_amt", "relight_shade_amt", "outline_enabled", "outline_color"]:
				if src_skin.get(sp_prop) != null:
					skin.set(sp_prop, src_skin.get(sp_prop))
		skin.set("skeleton_path", NodePath("../PreviewSkeleton"))
		rig_root.add_child(skin)
		hybrid_parts_bound = _ensure_hybrid_parts(skin, effective_ctx, core_ref)

	animator = anim_scr.new() as Node2D
	animator.name = "PreviewAnimator"
	animator.set("manual_pipeline_mode", true)
	animator.set("skeleton_path", NodePath("../PreviewSkeleton"))
	rig_root.add_child(animator)

	controller = ctrl_scr.new() as Node2D
	controller.name = "PreviewController"
	controller.set("manual_step_mode", true)
	controller.set("paused", false)
	controller.set("auto_locomotion_enabled", false)
	controller.set("auto_load_standard_library", false)
	controller.set("movement_style", move_style)
	controller.set("animator_path", NodePath("../PreviewAnimator"))
	controller.set("skeleton_path", NodePath("../PreviewSkeleton"))
	if skin != null:
		controller.set("skin_path", NodePath("../PreviewSkin"))
	rig_root.add_child(controller)

	# Связываем конвейер (skin может быть null в честном Skeleton-Only режиме!)
	controller.call("rebind_components", animator, skeleton, skin)

	# Загружаем стандартную библиотеку поз ТОЛЬКО если контроллер актора/пресета её использует
	if load_std_lib:
		controller.call("setup_standard_library", move_style)

	# Копируем ВСЕ реальные клипы исходного PFLayeredAnimator2D актёра (pose_clips + runtime map) с полной изоляцией!
	_copy_actor_pose_clips(effective_ctx)

	# Подключаем реальный художественный спрайт-манифест актёра (если задан и файл существует)
	art_clips_attached = 0
	if manifest_path != "" and FileAccess.file_exists(manifest_path) and not clip_map.is_empty():
		var ss_scr: Script = bridge.load_optional_script("res://addons/pixel_forge/animation/skinning/pf_sprite_sheet_adapter.gd")
		if ss_scr != null and ss_scr.has_method("attach_manifest_to_animator"):
			art_clips_attached = int(ss_scr.call("attach_manifest_to_animator", animator, manifest_path, clip_map, prof_copy, event_map))

	if skin != null:
		preview_tier = "full"
	elif has_src_anim:
		preview_tier = "skeleton_only"
	else:
		preview_tier = "rig_only"

	# Выбираем первый реально доступный клип (или остаёмся в 0-clip состоянии без падений!)
	var avail_names: PackedStringArray = get_available_clip_names()
	if not avail_names.is_empty():
		var preferred_clip: String = current_clip_name if (current_clip_name != "" and avail_names.has(current_clip_name)) else ("idle" if avail_names.has("idle") else String(avail_names[0]))
		select_clip(preferred_clip)
	else:
		current_clip_name = ""
		_active_clip_res = null

	# Честно выбираем режим отображения, реально поддерживаемый данным актором!
	var desired_mode: int = int(effective_ctx.get("display_mode", 0))
	var avail: Dictionary = get_mode_availability()
	if desired_mode == 0 and not bool(avail["full_sprite"]["available"]):
		desired_mode = 1 if bool(avail["hybrid_parts"]["available"]) else 2
	elif desired_mode == 1 and not bool(avail["hybrid_parts"]["available"]):
		desired_mode = 0 if bool(avail["full_sprite"]["available"]) else 2
	set_display_mode(desired_mode)
	sample_at(0.0)
	return true


func has_valid_preview() -> bool:
	return rig_root != null and is_instance_valid(rig_root) and skeleton != null and is_instance_valid(skeleton)


func bind_edited_clip_resource(clip_res: Resource) -> void:
	sync_edited_clip_resource(clip_res)


## Ресинхронизирует редактируемый PFPixelPoseClip в песочницу без изменения исходного ресурса и без сброса времени!
func sync_edited_clip_resource(clip_res: Resource) -> void:
	_custom_clip_override = clip_res
	if clip_res == null or animator == null or not is_instance_valid(animator):
		return
	var cname: String = String(clip_res.get("clip_name")).strip_edges()
	if cname == "":
		cname = current_clip_name if current_clip_name != "" else "edited_clip"
	var existing: Resource = animator.call("get_pose_clip", cname) as Resource if animator.has_method("get_pose_clip") else null
	var clip_copy: Resource = clip_res.duplicate(true)
	if String(clip_copy.get("clip_name")).strip_edges() == "":
		clip_copy.set("clip_name", cname)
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
	var found: Resource = animator.call("get_pose_clip", target_name) as Resource if (target_name != "" and animator.has_method("get_pose_clip")) else null
	if found == null:
		var names_v: Variant = animator.call("get_pose_clip_names") if animator.has_method("get_pose_clip_names") else PackedStringArray()
		if names_v is Array and not (names_v as Array).is_empty():
			target_name = String((names_v as Array)[0])
			found = animator.call("get_pose_clip", target_name) as Resource
		elif names_v is PackedStringArray and not (names_v as PackedStringArray).is_empty():
			target_name = String((names_v as PackedStringArray)[0])
			found = animator.call("get_pose_clip", target_name) as Resource
	current_clip_name = target_name if found != null else ""
	_active_clip_res = found
	if found != null:
		animator.call("play_pose", current_clip_name, "base", 0.0, false, "ease_out", true)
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


func get_socket_world(socket_name: String) -> Vector2:
	if controller != null and is_instance_valid(controller) and controller.has_method("get_visual_socket_world"):
		var has_vis: bool = bool(controller.call("has_visual_socket", socket_name)) if controller.has_method("has_visual_socket") else false
		if has_vis or (skin != null and current_display_mode == 0):
			return controller.call("get_visual_socket_world", socket_name) as Vector2
	if skeleton != null and is_instance_valid(skeleton) and skeleton.has_method("get_joint_world"):
		return skeleton.call("get_joint_world", socket_name) as Vector2
	return Vector2.ZERO


func get_contact_world(is_near: bool) -> Vector2:
	var c_name: String = "sole_n" if is_near else "sole_f"
	var j_name: String = "ankle_n" if is_near else "ankle_f"
	if skin != null and controller != null and is_instance_valid(controller) and controller.has_method("get_visual_contact_world"):
		var pos: Vector2 = controller.call("get_visual_contact_world", c_name) as Vector2
		if pos != Vector2.ZERO:
			return pos
	if skeleton != null and is_instance_valid(skeleton) and skeleton.has_method("get_joint_world"):
		return skeleton.call("get_joint_world", j_name) as Vector2
	return Vector2.ZERO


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


## Честная проверка доступности каждого художественного режима (§14 — ZERO фейковых режимов!).
func get_mode_availability() -> Dictionary:
	var has_skin: bool = skin != null and is_instance_valid(skin)
	var has_skel: bool = skeleton != null and is_instance_valid(skeleton)
	var has_frames: bool = false
	var clip_ref: Resource = _active_clip_res
	if clip_ref != null and clip_ref.has_method("has_sprite_frames"):
		has_frames = bool(clip_ref.call("has_sprite_frames"))
	var has_parts: bool = false
	if has_skin:
		var p: Resource = skin.get("profile") as Resource
		if p != null and p.get("part_configs") is Dictionary:
			has_parts = not (p.get("part_configs") as Dictionary).is_empty()
	return {
		"full_sprite": {
			"available": has_skin and has_frames,
			"reason": "" if (has_skin and has_frames) else (PFStudioL10n.tr_key("anim.unavailable_no_skin") if not has_skin else PFStudioL10n.tr_key("anim.unavailable_no_frames")),
		},
		"hybrid_parts": {
			"available": has_skin and has_parts,
			"reason": "" if (has_skin and has_parts) else (PFStudioL10n.tr_key("anim.unavailable_no_skin") if not has_skin else PFStudioL10n.tr_key("anim.unavailable_no_parts")),
		},
		"procedural": {
			"available": has_skin and has_skel,
			"reason": "" if (has_skin and has_skel) else PFStudioL10n.tr_key("anim.unavailable_no_skin"),
		},
		"skeleton_only": {
			"available": has_skel,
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
	if m == 2 and not bool(avail["procedural"]["available"]) and not bool(avail["skeleton_only"]["available"]):
		return false
	current_display_mode = m
	if controller != null and is_instance_valid(controller):
		controller.set("display_mode", m)
	return true


func sample_at(t_sec: float) -> void:
	var dur: float = get_active_clip_duration()
	sample_normalized(clampf(t_sec / dur, 0.0, 1.0))


func sample_normalized(u_01: float) -> void:
	if controller == null or not is_instance_valid(controller) or animator == null or not is_instance_valid(animator):
		if skeleton != null and is_instance_valid(skeleton) and skeleton.has_method("solve"):
			skeleton.call("solve")
		return
	if current_clip_name != "":
		var active_nm: String = String(animator.call("get_active_pose_clip_name", "base")) if animator.has_method("get_active_pose_clip_name") else ""
		var is_pl: bool = bool(animator.call("is_pose_layer_playing", "base")) if animator.has_method("is_pose_layer_playing") else true
		if (not is_pl) or active_nm != current_clip_name:
			animator.call("play_pose", current_clip_name, "base", 0.0, false, "ease_out", true)
		var u: float = clampf(u_01, 0.0, 1.0)
		if animator.has_method("scrub_pose_layer"):
			animator.call("scrub_pose_layer", "base", u)
	if controller.has_method("step_pipeline"):
		controller.call("step_pipeline", 0.0)
	if skin != null and is_instance_valid(skin):
		skin.queue_redraw()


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
		"has_preview": has_valid_preview(),
		"preview_tier": preview_tier,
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
	preview_tier = "empty"
	current_clip_name = ""
	art_clips_attached = 0
	hybrid_parts_bound = 0
	_active_clip_res = null
	_custom_clip_override = null


func _copy_actor_pose_clips(actor_ctx: Dictionary) -> void:
	var src_anim: Node = actor_ctx.get("animator", null) as Node
	if src_anim == null or not is_instance_valid(src_anim) or animator == null:
		return
	var pc_v: Variant = src_anim.get("pose_clips")
	if pc_v is Array:
		for c_v in (pc_v as Array):
			var c: Resource = c_v as Resource
			if c != null:
				animator.call("register_pose_clip", c.duplicate(true))
	if src_anim.has_method("get_pose_clip_names"):
		for nm in src_anim.call("get_pose_clip_names"):
			var cr: Resource = src_anim.call("get_pose_clip", String(nm)) as Resource
			if cr != null:
				animator.call("register_pose_clip", cr.duplicate(true))


func _ensure_hybrid_parts(skin_node: Node2D, actor_ctx: Dictionary, core_ref: PFStudioCore) -> int:
	if skin_node == null:
		return 0
	var prof: Resource = skin_node.get("profile") as Resource
	if prof != null and prof.get("part_configs") is Dictionary and not (prof.get("part_configs") as Dictionary).is_empty():
		return (prof.get("part_configs") as Dictionary).size()
	if core_ref != null:
		return core_ref.apply_custom_skin_parts(skin_node, actor_ctx)
	return 0
