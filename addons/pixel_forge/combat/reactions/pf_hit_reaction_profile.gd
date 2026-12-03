@tool
class_name PFHitReactionProfile
extends Resource
## Декларативный профиль реакции на попадание (Pixel Forge v5.1, §§41-44).
## Позволяет настраивать Light/Heavy Flinch, Stagger, Stun, Knockdown, Launch, Air Hit, Wall Impact, Guard Break, Death.

enum ReactionType {
	NONE = 0,
	LIGHT_FLINCH = 1,
	HEAVY_FLINCH = 2,
	STAGGER = 3,
	STUN = 4,
	KNOCKDOWN = 5,
	LAUNCH = 6,
	AIR_HIT = 7,
	WALL_IMPACT = 8,
	GUARD_BREAK = 9,
	DEATH = 10,
}

enum DirectionFilter {
	ANY = 0,
	FRONT = 1,
	BACK = 2,
	TOP = 3,
	BOTTOM = 4,
	LEFT = 5,
	RIGHT = 6,
}

const REACTION_NAMES: Array[String] = [
	"NONE", "LIGHT_FLINCH", "HEAVY_FLINCH", "STAGGER", "STUN",
	"KNOCKDOWN", "LAUNCH", "AIR_HIT", "WALL_IMPACT", "GUARD_BREAK", "DEATH"
]

@export var reaction_id: String = "light_flinch"
@export var reaction_type: ReactionType = ReactionType.LIGHT_FLINCH
@export var priority: int = 10

@export_group("Match Filters")
@export var required_tags: PackedStringArray = PackedStringArray()
@export var blocked_tags: PackedStringArray = PackedStringArray()
@export var min_damage: float = 0.0
@export var min_poise_damage: float = 0.0
@export var require_poise_broken: bool = false
@export var require_guard_broken: bool = false
@export var require_death: bool = false
@export var damage_type_filter: PackedStringArray = PackedStringArray()
@export var body_region_filter: PackedStringArray = PackedStringArray()
@export var direction_filter: DirectionFilter = DirectionFilter.ANY

@export_group("Action, Movement & Effects")
@export var animation_clip: String = "hurt"
@export var animation_layer: String = "override"
@export var interrupts_active_attacks: bool = true
@export var cancels_active_abilities_with_tags: PackedStringArray = PackedStringArray(["ability.attack"])
@export var movement_impulse: Vector2 = Vector2(90.0, -18.0)
@export var impulse_duration_sec: float = 0.16
@export var impulse_deceleration: float = 420.0
@export var recovery_duration_sec: float = 0.24
@export var granted_tags: PackedStringArray = PackedStringArray(["state.staggered"])
@export var gameplay_effects: Array[PFGameplayEffect] = []
@export var cue_tag: String = "cue.hurt"
@export var procedural_recoil_strength: float = 5.0
@export var procedural_crouch_sec: float = 0.26

## Опциональный пользовательский обработчик реакции: Callable(profile, result, target_combat)
var custom_handler: Callable = Callable()


func get_type_name() -> String:
	return REACTION_NAMES[clampi(int(reaction_type), 0, REACTION_NAMES.size() - 1)]


func matches_hit(
	res: PFHitResult,
	target_asc: PFAbilitySystemComponent,
	poise_broken: bool,
	relative_dir: String
) -> bool:
	if require_death and not res.killed_target:
		return false
	if require_guard_broken and not res.guard_broken:
		return false
	if require_poise_broken and not poise_broken:
		return false
	if res.actual_total_damage + 0.0001 < min_damage:
		return false
	if res.poise_damage + 0.0001 < min_poise_damage:
		return false
	if target_asc != null and is_instance_valid(target_asc):
		if not required_tags.is_empty() and not target_asc.has_all_tags(required_tags, false):
			return false
		if not blocked_tags.is_empty() and target_asc.has_any_tag(blocked_tags, false):
			return false
	if not damage_type_filter.is_empty():
		var dt_ok: bool = false
		for req_dt in damage_type_filter:
			for res_dt in res.damage_types:
				if PFGameplayTagContainer.tag_matches_hierarchy(String(res_dt), String(req_dt)):
					dt_ok = true
					break
			if dt_ok:
				break
		if not dt_ok:
			return false
	if not body_region_filter.is_empty():
		var reg_ok: bool = false
		for reg in body_region_filter:
			if PFGameplayTagContainer.tag_matches_hierarchy(res.body_region, String(reg)):
				reg_ok = true
				break
		if not reg_ok:
			return false
	if direction_filter != DirectionFilter.ANY:
		var want: String = ""
		match direction_filter:
			DirectionFilter.FRONT: want = "front"
			DirectionFilter.BACK: want = "back"
			DirectionFilter.TOP: want = "top"
			DirectionFilter.BOTTOM: want = "bottom"
			DirectionFilter.LEFT: want = "left"
			DirectionFilter.RIGHT: want = "right"
		if want != "" and relative_dir != want:
			return false
	return true


static func make(
	p_id: String,
	p_type: ReactionType,
	p_prio: int,
	p_dur: float,
	p_clip: String = "hurt",
	p_impulse: Vector2 = Vector2(90.0, -18.0)
) -> PFHitReactionProfile:
	var r := PFHitReactionProfile.new()
	r.reaction_id = p_id
	r.reaction_type = p_type
	r.priority = p_prio
	r.recovery_duration_sec = p_dur
	r.animation_clip = p_clip
	r.movement_impulse = p_impulse
	return r
