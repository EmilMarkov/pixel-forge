@tool
class_name PFStudioDocumentManager
extends RefCounted
## Менеджер открытых документов Pixel Forge Studio (§§21-24, S07, S09).
##
## Обеспечивает:
## - Открытие обычных Godot Resources (.tres / .res / встроенные SubResources) без дублирования открытых вкладок;
## - Отслеживание Dirty State, связанное с Undo/Redo и фактическим сохранением через ResourceSaver;
## - Защиту Read-only и Imported ресурсов;
## - Обнаружение Shared Resources и безопасное создание уникальной копии (Make Unique);
## - Обнаружение внешних изменений на диске без молчаливой перезаписи!

signal document_opened(doc: PFStudioDocument)
signal document_activated(doc: PFStudioDocument)
signal document_closed(document_id: String, resource_path: String)
signal document_changed(doc: PFStudioDocument)
signal document_saved(doc: PFStudioDocument)
signal document_external_conflict(doc: PFStudioDocument, reason: String)
signal tabs_updated()

const MAX_RECENT_CLOSED := 16

var _documents: Array[PFStudioDocument] = []
var _by_id: Dictionary = {}       # document_id -> PFStudioDocument
var _active_doc_id: String = ""
var _next_seq: int = 1
var _recently_closed_paths: Array[String] = []
var _workspace_registry: PFStudioWorkspaceRegistry = null
var _undo_redo: PFStudioUndoRedoService = null
var _suppress_resource_changed: bool = false


func setup(ws_registry: PFStudioWorkspaceRegistry, undo_redo: PFStudioUndoRedoService) -> void:
	_workspace_registry = ws_registry
	_undo_redo = undo_redo


func open_resource_path(path: String, workspace_hint: String = "") -> PFStudioDocument:
	if path == "" or not ResourceLoader.exists(path):
		return null
	# Повторное открытие того же ресурса активирует существующую вкладку (§22)!
	var existing: PFStudioDocument = find_by_path(path)
	if existing != null:
		activate_document(existing.document_id)
		return existing
	var res: Resource = ResourceLoader.load(path)
	if res == null:
		return null
	return open_resource(res, workspace_hint)


func open_resource(res: Resource, workspace_hint: String = "") -> PFStudioDocument:
	if res == null:
		return null
	# Проверяем дублирование по ссылке или по пути
	var existing: PFStudioDocument = find_by_resource(res)
	if existing != null:
		activate_document(existing.document_id)
		return existing
	if res.resource_path != "" and res.resource_path.find("::") < 0:
		existing = find_by_path(res.resource_path)
		if existing != null:
			activate_document(existing.document_id)
			return existing

	var doc := PFStudioDocument.new()
	doc.document_id = "doc_%04d" % _next_seq
	_next_seq += 1
	doc.resource = res
	doc.refresh_metadata()
	doc.capture_revert_snapshot()
	doc.shared_reference_count = _estimate_shared_reference_count(res)

	var ws_id: String = workspace_hint
	if ws_id == "" and _workspace_registry != null:
		ws_id = _workspace_registry.find_workspace_for_resource_type(doc.resource_type)
	doc.workspace_id = ws_id if ws_id != "" else "overview"

	if not res.changed.is_connected(_on_resource_external_signal.bind(doc.document_id)):
		res.changed.connect(_on_resource_external_signal.bind(doc.document_id))

	_documents.append(doc)
	_by_id[doc.document_id] = doc
	_active_doc_id = doc.document_id
	document_opened.emit(doc)
	document_activated.emit(doc)
	tabs_updated.emit()
	return doc


func activate_document(document_id: String) -> PFStudioDocument:
	var doc: PFStudioDocument = _by_id.get(document_id, null) as PFStudioDocument
	if doc == null:
		return null
	_active_doc_id = doc.document_id
	document_activated.emit(doc)
	tabs_updated.emit()
	return doc


func get_active_document() -> PFStudioDocument:
	return _by_id.get(_active_doc_id, null) as PFStudioDocument


func get_document(document_id: String) -> PFStudioDocument:
	return _by_id.get(document_id, null) as PFStudioDocument


func get_open_documents() -> Array[PFStudioDocument]:
	return _documents.duplicate()


func find_by_path(path: String) -> PFStudioDocument:
	if path == "":
		return null
	for d in _documents:
		if d.resource_path == path:
			return d
	return null


func find_by_resource(res: Resource) -> PFStudioDocument:
	if res == null:
		return null
	for d in _documents:
		if d.resource == res:
			return d
	return null


func mark_dirty(document_id: String, is_dirty: bool = true) -> void:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null:
		return
	doc.dirty = is_dirty
	if is_dirty:
		doc.current_revision = _undo_redo.get_revision() if _undo_redo != null else (doc.current_revision + 1)
	document_changed.emit(doc)
	tabs_updated.emit()


func toggle_pin(document_id: String) -> bool:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null:
		return false
	doc.pinned = not doc.pinned
	tabs_updated.emit()
	return doc.pinned


func save_document(document_id: String) -> Dictionary:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null or doc.resource == null:
		return {"ok": false, "reason": "document_not_found"}
	if doc.is_imported:
		return {"ok": false, "reason": "imported_resource_read_only"}
	if doc.is_read_only:
		return {"ok": false, "reason": "resource_read_only"}
	if doc.is_embedded_subresource or doc.resource_path == "":
		return {"ok": false, "reason": "embedded_or_unsaved_requires_save_as"}

	# Проверка конфликта внешних изменений перед перезаписью (§24)
	if _has_disk_changed(doc):
		doc.external_change_pending = true
		document_external_conflict.emit(doc, "modified_externally_on_disk")
		return {"ok": false, "reason": "external_disk_conflict"}

	var err: Error = ResourceSaver.save(doc.resource, doc.resource_path)
	if err != OK:
		return {"ok": false, "reason": "resource_saver_error_%d" % int(err)}

	doc.dirty = false
	doc.external_change_pending = false
	doc.last_saved_revision = _undo_redo.get_revision() if _undo_redo != null else doc.current_revision
	doc.current_revision = doc.last_saved_revision
	doc.refresh_metadata()
	doc.capture_revert_snapshot()
	document_saved.emit(doc)
	document_changed.emit(doc)
	tabs_updated.emit()
	return {"ok": true, "path": doc.resource_path}


func force_save_document(document_id: String) -> Dictionary:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null or doc.resource == null:
		return {"ok": false, "reason": "document_not_found"}
	if doc.is_imported or doc.is_read_only or doc.is_embedded_subresource or doc.resource_path == "":
		return {"ok": false, "reason": "cannot_save_directly"}
	var err: Error = ResourceSaver.save(doc.resource, doc.resource_path)
	if err != OK:
		return {"ok": false, "reason": "resource_saver_error_%d" % int(err)}
	doc.dirty = false
	doc.external_change_pending = false
	doc.refresh_metadata()
	doc.capture_revert_snapshot()
	document_saved.emit(doc)
	document_changed.emit(doc)
	tabs_updated.emit()
	return {"ok": true, "path": doc.resource_path}


func save_document_as(document_id: String, new_path: String) -> Dictionary:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null or doc.resource == null or new_path == "":
		return {"ok": false, "reason": "invalid_args"}
	var dir_p: String = new_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir_p)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_p))
	var err: Error = ResourceSaver.save(doc.resource, new_path)
	if err != OK:
		return {"ok": false, "reason": "resource_saver_error_%d" % int(err)}
	doc.resource.take_over_path(new_path)
	doc.dirty = false
	doc.external_change_pending = false
	doc.refresh_metadata()
	doc.capture_revert_snapshot()
	document_saved.emit(doc)
	document_changed.emit(doc)
	tabs_updated.emit()
	return {"ok": true, "path": new_path}


func save_all_dirty() -> Dictionary:
	var saved_cnt: int = 0
	var failed: Array[String] = []
	for d in _documents:
		if not d.dirty:
			continue
		var r: Dictionary = save_document(d.document_id)
		if bool(r.get("ok", false)):
			saved_cnt += 1
		else:
			failed.append("%s (%s)" % [d.display_name, String(r.get("reason", ""))])
	return {"saved": saved_cnt, "failed": failed}


func reload_document_from_disk(document_id: String) -> Dictionary:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null or doc.resource_path == "" or doc.is_embedded_subresource:
		return {"ok": false, "reason": "no_disk_backing"}
	if not FileAccess.file_exists(doc.resource_path):
		return {"ok": false, "reason": "file_deleted_on_disk"}
	var fresh: Resource = ResourceLoader.load(doc.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if fresh == null:
		return {"ok": false, "reason": "load_failed"}
	# Копируем свойства на существующий экземпляр Resource, чтобы ссылки в сцене/инспекторе обновились согласованно!
	_suppress_resource_changed = true
	if doc.resource != null:
		for prop in fresh.get_property_list():
			var usage: int = int(prop.get("usage", 0))
			if (usage & PROPERTY_USAGE_STORAGE) == 0:
				continue
			var pname: String = String(prop.get("name", ""))
			if pname == "" or pname == "script" or pname == "resource_path":
				continue
			doc.resource.set(pname, fresh.get(pname))
	else:
		doc.resource = fresh
	_suppress_resource_changed = false

	doc.dirty = false
	doc.external_change_pending = false
	doc.refresh_metadata()
	doc.capture_revert_snapshot()
	document_changed.emit(doc)
	tabs_updated.emit()
	return {"ok": true, "path": doc.resource_path}


func revert_document(document_id: String) -> bool:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null:
		return false
	_suppress_resource_changed = true
	var ok: bool = doc.apply_revert_snapshot()
	_suppress_resource_changed = false
	if ok:
		document_changed.emit(doc)
		tabs_updated.emit()
	return ok


## Создаёт уникальную копию разделяемого ресурса (Shared Resource Safety, §26).
func make_unique_copy(document_id: String) -> PFStudioDocument:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null or doc.resource == null:
		return null
	var dup: Resource = doc.resource.duplicate(true)
	dup.resource_path = ""
	dup.resource_name = (doc.display_name.get_basename() if doc.display_name != "" else doc.resource_type) + "_unique"
	return open_resource(dup, doc.workspace_id)


func close_document(document_id: String, force_discard_unsaved: bool = false) -> Dictionary:
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null:
		return {"closed": false, "reason": "not_found"}
	if doc.dirty and not force_discard_unsaved:
		return {"closed": false, "reason": "unsaved_changes", "document_id": document_id}

	var old_path: String = doc.resource_path
	if doc.resource != null and doc.resource.changed.is_connected(_on_resource_external_signal.bind(document_id)):
		doc.resource.changed.disconnect(_on_resource_external_signal.bind(document_id))

	var idx: int = _documents.find(doc)
	_documents.erase(doc)
	_by_id.erase(document_id)

	if old_path != "" and not doc.is_embedded_subresource:
		_recently_closed_paths.erase(old_path)
		_recently_closed_paths.push_front(old_path)
		while _recently_closed_paths.size() > MAX_RECENT_CLOSED:
			_recently_closed_paths.pop_back()

	if _active_doc_id == document_id:
		if _documents.is_empty():
			_active_doc_id = ""
		else:
			var next_i: int = clampi(idx - 1, 0, _documents.size() - 1)
			_active_doc_id = _documents[next_i].document_id
			document_activated.emit(_documents[next_i])

	document_closed.emit(document_id, old_path)
	tabs_updated.emit()
	return {"closed": true}


func close_other_documents(keep_document_id: String, force_discard: bool = false) -> int:
	var closed_cnt: int = 0
	for d in _documents.duplicate():
		if d.document_id == keep_document_id or d.pinned:
			continue
		var r: Dictionary = close_document(d.document_id, force_discard)
		if bool(r.get("closed", false)):
			closed_cnt += 1
	return closed_cnt


func reopen_last_closed() -> PFStudioDocument:
	while not _recently_closed_paths.is_empty():
		var p: String = String(_recently_closed_paths.pop_front())
		if ResourceLoader.exists(p):
			return open_resource_path(p)
	return null


func get_recently_closed_paths() -> Array[String]:
	return _recently_closed_paths.duplicate()


## Проверяет внешние изменения файлов на диске (Git / внешний редактор / удаление / переименование, §24).
func check_external_changes() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for d in _documents:
		if d.is_embedded_subresource or d.resource_path == "":
			continue
		if not FileAccess.file_exists(d.resource_path):
			d.external_change_pending = true
			events.append({"document_id": d.document_id, "path": d.resource_path, "kind": "deleted"})
			document_external_conflict.emit(d, "deleted_on_disk")
		elif _has_disk_changed(d):
			if d.dirty:
				d.external_change_pending = true
				events.append({"document_id": d.document_id, "path": d.resource_path, "kind": "conflict_dirty"})
				document_external_conflict.emit(d, "modified_externally_while_dirty")
			else:
				reload_document_from_disk(d.document_id)
				events.append({"document_id": d.document_id, "path": d.resource_path, "kind": "auto_reloaded"})
	return events


func handle_file_renamed(old_path: String, new_path: String) -> void:
	var doc: PFStudioDocument = find_by_path(old_path)
	if doc == null:
		return
	doc.resource_path = new_path
	if doc.resource != null:
		doc.resource.take_over_path(new_path)
	doc.refresh_metadata()
	document_changed.emit(doc)
	tabs_updated.emit()


func save_session_state() -> Dictionary:
	var paths: Array[String] = []
	var pinned_paths: Array[String] = []
	for d in _documents:
		if d.resource_path != "" and not d.is_embedded_subresource:
			paths.append(d.resource_path)
			if d.pinned:
				pinned_paths.append(d.resource_path)
	var act: PFStudioDocument = get_active_document()
	return {
		"open_paths": paths,
		"pinned_paths": pinned_paths,
		"active_path": act.resource_path if (act != null and not act.is_embedded_subresource) else "",
		"recently_closed": _recently_closed_paths.duplicate(),
	}


func restore_session_state(state: Dictionary) -> void:
	var rec: Variant = state.get("recently_closed", [])
	if rec is Array:
		_recently_closed_paths.clear()
		for p in (rec as Array):
			_recently_closed_paths.append(String(p))
	var pinned_set: Dictionary = {}
	var pp: Variant = state.get("pinned_paths", [])
	if pp is Array:
		for x in (pp as Array):
			pinned_set[String(x)] = true
	var op: Variant = state.get("open_paths", [])
	if op is Array:
		for p in (op as Array):
			var sp: String = String(p)
			if ResourceLoader.exists(sp):
				var d: PFStudioDocument = open_resource_path(sp)
				if d != null and pinned_set.has(sp):
					d.pinned = true
	var ap: String = String(state.get("active_path", ""))
	if ap != "":
		var ad: PFStudioDocument = find_by_path(ap)
		if ad != null:
			activate_document(ad.document_id)


func _on_resource_external_signal(document_id: String) -> void:
	if _suppress_resource_changed:
		return
	var doc: PFStudioDocument = get_document(document_id)
	if doc == null:
		return
	doc.dirty = true
	document_changed.emit(doc)
	tabs_updated.emit()


func _has_disk_changed(doc: PFStudioDocument) -> bool:
	if doc.resource_path == "" or doc.is_embedded_subresource or not FileAccess.file_exists(doc.resource_path):
		return false
	var cur_mt: int = FileAccess.get_modified_time(doc.resource_path)
	return doc.disk_modified_time > 0 and cur_mt != doc.disk_modified_time


static func _estimate_shared_reference_count(res: Resource) -> int:
	if res == null:
		return 0
	# В Godot Resource является RefCounted; get_reference_count() > 2 означает наличие внешних владельцев
	return maxi(1, res.get_reference_count() - 1)
