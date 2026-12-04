@tool
class_name PFStudioCanvasEditingTools
extends RefCounted
## Интерактивные инструменты редактирования в штатном 2D Viewport Godot (§§22-26, §75, §83).
##
## Режимы:
## - select   : 100% pass-through для стандартных инструментов Godot;
## - bones    : выбор и перетаскивание суставов скелета (FK/IK) + иерархия костей;
## - ik       : перетаскивание IK-целей с визуализацией досягаемости (Reachability circle);
## - sockets  : выбор и перетаскивание сокетов (Logical / Visual, item_root / item_tip / weapon_fx / custom);
## - hitboxes : перемещение и изменение радиуса/размеров форм PFHitboxDefinition (Circle/Capsule/Rect/Segment);
## - hurtboxes: перемещение и изменение размеров форм PFHurtbox2D.
##
## Безопасность (§25):
## - НИКОГДА не блокирует Pan/Zoom (средняя/правая кнопка, колесо мыши);
## - Escape отменяет незавершённую операцию с точным откатом без мусора в Undo;
## - Одна операция перетаскивания = строго 1 Undo Action в EditorUndoRedoManager;
## - Выбор элемента синхронизирует штатный Godot Inspector!

signal overlays_need_redraw()
signal element_selected(obj: Object, label: String)

const BONE_EDGES := [
	["pelvis", "neck"],
	["shoulder_n", "elbow_n"], ["elbow_n", "hand_n"],
	["shoulder_f", "elbow_f"], ["elbow_f", "hand_f"],
	["hip_n", "knee_n"], ["knee_n", "ankle_n"],
	["hip_f", "knee_f"], ["knee_f", "ankle_f"],
]
const BONE_HANDLES := ["pelvis", "neck", "hand_n", "hand_f", "ankle_n", "ankle_f"]
const IK_HANDLES := ["ankle_n", "ankle_f", "hand_n", "hand_f"]

var _core: PFStudioCore = null
var active_mode: String = "select"
var snap_enabled: bool = true
var overlay_flags: Dictionary = {
	"bones": true, "ik": true, "sockets": true, "contacts": true,
	"hitboxes": true, "hurtboxes": true, "swept": false, "labels": true,
}

var _actor_ctx: Dictionary = {}
var _active_attack: Resource = null
var _selected_handle_id: String = ""

# Состояние перетаскивания (отменяется по Escape, фиксируется 1 Undo Action при отпускании!)
var _dragging: bool = false
var _drag_kind: String = ""     # "bone" | "ik" | "socket" | "hitbox_move" | "hitbox_resize" | "hurtbox_move" | "hurtbox_resize"
var _drag_target_id: String = ""
var _drag_target_obj: Object = null
var _drag_start_snapshot: Variant = null
var _drag_last_mouse: Vector2 = Vector2.ZERO


func setup(core: PFStudioCore) -> void:
	_core = core


func set_actor_context(actor_ctx: Dictionary) -> void:
	# Если инспектор переключился на дочерний узел ТОГО ЖЕ актора во время перетаскивания (HeroSkeleton / Hurtbox),
	# НЕ сбрасываем текущее перетаскивание!
	if _dragging and actor_ctx.get("actor_node", null) == _actor_ctx.get("actor_node", null) and actor_ctx.get("actor_node", null) != null:
		return
	if _dragging:
		cancel_active_drag()
	_actor_ctx = actor_ctx.duplicate(true)
	_selected_handle_id = ""
	_active_attack = _resolve_actor_attack(_actor_ctx)
	overlays_need_redraw.emit()


func set_active_attack(attack_res: Resource) -> void:
	_active_attack = attack_res
	overlays_need_redraw.emit()


func set_mode(mode: String) -> void:
	if _dragging:
		cancel_active_drag()
	active_mode = mode
	_selected_handle_id = ""
	overlays_need_redraw.emit()


func set_overlay_flags(flags: Dictionary) -> void:
	overlay_flags = flags.duplicate()
	overlays_need_redraw.emit()


func set_overlay_flag(flag_key: String, enabled: bool) -> void:
	overlay_flags[flag_key] = enabled
	overlays_need_redraw.emit()


func has_valid_actor() -> bool:
	return bool(_actor_ctx.get("valid", false))


func is_dragging() -> bool:
	return _dragging


func get_selected_handle_id() -> String:
	return _selected_handle_id


## Программно запускает/обновляет/завершает перетаскивание (также используется в Canvas Editing QA §83!).
func begin_drag_at_screen(screen_pos: Vector2, canvas_xf_override: Variant = null) -> bool:
	if active_mode == "select" or not bool(_actor_ctx.get("valid", false)):
		return false
	var hit_r: float = 11.0 * PFStudioEditorStyle.get_editor_scale()

	match active_mode:
		"bones":
			return _try_begin_bone_drag(screen_pos, BONE_HANDLES, "bone", hit_r, canvas_xf_override)
		"ik":
			return _try_begin_bone_drag(screen_pos, IK_HANDLES, "ik", hit_r, canvas_xf_override)
		"sockets":
			return _try_begin_socket_drag(screen_pos, hit_r, canvas_xf_override)
		"hitboxes":
			return _try_begin_hitbox_drag(screen_pos, hit_r, canvas_xf_override)
		"hurtboxes":
			return _try_begin_hurtbox_drag(screen_pos, hit_r, canvas_xf_override)
	return false


func update_drag_to_screen(screen_pos: Vector2, canvas_xf_override: Variant = null) -> bool:
	if not _dragging:
		return false
	_drag_last_mouse = screen_pos
	var inv_xf: Transform2D = _get_canvas_xf(canvas_xf_override).affine_inverse()
	var world_p: Vector2 = inv_xf * screen_pos
	if snap_enabled:
		world_p = world_p.round()

	match _drag_kind:
		"bone", "ik":
			_apply_bone_ik_drag(_drag_target_id, world_p)
		"socket":
			_apply_socket_drag(_drag_target_id, world_p)
		"hitbox_move":
			_apply_hitbox_move(_drag_target_obj as Resource, world_p)
		"hitbox_resize":
			_apply_hitbox_resize(_drag_target_obj as Resource, world_p)
		"hurtbox_move":
			_apply_hurtbox_move(_drag_target_obj as Node2D, world_p)
		"hurtbox_resize":
			_apply_hurtbox_resize(_drag_target_obj as Node2D, world_p)

	overlays_need_redraw.emit()
	return true


func finish_drag() -> bool:
	if not _dragging:
		return false
	var ur: PFStudioUndoRedoService = _core.ctx.undo_redo if (_core != null and _core.ctx != null) else null
	match _drag_kind:
		"bone", "ik":
			var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
			var ctrl: Node = _actor_ctx.get("anim_controller", null) as Node
			var skin_n: Node2D = _actor_ctx.get("skin", null) as Node2D
			if sk != null and is_instance_valid(sk) and ur != null and _drag_start_snapshot != null:
				var cur_pose: Variant = sk.get("current_pose")
				var end_pose: Variant = cur_pose.call("clone_pose") if (cur_pose != null and cur_pose.has_method("clone_pose")) else cur_pose
				var start_p: Variant = _drag_start_snapshot
				ur.begin_compound_edit("PF 2D Drag %s (%s)" % [_drag_kind.to_upper(), _drag_target_id], sk, func(v: Variant) -> void:
					if is_instance_valid(ctrl):
						ctrl.set("paused", true)
					if is_instance_valid(sk):
						sk.set("preview_idle_in_editor", false)
						var pose_copy: Variant = v.call("clone_pose") if (v != null and v.has_method("clone_pose")) else v
						if sk.has_method("set_target_pose"):
							sk.call("set_target_pose", pose_copy, true)
						if sk.has_method("solve"):
							sk.call("solve")
						if is_instance_valid(skin_n):
							if skin_n.has_method("prepare_rendered_pose"):
								skin_n.call("prepare_rendered_pose", sk, null)
							if skin_n.has_method("sync_and_redraw"):
								skin_n.call("sync_and_redraw", true)
							skin_n.queue_redraw()
						overlays_need_redraw.emit()
				, start_p)
				ur.commit_compound_edit(end_pose)
		"socket":
			var prof: Resource = _actor_ctx.get("rig_profile", null) as Resource
			if prof != null and ur != null and _drag_start_snapshot is Dictionary:
				var start_d: Dictionary = _drag_start_snapshot as Dictionary
				var end_d: Dictionary = _capture_socket_snapshot(prof)
				ur.begin_compound_edit("PF 2D Drag Socket (%s)" % _drag_target_id, prof, func(v: Variant) -> void:
					if is_instance_valid(prof) and v is Dictionary:
						_restore_socket_snapshot(prof, v as Dictionary)
						_resync_skeleton_after_profile()
						overlays_need_redraw.emit()
				, start_d)
				ur.commit_compound_edit(end_d)
				if _core != null:
					_core.inspect_object_natively(prof, "canvas_socket")
		"hitbox_move", "hitbox_resize":
			var hb: Resource = _drag_target_obj as Resource
			if hb != null and ur != null and _drag_start_snapshot is Dictionary:
				var st_hb: Dictionary = _drag_start_snapshot as Dictionary
				var en_hb: Dictionary = _capture_hitbox_snapshot(hb)
				ur.begin_compound_edit("PF 2D Edit Hitbox (%s)" % _drag_target_id, hb, func(v: Variant) -> void:
					if is_instance_valid(hb) and v is Dictionary:
						_restore_hitbox_snapshot(hb, v as Dictionary)
						overlays_need_redraw.emit()
				, st_hb)
				ur.commit_compound_edit(en_hb)
				if _core != null:
					_core.inspect_object_natively(hb, "canvas_hitbox")
		"hurtbox_move", "hurtbox_resize":
			var hurt: Node2D = _drag_target_obj as Node2D
			if hurt != null and is_instance_valid(hurt) and ur != null and _drag_start_snapshot is Dictionary:
				var st_hu: Dictionary = _drag_start_snapshot as Dictionary
				var en_hu: Dictionary = _capture_hurtbox_snapshot(hurt)
				ur.begin_compound_edit("PF 2D Edit Hurtbox (%s)" % _drag_target_id, hurt, func(v: Variant) -> void:
					if is_instance_valid(hurt) and v is Dictionary:
						_restore_hurtbox_snapshot(hurt, v as Dictionary)
						overlays_need_redraw.emit()
				, st_hu)
				ur.commit_compound_edit(en_hu)
				if _core != null:
					_core.inspect_object_natively(hurt, "canvas_hurtbox")

	_clear_drag_state()
	overlays_need_redraw.emit()
	return true


func cancel_active_drag() -> bool:
	if not _dragging:
		return false
	match _drag_kind:
		"bone", "ik":
			var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
			if sk != null and is_instance_valid(sk) and _drag_start_snapshot != null and sk.has_method("set_target_pose"):
				var pose_copy: Variant = _drag_start_snapshot.call("clone_pose") if _drag_start_snapshot.has_method("clone_pose") else _drag_start_snapshot
				sk.call("set_target_pose", pose_copy, true)
				if sk.has_method("solve"):
					sk.call("solve")
				var skin_n: Node2D = _actor_ctx.get("skin", null) as Node2D
				if skin_n != null and is_instance_valid(skin_n):
					if skin_n.has_method("prepare_rendered_pose"):
						skin_n.call("prepare_rendered_pose", sk, null)
					if skin_n.has_method("sync_and_redraw"):
						skin_n.call("sync_and_redraw", true)
					skin_n.queue_redraw()
		"socket":
			var prof: Resource = _actor_ctx.get("rig_profile", null) as Resource
			if prof != null and _drag_start_snapshot is Dictionary:
				_restore_socket_snapshot(prof, _drag_start_snapshot as Dictionary)
				_resync_skeleton_after_profile()
		"hitbox_move", "hitbox_resize":
			var hb: Resource = _drag_target_obj as Resource
			if hb != null and _drag_start_snapshot is Dictionary:
				_restore_hitbox_snapshot(hb, _drag_start_snapshot as Dictionary)
		"hurtbox_move", "hurtbox_resize":
			var hurt: Node2D = _drag_target_obj as Node2D
			if hurt != null and is_instance_valid(hurt) and _drag_start_snapshot is Dictionary:
				_restore_hurtbox_snapshot(hurt, _drag_start_snapshot as Dictionary)

	_clear_drag_state()
	overlays_need_redraw.emit()
	return true


func forward_gui_input(event: InputEvent) -> bool:
	if active_mode == "select" or not bool(_actor_ctx.get("valid", false)):
		return false

	# Escape отменяет текущее перетаскивание (§25)
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and ek.keycode == KEY_ESCAPE and _dragging:
			cancel_active_drag()
			return true
		return false

	# Пропускаем Zoom/Pan (колёсико, средняя/правая кнопка) штатному 2D редактору!
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			return begin_drag_at_screen(mb.position)
		elif _dragging:
			return finish_drag()
		return false

	if event is InputEventMouseMotion and _dragging:
		return update_drag_to_screen((event as InputEventMouseMotion).position)

	return false


func draw_over_viewport(viewport_control: Control, canvas_xf_override: Variant = null) -> void:
	if viewport_control == null or not bool(_actor_ctx.get("valid", false)):
		return
	var xf: Transform2D = _get_canvas_xf(canvas_xf_override)
	var px_scale_all: float = xf.get_scale().length() / sqrt(2.0)
	var fnt: Font = PFStudioEditorStyle.get_ui_font(viewport_control)
	var fsize: int = PFStudioEditorStyle.px(11)
	var vp_bounds := Rect2(Vector2.ZERO, viewport_control.size)
	var show_lbl: bool = bool(overlay_flags.get("labels", true))

	# 1. Bones Overlay
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	if sk != null and is_instance_valid(sk) and (active_mode == "bones" or active_mode == "ik" or (active_mode == "select" and bool(overlay_flags.get("bones", true)))):
		var joints_v: Variant = sk.get("joints")
		if joints_v is Dictionary and not (joints_v as Dictionary).is_empty():
			for edge in BONE_EDGES:
				var a: Vector2 = xf * (sk.call("get_joint_world", edge[0]) as Vector2)
				var b: Vector2 = xf * (sk.call("get_joint_world", edge[1]) as Vector2)
				var col: Color = PFStudioEditorStyle.ROLE_BONE if (String(edge[0]).ends_with("_n") or edge[0] == "pelvis" or edge[0] == "neck") else Color(0.45, 0.65, 0.88, 0.72)
				viewport_control.draw_line(a, b, col, 2.0)
			if active_mode == "bones":
				# Pass 1: все кружки суставов, чтобы ни один кружок не перекрыл текст подписей
				for jn in BONE_HANDLES:
					if not (joints_v as Dictionary).has(jn):
						continue
					var sp: Vector2 = xf * (sk.call("get_joint_world", jn) as Vector2)
					var sel: bool = (_selected_handle_id == jn)
					viewport_control.draw_circle(sp, 5.5 if sel else 4.2, PFStudioEditorStyle.ROLE_SELECTED if sel else PFStudioEditorStyle.ROLE_BONE)
					viewport_control.draw_arc(sp, 6.2, 0.0, TAU, 16, Color(0.08, 0.1, 0.14, 0.9), 1.5)
				# Pass 2: чёткие экранные бейджи подписей поверх всех кружков
				var placed_rects: Array[Rect2] = []
				for jn in BONE_HANDLES:
					if not (joints_v as Dictionary).has(jn):
						continue
					var sp2: Vector2 = xf * (sk.call("get_joint_world", jn) as Vector2)
					var sel2: bool = (_selected_handle_id == jn)
					if show_lbl and (sel2 or px_scale_all >= 2.5):
						var off_v := Vector2(14.0, 0.0)
						match jn:
							"neck": off_v = Vector2(14.0, -4.0)
							"pelvis": off_v = Vector2(-64.0, 0.0)
							"hand_n": off_v = Vector2(16.0, -4.0)
							"hand_f": off_v = Vector2(16.0, 14.0)
							"ankle_f": off_v = Vector2(-68.0, 2.0)
							"ankle_n": off_v = Vector2(14.0, 6.0)
						var anchor := sp2 + off_v
						for pr in placed_rects:
							if absf(anchor.x - pr.position.x) < 62.0 and absf(anchor.y - pr.get_center().y) < 17.0:
								anchor.y = pr.end.y + 11.0
						var r_lbl: Rect2 = PFStudioEditorStyle.draw_overlay_tag(viewport_control, anchor, jn, PFStudioEditorStyle.ROLE_SELECTED if sel2 else PFStudioEditorStyle.ROLE_BONE, fsize, vp_bounds)
						placed_rects.append(r_lbl)

	# 2. IK Reachability & Targets Overlay (§24)
	if sk != null and is_instance_valid(sk) and active_mode == "ik":
		var prof: Resource = _actor_ctx.get("rig_profile", null) as Resource
		var joints_v2: Variant = sk.get("joints")
		if prof != null and joints_v2 is Dictionary and not (joints_v2 as Dictionary).is_empty():
			var leg_r_world: float = float(prof.get("thigh_len")) + float(prof.get("shin_len"))
			var arm_r_world: float = float(prof.get("upper_arm_len")) + float(prof.get("forearm_len"))
			for pair in [["hip_n", "ankle_n", leg_r_world], ["shoulder_n", "hand_n", arm_r_world]]:
				var root_sp: Vector2 = xf * (sk.call("get_joint_world", pair[0]) as Vector2)
				var end_sp: Vector2 = xf * (sk.call("get_joint_world", pair[1]) as Vector2)
				viewport_control.draw_arc(root_sp, float(pair[2]) * px_scale_all, 0.0, TAU, 36, Color(PFStudioEditorStyle.ROLE_IK.r, PFStudioEditorStyle.ROLE_IK.g, PFStudioEditorStyle.ROLE_IK.b, 0.35), 1.2)
				var is_sel_ik: bool = (_selected_handle_id == String(pair[1]))
				viewport_control.draw_rect(Rect2(end_sp - Vector2(5, 5), Vector2(10, 10)), PFStudioEditorStyle.ROLE_SELECTED if is_sel_ik else PFStudioEditorStyle.ROLE_IK, false, 2.0)
				if show_lbl:
					PFStudioEditorStyle.draw_overlay_tag(viewport_control, end_sp + Vector2(12, 0), "IK:" + String(pair[1]), PFStudioEditorStyle.ROLE_IK, fsize, vp_bounds)

	# 3. Sockets Overlay (Logical & Visual, §24, §75)
	if sk != null and is_instance_valid(sk) and (active_mode == "sockets" or (active_mode == "select" and bool(overlay_flags.get("sockets", true)))):
		var sockets_info: Array[Dictionary] = _get_actor_sockets_world()
		var sock_rects: Array[Rect2] = []
		for idx_s in sockets_info.size():
			var si: Dictionary = sockets_info[idx_s]
			var snm: String = String(si["name"])
			var sp: Vector2 = xf * (si["world"] as Vector2)
			var is_vis: bool = bool(si.get("visual", false))
			var col: Color = PFStudioEditorStyle.ROLE_SOCKET_VISUAL if is_vis else PFStudioEditorStyle.ROLE_SOCKET_LOGICAL
			var sel: bool = (_selected_handle_id == snm)
			viewport_control.draw_rect(Rect2(sp - Vector2(5, 5), Vector2(10, 10)), PFStudioEditorStyle.ROLE_SELECTED if sel else col, true)
			viewport_control.draw_rect(Rect2(sp - Vector2(6, 6), Vector2(12, 12)), Color(0.08, 0.1, 0.14, 0.9), false, 1.5)
			if show_lbl:
				var anchor_s := sp + Vector2(12.0, -10.0 if idx_s == 0 else (12.0 if is_vis else -2.0))
				for sr in sock_rects:
					if absf(anchor_s.y - sr.get_center().y) < 19.0:
						anchor_s.y = sr.end.y + 11.0
				sock_rects.append(PFStudioEditorStyle.draw_overlay_tag(viewport_control, anchor_s, snm, col, fsize, vp_bounds))

	# 4. Hitboxes Overlay (§24)
	if _active_attack != null and (active_mode == "hitboxes" or active_mode == "hurtboxes"):
		var actor_pos: Vector2 = _get_actor_world_pos()
		var hbs_v: Variant = _active_attack.get("hitboxes")
		if hbs_v is Array:
			for hb_v in (hbs_v as Array):
				var hb: Resource = hb_v as Resource
				if hb == null:
					continue
				_draw_hitbox_overlay(viewport_control, xf, actor_pos, hb, fnt, fsize, show_lbl)

	# 5. Hurtboxes Overlay (§24)
	var hurts: Array = _actor_ctx.get("hurtboxes", []) as Array
	if not hurts.is_empty() and (active_mode == "hurtboxes" or active_mode == "hitboxes"):
		for h_v in hurts:
			var hu: Node2D = h_v as Node2D
			if hu != null and is_instance_valid(hu):
				_draw_hurtbox_overlay(viewport_control, xf, hu, fnt, fsize, show_lbl)


func _draw_hitbox_overlay(vp: Control, xf: Transform2D, actor_pos: Vector2, hb: Resource, fnt: Font, fsize: int, show_lbl: bool) -> void:
	var hbid: String = String(hb.get("hitbox_id"))
	var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2(22.0, -18.0)
	var center_w: Vector2 = actor_pos + off
	var center_sp: Vector2 = xf * center_w
	var rad: float = maxf(4.0, float(hb.get("radius_px")))
	var px_scale: float = xf.get_scale().length() / sqrt(2.0)
	var r_sp: float = rad * px_scale
	var sel: bool = (_selected_handle_id == "hb:" + hbid)
	var col: Color = PFStudioEditorStyle.ROLE_SELECTED if sel else PFStudioEditorStyle.ROLE_HITBOX
	vp.draw_circle(center_sp, r_sp, Color(PFStudioEditorStyle.ROLE_HITBOX.r, PFStudioEditorStyle.ROLE_HITBOX.g, PFStudioEditorStyle.ROLE_HITBOX.b, 0.22))
	vp.draw_arc(center_sp, r_sp, 0.0, TAU, 28, col, 2.0)
	# Center handle & resize rim handle
	vp.draw_circle(center_sp, 4.5, col)
	var rim_sp: Vector2 = xf * (center_w + Vector2(rad, 0.0))
	vp.draw_rect(Rect2(rim_sp - Vector2(4, 4), Vector2(8, 8)), PFStudioEditorStyle.ROLE_EVENT, true)
	if show_lbl:
		PFStudioEditorStyle.draw_overlay_tag(vp, center_sp + Vector2(-r_sp, -r_sp - 12.0), "Hitbox: %s (r=%.0f)" % [hbid, rad], col, fsize, Rect2(Vector2.ZERO, vp.size))


func _draw_hurtbox_overlay(vp: Control, xf: Transform2D, hu: Node2D, fnt: Font, fsize: int, show_lbl: bool) -> void:
	var cs: CollisionShape2D = _find_collision_shape(hu)
	if cs == null or cs.shape == null:
		return
	var center_w: Vector2 = hu.global_position + cs.position
	var center_sp: Vector2 = xf * center_w
	var h_id: String = String(hu.get("hurtbox_id"))
	var sel: bool = (_selected_handle_id == "hu:" + h_id)
	var col: Color = PFStudioEditorStyle.ROLE_SELECTED if sel else PFStudioEditorStyle.ROLE_HURTBOX
	var px_scale: float = xf.get_scale().length() / sqrt(2.0)
	var half_ext := Vector2(10.0, 16.0)
	if cs.shape is RectangleShape2D:
		half_ext = (cs.shape as RectangleShape2D).size * 0.5
	elif cs.shape is CapsuleShape2D:
		var cap := cs.shape as CapsuleShape2D
		half_ext = Vector2(cap.radius, cap.height * 0.5)
	elif cs.shape is CircleShape2D:
		var r := (cs.shape as CircleShape2D).radius
		half_ext = Vector2(r, r)
	var tl: Vector2 = xf * (center_w - half_ext)
	var br: Vector2 = xf * (center_w + half_ext)
	var rect := Rect2(tl, br - tl)
	vp.draw_rect(rect, Color(PFStudioEditorStyle.ROLE_HURTBOX.r, PFStudioEditorStyle.ROLE_HURTBOX.g, PFStudioEditorStyle.ROLE_HURTBOX.b, 0.18), true)
	vp.draw_rect(rect, col, false, 2.0)
	vp.draw_circle(center_sp, 4.0, col)
	vp.draw_rect(Rect2(br - Vector2(4, 4), Vector2(8, 8)), PFStudioEditorStyle.ROLE_EVENT, true)
	if show_lbl:
		PFStudioEditorStyle.draw_overlay_tag(vp, tl + Vector2(0.0, -12.0), "Hurtbox: %s" % h_id, col, fsize, Rect2(Vector2.ZERO, vp.size))


func _try_begin_bone_drag(screen_pos: Vector2, handles: Array, kind: String, hit_r: float, xf_ov: Variant) -> bool:
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	if sk == null or not is_instance_valid(sk):
		return false
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return false
	var xf: Transform2D = _get_canvas_xf(xf_ov)
	var best_jn: String = ""
	var best_d: float = hit_r
	for jn in handles:
		if not (joints_v as Dictionary).has(String(jn)):
			continue
		var sp: Vector2 = xf * (sk.call("get_joint_world", String(jn)) as Vector2)
		var d: float = sp.distance_to(screen_pos)
		if d <= best_d:
			best_d = d
			best_jn = String(jn)
	if best_jn == "":
		return false
	_dragging = true
	_drag_kind = kind
	_drag_target_id = best_jn
	_selected_handle_id = best_jn
	_drag_target_obj = sk
	# Приостанавливаем авто-анимацию в 2D Editor, чтобы контроллер не перетирал позу после перетаскивания и Cmd+Z!
	var ctrl: Node = _actor_ctx.get("anim_controller", null) as Node
	if ctrl != null and is_instance_valid(ctrl):
		ctrl.set("paused", true)
	sk.set("preview_idle_in_editor", false)
	var cp: Variant = sk.get("current_pose")
	_drag_start_snapshot = cp.call("clone_pose") if (cp != null and cp.has_method("clone_pose")) else cp
	if _core != null:
		_core.inspect_object_natively(sk, "canvas_" + kind)
	element_selected.emit(sk, _drag_target_id)
	overlays_need_redraw.emit()
	return true


func _try_begin_socket_drag(screen_pos: Vector2, hit_r: float, xf_ov: Variant) -> bool:
	var prof: Resource = _actor_ctx.get("rig_profile", null) as Resource
	if prof == null:
		return false
	var xf: Transform2D = _get_canvas_xf(xf_ov)
	var best_name: String = ""
	var best_d: float = hit_r
	for si in _get_actor_sockets_world():
		var sp: Vector2 = xf * (si["world"] as Vector2)
		var d: float = sp.distance_to(screen_pos)
		if d <= best_d:
			best_d = d
			best_name = String(si["name"])
	if best_name == "":
		return false
	_dragging = true
	_drag_kind = "socket"
	_drag_target_id = best_name
	_selected_handle_id = best_name
	_drag_target_obj = prof
	_drag_start_snapshot = _capture_socket_snapshot(prof)
	if _core != null:
		_core.inspect_object_natively(prof, "canvas_socket")
	element_selected.emit(prof, _drag_target_id)
	overlays_need_redraw.emit()
	return true


func _try_begin_hitbox_drag(screen_pos: Vector2, hit_r: float, xf_ov: Variant) -> bool:
	if _active_attack == null:
		return false
	var xf: Transform2D = _get_canvas_xf(xf_ov)
	var actor_pos: Vector2 = _get_actor_world_pos()
	var hbs_v: Variant = _active_attack.get("hitboxes")
	if not (hbs_v is Array):
		return false
	for hb_v in (hbs_v as Array):
		var hb: Resource = hb_v as Resource
		if hb == null:
			continue
		var hbid: String = String(hb.get("hitbox_id"))
		var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2(22.0, -18.0)
		var center_w: Vector2 = actor_pos + off
		var rad: float = maxf(4.0, float(hb.get("radius_px")))
		var rim_sp: Vector2 = xf * (center_w + Vector2(rad, 0.0))
		var cen_sp: Vector2 = xf * center_w
		var rim_d: float = rim_sp.distance_to(screen_pos)
		var cen_d: float = cen_sp.distance_to(screen_pos)
		if cen_d <= hit_r and cen_d <= rim_d:
			_start_hb_drag(hb, hbid, "hitbox_move")
			return true
		if rim_d <= hit_r:
			_start_hb_drag(hb, hbid, "hitbox_resize")
			return true
	return false


func _start_hb_drag(hb: Resource, hbid: String, kind: String) -> void:
	_dragging = true
	_drag_kind = kind
	_drag_target_id = hbid
	_selected_handle_id = "hb:" + hbid
	_drag_target_obj = hb
	_drag_start_snapshot = _capture_hitbox_snapshot(hb)
	if _core != null:
		_core.inspect_object_natively(hb, "canvas_hitbox")
	element_selected.emit(hb, hbid)
	overlays_need_redraw.emit()


func _try_begin_hurtbox_drag(screen_pos: Vector2, hit_r: float, xf_ov: Variant) -> bool:
	var xf: Transform2D = _get_canvas_xf(xf_ov)
	for h_v in (_actor_ctx.get("hurtboxes", []) as Array):
		var hu: Node2D = h_v as Node2D
		if hu == null or not is_instance_valid(hu):
			continue
		var cs: CollisionShape2D = _find_collision_shape(hu)
		if cs == null or cs.shape == null:
			continue
		var center_w: Vector2 = hu.global_position + cs.position
		var half_ext := Vector2(10.0, 16.0)
		if cs.shape is RectangleShape2D:
			half_ext = (cs.shape as RectangleShape2D).size * 0.5
		elif cs.shape is CapsuleShape2D:
			var cap := cs.shape as CapsuleShape2D
			half_ext = Vector2(cap.radius, cap.height * 0.5)
		elif cs.shape is CircleShape2D:
			var r := (cs.shape as CircleShape2D).radius
			half_ext = Vector2(r, r)
		var br_sp: Vector2 = xf * (center_w + half_ext)
		var cen_sp: Vector2 = xf * center_w
		var h_id: String = String(hu.get("hurtbox_id"))
		var br_d: float = br_sp.distance_to(screen_pos)
		var cen_d: float = cen_sp.distance_to(screen_pos)
		if cen_d <= hit_r and cen_d <= br_d:
			_start_hu_drag(hu, h_id, "hurtbox_move")
			return true
		if br_d <= hit_r:
			_start_hu_drag(hu, h_id, "hurtbox_resize")
			return true
	return false


func _start_hu_drag(hu: Node2D, h_id: String, kind: String) -> void:
	_dragging = true
	_drag_kind = kind
	_drag_target_id = h_id
	_selected_handle_id = "hu:" + h_id
	_drag_target_obj = hu
	_drag_start_snapshot = _capture_hurtbox_snapshot(hu)
	if _core != null:
		_core.inspect_object_natively(hu, "canvas_hurtbox")
	element_selected.emit(hu, h_id)
	overlays_need_redraw.emit()


func _apply_bone_ik_drag(jn: String, world_p: Vector2) -> void:
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	if sk == null or not is_instance_valid(sk):
		return
	var p: Resource = sk.get("current_pose") as Resource
	var prof: Resource = sk.get("profile") as Resource
	if p == null or prof == null:
		return
	var canvas_p: Vector2 = sk.call("world_to_canvas", world_p) as Vector2
	var ik_scr: Script = _core.ctx.module_bridge.load_optional_script("res://addons/pixel_forge/animation/inverse_kinematics/pf_ik_solver_2d.gd") if (_core != null and _core.ctx != null) else null
	if (jn == "ankle_n" or jn == "ankle_f") and ik_scr != null:
		var hip: Vector2 = sk.call("get_joint_canvas", "hip_n" if jn == "ankle_n" else "hip_f") as Vector2
		var sol: Vector4 = ik_scr.call("solve_vertical_ik", hip, canvas_p, float(prof.get("thigh_len")), float(prof.get("shin_len")), 1.0) as Vector4
		var kb: float = maxf(0.0, sol.x - sol.y)
		var cur_l: Vector3 = p.get("leg_near" if jn == "ankle_n" else "leg_far") as Vector3
		p.set("leg_near" if jn == "ankle_n" else "leg_far", Vector3(sol.x, kb, cur_l.z))
	elif (jn == "hand_n" or jn == "hand_f") and ik_scr != null:
		var sh: Vector2 = sk.call("get_joint_canvas", "shoulder_n" if jn == "hand_n" else "shoulder_f") as Vector2
		var sol_a: Vector4 = ik_scr.call("solve_vertical_ik", sh, canvas_p, float(prof.get("upper_arm_len")), float(prof.get("forearm_len")), -1.0) as Vector4
		var eb: float = maxf(0.0, sol_a.y - sol_a.x)
		var lean: float = float(p.get("lean_deg"))
		p.set("arm_near" if jn == "hand_n" else "arm_far", Vector2(sol_a.x + lean, eb))
	elif jn == "pelvis":
		var orig_px: Vector2 = prof.get("origin_px") as Vector2
		p.set("crouch", clampf(canvas_p.y - (orig_px.y - float(prof.get("pelvis_height"))), -6.0, 14.0))
		p.set("pelvis_shift", Vector2(clampf(canvas_p.x - orig_px.x, -8.0, 8.0), 0.0))
	elif jn == "neck" or jn == "head":
		var pel: Vector2 = sk.call("get_joint_canvas", "pelvis") as Vector2
		var d: Vector2 = canvas_p - pel
		p.set("lean_deg", clampf(rad_to_deg(atan2(d.x, -d.y)), -35.0, 40.0))
	if sk.has_method("solve"):
		sk.call("solve")
	var skin_n: Node2D = _actor_ctx.get("skin", null) as Node2D
	if skin_n != null and is_instance_valid(skin_n):
		if skin_n.has_method("prepare_rendered_pose"):
			skin_n.call("prepare_rendered_pose", sk, null)
		if skin_n.has_method("sync_and_redraw"):
			skin_n.call("sync_and_redraw", true)
		skin_n.queue_redraw()


func _apply_socket_drag(sock_name: String, world_p: Vector2) -> void:
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	var prof: Resource = _actor_ctx.get("rig_profile", null) as Resource
	if sk == null or prof == null:
		return
	var hand_w: Vector2 = sk.call("get_joint_world", "hand_n") as Vector2
	var d: Vector2 = world_p - hand_w
	if sock_name == "item_tip":
		prof.set("weapon_length", clampf(d.length(), 4.0, 64.0))
	elif sock_name == "item_root":
		if prof.get("weapon_back_len") != null:
			prof.set("weapon_back_len", clampf(d.length(), 0.0, 24.0))
	elif prof.get("custom_sockets") is Dictionary:
		var cs_d: Dictionary = (prof.get("custom_sockets") as Dictionary).duplicate(true)
		cs_d[sock_name] = world_p - _get_actor_world_pos()
		prof.set("custom_sockets", cs_d)
	_resync_skeleton_after_profile()


func _apply_hitbox_move(hb: Resource, world_p: Vector2) -> void:
	if hb == null:
		return
	hb.set("local_offset", world_p - _get_actor_world_pos())


func _apply_hitbox_resize(hb: Resource, world_p: Vector2) -> void:
	if hb == null:
		return
	var off: Vector2 = hb.get("local_offset") as Vector2 if hb.get("local_offset") is Vector2 else Vector2.ZERO
	var cen: Vector2 = _get_actor_world_pos() + off
	hb.set("radius_px", clampf(cen.distance_to(world_p), 4.0, 128.0))


func _apply_hurtbox_move(hu: Node2D, world_p: Vector2) -> void:
	var cs: CollisionShape2D = _find_collision_shape(hu)
	if cs != null:
		cs.position = world_p - hu.global_position


func _apply_hurtbox_resize(hu: Node2D, world_p: Vector2) -> void:
	var cs: CollisionShape2D = _find_collision_shape(hu)
	if cs == null or cs.shape == null:
		return
	var cen: Vector2 = hu.global_position + cs.position
	var delta: Vector2 = (world_p - cen).abs()
	if cs.shape is RectangleShape2D:
		(cs.shape as RectangleShape2D).size = Vector2(maxf(4.0, delta.x * 2.0), maxf(4.0, delta.y * 2.0))
	elif cs.shape is CapsuleShape2D:
		var cap := cs.shape as CapsuleShape2D
		cap.radius = maxf(3.0, delta.x)
		cap.height = maxf(cap.radius * 2.0, delta.y * 2.0)
	elif cs.shape is CircleShape2D:
		(cs.shape as CircleShape2D).radius = maxf(3.0, delta.length())


func _get_actor_sockets_world() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	if sk == null or not is_instance_valid(sk):
		return out
	var joints_v: Variant = sk.get("joints")
	if not (joints_v is Dictionary) or (joints_v as Dictionary).is_empty():
		return out
	for sn in ["item_root", "item_tip"]:
		out.append({"name": sn, "world": sk.call("get_joint_world", sn) as Vector2, "visual": false})
	var ctrl: Node = _actor_ctx.get("anim_controller", null) as Node
	if ctrl != null and is_instance_valid(ctrl) and ctrl.has_method("get_visual_socket_world"):
		var vt: Variant = ctrl.call("get_visual_socket_world", "item_tip")
		if vt is Vector2 and (vt as Vector2) != Vector2.ZERO:
			out.append({"name": "item_tip (visual)", "world": vt as Vector2, "visual": true})
	return out


func _get_canvas_xf(xf_ov: Variant) -> Transform2D:
	if xf_ov is Transform2D:
		return xf_ov as Transform2D
	var nd: Node2D = _actor_ctx.get("skeleton", _actor_ctx.get("actor_node", null)) as Node2D
	if nd != null and is_instance_valid(nd) and nd.is_inside_tree():
		return nd.get_viewport_transform() * nd.get_canvas_transform()
	return Transform2D.IDENTITY


func _get_actor_world_pos() -> Vector2:
	var nd: Node2D = _actor_ctx.get("actor_node", null) as Node2D
	return nd.global_position if (nd != null and is_instance_valid(nd)) else Vector2.ZERO


func _resolve_actor_attack(actor_ctx: Dictionary) -> Resource:
	if _core == null or _core.ctx == null:
		return null
	var cr: Dictionary = PFStudioActorContextResolver.get_actor_combat_resources(actor_ctx, _core.ctx.resource_index)
	var atks: Array = cr.get("attacks", []) as Array
	if not atks.is_empty():
		return (atks[0] as Dictionary).get("resource", null) as Resource
	return null


func _resync_skeleton_after_profile() -> void:
	var sk: Node2D = _actor_ctx.get("skeleton", null) as Node2D
	if sk != null and is_instance_valid(sk) and sk.has_method("solve"):
		sk.call("solve")


func _clear_drag_state() -> void:
	_dragging = false
	_drag_kind = ""
	_drag_target_id = ""
	_drag_target_obj = null
	_drag_start_snapshot = null


static func _capture_socket_snapshot(prof: Resource) -> Dictionary:
	return {
		"weapon_length": float(prof.get("weapon_length")),
		"weapon_back_len": float(prof.get("weapon_back_len")) if prof.get("weapon_back_len") != null else 0.0,
	}


static func _restore_socket_snapshot(prof: Resource, snap: Dictionary) -> void:
	prof.set("weapon_length", float(snap.get("weapon_length", 18.0)))
	if prof.get("weapon_back_len") != null:
		prof.set("weapon_back_len", float(snap.get("weapon_back_len", 0.0)))
	prof.emit_changed()


static func _capture_hitbox_snapshot(hb: Resource) -> Dictionary:
	return {
		"local_offset": hb.get("local_offset"),
		"radius_px": float(hb.get("radius_px")),
	}


static func _restore_hitbox_snapshot(hb: Resource, snap: Dictionary) -> void:
	hb.set("local_offset", snap.get("local_offset", Vector2.ZERO))
	hb.set("radius_px", float(snap.get("radius_px", 10.0)))
	hb.emit_changed()


static func _capture_hurtbox_snapshot(hu: Node2D) -> Dictionary:
	var cs: CollisionShape2D = _find_collision_shape(hu)
	if cs == null or cs.shape == null:
		return {}
	var d := {"pos": cs.position}
	if cs.shape is RectangleShape2D:
		d["rect_size"] = (cs.shape as RectangleShape2D).size
	elif cs.shape is CapsuleShape2D:
		d["cap_r"] = (cs.shape as CapsuleShape2D).radius
		d["cap_h"] = (cs.shape as CapsuleShape2D).height
	elif cs.shape is CircleShape2D:
		d["circ_r"] = (cs.shape as CircleShape2D).radius
	return d


static func _restore_hurtbox_snapshot(hu: Node2D, snap: Dictionary) -> void:
	var cs: CollisionShape2D = _find_collision_shape(hu)
	if cs == null or cs.shape == null or snap.is_empty():
		return
	cs.position = snap.get("pos", Vector2.ZERO) as Vector2
	if cs.shape is RectangleShape2D and snap.has("rect_size"):
		(cs.shape as RectangleShape2D).size = snap["rect_size"] as Vector2
	elif cs.shape is CapsuleShape2D and snap.has("cap_r"):
		(cs.shape as CapsuleShape2D).radius = float(snap["cap_r"])
		(cs.shape as CapsuleShape2D).height = float(snap["cap_h"])
	elif cs.shape is CircleShape2D and snap.has("circ_r"):
		(cs.shape as CircleShape2D).radius = float(snap["circ_r"])


static func _find_collision_shape(n: Node) -> CollisionShape2D:
	for ch in n.get_children():
		if ch is CollisionShape2D:
			return ch as CollisionShape2D
	return null
