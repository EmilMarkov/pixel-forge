@tool
class_name PFWeatherModule
extends PFSubPlugin
## Независимый модуль 4.1: Dynamic Weather System.

const BASE_DIR := "res://addons/pixel_forge/environment/weather/"


func _init() -> void:
	module_id = "weather"
	display_name = "4.1 Dynamic Weather System"
	category = "Environment"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "Дождь, снег, ветер, грозы с пиксельными молниями, образование луж, намокание материалов PFMaterialSprite2D и плавная смена погоды."
	node_types = [
		{"name": "PFWeatherController2D", "base": "Node2D", "script": BASE_DIR + "pf_weather_controller_2d.gd", "icon": "GPUParticles2D"},
	]
	preset_ids = [
		"clear_night",
		"drizzle_mist",
		"harbor_rain",
		"thunderstorm",
		"gentle_snow",
		"blizzard",
	]


func create_preset(id: String) -> PFPreset:
	return PFWeatherPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFWeatherController2D
