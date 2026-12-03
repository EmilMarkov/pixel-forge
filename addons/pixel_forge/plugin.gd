@tool
extends EditorPlugin
## Pixel Forge — главный плагин модульной экосистемы для 2D пиксельных игр в Godot 4 (v3.0).
## Включает:
## - Док Pixel Forge Studio, Инспектор, расширенную панель PF Animator с Undo/Redo;
## - Интерактивный 2D-гизмо перетаскивания суставов скелета (FK/IK) прямо во вьюпорте Godot!

const REGISTRY_SCRIPT := preload("res://addons/pixel_forge/core/pf_registry.gd")
const DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_studio_dock.gd")
const INSPECTOR_SCRIPT := preload("res://addons/pixel_forge/editor/pf_inspector_plugin.gd")
const ANIM_DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_animation_timeline_dock.gd")
const GAMEPLAY_DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_gameplay_editor_dock.gd")
const COMBAT_DOCK_SCRIPT := preload("res://addons/pixel_forge/editor/pf_combat_editor_dock.gd")

var _registry: PFRegistry = null
var _dock: PFStudioDock = null
var _inspector: PFInspectorPlugin = null
var _anim_dock: PFAnimationTimelineDock = null
var _gameplay_dock: PFGameplayEditorDock = null
var _combat_dock: PFCombatEditorDock = null
var _studio_override_active: bool = false

# Состояние интерактивного 2D-редактирования суставов скелета и разметки спрайтов
var _edit_skeleton: PFPixelSkeleton2D = null
var _edit_controller: PFAnimationController2D = null
var _drag_joint: String = ""
var _drag_start_pose: PFPixelPose = null
var _drag_annot_key: String = ""
var _drag_annot_start_dict: Dictionary = {}


func _enter_tree() -> void:
	Engine.set_meta(&"pf_framework_plugin_ref", self)
	_registry = REGISTRY_SCRIPT.new()
	_registry.build_catalog()
	_registry.register_all_enabled(self)

	_inspector = INSPECTOR_SCRIPT.new()
	add_inspector_plugin(_inspector)

	_studio_override_active = Engine.has_meta(&"pf_studio_native_active") and bool(Engine.get_meta(&"pf_studio_native_active"))
	if not _studio_override_active:
		_mount_legacy_docks()

	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and not sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.connect(_on_editor_selection_changed)


## Вызывается расширенным Studio (если включён), чтобы убрать дублирующие legacy-доки и
## автоматически восстановить их при отключении Studio (без жёсткой зависимости Framework от Studio!).
func set_studio_override(active: bool) -> void:
	if _studio_override_active == active:
		return
	_studio_override_active = active
	if active:
		_unmount_legacy_docks()
	else:
		_mount_legacy_docks()
	update_overlays()


func _mount_legacy_docks() -> void:
	if _dock == null:
		_dock = DOCK_SCRIPT.new()
		add_control_to_dock(EditorPlugin.DOCK_SLOT_RIGHT_UL, _dock)
		_dock.setup(self, _registry)
	if _anim_dock == null:
		_anim_dock = ANIM_DOCK_SCRIPT.new()
		_anim_dock.set_undo_redo(get_undo_redo())
		_anim_dock.annotation_changed.connect(update_overlays)
		add_control_to_bottom_panel(_anim_dock, "PF Animator")
	if _gameplay_dock == null:
		_gameplay_dock = GAMEPLAY_DOCK_SCRIPT.new()
		add_control_to_bottom_panel(_gameplay_dock, "PF Gameplay")
	if _combat_dock == null:
		_combat_dock = COMBAT_DOCK_SCRIPT.new()
		_combat_dock.set_undo_redo(get_undo_redo())
		add_control_to_bottom_panel(_combat_dock, "PF Combat")


func _unmount_legacy_docks() -> void:
	if _combat_dock != null:
		remove_control_from_bottom_panel(_combat_dock)
		_combat_dock.queue_free()
		_combat_dock = null
	if _gameplay_dock != null:
		remove_control_from_bottom_panel(_gameplay_dock)
		_gameplay_dock.queue_free()
		_gameplay_dock = null
	if _anim_dock != null:
		remove_control_from_bottom_panel(_anim_dock)
		_anim_dock.queue_free()
		_anim_dock = null
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null


func _handles(object: Object) -> bool:
	if _studio_override_active:
		return false
	return object is PFPixelSkeleton2D or object is PFAnimationController2D


func _edit(object: Object) -> void:
	if object is PFAnimationController2D:
		_edit_controller = object as PFAnimationController2D
		_edit_skeleton = _edit_controller.skeleton
	elif object is PFPixelSkeleton2D:
		_edit_controller = null
		_edit_skeleton = object as PFPixelSkeleton2D
	else:
		_edit_controller = null
		_edit_skeleton = null
	update_overlays()


func _forward_canvas_draw_over_viewport(viewport_control: Control) -> void:
	# 1. Режим разметки спрайтовых кадров (PFSpriteFrameMeta — пурпурные суставы и золотые сокеты!)
	if _anim_dock != null and _anim_dock.is_annotation_mode_active() and _edit_controller != null and is_instance_valid(_edit_controller):
		var fm: PFSpriteFrameMeta = _anim_dock.get_active_sprite_frame_meta()
		if fm != null:
			var xf_a: Transform2D = _edit_controller.get_viewport_transform() * _edit_controller.get_canvas_transform()
			var fl: float = -1.0 if _edit_controller.input_facing_left else 1.0
			for ak in PFAnimationTimelineDock.ANNOT_KEYS:
				var is_sock: bool = ak.begins_with("socket:")
				var k_nm: String = ak.substr(7) if is_sock else ak.substr(6)
				var loc: Vector2 = fm.get_socket_local(k_nm) if is_sock else fm.get_joint_local(k_nm)
				loc.x *= fl
				var sp: Vector2 = xf_a * (_edit_controller.global_position + loc)
				var active: bool = (_drag_annot_key == ak)
				var col: Color = Color("#ffe366") if is_sock else Color("#f065ff")
				if active:
					col = Color("#ffffff")
				if is_sock:
					viewport_control.draw_rect(Rect2(sp - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), col)
				else:
					viewport_control.draw_circle(sp, 5.0 if active else 3.8, col)
				viewport_control.draw_arc(sp, 6.0, 0.0, TAU, 16, Color("#11131a"), 1.5)
			return

	if _edit_skeleton == null or not is_instance_valid(_edit_skeleton) or _edit_skeleton.joints.is_empty():
		return
	var xf: Transform2D = _edit_skeleton.get_viewport_transform() * _edit_skeleton.get_canvas_transform()
	var handle_joints: Array[String] = ["hand_n", "hand_f", "ankle_n", "ankle_f", "pelvis", "neck"]
	for jn in handle_joints:
		var wp: Vector2 = _edit_skeleton.get_joint_world(jn)
		var sp: Vector2 = xf * wp
		var active: bool = (_drag_joint == jn)
		var col: Color = Color("#ffdf66") if active else (Color("#6ef5e6") if jn.begins_with("ankle") else Color("#ff8a65"))
		viewport_control.draw_circle(sp, 5.5 if active else 4.0, col)
		viewport_control.draw_arc(sp, 6.0, 0.0, TAU, 16, Color("#11131a"), 1.5)


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	# 1. Интерактивное перетаскивание размеченных суставов/сокетов спрайта с Undo/Redo!
	if _anim_dock != null and _anim_dock.is_annotation_mode_active() and _edit_controller != null and is_instance_valid(_edit_controller):
		var fm: PFSpriteFrameMeta = _anim_dock.get_active_sprite_frame_meta()
		if fm != null:
			var xf_a: Transform2D = _edit_controller.get_viewport_transform() * _edit_controller.get_canvas_transform()
			var inv_a: Transform2D = xf_a.affine_inverse()
			var fl: float = -1.0 if _edit_controller.input_facing_left else 1.0
			if event is InputEventMouseButton:
				var mb_a: InputEventMouseButton = event as InputEventMouseButton
				if mb_a.button_index == MOUSE_BUTTON_LEFT:
					if mb_a.pressed:
						for ak in PFAnimationTimelineDock.ANNOT_KEYS:
							var is_sock: bool = ak.begins_with("socket:")
							var k_nm: String = ak.substr(7) if is_sock else ak.substr(6)
							var loc: Vector2 = fm.get_socket_local(k_nm) if is_sock else fm.get_joint_local(k_nm)
							loc.x *= fl
							var sp: Vector2 = xf_a * (_edit_controller.global_position + loc)
							if sp.distance_to(mb_a.position) <= 9.0:
								_drag_annot_key = ak
								_drag_annot_start_dict = fm.to_dict()
								update_overlays()
								return true
					elif _drag_annot_key != "":
						var ur_a: EditorUndoRedoManager = get_undo_redo()
						if ur_a != null and not _drag_annot_start_dict.is_empty():
							var end_d: Dictionary = fm.to_dict()
							ur_a.create_action("PF Drag Sprite Annotation: " + _drag_annot_key)
							ur_a.add_do_method(fm, "apply_dict", end_d)
							ur_a.add_undo_method(fm, "apply_dict", _drag_annot_start_dict)
							ur_a.commit_action()
						_drag_annot_key = ""
						_drag_annot_start_dict.clear()
						_anim_dock.notify_meta_changed()
						update_overlays()
						return true
			elif event is InputEventMouseMotion and _drag_annot_key != "":
				var mm_a: InputEventMouseMotion = event as InputEventMouseMotion
				var world_p: Vector2 = inv_a * mm_a.position
				var loc_p: Vector2 = world_p - _edit_controller.global_position
				loc_p.x *= fl
				loc_p = PFGrid.snap_vec2(loc_p)
				if _drag_annot_key.begins_with("socket:"):
					fm.sockets[_drag_annot_key.substr(7)] = loc_p
				else:
					fm.joints[_drag_annot_key.substr(6)] = loc_p
				_anim_dock.notify_meta_changed()
				update_overlays()
				return true
			return false

	if _edit_skeleton == null or not is_instance_valid(_edit_skeleton) or _edit_skeleton.joints.is_empty():
		return false
	var xf: Transform2D = _edit_skeleton.get_viewport_transform() * _edit_skeleton.get_canvas_transform()
	var inv_xf: Transform2D = xf.affine_inverse()

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var handle_joints: Array[String] = ["hand_n", "hand_f", "ankle_n", "ankle_f", "pelvis", "neck"]
				for jn in handle_joints:
					var sp: Vector2 = xf * _edit_skeleton.get_joint_world(jn)
					if sp.distance_to(mb.position) <= 9.0:
						_drag_joint = jn
						_drag_start_pose = _edit_skeleton.current_pose.clone_pose() if _edit_skeleton.current_pose != null else PFPixelPose.new()
						update_overlays()
						return true
			elif _drag_joint != "":
				var ur: EditorUndoRedoManager = get_undo_redo()
				if ur != null and _drag_start_pose != null and _edit_skeleton.current_pose != null:
					var end_pose: PFPixelPose = _edit_skeleton.current_pose.clone_pose()
					ur.create_action("PF Drag Skeleton Joint: " + _drag_joint)
					ur.add_do_method(_edit_skeleton, "set_target_pose", end_pose, true)
					ur.add_undo_method(_edit_skeleton, "set_target_pose", _drag_start_pose, true)
					ur.commit_action()
				_drag_joint = ""
				_drag_start_pose = null
				update_overlays()
				return true

	elif event is InputEventMouseMotion and _drag_joint != "":
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var world_p: Vector2 = inv_xf * mm.position
		var canvas_p: Vector2 = _edit_skeleton.world_to_canvas(world_p)
		_apply_viewport_joint_drag(_drag_joint, canvas_p)
		update_overlays()
		return true

	return false


func _apply_viewport_joint_drag(jn: String, canvas_p: Vector2) -> void:
	if _edit_skeleton == null or _edit_skeleton.current_pose == null:
		return
	var p: PFPixelPose = _edit_skeleton.current_pose
	var prof: PFRigProfile = _edit_skeleton.profile
	if jn == "ankle_n" or jn == "ankle_f":
		var hip: Vector2 = _edit_skeleton.get_joint_canvas("hip_n" if jn == "ankle_n" else "hip_f")
		var sol: Vector4 = PFIKSolver2D.solve_vertical_ik(hip, canvas_p, prof.thigh_len, prof.shin_len, 1.0)
		var knee_bend: float = maxf(0.0, sol.x - sol.y)
		if jn == "ankle_n":
			p.leg_near = Vector3(sol.x, knee_bend, p.leg_near.z)
		else:
			p.leg_far = Vector3(sol.x, knee_bend, p.leg_far.z)
	elif jn == "hand_n" or jn == "hand_f":
		var sh: Vector2 = _edit_skeleton.get_joint_canvas("shoulder_n" if jn == "hand_n" else "shoulder_f")
		var sol_a: Vector4 = PFIKSolver2D.solve_vertical_ik(sh, canvas_p, prof.upper_arm_len, prof.forearm_len, -1.0)
		var elb_bend: float = maxf(0.0, sol_a.y - sol_a.x)
		if jn == "hand_n":
			p.arm_near = Vector2(sol_a.x + p.lean_deg, elb_bend)
		else:
			p.arm_far = Vector2(sol_a.x + p.lean_deg, elb_bend)
	elif jn == "pelvis":
		p.crouch = clampf(canvas_p.y - (prof.origin_px.y - prof.pelvis_height), -6.0, 14.0)
		p.pelvis_shift.x = clampf(canvas_p.x - prof.origin_px.x, -8.0, 8.0)
	elif jn == "neck":
		var pel: Vector2 = _edit_skeleton.get_joint_canvas("pelvis")
		var d: Vector2 = canvas_p - pel
		p.lean_deg = clampf(rad_to_deg(atan2(d.x, -d.y)), -35.0, 40.0)
	_edit_skeleton.solve()


func _on_editor_selection_changed() -> void:
	if _anim_dock == null:
		return
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel == null:
		return
	var nodes: Array[Node] = sel.get_selected_nodes()
	var found_ctrl: PFAnimationController2D = null
	var found_anim: PFLayeredAnimator2D = null
	var found_sk: PFPixelSkeleton2D = null
	for n in nodes:
		if n is PFAnimationController2D and found_ctrl == null:
			found_ctrl = n as PFAnimationController2D
		elif n is PFLayeredAnimator2D and found_anim == null:
			found_anim = n as PFLayeredAnimator2D
		elif n is PFPixelSkeleton2D and found_sk == null:
			found_sk = n as PFPixelSkeleton2D
	if found_ctrl == null and found_anim == null and found_sk == null:
		for n in nodes:
			for ch in n.get_children():
				if ch is PFAnimationController2D and found_ctrl == null:
					found_ctrl = ch as PFAnimationController2D
				elif ch is PFLayeredAnimator2D and found_anim == null:
					found_anim = ch as PFLayeredAnimator2D
				elif ch is PFPixelSkeleton2D and found_sk == null:
					found_sk = ch as PFPixelSkeleton2D
	_anim_dock.bind_selection(found_ctrl, found_anim, found_sk)
	if _gameplay_dock != null:
		_gameplay_dock.inspect_selection(nodes)
	if _combat_dock != null:
		_combat_dock.inspect_selection(nodes)


func _exit_tree() -> void:
	if Engine.has_meta(&"pf_framework_plugin_ref") and Engine.get_meta(&"pf_framework_plugin_ref") == self:
		Engine.remove_meta(&"pf_framework_plugin_ref")
	var sel: EditorSelection = get_editor_interface().get_selection()
	if sel != null and sel.selection_changed.is_connected(_on_editor_selection_changed):
		sel.selection_changed.disconnect(_on_editor_selection_changed)
	_unmount_legacy_docks()
	if _inspector != null:
		remove_inspector_plugin(_inspector)
		_inspector = null
	if _registry != null:
		_registry.unregister_all(self)
		_registry = null
