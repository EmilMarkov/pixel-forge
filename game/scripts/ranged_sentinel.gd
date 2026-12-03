@tool
class_name RangedSentinel
extends Node2D
## Эталонный дальнобойный противник для демонстрации Projectile & Ranged Combat (Pixel Forge v5.1, §74).
## Демонстрирует: запуск атаки, телеграфную подготовку, выпуск независимого PFProjectile2D,
## единый PFHitResolver, прерывание до выпуска и корректную смерть без обращений к удалённому источнику.

@export var max_hp: float = 50.0
@export var facing_left: bool = true

@onready var ability_system: PFAbilitySystemComponent = $SentinelAbilitySystem
@onready var combat_component: PFCombatComponent = $SentinelCombat
@onready var hurtbox: PFHurtbox2D = $SentinelHurtbox
@onready var muzzle: Marker2D = $muzzle
@onready var telegraph_glow: ColorRect = $TelegraphGlow


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if ability_system != null:
		if ability_system.get_attribute_ids().is_empty():
			ability_system.attributes.initialize_from_definitions(
				PFStandardCombatLibrary.make_combat_actor_attributes(max_hp, 60.0, 80.0, 40.0, 12.0, 1.0, 18.0)
			)
		ability_system.grant_ability(PFStandardCombatLibrary.make_sentinel_bolt_ability(), 1, "sentinel_init")
	if combat_component != null:
		combat_component.set_ability_system(ability_system)
		combat_component.initialize_combat()
		combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)


func fire_bolt(aim_dir: Vector2 = Vector2.ZERO) -> PFActivationResult:
	if ability_system == null:
		return PFActivationResult.fail("sentinel_resonance_bolt", PFActivationResult.FailureReason.MISSING_ABILITY)
	var dir: Vector2 = aim_dir if aim_dir.length() > 0.001 else (Vector2.LEFT if facing_left else Vector2.RIGHT)
	var ctx := PFGameplayContext.make(self, ability_system, null, null, "sentinel_resonance_bolt")
	ctx.hit_direction = dir.normalized()
	if telegraph_glow != null:
		telegraph_glow.visible = true
	return ability_system.try_activate_ability("sentinel_resonance_bolt", ctx)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or telegraph_glow == null or ability_system == null:
		return
	telegraph_glow.visible = ability_system.is_ability_active("sentinel_resonance_bolt")
