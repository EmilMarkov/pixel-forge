@tool
class_name PFStudioAnimationTimelineAdapter
extends PFTimelineAdapter
## Адаптер общего Timeline к реальному `PFPixelPoseClip` (§44, §61, S14, S17).
##
## Отображает и позволяет редактировать через Compound Undo/Redo:
## - Key Poses (`keyframes`: перетаскивание времени ключевой позы);
## - Animation Events (`events`: перетаскивание времени события);
## - Contact Tracks Near / Far (`contact_windows_near`, `contact_windows_far`: перемещение/resize интервала контакта);
## - Sprite Frame Boundaries (`sprite_frames`: [D] Derived read-only маркеры границ художественных кадров).


func build_model() -> PFTimelineModel:
	var m := PFTimelineModel.new()
	if source_resource == null:
		return m

	var dur: float = maxf(0.05, float(source_resource.get("duration")))
	var art_fps: float = float(source_resource.get("animation_fps"))
	m.duration_sec = dur
	m.artistic_fps = art_fps if art_fps > 0.0 else 12.0
	m.simulation_hz = 60.0

	m.tracks.append(PFTimelineModel.make_track("keyframes", "Key Poses", "keyframe", "animation"))
	m.tracks.append(PFTimelineModel.make_track("events", "Animation Events", "event", "event"))
	m.tracks.append(PFTimelineModel.make_track("contact_n", "Contact Near Foot", "contact", "defense"))
	m.tracks.append(PFTimelineModel.make_track("contact_f", "Contact Far Foot", "contact", "cancel"))
	m.tracks.append(PFTimelineModel.make_track("sprite_frames", "Sprite Frames", "clip", "vfx", true, true))

	# 1. Key Poses
	var kfs_v: Variant = source_resource.get("keyframes")
	if kfs_v is Array:
		var kfs: Array = kfs_v as Array
		for i in kfs.size():
			var kf: Dictionary = kfs[i] as Dictionary
			var u: float = clampf(float(kf.get("time", 0.0)), 0.0, 1.0)
			var t_sec: float = u * dur
			m.items.append(PFTimelineModel.make_item(
				"key:%d" % i, "keyframes", "Key#%d (%.0f%%)" % [i, u * 100.0], t_sec, -1.0,
				"keyframe", "animation", true, PFTimelineModel.PROVENANCE_AUTHORED, kf, {"index": i, "u": u}
			))

	# 2. Animation Events
	var evs_v: Variant = source_resource.get("events")
	if evs_v is Array:
		var evs: Array = evs_v as Array
		for i in evs.size():
			var ev: Dictionary = evs[i] as Dictionary
			var u: float = clampf(float(ev.get("time", 0.0)), 0.0, 1.0)
			var t_sec: float = u * dur
			var nm: String = String(ev.get("name", "event_%d" % i))
			m.items.append(PFTimelineModel.make_item(
				"ev:%d" % i, "events", "%s" % nm, t_sec, -1.0,
				"event", "event", true, PFTimelineModel.PROVENANCE_AUTHORED, ev, {"index": i, "name": nm, "category": String(ev.get("category", "gameplay"))}
			))

	# 3. Contact Windows Near / Far
	var cn_v: Variant = source_resource.get("contact_windows_near")
	if cn_v is Array:
		for i in (cn_v as Array).size():
			var w: Vector2 = (cn_v as Array)[i] as Vector2
			m.items.append(PFTimelineModel.make_item(
				"cn:%d" % i, "contact_n", "Near #%d" % i, clampf(w.x, 0.0, 1.0) * dur, clampf(w.y, 0.0, 1.0) * dur,
				"interval", "defense", true, PFTimelineModel.PROVENANCE_AUTHORED, {"foot": "near", "index": i, "range_u": w}, {"index": i}
			))
	var cf_v: Variant = source_resource.get("contact_windows_far")
	if cf_v is Array:
		for i in (cf_v as Array).size():
			var w2: Vector2 = (cf_v as Array)[i] as Vector2
			m.items.append(PFTimelineModel.make_item(
				"cf:%d" % i, "contact_f", "Far #%d" % i, clampf(w2.x, 0.0, 1.0) * dur, clampf(w2.y, 0.0, 1.0) * dur,
				"interval", "cancel", true, PFTimelineModel.PROVENANCE_AUTHORED, {"foot": "far", "index": i, "range_u": w2}, {"index": i}
			))

	# 4. Sprite Frames (Derived boundaries)
	var sf_v: Variant = source_resource.get("sprite_frames")
	if sf_v is Array and not (sf_v as Array).is_empty():
		var sfs: Array = sf_v as Array
		var total_w: float = 0.0
		for sf in sfs:
			total_w += maxf(0.1, float(sf.get("duration_weight")) if sf != null else 1.0)
		var acc_t: float = 0.0
		for i in sfs.size():
			var sf: Object = sfs[i] as Object
			var wgt: float = maxf(0.1, float(sf.get("duration_weight")) if sf != null else 1.0)
			var seg_dur: float = dur * (wgt / maxf(0.01, total_w))
			m.items.append(PFTimelineModel.make_item(
				"sf:%d" % i, "sprite_frames", "Frame %d" % i, acc_t, acc_t + seg_dur,
				"clip", "vfx", false, PFTimelineModel.PROVENANCE_DERIVED, sf, {"frame_index": i}
			))
			acc_t += seg_dur

	return m


func validate_edit(item_id: String, new_start: float, new_end: float) -> Dictionary:
	if source_resource == null:
		return {"ok": false, "reason": "no_clip"}
	var dur: float = maxf(0.05, float(source_resource.get("duration")))
	if new_start < 0.0 or new_start > dur + 0.0001:
		return {"ok": false, "reason": "out_of_clip_duration"}
	if (item_id.begins_with("cn:") or item_id.begins_with("cf:")) and (new_end <= new_start + 0.005 or new_end > dur + 0.0001):
		return {"ok": false, "reason": "invalid_contact_interval"}
	return {"ok": true}


var _drag_base_item_id: String = ""
var _drag_base_snap: Dictionary = {}


func capture_edit_snapshot(item_id: String) -> Variant:
	if source_resource == null:
		return {}
	var snap: Dictionary = {}
	if item_id.begins_with("ev:"):
		var evs: Array = source_resource.get("events") as Array
		snap = {"kind": "events", "data": evs.duplicate(true)}
	elif item_id.begins_with("key:"):
		var kfs: Array = source_resource.get("keyframes") as Array
		snap = {"kind": "keyframes", "data": _clone_keyframes_list(kfs)}
	elif item_id.begins_with("cn:"):
		var arr: Array = source_resource.get("contact_windows_near") as Array
		snap = {"kind": "contact_windows_near", "data": arr.duplicate()}
	elif item_id.begins_with("cf:"):
		var arr2: Array = source_resource.get("contact_windows_far") as Array
		snap = {"kind": "contact_windows_far", "data": arr2.duplicate()}
	# Кэшируем базовый снимок начала drag, чтобы сортировка при перетаскивании ключа через соседа НЕ сдвигала idx!
	_drag_base_item_id = item_id
	_drag_base_snap = _clone_snap(snap)
	return snap


func preview_edit(item_id: String, new_start: float, new_end: float) -> Variant:
	var snap: Dictionary = _clone_snap(_drag_base_snap) if (_drag_base_item_id == item_id and not _drag_base_snap.is_empty()) else (capture_edit_snapshot(item_id) as Dictionary)
	if snap.is_empty() or source_resource == null:
		return snap
	var dur: float = maxf(0.05, float(source_resource.get("duration")))
	var u0: float = clampf(new_start / dur, 0.0, 1.0)
	var u1: float = clampf(new_end / dur, u0, 1.0)
	var parts: PackedStringArray = item_id.split(":")
	var idx: int = int(parts[1]) if parts.size() >= 2 else -1
	var kind: String = String(snap["kind"])
	var data: Array = snap["data"] as Array
	if idx < 0 or idx >= data.size():
		return snap
	if kind == "events" or kind == "keyframes":
		var entry: Dictionary = (data[idx] as Dictionary).duplicate(true)
		if entry.has("pose") and entry["pose"] is Resource:
			entry["pose"] = (entry["pose"] as Resource).duplicate(true)
		entry["time"] = u0
		data[idx] = entry
	elif kind == "contact_windows_near" or kind == "contact_windows_far":
		data[idx] = Vector2(u0, maxf(u0 + 0.02, u1))
	snap["data"] = data
	return snap


static func _clone_keyframes_list(src: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d_v in src:
		if d_v is Dictionary:
			var d: Dictionary = (d_v as Dictionary).duplicate(true)
			if d.has("pose") and d["pose"] is Resource:
				d["pose"] = (d["pose"] as Resource).duplicate(true)
			out.append(d)
	return out


static func _clone_snap(snap: Dictionary) -> Dictionary:
	if snap.is_empty():
		return {}
	var kind: String = String(snap.get("kind", ""))
	if kind == "keyframes":
		return {"kind": kind, "data": _clone_keyframes_list(snap.get("data", []) as Array)}
	if kind == "events":
		return {"kind": kind, "data": (snap.get("data", []) as Array).duplicate(true)}
	return {"kind": kind, "data": (snap.get("data", []) as Array).duplicate()}


func apply_edit_snapshot(_item_id: String, snapshot: Variant) -> void:
	if source_resource == null or not (snapshot is Dictionary):
		return
	var snap: Dictionary = snapshot as Dictionary
	var kind: String = String(snap.get("kind", ""))
	if kind == "events":
		var out_ev: Array[Dictionary] = []
		for d in (snap["data"] as Array):
			out_ev.append((d as Dictionary).duplicate(true))
		out_ev.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("time", 0.0)) < float(b.get("time", 0.0)))
		source_resource.set("events", out_ev)
	elif kind == "keyframes":
		var out_kf: Array[Dictionary] = []
		for d in (snap["data"] as Array):
			out_kf.append((d as Dictionary).duplicate(true))
		out_kf.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("time", 0.0)) < float(b.get("time", 0.0)))
		source_resource.set("keyframes", out_kf)
	elif kind == "contact_windows_near" or kind == "contact_windows_far":
		var out_v: Array[Vector2] = []
		for v in (snap["data"] as Array):
			out_v.append(v as Vector2)
		source_resource.set(kind, out_v)
	source_resource.emit_changed()
	if studio_context != null:
		var doc: PFStudioDocument = studio_context.document_manager.find_by_resource(source_resource)
		if doc != null:
			studio_context.document_manager.mark_dirty(doc.document_id, true)
			studio_context.validate_document(doc)


func get_edit_action_name(item_id: String) -> String:
	return "Animation Timeline: Edit " + item_id


## Возвращает реальный инспектируемый объект (PoseKeyframeProxy / AnimEventProxy / PFSpriteFrameMeta / PFPixelPoseClip) для штатного Godot Inspector (§16).
func resolve_selection(item: Dictionary) -> Variant:
	var iid: String = String(item.get("item_id", ""))
	if iid.begins_with("key:") and source_resource != null:
		var kidx: int = int(iid.split(":")[1])
		var kproxy := PFStudioSubElementProxies.PoseKeyframeProxy.new()
		kproxy.bind(source_resource, kidx, studio_context.undo_redo if studio_context != null else null, func() -> void:
			if source_resource != null:
				source_resource.emit_changed()
		)
		return kproxy
	if iid.begins_with("ev:") and source_resource != null:
		var idx: int = int(iid.split(":")[1])
		var proxy := PFStudioSubElementProxies.AnimEventProxy.new()
		proxy.bind(source_resource, idx, studio_context.undo_redo if studio_context != null else null, func() -> void:
			if source_resource != null:
				source_resource.emit_changed()
		)
		return proxy
	var sr: Variant = item.get("source_ref", null)
	if sr is Object:
		return sr
	return source_resource if source_resource != null else item
