@tool
class_name PFStudioUndoRedoService
extends RefCounted
## Единый сервис Undo/Redo поверх Godot EditorUndoRedoManager (с полноценным UndoRedo fallback вне редактора, §§25-26).
##
## Поддерживает составные операции редактирования (Compound Editing Operations):
##   begin_compound_edit(action_name, target_obj, apply_cb, initial_snapshot)
##   preview_compound_edit(current_snapshot)
##   commit_compound_edit(final_snapshot) -> строго 1 логическая Undo Action!
##   cancel_compound_edit() -> откат к initial_snapshot без загрязнения истории!

signal history_changed(action_name: String)

var _editor_ur: EditorUndoRedoManager = null
var _local_ur: UndoRedo = null
var _action_count: int = 0
var _revision_counter: int = 0

# Состояние активной составной операции (например, перетаскивание интервала Timeline)
var _compound_active: bool = false
var _compound_name: String = ""
var _compound_context: Object = null
var _compound_apply_cb: Callable = Callable()
var _compound_initial_state: Variant = null
var _compound_last_state: Variant = null
var _compound_on_commit_cb: Callable = Callable()


func setup(editor_ur: EditorUndoRedoManager = null) -> void:
	dispose()
	_editor_ur = editor_ur
	if _editor_ur == null:
		_local_ur = UndoRedo.new()


func dispose() -> void:
	_compound_active = false
	_compound_context = null
	_compound_apply_cb = Callable()
	_compound_on_commit_cb = Callable()
	_compound_initial_state = null
	_compound_last_state = null
	if _local_ur != null and is_instance_valid(_local_ur):
		_local_ur.free()
	_local_ur = null
	_editor_ur = null


func is_using_editor_undo_redo() -> bool:
	return _editor_ur != null


func get_editor_undo_redo() -> EditorUndoRedoManager:
	return _editor_ur


func get_revision() -> int:
	return _revision_counter


func get_committed_action_count() -> int:
	return _action_count


func commit_property_edit(
	action_name: String,
	target: Object,
	property_name: StringName,
	old_value: Variant,
	new_value: Variant,
	on_changed_cb: Callable = Callable()
) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if typeof(old_value) == typeof(new_value) and old_value == new_value:
		return false
	var safe_old: Variant = _clone_if_mutable(old_value)
	var safe_new: Variant = _clone_if_mutable(new_value)

	if _editor_ur != null:
		_editor_ur.create_action(action_name, UndoRedo.MERGE_DISABLE, target)
		_editor_ur.add_do_property(target, property_name, safe_new)
		_editor_ur.add_undo_property(target, property_name, safe_old)
		if on_changed_cb.is_valid():
			_editor_ur.add_do_method(self, "_invoke_cb", on_changed_cb)
			_editor_ur.add_undo_method(self, "_invoke_cb", on_changed_cb)
		_editor_ur.commit_action(true)
	elif _local_ur != null:
		_local_ur.create_action(action_name)
		_local_ur.add_do_property(target, property_name, safe_new)
		_local_ur.add_undo_property(target, property_name, safe_old)
		if on_changed_cb.is_valid():
			_local_ur.add_do_method(Callable(self, "_invoke_cb").bind(on_changed_cb))
			_local_ur.add_undo_method(Callable(self, "_invoke_cb").bind(on_changed_cb))
		_local_ur.commit_action(true)
	else:
		target.set(property_name, safe_new)
		if on_changed_cb.is_valid():
			on_changed_cb.call()

	_action_count += 1
	_revision_counter += 1
	history_changed.emit(action_name)
	return true


func commit_custom_action(
	action_name: String,
	context_obj: Object,
	do_cb: Callable,
	undo_cb: Callable
) -> bool:
	if not do_cb.is_valid() or not undo_cb.is_valid():
		return false
	if _editor_ur != null:
		_editor_ur.create_action(action_name, UndoRedo.MERGE_DISABLE, context_obj)
		_editor_ur.add_do_method(self, "_invoke_cb", do_cb)
		_editor_ur.add_undo_method(self, "_invoke_cb", undo_cb)
		_editor_ur.commit_action(true)
	elif _local_ur != null:
		_local_ur.create_action(action_name)
		_local_ur.add_do_method(Callable(self, "_invoke_cb").bind(do_cb))
		_local_ur.add_undo_method(Callable(self, "_invoke_cb").bind(undo_cb))
		_local_ur.commit_action(true)
	else:
		do_cb.call()
	_action_count += 1
	_revision_counter += 1
	history_changed.emit(action_name)
	return true


# --- Compound Editing Operations (§26) ---
func begin_compound_edit(
	action_name: String,
	context_obj: Object,
	apply_state_cb: Callable,
	initial_state: Variant,
	on_commit_cb: Callable = Callable()
) -> bool:
	if _compound_active:
		cancel_compound_edit()
	if not apply_state_cb.is_valid():
		return false
	_compound_active = true
	_compound_name = action_name
	_compound_context = context_obj
	_compound_apply_cb = apply_state_cb
	_compound_initial_state = _clone_if_mutable(initial_state)
	_compound_last_state = _clone_if_mutable(initial_state)
	_compound_on_commit_cb = on_commit_cb
	return true


func preview_compound_edit(preview_state: Variant) -> void:
	if not _compound_active or not _compound_apply_cb.is_valid():
		return
	_compound_last_state = _clone_if_mutable(preview_state)
	_compound_apply_cb.call(_clone_if_mutable(preview_state))


func commit_compound_edit(final_state: Variant = null) -> bool:
	if not _compound_active:
		return false
	var target_state: Variant = _clone_if_mutable(final_state) if final_state != null else _compound_last_state
	var init_state: Variant = _compound_initial_state
	var apply_cb: Callable = _compound_apply_cb
	var on_commit: Callable = _compound_on_commit_cb
	var act_name: String = _compound_name
	var ctx_obj: Object = _compound_context

	_compound_active = false
	_compound_name = ""
	_compound_context = null
	_compound_apply_cb = Callable()
	_compound_initial_state = null
	_compound_last_state = null
	_compound_on_commit_cb = Callable()

	if typeof(init_state) == typeof(target_state) and init_state == target_state:
		return false

	var do_fn := func() -> void:
		if apply_cb.is_valid():
			apply_cb.call(_clone_if_mutable(target_state))
		if on_commit.is_valid():
			on_commit.call()
	var undo_fn := func() -> void:
		if apply_cb.is_valid():
			apply_cb.call(_clone_if_mutable(init_state))
		if on_commit.is_valid():
			on_commit.call()

	return commit_custom_action(act_name, ctx_obj, do_fn, undo_fn)


func cancel_compound_edit() -> void:
	if not _compound_active:
		return
	var init_state: Variant = _compound_initial_state
	var apply_cb: Callable = _compound_apply_cb
	var on_commit: Callable = _compound_on_commit_cb
	_compound_active = false
	_compound_name = ""
	_compound_context = null
	_compound_apply_cb = Callable()
	_compound_initial_state = null
	_compound_last_state = null
	_compound_on_commit_cb = Callable()
	if apply_cb.is_valid():
		apply_cb.call(_clone_if_mutable(init_state))
	if on_commit.is_valid():
		on_commit.call()


func is_compound_edit_active() -> bool:
	return _compound_active


func undo() -> bool:
	if _local_ur != null:
		if not _local_ur.has_undo():
			return false
		_local_ur.undo()
		_revision_counter += 1
		history_changed.emit("undo")
		return true
	if _editor_ur != null and _editor_ur.has_method("get_history_undo_redo"):
		var hist: UndoRedo = _editor_ur.get_history_undo_redo(EditorUndoRedoManager.GLOBAL_HISTORY)
		if hist != null and hist.has_undo():
			hist.undo()
			_revision_counter += 1
			history_changed.emit("undo")
			return true
	return false


func redo() -> bool:
	if _local_ur != null:
		if not _local_ur.has_redo():
			return false
		_local_ur.redo()
		_revision_counter += 1
		history_changed.emit("redo")
		return true
	if _editor_ur != null and _editor_ur.has_method("get_history_undo_redo"):
		var hist: UndoRedo = _editor_ur.get_history_undo_redo(EditorUndoRedoManager.GLOBAL_HISTORY)
		if hist != null and hist.has_redo():
			hist.redo()
			_revision_counter += 1
			history_changed.emit("redo")
			return true
	return false


func has_undo() -> bool:
	if _local_ur != null:
		return _local_ur.has_undo()
	return false


func has_redo() -> bool:
	if _local_ur != null:
		return _local_ur.has_redo()
	return false


func _invoke_cb(cb: Callable) -> void:
	if cb.is_valid():
		cb.call()


static func _clone_if_mutable(v: Variant) -> Variant:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is Array:
		return (v as Array).duplicate(true)
	return v
