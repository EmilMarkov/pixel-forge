@tool
class_name PFCombatAnimationAdapter
extends RefCounted
## Универсальный адаптер боевой анимации и геометрии (Pixel Forge v5.1, §§6, 23, 54-58).
##
## Строго разделяет:
## - Logical Hit Geometry (логические сокеты / кости / решённые IK-конечности — для боевой логики!)
## - Visual Impact Geometry (визуальные сокеты — только для VFX / шлейфов / света!)
## - Art-authored Track (явно выбранная политика разметки художественных кадров, §57!)
##
## Работает с:
## 1. PFAnimationController2D (через публичный Animation API v4.2.1 — ZERO прямого доступа к приватным массивам!);
## 2. Стандартным Godot AnimationPlayer (+ опциональные Marker2D сокеты);
## 3. Стандартным Godot AnimatedSprite2D (+ опциональные Marker2D сокеты);
## 4. Процедурным существом PFMultiLegCreature2D (фактическая решённая пост-IK геометрия конечностей!);
## 5. Animation-less акторами (без какой-либо анимационной системы!).

var owner_actor: Node2D = null
var hybrid_controller: PFAnimationController2D = null
var animation_player: AnimationPlayer = null
var animated_sprite: AnimatedSprite2D = null
var multi_leg_creature: PFMultiLegCreature2D = null

## Размеченные художественные треки для Full Sprite / Art-authored Combat (§57):
## clip_name -> frame_index -> { "sockets": { name -> Vector2 }, "hitboxes": Array[Dictionary] }
var authored_combat_tracks: Dictionary = {}

## Активные боевые override'ы с составными владельцами (`owner_key` — атака #1 не сбрасывает реакцию #1! §§27, 56)
var _active_pose_overrides: Dictionary = {} # owner_key -> { "seq": int, "params": Dictionary }
var _override_seq: int = 0
var _next_local_playback_token: int = 1
var _active_sprite_token: int = 0


static func auto_discover(actor: Node) -> PFCombatAnimationAdapter:
	var ad := PFCombatAnimationAdapter.new()
	ad.owner_actor = actor as Node2D
	if actor == null or not is_instance_valid(actor):
		return ad
	# 1. PFAnimationController2D (public property or child)
	var ac_prop: Variant = actor.get("anim_controller")
	if ac_prop is PFAnimationController2D and is_instance_valid(ac_prop):
		ad.hybrid_controller = ac_prop as PFAnimationController2D
	if ad.hybrid_controller == null:
		for ch in actor.get_children():
			if ch is PFAnimationController2D:
				ad.hybrid_controller = ch as PFAnimationController2D
				break
	# 2. PFMultiLegCreature2D (owner itself or child)
	if actor is PFMultiLegCreature2D:
		ad.multi_leg_creature = actor as PFMultiLegCreature2D
	else:
		for ch in actor.get_children():
			if ch is PFMultiLegCreature2D:
				ad.multi_leg_creature = ch as PFMultiLegCreature2D
				break
	# 3. AnimationPlayer
	for ch in actor.get_children():
		if ch is AnimationPlayer:
			ad.animation_player = ch as AnimationPlayer
			break
	# 4. AnimatedSprite2D
	for ch in actor.get_children():
		if ch is AnimatedSprite2D:
			ad.animated_sprite = ch as AnimatedSprite2D
			break
	return ad


func get_backend_kind() -> String:
	if hybrid_controller != null and is_instance_valid(hybrid_controller):
		return "hybrid"
	if multi_leg_creature != null and is_instance_valid(multi_leg_creature):
		return "procedural_creature"
	if animation_player != null and is_instance_valid(animation_player):
		return "animation_player"
	if animated_sprite != null and is_instance_valid(animated_sprite):
		return "animated_sprite"
	return "none"


func has_animation_backend() -> bool:
	return get_backend_kind() != "none"


func get_facing_sign() -> float:
	if hybrid_controller != null and is_instance_valid(hybrid_controller):
		return -1.0 if hybrid_controller.input_facing_left else 1.0
	if owner_actor != null and is_instance_valid(owner_actor):
		var fl: Variant = owner_actor.get("facing_left")
		if fl is bool:
			return -1.0 if bool(fl) else 1.0
		if animated_sprite != null and is_instance_valid(animated_sprite):
			return -1.0 if animated_sprite.flip_h else 1.0
		if owner_actor.scale.x < 0.0:
			return -1.0
	return 1.0


func get_current_frame_key() -> String:
	if hybrid_controller != null and is_instance_valid(hybrid_controller):
		var snap: Dictionary = hybrid_controller.get_final_animation_snapshot()
		return "%s:%d:%d" % [
			String(snap.get("active_clip", "")),
			int(snap.get("art_frame_index", -1)),
			int(hybrid_controller.display_mode),
		]
	if animated_sprite != null and is_instance_valid(animated_sprite):
		return "%s:%d" % [String(animated_sprite.animation), animated_sprite.frame]
	if animation_player != null and is_instance_valid(animation_player):
		return String(animation_player.current_animation)
	return "static"


## Возвращает логическую позицию именованного сокета/кости в мировых координатах (НЕ визуально квантованную! §23).
func get_logical_socket_world(socket_name: String, policy: PFHitboxDefinition.GeometrySourcePolicy = PFHitboxDefinition.GeometrySourcePolicy.LOGICAL_POSE) -> Dictionary:
	var fallback_pos: Vector2 = owner_actor.global_position if (owner_actor != null and is_instance_valid(owner_actor)) else Vector2.ZERO
	var fsign: float = get_facing_sign()

	# 1. Art-authored track (если явно выбрано разработчиком, §57)
	if policy == PFHitboxDefinition.GeometrySourcePolicy.ART_AUTHORED_TRACK and not authored_combat_tracks.is_empty():
		var clip_nm: String = ""
		var frame_idx: int = 0
		if animated_sprite != null and is_instance_valid(animated_sprite):
			clip_nm = String(animated_sprite.animation)
			frame_idx = animated_sprite.frame
		elif hybrid_controller != null and is_instance_valid(hybrid_controller):
			var snap_a: Dictionary = hybrid_controller.get_final_animation_snapshot()
			clip_nm = String(snap_a.get("active_clip", ""))
			frame_idx = int(snap_a.get("art_frame_index", 0))
		if authored_combat_tracks.has(clip_nm):
			var frames_d: Dictionary = authored_combat_tracks[clip_nm] as Dictionary
			if frames_d.has(frame_idx):
				var fdata: Dictionary = frames_d[frame_idx] as Dictionary
				var socks: Dictionary = fdata.get("sockets", {}) as Dictionary
				if socks.has(socket_name):
					var loc_p: Vector2 = socks[socket_name] as Vector2
					loc_p.x *= fsign
					return {"valid": true, "position": fallback_pos + loc_p, "source": "art_authored_track"}

	# 2. Hybrid Animation Controller (строго через публичный API get_logical_socket_world / get_authoritative_joint_world!)
	if hybrid_controller != null and is_instance_valid(hybrid_controller):
		if hybrid_controller.has_method("get_logical_socket_world"):
			var lpos: Vector2 = hybrid_controller.call("get_logical_socket_world", socket_name) as Vector2
			if lpos != Vector2.ZERO or fallback_pos == Vector2.ZERO:
				return {"valid": true, "position": lpos, "source": "logical_pose"}
		if hybrid_controller.has_method("get_authoritative_joint_world"):
			var jpos: Vector2 = hybrid_controller.call("get_authoritative_joint_world", socket_name) as Vector2
			if jpos != Vector2.ZERO or fallback_pos == Vector2.ZERO:
				return {"valid": true, "position": jpos, "source": "logical_pose"}

	# 3. Procedural Multi-Leg Creature (фактические решённые пост-IK координаты конечностей, §58!)
	if multi_leg_creature != null and is_instance_valid(multi_leg_creature):
		var leg_states: Array[Dictionary] = multi_leg_creature.get_leg_states()
		if not leg_states.is_empty():
			# Поддерживаем имена вида "limb_0_hip", "limb_0_knee", "limb_0_foot" или "claw" -> передняя лапа
			var idx: int = 0
			var part: String = "solved_foot_world"
			if socket_name.begins_with("limb_"):
				var toks: PackedStringArray = socket_name.split("_")
				if toks.size() >= 2:
					idx = clampi(int(toks[1]), 0, leg_states.size() - 1)
				if toks.size() >= 3:
					match toks[2]:
						"hip": part = "hip_world"
						"knee": part = "knee_world"
						_: part = "solved_foot_world"
			elif socket_name == "shoulder" or socket_name == "hip":
				part = "hip_world"
			elif socket_name == "elbow" or socket_name == "knee":
				part = "knee_world"
			else:
				part = "solved_foot_world"
			var st: Dictionary = leg_states[idx]
			return {
				"valid": true,
				"position": st.get(part, fallback_pos) as Vector2,
				"source": "procedural_solved_ik",
				"is_confirmed_support": bool(st.get("is_confirmed_support", false)),
			}

	# 4. Именованный дочерний Marker2D / Node2D на акторе (для AnimationPlayer / AnimatedSprite2D!)
	if owner_actor != null and is_instance_valid(owner_actor):
		var m := owner_actor.get_node_or_null(socket_name) as Node2D
		if m != null:
			return {"valid": true, "position": m.global_position, "source": "node_marker"}

	return {"valid": false, "position": fallback_pos, "source": "actor_origin_fallback"}


## Возвращает визуальную позицию сокета ТОЛЬКО для презентации (VFX, искры, шлейфы, §23).
func get_visual_socket_world(socket_name: String) -> Vector2:
	if hybrid_controller != null and is_instance_valid(hybrid_controller) and hybrid_controller.has_method("get_visual_socket_world"):
		return hybrid_controller.call("get_visual_socket_world", socket_name) as Vector2
	return get_logical_socket_world(socket_name).get("position", Vector2.ZERO) as Vector2


## Возвращает фактическую решённую сегментную пару конечности процедурного существа (knee -> solved_foot, §§58, 63).
## Гарантирует использование ТОЛЬКО фактических пост-IK координат (`solved_foot_world`), а не целевой запланированной точки!
func get_procedural_limb_segment(limb_index: int) -> Dictionary:
	if multi_leg_creature == null or not is_instance_valid(multi_leg_creature):
		return {"valid": false, "reason": "no_creature"}
	var states: Array[Dictionary] = multi_leg_creature.get_leg_states()
	if states.is_empty():
		return {"valid": false, "reason": "no_legs"}
	var idx: int = clampi(limb_index, 0, states.size() - 1)
	var st: Dictionary = states[idx]
	var diag: Dictionary = multi_leg_creature.get_diagnostics()
	var confirmed_cnt: int = int(diag.get("confirmed_support_count", 0))
	var limb_is_support: bool = bool(st.get("is_confirmed_support", false))
	var is_airborne_c: bool = bool(diag.get("is_airborne", false))
	var stable_for_attack: bool = (not is_airborne_c) and ((not limb_is_support) or (confirmed_cnt >= 3))
	var knee_p: Vector2 = st.get("knee_world", multi_leg_creature.global_position) as Vector2
	var solved_foot: Vector2 = st.get("solved_foot_world", multi_leg_creature.global_position) as Vector2
	return {
		"valid": true,
		"limb_index": idx,
		"start": knee_p,
		"end": solved_foot,
		"hip": st.get("hip_world", multi_leg_creature.global_position) as Vector2,
		"is_confirmed_support": limb_is_support,
		"is_airborne": is_airborne_c,
		"confirmed_support_count": confirmed_cnt,
		"stable_for_attack": stable_for_attack,
		"source": "procedural_solved_ik",
	}


## Запускает реакцию попадания для процедурного существа через публичный интерфейс PFMultiLegCreature2D (§43).
func trigger_procedural_hit_reaction(dir_x: float, strength: float, crouch_sec: float = 0.25) -> bool:
	if multi_leg_creature == null or not is_instance_valid(multi_leg_creature):
		return false
	multi_leg_creature.trigger_recoil(dir_x, strength)
	if crouch_sec > 0.0:
		multi_leg_creature.trigger_alert_crouch(crouch_sec)
	return true


## Владение боевыми переопределениями позы (§§27, 56): поддерживает составные Owner Tokens!
func push_pose_override(owner_token: Variant, params: Dictionary) -> void:
	var okey: String = PFCombatMovementAdapter.normalize_owner_key(owner_token)
	if okey.is_empty():
		return
	_override_seq += 1
	_active_pose_overrides[okey] = {"seq": _override_seq, "params": params.duplicate(true)}
	_apply_top_pose_override()


func pop_pose_override(owner_token: Variant) -> bool:
	var okey: String = PFCombatMovementAdapter.normalize_owner_key(owner_token)
	if not _active_pose_overrides.has(okey):
		return false
	_active_pose_overrides.erase(okey)
	_apply_top_pose_override()
	return true


func get_active_pose_override_count() -> int:
	return _active_pose_overrides.size()


func _apply_top_pose_override() -> void:
	if hybrid_controller == null or not is_instance_valid(hybrid_controller):
		return
	if _active_pose_overrides.is_empty():
		if hybrid_controller.has_method("set_procedural_override"):
			hybrid_controller.call("set_procedural_override", "combat_attack_pose", {})
		return
	var best_seq: int = -1
	var newest: Dictionary = {}
	for k in _active_pose_overrides.keys():
		var rec: Dictionary = _active_pose_overrides[k] as Dictionary
		if int(rec["seq"]) > best_seq:
			best_seq = int(rec["seq"])
			newest = rec["params"] as Dictionary
	if hybrid_controller.has_method("set_procedural_override"):
		hybrid_controller.call("set_procedural_override", "combat_attack_pose", newest)


## Запускает клип AnimatedSprite2D и выдаёт локальный playback token адаптера (§19).
func play_animated_sprite_clip(clip_name: String, speed: float = 1.0) -> int:
	if animated_sprite == null or not is_instance_valid(animated_sprite) or animated_sprite.sprite_frames == null:
		return 0
	if not animated_sprite.sprite_frames.has_animation(clip_name):
		return 0
	var tok: int = _next_local_playback_token
	_next_local_playback_token += 1
	_active_sprite_token = tok
	animated_sprite.speed_scale = speed
	animated_sprite.play(clip_name)
	return tok


func get_active_sprite_playback_token() -> int:
	return _active_sprite_token
