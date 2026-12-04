@tool
class_name PFStudioUndoRedoService
extends RefCounted
## Единый сервис Undo/Redo поверх Godot EditorUndoRedoManager (Pixel Forge Studio v1.0.2, §§21-26).
##
## Ключевые гарантии v1.0.2:
## - 100% нативные истории Godot (`EditorUndoRedoManager`) без искусственного увода в `GLOBAL_HISTORY`
##   в обход активного контекста сцены/инспектора (`_undo_history_stack` + `_redo_history_stack`);
## - Защита от вложенных транзакций (`_editor_ur.is_committing_action()`) при редактировании через Inspector;
## - Привязка времени жизни Inspector Proxy к жизненному циклу истории Undo/Redo (без произвольного
##   вытеснения после 64 выборов — `retain_proxy()` + `add_do_reference`/`add_undo_reference`!);
## - Строго типобезопасное клонирование массивов и составные операции (Compound Editing Operations).

signal history_changed(action_name: String)

var _editor_ur: EditorUndoRedoManager = null
var _local_ur: UndoRedo = null
var _action_count: int = 0
var _revision_counter: int = 0

# Прокси, удерживаемые на время жизни активной истории редактирования (без искусственного лимита 64!)
var _retained_proxies: Dictionary = {}   # int instance_id -> Resource
# Стек ID историй Godot, в которые Studio коммитил действия (чтобы программный undo/redo точно следовал порядку!)
var _undo_history_stack: Array[int] = []
var _redo_history_stack: Array[int] = []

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
	_retained_proxies.clear()
	_undo_history_stack.clear()
	_redo_history_stack.clear()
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


func get_retained_proxy_count() -> int:
	return _retained_proxies.size()


## Удерживает прокси-ресурс на время жизни текущей истории Undo/Redo, без произвольной эвикции по порогу 64 (§24).
func retain_proxy(proxy: Resource) -> void:
	if proxy == null:
		return
	_retained_proxies[proxy.get_instance_id()] = proxy


func clear_retained_proxies() -> void:
	_retained_proxies.clear()


func commit_property_edit(
	action_name: String,
	target: Object,
	property_name: StringName,
	old_value: Variant,
	new_value: Variant,
	on_changed_cb: Callable = Callable(),
	owner_proxy: Resource = null
) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if typeof(old_value) == typeof(new_value) and old_value == new_value:
		return false
	if owner_proxy != null:
		retain_proxy(owner_proxy)
	var safe_old: Variant = _clone_if_mutable(old_value)
	var safe_new: Variant = _clone_if_mutable(new_value)

	# Если штатный Godot Inspector уже выполняет commit_action() на Proxy-объекте,
	# НЕ создаём вложенный create_action() — применяем напрямую в рамках его транзакции!
	if _editor_ur != null and _editor_ur.is_committing_action():
		target.set(property_name, safe_new)
		if on_changed_cb.is_valid():
			on_changed_cb.call()
		_revision_counter += 1
		history_changed.emit(action_name)
		return true

	if _editor_ur != null:
		var hid: int = _editor_ur.get_object_history_id(target)
		_editor_ur.create_action(action_name, UndoRedo.MERGE_DISABLE, target)
		_editor_ur.add_do_property(target, property_name, safe_new)
		_editor_ur.add_undo_property(target, property_name, safe_old)
		if on_changed_cb.is_valid():
			_editor_ur.add_do_method(self, "_invoke_cb", on_changed_cb)
			_editor_ur.add_undo_method(self, "_invoke_cb", on_changed_cb)
		_editor_ur.commit_action(true)
		_record_history_commit(hid)
	elif _local_ur != null:
		_local_ur.create_action(action_name)
		_local_ur.add_do_property(target, property_name, safe_new)
		_local_ur.add_undo_property(target, property_name, safe_old)
		if owner_proxy != null:
			_local_ur.add_do_reference(owner_proxy)
			_local_ur.add_undo_reference(owner_proxy)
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
	undo_cb: Callable,
	owner_proxy: Resource = null
) -> bool:
	if not do_cb.is_valid() or not undo_cb.is_valid():
		return false
	if owner_proxy != null:
		retain_proxy(owner_proxy)
	if _editor_ur != null and _editor_ur.is_committing_action():
		do_cb.call()
		_revision_counter += 1
		history_changed.emit(action_name)
		return true

	if _editor_ur != null:
		var hid: int = _editor_ur.get_object_history_id(context_obj) if context_obj != null else EditorUndoRedoManager.GLOBAL_HISTORY
		_editor_ur.create_action(action_name, UndoRedo.MERGE_DISABLE, context_obj)
		_editor_ur.add_do_method(self, "_invoke_cb", do_cb)
		_editor_ur.add_undo_method(self, "_invoke_cb", undo_cb)
		_editor_ur.commit_action(true)
		_record_history_commit(hid)
	elif _local_ur != null:
		_local_ur.create_action(action_name)
		_local_ur.add_do_method(Callable(self, "_invoke_cb").bind(do_cb))
		_local_ur.add_undo_method(Callable(self, "_invoke_cb").bind(undo_cb))
		if owner_proxy != null:
			_local_ur.add_do_reference(owner_proxy)
			_local_ur.add_undo_reference(owner_proxy)
		_local_ur.commit_action(true)
	else:
		do_cb.call()
	_action_count += 1
	_revision_counter += 1
	history_changed.emit(action_name)
	return true


# --- Compound Editing Operations ---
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
	var picked: Dictionary = _pick_editor_history_for(true)
	var hist: UndoRedo = picked.get("ur", null) as UndoRedo
	if hist != null and hist.has_undo():
		var hid: int = int(picked.get("id", EditorUndoRedoManager.GLOBAL_HISTORY))
		hist.undo()
		if not _undo_history_stack.is_empty() and _undo_history_stack.back() == hid:
			_undo_history_stack.pop_back()
		_redo_history_stack.append(hid)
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
	var picked: Dictionary = _pick_editor_history_for(false)
	var hist: UndoRedo = picked.get("ur", null) as UndoRedo
	if hist != null and hist.has_redo():
		var hid: int = int(picked.get("id", EditorUndoRedoManager.GLOBAL_HISTORY))
		hist.redo()
		if not _redo_history_stack.is_empty() and _redo_history_stack.back() == hid:
			_redo_history_stack.pop_back()
		_undo_history_stack.append(hid)
		_revision_counter += 1
		history_changed.emit("redo")
		return true
	return false


func has_undo() -> bool:
	if _local_ur != null:
		return _local_ur.has_undo()
	return _pick_editor_history_for(true).get("ur", null) != null


func has_redo() -> bool:
	if _local_ur != null:
		return _local_ur.has_redo()
	return _pick_editor_history_for(false).get("ur", null) != null


func _record_history_commit(hid: int) -> void:
	_undo_history_stack.append(hid)
	_redo_history_stack.clear()


## Выбирает нативную историю Godot строго по активному контексту (НЕ предпочитает слепо GLOBAL_HISTORY над сценой, §21!).
func _pick_editor_history_for(want_undo: bool) -> Dictionary:
	if _editor_ur == null or not _editor_ur.has_method("get_history_undo_redo"):
		return {}
	var candidate_ids: Array[int] = []

	# 1. Последняя реально затронутая история из нашего стека (сохраняет точный порядок чередования сцена <-> ресурс!)
	var stack: Array[int] = _undo_history_stack if want_undo else _redo_history_stack
	if not stack.is_empty():
		var top_id: int = stack.back()
		if not candidate_ids.has(top_id):
			candidate_ids.append(top_id)

	# 2. История объекта, открытого прямо сейчас в штатном Godot Inspector
	if Engine.is_editor_hint() and EditorInterface != null:
		var insp: EditorInspector = EditorInterface.get_inspector()
		if insp != null:
			var ed_obj: Object = insp.get_edited_object()
			if ed_obj != null and is_instance_valid(ed_obj):
				var insp_hid: int = _editor_ur.get_object_history_id(ed_obj)
				if not candidate_ids.has(insp_hid):
					candidate_ids.append(insp_hid)

		# 3. История активной открытой сцены редактора (ПЕРЕД GLOBAL_HISTORY!)
		var root: Node = EditorInterface.get_edited_scene_root()
		if root != null and is_instance_valid(root):
			var sid: int = _editor_ur.get_object_history_id(root)
			if not candidate_ids.has(sid):
				candidate_ids.append(sid)

	# 4. GLOBAL_HISTORY как fallback для standalone-ресурсов
	if not candidate_ids.has(EditorUndoRedoManager.GLOBAL_HISTORY):
		candidate_ids.append(EditorUndoRedoManager.GLOBAL_HISTORY)

	for hid in candidate_ids:
		var h: UndoRedo = _editor_ur.get_history_undo_redo(hid)
		if h == null:
			continue
		if want_undo and h.has_undo():
			return {"id": hid, "ur": h}
		if (not want_undo) and h.has_redo():
			return {"id": hid, "ur": h}
	return {}


func _invoke_cb(cb: Callable) -> void:
	if cb.is_valid():
		cb.call()


## Типобезопасное клонирование: сохраняет типизированные Array[...] и НЕ создаёт оторванные копии Resource-элементов!
static func _clone_if_mutable(v: Variant) -> Variant:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is Array:
		var arr: Array = v as Array
		if arr.is_typed():
			var elem_t: int = arr.get_typed_builtin()
			if elem_t == TYPE_OBJECT:
				return arr.duplicate(false)
			if elem_t == TYPE_DICTIONARY:
				var out_d := Array(arr, TYPE_DICTIONARY, &"", null)
				out_d.clear()
				for item in arr:
					if item is Dictionary:
						out_d.append((item as Dictionary).duplicate(false))
					else:
						out_d.append(item)
				return out_d
			return arr.duplicate(false)
		var out_u: Array = []
		for item in arr:
			if item is Dictionary:
				out_u.append((item as Dictionary).duplicate(false))
			else:
				out_u.append(item)
		return out_u
	return v
