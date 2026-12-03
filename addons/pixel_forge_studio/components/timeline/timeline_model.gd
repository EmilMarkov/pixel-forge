@tool
class_name PFTimelineModel
extends RefCounted
## Редакторская модель отображения и взаимодействия общего Timeline (§42, §45).
## НЕ является runtime-форматом — источником истины всегда остаётся исходный Godot Resource!

const PROVENANCE_AUTHORED := "authored"
const PROVENANCE_DERIVED := "derived"
const PROVENANCE_ESTIMATED := "estimated"
const PROVENANCE_RECORDED := "recorded"
const PROVENANCE_UNAVAILABLE := "unavailable"

var duration_sec: float = 1.0
var artistic_fps: float = 12.0
var simulation_hz: float = 60.0
var tracks: Array[Dictionary] = []
var items: Array[Dictionary] = []


static func make_track(
	track_id: String,
	display_name: String,
	track_type: String,
	color_role: String = "info",
	visible: bool = true,
	locked: bool = false
) -> Dictionary:
	return {
		"track_id": track_id,
		"display_name": display_name,
		"track_type": track_type,
		"color_role": color_role,
		"visible": visible,
		"locked": locked,
	}


static func make_item(
	item_id: String,
	track_id: String,
	label: String,
	start_time: float,
	end_time: float = -1.0,
	item_type: String = "interval", # "point" | "keyframe" | "interval" | "clip" | "event"
	color_role: String = "active",
	editable: bool = true,
	provenance: String = PROVENANCE_AUTHORED,
	source_ref: Variant = null,
	payload: Dictionary = {},
	validation_state: String = "ok"
) -> Dictionary:
	return {
		"item_id": item_id,
		"track_id": track_id,
		"label": label,
		"start_time": start_time,
		"end_time": end_time if end_time >= start_time else start_time,
		"is_point": end_time < 0.0 or item_type in ["point", "keyframe", "event"],
		"item_type": item_type,
		"color_role": color_role,
		"editable": editable,
		"provenance": provenance,
		"source_ref": source_ref,
		"payload": payload.duplicate(true),
		"validation_state": validation_state,
	}


func get_items_for_track(track_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for it in items:
		if String(it["track_id"]) == track_id:
			out.append(it)
	return out


func find_item(item_id: String) -> Dictionary:
	for it in items:
		if String(it["item_id"]) == item_id:
			return it
	return {}


func is_track_locked(track_id: String) -> bool:
	for tr in tracks:
		if String(tr["track_id"]) == track_id:
			return bool(tr.get("locked", false))
	return false
