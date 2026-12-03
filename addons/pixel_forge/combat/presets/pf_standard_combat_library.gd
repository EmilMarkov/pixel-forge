@tool
class_name PFStandardCombatLibrary
extends RefCounted
## Эталонная библиотека боевых пресетов Pixel Forge v5.1 (§§70-74).
## Все возвращаемые PFAttackDefinition / PFDamageProfile / PFComboDefinition являются
## неизменяемыми Resource и безопасно разделяются между акторами.


## Добавляет стандартные боевые атрибуты (Poise, Max Poise, Poise Recovery, Stagger Resistance, Knockback Resistance)
## поверх базовых атрибутов GAS, не дублируя Health/Stamina/Mana!
static func make_combat_actor_attributes(
	max_hp: float = 100.0,
	max_stamina: float = 100.0,
	max_mana: float = 50.0,
	move_speed: float = 86.0,
	attack_power: float = 15.0,
	defense: float = 2.0,
	max_poise: float = 30.0
) -> Array[PFAttributeDefinition]:
	var base_defs: Array[PFAttributeDefinition] = PFStandardAbilityLibrary.make_standard_actor_attributes(
		max_hp, max_stamina, max_mana, move_speed, attack_power, defense
	)
	base_defs.append(PFAttributeDefinition.make("max_poise", max_poise, 1.0, 9999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Max Poise", PFAttributeDefinition.AttributeRole.CAPACITY))
	base_defs.append(PFAttributeDefinition.make("poise", max_poise, 0.0, max_poise, true, "max_poise", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Poise", PFAttributeDefinition.AttributeRole.RESOURCE))
	base_defs.append(PFAttributeDefinition.make("poise_recovery", 12.0, 0.0, 200.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Poise Recovery", PFAttributeDefinition.AttributeRole.STATISTIC))
	base_defs.append(PFAttributeDefinition.make("stagger_resistance", 0.0, 0.0, 0.95, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Stagger Res", PFAttributeDefinition.AttributeRole.STATISTIC))
	base_defs.append(PFAttributeDefinition.make("knockback_resistance", 0.0, 0.0, 0.95, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Knockback Res", PFAttributeDefinition.AttributeRole.STATISTIC))
	return base_defs


# ============================================================================== ЭТАЛОННЫЕ АТАКИ МИРЫ (§71)
static func make_mira_light_1() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "mira_light_1"
	a.display_name = "Resonance Slash I"
	a.weapon_id = "tuning_fork"
	a.attack_tags = PackedStringArray(["ability.attack", "attack.melee", "attack.light"])
	a.animation_clip = "strike"
	a.animation_layer = "upper"
	a.animation_speed = 1.15
	a.end_on_animation_complete = true
	a.startup_duration = 0.06
	a.active_duration = 0.12
	a.recovery_duration = 0.18
	a.attack_movement_velocity = Vector2(36.0, 0.0)
	a.presentation_profile_id = "light_hit"
	a.trail_color = Color("#7ce8ff")

	var hb := PFHitboxDefinition.make_swept_weapon("tuning_fork_sweep", "item_root", "item_tip", 7.5, "hitbox_main")
	hb.segment_start_local = Vector2(6.0, -18.0)
	hb.segment_end_local = Vector2(36.0, -16.0)
	a.hitboxes = [hb]

	var dp := PFDamageProfile.make("dmg_mira_light_1", 14.0, "damage.physical.slash", 10.0, 12.0, 75.0)
	dp.hit_stop_sec = 0.032
	dp.presentation_profile_id = "light_hit"
	a.damage_profile = dp

	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.06, 0.18, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["tuning_fork_sweep"])),
		# Окно комбо открывается строго в фазе Recovery (после полного прохождения активного взмаха!), чтобы не обрывать анимацию удара!
		PFAttackWindow.make("combo_next", PFAttackWindow.WindowType.COMBO, 0.24, 0.36, PFAttackWindow.TimeSource.TIME_DRIVEN),
		PFAttackWindow.make("dodge_cancel", PFAttackWindow.WindowType.CANCEL, 0.20, 0.36, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	a.attack_windows[2].allowed_cancel_tags = PackedStringArray(["ability.dodge", "ability.parry"])
	a.combo_links = PackedStringArray(["mira_light_2", "mira_heavy_strike"])
	return a


static func make_mira_light_2() -> PFAttackDefinition:
	var a := make_mira_light_1()
	a.attack_id = "mira_light_2"
	a.display_name = "Resonance Slash II"
	a.animation_speed = 1.22
	a.startup_duration = 0.05
	a.active_duration = 0.12
	a.recovery_duration = 0.19
	a.attack_movement_velocity = Vector2(48.0, 0.0)
	a.trail_color = Color("#a8f2ff")
	a.damage_profile = PFDamageProfile.make("dmg_mira_light_2", 18.0, "damage.physical.slash", 14.0, 15.0, 88.0)
	a.damage_profile.hit_stop_sec = 0.04
	a.attack_windows[0].start_time_sec = 0.05
	a.attack_windows[0].end_time_sec = 0.17
	a.attack_windows[1].start_time_sec = 0.24
	a.attack_windows[1].end_time_sec = 0.36
	a.attack_windows[2].start_time_sec = 0.20
	a.attack_windows[2].end_time_sec = 0.36
	a.combo_links = PackedStringArray(["mira_light_3", "mira_heavy_strike"])
	return a


static func make_mira_light_3() -> PFAttackDefinition:
	var a := make_mira_light_1()
	a.attack_id = "mira_light_3"
	a.display_name = "Resonance Finisher III"
	a.attack_tags = PackedStringArray(["ability.attack", "attack.melee", "attack.light", "attack.finisher"])
	a.animation_speed = 1.0
	a.end_on_animation_complete = false # Finisher длится 0.46s (дольше базового клипа strike) — не обрезаем Recovery (§60)!
	a.startup_duration = 0.08
	a.active_duration = 0.14
	a.recovery_duration = 0.24
	a.attack_movement_velocity = Vector2(68.0, 0.0)
	a.presentation_profile_id = "heavy_hit"
	a.trail_color = Color("#ffe066")
	a.damage_profile = PFDamageProfile.make("dmg_mira_light_3", 28.0, "damage.physical.slash", 26.0, 26.0, 145.0)
	a.damage_profile.hit_stop_sec = 0.06
	a.damage_profile.presentation_profile_id = "heavy_hit"
	a.damage_profile.extra_damage_components = [{
		"damage_type": "damage.arcane", "base_damage": 6.0, "source_scaling_attribute": "attack_power", "source_scaling_factor": 0.2
	}]
	a.attack_windows[0].start_time_sec = 0.08
	a.attack_windows[0].end_time_sec = 0.22
	a.attack_windows[1].start_time_sec = 0.20
	a.attack_windows[1].end_time_sec = 0.42
	a.combo_links = PackedStringArray([])
	return a


static func make_mira_heavy_strike() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "mira_heavy_strike"
	a.display_name = "Heavy Tuning Slam"
	a.weapon_id = "tuning_fork"
	a.attack_tags = PackedStringArray(["ability.attack", "ability.attack.heavy", "attack.melee", "attack.heavy"])
	a.priority = 15
	a.animation_clip = "strike"
	a.animation_layer = "upper"
	a.animation_speed = 0.82
	a.startup_duration = 0.18
	a.active_duration = 0.15
	a.recovery_duration = 0.28
	a.attack_movement_velocity = Vector2(54.0, 0.0)
	a.presentation_profile_id = "heavy_hit"
	a.trail_color = Color("#ff9c4d")

	var hb := PFHitboxDefinition.make_swept_weapon("heavy_fork_sweep", "item_root", "item_tip", 10.0, "hitbox_main")
	hb.segment_start_local = Vector2(4.0, -24.0)
	hb.segment_end_local = Vector2(44.0, -14.0)
	a.hitboxes = [hb]

	var dp := PFDamageProfile.make("dmg_mira_heavy", 32.0, "damage.physical.blunt", 34.0, 38.0, 165.0)
	dp.breaks_super_armor = true
	dp.hit_stop_sec = 0.07
	dp.presentation_profile_id = "heavy_hit"
	a.damage_profile = dp

	a.attack_windows = [
		PFAttackWindow.make("super_armor", PFAttackWindow.WindowType.ARMOR, 0.10, 0.30, PFAttackWindow.TimeSource.TIME_DRIVEN),
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.18, 0.33, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["heavy_fork_sweep"])),
		PFAttackWindow.make("dodge_cancel", PFAttackWindow.WindowType.CANCEL, 0.36, 0.61, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	a.attack_windows[0].granted_tags = PackedStringArray(["state.super_armor"])
	a.attack_windows[2].allowed_cancel_tags = PackedStringArray(["ability.dodge"])
	return a


static func make_mira_charged_resonance_strike() -> PFAttackDefinition:
	var a := make_mira_heavy_strike()
	a.attack_id = "mira_charged_strike"
	a.display_name = "Charged Resonance Strike"
	a.attack_tags = PackedStringArray(["ability.attack", "ability.attack.heavy", "attack.charged"])
	a.is_chargeable = true
	a.min_charge_sec = 0.18
	a.max_charge_sec = 0.85
	a.max_charge_damage_multiplier = 2.1
	a.max_charge_poise_multiplier = 1.85
	a.startup_duration = 0.07
	a.active_duration = 0.16
	a.recovery_duration = 0.28
	a.damage_profile = PFDamageProfile.make("dmg_mira_charged", 34.0, "damage.arcane", 36.0, 44.0, 190.0)
	a.damage_profile.breaks_super_armor = true
	a.damage_profile.breaks_hyper_armor = true
	a.damage_profile.hit_stop_sec = 0.08
	a.damage_profile.presentation_profile_id = "crit_hit"
	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.07, 0.23, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["heavy_fork_sweep"])),
		PFAttackWindow.make("dodge_cancel", PFAttackWindow.WindowType.CANCEL, 0.26, 0.51, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	a.attack_windows[1].allowed_cancel_tags = PackedStringArray(["ability.dodge"])
	return a


static func make_mira_dash_strike() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "mira_dash_strike"
	a.display_name = "Resonant Dash Strike"
	a.attack_tags = PackedStringArray(["ability.attack", "attack.dash", "attack.melee"])
	a.animation_clip = "strike"
	a.animation_layer = "upper"
	a.startup_duration = 0.04
	a.active_duration = 0.16
	a.recovery_duration = 0.16
	a.attack_movement_velocity = Vector2(215.0, 0.0)
	a.presentation_profile_id = "light_hit"

	var hb := PFHitboxDefinition.make_swept_weapon("dash_strike_sweep", "item_root", "item_tip", 9.0, "hitbox_main")
	hb.segment_start_local = Vector2(4.0, -16.0)
	hb.segment_end_local = Vector2(40.0, -16.0)
	a.hitboxes = [hb]

	a.damage_profile = PFDamageProfile.make("dmg_mira_dash_strike", 22.0, "damage.physical.pierce", 20.0, 20.0, 125.0)
	a.damage_profile.hit_stop_sec = 0.045
	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.04, 0.20, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["dash_strike_sweep"])),
		PFAttackWindow.make("hit_cancel_jump", PFAttackWindow.WindowType.CANCEL, 0.10, 0.36, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	a.attack_windows[1].allowed_cancel_tags = PackedStringArray(["ability.dodge", "ability.jump"])
	a.attack_windows[1].parameters = {"hit_confirm": int(PFComboDefinition.HitConfirmRequirement.ON_HIT)}
	return a


static func make_mira_aerial_strike() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "mira_aerial_strike"
	a.display_name = "Aerial Bell Cleave"
	a.attack_tags = PackedStringArray(["ability.attack", "attack.aerial", "attack.melee"])
	a.require_airborne = true
	a.animation_clip = "strike"
	a.animation_layer = "upper"
	a.startup_duration = 0.05
	a.active_duration = 0.14
	a.recovery_duration = 0.14
	var hb := PFHitboxDefinition.make_local_box("aerial_arc", Vector2(18.0, -6.0), Vector2(36.0, 26.0), "hitbox_main")
	a.hitboxes = [hb]
	a.damage_profile = PFDamageProfile.make("dmg_mira_aerial", 20.0, "damage.physical.slash", 16.0, 18.0, 100.0)
	a.damage_profile.knockback_vertical_launch = -40.0
	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.05, 0.19, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["aerial_arc"])),
	]
	return a


static func make_mira_parry_counter() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "mira_parry_counter"
	a.display_name = "Resonant Riposte"
	a.attack_tags = PackedStringArray(["ability.attack", "ability.parry_counter", "attack.counter"])
	a.priority = 30
	a.animation_clip = "strike"
	a.animation_layer = "upper"
	a.startup_duration = 0.04
	a.active_duration = 0.12
	a.recovery_duration = 0.18
	a.attack_movement_velocity = Vector2(95.0, 0.0)
	a.presentation_profile_id = "crit_hit"
	var hb := PFHitboxDefinition.make_swept_weapon("riposte_sweep", "item_root", "item_tip", 10.0, "hitbox_main")
	hb.segment_start_local = Vector2(2.0, -18.0)
	hb.segment_end_local = Vector2(46.0, -18.0)
	a.hitboxes = [hb]
	a.damage_profile = PFDamageProfile.make("dmg_mira_riposte", 40.0, "damage.physical.pierce", 45.0, 50.0, 180.0)
	a.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.ALWAYS_CRIT
	a.damage_profile.can_be_parried = false
	a.damage_profile.hit_stop_sec = 0.075
	a.damage_profile.presentation_profile_id = "crit_hit"
	a.attack_windows = [
		PFAttackWindow.make("invuln_counter", PFAttackWindow.WindowType.INVULNERABILITY, 0.0, 0.14, PFAttackWindow.TimeSource.TIME_DRIVEN),
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.04, 0.16, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["riposte_sweep"])),
	]
	a.attack_windows[0].granted_tags = PackedStringArray(["state.invulnerable"])
	return a


static func make_mira_combo_graph() -> PFComboDefinition:
	var c := PFComboDefinition.new()
	c.combo_id = "mira_tuning_fork_combo"
	c.combo_reset_timeout_sec = 0.72
	# Входы (воздушный приоритетнее наземного при наличии state.airborne!)
	c.add_entry("attack.light", "mira_aerial_strike", "aerial_1", PackedStringArray(["state.airborne"]), PackedStringArray(), 25)
	c.add_entry("attack.light", "mira_dash_strike", "dash_1", PackedStringArray(["state.dashing"]), PackedStringArray(), 22)
	c.add_entry("attack.light", "mira_light_1", "light_1", PackedStringArray(), PackedStringArray(["state.airborne"]), 10)
	c.add_entry("attack.heavy", "mira_heavy_strike", "heavy_1", PackedStringArray(), PackedStringArray(), 12)
	c.add_entry("attack.charged", "mira_charged_strike", "charged_1", PackedStringArray(), PackedStringArray(), 14)
	c.add_entry("attack.counter", "mira_parry_counter", "counter_1", PackedStringArray(), PackedStringArray(), 30)

	# Последовательное 3-ударное комбо + ветвление в Heavy Finisher
	c.add_transition("light_1", "attack.light", "mira_light_2", "light_2", PFComboDefinition.HitConfirmRequirement.ANY, true, PackedStringArray(), PackedStringArray(), 15)
	c.add_transition("light_1", "attack.heavy", "mira_heavy_strike", "heavy_finisher", PFComboDefinition.HitConfirmRequirement.ANY, true, PackedStringArray(), PackedStringArray(), 18)
	c.add_transition("light_2", "attack.light", "mira_light_3", "light_3", PFComboDefinition.HitConfirmRequirement.ANY, true, PackedStringArray(), PackedStringArray(), 15)
	c.add_transition("light_2", "attack.heavy", "mira_heavy_strike", "heavy_finisher", PFComboDefinition.HitConfirmRequirement.ANY, true, PackedStringArray(), PackedStringArray(), 18)
	return c


## Устанавливает полный эталонный боевой комплект Миры на PFCombatComponent!
static func install_mira_combat_kit(combat: PFCombatComponent) -> void:
	if combat == null:
		return
	combat.register_attack(make_mira_light_1(), {"stamina": 8.0}, 0.0)
	combat.register_attack(make_mira_light_2(), {"stamina": 9.0}, 0.0)
	combat.register_attack(make_mira_light_3(), {"stamina": 12.0}, 0.12)
	combat.register_attack(make_mira_heavy_strike(), {"stamina": 18.0}, 0.25)
	var charged_def := make_mira_charged_resonance_strike()
	var asc := combat.get_ability_system()
	if asc != null:
		var ch_ab := PFCombatAbility.make_for_attack(charged_def, {"stamina": 20.0, "mana": 8.0}, 0.35, PFGameplayAbility.CommitPolicy.EXPLICIT_TASK, PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL)
		ch_ab.commit_on_attack_release = true
		combat._registered_attacks[charged_def.attack_id] = charged_def
		for hb in charged_def.hitboxes:
			combat.register_hitbox(hb)
		asc.grant_ability(ch_ab, 1, "mira_combat_kit")
	combat.register_attack(make_mira_dash_strike(), {"stamina": 12.0}, 0.18)
	combat.register_attack(make_mira_aerial_strike(), {"stamina": 10.0}, 0.12)
	combat.register_attack(make_mira_parry_counter(), {"stamina": 0.0}, 0.0)
	combat.set_combo_definition(make_mira_combo_graph())
	var dp := PFDefenseProfile.new()
	dp.profile_id = "mira_defense"
	dp.enable_perfect_dodge = true
	combat.set_defense_profile(dp)


# ============================================================================== ЭТАЛОННЫЕ АТАКИ ДОЗОРНОГО (§72)
static func make_watchman_mace_sweep() -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "watchman_mace_sweep"
	a.display_name = "Cathedral Mace Sweep"
	a.weapon_id = "heavy_mace"
	a.attack_tags = PackedStringArray(["ability.attack", "ability.attack.heavy", "attack.melee"])
	a.animation_clip = "" # Трёхфазный клип Дозорного (attack_anticipation -> attack_action -> attack_recovery) управляется его ригом!
	a.animation_layer = "base"
	a.end_on_animation_complete = false
	a.startup_duration = 0.42 # Читаемый длительный замах!
	a.active_duration = 0.16
	a.recovery_duration = 0.48
	a.lock_movement_during_attack = true
	a.presentation_profile_id = "heavy_hit"
	a.trail_color = Color("#ff5e47")

	var hb := PFHitboxDefinition.make_swept_weapon("mace_sweep", "item_root", "item_tip", 11.0, "hitbox_main")
	hb.segment_start_local = Vector2(6.0, -24.0)
	hb.segment_end_local = Vector2(48.0, -14.0)
	a.hitboxes = [hb]

	var dp := PFDamageProfile.make("dmg_watchman_sweep", 1.0, "damage.physical.blunt", 28.0, 32.0, 150.0)
	dp.source_scaling_factor = 0.0
	dp.breaks_super_armor = true
	dp.hit_stop_sec = 0.065
	dp.presentation_profile_id = "heavy_hit"
	a.damage_profile = dp

	a.attack_windows = [
		PFAttackWindow.make("hyper_armor", PFAttackWindow.WindowType.ARMOR, 0.18, 0.56, PFAttackWindow.TimeSource.TIME_DRIVEN),
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.42, 0.58, PFAttackWindow.TimeSource.HYBRID_DRIVEN, PackedStringArray(["mace_sweep"])),
	]
	a.attack_windows[0].granted_tags = PackedStringArray(["state.hyper_armor"])
	return a


static func make_watchman_overhead_slam() -> PFAttackDefinition:
	var a := make_watchman_mace_sweep()
	a.attack_id = "watchman_overhead_slam"
	a.display_name = "Cathedral Overhead Slam"
	a.startup_duration = 0.52
	a.active_duration = 0.15
	a.recovery_duration = 0.58
	a.damage_profile = PFDamageProfile.make("dmg_watchman_slam", 2.0, "damage.physical.blunt", 45.0, 55.0, 190.0)
	a.damage_profile.source_scaling_factor = 0.0
	a.damage_profile.breaks_super_armor = true
	a.damage_profile.breaks_hyper_armor = true
	a.damage_profile.hit_stop_sec = 0.08
	a.attack_windows[1].start_time_sec = 0.52
	a.attack_windows[1].end_time_sec = 0.67
	return a


static func install_watchman_combat_kit(combat: PFCombatComponent) -> void:
	if combat == null:
		return
	combat.register_attack(make_watchman_mace_sweep(), {}, 0.90)
	combat.register_attack(make_watchman_overhead_slam(), {}, 1.40)


# ============================================================================== ЭТАЛОННЫЕ АТАКИ ПРОЦЕДУРНОГО СУЩЕСТВА (§73)
static func make_spider_limb_strike(limb_idx: int = 0) -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = "spider_limb_strike"
	a.display_name = "Clockwork Limb Jab"
	a.weapon_id = "clockwork_claw"
	a.attack_tags = PackedStringArray(["ability.attack", "attack.creature", "attack.limb"])
	a.animation_clip = "" # Процедурное существо без клипов!
	a.procedural_limb_index = limb_idx
	a.startup_duration = 0.14
	a.active_duration = 0.16
	a.recovery_duration = 0.22

	var hb := PFHitboxDefinition.new()
	hb.hitbox_id = "spider_claw_%d" % limb_idx
	hb.activation_window_id = "hitbox_main"
	hb.shape_type = PFHitboxDefinition.ShapeType.CAPSULE
	hb.attachment_mode = PFHitboxDefinition.AttachmentMode.PROCEDURAL_LIMB
	hb.geometry_source_policy = PFHitboxDefinition.GeometrySourcePolicy.PROCEDURAL_SOLVED_IK
	hb.procedural_limb_index = limb_idx
	hb.radius_px = 6.5
	hb.enable_swept_detection = true
	a.hitboxes = [hb]

	a.damage_profile = PFDamageProfile.make("dmg_spider_claw", 12.0, "damage.physical.pierce", 12.0, 14.0, 85.0)
	a.damage_profile.hit_stop_sec = 0.035
	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.14, 0.30, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray([hb.hitbox_id])),
	]
	return a


static func make_spider_lunge() -> PFAttackDefinition:
	var a := make_spider_limb_strike(1)
	a.attack_id = "spider_lunge"
	a.display_name = "Clockwork Body Lunge"
	a.startup_duration = 0.18
	a.active_duration = 0.18
	a.recovery_duration = 0.30
	a.attack_movement_velocity = Vector2(180.0, 0.0)
	var hb_body := PFHitboxDefinition.make_local_box("spider_body_lunge", Vector2(4.0, -4.0), Vector2(24.0, 16.0), "hitbox_main")
	a.hitboxes = [hb_body]
	a.damage_profile = PFDamageProfile.make("dmg_spider_lunge", 18.0, "damage.physical.blunt", 22.0, 22.0, 130.0)
	a.attack_windows = [
		PFAttackWindow.make("hitbox_main", PFAttackWindow.WindowType.HITBOX, 0.18, 0.36, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["spider_body_lunge"])),
	]
	return a


static func install_spider_combat_kit(combat: PFCombatComponent) -> void:
	if combat == null:
		return
	combat.register_attack(make_spider_limb_strike(0), {"stamina": 10.0}, 0.50)
	combat.register_attack(make_spider_lunge(), {"stamina": 16.0}, 1.10)


# ============================================================================== ЭТАЛОННАЯ ДАЛЬНЯЯ АТАКА (§74)
static func make_sentinel_bolt_ability() -> PFRangedCombatAbility:
	var ab := PFRangedCombatAbility.new()
	ab.ability_id = "sentinel_resonance_bolt"
	ab.display_name = "Resonance Bolt"
	ab.ability_tags = PackedStringArray(["ability.attack", "ability.ranged"])
	ab.blocked_tags = PackedStringArray(["state.dead", "state.stunned", "state.staggered"])
	ab.costs = {"mana": 10.0}
	ab.cooldown_sec = 0.85
	ab.cooldown_tags = PackedStringArray(["cooldown.sentinel_bolt"])
	ab.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab.ranged_mode = PFRangedCombatAbility.RangedMode.PROJECTILE
	ab.release_delay_sec = 0.22
	ab.recovery_sec = 0.20
	ab.projectile_speed_px = 260.0
	ab.projectile_radius_px = 5.0
	ab.projectile_lifetime_sec = 2.0
	ab.projectile_pierce_count = 0
	ab.damage_profile = PFDamageProfile.make("dmg_sentinel_bolt", 16.0, "damage.arcane", 10.0, 14.0, 80.0)
	return ab


static func make_standard_hit_reactions() -> Array[PFHitReactionProfile]:
	var rc := PFHitReactionController.new()
	rc.install_default_profiles()
	return rc.profiles
