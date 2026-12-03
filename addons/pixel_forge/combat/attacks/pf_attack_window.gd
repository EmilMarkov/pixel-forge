@tool
class_name PFAttackWindow
extends Resource
## Декларативное именованное окно атаки (Pixel Forge v5.1, §§12-13).
##
## Каждое окно имеет ЕДИНСТВЕННЫЙ авторитетный источник времени (`time_source`),
## исключая одновременное открытие/закрытие одного хитбокса двумя независимыми таймерами.
## Поддерживает окна, полностью пересечённые за один физический тик (zero lost short windows!).

enum WindowType {
	DAMAGE = 0,
	HITBOX = 1,
	MOVEMENT = 2,
	INVULNERABILITY = 3,
	ARMOR = 4,
	PARRY = 5,
	COMBO = 6,
	CANCEL = 7,
	INPUT_BUFFER = 8,
	TURNING = 9,
	MOTION_WARPING = 10,
	PROJECTILE_SPAWN = 11,
}

enum TimeSource {
	TIME_DRIVEN = 0,            ## Авторитетное игровое время атаки (elapsed_time)
	ANIMATION_EVENT_DRIVEN = 1, ## Авторитетные анимационные события open_event_name / close_event_name
	HYBRID_DRIVEN = 2,          ## Игровое время для окна, анимация для синхронизации позы/сокетов
}

enum WindowPolicy {
	AUTOMATIC = 0,
	EXPLICIT_ONLY = 1,
	EVENT_WITH_TIME_FALLBACK = 2, ## Если анимация отсутствует (animation-less), мягко откатывается на время
}

const WINDOW_TYPE_NAMES: Array[String] = [
	"DAMAGE", "HITBOX", "MOVEMENT", "INVULNERABILITY", "ARMOR", "PARRY",
	"COMBO", "CANCEL", "INPUT_BUFFER", "TURNING", "MOTION_WARPING", "PROJECTILE_SPAWN"
]

@export var window_id: String = "hitbox_main"
@export var window_type: WindowType = WindowType.HITBOX
@export var time_source: TimeSource = TimeSource.TIME_DRIVEN
@export_range(0.0, 10.0, 0.005) var start_time_sec: float = 0.08
@export_range(0.0, 10.0, 0.005) var end_time_sec: float = 0.20
@export var open_event_name: String = ""
@export var close_event_name: String = ""
@export var opening_policy: WindowPolicy = WindowPolicy.AUTOMATIC
@export var closing_policy: WindowPolicy = WindowPolicy.AUTOMATIC
@export var associated_hitbox_ids: PackedStringArray = PackedStringArray()
@export var granted_tags: PackedStringArray = PackedStringArray()
@export var allowed_cancel_tags: PackedStringArray = PackedStringArray()
@export var movement_velocity: Vector2 = Vector2.ZERO
@export var parameters: Dictionary = {}


func get_type_name() -> String:
	return WINDOW_TYPE_NAMES[clampi(int(window_type), 0, WINDOW_TYPE_NAMES.size() - 1)]


func is_time_authoritative(has_animation_adapter: bool = true) -> bool:
	if time_source == TimeSource.TIME_DRIVEN or time_source == TimeSource.HYBRID_DRIVEN:
		return true
	if time_source == TimeSource.ANIMATION_EVENT_DRIVEN and not has_animation_adapter and opening_policy == WindowPolicy.EVENT_WITH_TIME_FALLBACK:
		return true
	return false


func is_hitbox_window() -> bool:
	return window_type == WindowType.HITBOX or window_type == WindowType.DAMAGE


## Возвращает пересечение временного интервала [prev_t, curr_t] с окном [start_time_sec, end_time_sec].
## Даже если окно [0.10, 0.11] полностью прошло внутри одного тика [0.08, 0.14], active = true и sub_interval = [0.10, 0.11]!
func compute_active_subinterval(prev_t: float, curr_t: float) -> Dictionary:
	var eps: float = 0.00001
	var lo: float = maxf(prev_t, start_time_sec)
	var hi: float = minf(curr_t, end_time_sec)
	var crossed: bool = (hi >= lo - eps) and (curr_t >= start_time_sec - eps) and (prev_t <= end_time_sec + eps)
	var still_open: bool = (curr_t >= start_time_sec - eps) and (curr_t < end_time_sec - eps)
	var dur: float = maxf(0.00001, curr_t - prev_t)
	var t0: float = clampf((lo - prev_t) / dur, 0.0, 1.0) if crossed else 0.0
	var t1: float = clampf((hi - prev_t) / dur, 0.0, 1.0) if crossed else 0.0
	return {
		"crossed": crossed,
		"still_open": still_open,
		"interval_start": lo,
		"interval_end": hi,
		"t0": t0,
		"t1": maxf(t0, t1),
	}


static func make(
	p_id: String,
	p_type: WindowType,
	p_start: float,
	p_end: float,
	p_source: TimeSource = TimeSource.TIME_DRIVEN,
	p_hitboxes: PackedStringArray = PackedStringArray()
) -> PFAttackWindow:
	var w := PFAttackWindow.new()
	w.window_id = p_id
	w.window_type = p_type
	w.start_time_sec = p_start
	w.end_time_sec = maxf(p_start, p_end)
	w.time_source = p_source
	w.associated_hitbox_ids = p_hitboxes
	return w
