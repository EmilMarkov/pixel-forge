@tool
class_name PFDefenseProfile
extends Resource
## Декларативный профиль защитных действий: Block, Parry, Dodge, Guard Break (Pixel Forge v5.1, §§35-39).
## Работает как для side-view, так и для top-down конфигураций (проверяет полный 2D-угол, а не только знак X!).

enum BlockDirectionMode {
	DIRECTIONAL_2D_ANGLE = 0, ## Универсальная проверка 2D-угла между направлением защиты и направлением на атакующего/удар
	OMNIDIRECTIONAL = 1,      ## Всесторонний блок (360°)
}

enum GuardResourceMode {
	STAMINA = 0,              ## Блок и Guard Break расходуют stamina
	GUARD_ATTRIBUTE = 1,      ## Отдельный атрибут `guard` (опционален, не навязывается проектам!)
	POISE = 2,                ## Блок привязан к poise
	NONE = 3,                 ## Без ресурса защиты (бесконечный блок)
}

@export var profile_id: String = "defense_standard"

@export_group("Block Rules")
@export var block_direction_mode: BlockDirectionMode = BlockDirectionMode.DIRECTIONAL_2D_ANGLE
@export_range(15.0, 180.0, 1.0) var block_half_angle_deg: float = 80.0
@export_range(0.0, 1.0, 0.05) var block_damage_reduction: float = 0.85
@export_range(0.0, 1.0, 0.05) var block_poise_reduction: float = 0.75
@export_range(0.0, 1.0, 0.05) var block_knockback_scale: float = 0.45
@export var block_stamina_cost_per_guard_dmg: float = 1.0
@export var block_stun_duration_sec: float = 0.14
@export var block_cue_tag: String = "cue.combat.block"

@export_group("Parry Rules (Authoritative Game Time)")
@export_range(0.0, 1.0, 0.005) var parry_startup_sec: float = 0.02
@export_range(0.02, 1.5, 0.005) var parry_active_window_sec: float = 0.16
@export_range(0.01, 0.5, 0.005) var perfect_parry_window_sec: float = 0.07
@export_range(0.0, 1.5, 0.005) var parry_recovery_sec: float = 0.22
@export var parry_direction_mode: BlockDirectionMode = BlockDirectionMode.DIRECTIONAL_2D_ANGLE
@export_range(15.0, 180.0, 1.0) var parry_half_angle_deg: float = 95.0
@export var parry_stamina_cost: float = 8.0
@export var parry_cooldown_sec: float = 0.40
@export var parry_interrupts_attacker: bool = true
@export var parry_stagger_duration_sec: float = 0.70
@export var parry_cue_tag: String = "cue.combat.parry"

@export_group("Dodge & Invulnerability Frames")
@export_range(0.0, 1.0, 0.005) var dodge_startup_sec: float = 0.01
@export_range(0.02, 1.5, 0.005) var dodge_iframe_duration_sec: float = 0.20
@export_range(0.0, 1.0, 0.005) var dodge_recovery_sec: float = 0.12
@export var enable_perfect_dodge: bool = false
@export_range(0.01, 0.5, 0.005) var perfect_dodge_window_sec: float = 0.07
@export var perfect_dodge_stamina_restore: float = 15.0
@export var dodge_cue_tag: String = "cue.combat.dodge"

@export_group("Guard Break Rules")
@export var guard_resource_mode: GuardResourceMode = GuardResourceMode.STAMINA
@export var guard_attribute_id: String = "guard"
@export var guard_break_duration_sec: float = 0.90
@export var guard_break_vulnerability_tag: String = "state.guard_broken"
@export var guard_break_cue_tag: String = "cue.combat.guard_break"

## Опциональная пользовательская политика защиты: Callable(profile, req, defender_combat) -> Dictionary (пустой dict = стандартное разрешение)
var custom_defense_policy: Callable = Callable()


func is_direction_protected(
	defender_facing: Vector2,
	attack_dir: Vector2,
	dir_to_attacker: Vector2,
	dir_mode: BlockDirectionMode,
	half_angle_deg: float
) -> bool:
	if dir_mode == BlockDirectionMode.OMNIDIRECTIONAL:
		return true
	var face: Vector2 = defender_facing.normalized() if defender_facing.length() > 0.001 else Vector2.RIGHT
	# Проверяем направление к атакующему (или обратное направлению удара, если позиции совпали)
	var incoming: Vector2 = dir_to_attacker.normalized() if dir_to_attacker.length() > 0.001 else (-attack_dir.normalized() if attack_dir.length() > 0.001 else -face)
	var cos_ang: float = clampf(face.dot(incoming), -1.0, 1.0)
	var ang_deg: float = rad_to_deg(acos(cos_ang))
	return ang_deg <= half_angle_deg + 0.05
