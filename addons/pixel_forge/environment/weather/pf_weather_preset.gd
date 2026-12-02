@tool
class_name PFWeatherPreset
extends PFPreset
## Пресеты для 4.1 Dynamic Weather System (PFWeatherController2D).

@export_range(0.0, 1.0, 0.05) var rain_intensity: float = 0.0
@export_range(0.0, 1.0, 0.05) var snow_intensity: float = 0.0
@export_range(-120.0, 120.0, 2.0) var wind_strength: float = 14.0
@export_range(0.0, 90.0, 2.0) var wind_gust_strength: float = 12.0
@export_range(0.0, 1.0, 0.05) var storm_intensity: float = 0.0
@export_range(0.0, 1.0, 0.05) var target_wetness: float = 0.0
@export var rain_color: Color = Color("#9cc4e8")
@export var snow_color: Color = Color("#e8f4ff")
@export var lightning_color: Color = Color("#d8eeff")
@export var puddle_tint: Color = Color("#182b44")


func apply_to(target: Node) -> void:
	if target is PFWeatherController2D:
		var wc: PFWeatherController2D = target as PFWeatherController2D
		wc.apply_weather_values(
			rain_intensity,
			snow_intensity,
			wind_strength,
			wind_gust_strength,
			storm_intensity,
			target_wetness,
			rain_color,
			snow_color,
			lightning_color,
			puddle_tint
		)


static func builtin(id: String) -> PFWeatherPreset:
	var p := PFWeatherPreset.new()
	p.preset_id = id
	p.module_id = "weather"
	match id:
		"clear_night":
			p.display_name = "Clear Calm Night"
			p.description = "Ясная ночь без осадков, лёгкий бриз и подсыхающие поверхности."
			p.rain_intensity = 0.0
			p.snow_intensity = 0.0
			p.wind_strength = 10.0
			p.wind_gust_strength = 8.0
			p.storm_intensity = 0.0
			p.target_wetness = 0.12
		"drizzle_mist":
			p.display_name = "Harbor Drizzle"
			p.description = "Тонкий косой дождь у причала, плавное намокание камня и первые круги на лужах."
			p.rain_intensity = 0.36
			p.snow_intensity = 0.0
			p.wind_strength = 22.0
			p.wind_gust_strength = 16.0
			p.storm_intensity = 0.0
			p.target_wetness = 0.58
			p.rain_color = Color("#8eb8de")
		"harbor_rain":
			p.display_name = "Coastal Rain"
			p.description = "Уверенный прибрежный дождь с порывами ветра, брызгами о камень и глубокими лужами."
			p.rain_intensity = 0.68
			p.snow_intensity = 0.0
			p.wind_strength = 38.0
			p.wind_gust_strength = 26.0
			p.storm_intensity = 0.15
			p.target_wetness = 0.85
			p.rain_color = Color("#9cc8ee")
		"thunderstorm":
			p.display_name = "Cathedral Thunderstorm"
			p.description = "Ливень, сильные порывы ветра, ветвящиеся пиксельные молнии, гром и блестящие лужи."
			p.rain_intensity = 0.96
			p.snow_intensity = 0.0
			p.wind_strength = 64.0
			p.wind_gust_strength = 48.0
			p.storm_intensity = 0.92
			p.target_wetness = 1.0
			p.rain_color = Color("#b2d8f8")
			p.lightning_color = Color("#dcf0ff")
		"gentle_snow":
			p.display_name = "Quiet Snowfall"
			p.description = "Неторопливый пиксельный снегопад с мягким покачиванием снежинок."
			p.rain_intensity = 0.0
			p.snow_intensity = 0.55
			p.wind_strength = 14.0
			p.wind_gust_strength = 10.0
			p.storm_intensity = 0.0
			p.target_wetness = 0.25
			p.snow_color = Color("#e8f4ff")
		_:
			p.display_name = "Winter Blizzard"
			p.description = "Колючая метель с быстрыми диагональными снежными штрихами и порывами ветра."
			p.rain_intensity = 0.0
			p.snow_intensity = 0.95
			p.wind_strength = 72.0
			p.wind_gust_strength = 42.0
			p.storm_intensity = 0.25
			p.target_wetness = 0.40
			p.snow_color = Color("#dcecff")
	return p
