@tool
class_name PFAttackDefinition
extends Resource
## Декларативный неизменяемый Resource, описывающий боевую атаку (Pixel Forge v5.1, §§9, 11-13).
## Безопасно разделяется между десятками акторов (ZERO runtime-состояния внутри!).
## Стоимость и cooldown хранятся в связанной PFCombatAbility / GAS — независимых таймеров нет.

enum TimingSpeedPolicy {
	FIXED_GAMEPLAY_TIMING = 0,     ## Декоративное замедление анимации НЕ меняет игровые окна атаки!
	SCALE_WITH_ANIMATION_SPEED = 1,## Явно заданная политика масштабирования окон пропорционально animation_speed
}

enum HitRepeatPolicy {
	ONCE_PER_ATTACK = 0,
	ONCE_PER_ACTIVE_WINDOW = 1,
	ONCE_PER_HIT_GROUP = 2,
	REPEAT_AFTER_INTERVAL = 3,
	UNLIMITED_BOUNDED = 4,
}

@export var attack_id: String = "light_slash_1"
@export var display_name: String = "Light Slash"
@export var weapon_id: String = "tuning_fork"
@export var attack_tags: PackedStringArray = PackedStringArray(["ability.attack", "attack.melee"])
@export var priority: int = 10

@export_group("Animation")
@export var animation_clip: String = "strike"
@export var animation_layer: String = "upper"
@export_range(0.1, 4.0, 0.05) var animation_speed: float = 1.0
@export var animation_fade_sec: float = 0.03
@export var timing_speed_policy: TimingSpeedPolicy = TimingSpeedPolicy.FIXED_GAMEPLAY_TIMING
@export var procedural_limb_index: int = -1
@export var ik_weight_override: float = -1.0

@export_group("Phases & Charge")
@export_range(0.0, 5.0, 0.005) var startup_duration: float = 0.08
@export_range(0.01, 10.0, 0.005) var active_duration: float = 0.14
@export_range(0.0, 5.0, 0.005) var recovery_duration: float = 0.18
@export var is_chargeable: bool = false
@export_range(0.0, 5.0, 0.01) var min_charge_sec: float = 0.20
@export_range(0.05, 10.0, 0.01) var max_charge_sec: float = 0.90
@export_range(1.0, 5.0, 0.05) var max_charge_damage_multiplier: float = 2.0
@export_range(1.0, 5.0, 0.05) var max_charge_poise_multiplier: float = 1.75
@export var charge_animation_clip: String = ""
@export var end_on_animation_complete: bool = false

@export_group("Windows, Hitboxes & Damage")
@export var attack_windows: Array[PFAttackWindow] = []
@export var hitboxes: Array[PFHitboxDefinition] = []
@export var damage_profile: PFDamageProfile = null

@export_group("Hit Registry & Targeting")
@export var hit_repeat_policy: HitRepeatPolicy = HitRepeatPolicy.ONCE_PER_ATTACK
@export_range(0.02, 5.0, 0.01) var hit_repeat_interval_sec: float = 0.25
@export var max_hits_per_target: int = 1
@export var max_total_hits: int = 16
@export var allow_multi_hurtbox_hits_same_target: bool = false
@export var consume_hit_on_blocked: bool = true
@export var consume_hit_on_parried: bool = true
@export var consume_hit_on_immune: bool = false
@export var consume_hit_on_dodged: bool = false

@export_group("Movement, Combo & Cancel")
@export var attack_movement_velocity: Vector2 = Vector2.ZERO
@export var lock_movement_during_attack: bool = false
@export var lock_facing_during_active: bool = true
@export var allow_airborne: bool = true
@export var require_airborne: bool = false
@export var allow_parallel_attacks: bool = false
@export var combo_links: PackedStringArray = PackedStringArray()
@export var cancel_allowed_tags: PackedStringArray = PackedStringArray(["ability.dodge"])

@export_group("Presentation & Audio")
@export var swing_cue_tag: String = "cue.combat.swing"
@export var impact_cue_tag: String = "cue.combat.hit"
@export var presentation_profile_id: String = "light_hit"
@export var trail_enabled: bool = true
@export var trail_color: Color = Color(0.55, 0.92, 1.0, 0.85)
@export var metadata: Dictionary = {}


func get_effective_time_scale() -> float:
	if timing_speed_policy == TimingSpeedPolicy.SCALE_WITH_ANIMATION_SPEED:
		return maxf(0.1, animation_speed)
	return 1.0


func get_total_duration() -> float:
	return maxf(0.01, startup_duration + active_duration + recovery_duration)


## Если пользователь не задал окна вручную, формирует каноническое окно hitbox_main на [startup, startup + active].
func get_effective_windows() -> Array[PFAttackWindow]:
	if not attack_windows.is_empty():
		return attack_windows
	var hb_ids := PackedStringArray()
	for h in hitboxes:
		if h != null:
			hb_ids.append(h.hitbox_id)
	var default_win := PFAttackWindow.make(
		"hitbox_main",
		PFAttackWindow.WindowType.HITBOX,
		startup_duration,
		startup_duration + active_duration,
		PFAttackWindow.TimeSource.TIME_DRIVEN,
		hb_ids
	)
	return [default_win]


func get_hitbox_by_id(hb_id: String) -> PFHitboxDefinition:
	for h in hitboxes:
		if h != null and h.hitbox_id == hb_id:
			return h
	return null


func validate() -> Array[String]:
	var errs: Array[String] = []
	if attack_id.strip_edges().is_empty():
		errs.append("PFAttackDefinition: attack_id is empty.")
	if active_duration <= 0.0 and attack_windows.is_empty():
		errs.append("PFAttackDefinition '%s': active_duration <= 0 with no attack_windows." % attack_id)
	var seen_w: Dictionary = {}
	for w in attack_windows:
		if w == null:
			continue
		if seen_w.has(w.window_id):
			errs.append("PFAttackDefinition '%s': duplicate window_id '%s'." % [attack_id, w.window_id])
		seen_w[w.window_id] = true
		if w.end_time_sec < w.start_time_sec:
			errs.append("PFAttackDefinition '%s': window '%s' end < start." % [attack_id, w.window_id])
	return errs
