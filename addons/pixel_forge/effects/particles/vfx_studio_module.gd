@tool
class_name PFVfxStudioModule
extends PFSubPlugin
## Независимый модуль 3.1: Pixel VFX Studio.

const BASE_DIR := "res://addons/pixel_forge/effects/particles/"


func _init() -> void:
	module_id = "vfx_studio"
	display_name = "3.1 Pixel VFX Studio"
	category = "Effects"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "Пиксельные вспышки, искры с отскоком, огонь, дым, магия, ударные волны с преломлением, растворение и таймлайн-композитор."
	node_types = [
		{"name": "PFVfxEmitter2D", "base": "Node2D", "script": BASE_DIR + "pf_vfx_emitter_2d.gd", "icon": "GPUParticles2D"},
		{"name": "PFShockwave2D", "base": "Node2D", "script": BASE_DIR + "pf_shockwave_2d.gd", "icon": "CollisionShape2D"},
		{"name": "PFDissolveController", "base": "Node", "script": BASE_DIR + "pf_dissolve_controller.gd", "icon": "ShaderMaterial"},
		{"name": "PFVfxTimeline", "base": "Node2D", "script": BASE_DIR + "pf_vfx_timeline.gd", "icon": "AnimationPlayer"},
	]
	preset_ids = [
		"hit_sparks",
		"resonance_burst",
		"arcane_sigil",
		"torch_fire",
		"chimney_smoke",
		"footstep_dust",
		"ember_dissolve",
		"bell_shockwave",
	]


func create_preset(id: String) -> PFPreset:
	return PFVfxPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFVfxEmitter2D or target is PFShockwave2D or target is PFVfxTimeline
