@tool
class_name PFGameplayEffect
extends Resource
## Неизменяемое ресурсное описание Gameplay Effect (Pixel Forge v5.0).
##
## Поддерживает:
## - Instant, Duration и Infinite эффекты;
## - Периодическое выполнение (game-time, не зависит от FPS);
## - Все 6 политик стакинга (INDEPENDENT, REFRESH_DURATION, ADD_STACK, REPLACE_EXISTING, KEEP_STRONGEST, REJECT_DUPLICATE);
## - Теги самого эффекта (`asset_tags`), временные теги цели (`granted_tags`), условия (`required/blocked/immunity/removal_tags`),
##   диспел других эффектов (`remove_effects_with_tags`) и интеграцию с Gameplay Cues.
##
## ВАЖНО: Resource не содержит изменяемого runtime-состояния и безопасно разделяется между десятками акторов.

enum DurationPolicy {
	INSTANT = 0,
	DURATION = 1,
	INFINITE = 2,
}

enum StackingPolicy {
	INDEPENDENT = 0,
	REFRESH_DURATION = 1,
	ADD_STACK = 2,
	REPLACE_EXISTING = 3,
	KEEP_STRONGEST = 4,
	REJECT_DUPLICATE = 5,
}

enum StackGroup {
	BY_EFFECT = 0,
	BY_SOURCE = 1,
	BY_TARGET = 2,
}

enum StackExpirationPolicy {
	REMOVE_ALL_STACKS = 0,
	REMOVE_SINGLE_STACK_AND_REFRESH = 1,
}

enum StackOverflowPolicy {
	IGNORE_OVERFLOW = 0,
	REFRESH_DURATION_ONLY = 1,
	APPLY_OVERFLOW_EFFECT = 2,
}

enum PeriodOverflowPolicy {
	CARRY_TIME_DEBT = 0,
	DROP_EXCESS = 1,
}

@export var effect_id: String = ""
@export var display_name: String = ""

@export_group("Duration & Period")
@export var duration_policy: DurationPolicy = DurationPolicy.INSTANT
@export_range(0.0, 3600.0, 0.05) var duration_sec: float = 0.0
@export var duration_set_by_caller_key: String = ""
@export_range(0.0, 600.0, 0.05) var period_sec: float = 0.0
@export var execute_periodic_on_apply: bool = false
@export var execute_periodic_at_expiration_boundary: bool = true
@export var execute_on_expire: bool = false
@export var suppress_expire_if_periodic_at_boundary: bool = false
@export var period_overflow_policy: PeriodOverflowPolicy = PeriodOverflowPolicy.CARRY_TIME_DEBT
@export var capture_source_attributes_on_spec: bool = false

@export_group("Attribute Modifiers & Execution")
@export var modifiers: Array[PFAttributeModifier] = []
@export var execution: PFEffectExecution = null

@export_group("Gameplay Tags")
## Теги самого эффекта (для группировки, cooldown-идентификации и снятия эффектов по тегу).
@export var asset_tags: PackedStringArray = PackedStringArray()
## Временные теги, выдаваемые цели на время действия Duration/Infinite эффекта (снимаются автоматически!).
@export var granted_tags: PackedStringArray = PackedStringArray()
## Условия на цели в момент применения.
@export var required_tags: PackedStringArray = PackedStringArray()
@export var blocked_tags: PackedStringArray = PackedStringArray()
@export var immunity_tags: PackedStringArray = PackedStringArray()
## Теги на цели, появление которых немедленно снимает активный эффект.
@export var removal_tags: PackedStringArray = PackedStringArray()
## Постоянные условия (если нарушаются во время действия, эффект приостанавливается).
@export var ongoing_required_tags: PackedStringArray = PackedStringArray()
@export var ongoing_blocked_tags: PackedStringArray = PackedStringArray()
## Активные эффекты на цели с этими asset_tags или granted_tags снимаются при применении данного эффекта.
@export var remove_effects_with_tags: PackedStringArray = PackedStringArray()

@export_group("Stacking Policy")
@export var stacking_policy: StackingPolicy = StackingPolicy.INDEPENDENT
@export var stack_group: StackGroup = StackGroup.BY_EFFECT
@export_range(1, 999, 1) var max_stacks: int = 1
@export var refresh_duration_on_stack: bool = true
@export var reset_period_on_stack: bool = false
@export var expiration_policy: StackExpirationPolicy = StackExpirationPolicy.REMOVE_ALL_STACKS
@export var overflow_policy: StackOverflowPolicy = StackOverflowPolicy.REFRESH_DURATION_ONLY
@export var overflow_effect: PFGameplayEffect = null
@export var strength_magnitude_key: String = ""

@export_group("Gameplay Cues")
@export var cue_tags: PackedStringArray = PackedStringArray()
@export var cue_resources: Array[PFGameplayCue] = []
@export var metadata: Dictionary = {}


func is_periodic() -> bool:
	return duration_policy != DurationPolicy.INSTANT and period_sec > 0.0001


func validate() -> Array[String]:
	var errs: Array[String] = []
	if effect_id.strip_edges().is_empty():
		errs.append("PFGameplayEffect: effect_id must not be empty.")
	if duration_policy == DurationPolicy.DURATION and duration_sec <= 0.0 and duration_set_by_caller_key.is_empty():
		errs.append("PFGameplayEffect '%s': DURATION policy requires duration_sec > 0 or duration_set_by_caller_key." % effect_id)
	if period_sec < 0.0:
		errs.append("PFGameplayEffect '%s': period_sec cannot be negative." % effect_id)
	if duration_policy == DurationPolicy.INSTANT and period_sec > 0.0:
		errs.append("PFGameplayEffect '%s': INSTANT effect ignores period_sec > 0." % effect_id)
	if max_stacks < 1:
		errs.append("PFGameplayEffect '%s': max_stacks must be >= 1." % effect_id)
	for m in modifiers:
		if m != null:
			errs.append_array(m.validate())
	for tag_list in [asset_tags, granted_tags, required_tags, blocked_tags, immunity_tags, removal_tags, ongoing_required_tags, ongoing_blocked_tags, remove_effects_with_tags, cue_tags]:
		for t in tag_list:
			if not PFGameplayTagContainer.is_valid_tag(String(t)):
				errs.append("PFGameplayEffect '%s': invalid tag '%s'." % [effect_id, String(t)])
	for c in cue_resources:
		if c != null:
			errs.append_array(c.validate())
	return errs
