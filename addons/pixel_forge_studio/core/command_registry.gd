@tool
class_name PFStudioCommandRegistry
extends RefCounted
## Централизованный реестр редакторских команд Studio для Command Palette и горячих клавиш (§§33-34, S11).
## Хоткеи перехватываются ТОЛЬКО когда Studio видим и активен!

signal command_registered(command_id: String)
signal command_executed(command_id: String, result: Variant)

var _commands: Dictionary = {} # command_id -> Dictionary


func register_command(
	command_id: String,
	display_name: String,
	category: String,
	execute_cb: Callable,
	shortcut_text: String = "",
	keywords: PackedStringArray = PackedStringArray(),
	can_execute_cb: Callable = Callable(),
	workspace_context: String = ""
) -> bool:
	if command_id == "" or not execute_cb.is_valid():
		return false
	_commands[command_id] = {
		"command_id": command_id,
		"display_name": display_name,
		"category": category,
		"execute": execute_cb,
		"shortcut": shortcut_text,
		"keywords": Array(keywords),
		"can_execute": can_execute_cb,
		"workspace_context": workspace_context,
	}
	command_registered.emit(command_id)
	return true


func unregister_command(command_id: String) -> void:
	_commands.erase(command_id)


func clear() -> void:
	_commands.clear()


func has_command(command_id: String) -> bool:
	return _commands.has(command_id)


func can_execute(command_id: String, active_workspace_id: String = "") -> bool:
	if not _commands.has(command_id):
		return false
	var cmd: Dictionary = _commands[command_id] as Dictionary
	var ws_ctx: String = String(cmd.get("workspace_context", ""))
	if ws_ctx != "" and active_workspace_id != "" and ws_ctx != active_workspace_id:
		return false
	var cb: Callable = cmd.get("can_execute", Callable()) as Callable
	if cb.is_valid():
		return bool(cb.call())
	return true


func execute(command_id: String, active_workspace_id: String = "") -> Dictionary:
	if not _commands.has(command_id):
		return {"ok": false, "reason": "unknown_command"}
	if not can_execute(command_id, active_workspace_id):
		return {"ok": false, "reason": "cannot_execute"}
	var cmd: Dictionary = _commands[command_id] as Dictionary
	var cb: Callable = cmd.get("execute", Callable()) as Callable
	var res: Variant = cb.call()
	command_executed.emit(command_id, res)
	return {"ok": true, "result": res}


func search(query_text: String = "", active_workspace_id: String = "") -> Array[Dictionary]:
	var q: String = query_text.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	for cmd_v in _commands.values():
		var cmd: Dictionary = cmd_v as Dictionary
		var cid: String = String(cmd["command_id"])
		var disp: String = String(cmd["display_name"])
		var cat: String = String(cmd["category"])
		var ws_ctx: String = String(cmd.get("workspace_context", ""))
		if ws_ctx != "" and active_workspace_id != "" and ws_ctx != active_workspace_id:
			continue
		if q != "":
			var hay: String = ("%s %s %s %s" % [cid, disp, cat, " ".join(cmd.get("keywords", []))]).to_lower()
			if hay.find(q) < 0:
				continue
		var entry: Dictionary = {
			"command_id": cid,
			"display_name": disp,
			"category": cat,
			"shortcut": String(cmd.get("shortcut", "")),
			"enabled": can_execute(cid, active_workspace_id),
		}
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a["category"]) != String(b["category"]):
			return String(a["category"]) < String(b["category"])
		return String(a["display_name"]) < String(b["display_name"])
	)
	return out


func get_command_count() -> int:
	return _commands.size()
