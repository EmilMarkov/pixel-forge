@tool
class_name PFStandardAbilityLibrary
extends RefCounted
## Библиотека стандартных атрибутов, эффектов, Cues и 8 обязательных способностей Pixel Forge v5.0 (§48–§49).
## Все возвращаемые Resource являются неизменяемыми определениями и могут разделяться между акторами.


# ============================================================================== АТРИБУТЫ
static func make_standard_actor_attributes(
	max_hp: float = 100.0,
	max_stamina: float = 100.0,
	max_mana: float = 50.0,
	move_speed: float = 86.0,
	attack_power: float = 15.0,
	defense: float = 2.0,
	health_max_policy: PFAttributeDefinition.MaxChangePolicy = PFAttributeDefinition.MaxChangePolicy.PRESERVE_CURRENT
) -> Array[PFAttributeDefinition]:
	return [
		PFAttributeDefinition.make("max_health", max_hp, 1.0, 9999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Max Health", PFAttributeDefinition.AttributeRole.CAPACITY),
		PFAttributeDefinition.make("health", max_hp, 0.0, max_hp, true, "max_health", true, health_max_policy, "Health", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("max_stamina", max_stamina, 1.0, 9999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Max Stamina", PFAttributeDefinition.AttributeRole.CAPACITY),
		PFAttributeDefinition.make("stamina", max_stamina, 0.0, max_stamina, true, "max_stamina", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Stamina", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("max_mana", max_mana, 0.0, 9999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Max Mana", PFAttributeDefinition.AttributeRole.CAPACITY),
		PFAttributeDefinition.make("mana", max_mana, 0.0, max_mana, true, "max_mana", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Mana", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("movement_speed", move_speed, 0.0, 600.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Move Speed", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("attack_power", attack_power, 0.0, 9999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Attack Power", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("defense", defense, 0.0, 999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Defense", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("shield", 0.0, 0.0, 9999.0, true, "", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Shield", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("crit_chance", 0.10, 0.0, 1.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Crit Chance", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("crit_multiplier", 1.5, 1.0, 5.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Crit Mult", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("cooldown_multiplier", 1.0, 0.05, 5.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Cooldown Mult", PFAttributeDefinition.AttributeRole.STATISTIC),
	]


# ============================================================================== СТАНДАРТНЫЕ CUES
static func make_standard_cues() -> Array[PFGameplayCue]:
	var cues: Array[PFGameplayCue] = []

	var c_dash := PFGameplayCue.new()
	c_dash.cue_tag = "cue.dash"
	c_dash.display_name = "Dash Cue"
	c_dash.attachment_mode = PFGameplayCue.AttachmentMode.ATTACH_TO_TARGET
	c_dash.presentation_scope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
	c_dash.trail_enabled = true
	c_dash.trail_color = Color("#72d4ff")
	c_dash.afterimage_burst = 1
	c_dash.vfx_enabled = true
	c_dash.vfx_color = Color("#8ee6ff")
	c_dash.vfx_burst_count = 8
	c_dash.audio_enabled = true
	c_dash.sfx_name = "dash"
	c_dash.camera_shake_trauma = 0.08
	cues.append(c_dash)

	var c_fire := PFGameplayCue.new()
	c_fire.cue_tag = "cue.fire_dash"
	c_fire.display_name = "Fire Dash Cue"
	c_fire.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_fire.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_fire.presentation_scope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
	c_fire.light_enabled = true
	c_fire.light_color = Color("#ff8a34")
	c_fire.light_energy = 1.65
	c_fire.light_radius_px = 78.0
	c_fire.light_duration_sec = 0.25
	c_fire.vfx_enabled = true
	c_fire.vfx_preset = "fire"
	c_fire.vfx_color = Color("#ff7722")
	c_fire.vfx_burst_count = 16
	c_fire.trail_enabled = true
	c_fire.trail_color = Color("#ff6a1a")
	c_fire.afterimage_burst = 1
	c_fire.audio_enabled = true
	c_fire.sfx_name = "dash"
	c_fire.camera_shake_trauma = 0.14
	cues.append(c_fire)

	var c_burn := PFGameplayCue.new()
	c_burn.cue_tag = "cue.burning"
	c_burn.display_name = "Burning Status Cue"
	c_burn.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_burn.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_burn.light_enabled = true
	c_burn.light_color = Color("#ff6622")
	c_burn.light_energy = 1.05
	c_burn.light_radius_px = 42.0
	c_burn.tint_enabled = true
	c_burn.tint_color = Color(1.0, 0.78, 0.62, 1.0)
	cues.append(c_burn)

	var c_strike := PFGameplayCue.new()
	c_strike.cue_tag = "cue.resonance_strike"
	c_strike.display_name = "Resonance Strike Impact Cue"
	c_strike.attachment_mode = PFGameplayCue.AttachmentMode.SPAWN_AT_SOCKET
	c_strike.socket_name = "item_tip"
	c_strike.socket_fallback = PFGameplayCue.SocketFallbackPolicy.LOGICAL_SOCKET
	c_strike.presentation_scope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
	c_strike.vfx_enabled = true
	c_strike.vfx_preset = "resonance_burst"
	c_strike.vfx_color = Color("#ffe388")
	c_strike.vfx_burst_count = 14
	c_strike.shockwave_enabled = true
	c_strike.shockwave_radius_px = 42.0
	c_strike.shockwave_color = Color("#7ce8ff")
	c_strike.light_enabled = true
	c_strike.light_color = Color("#ffe799")
	c_strike.light_energy = 1.4
	c_strike.light_radius_px = 56.0
	c_strike.light_duration_sec = 0.18
	c_strike.camera_shake_trauma = 0.18
	c_strike.hitstop_sec = 0.035
	c_strike.audio_enabled = true
	c_strike.sfx_name = "swing"
	cues.append(c_strike)

	var c_heal := PFGameplayCue.new()
	c_heal.cue_tag = "cue.heal"
	c_heal.display_name = "Heal Cue"
	c_heal.attachment_mode = PFGameplayCue.AttachmentMode.ATTACH_TO_TARGET
	c_heal.vfx_enabled = true
	c_heal.vfx_color = Color("#6bf5a8")
	c_heal.vfx_burst_count = 14
	c_heal.light_enabled = true
	c_heal.light_color = Color("#58f09c")
	c_heal.light_energy = 1.35
	c_heal.light_radius_px = 64.0
	c_heal.light_duration_sec = 0.32
	c_heal.flash_enabled = true
	c_heal.flash_color = Color("#8dffbe")
	c_heal.flash_duration_sec = 0.14
	c_heal.audio_enabled = true
	c_heal.sfx_name = "chime"
	cues.append(c_heal)

	var c_haste := PFGameplayCue.new()
	c_haste.cue_tag = "cue.haste"
	c_haste.display_name = "Haste Aura Cue"
	c_haste.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_haste.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_haste.light_enabled = true
	c_haste.light_color = Color("#6be5ff")
	c_haste.light_energy = 0.9
	c_haste.light_radius_px = 46.0
	c_haste.tint_enabled = true
	c_haste.tint_color = Color(0.85, 0.96, 1.0, 1.0)
	cues.append(c_haste)

	var c_poison := PFGameplayCue.new()
	c_poison.cue_tag = "cue.poison"
	c_poison.display_name = "Poison Status Cue"
	c_poison.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_poison.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_poison.light_enabled = true
	c_poison.light_color = Color("#6be046")
	c_poison.light_energy = 0.85
	c_poison.light_radius_px = 38.0
	c_poison.tint_enabled = true
	c_poison.tint_color = Color(0.76, 1.0, 0.72, 1.0)
	cues.append(c_poison)

	var c_shield := PFGameplayCue.new()
	c_shield.cue_tag = "cue.shield"
	c_shield.display_name = "Protective Shield Cue"
	c_shield.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_shield.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_shield.light_enabled = true
	c_shield.light_color = Color("#ffd970")
	c_shield.light_energy = 1.25
	c_shield.light_radius_px = 54.0
	c_shield.flash_enabled = true
	c_shield.flash_color = Color("#fff1b8")
	c_shield.flash_duration_sec = 0.10
	cues.append(c_shield)

	var c_wet := PFGameplayCue.new()
	c_wet.cue_tag = "cue.wet"
	c_wet.display_name = "Rain Wetness Cue"
	c_wet.stack_policy = PFGameplayCue.StackPolicy.SHARED_PER_TARGET
	c_wet.attachment_mode = PFGameplayCue.AttachmentMode.FOLLOW_TARGET
	c_wet.wetness_delta = 0.45
	c_wet.tint_enabled = true
	c_wet.tint_color = Color(0.86, 0.93, 1.0, 1.0)
	cues.append(c_wet)

	var c_elec := PFGameplayCue.new()
	c_elec.cue_tag = "cue.electric"
	c_elec.display_name = "Electric Arc Cue"
	c_elec.attachment_mode = PFGameplayCue.AttachmentMode.SPAWN_AT_WORLD
	c_elec.vfx_enabled = true
	c_elec.vfx_color = Color("#8ef4ff")
	c_elec.vfx_burst_count = 16
	c_elec.shockwave_enabled = true
	c_elec.shockwave_radius_px = 38.0
	c_elec.shockwave_color = Color("#9ef8ff")
	c_elec.light_enabled = true
	c_elec.light_color = Color("#7cf4ff")
	c_elec.light_energy = 1.8
	c_elec.light_radius_px = 68.0
	c_elec.light_duration_sec = 0.22
	c_elec.camera_shake_trauma = 0.16
	cues.append(c_elec)

	var c_hurt := PFGameplayCue.new()
	c_hurt.cue_tag = "cue.hurt"
	c_hurt.display_name = "Hit Feedback Cue"
	c_hurt.attachment_mode = PFGameplayCue.AttachmentMode.ATTACH_TO_TARGET
	c_hurt.flash_enabled = true
	c_hurt.flash_color = Color("#ff8a7a")
	c_hurt.flash_duration_sec = 0.14
	c_hurt.camera_shake_trauma = 0.22
	c_hurt.hitstop_sec = 0.04
	cues.append(c_hurt)

	return cues


static func register_all_standard_cues(mgr: PFGameplayCueManager) -> void:
	if mgr == null:
		return
	for c in make_standard_cues():
		mgr.register_cue(c)


# ============================================================================== СТАНДАРТНЫЕ ЭФФЕКТЫ
static func make_damage_effect(
	p_id: String = "ge_damage",
	base_damage: float = 18.0,
	damage_type: String = "damage.physical",
	source_scale: float = 0.5,
	defense_scale: float = 0.5,
	absorb_shield: bool = true
) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = p_id
	eff.display_name = p_id.capitalize()
	eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	eff.asset_tags = PackedStringArray([damage_type])
	eff.cue_tags = PackedStringArray(["cue.hurt"])

	var ex := PFEffectExecution.new()
	ex.execution_name = p_id + "_exec"
	ex.mode = PFEffectExecution.ExecutionMode.DAMAGE_FORMULA
	ex.target_attribute = "health"
	ex.base_magnitude = base_damage
	ex.set_by_caller_key = "damage"
	ex.source_scaling_attribute = "attack_power"
	ex.source_scaling_factor = source_scale
	ex.defense_attribute = "defense"
	ex.defense_factor = defense_scale
	ex.absorb_with_shield = absorb_shield
	ex.allow_crit = true
	ex.damage_type_tag = damage_type
	ex.min_final_amount = 1.0
	eff.execution = ex
	return eff


static func make_burning_effect() -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_burning"
	eff.display_name = "Burning"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = 3.0
	eff.period_sec = 0.5
	eff.execute_periodic_on_apply = false
	eff.asset_tags = PackedStringArray(["status.burning", "damage.fire"])
	eff.granted_tags = PackedStringArray(["status.burning"])
	eff.removal_tags = PackedStringArray(["status.wet"]) # Дождь / вода тушит горение!
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REFRESH_DURATION
	eff.stack_group = PFGameplayEffect.StackGroup.BY_EFFECT
	eff.cue_tags = PackedStringArray(["cue.burning"])

	var ex := PFEffectExecution.new()
	ex.mode = PFEffectExecution.ExecutionMode.DAMAGE_FORMULA
	ex.base_magnitude = 6.0
	ex.set_by_caller_key = "damage"
	ex.damage_type_tag = "damage.fire"
	ex.absorb_with_shield = true
	eff.execution = ex
	return eff


static func make_heal_effect(heal_amount: float = 30.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_heal"
	eff.display_name = "Heal"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	eff.asset_tags = PackedStringArray(["ability.heal"])
	eff.cue_tags = PackedStringArray(["cue.heal"])

	var ex := PFEffectExecution.new()
	ex.mode = PFEffectExecution.ExecutionMode.HEAL_FORMULA
	ex.target_attribute = "health"
	ex.base_magnitude = heal_amount
	ex.set_by_caller_key = "heal"
	eff.execution = ex
	return eff


static func make_haste_effect(multiplier: float = 1.35, duration: float = 4.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_haste"
	eff.display_name = "Haste"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = duration
	eff.asset_tags = PackedStringArray(["status.haste"])
	eff.granted_tags = PackedStringArray(["status.haste"])
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REFRESH_DURATION
	eff.modifiers.append(PFAttributeModifier.make("movement_speed", PFAttributeModifier.Operation.MULTIPLY, multiplier, 0, "speed_mult", false))
	eff.cue_tags = PackedStringArray(["cue.haste"])
	return eff


static func make_poison_effect(dmg_per_stack: float = 4.0, duration: float = 4.0, period: float = 0.5, max_stacks: int = 5) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_poison"
	eff.display_name = "Poison"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = duration
	eff.period_sec = period
	eff.execute_periodic_on_apply = false
	eff.asset_tags = PackedStringArray(["status.poisoned", "damage.poison"])
	eff.granted_tags = PackedStringArray(["status.poisoned"])
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.ADD_STACK
	eff.stack_group = PFGameplayEffect.StackGroup.BY_EFFECT
	eff.max_stacks = max_stacks
	eff.refresh_duration_on_stack = true
	eff.reset_period_on_stack = false
	eff.cue_tags = PackedStringArray(["cue.poison"])

	var ex := PFEffectExecution.new()
	ex.mode = PFEffectExecution.ExecutionMode.DAMAGE_FORMULA
	ex.base_magnitude = dmg_per_stack
	ex.set_by_caller_key = "damage"
	ex.damage_type_tag = "damage.poison"
	ex.scale_by_stacks = true
	ex.absorb_with_shield = true
	eff.execution = ex
	return eff


static func make_shield_grant_effect(shield_amount: float = 35.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_shield_pool_grant"
	eff.display_name = "Shield Pool Grant"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	eff.modifiers.append(PFAttributeModifier.make("shield", PFAttributeModifier.Operation.OVERRIDE, shield_amount, 0, "shield_amt", false))
	return eff


static func make_shield_effect(shield_amount: float = 35.0, defense_bonus: float = 4.0, duration: float = 5.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_protective_shield"
	eff.display_name = "Protective Shield"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = duration
	eff.execute_on_expire = true
	eff.asset_tags = PackedStringArray(["status.shielded"])
	eff.granted_tags = PackedStringArray(["status.shielded"])
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REPLACE_EXISTING
	eff.modifiers.append(PFAttributeModifier.make("defense", PFAttributeModifier.Operation.ADD, defense_bonus, 0, "", false))
	var clear_ex := PFEffectExecution.new()
	clear_ex.mode = PFEffectExecution.ExecutionMode.SIMPLE_DELTA
	clear_ex.target_attribute = "shield"
	clear_ex.base_magnitude = -shield_amount
	eff.execution = clear_ex
	eff.cue_tags = PackedStringArray(["cue.shield"])
	return eff


static func make_wet_effect(duration: float = 3.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_wet"
	eff.display_name = "Wet (Rain)"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = duration
	eff.asset_tags = PackedStringArray(["status.wet"])
	eff.granted_tags = PackedStringArray(["status.wet"])
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REFRESH_DURATION
	eff.cue_tags = PackedStringArray(["cue.wet"])
	return eff


static func make_shocked_effect(duration: float = 0.85) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_shocked"
	eff.display_name = "Shocked"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = duration
	eff.asset_tags = PackedStringArray(["status.shocked", "damage.electric"])
	eff.granted_tags = PackedStringArray(["status.shocked", "state.stunned"])
	eff.blocked_tags = PackedStringArray(["status.shielded"]) # Щит блокирует оглушение!
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REFRESH_DURATION
	eff.cue_tags = PackedStringArray(["cue.electric"])
	return eff


static func make_electric_damage_effect(base_dmg: float = 16.0) -> PFGameplayEffect:
	var eff := PFGameplayEffect.new()
	eff.effect_id = "ge_electric_jolt"
	eff.display_name = "Electric Jolt"
	eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	eff.asset_tags = PackedStringArray(["damage.electric"])
	eff.cue_tags = PackedStringArray(["cue.electric"])

	var ex := PFEffectExecution.new()
	ex.mode = PFEffectExecution.ExecutionMode.DAMAGE_FORMULA
	ex.base_magnitude = base_dmg
	ex.set_by_caller_key = "damage"
	ex.damage_type_tag = "damage.electric"
	ex.absorb_with_shield = true
	# Синергия Wet -> Electric задана на уровне игрового ресурса (не зашита в ядре GAS!)
	ex.bonus_if_target_has_tag = "status.wet"
	ex.bonus_tag_multiplier = 1.75
	ex.bonus_tag_extra_effect = make_shocked_effect(0.85)
	eff.execution = ex
	return eff


# ============================================================================== 8 СТАНДАРТНЫХ СПОСОБНОСТЕЙ (§48) + ДОП. ИГРОВЫЕ
static func make_dash_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "dash"
	ab.display_name = "Dash"
	ab.description = "Swift evasive dash consuming Stamina with brief invulnerability."
	ab.ability_tags = PackedStringArray(["ability.dash"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dashing", "state.dead"])
	ab.granted_tags_while_active = PackedStringArray(["state.dashing", "state.invulnerable"])
	ab.cancel_abilities_with_tags = PackedStringArray(["ability.attack"])
	ab.costs = {"stamina": 20.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 0.42
	ab.cooldown_tags = PackedStringArray(["cooldown.dash"])
	ab.cooldown_group_sec = 0.25
	ab.cooldown_group_tags = PackedStringArray(["cooldown.dash.group"])
	ab.duration_sec = 0.16
	ab.animation_clip = "dash"
	ab.animation_layer = "base"
	ab.animation_required = false
	ab.cue_tag_on_activate = "cue.dash"
	ab.movement_impulse_speed_px = 224.0
	ab.movement_impulse_tag = "dash"
	return ab


static func make_fire_dash_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "fire_dash"
	ab.display_name = "Fire Dash"
	ab.description = "Blazing dash with warm lighting, fire trail, and periodic Burning applied to overlapped enemies."
	ab.ability_tags = PackedStringArray(["ability.dash", "ability.dash.fire"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dashing", "state.dead"])
	ab.granted_tags_while_active = PackedStringArray(["state.dashing", "state.invulnerable"])
	ab.cancel_abilities_with_tags = PackedStringArray(["ability.attack"])
	ab.costs = {"stamina": 26.0, "mana": 8.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 0.85
	ab.cooldown_tags = PackedStringArray(["cooldown.fire_dash"])
	ab.cooldown_group_sec = 0.35
	ab.cooldown_group_tags = PackedStringArray(["cooldown.dash.group"])
	ab.duration_sec = 0.20
	ab.periodic_target_poll_sec = 0.04
	ab.animation_clip = "dash"
	ab.animation_layer = "base"
	ab.animation_required = false

	var q := PFTargetingQuery2D.new()
	q.query_name = "FireDashOverlap"
	q.shape = PFTargetingQuery2D.QueryShape.RADIUS
	q.radius_px = 26.0
	q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	q.require_asc = true
	ab.targeting_query = q
	ab.target_effects_on_trigger.append(make_burning_effect())

	ab.cue_tag_while_active = "cue.fire_dash"
	ab.movement_impulse_speed_px = 248.0
	ab.movement_impulse_tag = "fire_dash"
	return ab


static func make_resonance_strike_ability(base_damage: float = 22.0) -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "resonance_strike"
	ab.display_name = "Resonance Strike"
	ab.description = "Mira's tuning-fork strike synchronized to animation event strike_hit and Visual Socket item_tip."
	ab.ability_tags = PackedStringArray(["ability.attack", "ability.attack.resonance"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dashing", "state.dead"])
	ab.granted_tags_while_active = PackedStringArray(["state.attacking", "state.attacking.light"])
	ab.block_abilities_with_tags = PackedStringArray(["ability.attack"])
	ab.costs = {"stamina": 12.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_EVENT
	ab.cooldown_sec = 0.36
	ab.cooldown_tags = PackedStringArray(["cooldown.attack"])
	ab.animation_clip = "strike"
	ab.animation_layer = "upper"
	ab.animation_fade_sec = 0.03
	ab.animation_event_name = "strike_hit"
	ab.animation_cancel_policy = "suppress_pending"
	ab.animation_required = false

	var q := PFTargetingQuery2D.new()
	q.query_name = "ResonanceStrikeArc"
	q.shape = PFTargetingQuery2D.QueryShape.DIRECTIONAL
	q.range_px = 52.0
	q.rect_size_px = Vector2(52.0, 34.0)
	q.socket_name = "item_tip"
	q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	ab.targeting_query = q

	ab.target_effects_on_trigger.append(make_damage_effect("ge_resonance_strike", base_damage, "damage.resonance", 0.5, 0.35, true))
	ab.cue_tag_on_trigger = "cue.resonance_strike"
	return ab


static func make_heal_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "heal"
	ab.display_name = "Heal"
	ab.description = "Consumes Mana to restore Health up to Max Health without requiring animation or combat."
	ab.ability_tags = PackedStringArray(["ability.heal"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.costs = {"mana": 15.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 1.5
	ab.cooldown_tags = PackedStringArray(["cooldown.heal"])
	ab.self_effects_on_activate.append(make_heal_effect(30.0))
	return ab


static func make_haste_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "haste"
	ab.display_name = "Haste"
	ab.description = "Boosts movement_speed by 1.35x for 4 seconds with clean revert on expiry."
	ab.ability_tags = PackedStringArray(["ability.buff", "ability.buff.haste"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.costs = {"mana": 12.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 3.0
	ab.cooldown_tags = PackedStringArray(["cooldown.haste"])
	ab.self_effects_on_activate.append(make_haste_effect(1.35, 4.0))
	return ab


static func make_poison_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "poison"
	ab.display_name = "Poison"
	ab.description = "Applies stacking periodic Poison (up to 5 stacks) with duration refresh and scalable Cue."
	ab.ability_tags = PackedStringArray(["ability.debuff.poison"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.costs = {"mana": 8.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 0.6
	ab.cooldown_tags = PackedStringArray(["cooldown.poison"])

	var q := PFTargetingQuery2D.new()
	q.query_name = "PoisonNearestEnemy"
	q.shape = PFTargetingQuery2D.QueryShape.NEAREST
	q.radius_px = 140.0
	q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	q.require_asc = true
	ab.targeting_query = q
	ab.target_effects_on_trigger.append(make_poison_effect(4.0, 4.0, 0.5, 5))
	return ab


static func make_protective_shield_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "protective_shield"
	ab.display_name = "Protective Shield"
	ab.description = "Grants temporary Shield and Defense, status.shielded immunity to shock stun, and golden aura light."
	ab.ability_tags = PackedStringArray(["ability.buff", "ability.buff.shield"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.costs = {"mana": 16.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 4.0
	ab.cooldown_tags = PackedStringArray(["cooldown.shield"])
	ab.self_effects_on_activate.append(make_shield_grant_effect(35.0))
	ab.self_effects_on_activate.append(make_shield_effect(35.0, 4.0, 5.0))
	return ab


static func make_passive_regeneration_ability() -> PFPassiveRegenerationAbility:
	return PFPassiveRegenerationAbility.new()


static func make_electric_jolt_ability() -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "electric_jolt"
	ab.display_name = "Electric Jolt"
	ab.description = "Discharges electric arc; deals 1.75x damage and applies Shocked stun if target has status.wet."
	ab.ability_tags = PackedStringArray(["ability.attack", "ability.attack.electric"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.costs = {"mana": 10.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab.cooldown_sec = 1.2
	ab.cooldown_tags = PackedStringArray(["cooldown.electric"])

	var q := PFTargetingQuery2D.new()
	q.query_name = "ElectricCone"
	q.shape = PFTargetingQuery2D.QueryShape.CONE
	q.range_px = 120.0
	q.cone_half_angle_deg = 50.0
	q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	q.require_asc = true
	ab.targeting_query = q
	ab.target_effects_on_trigger.append(make_electric_damage_effect(16.0))
	ab.cue_tag_on_trigger = "cue.electric"
	return ab


static func make_guardian_heavy_strike_ability(base_damage: float = 18.0) -> PFGameplayAbility:
	var ab := PFGameplayAbility.new()
	ab.ability_id = "heavy_strike"
	ab.display_name = "Guardian Heavy Strike"
	ab.description = "Telegraphed heavy cleaver strike synchronized to frame-by-frame animation."
	ab.ability_tags = PackedStringArray(["ability.attack", "ability.attack.heavy"])
	ab.blocked_tags = PackedStringArray(["state.stunned", "state.dead"])
	ab.granted_tags_while_active = PackedStringArray(["state.attacking", "state.attacking.heavy"])
	ab.costs = {"stamina": 15.0}
	ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_EVENT
	ab.cooldown_sec = 1.35
	ab.cooldown_tags = PackedStringArray(["cooldown.attack"])
	ab.animation_clip = "strike"
	ab.animation_layer = "base"
	ab.animation_event_name = "strike_hit"
	ab.animation_cancel_policy = "suppress_pending"
	ab.animation_required = false

	var q := PFTargetingQuery2D.new()
	q.query_name = "GuardianCleaverArc"
	q.shape = PFTargetingQuery2D.QueryShape.DIRECTIONAL
	q.range_px = 54.0
	q.rect_size_px = Vector2(54.0, 36.0)
	q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	ab.targeting_query = q
	ab.target_effects_on_trigger.append(make_damage_effect("ge_guardian_hit", base_damage, "damage.physical", 0.0, 0.0, true))
	return ab


static func make_all_standard_abilities() -> Array[PFGameplayAbility]:
	return [
		make_dash_ability(),
		make_fire_dash_ability(),
		make_resonance_strike_ability(),
		make_heal_ability(),
		make_haste_ability(),
		make_poison_ability(),
		make_protective_shield_ability(),
		make_passive_regeneration_ability(),
		make_electric_jolt_ability(),
	]
