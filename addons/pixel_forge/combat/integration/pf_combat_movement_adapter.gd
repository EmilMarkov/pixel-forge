@tool
class_name PFCombatMovementAdapter
extends RefCounted
## Узкий публичный интерфейс боевого движения, готовый к Advanced Character Controller v5.2 (Pixel Forge v5.1.1, §§27, 45, 88).
##
## Ключевые гарантии v5.1.1:
## - Составные Owner Tokens (`domain:id:actor:gen`, например `"attack:1"` vs `"reaction:1"`):
##   старая атака НИКОГДА не отменяет реакцию/отбрасывание даже при совпадении числовых ID (§27)!
## - Поддерживает обратную совместимость с числовыми `int` owner_id;
## - Предоставляет уведомление о разрывах движения (`notify_discontinuity`) и снимки перемещения для Relative Motion (§88).

signal movement_command_issued(command: Dictionary)
signal movement_command_cancelled(owner_token: Variant, kind: String)
signal movement_discontinuity(reason: String, prev_pos: Vector2, curr_pos: Vector2)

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

## Активные команды по типу: kind -> { "owner_key": String, "owner_id": Variant, "priority": int, "velocity": Vector2, "remaining": float, "deceleration": float, "extra": Dictionary }
var _active_commands: Dictionary = {}
var _next_owner_id: int = 1
var _generation: int = 1
var _last_snapshot_pos: Vector2 = Vector2.ZERO
var _has_snapshot: bool = false
var _pending_discontinuity: bool = false
var _pending_discontinuity_reason: String = ""


static func make_owner_token(domain: String, owner_id: int, actor_id: int = 0, generation: int = 1) -> String:
	return "%s:%d:%d:%d" % [domain, owner_id, actor_id, generation]


static func normalize_owner_key(owner: Variant) -> String:
	if owner is String:
		return String(owner)
	if owner is Dictionary:
		var d: Dictionary = owner as Dictionary
		return "%s:%d:%d:%d" % [
			String(d.get("domain", "generic")),
			int(d.get("owner_id", 0)),
			int(d.get("actor_id", 0)),
			int(d.get("generation", 1)),
		]
	return "legacy:%s" % str(owner)


func allocate_owner_id() -> int:
	var oid: int = _next_owner_id
	_next_owner_id += 1
	return oid


func allocate_owner_token(domain: String) -> String:
	var oid: int = allocate_owner_id()
	var aid: int = owner_actor.get_instance_id() if (owner_actor != null and is_instance_valid(owner_actor)) else 0
	var g: int = _generation
	_generation += 1
	return make_owner_token(domain, oid, aid, g)


func notify_discontinuity(reason: String = "teleport", new_pos: Vector2 = Vector2.INF) -> void:
	var prev_p: Vector2 = _last_snapshot_pos
	var curr_p: Vector2 = new_pos
	if curr_p == Vector2.INF and owner_actor is Node2D and is_instance_valid(owner_actor):
		curr_p = (owner_actor as Node2D).global_position
	_pending_discontinuity = true
	_pending_discontinuity_reason = reason
	_last_snapshot_pos = curr_p
	_has_snapshot = true
	movement_discontinuity.emit(reason, prev_p, curr_p)


func consume_discontinuity() -> Dictionary:
	if not _pending_discontinuity:
		return {"discontinuity": false, "reason": ""}
	var out := {"discontinuity": true, "reason": _pending_discontinuity_reason}
	_pending_discontinuity = false
	_pending_discontinuity_reason = ""
	return out


func issue_command(
	kind: CommandKind,
	owner_token: Variant,
	velocity: Vector2 = Vector2.ZERO,
	duration_sec: float = 0.0,
	priority: int = 10,
	deceleration: float = 0.0,
	extra: Dictionary = {}
) -> bool:
	var okey: String = normalize_owner_key(owner_token)
	if _active_commands.has(kind):
		var cur: Dictionary = _active_commands[kind] as Dictionary
		if int(cur.get("priority", 0)) > priority and String(cur.get("owner_key", "")) != okey:
			return false
	var cmd := {
		"kind": int(kind),
		"kind_name": KIND_NAMES[clampi(int(kind), 0, KIND_NAMES.size() - 1)],
		"owner_id": owner_token,
		"owner_key": okey,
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
	owner_token: Variant,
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
	issue_command(CommandKind.KNOCKBACK_REQUEST, owner_token, final_v, duration_sec, priority, deceleration)
	return final_v


func request_launch(
	owner_token: Variant,
	launch_vector: Vector2,
	duration_sec: float = 0.25,
	deceleration: float = 280.0,
	priority: int = 35
) -> Vector2:
	if launch_vector.length() <= 0.01:
		return Vector2.ZERO
	issue_command(CommandKind.LAUNCH_REQUEST, owner_token, launch_vector, duration_sec, priority, deceleration)
	return launch_vector


## Освобождает ТОЛЬКО команды, совпадающие по каноническому owner_key (атака #1 НЕ отменяет реакцию #1! §27).
func cancel_for_owner(owner_token: Variant) -> int:
	var okey: String = normalize_owner_key(owner_token)
	var removed: int = 0
	for k in _active_commands.keys().duplicate():
		var cmd: Dictionary = _active_commands[k] as Dictionary
		if String(cmd.get("owner_key", "")) == okey:
			var kname: String = String(cmd.get("kind_name", ""))
			_active_commands.erase(k)
			removed += 1
			movement_command_cancelled.emit(owner_token, kname)
			if asc != null and is_instance_valid(asc) and asc.has_method("notify_movement_action"):
				asc.call("notify_movement_action", kname + "_stop", {"owner_id": owner_token, "owner_key": okey, "activation_id": owner_token})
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
				var otok: Variant = cmd.get("owner_id", 0)
				var kname: String = String(cmd.get("kind_name", ""))
				_active_commands.erase(k)
				movement_command_cancelled.emit(otok, kname)
	if owner_actor is Node2D and is_instance_valid(owner_actor):
		_last_snapshot_pos = (owner_actor as Node2D).global_position
		_has_snapshot = true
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


func get_active_owner_keys() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _active_commands.keys():
		out.append(String((_active_commands[k] as Dictionary).get("owner_key", "")))
	return out


func clear_all() -> void:
	_active_commands.clear()
