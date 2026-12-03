@tool
class_name PFCombatDebugDraw2D
extends Node2D
## Визуализация Swept Hitboxes, относительного движения Hurtboxes, Broad-Phase Bounds,
## фактических сэмплов, контактов, нормалей и гарантий покрытия (Pixel Forge v5.1.1, §65).
## Работает поверх любого набора PFCombatComponent в сцене (включая Combat Quality Lab и режим отладки шоукейса).

@export var draw_hurtboxes: bool = true
@export var draw_hurtbox_motion: bool = true
@export var draw_hitboxes: bool = true
@export var draw_swept_geometry: bool = true
@export var draw_broad_phase: bool = true
@export var draw_contacts: bool = true
@export var draw_rejected_candidates: bool = true
@export var draw_accuracy_badges: bool = true
@export var trace_linger_sec: float = 0.35

var _linger_traces: Array[Dictionary] = [] # { "trace": Dictionary, "ttl": float }
var _linger_contacts: Array[Dictionary] = [] # { "pos": Vector2, "normal": Vector2, "outcome": String, "contact_t": float, "ttl": float }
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
				"contact_t": float(ac.get("contact_t", 1.0)),
				"guaranteed": bool(ac.get("guaranteed_coverage", true)),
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

	# 1. Все активные PFHurtbox2D в сцене + их предыдущие/swept границы из снимков (§65)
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

	# 2. Swept Hitboxes (previous -> current + actual samples + broad phase AABB + relative hurtbox motion!)
	if draw_hitboxes or draw_swept_geometry:
		var last_idx: int = _linger_traces.size() - 1
		for idx in _linger_traces.size():
			var item: Dictionary = _linger_traces[idx]
			var tr: Dictionary = item["trace"] as Dictionary
			var alpha: float = clampf(float(item["ttl"]) / maxf(0.05, trace_linger_sec), 0.15, 1.0)
			_draw_trace(tr, alpha, idx == last_idx)

	# 3. Contact Points, Hit Normals & Contact Time (подпись времени контакта только у последнего контакта, без наслоения!)
	if draw_contacts:
		var fnt: Font = ThemeDB.fallback_font
		var last_c: int = _linger_contacts.size() - 1
		for idx in _linger_contacts.size():
			var c: Dictionary = _linger_contacts[idx]
			var p: Vector2 = to_local(c["pos"] as Vector2)
			var nrm: Vector2 = c["normal"] as Vector2
			var guar: bool = bool(c.get("guaranteed", true))
			draw_circle(p, 3.0, Color("#fff266") if guar else Color("#ffb866"))
			draw_line(p, p + nrm * 12.0, Color("#ff8844"), 1.5)
			if idx == last_c and draw_accuracy_badges and fnt != null:
				draw_string(fnt, p + Vector2(5.0, -4.0), "t=%.2f" % float(c.get("contact_t", 1.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color("#fff6b0"))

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
			if draw_hurtbox_motion and hd.has("prev_bounds"):
				var pr: Rect2 = hd["prev_bounds"] as Rect2
				var lpr := Rect2(to_local(pr.position), pr.size)
				draw_rect(lpr, Color(0.35, 0.85, 1.0, 0.35), false, 1.0)
				if hd.has("swept_bounds"):
					var sr: Rect2 = hd["swept_bounds"] as Rect2
					draw_rect(Rect2(to_local(sr.position), sr.size), Color(0.35, 0.85, 1.0, 0.12))
				draw_line(lpr.get_center(), Rect2(to_local(r.position), r.size).get_center(), Color(0.35, 0.9, 1.0, 0.55), 1.0)
			var lr := Rect2(to_local(r.position), r.size)
			var hcol: Color = Color("#ff88aa") if bool(hd.get("discontinuity", false)) else Color("#4de896")
			draw_rect(lr, Color(hcol.r, hcol.g, hcol.b, 0.2))
			draw_rect(lr, hcol, false, 1.0)
	for tr in (snap.get("sweep_traces", []) as Array):
		_draw_trace(tr as Dictionary, 1.0)
	for c in (snap.get("accepted_candidates", []) as Array):
		var cd: Dictionary = c as Dictionary
		var p: Vector2 = to_local(cd.get("contact_pos", Vector2.ZERO) as Vector2)
		var nrm: Vector2 = cd.get("contact_normal", Vector2.UP) as Vector2
		draw_circle(p, 3.5, Color("#fff266"))
		draw_line(p, p + nrm * 14.0, Color("#ff8844"), 1.5)


func _draw_trace(tr: Dictionary, alpha: float, show_badge: bool = false) -> void:
	var guar: bool = bool(tr.get("guaranteed_coverage", false))
	var within_tol: bool = bool(tr.get("sampling_error_within_tolerance", guar))
	var acc_name: String = String(tr.get("accuracy", ""))
	var is_budget_lim: bool = acc_name == "swept_budget_limited"
	var is_unverified: bool = not within_tol and not guar

	# 1. Conservative Broad Phase AABB (голубой = точность в допуске / exact, янтарный = frame-bridged/discrete, розовый = budget_limited!)
	if draw_broad_phase and tr.has("broad_aabb"):
		var ba: Rect2 = tr["broad_aabb"] as Rect2
		var lba := Rect2(to_local(ba.position), ba.size)
		var bp_col: Color = Color(1.0, 0.42, 0.68, 0.55 * alpha) if is_budget_lim else (
			Color(1.0, 0.78, 0.36, 0.45 * alpha) if is_unverified else Color(0.4, 0.78, 1.0, 0.38 * alpha)
		)
		draw_rect(lba, bp_col, false, 1.0)
		if show_badge and draw_accuracy_badges and ThemeDB.fallback_font != null:
			var tag_s: String = "LIMIT" if is_budget_lim else ("EXACT" if guar else ("TOL" if within_tol else ("BRIDGE" if acc_name.find("bridged") >= 0 else "DISC")))
			var badge: String = "N=%d/%d err=%.1fpx [%s]" % [
				int(tr.get("actual_intervals", 0)),
				int(tr.get("requested_intervals", 0)),
				float(tr.get("error_px", 0.0)),
				tag_s
			]
			draw_string(ThemeDB.fallback_font, lba.position + Vector2(2.0, -3.0), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, bp_col)

	# 2. Относительное движение Hurtbox-целей из трассы (§65)
	if draw_hurtbox_motion and tr.has("relative_hurtboxes"):
		for rh_v in (tr["relative_hurtboxes"] as Array):
			var rh := rh_v as Dictionary
			var pb_h: Rect2 = rh.get("prev_bounds", Rect2()) as Rect2
			var cb_h: Rect2 = rh.get("curr_bounds", Rect2()) as Rect2
			var lpb := Rect2(to_local(pb_h.position), pb_h.size)
			var lcb := Rect2(to_local(cb_h.position), cb_h.size)
			draw_rect(lpb, Color(0.4, 0.9, 1.0, 0.40 * alpha), false, 1.0)
			if not bool(rh.get("discontinuity", false)):
				draw_line(lpb.get_center(), lcb.get_center(), Color(0.4, 0.9, 1.0, 0.65 * alpha), 1.0)

	var pa: Vector2 = to_local(tr.get("prev_start", Vector2.ZERO) as Vector2)
	var pb: Vector2 = to_local(tr.get("prev_end", Vector2.ZERO) as Vector2)
	var ca: Vector2 = to_local(tr.get("curr_start", Vector2.ZERO) as Vector2)
	var cb: Vector2 = to_local(tr.get("curr_end", Vector2.ZERO) as Vector2)
	var r: float = float(tr.get("radius", 6.0))

	if draw_swept_geometry:
		# Рисуем закрашенный полигон только если он невырожден и не самопересекается
		var poly := PackedVector2Array([pa, pb, cb, ca])
		var area2: float = absf((pb - pa).cross(cb - pa)) + absf((cb - pa).cross(ca - pa))
		if area2 > 1.0 and pa.distance_to(pb) > 0.5 and pa.distance_to(ca) > 0.5 and Geometry2D.triangulate_polygon(poly).size() >= 3:
			draw_colored_polygon(poly, Color(1.0, 0.45, 0.25, 0.16 * alpha))
		for s in (tr.get("samples", []) as Array):
			var sd: Dictionary = s as Dictionary
			var sa: Vector2 = to_local(sd.get("start", Vector2.ZERO) as Vector2)
			var sb: Vector2 = to_local(sd.get("end", Vector2.ZERO) as Vector2)
			draw_line(sa, sb, Color(1.0, 0.85, 0.35, 0.48 * alpha), 1.0)
			draw_arc(sb, r * 0.65, 0.0, TAU, 10, Color(1.0, 0.72, 0.3, 0.32 * alpha), 1.0)
		draw_line(pa, pb, Color(0.35, 0.85, 1.0, 0.65 * alpha), 1.5)

	if draw_hitboxes:
		draw_line(ca, cb, Color(1.0, 0.35, 0.28, 0.92 * alpha), 2.0)
		draw_arc(ca, r, 0.0, TAU, 12, Color(1.0, 0.4, 0.3, 0.65 * alpha), 1.0)
		draw_arc(cb, r, 0.0, TAU, 12, Color(1.0, 0.4, 0.3, 0.65 * alpha), 1.0)
