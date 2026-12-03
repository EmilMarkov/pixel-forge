@tool
class_name PFGameplayTagQuery
extends Resource
## Декларативный иерархический запрос по Gameplay Tags с поддержкой AND / OR / NOT и вложенных подзапросов.
## Ресурс полностью неизменяем во время выполнения — может безопасно разделяться между любым числом акторов.

enum MatchMode {
	ALL_OF = 0,
	ANY_OF = 1,
	NONE_OF = 2,
}

@export var query_name: String = ""
@export var require_all: PackedStringArray = PackedStringArray()
@export var require_any: PackedStringArray = PackedStringArray()
@export var require_none: PackedStringArray = PackedStringArray()
@export var exact_match: bool = false
@export var sub_queries: Array[PFGameplayTagQuery] = []
@export var sub_query_mode: MatchMode = MatchMode.ALL_OF
@export var invert_result: bool = false


func matches(container: PFGameplayTagContainer, depth: int = 0) -> bool:
	if container == null:
		return invert_result
	if depth > 16:
		push_warning("PFGameplayTagQuery: max nesting depth exceeded (possible cyclic sub_queries).")
		return false

	var ok: bool = true
	if not require_all.is_empty() and not container.has_all(require_all, exact_match):
		ok = false
	if ok and not require_any.is_empty() and not container.has_any(require_any, exact_match):
		ok = false
	if ok and not require_none.is_empty() and not container.has_none(require_none, exact_match):
		ok = false

	if ok and not sub_queries.is_empty():
		var valid_subs: int = 0
		var matched_subs: int = 0
		for sq in sub_queries:
			if sq == null:
				continue
			valid_subs += 1
			if sq.matches(container, depth + 1):
				matched_subs += 1
		if valid_subs > 0:
			match sub_query_mode:
				MatchMode.ALL_OF:
					ok = (matched_subs == valid_subs)
				MatchMode.ANY_OF:
					ok = (matched_subs > 0)
				MatchMode.NONE_OF:
					ok = (matched_subs == 0)

	return (not ok) if invert_result else ok


func explain(container: PFGameplayTagContainer) -> Dictionary:
	var matched: bool = matches(container)
	var missing_all := PackedStringArray()
	var blocking_none := PackedStringArray()
	var missing_any := PackedStringArray()
	if container != null:
		missing_all = container.get_missing_tags(require_all, exact_match)
		blocking_none = container.get_matching_tags(require_none, exact_match)
		if not require_any.is_empty() and not container.has_any(require_any, exact_match):
			missing_any = require_any.duplicate()
	return {
		"matched": matched,
		"query_name": query_name,
		"missing_all": missing_all,
		"missing_any": missing_any,
		"blocking_none": blocking_none,
		"inverted": invert_result,
	}


func validate(visited: Dictionary = {}) -> Array[String]:
	var errs: Array[String] = []
	var iid: int = get_instance_id()
	if visited.has(iid):
		errs.append("Cyclic sub_query detected in PFGameplayTagQuery '%s'." % query_name)
		return errs
	visited[iid] = true
	for t in require_all:
		if not PFGameplayTagContainer.is_valid_tag(String(t)):
			errs.append("Invalid tag in require_all: '%s'" % String(t))
	for t in require_any:
		if not PFGameplayTagContainer.is_valid_tag(String(t)):
			errs.append("Invalid tag in require_any: '%s'" % String(t))
	for t in require_none:
		if not PFGameplayTagContainer.is_valid_tag(String(t)):
			errs.append("Invalid tag in require_none: '%s'" % String(t))
	for sq in sub_queries:
		if sq != null:
			errs.append_array(sq.validate(visited))
	visited.erase(iid)
	return errs


static func make(
	req_all: PackedStringArray = PackedStringArray(),
	req_any: PackedStringArray = PackedStringArray(),
	req_none: PackedStringArray = PackedStringArray(),
	exact: bool = false
) -> PFGameplayTagQuery:
	var q := PFGameplayTagQuery.new()
	q.require_all = req_all
	q.require_any = req_any
	q.require_none = req_none
	q.exact_match = exact
	return q
