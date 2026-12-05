@tool
class_name PFCombatAnimationAdapter
extends RefCounted
## Universal Combat Animation & Socket Geometry Adapter (Pixel Forge v2.0).
##
## Works cleanly with frame-by-frame sprite animation in both Side-View and Top-Down 2D:
## 1. PFLayeredAnimator2D (multi-layer frame-by-frame clips, 4/8-dir directional sockets & hitboxes);
## 2. Standard Godot AnimationPlayer (+ optional child Marker2D sockets);
## 3. Standard Godot AnimatedSprite2D (+ optional child Marker2D sockets);
## 4. Animation-less actors (pure hitbox/collider actors).

var owner_actor: Node2D = null
var layered_animator: PFLayeredAnimator2D = null
var animation_player: AnimationPlayer = null
var animated_sprite: AnimatedSprite2D = null

## Optional manually authored per-frame combat tracks:
## clip_name -> frame_index -> { "sockets": { name -> Vector2 }, "hitboxes": Array[Dictionary] }
var authored_combat_tracks: Dictionary = {}

## Active combat override tokens (kept for API compatibility with PFCombatComponent).
var _active_pose_overrides: Dictionary = {}
var _override_seq: int = 0
var _next_local_playback_token: int = 1
var _active_sprite_token: int = 0


static func auto_discover(actor: Node) -> PFCombatAnimationAdapter:
	var ad := PFCombatAnimationAdapter.new()
	ad.owner_actor = actor as Node2D
	if actor == null or not is_instance_valid(actor):
		return ad
	# 1. PFLayeredAnimator2D (public property or child)
	var la_prop: Variant = actor.get("layered_animator")
	if la_prop is PFLayeredAnimator2D and is_instance_valid(la_prop):
		ad.layered_animator = la_prop as PFLayeredAnimator2D
	if ad.layered_animator == null:
		for ch in actor.get_children():
			if ch is PFLayeredAnimator2D:
				ad.layered_animator = ch as PFLayeredAnimator2D
				break
	# 2. AnimationPlayer
	for ch in actor.get_children():
		if ch is AnimationPlayer:
			ad.animation_player = ch as AnimationPlayer
			break
	# 3. AnimatedSprite2D
	for ch in actor.get_children():
		if ch is AnimatedSprite2D:
			ad.animated_sprite = ch as AnimatedSprite2D
			break
	return ad


func get_backend_kind() -> String:
	if layered_animator != null and is_instance_valid(layered_animator):
		return "layered_sprite"
	if animation_player != null and is_instance_valid(animation_player):
		return "animation_player"
	if animated_sprite != null and is_instance_valid(animated_sprite):
		return "animated_sprite"
	return "none"


func has_animation_backend() -> bool:
	return get_backend_kind() != "none"


func get_facing_direction() -> Vector2:
	if layered_animator != null and is_instance_valid(layered_animator):
		return layered_animator.get_facing_direction()
	if owner_actor != null and is_instance_valid(owner_actor):
		var fv: Variant = owner_actor.get("facing_direction")
		if fv is Vector2 and (fv as Vector2).length_squared() > 0.0001:
			return (fv as Vector2).normalized()
		var fl: Variant = owner_actor.get("facing_left")
		if fl is bool:
			return Vector2.LEFT if bool(fl) else Vector2.RIGHT
		if animated_sprite != null and is_instance_valid(animated_sprite):
			return Vector2.LEFT if animated_sprite.flip_h else Vector2.RIGHT
		if owner_actor.scale.x < 0.0:
			return Vector2.LEFT
	return Vector2.RIGHT


func get_facing_sign() -> float:
	var d: Vector2 = get_facing_direction()
	if absf(d.x) > 0.001:
		return -1.0 if d.x < 0.0 else 1.0
	if layered_animator != null and is_instance_valid(layered_animator):
		return layered_animator.get_facing_sign()
	return 1.0


func get_current_frame_key() -> String:
	if layered_animator != null and is_instance_valid(layered_animator):
		return "%s:%s:%d" % [
			layered_animator.get_current_clip_name(),
			layered_animator.get_direction_key(),
			layered_animator.get_current_frame(),
		]
	if animated_sprite != null and is_instance_valid(animated_sprite):
		return "%s:%d" % [String(animated_sprite.animation), animated_sprite.frame]
	if animation_player != null and is_instance_valid(animation_player):
		return String(animation_player.current_animation)
	return "static"


## Returns active art-authored hitboxes from the current PFLayeredAnimator2D frame (if defined in clip/JSON).
func get_active_clip_hitboxes() -> Array[Dictionary]:
	if layered_animator != null and is_instance_valid(layered_animator):
		return layered_animator.get_active_hitboxes()
	return []


## Returns logical world-space position of a named socket (for hitboxes & combat targeting).
func get_logical_socket_world(
	socket_name: String,
	policy: PFHitboxDefinition.GeometrySourcePolicy = PFHitboxDefinition.GeometrySourcePolicy.LOGICAL_POSE
) -> Dictionary:
	var fallback_pos: Vector2 = owner_actor.global_position if (owner_actor != null and is_instance_valid(owner_actor)) else Vector2.ZERO
	var fsign: float = get_facing_sign()

	# 1. Explicit art-authored combat track dictionary (if populated)
	if policy == PFHitboxDefinition.GeometrySourcePolicy.ART_AUTHORED_TRACK and not authored_combat_tracks.is_empty():
		var clip_nm: String = ""
		var frame_idx: int = 0
		if layered_animator != null and is_instance_valid(layered_animator):
			clip_nm = layered_animator.get_current_clip_name()
			frame_idx = layered_animator.get_current_frame()
		elif animated_sprite != null and is_instance_valid(animated_sprite):
			clip_nm = String(animated_sprite.animation)
			frame_idx = animated_sprite.frame
		if authored_combat_tracks.has(clip_nm):
			var frames_d: Dictionary = authored_combat_tracks[clip_nm] as Dictionary
			if frames_d.has(frame_idx):
				var fdata: Dictionary = frames_d[frame_idx] as Dictionary
				var socks: Dictionary = fdata.get("sockets", {}) as Dictionary
				if socks.has(socket_name):
					var loc_p: Vector2 = socks[socket_name] as Vector2
					loc_p.x *= fsign
					return {"valid": true, "position": fallback_pos + loc_p, "source": "art_authored_track"}

	# 2. PFLayeredAnimator2D per-frame directional sockets
	if layered_animator != null and is_instance_valid(layered_animator):
		var sinfo: Dictionary = layered_animator.get_socket_world(socket_name)
		if bool(sinfo.get("found", false)):
			return {
				"valid": true,
				"position": sinfo.get("world_pos", fallback_pos) as Vector2,
				"source": "sprite_clip_socket",
			}

	# 3. Named child Marker2D / Node2D on owner actor (AnimationPlayer / AnimatedSprite2D)
	if owner_actor != null and is_instance_valid(owner_actor):
		var m := owner_actor.get_node_or_null(socket_name) as Node2D
		if m != null:
			return {"valid": true, "position": m.global_position, "source": "node_marker"}

	return {"valid": false, "position": fallback_pos, "source": "actor_origin_fallback"}


## Returns visual world-space socket position for VFX / sparks / trails.
func get_visual_socket_world(socket_name: String) -> Vector2:
	return get_logical_socket_world(socket_name).get("position", Vector2.ZERO) as Vector2


## Retained lightweight pose-override token tracking for combat action compatibility.
func push_pose_override(owner_token: Variant, params: Dictionary) -> void:
	var okey: String = PFCombatMovementAdapter.normalize_owner_key(owner_token)
	if okey.is_empty():
		return
	_override_seq += 1
	_active_pose_overrides[okey] = {"seq": _override_seq, "params": params.duplicate(true)}


func pop_pose_override(owner_token: Variant) -> bool:
	var okey: String = PFCombatMovementAdapter.normalize_owner_key(owner_token)
	if not _active_pose_overrides.has(okey):
		return false
	_active_pose_overrides.erase(okey)
	return true


func get_active_pose_override_count() -> int:
	return _active_pose_overrides.size()


## Plays a clip on AnimatedSprite2D and returns a local playback token.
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
