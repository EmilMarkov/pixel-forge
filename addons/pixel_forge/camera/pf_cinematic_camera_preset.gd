@tool
class_name PFCinematicCameraPreset
extends PFPreset
## Пресеты кинематографической камеры для Cinematic Camera 2D (PFCinematicCamera2D).

@export var follow_smooth: float = 8.0
@export var look_ahead_px: float = 24.0
@export var base_zoom: float = 1.0
@export var zoom_smooth: float = 5.5
@export var letterbox_height_px: float = 0.0
@export var deadzone_px: Vector2 = Vector2(10.0, 6.0)


func apply_to(target: Node) -> void:
	if target is PFCinematicCamera2D:
		var cam: PFCinematicCamera2D = target as PFCinematicCamera2D
		cam.follow_smooth = follow_smooth
		cam.look_ahead_px = look_ahead_px
		cam.base_zoom = base_zoom
		cam.zoom_smooth = zoom_smooth
		cam.set_letterbox(letterbox_height_px, 0.35)
		cam.deadzone_px = deadzone_px


static func builtin(id: String) -> PFCinematicCameraPreset:
	var p := PFCinematicCameraPreset.new()
	p.preset_id = id
	p.module_id = "cinematic_cam"
	match id:
		"action_tight":
			p.display_name = "Action Platformer (Tight)"
			p.description = "Отзывчивое сопровождение с упреждением взгляда и минимальной мёртвой зоной."
			p.follow_smooth = 10.5
			p.look_ahead_px = 26.0
			p.base_zoom = 1.0
			p.zoom_smooth = 6.5
			p.letterbox_height_px = 0.0
			p.deadzone_px = Vector2(6.0, 4.0)
		"boss_arena":
			p.display_name = "Boss Arena Framing"
			p.description = "Плавная тяжеловесная камера с фокусировкой на паре герой+босс и лёгкими кино-полосами."
			p.follow_smooth = 6.2
			p.look_ahead_px = 14.0
			p.base_zoom = 1.05
			p.zoom_smooth = 4.2
			p.letterbox_height_px = 12.0
			p.deadzone_px = Vector2(14.0, 10.0)
		"cutscene_closeup":
			p.display_name = "Cutscene Close-Up"
			p.description = "Кинематографический наезд с глубокими 24px letterbox-полосами и мягким зумом."
			p.follow_smooth = 4.2
			p.look_ahead_px = 0.0
			p.base_zoom = 1.25
			p.zoom_smooth = 3.5
			p.letterbox_height_px = 24.0
			p.deadzone_px = Vector2.ZERO
		_:
			p.display_name = "Exploration Glide"
			p.description = "Спокойная плавная камера исследования с мягким упреждением."
			p.follow_smooth = 7.2
			p.look_ahead_px = 24.0
			p.base_zoom = 1.0
			p.zoom_smooth = 5.0
			p.letterbox_height_px = 0.0
			p.deadzone_px = Vector2(12.0, 8.0)
	return p
