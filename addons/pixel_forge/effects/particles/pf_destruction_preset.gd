@tool
class_name PFDestructionPreset
extends PFPreset
## Пресеты разрушаемых декораций для Destruction 2D (PFDestructible2D).

@export var max_hp: int = 2
@export var chunk_size_px: int = 4
@export var gravity_y: float = 420.0
@export var bounce_restitution: float = 0.34
@export var burst_speed: float = 82.0
@export var shard_lifetime: float = 2.4
@export var debris_decal: PFDecalManager2D.DecalKind = PFDecalManager2D.DecalKind.WOOD_SPLINTERS
@export var shard_fallback_color: Color = Color("#6b4a30")


func apply_to(target: Node) -> void:
	if target is PFDestructible2D:
		var d: PFDestructible2D = target as PFDestructible2D
		d.max_hp = max_hp
		d.hp = max_hp
		d.chunk_size_px = chunk_size_px
		d.gravity_y = gravity_y
		d.bounce_restitution = bounce_restitution
		d.burst_speed = burst_speed
		d.shard_lifetime = shard_lifetime
		d.debris_decal = debris_decal
		d.shard_fallback_color = shard_fallback_color


static func builtin(id: String) -> PFDestructionPreset:
	var p := PFDestructionPreset.new()
	p.preset_id = id
	p.module_id = "destruction"
	match id:
		"wooden_crate":
			p.display_name = "Wooden Harbor Crate"
			p.description = "Деревянный ящик: лёгкие щепки с отскоком и декаль щепы на камне."
			p.max_hp = 1
			p.chunk_size_px = 4
			p.gravity_y = 390.0
			p.bounce_restitution = 0.38
			p.burst_speed = 86.0
			p.shard_lifetime = 2.4
			p.debris_decal = PFDecalManager2D.DecalKind.WOOD_SPLINTERS
			p.shard_fallback_color = Color("#6b4a30")
		"stone_urn":
			p.display_name = "Cathedral Stone Urn"
			p.description = "Каменная урна/колонна: тяжёлые осколки, низкий отскок и трещина на полу."
			p.max_hp = 2
			p.chunk_size_px = 4
			p.gravity_y = 520.0
			p.bounce_restitution = 0.22
			p.burst_speed = 68.0
			p.shard_lifetime = 2.8
			p.debris_decal = PFDecalManager2D.DecalKind.CRACK_IMPACT
			p.shard_fallback_color = Color("#5b6575")
		_:
			p.display_name = "Resonant Glass Seal"
			p.description = "Хрупкая витражная печать с мелкими яркими осколками и бирюзовым следом."
			p.max_hp = 1
			p.chunk_size_px = 3
			p.gravity_y = 320.0
			p.bounce_restitution = 0.45
			p.burst_speed = 104.0
			p.shard_lifetime = 2.0
			p.debris_decal = PFDecalManager2D.DecalKind.RESONANCE_SIGIL
			p.shard_fallback_color = Color("#7ce6dc")
	return p
