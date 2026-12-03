@tool
class_name PFGameplayCueManager
extends Node
## Менеджер презентации Gameplay Cues с привязкой к модулям Pixel Forge (Pixel Forge v5.0).
##
## Принципы:
## - 100% односторонняя зависимость: GAS вызывает Cue, но отключение `cues_enabled = false` или
##   `global_cues_enabled = false` не меняет ни одного числа в геймплейной симуляции!
## - Reference counting для разделяемых длительных Cues (SHARED_PER_TARGET / SHARED_PER_SOURCE / UNIQUE_GLOBAL).
## - Привязка к Visual Sockets через PFAbilityAnimationAdapter с честной политикой fallback.
## - Presentation Context Scoping: NPC-кью с LOCAL_ACTOR никогда не трясут камеру игрока.

signal cue_executed(cue_tag: String, context: PFGameplayContext)
signal cue_added(cue_handle: int, cue_tag: String, ref_count: int)
signal cue_updated(cue_handle: int, cue_tag: String, params: Dictionary)
signal cue_removed(cue_handle: int, cue_tag: String)

## Глобальный переключатель презентации (позволяет доказать независимость логики от визуала в QA!).
static var global_cues_enabled: bool = true

@export var cues_enabled: bool = true
@export var is_local_player: bool = false
@export var cue_library: Array[PFGameplayCue] = []

## Опциональные ссылки на визуальные/аудио узлы сцены (подключаются мягко, можно оставить пустыми).
@export var vfx_parent_path: NodePath = NodePath("")
@export var skin_node_path: NodePath = NodePath("")
@export var trail_node_path: NodePath = NodePath("")
@export var afterimage_node_path: NodePath = NodePath("")
@export var audio_node_path: NodePath = NodePath("")
@export var camera_node_path: NodePath = NodePath("")
@export var juice_node_path: NodePath = NodePath("")
@export var foliage_node_path: NodePath = NodePath("")
@export var decal_node_path: NodePath = NodePath("")
@export var ui_banner_node_path: NodePath = NodePath("")

var _registry: Dictionary = {}          # normalized cue_tag -> PFGameplayCue
var _active_cues: Dictionary = {}       # cue_handle: int -> Dictionary (persistent state)
var _handle_to_shared: Dictionary = {}  # client_handle: int -> shared_key: String
var _shared_entries: Dictionary = {}    # shared_key: String -> {handle, ref_count, cue, ...}
var _owner_handles: Dictionary = {}     # owner_key: String -> Array[int]
var _transient_nodes: Array[Dictionary] = [] # {node, ttl}
var _next_handle: int = 1
var _total_executed: int = 0
var _total_suppressed: int = 0
var _animation_adapter: PFAbilityAnimationAdapter = null

var _vfx_parent: Node2D = null
var _skin_node: Node = null
var _trail_node: Node = null
var _afterimage_node: Node = null
var _audio_node: Node = null
var _camera_node: Node = null
var _juice_node: Node = null
var _foliage_node: Node = null
var _decal_node: Node = null
var _ui_banner_node: Node = null


func _ready() -> void:
	for c in cue_library:
		if c != null:
			register_cue(c)
	_resolve_node_paths()


func _resolve_node_paths() -> void:
	if not vfx_parent_path.is_empty():
		_vfx_parent = get_node_or_null(vfx_parent_path) as Node2D
	if not skin_node_path.is_empty():
		_skin_node = get_node_or_null(skin_node_path)
	if not trail_node_path.is_empty():
		_trail_node = get_node_or_null(trail_node_path)
	if not afterimage_node_path.is_empty():
		_afterimage_node = get_node_or_null(afterimage_node_path)
	if not audio_node_path.is_empty():
		_audio_node = get_node_or_null(audio_node_path)
	if not camera_node_path.is_empty():
		_camera_node = get_node_or_null(camera_node_path)
	if not juice_node_path.is_empty():
		_juice_node = get_node_or_null(juice_node_path)
	if not foliage_node_path.is_empty():
		_foliage_node = get_node_or_null(foliage_node_path)
	if not decal_node_path.is_empty():
		_decal_node = get_node_or_null(decal_node_path)
	if not ui_banner_node_path.is_empty():
		_ui_banner_node = get_node_or_null(ui_banner_node_path)


func bind_presentation_nodes(nodes: Dictionary) -> void:
	if nodes.has("vfx_parent"):
		_vfx_parent = nodes["vfx_parent"] as Node2D
	if nodes.has("skin"):
		_skin_node = nodes["skin"] as Node
	if nodes.has("trail"):
		_trail_node = nodes["trail"] as Node
	if nodes.has("afterimage"):
		_afterimage_node = nodes["afterimage"] as Node
	if nodes.has("audio"):
		_audio_node = nodes["audio"] as Node
	if nodes.has("camera"):
		_camera_node = nodes["camera"] as Node
	if nodes.has("juice"):
		_juice_node = nodes["juice"] as Node
	if nodes.has("foliage"):
		_foliage_node = nodes["foliage"] as Node
	if nodes.has("decal"):
		_decal_node = nodes["decal"] as Node
	if nodes.has("ui_banner"):
		_ui_banner_node = nodes["ui_banner"] as Node


func bind_animation_adapter(adapter: PFAbilityAnimationAdapter) -> void:
	_animation_adapter = adapter


func register_cue(cue: PFGameplayCue) -> void:
	if cue == null or cue.cue_tag.strip_edges().is_empty():
		return
	var norm: String = PFGameplayTagContainer.normalize_tag(cue.cue_tag)
	_registry[norm] = cue


func get_cue(cue_tag: String) -> PFGameplayCue:
	var norm: String = PFGameplayTagContainer.normalize_tag(cue_tag)
	return _registry.get(norm, null) as PFGameplayCue


func _resolve_cue(cue_or_tag: Variant) -> PFGameplayCue:
	if cue_or_tag is PFGameplayCue:
		return cue_or_tag as PFGameplayCue
	if cue_or_tag is String:
		return get_cue(String(cue_or_tag))
	return null


func _is_presentation_active() -> bool:
	return cues_enabled and global_cues_enabled


func _process(delta: float) -> void:
	step_cues(delta)


func step_cues(dt: float) -> void:
	if dt <= 0.0:
		return
	# Обновляем временные (burst) визуальные узлы (например, transient PFLight2D)
	for i in range(_transient_nodes.size() - 1, -1, -1):
		var rec: Dictionary = _transient_nodes[i]
		var n: Variant = rec.get("node", null)
		var ttl: float = float(rec.get("ttl", 0.0)) - dt
		rec["ttl"] = ttl
		if n is Node and is_instance_valid(n):
			var init_ttl: float = maxf(0.01, float(rec.get("init_ttl", 0.2)))
			var ratio: float = clampf(ttl / init_ttl, 0.0, 1.0)
			if rec.has("base_energy") and n.get("energy") != null:
				n.set("energy", float(rec["base_energy"]) * ratio)
			if ttl <= 0.0:
				(n as Node).queue_free()
				_transient_nodes.remove_at(i)
		else:
			_transient_nodes.remove_at(i)

	# Обновляем позиции длительных Cues с FOLLOW_SOCKET / FOLLOW_TARGET
	for h in _active_cues.keys():
		var st: Dictionary = _active_cues[h] as Dictionary
		var cue: PFGameplayCue = st["cue"] as PFGameplayCue
		var ctx: PFGameplayContext = st["context"] as PFGameplayContext
		if cue == null:
			continue
		if cue.attachment_mode == PFGameplayCue.AttachmentMode.FOLLOW_SOCKET or cue.attachment_mode == PFGameplayCue.AttachmentMode.FOLLOW_TARGET:
			var pos_info: Dictionary = _resolve_cue_position(cue, ctx)
			if bool(pos_info["valid"]):
				var p: Vector2 = pos_info["pos"] as Vector2
				st["last_position"] = p
				for sn in (st["spawned_nodes"] as Array):
					if sn is Node2D and is_instance_valid(sn):
						(sn as Node2D).global_position = p


func execute_cue(cue_or_tag: Variant, context: PFGameplayContext = null, params: Dictionary = {}) -> bool:
	var cue: PFGameplayCue = _resolve_cue(cue_or_tag)
	var tag_name: String = cue.cue_tag if cue != null else (String(cue_or_tag) if cue_or_tag is String else "")
	var ctx: PFGameplayContext = context if context != null else PFGameplayContext.new()
	if not _is_presentation_active():
		_total_suppressed += 1
		return false
	_total_executed += 1
	if cue != null:
		var pos_info: Dictionary = _resolve_cue_position(cue, ctx)
		if bool(pos_info["valid"]):
			_trigger_instant_presentation(cue, ctx, pos_info["pos"] as Vector2, params)
	cue_executed.emit(PFGameplayTagContainer.normalize_tag(tag_name), ctx)
	return true


func add_cue(
	cue_or_tag: Variant,
	context: PFGameplayContext = null,
	owner_handle: Variant = null,
	params: Dictionary = {}
) -> int:
	var cue: PFGameplayCue = _resolve_cue(cue_or_tag)
	var tag_name: String = PFGameplayTagContainer.normalize_tag(cue.cue_tag if cue != null else (String(cue_or_tag) if cue_or_tag is String else ""))
	if tag_name.is_empty():
		return 0
	var ctx: PFGameplayContext = context if context != null else PFGameplayContext.new()

	var client_handle: int = _next_handle
	_next_handle += 1
	var owner_key: String = _make_owner_key(owner_handle)
	if owner_key != "":
		if not _owner_handles.has(owner_key):
			_owner_handles[owner_key] = []
		(_owner_handles[owner_key] as Array).append(client_handle)

	var shared_key: String = _compute_shared_key(cue, tag_name, ctx)
	if shared_key != "" and _shared_entries.has(shared_key):
		var sh: Dictionary = _shared_entries[shared_key] as Dictionary
		sh["ref_count"] = int(sh["ref_count"]) + 1
		var primary_h: int = int(sh["primary_handle"])
		_handle_to_shared[client_handle] = shared_key
		if _active_cues.has(primary_h):
			(_active_cues[primary_h] as Dictionary)["ref_count"] = int(sh["ref_count"])
			if not params.is_empty():
				_apply_cue_update(_active_cues[primary_h] as Dictionary, params)
		cue_added.emit(client_handle, tag_name, int(sh["ref_count"]))
		return client_handle

	var spawned: Array[Node] = []
	var last_pos: Vector2 = ctx.get_target_world_position()
	var pos_source: String = "suppressed"
	if _is_presentation_active() and cue != null:
		var pos_info: Dictionary = _resolve_cue_position(cue, ctx)
		pos_source = String(pos_info["source"])
		if bool(pos_info["valid"]):
			last_pos = pos_info["pos"] as Vector2
			spawned = _spawn_persistent_presentation(cue, ctx, last_pos, params)
	elif not _is_presentation_active():
		_total_suppressed += 1

	_active_cues[client_handle] = {
		"handle": client_handle,
		"cue_tag": tag_name,
		"cue": cue,
		"context": ctx,
		"owner_key": owner_key,
		"shared_key": shared_key,
		"ref_count": 1,
		"params": params.duplicate(true),
		"spawned_nodes": spawned,
		"last_position": last_pos,
		"pos_source": pos_source,
	}
	if shared_key != "":
		_shared_entries[shared_key] = {
			"primary_handle": client_handle,
			"ref_count": 1,
		}
		_handle_to_shared[client_handle] = shared_key

	cue_added.emit(client_handle, tag_name, 1)
	return client_handle


func update_cue(cue_handle: int, params: Dictionary) -> bool:
	var primary_h: int = _resolve_primary_handle(cue_handle)
	if primary_h <= 0 or not _active_cues.has(primary_h):
		return false
	var st: Dictionary = _active_cues[primary_h] as Dictionary
	for k in params.keys():
		(st["params"] as Dictionary)[k] = params[k]
	if _is_presentation_active():
		_apply_cue_update(st, params)
	cue_updated.emit(cue_handle, String(st["cue_tag"]), params.duplicate(true))
	return true


func remove_cue(cue_handle: int) -> bool:
	if cue_handle <= 0:
		return false

	# Убираем клиентский handle из _owner_handles
	for ok in _owner_handles.keys():
		var arr: Array = _owner_handles[ok] as Array
		if arr.has(cue_handle):
			arr.erase(cue_handle)
			if arr.is_empty():
				_owner_handles.erase(ok)
			break

	if _handle_to_shared.has(cue_handle):
		var skey: String = String(_handle_to_shared[cue_handle])
		_handle_to_shared.erase(cue_handle)
		if _shared_entries.has(skey):
			var sh: Dictionary = _shared_entries[skey] as Dictionary
			var new_rc: int = maxi(0, int(sh["ref_count"]) - 1)
			sh["ref_count"] = new_rc
			var primary_h: int = int(sh["primary_handle"])
			if new_rc > 0:
				if _active_cues.has(primary_h):
					(_active_cues[primary_h] as Dictionary)["ref_count"] = new_rc
				return true
			_shared_entries.erase(skey)
			return _destroy_active_cue(primary_h)
		return false

	return _destroy_active_cue(cue_handle)


func _destroy_active_cue(primary_handle: int) -> bool:
	if not _active_cues.has(primary_handle):
		return false
	var st: Dictionary = _active_cues[primary_handle] as Dictionary
	_active_cues.erase(primary_handle)
	var tag_name: String = String(st["cue_tag"])
	var cue: PFGameplayCue = st["cue"] as PFGameplayCue

	for sn in (st["spawned_nodes"] as Array):
		if sn is Node and is_instance_valid(sn):
			(sn as Node).queue_free()
	(st["spawned_nodes"] as Array).clear()

	# Снимаем устойчивые изменения кожи/материала/трейла
	if cue != null and _is_presentation_active():
		if cue.tint_enabled and _skin_node != null and is_instance_valid(_skin_node) and _skin_node is CanvasItem:
			(_skin_node as CanvasItem).modulate = Color.WHITE
		if absf(cue.wetness_delta) > 0.001 and _skin_node != null and is_instance_valid(_skin_node):
			if _skin_node.get("wetness") != null:
				_skin_node.set("wetness", clampf(float(_skin_node.get("wetness")) - cue.wetness_delta, 0.0, 1.0))

	cue_removed.emit(primary_handle, tag_name)
	return true


func remove_all_for_owner(owner_handle: Variant) -> int:
	var okey: String = _make_owner_key(owner_handle)
	if okey == "" or not _owner_handles.has(okey):
		return 0
	var list_copy: Array = (_owner_handles[okey] as Array).duplicate()
	var cnt: int = 0
	for h in list_copy:
		if remove_cue(int(h)):
			cnt += 1
	return cnt


func clear_all_cues() -> void:
	for h in _active_cues.keys().duplicate():
		_destroy_active_cue(int(h))
	_shared_entries.clear()
	_handle_to_shared.clear()
	_owner_handles.clear()
	for rec in _transient_nodes:
		var n: Variant = rec.get("node", null)
		if n is Node and is_instance_valid(n):
			(n as Node).queue_free()
	_transient_nodes.clear()


func _resolve_primary_handle(client_handle: int) -> int:
	if _active_cues.has(client_handle):
		return client_handle
	if _handle_to_shared.has(client_handle):
		var skey: String = String(_handle_to_shared[client_handle])
		if _shared_entries.has(skey):
			return int((_shared_entries[skey] as Dictionary)["primary_handle"])
	return 0


func _compute_shared_key(cue: PFGameplayCue, tag_name: String, ctx: PFGameplayContext) -> String:
	if cue == null:
		return ""
	match cue.stack_policy:
		PFGameplayCue.StackPolicy.INDEPENDENT:
			return ""
		PFGameplayCue.StackPolicy.SHARED_PER_TARGET:
			var t: Node = ctx.get_valid_target_node()
			var tid: int = t.get_instance_id() if t != null else get_instance_id()
			return "tgt:%d:%s" % [tid, tag_name]
		PFGameplayCue.StackPolicy.SHARED_PER_SOURCE:
			var s: Node = ctx.get_valid_source_node()
			var sid: int = s.get_instance_id() if s != null else get_instance_id()
			return "src:%d:%s" % [sid, tag_name]
		PFGameplayCue.StackPolicy.UNIQUE_GLOBAL:
			return "uniq:" + tag_name
	return ""


func _resolve_cue_position(cue: PFGameplayCue, ctx: PFGameplayContext) -> Dictionary:
	var offset: Vector2 = cue.offset_px
	var want_socket: bool = (
		cue.attachment_mode == PFGameplayCue.AttachmentMode.SPAWN_AT_SOCKET
		or cue.attachment_mode == PFGameplayCue.AttachmentMode.FOLLOW_SOCKET
	) and cue.socket_name != ""

	if want_socket:
		# 1. Visual Socket (через адаптер)
		if _animation_adapter != null and _animation_adapter.is_valid():
			var vs: Dictionary = _animation_adapter.get_socket_world(cue.socket_name, true)
			if bool(vs.get("found", false)):
				return {"valid": true, "pos": (vs["world_pos"] as Vector2) + offset, "source": String(vs["source"])}
		# 2. Политика fallback
		match cue.socket_fallback:
			PFGameplayCue.SocketFallbackPolicy.LOGICAL_SOCKET:
				if _animation_adapter != null and _animation_adapter.is_valid():
					var ls: Dictionary = _animation_adapter.get_socket_world(cue.socket_name, false)
					if bool(ls.get("found", false)):
						return {"valid": true, "pos": (ls["world_pos"] as Vector2) + offset, "source": "logical_socket_fallback"}
				return {"valid": true, "pos": ctx.get_target_world_position() + offset, "source": "actor_origin_fallback"}
			PFGameplayCue.SocketFallbackPolicy.ACTOR_ORIGIN:
				return {"valid": true, "pos": ctx.get_target_world_position() + offset, "source": "actor_origin_fallback"}
			PFGameplayCue.SocketFallbackPolicy.EVENT_POSITION:
				if ctx.metadata.has("event_socket_world_visual") and ctx.metadata["event_socket_world_visual"] is Vector2:
					return {"valid": true, "pos": (ctx.metadata["event_socket_world_visual"] as Vector2) + offset, "source": "event_visual_socket_fallback"}
				return {"valid": true, "pos": (ctx.hit_position if ctx.has_hit_position else ctx.get_target_world_position()) + offset, "source": "event_position_fallback"}
			PFGameplayCue.SocketFallbackPolicy.SKIP_CUE:
				return {"valid": false, "pos": Vector2.ZERO, "source": "skipped_missing_socket"}

	if cue.attachment_mode == PFGameplayCue.AttachmentMode.SPAWN_AT_WORLD:
		if ctx.metadata.has("event_socket_world_visual") and ctx.metadata["event_socket_world_visual"] is Vector2:
			return {"valid": true, "pos": (ctx.metadata["event_socket_world_visual"] as Vector2) + offset, "source": "event_visual_world_position"}
		if ctx.has_hit_position:
			return {"valid": true, "pos": ctx.hit_position + offset, "source": "world_hit_position"}
	return {"valid": true, "pos": ctx.get_target_world_position() + offset, "source": "target_origin"}


func _allows_camera_and_juice(cue: PFGameplayCue, ctx: PFGameplayContext) -> bool:
	var scope: PFGameplayContext.PresentationScope = cue.presentation_scope
	if ctx != null and ctx.presentation_scope == PFGameplayContext.PresentationScope.GLOBAL_CAMERA:
		scope = PFGameplayContext.PresentationScope.GLOBAL_CAMERA
	match scope:
		PFGameplayContext.PresentationScope.GLOBAL_CAMERA:
			return true
		PFGameplayContext.PresentationScope.LOCAL_PLAYER_ONLY:
			return is_local_player
		PFGameplayContext.PresentationScope.LOCAL_ACTOR:
			return is_local_player
		PFGameplayContext.PresentationScope.WORLD_POSITION:
			return is_local_player
	return false


func _get_spawn_parent() -> Node:
	if _vfx_parent != null and is_instance_valid(_vfx_parent) and _vfx_parent.is_inside_tree():
		return _vfx_parent
	var p: Node = get_parent()
	if p != null and p.is_inside_tree():
		return p
	return self if is_inside_tree() else null


func _trigger_instant_presentation(cue: PFGameplayCue, ctx: PFGameplayContext, world_pos: Vector2, params: Dictionary) -> void:
	var intensity: float = maxf(0.2, float(params.get("intensity", 1.0)))
	var parent_n: Node = _get_spawn_parent()

	# 1. Pixel VFX & Shockwave
	if cue.vfx_enabled and parent_n != null:
		var burst_n: int = maxi(1, int(roundf(float(cue.vfx_burst_count) * intensity)))
		var vfx_emit: Node = _find_child_with_method(parent_n, "burst")
		if vfx_emit != null:
			vfx_emit.call("burst", world_pos, burst_n, cue.vfx_color)
	if cue.shockwave_enabled and parent_n != null:
		var sw: Node = _find_child_with_method(parent_n, "trigger_wave")
		if sw != null:
			sw.call("trigger_wave", world_pos, cue.shockwave_radius_px * intensity, cue.shockwave_color)

	# 2. Trails & Afterimages
	if cue.afterimage_burst > 0 and _afterimage_node != null and is_instance_valid(_afterimage_node):
		if _afterimage_node.has_method("spawn_ghost"):
			_afterimage_node.call("spawn_ghost")
	if cue.trail_enabled and _trail_node != null and is_instance_valid(_trail_node):
		if _trail_node.get("emitting") != null:
			_trail_node.set("emitting", true)

	# 3. Pixel Lighting (transient burst light)
	if cue.light_enabled and parent_n != null and cue.light_duration_sec > 0.01:
		var l_node: Node2D = _create_pf_light(cue.light_color, cue.light_energy * intensity, cue.light_radius_px, world_pos)
		if l_node != null:
			parent_n.add_child(l_node)
			l_node.global_position = world_pos
			_transient_nodes.append({
				"node": l_node,
				"ttl": cue.light_duration_sec,
				"init_ttl": cue.light_duration_sec,
				"base_energy": cue.light_energy * intensity,
			})

	# 4. Camera & Game Juice (строго по Presentation Scope!)
	if _allows_camera_and_juice(cue, ctx):
		var jm: Node = _juice_node if is_instance_valid(_juice_node) else null
		if jm == null and is_inside_tree():
			var j_list: Array[Node] = get_tree().get_nodes_in_group(&"pf_juice")
			if not j_list.is_empty():
				jm = j_list[0]
		if cue.camera_shake_trauma > 0.001:
			if jm != null and jm.has_method("add_shake"):
				jm.call("add_shake", cue.camera_shake_trauma * intensity, ctx.hit_direction, cue.camera_shake_max_px)
			elif is_instance_valid(_camera_node) and _camera_node.has_method("add_trauma"):
				_camera_node.call("add_trauma", cue.camera_shake_trauma * intensity)
		if jm != null:
			if cue.hitstop_sec > 0.001 and jm.has_method("hit_stop"):
				jm.call("hit_stop", cue.hitstop_sec)
			if cue.squash_stretch != Vector2.ZERO and jm.has_method("punch_scale"):
				var tgt_n: Node = ctx.get_valid_target_node()
				if tgt_n is Node2D:
					jm.call("punch_scale", tgt_n, cue.squash_stretch)

	# 5. Spatial Audio
	if cue.audio_enabled and cue.sfx_name != "" and _audio_node != null and is_instance_valid(_audio_node):
		if _audio_node.has_method("play_cue_sfx"):
			_audio_node.call("play_cue_sfx", cue.sfx_name, world_pos, cue.sfx_volume_db, cue.sfx_pitch_scale)
		elif _audio_node.has_method("play_sfx"):
			_audio_node.call("play_sfx", cue.sfx_name)

	# 6. Skin Flash
	if cue.flash_enabled and _skin_node != null and is_instance_valid(_skin_node):
		if _skin_node.has_method("set_flash"):
			_skin_node.call("set_flash", cue.flash_duration_sec, cue.flash_color)

	# 7. Foliage / Decals / UI
	if cue.foliage_impulse_radius_px > 0.0 and _foliage_node != null and is_instance_valid(_foliage_node):
		if _foliage_node.has_method("apply_impulse"):
			_foliage_node.call("apply_impulse", world_pos, cue.foliage_impulse_radius_px, cue.foliage_impulse_strength)
	if cue.decal_kind != "" and _decal_node != null and is_instance_valid(_decal_node):
		if _decal_node.has_method("stamp"):
			_decal_node.call("stamp", cue.decal_kind, world_pos)
	if cue.ui_banner_text != "" and _ui_banner_node != null and is_instance_valid(_ui_banner_node):
		if _ui_banner_node.has_method("start_typing"):
			_ui_banner_node.call("start_typing", cue.ui_banner_text)


func _spawn_persistent_presentation(cue: PFGameplayCue, ctx: PFGameplayContext, world_pos: Vector2, params: Dictionary) -> Array[Node]:
	var spawned: Array[Node] = []
	var intensity: float = maxf(0.2, float(params.get("intensity", 1.0)))
	var parent_n: Node = _get_spawn_parent()

	if cue.light_enabled and parent_n != null:
		var l_node: Node2D = _create_pf_light(cue.light_color, cue.light_energy * intensity, cue.light_radius_px, world_pos)
		if l_node != null:
			parent_n.add_child(l_node)
			l_node.global_position = world_pos
			spawned.append(l_node)

	if cue.tint_enabled and _skin_node != null and is_instance_valid(_skin_node) and _skin_node is CanvasItem:
		(_skin_node as CanvasItem).modulate = cue.tint_color

	if absf(cue.wetness_delta) > 0.001 and _skin_node != null and is_instance_valid(_skin_node):
		if _skin_node.get("wetness") != null:
			_skin_node.set("wetness", clampf(float(_skin_node.get("wetness")) + cue.wetness_delta, 0.0, 1.0))

	if cue.vfx_enabled or cue.shockwave_enabled or cue.audio_enabled or cue.camera_shake_trauma > 0.001:
		_trigger_instant_presentation(cue, ctx, world_pos, params)
	return spawned


func _apply_cue_update(st: Dictionary, params: Dictionary) -> void:
	var cue: PFGameplayCue = st["cue"] as PFGameplayCue
	if cue == null:
		return
	var stacks: int = maxi(1, int(params.get("stack_count", 1)))
	var intensity: float = float(params.get("intensity", 1.0 + float(stacks - 1) * 0.25))
	for sn in (st["spawned_nodes"] as Array):
		if sn is Node and is_instance_valid(sn) and sn.get("energy") != null:
			sn.set("energy", cue.light_energy * intensity)


static func _create_pf_light(col: Color, energy_v: float, radius_px: float, pos: Vector2) -> Node2D:
	const LIGHT_SCRIPT_PATH := "res://addons/pixel_forge/rendering/lighting/pf_light_2d.gd"
	if ResourceLoader.exists(LIGHT_SCRIPT_PATH):
		var scr: Script = load(LIGHT_SCRIPT_PATH) as Script
		if scr != null:
			var inst: Variant = scr.new()
			if inst is Node2D:
				var ln: Node2D = inst as Node2D
				ln.set("light_color", col)
				ln.set("energy", energy_v)
				ln.set("radius_px", radius_px)
				ln.global_position = pos
				return ln
	# Чистый fallback на Node2D-маркер, если модуль Lighting отключён/отсутствует
	var marker := Node2D.new()
	marker.name = "PFGameplayCueLight"
	marker.global_position = pos
	marker.set_meta("cue_light_color", col)
	marker.set_meta("cue_light_energy", energy_v)
	marker.set_meta("cue_light_radius", radius_px)
	return marker


static func _find_child_with_method(root: Node, method_name: String) -> Node:
	if root == null or not is_instance_valid(root):
		return null
	if root.has_method(method_name):
		return root
	for ch in root.get_children():
		if ch.has_method(method_name):
			return ch
	return null


static func _make_owner_key(owner_handle: Variant) -> String:
	if owner_handle == null:
		return ""
	if owner_handle is Object:
		if is_instance_valid(owner_handle):
			return "obj:%d" % (owner_handle as Object).get_instance_id()
		return "obj:invalid"
	return "%d:%s" % [typeof(owner_handle), str(owner_handle)]


func get_active_cue_count() -> int:
	return _active_cues.size()


func get_total_executed_count() -> int:
	return _total_executed


func get_total_suppressed_count() -> int:
	return _total_suppressed


func get_debug_snapshot() -> Dictionary:
	var active_list: Array[Dictionary] = []
	for h in _active_cues.keys():
		var st: Dictionary = _active_cues[h] as Dictionary
		active_list.append({
			"handle": int(st["handle"]),
			"cue_tag": String(st["cue_tag"]),
			"ref_count": int(st["ref_count"]),
			"pos_source": String(st["pos_source"]),
			"last_position": st["last_position"],
		})
	return {
		"cues_enabled": _is_presentation_active(),
		"is_local_player": is_local_player,
		"registered_cues": _registry.size(),
		"active_cues": active_list,
		"transient_nodes": _transient_nodes.size(),
		"total_executed": _total_executed,
		"total_suppressed": _total_suppressed,
	}
