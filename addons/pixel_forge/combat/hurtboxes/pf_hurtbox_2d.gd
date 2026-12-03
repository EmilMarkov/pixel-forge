@tool
class_name PFHurtbox2D
extends Area2D
## Компонент области получения попаданий (Pixel Forge v5.1, §§15-16).
##
## Поддерживает множественные области тела (body.head, body.torso, body.armor, body.weakpoint и т.д.),
## приоритет, множители урона и Poise, теги уязвимости/брони, временное отключение и дедупликацию по владельцу.
## Коэффициенты задаются ресурсом/Инспектором — в ядро конкретные значения не зашиваются!

@export var hurtbox_id: String = "torso"
@export var body_region: String = "body.torso"
@export var owner_entity_path: NodePath = NodePath("..")
@export var asc_path: NodePath = NodePath("")
@export var combat_component_path: NodePath = NodePath("")

@export_group("Region Multipliers & Priority")
@export var hurtbox_priority: int = 10
@export_range(0.0, 10.0, 0.05) var damage_multiplier: float = 1.0
@export_range(0.0, 10.0, 0.05) var poise_multiplier: float = 1.0
@export_range(0.0, 10.0, 0.05) var guard_multiplier: float = 1.0
@export var is_weakpoint: bool = false
@export var is_armored: bool = false
@export var enabled: bool = true:
	set(v):
		enabled = v
		monitorable = v
		monitoring = false

@export_group("Tags & Damage Filters")
@export var hurtbox_tags: PackedStringArray = PackedStringArray()
## Словарь множителей по тегам типа урона (например { "damage.pierce": 1.35, "damage.fire": 1.5 }).
@export var damage_type_multipliers: Dictionary = {}
@export var immune_damage_types: PackedStringArray = PackedStringArray()
@export var socket_attachment_name: String = ""
@export var socket_local_offset: Vector2 = Vector2.ZERO
@export var surface_material: String = "flesh"

var _owner_entity: Node = null
var _asc: Node = null
var _combat: Node = null
var _discontinuity_pending: bool = false
var _discontinuity_reason: String = ""
var discontinuity_seq: int = 0
var last_discontinuity_reason: String = ""


## Сообщает системе относительного движения о разрыве (телепортация, принудительная смена позы, разворот, §11).
func notify_discontinuity(reason: String = "explicit_teleport") -> void:
	_discontinuity_pending = true
	_discontinuity_reason = reason
	discontinuity_seq += 1
	last_discontinuity_reason = reason


func consume_discontinuity_flag() -> bool:
	var was: bool = _discontinuity_pending
	_discontinuity_pending = false
	_discontinuity_reason = ""
	return was


func _ready() -> void:
	monitorable = enabled
	monitoring = false
	add_to_group("pf_hurtbox_2d")
	if Engine.is_editor_hint():
		return
	resolve_links()
	if _combat != null and _combat.has_method("register_hurtbox"):
		_combat.call("register_hurtbox", self)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	if _combat != null and is_instance_valid(_combat) and _combat.has_method("unregister_hurtbox"):
		_combat.call("unregister_hurtbox", self)


func resolve_links() -> void:
	if not owner_entity_path.is_empty():
		_owner_entity = get_node_or_null(owner_entity_path)
	if _owner_entity == null:
		_owner_entity = get_parent()
	if not asc_path.is_empty():
		_asc = get_node_or_null(asc_path)
	if _asc == null and _owner_entity != null:
		_asc = PFTargetingQuery2D.resolve_asc_for_node(_owner_entity)
	if not combat_component_path.is_empty():
		_combat = get_node_or_null(combat_component_path)
	if _combat == null and _owner_entity != null:
		_combat = resolve_combat_for_node(_owner_entity)


func get_owner_entity() -> Node:
	if _owner_entity == null or not is_instance_valid(_owner_entity):
		resolve_links()
	return _owner_entity


func get_canonical_entity_id() -> int:
	var ent: Node = get_owner_entity()
	if ent != null and is_instance_valid(ent):
		return ent.get_instance_id()
	return get_instance_id()


func get_asc() -> Node:
	if _asc == null or not is_instance_valid(_asc):
		resolve_links()
	return _asc


func get_combat_component() -> Node:
	if _combat == null or not is_instance_valid(_combat):
		resolve_links()
	return _combat


func is_hurtbox_active() -> bool:
	return enabled and is_inside_tree() and monitorable


func is_immune_to_damage_type(dt_tag: String) -> bool:
	for im in immune_damage_types:
		if PFGameplayTagContainer.tag_matches_hierarchy(dt_tag, String(im)):
			return true
	return false


func get_damage_multiplier_for_type(dt_tag: String) -> float:
	var mul: float = damage_multiplier
	for k in damage_type_multipliers.keys():
		if PFGameplayTagContainer.tag_matches_hierarchy(dt_tag, String(k)):
			mul *= float(damage_type_multipliers[k])
	return maxf(0.0, mul)


func get_world_bounds() -> Rect2:
	var best := Rect2(global_position - Vector2(8.0, 8.0), Vector2(16.0, 16.0))
	var first: bool = true
	for ch in get_children():
		if ch is CollisionShape2D:
			var cs: CollisionShape2D = ch as CollisionShape2D
			if cs.disabled or cs.shape == null:
				continue
			var sh_r: Rect2 = cs.shape.get_rect()
			var xf: Transform2D = cs.global_transform
			var p0: Vector2 = xf * sh_r.position
			var p1: Vector2 = xf * (sh_r.position + Vector2(sh_r.size.x, 0.0))
			var p2: Vector2 = xf * (sh_r.position + sh_r.size)
			var p3: Vector2 = xf * (sh_r.position + Vector2(0.0, sh_r.size.y))
			var lo := Vector2(minf(minf(p0.x, p1.x), minf(p2.x, p3.x)), minf(minf(p0.y, p1.y), minf(p2.y, p3.y)))
			var hi := Vector2(maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x)), maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y)))
			var wr := Rect2(lo, hi - lo)
			best = wr if first else best.merge(wr)
			first = false
	return best


static func resolve_combat_for_node(n: Node) -> Node:
	if n == null or not is_instance_valid(n):
		return null
	if n.has_method("try_start_attack") and n.has_method("resolve_hit"):
		return n
	var prop: Variant = n.get("combat_component")
	if prop is Node and is_instance_valid(prop):
		return prop as Node
	for ch in n.get_children():
		if ch.has_method("try_start_attack") and ch.has_method("resolve_hit"):
			return ch
	return null
