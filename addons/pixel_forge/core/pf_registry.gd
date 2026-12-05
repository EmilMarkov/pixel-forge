@tool
class_name PFRegistry
extends RefCounted
## Реестр независимых runtime-модулей Pixel Forge v2.0 (Side-View & Top-Down 2D).
## Позволяет независимо включать и отключать любой модуль через ProjectSettings (`pixel_forge/modules/*`).

const SETTINGS_PREFIX := "pixel_forge/modules/"

const IMPLEMENTED_MODULE_PATHS := [
	# Rendering
	"res://addons/pixel_forge/rendering/lighting/lighting_module.gd",
	"res://addons/pixel_forge/rendering/reflections/reflection_module.gd",
	"res://addons/pixel_forge/rendering/post_processing/post_processing_module.gd",
	"res://addons/pixel_forge/rendering/materials/materials_module.gd",
	"res://addons/pixel_forge/rendering/shadows/pixel_shadow_module.gd",
	# Camera & Pixel-Perfect
	"res://addons/pixel_forge/camera/pixel_perfect_module.gd",
	"res://addons/pixel_forge/camera/cinematic_camera_module.gd",
	"res://addons/pixel_forge/camera/parallax_module.gd",
	# Frame-by-Frame Sprite Animation (Side-View & Top-Down 4/8-dir)
	"res://addons/pixel_forge/animation/sprite_animator/sprite_animator_module.gd",
	# Top-Down 2D / 3/4 Runtime Kit
	"res://addons/pixel_forge/topdown/topdown_module.gd",
	# Game Feel & Effects
	"res://addons/pixel_forge/game_feel/game_juice_module.gd",
	"res://addons/pixel_forge/effects/particles/vfx_studio_module.gd",
	"res://addons/pixel_forge/effects/particles/destruction_module.gd",
	"res://addons/pixel_forge/effects/trails/trails_module.gd",
	"res://addons/pixel_forge/effects/distortion/decals_module.gd",
	"res://addons/pixel_forge/effects/distortion/fluid_sim_module.gd",
	# Environment & Prop Physics (Cloth banners/curtains, Chains/ropes, Weather, Water, Foliage, TileMap)
	"res://addons/pixel_forge/environment/atmosphere/atmosphere_module.gd",
	"res://addons/pixel_forge/environment/atmosphere/world_time_module.gd",
	"res://addons/pixel_forge/environment/weather/weather_module.gd",
	"res://addons/pixel_forge/environment/foliage/foliage_module.gd",
	"res://addons/pixel_forge/environment/water/water_module.gd",
	"res://addons/pixel_forge/environment/tilemap/smart_tilemap_module.gd",
	"res://addons/pixel_forge/environment/cloth/dynamic_cloth_module.gd",
	"res://addons/pixel_forge/environment/secondary_motion/secondary_motion_module.gd",
	# UI, Audio & Sprite Mask Utility
	"res://addons/pixel_forge/ui/pixel_ui_module.gd",
	"res://addons/pixel_forge/audio/spatial_audio_module.gd",
	"res://addons/pixel_forge/tools/sprite_gen_module.gd",
	# Gameplay Ability System (GAS) & Combat 2D
	"res://addons/pixel_forge/gameplay/gameplay_core_module.gd",
	"res://addons/pixel_forge/gameplay/gameplay_effects_module.gd",
	"res://addons/pixel_forge/gameplay/gameplay_abilities_module.gd",
	"res://addons/pixel_forge/gameplay/gameplay_targeting_module.gd",
	"res://addons/pixel_forge/gameplay/gameplay_cues_module.gd",
	"res://addons/pixel_forge/combat/combat_framework_module.gd",
]

var modules: Array[PFSubPlugin] = []
var _by_id: Dictionary = {}


func build_catalog() -> void:
	modules.clear()
	_by_id.clear()

	for path in IMPLEMENTED_MODULE_PATHS:
		if not FileAccess.file_exists(path):
			continue
		var scr: Script = load(path) as Script
		if scr == null:
			continue
		var inst: Variant = scr.new()
		if inst is PFSubPlugin:
			var mod: PFSubPlugin = inst as PFSubPlugin
			mod.enabled = _read_enabled_setting(mod.module_id, true)
			modules.append(mod)
			_by_id[mod.module_id] = mod


func get_module(module_id: String) -> PFSubPlugin:
	return _by_id.get(module_id, null) as PFSubPlugin


func get_implemented_modules() -> Array[PFSubPlugin]:
	var out: Array[PFSubPlugin] = []
	for m in modules:
		if m.status == "implemented":
			out.append(m)
	return out


func get_enabled_modules() -> Array[PFSubPlugin]:
	var out: Array[PFSubPlugin] = []
	for m in modules:
		if m.status == "implemented" and m.enabled:
			out.append(m)
	return out


func register_all_enabled(host: EditorPlugin) -> void:
	for m in modules:
		if m.status == "implemented" and m.enabled:
			m.register_types(host)


func unregister_all(host: EditorPlugin) -> void:
	for m in modules:
		if m.status == "implemented":
			m.unregister_types(host)


func set_module_enabled(module_id: String, enabled_val: bool, host: EditorPlugin = null) -> void:
	var m: PFSubPlugin = get_module(module_id)
	if m == null or m.status != "implemented":
		return
	m.enabled = enabled_val
	ProjectSettings.set_setting(SETTINGS_PREFIX + module_id, enabled_val)
	if Engine.is_editor_hint():
		ProjectSettings.save()
	if host != null:
		if enabled_val:
			m.register_types(host)
		else:
			m.unregister_types(host)


func _read_enabled_setting(module_id: String, default_val: bool) -> bool:
	var key := SETTINGS_PREFIX + module_id
	if ProjectSettings.has_setting(key):
		return bool(ProjectSettings.get_setting(key))
	return default_val
