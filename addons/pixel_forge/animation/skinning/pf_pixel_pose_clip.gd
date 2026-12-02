@tool
class_name PFPixelPoseClip
extends Resource
## Клип скелетной пиксельной анимации (ключевые позы + кривые переходов + точные интервальные события).

@export var clip_name: String = "idle"
@export_range(0.05, 8.0, 0.02) var duration: float = 0.6
@export var loop: bool = true
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var ease_curve: String = "ease_in_out"

## Массив словарей: { "time": float (0..1), "pose": PFPixelPose, "ease": String }
@export var keyframes: Array[Dictionary] = []

## Массив словарей: { "time": float (0..1), "name": String }
@export var events: Array[Dictionary] = []


func add_keyframe(time_01: float, pose: PFPixelPose, ease_nm: String = "") -> void:
	keyframes.append({
		"time": clampf(time_01, 0.0, 1.0),
		"pose": pose,
		"ease": ease_nm,
	})
	keyframes.sort_custom(_sort_by_time)


func add_event(time_01: float, event_name: String) -> void:
	if event_name == "":
		return
	events.append({
		"time": clampf(time_01, 0.0, 1.0),
		"name": event_name,
	})
	events.sort_custom(_sort_by_time)


func _sort_by_time(a: Dictionary, b: Dictionary) -> bool:
	return float(a.get("time", 0.0)) < float(b.get("time", 0.0))


func sample(time_01: float) -> PFPixelPose:
	if keyframes.is_empty():
		return PFPixelPose.new()
	if keyframes.size() == 1:
		return (keyframes[0]["pose"] as PFPixelPose).clone_pose()

	var t: float = clampf(time_01, 0.0, 1.0)
	var k0: Dictionary = keyframes[0]
	var k1: Dictionary = keyframes[keyframes.size() - 1]
	for i in range(keyframes.size() - 1):
		var a: Dictionary = keyframes[i]
		var b: Dictionary = keyframes[i + 1]
		if t >= float(a["time"]) and t <= float(b["time"]):
			k0 = a
			k1 = b
			break

	var t0: float = float(k0["time"])
	var t1: float = float(k1["time"])
	if t1 <= t0 + 0.0001:
		return (k0["pose"] as PFPixelPose).clone_pose()
	var local_u: float = clampf((t - t0) / (t1 - t0), 0.0, 1.0)
	var curve: String = String(k0.get("ease", ""))
	if curve == "":
		curve = ease_curve
	var shaped: float = PFSpriteClip.eval_curve(local_u, curve)
	return PFPixelPose.blend(k0["pose"] as PFPixelPose, k1["pose"] as PFPixelPose, shaped)


func collect_events(prev_t01: float, curr_t01: float, wrapped: bool) -> Array[String]:
	var fired: Array[String] = []
	for ev in events:
		var et: float = float(ev.get("time", 0.0))
		var nm: String = String(ev.get("name", ""))
		if nm == "":
			continue
		if not wrapped:
			if et > prev_t01 and et <= curr_t01:
				fired.append(nm)
		else:
			if et > prev_t01 or et <= curr_t01:
				fired.append(nm)
	return fired
