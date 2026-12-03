@tool
class_name PFCombatDebugDraw2D
extends Node2D
## Визуализация Swept Hitboxes, Hurtboxes, Broad-Phase Bounds, контактов и нормалей (Pixel Forge v5.1, §25).
## Работает поверх любого набора PFCombatComponent в сцене (включая Combat Quality Lab и режим отладки шоукейса).

@export var draw_hurtboxes: bool = true
@export var draw_hitboxes: bool = true
@export var draw_swept_geometry: bool = true
@export var draw_broad_phase: bool = true
@export var draw_contacts: bool = true
@export var draw_rejected_candidates: bool = true
@export var trace_linger_sec: float = 0.35

var _linger_traces: Array[Dictionary] = [] # { "trace": Dictionary, "ttl": float }
var _linger_contacts: Array[Dictionary] = [] # { "pos": Vector2, "normal": Vector2, "outcome": String, "ttl": float }
var _linger_rejected: Array[Dictionary] = [] # { "pos": Vector2, "reason": String, "ttl": float }
var _paused_frame_snapshot: Dictionary = {}


func set_inspected_frame_snapshot(snap: Dictionary) -> void:
	_paused_frame_snapshot = snap
	queue_redraw()


func clear_inspected_frame() -> void:
	_paused_frame_snapshot.clear()
	queue_redraw()


func clear_traces() -> void:
	_linger_traces.clear()
	_linger_contacts.clear()
	_linger_rejected.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not _paused_frame_snapshot.is_empty():
		queue_redraw()
		return

	# Собираем свежие traces с активных PFCombatComponent в сцене
	for node in get_tree().get_nodes_in_group("pf_combat_component"):
		var cc := node as PFCombatComponent
		if cc == null or not is_instance_valid(cc):
			continue
		for tr in cc.get_last_sweep_traces():
			_linger_traces.append({"trace": tr, "ttl": trace_linger_sec})
		for ac in cc.get_last_accepted_candidates():
			_linger_contacts.append({
				"pos": ac.get("contact_pos", Vector2.ZERO),
				"normal": ac.get("contact_normal", Vector2.UP),
				"outcome": String(ac.get("geom_accuracy", "HIT")),
				"ttl": trace_linger_sec * 1.4,
			})
		for rc in cc.get_last_rejected_candidates():
			_linger_rejected.append({
				"pos": rc.get("contact_pos", Vector2.ZERO),
				"reason": String(rc.get("rejected_reason", "")),
				"ttl": trace_linger_sec,
			})

	for arr in [_linger_traces, _linger_contacts, _linger_rejected]:
		for i in range(arr.size() - 1, -1, -1):
			var d: Dictionary = arr[i] as Dictionary
			d["ttl"] = float(d["ttl"]) - delta
			if float(d["ttl"]) <= 0.0:
				arr.remove_at(i)
	while _linger_traces.size() > 64:
		_linger_traces.pop_front()
	while _linger_contacts.size() > 48:
		_linger_contacts.pop_front()
	while _linger_rejected.size() > 48:
		_linger_rejected.pop_front()

	queue_redraw()


func _draw() -> void:
	if not _paused_frame_snapshot.is_empty():
		_draw_from_snapshot(_paused_frame_snapshot)
		return

	# 1. Все активные PFHurtbox2D в сцене
	if draw_hurtboxes and is_inside_tree():
		for n in get_tree().get_nodes_in_group("pf_hurtbox_2d"):
			var hb := n as PFHurtbox2D
			if hb == null or not is_instance_valid(hb):
				continue
			var r: Rect2 = hb.get_world_bounds()
			var col: Color = Color("#ffcf4d") if hb.is_weakpoint else (Color("#8ca2bd") if hb.is_armored else Color("#4de896"))
			if not hb.is_hurtbox_active():
				col = Color(0.5, 0.5, 0.5, 0.35)
			var local_r := Rect2(to_local(r.position), r.size)
			draw_rect(local_r, Color(col.r, col.g, col.b, 0.16))
			draw_rect(local_r, col, false, 1.0)

	# 2. Swept Hitboxes (previous -> current + intermediate samples + broad phase AABB!)
	if draw_hitboxes or draw_swept_geometry:
		for item in _linger_traces:
			var tr: Dictionary = item["trace"] as Dictionary
			var alpha: float = clampf(float(item["ttl"]) / maxf(0.05, trace_linger_sec), 0.15, 1.0)
			_draw_trace(tr, alpha)

	# 3. Contact Points & Hit Normals
	if draw_contacts:
		for c in _linger_contacts:
			var p: Vector2 = to_local(c["pos"] as Vector2)
			var nrm: Vector2 = c["normal"] as Vector2
			draw_circle(p, 3.0, Color("#fff266"))
			draw_line(p, p + nrm * 12.0, Color("#ff8844"), 1.5)

	# 4. Rejected Candidates
	if draw_rejected_candidates:
		for rc in _linger_rejected:
			var rp: Vector2 = to_local(rc["pos"] as Vector2)
			draw_line(rp - Vector2(3, 3), rp + Vector2(3, 3), Color("#ff5c7a"), 1.0)
			draw_line(rp - Vector2(3, -3), rp + Vector2(3, -3), Color("#ff5c7a"), 1.0)


func _draw_from_snapshot(snap: Dictionary) -> void:
	if draw_hurtboxes:
		for h in (snap.get("hurtboxes", []) as Array):
			var hd: Dictionary = h as Dictionary
			var r: Rect2 = hd.get("bounds", Rect2()) as Rect2
			var lr := Rect2(to_local(r.position), r.size)
			draw_rect(lr, Color(0.3, 0.9, 0.6, 0.2))
			draw_rect(lr, Color("#4de896"), false, 1.0)
	for tr in (snap.get("sweep_traces", []) as Array):
		_draw_trace(tr as Dictionary, 1.0)
	for c in (snap.get("accepted_candidates", []) as Array):
		var cd: Dictionary = c as Dictionary
		var p: Vector2 = to_local(cd.get("contact_pos", Vector2.ZERO) as Vector2)
		var nrm: Vector2 = cd.get("contact_normal", Vector2.UP) as Vector2
		draw_circle(p, 3.5, Color("#fff266"))
		draw_line(p, p + nrm * 14.0, Color("#ff8844"), 1.5)


func _draw_trace(tr: Dictionary, alpha: float) -> void:
	if draw_broad_phase and tr.has("broad_aabb"):
		var ba: Rect2 = tr["broad_aabb"] as Rect2
		var lba := Rect2(to_local(ba.position), ba.size)
		draw_rect(lba, Color(0.4, 0.7, 1.0, 0.28 * alpha), false, 1.0)

	var pa: Vector2 = to_local(tr.get("prev_start", Vector2.ZERO) as Vector2)
	var pb: Vector2 = to_local(tr.get("prev_end", Vector2.ZERO) as Vector2)
	var ca: Vector2 = to_local(tr.get("curr_start", Vector2.ZERO) as Vector2)
	var cb: Vector2 = to_local(tr.get("curr_end", Vector2.ZERO) as Vector2)
	var r: float = float(tr.get("radius", 6.0))

	if draw_swept_geometry:
		# Swept polygon area between prev and curr
		var poly := PackedVector2Array([pa, pb, cb, ca])
		draw_colored_polygon(poly, Color(1.0, 0.45, 0.25, 0.18 * alpha))
		# Промежуточные сэмплы (adaptive samples!)
		for s in (tr.get("samples", []) as Array):
			var sd: Dictionary = s as Dictionary
			var sa: Vector2 = to_local(sd.get("start", Vector2.ZERO) as Vector2)
			var sb: Vector2 = to_local(sd.get("end", Vector2.ZERO) as Vector2)
			draw_line(sa, sb, Color(1.0, 0.85, 0.35, 0.45 * alpha), 1.0)
			draw_arc(sb, r * 0.65, 0.0, TAU, 10, Color(1.0, 0.72, 0.3, 0.30 * alpha), 1.0)
		# Предыдущая геометрия (голубая)
		draw_line(pa, pb, Color(0.35, 0.85, 1.0, 0.65 * alpha), 1.5)

	if draw_hitboxes:
		# Текущая геометрия (ярко-оранжево-красная)
		draw_line(ca, cb, Color(1.0, 0.35, 0.28, 0.92 * alpha), 2.0)
		draw_arc(ca, r, 0.0, TAU, 12, Color(1.0, 0.4, 0.3, 0.65 * alpha), 1.0)
		draw_arc(cb, r, 0.0, TAU, 12, Color(1.0, 0.4, 0.3, 0.65 * alpha), 1.0)
