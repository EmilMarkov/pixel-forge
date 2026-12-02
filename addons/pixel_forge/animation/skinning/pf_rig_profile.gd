@tool
class_name PFRigProfile
extends Resource
## Анатомический и визуальный профиль персонажа для Pixel Skinning System:
## Задаёт точные пропорции, палитры с 3-4 тонами на материал, тип головы, плаща и оружия.

@export var profile_id: String = "bell_tuner"
@export var display_name: String = "Настройщик колоколов"

@export_group("Canvas & Proportions (px)")
@export var canvas_size: Vector2i = Vector2i(96, 80)
@export var origin_px: Vector2 = Vector2(48.0, 74.0)
@export var pelvis_height: float = 21.5
@export var thigh_len: float = 10.5
@export var shin_len: float = 10.5
@export var ankle_up: float = 2.6
## Геометрия подошвы для настоящего Heel/Sole/Toe Pivot (смещения от лодыжки в px, глядя вправо)
@export var foot_heel_back_px: float = 2.0
@export var foot_toe_front_px: float = 4.2
@export var foot_sole_drop_px: float = 2.6
@export var upper_arm_len: float = 6.5
@export var forearm_len: float = 5.8
@export var shoulder_local: Vector2 = Vector2(0.4, 11.8)
@export var neck_local: Vector2 = Vector2(0.8, 13.5)

@export_group("Radii (px)")
@export var r_thigh: float = 2.0
@export var r_shin: float = 1.65
@export var r_boot: float = 1.8
@export var r_upper_arm: float = 1.65
@export var r_forearm: float = 1.4
@export var torso_half_top: float = 3.6
@export var torso_half_bot: float = 2.9

@export_group("Style & Equipment")
@export_enum("Bun Explorer", "Peaked Watchman", "Hooded Rogue", "Armored Sentinel") var head_style: int = 0
@export_enum("Tuning Fork", "Bell Mace", "Steel Blade", "None") var weapon_style: int = 0
@export var weapon_length: float = 21.0
@export var has_coat_tail: bool = true
@export var coat_tail_length: float = 14.0
@export var has_capelet: bool = true
@export var has_bracelet: bool = true

@export_group("Material Ramps (Dark -> Mid -> Light)")
@export var outline_color: Color = Color("#16121a")
@export var coat_dark: Color = Color("#36454e")
@export var coat_mid: Color = Color("#52656e")
@export var coat_light: Color = Color("#748a94")
@export var coat_far: Color = Color("#28333a")
@export var trim_color: Color = Color("#d9d4bd")
@export var cloth_dark: Color = Color("#4a312e")
@export var cloth_mid: Color = Color("#754d46")
@export var cloth_light: Color = Color("#94665c")
@export var leather_dark: Color = Color("#2e2019")
@export var leather_mid: Color = Color("#4f3829")
@export var leather_light: Color = Color("#75543e")
@export var skin_dark: Color = Color("#875c4a")
@export var skin_mid: Color = Color("#c99476")
@export var skin_light: Color = Color("#edd0b7")
@export var hair_dark: Color = Color("#1d161b")
@export var hair_mid: Color = Color("#34282f")
@export var hair_light: Color = Color("#594750")
@export var metal_dark: Color = Color("#7a5c32")
@export var metal_mid: Color = Color("#c19b54")
@export var metal_light: Color = Color("#f5dca0")
@export var accent_color: Color = Color("#6fc7be")
@export var smear_color: Color = Color("#f0c878")

@export_group("Optional Custom Sprite Parts & Angle Atlases")
@export var custom_head_fwd: Texture2D = null
@export var custom_head_up: Texture2D = null
@export var custom_head_down: Texture2D = null
@export var custom_weapon_tex: Texture2D = null
## Словарь slot_name -> PFSkinPartConfig (head, torso, weapon, upper_arm_near, boot_near и др.)
@export var part_configs: Dictionary = {}
## Цельный спрайт-перекрытие по умолчанию для режима FULL_FRAME_OVERRIDE (если не задан в PFPixelPose)
@export var full_frame_fallback_tex: Texture2D = null


static func builtin(id: String) -> PFRigProfile:
	var p := PFRigProfile.new()
	p.profile_id = id
	match id:
		"bell_tuner":
			p.display_name = "Настройщик колоколов (вощёный плащ и вилка)"
			p.pelvis_height = 22.3
			p.thigh_len = 10.5
			p.shin_len = 10.5
			p.ankle_up = 2.6
			p.foot_heel_back_px = 2.0
			p.foot_toe_front_px = 4.2
			p.foot_sole_drop_px = 2.6
			p.upper_arm_len = 6.5
			p.forearm_len = 5.8
			p.shoulder_local = Vector2(0.4, 11.8)
			p.neck_local = Vector2(0.8, 13.5)
			p.head_style = 0
			p.weapon_style = 0
			p.weapon_length = 21.0
			p.has_coat_tail = true
			p.coat_tail_length = 14.0
			p.has_capelet = true
			p.has_bracelet = true
		"cathedral_watchman":
			p.display_name = "Дозорный колокольни (тяжёлая шинель и колотушка)"
			p.pelvis_height = 24.0
			p.thigh_len = 11.2
			p.shin_len = 11.2
			p.ankle_up = 2.8
			p.foot_heel_back_px = 2.4
			p.foot_toe_front_px = 4.8
			p.foot_sole_drop_px = 2.8
			p.upper_arm_len = 7.2
			p.forearm_len = 6.5
			p.shoulder_local = Vector2(0.6, 13.2)
			p.neck_local = Vector2(0.8, 15.0)
			p.r_thigh = 2.3
			p.r_shin = 1.9
			p.r_boot = 2.1
			p.r_upper_arm = 2.0
			p.r_forearm = 1.7
			p.torso_half_top = 4.4
			p.torso_half_bot = 3.8
			p.head_style = 1
			p.weapon_style = 1
			p.weapon_length = 19.0
			p.has_coat_tail = true
			p.coat_tail_length = 17.0
			p.has_capelet = true
			p.has_bracelet = false
			p.coat_dark = Color("#283140")
			p.coat_mid = Color("#3e4c5e")
			p.coat_light = Color("#5b6d82")
			p.coat_far = Color("#1e2530")
			p.trim_color = Color("#b53d44")
			p.cloth_dark = Color("#30252b")
			p.cloth_mid = Color("#4d3940")
			p.cloth_light = Color("#6e5259")
			p.metal_dark = Color("#7a5c30")
			p.metal_mid = Color("#c8a052")
			p.metal_light = Color("#ffe5a6")
			p.accent_color = Color("#ffb866")
			p.smear_color = Color("#ffd580")
		"hollow_wanderer":
			p.display_name = "Скиталец в капюшоне (шарф и клинок)"
			p.pelvis_height = 21.0
			p.head_style = 2
			p.weapon_style = 2
			p.weapon_length = 20.0
			p.has_coat_tail = true
			p.coat_tail_length = 16.0
			p.has_capelet = true
			p.has_bracelet = false
			p.coat_dark = Color("#242038")
			p.coat_mid = Color("#3d3559")
			p.coat_light = Color("#5c5282")
			p.coat_far = Color("#191529")
			p.trim_color = Color("#c7384e")
			p.metal_dark = Color("#4b5873")
			p.metal_mid = Color("#8aa2cc")
			p.metal_light = Color("#e0eeff")
			p.accent_color = Color("#8ceee0")
			p.smear_color = Color("#b8e6ff")
		"iron_sentinel":
			p.display_name = "Железный страж (латы и большой меч)"
			p.pelvis_height = 22.5
			p.r_thigh = 2.2
			p.r_upper_arm = 1.9
			p.torso_half_top = 4.3
			p.head_style = 3
			p.weapon_style = 2
			p.weapon_length = 23.0
			p.has_coat_tail = true
			p.coat_tail_length = 15.0
			p.coat_dark = Color("#343c4d")
			p.coat_mid = Color("#5e6d85")
			p.coat_light = Color("#96abc7")
			p.coat_far = Color("#252b38")
			p.trim_color = Color("#e6be6a")
			p.metal_dark = Color("#4e5a70")
			p.metal_mid = Color("#9ab0d4")
			p.metal_light = Color("#ebf4ff")
			p.accent_color = Color("#7cf2dc")
			p.smear_color = Color("#ffe7a8")
	return p
