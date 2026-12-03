extends Node2D
class_name CombatTargetDummy
## Многозонный тренировочный манекен Combat Quality Lab (scene-first).
## Содержит реальные дочерние узлы PFHurtbox2D (head 1.5x, torso 1.0x, armor 0.4x),
## PFAbilitySystemComponent, PFCombatComponent и визуальную индикацию HP/Poise/Shield/Последнего попадания.

@export var max_hp: float = 200.0
@export var max_poise: float = 40.0
@export var initial_shield: float = 0.0
@export var auto_heal_when_dead: bool = false

@onready var ability_system: PFAbilitySystemComponent = $DummyAbilitySystem
@onready var combat_component: PFCombatComponent = $DummyCombat
@onready var cue_manager: PFGameplayCueManager = $DummyCueManager
@onready var hurtbox_head: PFHurtbox2D = $HurtboxHead
@onready var hurtbox_torso: PFHurtbox2D = $HurtboxTorso
@onready var hurtbox_armor: PFHurtbox2D = $HurtboxArmor
@onready var status_label: Label = $StatusLabel

var _flash_t: float = 0.0
var _last_hit_text: String = "READY"
var _last_hit_color: Color = Color("#e2e8f0")


func _ready() -> void:
	if ability_system != null:
		ability_system.set_owner_actor(self)
		ability_system.set_cue_manager(cue_manager)
		var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(
			max_hp, 100.0, 0.0, 1.0, 10.0, 4.0, max_poise
		)
		ability_system.attributes.initialize_from_definitions(defs)
		if initial_shield > 0.0:
			ability_system.set_attribute_base_value("shield", initial_shield, "dummy_init")
		ability_system.tags.add_tag_owned("team.enemy", "dummy_init", "initial", "dummy_init")
		ability_system.tags.add_tag_owned("target.dummy", "dummy_init", "initial", "dummy_init")
		ability_system.tags.add_tag_owned("state.alive", "dummy_init", "initial", "dummy_init")
	if combat_component != null:
		combat_component.set_ability_system(ability_system)
		combat_component.set_facing_direction(Vector2.LEFT)
		combat_component.initialize_combat()
		if hurtbox_head != null:
			combat_component.register_hurtbox(hurtbox_head)
		if hurtbox_torso != null:
			combat_component.register_hurtbox(hurtbox_torso)
		if hurtbox_armor != null:
			combat_component.register_hurtbox(hurtbox_armor)
		var def_prof := PFDefenseProfile.new()
		def_prof.block_half_angle_deg = 80.0
		def_prof.block_damage_reduction = 0.75
		def_prof.parry_active_window_sec = 0.16
		def_prof.perfect_parry_window_sec = 0.07
		combat_component.defense_profile = def_prof
		combat_component.hit_reaction_profiles = PFStandardCombatLibrary.make_standard_hit_reactions()
		combat_component.reaction_controller.profiles = combat_component.hit_reaction_profiles
		if not combat_component.hit_resolved.is_connected(_on_hit_resolved):
			combat_component.hit_resolved.connect(_on_hit_resolved)
	_refresh_label()


func reset_dummy() -> void:
	if ability_system != null:
		ability_system.remove_all_effects("reset")
		ability_system.tags.remove_all_for_source("combat_death")
		ability_system.tags.remove_all_for_source("hit_reaction")
		ability_system.tags.remove_all_for_source("guard_break")
		ability_system.tags.add_tag_owned("state.alive", "dummy_init", "initial", "dummy_init")
		ability_system.set_attribute_base_value("health", max_hp, "reset")
		ability_system.set_attribute_base_value("poise", max_poise, "reset")
		ability_system.set_attribute_base_value("stamina", 100.0, "reset")
		ability_system.set_attribute_base_value("shield", initial_shield, "reset")
	if combat_component != null:
		combat_component.defense_controller.clear_all_defenses()
		combat_component.reaction_controller.clear_active_reaction("reset")
	_last_hit_text = "RESET"
	_last_hit_color = Color("#94a3b8")
	_refresh_label()
	queue_redraw()


func _on_hit_resolved(res: PFHitResult) -> void:
	if res == null or res.target != self:
		return
	_flash_t = 0.16
	if res.parried:
		_last_hit_text = "PARRY!"
		_last_hit_color = Color("#fde047")
	elif res.guard_broken:
		_last_hit_text = "GUARD BREAK!"
		_last_hit_color = Color("#fb923c")
	elif res.blocked:
		_last_hit_text = "BLOCK (%.0f)" % res.actual_total_damage
		_last_hit_color = Color("#38bdf8")
	elif res.dodged:
		_last_hit_text = "DODGE"
		_last_hit_color = Color("#c084fc")
	else:
		var crit_s: String = " CRIT" if res.critical_hit else ""
		_last_hit_text = "-%.1f [%s]%s" % [res.actual_total_damage, res.body_region.replace("body.", ""), crit_s]
		_last_hit_color = Color("#f87171") if res.body_region == "body.head" else Color("#fbbf24")
	if auto_heal_when_dead and ability_system != null and ability_system.get_attribute_value("health") <= 1.0:
		ability_system.set_attribute_base_value("health", max_hp, "dummy_auto_heal")
	_refresh_label()
	queue_redraw()


func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta)
		queue_redraw()
	_refresh_label()


func _refresh_label() -> void:
	if status_label == null or ability_system == null:
		return
	var hp: float = ability_system.get_attribute_value("health")
	var poise: float = ability_system.get_attribute_value("poise")
	var sh: float = ability_system.get_attribute_value("shield") if ability_system.has_attribute("shield") else 0.0
	var state_s: String = ""
	if combat_component != null and combat_component.defense_controller.is_parry_window_active():
		state_s = " [PARRY]"
	elif combat_component != null and combat_component.defense_controller.is_blocking:
		state_s = " [BLOCK]"
	elif ability_system.has_tag("state.staggered"):
		state_s = " [STAGGER]"
	elif ability_system.has_tag("state.guard_broken"):
		state_s = " [GUARD BROKEN]"
	var sh_s: String = " SH:%.0f" % sh if sh > 0.1 else ""
	status_label.text = "DUMMY HP:%.0f/%.0f P:%.0f%s%s\n%s" % [hp, max_hp, poise, sh_s, state_s, _last_hit_text]
	status_label.modulate = _last_hit_color


func _draw() -> void:
	var flash: float = clampf(_flash_t / 0.16, 0.0, 1.0)
	var base_col: Color = Color("#3b4252").lerp(Color("#ffffff"), flash * 0.65)
	var wood_col: Color = Color("#6b4c35").lerp(Color("#ffffff"), flash * 0.45)
	# Стойка манекена
	draw_rect(Rect2(-12, -3, 24, 3), Color("#1e293b"))
	draw_rect(Rect2(-2, -38, 4, 36), wood_col)
	# Торс (1.0x)
	draw_rect(Rect2(-9, -31, 18, 22), base_col)
	draw_rect(Rect2(-9, -31, 18, 22), Color("#94a3b8"), false, 1.0)
	# Голова — Weak Point (1.5x, золотой ободок)
	draw_rect(Rect2(-6, -44, 12, 11), Color("#eab308").lerp(Color("#ffffff"), flash * 0.5))
	draw_rect(Rect2(-6, -44, 12, 11), Color("#fef08a"), false, 1.0)
	# Бронированный щиток слева (0.4x, сталь)
	draw_rect(Rect2(-14, -33, 6, 18), Color("#64748b").lerp(Color("#e2e8f0"), flash * 0.5))
	draw_rect(Rect2(-14, -33, 6, 18), Color("#cbd5e1"), false, 1.0)
	# Индикатор блока/парирования
	if combat_component != null:
		if combat_component.defense_controller.is_parry_window_active():
			draw_arc(Vector2(-6, -24), 18.0, PI * 0.6, PI * 1.4, 12, Color("#fde047"), 2.0)
		elif combat_component.defense_controller.is_blocking:
			draw_arc(Vector2(-6, -24), 16.0, PI * 0.65, PI * 1.35, 10, Color("#38bdf8"), 2.0)
