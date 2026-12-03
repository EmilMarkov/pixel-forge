@tool
class_name PFCombatPresentationProfile
extends Resource
## Переиспользуемый профиль художественного представления боевого попадания (Pixel Forge v5.1, §§59-63).
## Транслируется строго через PFGameplayCueManager — отключение Cues НЕ меняет игровую логику!

@export var profile_id: String = "light_hit"
@export var cue_tag: String = "cue.combat.hit"
@export var vfx_preset: String = "hit_sparks"
@export var vfx_color: Color = Color("#ffe08a")
@export var vfx_burst_count: int = 10
@export var light_enabled: bool = true
@export var light_color: Color = Color("#ffcf78")
@export var light_energy: float = 1.15
@export var light_radius_px: float = 48.0
@export var light_duration_sec: float = 0.10
@export var camera_shake_trauma: float = 0.14
@export var presentation_scope: PFGameplayContext.PresentationScope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
@export var hit_stop_sec: float = 0.04
@export var hit_stop_policy: PFCombatTime.FreezePolicy = PFCombatTime.FreezePolicy.PRESENTATION_ONLY
@export var sfx_name: String = "hit_light"
@export var material_flash_color: Color = Color(1.0, 0.94, 0.82, 1.0)
@export var decal_enabled: bool = false
@export var shockwave_enabled: bool = false


func to_gameplay_cue() -> PFGameplayCue:
	var c := PFGameplayCue.new()
	c.cue_tag = cue_tag if cue_tag != "" else ("cue.combat." + profile_id)
	c.display_name = "Combat Cue: " + profile_id
	c.attachment_mode = PFGameplayCue.AttachmentMode.SPAWN_AT_WORLD
	c.presentation_scope = presentation_scope
	c.vfx_enabled = vfx_burst_count > 0
	c.vfx_preset = vfx_preset
	c.vfx_color = vfx_color
	c.vfx_burst_count = vfx_burst_count
	c.light_enabled = light_enabled
	c.light_color = light_color
	c.light_energy = light_energy
	c.light_radius_px = light_radius_px
	c.light_duration_sec = light_duration_sec
	c.camera_shake_trauma = camera_shake_trauma
	c.audio_enabled = sfx_name != ""
	c.sfx_name = sfx_name
	return c


static func make_standard_profiles() -> Dictionary:
	var out: Dictionary = {}
	var specs := [
		["light_hit", "cue.combat.hit.light", Color("#ffe08a"), 10, 0.10, 0.035, "hit_light", false],
		["heavy_hit", "cue.combat.hit.heavy", Color("#ff984d"), 18, 0.24, 0.065, "hit_heavy", true],
		["crit_hit", "cue.combat.hit.crit", Color("#fff066"), 22, 0.30, 0.075, "hit_crit", true],
		["block", "cue.combat.block", Color("#8fd8ff"), 12, 0.12, 0.04, "block_clang", false],
		["parry", "cue.combat.parry", Color("#fff6b0"), 24, 0.28, 0.085, "parry_ring", true],
		["guard_break", "cue.combat.guard_break", Color("#ff6b6b"), 26, 0.32, 0.09, "guard_break", true],
		["flesh", "cue.combat.mat.flesh", Color("#ff7070"), 10, 0.10, 0.035, "hit_flesh", false],
		["metal", "cue.combat.mat.metal", Color("#ffe899"), 16, 0.14, 0.045, "hit_metal", false],
		["stone", "cue.combat.mat.stone", Color("#c8d2de"), 14, 0.12, 0.04, "hit_stone", false],
		["fire", "cue.combat.elem.fire", Color("#ff6a22"), 18, 0.18, 0.045, "hit_fire", false],
		["electric", "cue.combat.elem.electric", Color("#74f0ff"), 18, 0.20, 0.05, "hit_electric", true],
	]
	for sp in specs:
		var p := PFCombatPresentationProfile.new()
		p.profile_id = String(sp[0])
		p.cue_tag = String(sp[1])
		p.vfx_color = sp[2] as Color
		p.light_color = sp[2] as Color
		p.vfx_burst_count = int(sp[3])
		p.camera_shake_trauma = float(sp[4])
		p.hit_stop_sec = float(sp[5])
		p.sfx_name = String(sp[6])
		p.shockwave_enabled = bool(sp[7])
		out[p.profile_id] = p
	return out
