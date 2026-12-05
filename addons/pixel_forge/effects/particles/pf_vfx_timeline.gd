@tool
class_name PFVfxTimeline
extends Node2D
## 3.1 Pixel VFX Studio — Редактор и проигрыватель составных VFX-эффектов с временной шкалой.
## Оркестрирует PFVfxEmitter2D, PFShockwave2D, PFDissolveController и PFJuiceManager по ключам PFVfxCue.

signal cue_triggered(index: int, cue: PFVfxCue)
signal timeline_finished()

@export_enum("custom", "bell_climax_combo", "boss_banish_combo", "parry_spark_combo") var timeline_preset: String = "custom":
	set(v):
		timeline_preset = v
		if v != "custom":
			load_preset(v)

@export var cues: Array[PFVfxCue] = []
@export_range(0.1, 10.0, 0.05) var total_duration: float = 1.15
@export var loop: bool = false
@export var auto_create_children: bool = true

@export_group("Bindings (optional)")
@export var emitter_path: NodePath = NodePath("")
@export var shockwave_path: NodePath = NodePath("")
@export var dissolve_path: NodePath = NodePath("")

@export_group("Editor Timeline Preview")
@export var editor_playing: bool = false:
	set(v):
		editor_playing = v
		if v and not _playing:
			play(global_position)
		elif not v:
			stop()

@export_range(0.0, 10.0, 0.01) var preview_time: float = 0.0:
	set(v):
		preview_time = clampf(v, 0.0, maxf(0.1, total_duration))
		if Engine.is_editor_hint() and not _playing:
			seek(preview_time)

var _emitter: PFVfxEmitter2D = null
var _shockwave: PFShockwave2D = null
var _dissolve: PFDissolveController = null
var _playing: bool = false
var _play_t: float = 0.0
var _fired_flags: PackedByteArray = PackedByteArray()
var _origin_world: Vector2 = Vector2.ZERO
var _facing_dir: float = 1.0
var _facing_vec: Vector2 = Vector2.RIGHT
var _use_2d_direction: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if timeline_preset != "custom" and cues.is_empty():
		load_preset(timeline_preset)
	_ensure_components()


func _ensure_components() -> void:
	if emitter_path != NodePath("") and has_node(emitter_path):
		_emitter = get_node(emitter_path) as PFVfxEmitter2D
	if shockwave_path != NodePath("") and has_node(shockwave_path):
		_shockwave = get_node(shockwave_path) as PFShockwave2D
	if dissolve_path != NodePath("") and has_node(dissolve_path):
		_dissolve = get_node(dissolve_path) as PFDissolveController

	for ch in get_children():
		if _emitter == null and ch is PFVfxEmitter2D:
			_emitter = ch as PFVfxEmitter2D
		elif _shockwave == null and ch is PFShockwave2D:
			_shockwave = ch as PFShockwave2D
		elif _dissolve == null and ch is PFDissolveController:
			_dissolve = ch as PFDissolveController

	if auto_create_children:
		if _emitter == null:
			_emitter = PFVfxEmitter2D.new()
			_emitter.name = "_TimelineEmitter"
			_emitter.continuous = false
			_emitter.editor_preview = false
			add_child(_emitter)
		if _shockwave == null:
			_shockwave = PFShockwave2D.new()
			_shockwave.name = "_TimelineShockwave"
			_shockwave.editor_loop_preview = false
			add_child(_shockwave)


func load_preset(id: String) -> void:
	cues.clear()
	match id:
		"bell_climax_combo":
			total_duration = 1.10
			cues.append(PFVfxCue.make(0.00, PFVfxCue.CueAction.EMIT_BURST, "impact_flash", 6, Vector2.ZERO, 0.22, Color("#fff7db"), "flash"))
			cues.append(PFVfxCue.make(0.00, PFVfxCue.CueAction.SHOCKWAVE, "bell_shockwave", 1, Vector2.ZERO, 0.72, Color("#7cf2e6"), "wave_primary"))
			cues.append(PFVfxCue.make(0.00, PFVfxCue.CueAction.EMIT_BURST, "resonance_burst", 24, Vector2.ZERO, 0.65, Color(0, 0, 0, 0), "sparks_main"))
			cues.append(PFVfxCue.make(0.16, PFVfxCue.CueAction.SHOCKWAVE, "bell_shockwave", 1, Vector2.ZERO, 0.68, Color("#ffe08e"), "wave_echo"))
			cues.append(PFVfxCue.make(0.28, PFVfxCue.CueAction.EMIT_BURST, "arcane_sigil", 12, Vector2(0.0, -8.0), 0.75, Color(0, 0, 0, 0), "rising_motes"))
		"boss_banish_combo":
			total_duration = 1.25
			cues.append(PFVfxCue.make(0.00, PFVfxCue.CueAction.EMIT_BURST, "hit_sparks", 20, Vector2(0.0, -24.0), 0.45, Color("#fff2be"), "finisher_sparks"))
			cues.append(PFVfxCue.make(0.04, PFVfxCue.CueAction.SHOCKWAVE, "bell_shockwave", 1, Vector2(0.0, -24.0), 0.56, Color("#7cf0e4"), "banish_ring"))
			cues.append(PFVfxCue.make(0.12, PFVfxCue.CueAction.DISSOLVE_OUT, "", 1, Vector2.ZERO, 0.95, Color("#7cf0e4"), "banish_dissolve"))
			cues.append(PFVfxCue.make(0.18, PFVfxCue.CueAction.EMIT_BURST, "ember_dissolve", 24, Vector2(0.0, -20.0), 0.85, Color(0, 0, 0, 0), "banish_ash"))
		_:
			total_duration = 0.55
			cues.append(PFVfxCue.make(0.00, PFVfxCue.CueAction.EMIT_BURST, "impact_flash", 5, Vector2.ZERO, 0.18, Color("#fff6d6"), "parry_star"))
			cues.append(PFVfxCue.make(0.01, PFVfxCue.CueAction.EMIT_BURST, "hit_sparks", 16, Vector2.ZERO, 0.38, Color(0, 0, 0, 0), "parry_sparks"))
			cues.append(PFVfxCue.make(0.03, PFVfxCue.CueAction.SHOCKWAVE, "bell_shockwave", 1, Vector2.ZERO, 0.32, Color("#ffe394"), "parry_ring"))


func play(origin_world: Vector2 = Vector2(INF, INF), facing_dir: float = 1.0) -> void:
	_ensure_components()
	_origin_world = origin_world if is_finite(origin_world.x) else global_position
	_facing_dir = -1.0 if facing_dir < 0.0 else 1.0
	_facing_vec = Vector2(_facing_dir, 0.0)
	_use_2d_direction = false
	_play_t = 0.0
	_playing = true
	_fired_flags.resize(cues.size())
	for i in _fired_flags.size():
		_fired_flags[i] = 0
	_evaluate_cues(0.0)


## 2D/Top-Down variant: rotates cue offsets and particle burst directions along any 360-degree vector.
func play_directed(origin_world: Vector2, facing_vec: Vector2) -> void:
	_ensure_components()
	_origin_world = origin_world if is_finite(origin_world.x) else global_position
	_facing_vec = facing_vec.normalized() if facing_vec.length_squared() > 0.0001 else Vector2.DOWN
	_facing_dir = -1.0 if _facing_vec.x < 0.0 else 1.0
	_use_2d_direction = true
	_play_t = 0.0
	_playing = true
	_fired_flags.resize(cues.size())
	for i in _fired_flags.size():
		_fired_flags[i] = 0
	_evaluate_cues(0.0)


func stop() -> void:
	_playing = false
	_play_t = 0.0


func seek(t_sec: float) -> void:
	_ensure_components()
	_origin_world = global_position
	_play_t = clampf(t_sec, 0.0, maxf(0.1, total_duration))
	_fired_flags.resize(cues.size())
	for i in _fired_flags.size():
		_fired_flags[i] = 0
	for i in cues.size():
		var c: PFVfxCue = cues[i]
		if c != null and absf(c.time_sec - _play_t) <= 0.025:
			_execute_cue(i, c)


func is_playing() -> bool:
	return _playing


func _process(delta: float) -> void:
	if not _playing:
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	_play_t += dt
	preview_time = minf(_play_t, total_duration)
	_evaluate_cues(_play_t)
	if _play_t >= total_duration:
		if loop or (Engine.is_editor_hint() and editor_playing):
			if _use_2d_direction:
				play_directed(_origin_world, _facing_vec)
			else:
				play(_origin_world, _facing_dir)
		else:
			_playing = false
			timeline_finished.emit()


func _evaluate_cues(t: float) -> void:
	if _fired_flags.size() != cues.size():
		_fired_flags.resize(cues.size())
	for i in cues.size():
		if _fired_flags[i] != 0:
			continue
		var c: PFVfxCue = cues[i]
		if c == null:
			_fired_flags[i] = 1
			continue
		if t >= c.time_sec:
			_fired_flags[i] = 1
			_execute_cue(i, c)


func _execute_cue(index: int, c: PFVfxCue) -> void:
	var off: Vector2 = c.local_offset.rotated(_facing_vec.angle()) if _use_2d_direction else Vector2(c.local_offset.x * _facing_dir, c.local_offset.y)
	var burst_dir: Vector2 = _facing_vec if _use_2d_direction else Vector2(_facing_dir, -0.35)
	var juice_dir: Vector2 = _facing_vec if _use_2d_direction else Vector2(_facing_dir, 0.0)
	var wp: Vector2 = _origin_world + off
	match c.action:
		PFVfxCue.CueAction.EMIT_BURST:
			if _emitter != null:
				if c.preset_id != "" and c.preset_id != "custom":
					PFVfxPreset.builtin(c.preset_id).apply_to(_emitter)
				_emitter.emit_burst(c.count, wp, burst_dir, c.color_override, c.scale_mult)
		PFVfxCue.CueAction.SHOCKWAVE:
			if _shockwave != null:
				var rad: float = 96.0 * c.scale_mult if c.preset_id == "bell_shockwave" else 56.0 * c.scale_mult
				_shockwave.trigger(wp, rad, c.color_override, c.duration_sec, c.signal_tag == "wave_primary")
		PFVfxCue.CueAction.DISSOLVE_OUT:
			if _dissolve != null:
				_dissolve.dissolve_out(c.duration_sec, c.color_override)
		PFVfxCue.CueAction.DISSOLVE_IN:
			if _dissolve != null:
				_dissolve.dissolve_in(c.duration_sec, c.color_override)
		PFVfxCue.CueAction.JUICE_PRESET:
			var jm: PFJuiceManager = PFJuiceManager.find(get_tree())
			if jm != null and c.preset_id != "":
				jm.play_preset(c.preset_id, null, juice_dir)
		PFVfxCue.CueAction.LIGHT_FLASH:
			if _emitter != null:
				PFVfxPreset.builtin("impact_flash").apply_to(_emitter)
				_emitter.emit_burst(maxi(3, c.count), wp, Vector2.ZERO, c.color_override, c.scale_mult)
		PFVfxCue.CueAction.EMIT_SIGNAL:
			pass
	cue_triggered.emit(index, c)
