@tool
class_name PFDamageProfile
extends Resource
## Декларативный ресурс урона (Pixel Forge v5.1, §§30-33).
## Поддерживает мультикомпонентные типы урона через Gameplay Tags, модели брони/сопротивлений,
## Poise/Guard/Knockback, щиты, криты, дополнительные эффекты и пользовательский расчёт.

enum ArmorModel {
	FLAT_REDUCTION = 0,         ## Final = max(min, dmg - armor * factor)
	PERCENTAGE_REDUCTION = 1,   ## Final = dmg * (1 - clamp(armor * factor, 0, max_reduction))
	ARMOR_CURVE = 2,            ## Final = dmg * (curve_k / (curve_k + max(0, armor * factor)))
	NONE = 3,
}

enum CriticalPolicy {
	USE_SOURCE_ATTRIBUTE = 0,
	ALWAYS_CRIT = 1,
	NEVER_CRIT = 2,
	FIXED_CHANCE = 3,
}

## Режим применения пользовательской формулы custom_calculator (§42):
## - FORMULA_ONLY (по умолчанию): формула заменяет расчёт базового урона, но ОБЯЗАТЕЛЬНЫЕ правила защиты
##   (Immunity / Dodge / Parry / Block Scale / Hurtbox Immunity / NaN-валидация / min-max) всегда применяются!
## - FULL_OVERRIDE_EXPLICIT: разработчик осознанно берет ответственность за полный расчёт (NaN/Inf всё равно отсеиваются).
enum CustomCalculatorMode {
	FORMULA_ONLY = 0,
	FULL_OVERRIDE_EXPLICIT = 1,
}

@export var profile_id: String = "dmg_standard"
@export var base_damage: float = 18.0
@export var damage_type_tag: String = "damage.physical"
## Дополнительные компоненты урона (например Fire Sword: Physical 30 + Fire 15, §31).
## Формат элемента: { "damage_type": String, "base_damage": float, "source_scaling_attribute": String, "source_scaling_factor": float, "resistance_attribute": String, "armor_penetration": float, "resistance_penetration": float, "cue_tag": String }
@export var extra_damage_components: Array[Dictionary] = []

@export_group("Attribute Scaling & Critical")
@export var source_scaling_attribute: String = "attack_power"
@export var source_scaling_factor: float = 0.5
@export var target_scaling_attribute: String = ""
@export var target_scaling_factor: float = 0.0
@export var critical_policy: CriticalPolicy = CriticalPolicy.USE_SOURCE_ATTRIBUTE
@export_range(0.0, 1.0, 0.01) var fixed_crit_chance: float = 0.0
@export var crit_chance_attribute: String = "crit_chance"
@export var crit_multiplier_attribute: String = "crit_multiplier"
@export var default_crit_multiplier: float = 1.5

@export_group("Armor, Resistance & Shield")
@export var armor_model: ArmorModel = ArmorModel.FLAT_REDUCTION
@export var armor_attribute: String = "defense"
@export var armor_factor: float = 0.5
@export var armor_curve_k: float = 50.0
@export_range(0.0, 0.95, 0.01) var armor_max_percent_reduction: float = 0.85
@export var armor_penetration_flat: float = 0.0
@export_range(0.0, 1.0, 0.01) var armor_penetration_percent: float = 0.0
@export var resistance_attribute: String = ""
@export_range(0.0, 1.0, 0.01) var resistance_penetration: float = 0.0
@export var ignore_armor_for_true_damage: bool = true
@export var absorb_with_shield: bool = true
@export var shield_damage_multiplier: float = 1.0
@export var min_damage: float = 0.0
@export var max_damage: float = 99999.0
@export var allow_negative_damage_as_heal: bool = false

@export_group("Poise, Guard & Knockback")
@export var poise_damage: float = 12.0
@export var guard_damage: float = 16.0
@export var knockback_strength: float = 95.0
@export var knockback_vertical_launch: float = -24.0
@export var knockback_duration_sec: float = 0.16
@export var hit_stop_sec: float = 0.045
@export var hit_stop_policy: PFCombatTime.FreezePolicy = PFCombatTime.FreezePolicy.PRESENTATION_ONLY

@export_group("Defense Interaction Rules")
@export var can_be_blocked: bool = true
@export var can_be_parried: bool = true
@export var can_be_dodged: bool = true
@export var breaks_super_armor: bool = false
@export var breaks_hyper_armor: bool = false
@export var block_chip_multiplier_override: float = -1.0

@export_group("Additional Gameplay Effects & Cues")
@export var on_hit_effects: Array[PFGameplayEffect] = []
@export var on_critical_effects: Array[PFGameplayEffect] = []
@export var on_block_effects: Array[PFGameplayEffect] = []
@export var on_parry_effects: Array[PFGameplayEffect] = []
@export var cue_tag: String = "cue.combat.hit"
@export var presentation_profile_id: String = "light_hit"

## Опциональная точка расширения для пользовательской формулы (Callable(profile, req, src_asc, tgt_asc, rng) -> Dictionary).
var custom_calculator: Callable = Callable()
@export var custom_calculator_mode: CustomCalculatorMode = CustomCalculatorMode.FORMULA_ONLY


func get_all_components() -> Array[Dictionary]:
	var out: Array[Dictionary] = [{
		"damage_type": damage_type_tag if damage_type_tag != "" else "damage.physical",
		"base_damage": base_damage,
		"source_scaling_attribute": source_scaling_attribute,
		"source_scaling_factor": source_scaling_factor,
		"target_scaling_attribute": target_scaling_attribute,
		"target_scaling_factor": target_scaling_factor,
		"resistance_attribute": resistance_attribute,
		"armor_penetration_flat": armor_penetration_flat,
		"armor_penetration_percent": armor_penetration_percent,
		"resistance_penetration": resistance_penetration,
		"cue_tag": cue_tag,
	}]
	for comp in extra_damage_components:
		if comp is Dictionary:
			out.append((comp as Dictionary).duplicate(true))
	return out


func is_true_damage_type(dt_tag: String) -> bool:
	return PFGameplayTagContainer.tag_matches_hierarchy(dt_tag, "damage.true")


static func make(
	p_id: String,
	p_base: float,
	p_type: String = "damage.physical",
	p_poise: float = 12.0,
	p_guard: float = 16.0,
	p_kb: float = 90.0
) -> PFDamageProfile:
	var dp := PFDamageProfile.new()
	dp.profile_id = p_id
	dp.base_damage = p_base
	dp.damage_type_tag = p_type
	dp.poise_damage = p_poise
	dp.guard_damage = p_guard
	dp.knockback_strength = p_kb
	return dp
