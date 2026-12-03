@tool
class_name PFCombatMovementAdapter
extends RefCounted
## Узкий публичный интерфейс боевого движения, готовый к Advanced Character Controller v5.2 (§§45, 103).
##
## Combat Framework НЕ заменяет физический контроллер персонажа — он формирует именованные
## команды движения со строгим владением (`owner_id`), чтобы очистка старой атаки/реакции
## НИКОГДА не отменяла движение, принадлежащее более новому действию!

signal movement_command_issued(command: Dictionary)
signal movement_command_cancelled(owner_id: int, kind: String)

enum CommandKind {
	ATTACK_MOVEMENT = 0,
	MOVEMENT_LOCK = 1,
	DIRECTION_LOCK = 2,
	DASH_REQUEST = 3,
	KNOCKBACK_REQUEST = 4,
	LAUNCH_REQUEST = 5,
	MOTION_WARPING_REQUEST = 6,
	MOVEMENT_MODIFIER = 7,
	ROOT_MOTION_REQUEST = 8,
}

const KIND_NAMES: Array[String] = [
	"attack_movement", "movement_lock", "direction_lock", "dash_request",
	"knockback_request", "launch_request", "motion_warping_request",
	"movement_modifier", "root_motion_request"
]

var owner_actor: Node = null
var asc: Node = null
var custom_handler: Callable = Callable()

## Активные команды по типу: kind -> { "owner_id": int, "priority": int, "velocity": Vector2, "remaining": float, "deceleration": float, "payload": Dictionary }
var _active_commands: Dictionary = {}
var _next_owner_id: int = 1


func allocate_owner_id() -> int:
	var oid: int = _next_owner_id
	_next_owner_id += 1
	return oid


func issue_command(
	kind: CommandKind,
	owner_id: int,
	velocity: Vector2 = Vector2.ZERO,
	duration_sec: float = 0.0,
	priority: int = 10,
	deceleration: float = 0.0,
	extra: Dictionary = {}
) -> bool:
	if _active_commands.has(kind):
		var cur: Dictionary = _active_commands[kind] as Dictionary
		if int(cur.get("priority", 0)) > priority and int(cur.get("owner_id", 0)) != owner_id:
			return false
	var cmd := {
		"kind": int(kind),
		"kind_name": KIND_NAMES[clampi(int(kind), 0, KIND_NAMES.size() - 1)],
		"owner_id": owner_id,
		"priority": priority,
		"velocity": velocity,
		"duration_sec": maxf(0.0, duration_sec),
		"remaining": maxf(0.0, duration_sec),
		"deceleration": maxf(0.0, deceleration),
		"extra": extra.duplicate(true),
	}
	_active_commands[kind] = cmd
	movement_command_issued.emit(cmd)
	if custom_handler.is_valid():
		custom_handler.call(cmd)
	elif asc != null and is_instance_valid(asc) and asc.has_method("notify_movement_action"):
		asc.call("notify_movement_action", String(cmd["kind_name"]), cmd)
	return true


func request_knockback(
	owner_id: int,
	impulse_vector: Vector2,
	duration_sec: float = 0.16,
	deceleration: float = 420.0,
	resistance_factor: float = 0.0,
	priority: int = 30
) -> Vector2:
	var scale: float = clampf(1.0 - resistance_factor, 0.0, 1.0)
	var final_v: Vector2 = impulse_vector * scale
	if final_v.length() <= 0.01:
		return Vector2.ZERO
	issue_command(CommandKind.KNOCKBACK_REQUEST, owner_id, final_v, duration_sec, priority, deceleration)
	return final_v


## Освобождает только команды, принадлежащие именно этому owner_id (старая атака не трогает новую реакцию!).
func cancel_for_owner(owner_id: int) -> int:
	var removed: int = 0
	for k in _active_commands.keys().duplicate():
		var cmd: Dictionary = _active_commands[k] as Dictionary
		if int(cmd.get("owner_id", 0)) == owner_id:
			var kname: String = String(cmd.get("kind_name", ""))
			_active_commands.erase(k)
			removed += 1
			movement_command_cancelled.emit(owner_id, kname)
			if asc != null and is_instance_valid(asc) and asc.has_method("notify_movement_action"):
				asc.call("notify_movement_action", kname + "_stop", {"owner_id": owner_id, "activation_id": owner_id})
	return removed


func step(dt: float) -> Vector2:
	if dt <= 0.0:
		return Vector2.ZERO
	var total_vel: Vector2 = Vector2.ZERO
	for k in _active_commands.keys().duplicate():
		var cmd: Dictionary = _active_commands[k] as Dictionary
		var dur: float = float(cmd.get("duration_sec", 0.0))
		var vel: Vector2 = cmd.get("velocity", Vector2.ZERO) as Vector2
		total_vel += vel
		var decel: float = float(cmd.get("deceleration", 0.0))
		if decel > 0.0 and vel.length() > 0.001:
			var next_len: float = maxf(0.0, vel.length() - decel * dt)
			cmd["velocity"] = vel.normalized() * next_len
		if dur > 0.0:
			var rem: float = float(cmd.get("remaining", 0.0)) - dt
			cmd["remaining"] = rem
			if rem <= 0.00001:
				var oid: int = int(cmd.get("owner_id", 0))
				var kname: String = String(cmd.get("kind_name", ""))
				_active_commands.erase(k)
				movement_command_cancelled.emit(oid, kname)
	return total_vel


func is_movement_locked() -> bool:
	return _active_commands.has(CommandKind.MOVEMENT_LOCK)


func is_direction_locked() -> bool:
	return _active_commands.has(CommandKind.DIRECTION_LOCK)


func get_active_velocity() -> Vector2:
	var out := Vector2.ZERO
	for k in _active_commands.keys():
		var cmd: Dictionary = _active_commands[k] as Dictionary
		out += cmd.get("velocity", Vector2.ZERO) as Vector2
	return out


func get_active_command_count() -> int:
	return _active_commands.size()


func clear_all() -> void:
	_active_commands.clear()
