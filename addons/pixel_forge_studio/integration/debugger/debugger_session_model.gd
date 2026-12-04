@tool
class_name PFStudioDebuggerSessionModel
extends RefCounted
## Чистая модель состояния диагностической сессии Godot Debugger (v1.0.2, §§35-42).
##
## Отделена от `EditorDebuggerPlugin`, чтобы одинаково проверяться и в живом редакторе Godot,
## и в автономных headless QA-тестах без привязки к виртуальному классу `EditorDebuggerPlugin`!
##
## Гарантии:
## - Полная Multi-Actor Identity (`actor_key = "<instance_id>:<node_path>"`):
##   20 одноимённых врагов (`Drone`) хранятся и отображаются как 20 независимых записей;
## - Дедупликация боевого лога по `hit_id` и ограничение истории `MAX_HISTORY_ROWS`;
## - Чистый сброс всех сессионных кэшей при остановке сессии (`reset_session()`).

const MAX_HISTORY_ROWS := 200
const MAX_DEDUP_HITS := 256

var session_id: int = -1
var connected: bool = false
var gp_actors: Dictionary = {}        # actor_key -> Dictionary payload
var gp_actor_keys: Array[String] = []
var anim_actors: Dictionary = {}      # actor_key -> Dictionary payload
var anim_actor_keys: Array[String] = []
var combat_hits: Array[Dictionary] = []
var _seen_hit_ids: Array[int] = []


func _init(p_session_id: int = -1) -> void:
	session_id = p_session_id


func reset_session() -> void:
	gp_actors.clear()
	gp_actor_keys.clear()
	anim_actors.clear()
	anim_actor_keys.clear()
	_seen_hit_ids.clear()


func clear_combat_log() -> void:
	combat_hits.clear()
	_seen_hit_ids.clear()


static func make_actor_key(d: Dictionary) -> String:
	var explicit_k: String = String(d.get("actor_key", "")).strip_edges()
	if explicit_k != "":
		return explicit_k
	var iid: int = int(d.get("actor_instance_id", d.get("instance_id", 0)))
	var np: String = String(d.get("actor_node_path", d.get("actor", "Actor")))
	return "%d:%s" % [iid, np]


static func format_actor_option_label(d: Dictionary) -> String:
	var nm: String = String(d.get("actor", "Actor"))
	var iid: int = int(d.get("actor_instance_id", d.get("instance_id", 0)))
	var np: String = String(d.get("actor_node_path", ""))
	if np.length() > 36:
		var segs: PackedStringArray = np.split("/", false)
		if segs.size() >= 2:
			np = ".../%s/%s" % [segs[segs.size() - 2], segs[segs.size() - 1]]
	if iid > 0 and np != "" and np != nm:
		return "%s (#%d — %s)" % [nm, iid, np]
	if iid > 0:
		return "%s (#%d)" % [nm, iid]
	return nm


func ingest_gameplay(d: Dictionary) -> Dictionary:
	var akey: String = make_actor_key(d)
	var is_new: bool = not gp_actors.has(akey)
	gp_actors[akey] = d.duplicate(true)
	if is_new:
		gp_actor_keys.append(akey)
	return {"actor_key": akey, "is_new": is_new, "index": gp_actor_keys.find(akey)}


func ingest_animation(d: Dictionary) -> Dictionary:
	var akey: String = make_actor_key(d)
	var is_new: bool = not anim_actors.has(akey)
	anim_actors[akey] = d.duplicate(true)
	if is_new:
		anim_actor_keys.append(akey)
	return {"actor_key": akey, "is_new": is_new, "index": anim_actor_keys.find(akey)}


func ingest_combat_hit(d: Dictionary) -> bool:
	var hid: int = int(d.get("hit_id", 0))
	if hid > 0:
		if _seen_hit_ids.has(hid):
			return false
		_seen_hit_ids.append(hid)
		while _seen_hit_ids.size() > MAX_DEDUP_HITS:
			_seen_hit_ids.pop_front()
	combat_hits.append(d.duplicate(true))
	while combat_hits.size() > MAX_HISTORY_ROWS:
		combat_hits.pop_front()
	return true
