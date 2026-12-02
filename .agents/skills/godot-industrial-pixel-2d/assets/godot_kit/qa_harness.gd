class_name QaHarness
extends Node
## Универсальный бот-контроллер для автопрохождения и съёмки 480×270 кадров в Godot 4.
## Шаги:
##   {"w": ticks}             — ждать N физических тиков
##   {"p": "action"}          — зажать действие
##   {"r": "action"}          — отпустить действие
##   {"t": "action"}          — короткий тап (3 тика)
##   {"do": Callable}         — выполнить код
##   {"until": Callable, "max": 240, "name": "..."} — ждать условия
##   {"check": Callable, "name": "..."}             — ассерт PASS/FAIL
##   {"shot": "01_open"}      — снять настоящий viewport после отрисовки в shot_dir

signal finished(passed: int, failed: int)

var shot_dir := ""
var quit_when_done := false
var active := false

var _steps: Array = []
var _idx := 0
var _wait := 0
var _until_f := 0
var _tap_rel: Dictionary = {}
var _shot_busy := false
var _pending_shot := ""
var passed := 0
var failed := 0


func start(steps: Array, p_shot_dir: String = "", p_quit: bool = false) -> void:
	_steps = steps
	shot_dir = p_shot_dir
	quit_when_done = p_quit
	_idx = 0
	_wait = 0
	_until_f = 0
	passed = 0
	failed = 0
	active = true


func _physics_process(_delta: float) -> void:
	for a in _tap_rel.keys():
		_tap_rel[a] -= 1
		if _tap_rel[a] <= 0:
			Input.action_release(a)
			_tap_rel.erase(a)
	if not active or _shot_busy:
		return
	if _wait > 0:
		_wait -= 1
		return
	while _idx < _steps.size():
		var st: Dictionary = _steps[_idx]
		if st.has("w"):
			_wait = maxi(0, int(st["w"]) - 1)
			_idx += 1
			return
		elif st.has("p"):
			Input.action_press(StringName(st["p"]))
		elif st.has("r"):
			Input.action_release(StringName(st["r"]))
		elif st.has("t"):
			var act := StringName(st["t"])
			Input.action_press(act)
			_tap_rel[act] = 3
			_idx += 1
			return
		elif st.has("do"):
			(st["do"] as Callable).call()
		elif st.has("until"):
			if not (st["until"] as Callable).call():
				_until_f += 1
				if _until_f > int(st.get("max", 300)):
					print("[QA] FAIL (timeout): ", st.get("name", "until"))
					failed += 1
					_until_f = 0
					_idx += 1
					continue
				return
			_until_f = 0
		elif st.has("check"):
			var ok: bool = (st["check"] as Callable).call()
			if ok:
				passed += 1
				print("[QA] PASS: ", st.get("name", "check"))
			else:
				failed += 1
				print("[QA] FAIL: ", st.get("name", "check"))
		elif st.has("shot"):
			if shot_dir != "":
				_pending_shot = String(st["shot"])
				_shot_busy = true
				_idx += 1
				return
		_idx += 1
	active = false
	for a in _tap_rel.keys():
		Input.action_release(a)
	_tap_rel.clear()
	print("[QA] SUMMARY: %d PASS, %d FAIL" % [passed, failed])
	finished.emit(passed, failed)
	if quit_when_done:
		get_tree().quit(0 if failed == 0 else 1)


func _process(_delta: float) -> void:
	if _pending_shot != "" and shot_dir != "":
		var nm := _pending_shot
		_pending_shot = ""
		_capture(nm)


func _capture(nm: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := shot_dir.path_join("%s.png" % nm)
	img.save_png(path)
	print("[QA] shot -> ", path)
	_shot_busy = false
