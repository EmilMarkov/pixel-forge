@tool
class_name PFRegistry
extends RefCounted
## Реестр независимых модулей Pixel Forge (Этап 1 — активные модули; Этапы 2–5 — дорожная карта).
## Позволяет независимо включать и отключать любой модуль с сохранением в ProjectSettings.

const SETTINGS_PREFIX := "pixel_forge/modules/"

const IMPLEMENTED_MODULE_PATHS := [
	"res://addons/pixel_forge/rendering/lighting/lighting_module.gd",
	"res://addons/pixel_forge/rendering/reflections/reflection_module.gd",
	"res://addons/pixel_forge/environment/atmosphere/atmosphere_module.gd",
	"res://addons/pixel_forge/rendering/post_processing/post_processing_module.gd",
	"res://addons/pixel_forge/rendering/materials/materials_module.gd",
	"res://addons/pixel_forge/rendering/shadows/pixel_shadow_module.gd",
	"res://addons/pixel_forge/camera/pixel_perfect_module.gd",
	"res://addons/pixel_forge/animation/skinning/skinning_module.gd",
	"res://addons/pixel_forge/animation/procedural/procedural_module.gd",
	"res://addons/pixel_forge/animation/inverse_kinematics/pixel_ik_module.gd",
	"res://addons/pixel_forge/animation/secondary_motion/secondary_motion_module.gd",
	"res://addons/pixel_forge/animation/sprite_animator/sprite_animator_module.gd",
	"res://addons/pixel_forge/animation/cloth/dynamic_cloth_module.gd",
	"res://addons/pixel_forge/game_feel/game_juice_module.gd",
]

var modules: Array[PFSubPlugin] = []
var _by_id: Dictionary = {}


func build_catalog() -> void:
	modules.clear()
	_by_id.clear()

	# 1. Активные модули Этапа 1 (загружаются динамически, если присутствуют на диске)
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

	# 2. Запланированные модули Этапов 4–5 (отображаются в Studio Dock согласно ROADMAP.md)
	var planned_specs: Array[Array] = [
		["vfx_studio", "3.1 Pixel VFX Studio", "Effects", 4, "Вспышки, искры, ударные волны, огонь, дым, растворение и таймлайн"],
		["trails_2d", "3.3 Advanced Trails 2D", "Effects", 4, "Afterimage, шлейфы, энергетические следы и пиксельное растворение"],
		["weather", "4.1 Dynamic Weather System", "Environment", 4, "Дождь, снег, ветер, грозы, молнии, образование луж и намокание"],
		["foliage", "4.2 Interactive Foliage", "Environment", 4, "Отклонение травы и цветов, качание деревьев и волны ветра"],
		["water_engine", "4.3 Pixel Water Engine", "Environment", 4, "Симуляция волн, брызги, пена, водопады, преломление и круги на воде"],
		["world_time", "4.4 Dynamic World Time", "Environment", 4, "Смена дня и ночи, градиенты неба, орбиты и автовключение фонарей"],
		["cinematic_cam", "Cinematic Camera 2D", "Camera", 5, "Инерция, зум, фокусировка и кинематографические переходы"],
		["parallax", "Advanced Parallax", "Camera", 5, "Многослойные фоны с псевдоглубиной и воздушной перспективой"],
		["decals", "Dynamic Decals", "Effects", 5, "Следы ног, грязь, ожоги и повреждения поверхностей"],
		["destruction", "Destruction 2D", "Effects", 5, "Разрушаемые декорации, осколки и процедурные частицы"],
		["smart_tilemap", "Smart TileMap", "Environment", 5, "Автодетализация тайлов, вариации и декоративные элементы"],
		["fluid_sim", "Pixel Fluid Simulation", "Effects", 5, "Стилизация жидкостей, дыма и газов в пиксельной сетке"],
		["pixel_ui", "Pixel UI Engine", "UI", 5, "Анимированный пиксельный интерфейс, переходы и эффекты текста"],
		["spatial_audio", "Spatial Audio 2D", "Audio", 5, "Эхо, приглушение за препятствиями и акустические зоны"],
		["sprite_gen", "Sprite Generator", "Tools", 5, "Вспомогательные текстуры, маски и цветовые вариации"],
	]
	for spec in planned_specs:
		var m := PFSubPlugin.new()
		m.module_id = String(spec[0])
		m.display_name = String(spec[1])
		m.category = String(spec[2])
		m.stage = int(spec[3])
		m.description = String(spec[4])
		m.status = "planned"
		m.enabled = false
		modules.append(m)
		_by_id[m.module_id] = m


func get_module(module_id: String) -> PFSubPlugin:
	return _by_id.get(module_id, null) as PFSubPlugin


func get_implemented_modules() -> Array[PFSubPlugin]:
	var out: Array[PFSubPlugin] = []
	for m in modules:
		if m.status == "implemented":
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
