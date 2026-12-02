@tool
class_name PFPostPreset
extends PFPreset
## Пресет постобработки Pixel Forge (Bloom, цветокоррекция, Bayer-дизеринг, палитры, виньетка, искажения).

@export_group("Bloom & Distortion")
@export_range(0.0, 2.0, 0.02) var bloom_intensity: float = 0.32
@export_range(0.2, 1.0, 0.02) var bloom_threshold: float = 0.66
@export_range(1.0, 6.0, 0.5) var bloom_radius_px: float = 2.0
@export_range(0.0, 6.0, 0.25) var distortion_amount: float = 0.0
@export_range(0.5, 40.0, 0.5) var distortion_freq: float = 14.0
@export_range(0.0, 12.0, 0.2) var distortion_speed: float = 3.0
@export_range(0.0, 4.0, 0.5) var chromatic_px: float = 0.0

@export_group("Color Grading")
@export_range(-0.5, 0.5, 0.02) var brightness: float = 0.0
@export_range(0.4, 2.0, 0.02) var contrast: float = 1.04
@export_range(0.0, 2.0, 0.02) var saturation: float = 1.04
@export_range(0.4, 2.2, 0.02) var gamma: float = 1.0
@export var shadow_tint: Color = Color("#1a2447")
@export var highlight_tint: Color = Color("#ffe6bd")
@export_range(0.0, 0.6, 0.02) var split_tone_strength: float = 0.14

@export_group("Dither & Palette")
@export_range(0.0, 1.0, 0.02) var dither_strength: float = 0.14
@export_range(2.0, 64.0, 1.0) var color_levels: float = 24.0
@export var palette_enabled: bool = false
@export var palette_colors: PackedColorArray = PackedColorArray()

@export_group("Vignette & Audit")
@export_range(0.0, 1.0, 0.02) var vignette_strength: float = 0.26
@export_range(2.0, 10.0, 1.0) var vignette_steps: float = 5.0
@export var vignette_color: Color = Color(0.03, 0.04, 0.09, 1.0)
@export_range(0.0, 0.6, 0.02) var scanline_strength: float = 0.0
@export var grayscale_audit: bool = false


func apply_to(target: Node) -> void:
	if target is PFPostProcessLayer:
		var layer: PFPostProcessLayer = target as PFPostProcessLayer
		layer.bloom_intensity = bloom_intensity
		layer.bloom_threshold = bloom_threshold
		layer.bloom_radius_px = bloom_radius_px
		layer.distortion_amount = distortion_amount
		layer.distortion_freq = distortion_freq
		layer.distortion_speed = distortion_speed
		layer.chromatic_px = chromatic_px
		layer.brightness = brightness
		layer.contrast = contrast
		layer.saturation = saturation
		layer.gamma = gamma
		layer.shadow_tint = shadow_tint
		layer.highlight_tint = highlight_tint
		layer.split_tone_strength = split_tone_strength
		layer.dither_strength = dither_strength
		layer.color_levels = color_levels
		layer.palette_enabled = palette_enabled
		layer.palette_colors = palette_colors
		layer.vignette_strength = vignette_strength
		layer.vignette_steps = vignette_steps
		layer.vignette_color = vignette_color
		layer.scanline_strength = scanline_strength
		layer.grayscale_audit = grayscale_audit
		layer.rebuild_palette()
		layer.sync_params()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["bloom_intensity"] = bloom_intensity
	d["dither_strength"] = dither_strength
	d["palette_enabled"] = palette_enabled
	d["palette_count"] = palette_colors.size()
	d["vignette_strength"] = vignette_strength
	d["grayscale_audit"] = grayscale_audit
	return d


static func builtin(id: String) -> PFPostPreset:
	var p := PFPostPreset.new()
	p.module_id = "post_processing"
	p.preset_id = id
	match id:
		"industrial_night":
			p.display_name = "Индустриальная ночь (Pixel Bloom + Split)"
			p.description = "Сбалансированный стек: пиксельный Bloom факелов/рун, холодно-тёплый сплит-грейд, мягкий Bayer-дизеринг и ступенчатая виньетка."
			p.bloom_intensity = 0.34
			p.bloom_threshold = 0.64
			p.bloom_radius_px = 2.0
			p.brightness = 0.02
			p.contrast = 1.06
			p.saturation = 1.06
			p.gamma = 1.0
			p.shadow_tint = Color("#18254a")
			p.highlight_tint = Color("#ffdfab")
			p.split_tone_strength = 0.14
			p.dither_strength = 0.14
			p.color_levels = 24.0
			p.palette_enabled = false
			p.vignette_strength = 0.28
			p.vignette_steps = 5.0
			p.scanline_strength = 0.0
			p.grayscale_audit = false
		"gameboy_4color":
			p.display_name = "Портативная консоль (4 цвета + Bayer 4×4)"
			p.description = "Жёсткое квантование в классическую 4-цветную зелёную палитру с точным Bayer 4×4 дизерингом по пиксельной сетке."
			p.bloom_intensity = 0.0
			p.brightness = 0.03
			p.contrast = 1.15
			p.saturation = 1.0
			p.gamma = 1.0
			p.split_tone_strength = 0.0
			p.dither_strength = 0.38
			p.color_levels = 4.0
			p.palette_enabled = true
			p.palette_colors = PackedColorArray([
				Color("#0f380f"),
				Color("#306230"),
				Color("#8bac0f"),
				Color("#9bbc0f"),
			])
			p.vignette_strength = 0.14
			p.vignette_steps = 4.0
			p.vignette_color = Color("#0f380f")
			p.grayscale_audit = false
		"blood_moon":
			p.display_name = "Кровавая луна (8-цветная готика)"
			p.description = "Ограниченная 8-цветная палитра индиго-багрового собора с пиксельным свечением и дизерингом."
			p.bloom_intensity = 0.38
			p.bloom_threshold = 0.60
			p.bloom_radius_px = 2.0
			p.brightness = 0.02
			p.contrast = 1.08
			p.saturation = 1.12
			p.split_tone_strength = 0.18
			p.shadow_tint = Color("#1c0d29")
			p.highlight_tint = Color("#ff9885")
			p.dither_strength = 0.26
			p.color_levels = 8.0
			p.palette_enabled = true
			p.palette_colors = PackedColorArray([
				Color("#09060e"),
				Color("#1c1026"),
				Color("#4a152c"),
				Color("#8a1e38"),
				Color("#c93b4b"),
				Color("#e87a5d"),
				Color("#f5c28b"),
				Color("#fff0d4"),
			])
			p.vignette_strength = 0.34
			p.vignette_steps = 5.0
			p.vignette_color = Color("#09060e")
			p.grayscale_audit = false
		"warm_amber":
			p.display_name = "Янтарная кузница (8 оттенков)"
			p.description = "Тёплая угольно-золотая палитра промышленного горна с выразительным Bloom."
			p.bloom_intensity = 0.34
			p.bloom_threshold = 0.62
			p.bloom_radius_px = 2.0
			p.brightness = 0.02
			p.contrast = 1.08
			p.saturation = 1.08
			p.split_tone_strength = 0.16
			p.shadow_tint = Color("#1f1210")
			p.highlight_tint = Color("#ffd37a")
			p.dither_strength = 0.22
			p.palette_enabled = true
			p.palette_colors = PackedColorArray([
				Color("#0d090a"),
				Color("#261714"),
				Color("#4f2a1d"),
				Color("#854524"),
				Color("#bd6b2d"),
				Color("#e69c45"),
				Color("#ffd37a"),
				Color("#fff4cf"),
			])
			p.vignette_strength = 0.30
			p.vignette_steps = 5.0
			p.vignette_color = Color("#0d090a")
			p.grayscale_audit = false
		"crt_clean":
			p.display_name = "Чистый CRT (Scanlines + Chroma)"
			p.description = "Аккуратные построчные scanlines по виртуальной сетке, 1px хроматический сдвиг и мягкое свечение."
			p.bloom_intensity = 0.30
			p.bloom_threshold = 0.65
			p.bloom_radius_px = 2.0
			p.chromatic_px = 1.0
			p.brightness = 0.03
			p.contrast = 1.08
			p.saturation = 1.06
			p.split_tone_strength = 0.10
			p.dither_strength = 0.08
			p.color_levels = 32.0
			p.palette_enabled = false
			p.vignette_strength = 0.34
			p.vignette_steps = 6.0
			p.scanline_strength = 0.18
			p.grayscale_audit = false
		"grayscale_audit":
			p.display_name = "Ч/Б аудит силуэтов (Value Hierarchy)"
			p.description = "Проверка читаемости силуэтов и световой иерархии без цвета (фон < мидграунд < герой/акценты)."
			p.bloom_intensity = 0.0
			p.distortion_amount = 0.0
			p.chromatic_px = 0.0
			p.brightness = 0.0
			p.contrast = 1.04
			p.saturation = 0.0
			p.split_tone_strength = 0.0
			p.dither_strength = 0.0
			p.color_levels = 64.0
			p.palette_enabled = false
			p.vignette_strength = 0.0
			p.scanline_strength = 0.0
			p.grayscale_audit = true
		_:
			p.display_name = "Пользовательская постобработка"
	return p
