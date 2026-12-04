@tool
class_name ShowcaseStudioPreviewProvider
extends PFStudioPreviewProvider
## Опциональный демонстрационный провайдер пресетов (Mira / Watchman) для showcase-проекта «Ниже звона».
##
## Хранится строго в `res://game/scripts/` (слой Showcase -> Studio/Framework).
## Сам аддон `addons/pixel_forge_studio/` НЕ содержит никаких ссылок на этот файл или `res://game/`.
## В чистом стороннем проекте Godot этот провайдер отсутствует и не требуется.

const MIRA_MANIFEST := "res://game/assets/orig/anim/mira/mira.json"
const WATCHMAN_MANIFEST := "res://game/assets/orig/anim/enemies/watchman.json"
const MIRA_RIG := "res://game/resources/profiles/mira_rig_profile.tres"
const WATCHMAN_RIG := "res://game/resources/profiles/watchman_rig_profile.tres"
const HYBRID_RIG_ASSETS := "res://game/scripts/hybrid_rig_assets.gd"

const MIRA_CLIP_MAP := {
	"idle": "idle", "start_walk": "run:0..2", "walk": "run", "start_run": "run:0..2", "run": "run",
	"stop": "run_stop", "turn": "turn", "crouch": "land_hard:2",
	"jump_takeoff": "jump:0", "jump_rise": "jump:1..2", "jump_apex": "jump:3",
	"fall": "fall", "soft_landing": "land", "heavy_landing": "land_hard",
	"dash": "dash", "dash_recovery": "run_stop:1..3", "strike": "attack", "strike_air": "attack_air",
	"interaction": "interact", "hurt": "land_hard:0..1", "death": "death",
}
const MIRA_EVENT_MAP := {
	"step": "footstep", "hit_on": "strike_hit",
	"heavy_landing:land": "heavy_land", "soft_landing:land": "land_contact", "dash": "dash_burst",
}
const WATCHMAN_CLIP_MAP := {
	"idle": "idle", "walk": "walk", "run": "walk", "start_walk": "walk:0..2", "start_run": "walk:0..2",
	"stop": "idle:0..2", "turn": "turn", "attack_anticipation": "windup", "attack_action": "attack",
	"attack_recovery": "recover", "strike": "attack", "hurt": "block", "stagger": "block", "death": "death",
}


func get_provider_id() -> String:
	return "showcase_below_the_ringing"


func get_preset_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if FileAccess.file_exists(MIRA_RIG) or FileAccess.file_exists(MIRA_MANIFEST):
		out.append({"id": "mira", "label": "Mira (Showcase Preset)", "provider_id": get_provider_id()})
	if FileAccess.file_exists(WATCHMAN_RIG) or FileAccess.file_exists(WATCHMAN_MANIFEST):
		out.append({"id": "watchman", "label": "Watchman (Showcase Preset)", "provider_id": get_provider_id()})
	return out


func build_preset_context(preset_id: String) -> Dictionary:
	var pid: String = preset_id.strip_edges().to_lower()
	if pid == "mira":
		var prof: Resource = ResourceLoader.load(MIRA_RIG) if FileAccess.file_exists(MIRA_RIG) else null
		return {
			"valid": true,
			"is_preview_preset": true,
			"preview_preset_id": "mira",
			"preview_provider_id": get_provider_id(),
			"actor_node": null,
			"actor_name": "Mira",
			"scene_file_path": "res://game/scenes/actors/hero.tscn",
			"has_skin_override": true,
			"auto_load_standard_library": true,
			"rig_profile": prof,
			"art_manifest_path": MIRA_MANIFEST if FileAccess.file_exists(MIRA_MANIFEST) else "",
			"art_clip_map": MIRA_CLIP_MAP.duplicate(true),
			"art_event_map": MIRA_EVENT_MAP.duplicate(true),
			"movement_style": "agile_tuner",
			"display_mode": 0,
		}
	if pid == "watchman":
		var prof_w: Resource = ResourceLoader.load(WATCHMAN_RIG) if FileAccess.file_exists(WATCHMAN_RIG) else null
		return {
			"valid": true,
			"is_preview_preset": true,
			"preview_preset_id": "watchman",
			"preview_provider_id": get_provider_id(),
			"actor_node": null,
			"actor_name": "Watchman",
			"scene_file_path": "res://game/scenes/actors/watchman.tscn",
			"has_skin_override": true,
			"auto_load_standard_library": true,
			"rig_profile": prof_w,
			"art_manifest_path": WATCHMAN_MANIFEST if FileAccess.file_exists(WATCHMAN_MANIFEST) else "",
			"art_clip_map": WATCHMAN_CLIP_MAP.duplicate(true),
			"art_event_map": {},
			"movement_style": "heavy_watchman",
			"display_mode": 0,
		}
	return {}


func apply_custom_skin_parts(skin_node: Node2D, actor_ctx: Dictionary) -> int:
	if skin_node == null or not FileAccess.file_exists(HYBRID_RIG_ASSETS):
		return 0
	var key: String = _detect_showcase_key(actor_ctx)
	if key == "":
		return 0
	var h_scr: Script = load(HYBRID_RIG_ASSETS) as Script
	if h_scr == null:
		return 0
	if key == "watchman" and h_scr.has_method("apply_watchman_hybrid_parts"):
		return int(h_scr.call("apply_watchman_hybrid_parts", skin_node))
	if key == "mira" and h_scr.has_method("apply_mira_hybrid_parts"):
		return int(h_scr.call("apply_mira_hybrid_parts", skin_node))
	return 0


static func _detect_showcase_key(actor_ctx: Dictionary) -> String:
	var pid: String = String(actor_ctx.get("preview_preset_id", "")).to_lower()
	if pid == "mira" or pid == "watchman":
		return pid
	var sc: String = String(actor_ctx.get("scene_file_path", "")).to_lower()
	var mf: String = String(actor_ctx.get("art_manifest_path", "")).to_lower()
	var prof: Resource = actor_ctx.get("rig_profile", null) as Resource
	var pp: String = prof.resource_path.to_lower() if prof != null else ""
	if sc.ends_with("/watchman.tscn") or mf == WATCHMAN_MANIFEST or pp == WATCHMAN_RIG:
		return "watchman"
	if sc.ends_with("/hero.tscn") or mf == MIRA_MANIFEST or pp == MIRA_RIG:
		return "mira"
	return ""
