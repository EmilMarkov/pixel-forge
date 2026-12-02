@tool
class_name PFVfxCue
extends Resource
## Ключевое событие временной шкалы PFVfxTimeline (редактируется напрямую в инспекторе Godot).

enum CueAction {
	EMIT_BURST,
	SHOCKWAVE,
	LIGHT_FLASH,
	DISSOLVE_OUT,
	DISSOLVE_IN,
	JUICE_PRESET,
	EMIT_SIGNAL,
}

@export_range(0.0, 10.0, 0.01) var time_sec: float = 0.0
@export var action: CueAction = CueAction.EMIT_BURST
@export var label: String = ""
@export var preset_id: String = "hit_sparks"
@export var local_offset: Vector2 = Vector2.ZERO
@export var count: int = 12
@export var scale_mult: float = 1.0
@export var duration_sec: float = 0.45
@export var color_override: Color = Color(0.0, 0.0, 0.0, 0.0)
@export var signal_tag: String = ""


static func make(
	t: float,
	act: CueAction,
	pid: String = "",
	cnt: int = 12,
	off: Vector2 = Vector2.ZERO,
	dur: float = 0.45,
	col: Color = Color(0.0, 0.0, 0.0, 0.0),
	tag: String = ""
) -> PFVfxCue:
	var c := PFVfxCue.new()
	c.time_sec = t
	c.action = act
	c.preset_id = pid
	c.count = cnt
	c.local_offset = off
	c.duration_sec = dur
	c.color_override = col
	c.signal_tag = tag
	c.label = pid if pid != "" else tag
	return c
