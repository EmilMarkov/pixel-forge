@tool
class_name PFStudioValidationService
extends RefCounted
## Общая расширяемая система валидации ресурсов Pixel Forge Studio (§§65-69, S12).
##
## Правила:
## - Валидаторы регистрируются по типу ресурса (`register_validator`);
## - НИКОГДА не исправляет ресурсы автоматически без явного действия пользователя;
## - Инкрементальная проверка одного ресурса + пакетная проверка проиндексированных ресурсов по требованию.

signal validation_completed(scope: String, issues: Array[Dictionary])

var _validators: Dictionary = {}        # type_name -> Array[Callable(res: Resource, ctx: Dictionary) -> Array[Dictionary]]
var _last_issues: Array[Dictionary] = []
var _last_project_issues: Array[Dictionary] = []
var _last_validated_path: String = ""


static func make_issue(
	severity: String,
	code: String,
	message: String,
	source_resource: Resource = null,
	property_path: String = "",
	related_resource: Resource = null,
	suggested_action: String = ""
) -> Dictionary:
	return {
		"severity": severity, # "error" | "warning" | "info"
		"code": code,
		"message": message,
		"source_resource": source_resource,
		"source_path": source_resource.resource_path if source_resource != null else "",
		"source_type": PFStudioModuleBridge.get_effective_class_name(source_resource) if source_resource != null else "",
		"property_path": property_path,
		"related_resource": related_resource,
		"suggested_action": suggested_action,
	}


func register_validator(type_name: String, validator_cb: Callable) -> void:
	if type_name == "" or not validator_cb.is_valid():
		return
	var arr: Array = _validators.get(type_name, []) as Array
	if not arr.has(validator_cb):
		arr.append(validator_cb)
	_validators[type_name] = arr


func clear_validators() -> void:
	_validators.clear()


func validate_resource(res: Resource, extra_context: Dictionary = {}) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if res == null:
		return issues

	var type_name: String = PFStudioModuleBridge.get_effective_class_name(res)
	# 1. Вызываем зарегистрированные валидаторы (включая родительские script-классы!)
	var visited_types: Dictionary = {}
	var scr: Script = res.get_script() as Script
	if type_name != "":
		_run_validators_for_type(type_name, res, extra_context, issues)
		visited_types[type_name] = true
	while scr != null:
		var gn: String = String(scr.get_global_name())
		if gn != "" and not visited_types.has(gn):
			_run_validators_for_type(gn, res, extra_context, issues)
			visited_types[gn] = true
		scr = scr.get_base_script()

	# 2. Переиспользуем собственный метод `validate()` ресурса, если он существует (§68)!
	if res.has_method("validate"):
		var raw_errs: Variant = res.call("validate")
		if raw_errs is Array:
			for msg_v in (raw_errs as Array):
				var msg_s: String = String(msg_v)
				if msg_s != "" and not _has_duplicate_message(issues, msg_s):
					issues.append(make_issue("error", "RESOURCE_SELF_VALIDATE", msg_s, res))

	_last_issues = issues
	_last_validated_path = res.resource_path
	validation_completed.emit("resource", issues)
	return issues


func validate_indexed_project(res_index: PFStudioResourceIndex, extra_context: Dictionary = {}) -> Array[Dictionary]:
	var all_issues: Array[Dictionary] = []
	if res_index == null:
		return all_issues
	var entries: Array[Dictionary] = res_index.get_all_entries()
	var seen_ids: Dictionary = {} # "type:id" -> path (для проверки дублирующихся ID в области регистрации! §66)

	for e in entries:
		var p: String = String(e.get("path", ""))
		if p == "" or not ResourceLoader.exists(p):
			continue
		var res: Resource = ResourceLoader.load(p)
		if res == null:
			all_issues.append(make_issue("error", "RESOURCE_LOAD_FAILED", "Failed to load resource: " + p))
			continue
		var ctx := extra_context.duplicate()
		ctx["project_seen_ids"] = seen_ids
		var res_issues: Array[Dictionary] = validate_resource(res, ctx)
		var ec: int = 0
		var wc: int = 0
		for it in res_issues:
			all_issues.append(it)
			if String(it["severity"]) == "error": ec += 1
			elif String(it["severity"]) == "warning": wc += 1
		res_index.set_validation_badge(p, ec, wc)

	_last_project_issues = all_issues
	validation_completed.emit("project", all_issues)
	return all_issues


func get_last_issues() -> Array[Dictionary]:
	return _last_issues.duplicate()


func get_last_project_issues() -> Array[Dictionary]:
	return _last_project_issues.duplicate()


static func count_by_severity(issues: Array[Dictionary]) -> Dictionary:
	var ec: int = 0
	var wc: int = 0
	var ic: int = 0
	for it in issues:
		match String(it.get("severity", "info")):
			"error": ec += 1
			"warning": wc += 1
			_: ic += 1
	return {"errors": ec, "warnings": wc, "info": ic, "total": issues.size()}


func _run_validators_for_type(type_name: String, res: Resource, ctx: Dictionary, out: Array[Dictionary]) -> void:
	if not _validators.has(type_name):
		return
	for cb in (_validators[type_name] as Array):
		if cb is Callable and (cb as Callable).is_valid():
			var found: Variant = (cb as Callable).call(res, ctx)
			if found is Array:
				for it in (found as Array):
					if it is Dictionary:
						out.append(it as Dictionary)


static func _has_duplicate_message(issues: Array[Dictionary], msg: String) -> bool:
	for it in issues:
		if String(it.get("message", "")) == msg:
			return true
	return false
