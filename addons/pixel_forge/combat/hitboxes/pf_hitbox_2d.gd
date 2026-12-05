@tool
class_name PFHitbox2D
extends RefCounted
## Прямой пространственный исполнитель Hitbox поверх PhysicsDirectSpaceState2D (Pixel Forge v5.1, §14).
##
## НЕ полагается на отложенные сигналы Area2D.area_entered (что критично для коротких окон атаки!).
## Поддерживает:
## - Circle, Rectangle, Capsule, Segment, Polygon;
## - Дедупликацию нескольких CollisionShape2D и выбор приоритетного PFHurtbox2D одной цели;
## - Фильтрацию по TeamPolicy, collision_mask, required_target_tags, blocked_target_tags, body_region.

static var _next_candidate_id: int = 1


static func allocate_candidate_id() -> int:
	var cid: int = _next_candidate_id
	_next_candidate_id += 1
	return cid


## Вычисляет мировую трансформацию статического/привязанного Hitbox с учётом разворота персонажа.
## В Top-Down режиме передайте `facing_vec` (ненулевой Vector2) — оффсет и сегмент повернутся в 360°/2D!
static func compute_world_transform(
	hb: PFHitboxDefinition,
	owner_actor: Node2D,
	anim_adapter: PFCombatAnimationAdapter,
	facing_sign: float,
	facing_vec: Vector2 = Vector2.ZERO
) -> Dictionary:
	var origin: Vector2 = owner_actor.global_position if (owner_actor != null and is_instance_valid(owner_actor)) else Vector2.ZERO
	var fsign: float = -1.0 if facing_sign < 0.0 else 1.0
	var use_2d_rot: bool = facing_vec.length_squared() > 0.0001
	var dir_2d: Vector2 = facing_vec.normalized() if use_2d_rot else Vector2(fsign, 0.0)
	var base_angle: float = dir_2d.angle() if use_2d_rot else 0.0
	var geom_src: String = "logical_pose"

	match hb.attachment_mode:
		PFHitboxDefinition.AttachmentMode.STATIC_WORLD:
			var rot_s: float = deg_to_rad(hb.local_rotation_deg)
			return {
				"transform": Transform2D(rot_s, hb.local_offset),
				"center": hb.local_offset,
				"direction": Vector2.RIGHT.rotated(rot_s),
				"seg_len": -1.0,
				"source": "static_world",
			}
		PFHitboxDefinition.AttachmentMode.SOCKET_BASED, PFHitboxDefinition.AttachmentMode.BONE_BASED:
			var sock_info: Dictionary = anim_adapter.get_logical_socket_world(hb.socket_end_name, hb.geometry_source_policy) if anim_adapter != null else {"valid": false, "position": origin}
			var sp: Vector2 = sock_info.get("position", origin) as Vector2
			geom_src = String(sock_info.get("source", "logical_pose"))
			var off: Vector2 = hb.local_offset
			if use_2d_rot:
				off = off.rotated(base_angle)
			elif hb.flip_x_with_facing:
				off.x *= fsign
			var rot_b: float = (base_angle + deg_to_rad(hb.local_rotation_deg)) if use_2d_rot else (deg_to_rad(hb.local_rotation_deg) * fsign)
			return {
				"transform": Transform2D(rot_b, sp + off),
				"center": sp + off,
				"direction": Vector2.RIGHT.rotated(rot_b) if use_2d_rot else Vector2(fsign, 0.0).rotated(rot_b),
				"seg_len": -1.0,
				"source": geom_src,
			}
		PFHitboxDefinition.AttachmentMode.SWEPT_SOCKET_PAIR:
			var s0: Dictionary = anim_adapter.get_logical_socket_world(hb.socket_start_name, hb.geometry_source_policy) if anim_adapter != null else {"valid": false, "position": origin}
			var s1: Dictionary = anim_adapter.get_logical_socket_world(hb.socket_end_name, hb.geometry_source_policy) if anim_adapter != null else {"valid": false, "position": origin}
			if bool(s0.get("valid", false)) and bool(s1.get("valid", false)):
				return build_segment_transform(s0["position"] as Vector2, s1["position"] as Vector2, String(s1.get("source", "logical_pose")))
			# Fallback при отсутствии сокетов — локальный сегмент с учётом направления
			var a_loc: Vector2 = hb.segment_start_local
			var b_loc: Vector2 = hb.segment_end_local
			if use_2d_rot:
				a_loc = a_loc.rotated(base_angle)
				b_loc = b_loc.rotated(base_angle)
			elif hb.flip_x_with_facing:
				a_loc.x *= fsign
				b_loc.x *= fsign
			return build_segment_transform(origin + a_loc, origin + b_loc, "local_segment_fallback")

	# ATTACHED_LOCAL / PERSISTENT_AREA / PROJECTILE
	if hb.shape_type == PFHitboxDefinition.ShapeType.SEGMENT:
		var p_a: Vector2 = hb.segment_start_local
		var p_b: Vector2 = hb.segment_end_local
		if use_2d_rot:
			p_a = p_a.rotated(base_angle)
			p_b = p_b.rotated(base_angle)
		elif hb.flip_x_with_facing:
			p_a.x *= fsign
			p_b.x *= fsign
		return build_segment_transform(origin + p_a, origin + p_b, "attached_local")

	var loc_off: Vector2 = hb.local_offset
	if use_2d_rot:
		loc_off = loc_off.rotated(base_angle)
	elif hb.flip_x_with_facing:
		loc_off.x *= fsign
	var rot_l: float = (base_angle + deg_to_rad(hb.local_rotation_deg)) if use_2d_rot else (deg_to_rad(hb.local_rotation_deg) * fsign)
	return {
		"transform": Transform2D(rot_l, origin + loc_off),
		"center": origin + loc_off,
		"direction": Vector2.RIGHT.rotated(rot_l) if use_2d_rot else Vector2(fsign, 0.0).rotated(rot_l),
		"seg_len": -1.0,
		"source": "attached_local",
	}


## Строит Transform2D капсулы (выровненной по локальной оси Y в Godot CapsuleShape2D) для мирового сегмента p0 -> p1.
static func build_segment_transform(p0: Vector2, p1: Vector2, source_name: String = "logical_pose") -> Dictionary:
	var mid: Vector2 = (p0 + p1) * 0.5
	var delta: Vector2 = p1 - p0
	var seg_len: float = delta.length()
	var dir: Vector2 = delta / seg_len if seg_len > 0.0001 else Vector2.RIGHT
	# В Godot CapsuleShape2D вытянута вдоль локальной оси +Y, поэтому угол = dir.angle() - PI/2
	var rot: float = dir.angle() - PI * 0.5
	return {
		"transform": Transform2D(rot, mid),
		"center": mid,
		"start": p0,
		"end": p1,
		"direction": dir,
		"seg_len": seg_len,
		"source": source_name,
	}


## Выполняет прямой физический запрос intersect_shape и извлекает отфильтрованных PFHitCandidate.
static func query_shape_candidates(
	space_state: PhysicsDirectSpaceState2D,
	shape: Shape2D,
	world_xf: Transform2D,
	hb: PFHitboxDefinition,
	owner_actor: Node,
	source_asc: Node,
	attack_dir: Vector2,
	window_id: String,
	contact_time_01: float,
	geometry_source: String,
	geometry_accuracy: String,
	sweep_samples: int = 1,
	geom_error_px: float = 0.0,
	rejected_out: Array[PFHitCandidate] = [],
	override_hitbox_id: String = "",
	override_hit_group: String = "",
	override_priority: int = -999999,
	override_dmg_mul: float = -1.0
) -> Array[PFHitCandidate]:
	var accepted: Array[PFHitCandidate] = []
	if space_state == null or shape == null or hb == null:
		return accepted

	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	params.transform = world_xf
	params.collision_mask = hb.collision_mask
	params.collide_with_areas = hb.collide_with_areas
	params.collide_with_bodies = hb.collide_with_bodies

	var owner_id: int = owner_actor.get_instance_id() if (owner_actor != null and is_instance_valid(owner_actor)) else 0
	var raw_hits: Array[Dictionary] = space_state.intersect_shape(params, 64)
	var eff_hb_id: String = override_hitbox_id if override_hitbox_id != "" else hb.hitbox_id
	var eff_group: String = override_hit_group if override_hit_group != "" else hb.hit_group
	var eff_prio: int = override_priority if override_priority != -999999 else hb.priority
	var eff_mul: float = override_dmg_mul if override_dmg_mul >= 0.0 else hb.damage_multiplier

	# Дедупликация по (entity_id, hurtbox_id) внутри одного запроса
	var seen_pairs: Dictionary = {}
	for hit_d in raw_hits:
		var col_obj: Object = hit_d.get("collider", null)
		if col_obj == null or not is_instance_valid(col_obj):
			continue
		var hurtbox: PFHurtbox2D = col_obj as PFHurtbox2D
		var target_entity: Node = null
		var target_asc: Node = null
		var target_combat: Node = null
		var hb_region: String = "body.torso"
		var hb_hurt_id: String = "body"
		var hb_hurt_prio: int = 10

		if hurtbox != null:
			if not hurtbox.is_hurtbox_active():
				continue
			target_entity = hurtbox.get_owner_entity()
			target_asc = hurtbox.get_asc()
			target_combat = hurtbox.get_combat_component()
			hb_region = hurtbox.body_region
			hb_hurt_id = hurtbox.hurtbox_id
			hb_hurt_prio = hurtbox.hurtbox_priority
		elif col_obj is Node:
			target_entity = col_obj as Node
			target_asc = PFTargetingQuery2D.resolve_asc_for_node(target_entity)
			target_combat = PFHurtbox2D.resolve_combat_for_node(target_entity)
		else:
			continue

		if target_entity == null or not is_instance_valid(target_entity):
			continue
		var tgt_eid: int = target_entity.get_instance_id()
		if tgt_eid == owner_id and hb.team_policy != PFTargetingQuery2D.TeamPolicy.ANY:
			continue

		var pair_key: String = "%d:%s" % [tgt_eid, hb_hurt_id]
		if seen_pairs.has(pair_key):
			continue
		seen_pairs[pair_key] = true

		var cand := PFHitCandidate.new()
		cand.candidate_id = allocate_candidate_id()
		cand.target_entity = target_entity
		cand.target_entity_id = tgt_eid
		cand.target_stable_id = String(target_asc.call("get_stable_actor_key")) if (target_asc != null and target_asc.has_method("get_stable_actor_key")) else String(target_entity.name)
		cand.target_asc = target_asc
		cand.target_combat = target_combat
		cand.hitbox_definition = hb
		cand.hitbox_id = eff_hb_id
		cand.hit_group = eff_group
		cand.hitbox_priority = eff_prio
		cand.damage_multiplier = eff_mul
		cand.hurtbox = hurtbox
		cand.hurtbox_id = hb_hurt_id
		cand.body_region = hb_region
		cand.hurtbox_priority = hb_hurt_prio
		cand.collider_object = col_obj
		cand.attack_direction = attack_dir.normalized() if attack_dir.length() > 0.001 else Vector2.RIGHT
		var tgt_pos: Vector2 = (hurtbox.global_position if hurtbox != null else (target_entity as Node2D).global_position) if target_entity is Node2D else world_xf.origin
		cand.contact_position = (world_xf.origin + tgt_pos) * 0.5
		var to_src: Vector2 = world_xf.origin - tgt_pos
		cand.contact_normal = to_src.normalized() if to_src.length() > 0.001 else -cand.attack_direction
		cand.contact_time_01 = contact_time_01
		cand.geometry_source = geometry_source
		cand.geometry_accuracy = geometry_accuracy
		cand.sweep_sample_count = sweep_samples
		cand.estimated_geom_error_px = geom_error_px
		cand.window_id = window_id

		# Фильтры команды, тегов и областей тела
		var rej: String = _validate_candidate_filters(hb, source_asc, target_asc, hurtbox, owner_id, tgt_eid)
		if rej != "":
			cand.rejected_reason = rej
			rejected_out.append(cand)
			continue
		accepted.append(cand)

	return accepted


static func _validate_candidate_filters(
	hb: PFHitboxDefinition,
	source_asc: Node,
	target_asc: Node,
	hurtbox: PFHurtbox2D,
	owner_id: int,
	tgt_eid: int
) -> String:
	# 1. Фильтры областей тела (body.head / body.armor / ...)
	if hurtbox != null:
		if not hb.allowed_hurtbox_regions.is_empty():
			var ok_reg: bool = false
			for reg in hb.allowed_hurtbox_regions:
				if PFGameplayTagContainer.tag_matches_hierarchy(hurtbox.body_region, String(reg)):
					ok_reg = true
					break
			if not ok_reg:
				return "hurtbox_region_not_allowed"
		for blk_reg in hb.blocked_hurtbox_regions:
			if PFGameplayTagContainer.tag_matches_hierarchy(hurtbox.body_region, String(blk_reg)):
				return "hurtbox_region_blocked"

	# 2. TeamPolicy (единые правила с PFTargetingQuery2D)
	if hb.team_policy != PFTargetingQuery2D.TeamPolicy.ANY:
		var src_team: String = _resolve_team_tag(source_asc)
		var tgt_team: String = _resolve_team_tag(target_asc)
		if hb.team_policy == PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY:
			if tgt_eid == owner_id:
				return "self_excluded"
			if src_team != "" and tgt_team != "" and src_team == tgt_team:
				return "same_team"
		elif hb.team_policy == PFTargetingQuery2D.TeamPolicy.ALLIES_ONLY:
			if src_team == "" or tgt_team == "" or src_team != tgt_team:
				return "not_ally"

	# 3. Required / Blocked target tags (строгое требование ASC при required_target_tags!)
	if not hb.required_target_tags.is_empty():
		if target_asc == null or not target_asc.has_method("has_all_tags"):
			return "missing_target_asc_for_required_tags"
		if not bool(target_asc.call("has_all_tags", hb.required_target_tags, false)):
			return "required_target_tag_missing"
	if not hb.blocked_target_tags.is_empty() and target_asc != null and target_asc.has_method("has_any_tag"):
		if bool(target_asc.call("has_any_tag", hb.blocked_target_tags, false)):
			return "blocked_target_tag"
	return ""


static func _resolve_team_tag(asc: Node) -> String:
	if asc == null or not is_instance_valid(asc) or not asc.has_method("has_tag"):
		return ""
	if bool(asc.call("has_tag", "team.player")):
		return "team.player"
	if bool(asc.call("has_tag", "team.enemy")):
		return "team.enemy"
	if bool(asc.call("has_tag", "team.neutral")):
		return "team.neutral"
	return ""
