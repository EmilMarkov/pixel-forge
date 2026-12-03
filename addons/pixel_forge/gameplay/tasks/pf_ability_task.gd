@tool
class_name PFAbilityTask
extends RefCounted
## Базовый класс асинхронных/многокадровых задач способности (Pixel Forge v5.0).
##
## Гарантии жизненного цикла (§24):
## - Каждая задача привязана к конкретному PFAbilityInstance;
## - При завершении или отмене способности задача автоматически получает `cancel()` и очищает все подписки ровно один раз;
## - После отмены задача НЕ отправляет никаких сигналов (гарантия тишины после cancel);
## - Время задач идёт строго от fixed-tick симуляции ASC (независимо от FPS).

enum TaskState {
	IDLE = 0,
	RUNNING = 1,
	COMPLETED = 2,
	CANCELLED = 3,
	FAILED = 4,
}

const STATE_NAMES: Array[String] = ["IDLE", "RUNNING", "COMPLETED", "CANCELLED", "FAILED"]

signal task_completed(result: Dictionary)
signal task_cancelled(reason: String)
signal task_failed(reason: String)

var task_id: int = 0
var task_name: String = "Task"
var state: TaskState = TaskState.IDLE
var ability_instance: RefCounted = null
var asc: Node = null
var elapsed_time: float = 0.0
var leftover_dt: float = 0.0
var last_result: Dictionary = {}
var last_reason: String = ""

var on_completed_cb: Callable = Callable()
var on_cancelled_cb: Callable = Callable()
var on_failed_cb: Callable = Callable()

var _cleaned_up: bool = false


func is_running() -> bool:
	return state == TaskState.RUNNING


func is_finished() -> bool:
	return state == TaskState.COMPLETED or state == TaskState.CANCELLED or state == TaskState.FAILED


func get_state_name() -> String:
	return STATE_NAMES[clampi(int(state), 0, STATE_NAMES.size() - 1)]


func on_complete(cb: Callable) -> PFAbilityTask:
	on_completed_cb = cb
	return self


func on_cancel(cb: Callable) -> PFAbilityTask:
	on_cancelled_cb = cb
	return self


func on_fail(cb: Callable) -> PFAbilityTask:
	on_failed_cb = cb
	return self


func start(p_instance: RefCounted, p_asc: Node, p_task_id: int = 0) -> void:
	if state != TaskState.IDLE:
		return
	ability_instance = p_instance
	asc = p_asc
	if p_task_id > 0:
		task_id = p_task_id
	state = TaskState.RUNNING
	elapsed_time = 0.0
	leftover_dt = 0.0
	_cleaned_up = false
	_on_start()


func tick(dt: float) -> void:
	if state != TaskState.RUNNING:
		return
	if dt < 0.0:
		return
	elapsed_time += dt
	_on_tick(dt)


func complete(result: Dictionary = {}) -> void:
	if state != TaskState.RUNNING:
		return
	state = TaskState.COMPLETED
	last_result = result.duplicate(true)
	var cb: Callable = on_completed_cb
	_clear_callbacks()
	_cleanup_once()
	task_completed.emit(last_result)
	if cb.is_valid():
		cb.call(last_result)


func cancel(reason: String = "cancelled") -> void:
	if state != TaskState.RUNNING:
		return
	state = TaskState.CANCELLED
	last_reason = reason
	var cb: Callable = on_cancelled_cb
	_clear_callbacks()
	_cleanup_once()
	task_cancelled.emit(reason)
	if cb.is_valid():
		cb.call(reason)


func fail(reason: String = "failed") -> void:
	if state != TaskState.RUNNING:
		return
	state = TaskState.FAILED
	last_reason = reason
	var cb: Callable = on_failed_cb
	_clear_callbacks()
	_cleanup_once()
	task_failed.emit(reason)
	if cb.is_valid():
		cb.call(reason)


func _clear_callbacks() -> void:
	on_completed_cb = Callable()
	on_cancelled_cb = Callable()
	on_failed_cb = Callable()


func _cleanup_once() -> void:
	if _cleaned_up:
		return
	_cleaned_up = true
	_on_cleanup()
	ability_instance = null
	asc = null


func _on_start() -> void:
	pass


func _on_tick(_dt: float) -> void:
	pass


func _on_cleanup() -> void:
	pass


func get_debug_dict() -> Dictionary:
	return {
		"task_id": task_id,
		"task_name": task_name,
		"state": get_state_name(),
		"elapsed": elapsed_time,
	}
