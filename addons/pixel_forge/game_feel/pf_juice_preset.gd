@tool
class_name PFJuicePreset
extends PFPreset
## Пресет отдачи Game Juice Engine (Shake, Hit Stop, Hit Flash, Recoil, SlowMo, Scale Punch).

@export_range(0.0, 1.0, 0.02) var shake_trauma: float = 0.45
@export_range(0.0, 24.0, 1.0) var shake_max_px: float = 6.0
@export_range(0.0, 0.35, 0.005) var hit_stop_sec: float = 0.055
@export_range(0.0, 0.5, 0.01) var hit_stop_scale: float = 0.04
@export var flash_color: Color = Color(1.0, 0.96, 0.90, 1.0)
@export_range(0.0, 0.4, 0.01) var flash_duration: float = 0.09
@export_range(0.0, 24.0, 1.0) var recoil_px: float = 5.0
@export_range(0.02, 0.4, 0.01) var recoil_duration: float = 0.14
@export var punch_scale_delta: Vector2 = Vector2(0.22, -0.18)
@export_range(0.05, 1.0, 0.05) var slowmo_scale: float = 1.0
@export_range(0.0, 1.5, 0.05) var slowmo_duration: float = 0.0


func apply_to(target: Node) -> void:
	if target is PFJuiceManager:
		var mgr: PFJuiceManager = target as PFJuiceManager
		mgr.default_shake_max_px = shake_max_px
		mgr.default_preset_id = preset_id


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["shake_trauma"] = shake_trauma
	d["shake_max_px"] = shake_max_px
	d["hit_stop_sec"] = hit_stop_sec
	d["hit_stop_scale"] = hit_stop_scale
	d["flash_color"] = "#" + flash_color.to_html(false)
	d["flash_duration"] = flash_duration
	d["recoil_px"] = recoil_px
	d["recoil_duration"] = recoil_duration
	d["punch_scale_delta"] = [punch_scale_delta.x, punch_scale_delta.y]
	d["slowmo_scale"] = slowmo_scale
	d["slowmo_duration"] = slowmo_duration
	return d


static func builtin(id: String) -> PFJuicePreset:
	var p := PFJuicePreset.new()
	p.module_id = "game_juice"
	p.preset_id = id
	match id:
		"light_hit":
			p.display_name = "Лёгкий удар"
			p.description = "Короткий укол без лишней тряски: быстрый hit-flash, лёгкий punch и 30мс стоп-кадр."
			p.shake_trauma = 0.28
			p.shake_max_px = 4.0
			p.hit_stop_sec = 0.032
			p.hit_stop_scale = 0.08
			p.flash_color = Color(1.0, 0.96, 0.90)
			p.flash_duration = 0.07
			p.recoil_px = 3.0
			p.recoil_duration = 0.11
			p.punch_scale_delta = Vector2(0.16, -0.14)
		"heavy_crit":
			p.display_name = "Тяжёлый крит"
			p.description = "Увесистый удар с глубоким hit-stop (65мс), сочным отскоком и золотой вспышкой."
			p.shake_trauma = 0.62
			p.shake_max_px = 7.0
			p.hit_stop_sec = 0.065
			p.hit_stop_scale = 0.03
			p.flash_color = Color("#fff4c4")
			p.flash_duration = 0.11
			p.recoil_px = 7.0
			p.recoil_duration = 0.16
			p.punch_scale_delta = Vector2(0.28, -0.22)
		"parry_clang":
			p.display_name = "Звон парирования"
			p.description = "Чёткая стоп-пауза 80мс, нефритово-золотая вспышка и резкий импульс кадра."
			p.shake_trauma = 0.55
			p.shake_max_px = 6.0
			p.hit_stop_sec = 0.080
			p.hit_stop_scale = 0.02
			p.flash_color = Color("#9ef7e8")
			p.flash_duration = 0.12
			p.recoil_px = 4.0
			p.recoil_duration = 0.12
			p.punch_scale_delta = Vector2(-0.18, 0.24)
		"boss_finisher":
			p.display_name = "Добивание босса (SlowMo)"
			p.description = "Эпичный финал: длинный hit-stop, мощная тряска и кинематографический slow-motion."
			p.shake_trauma = 0.92
			p.shake_max_px = 10.0
			p.hit_stop_sec = 0.11
			p.hit_stop_scale = 0.02
			p.flash_color = Color("#ff707a")
			p.flash_duration = 0.18
			p.recoil_px = 9.0
			p.recoil_duration = 0.22
			p.punch_scale_delta = Vector2(0.32, -0.24)
			p.slowmo_scale = 0.25
			p.slowmo_duration = 0.45
		"pickup_pop":
			p.display_name = "Подбор предмета"
			p.description = "Мягкий пружинящий отклик без тряски экрана для монет, талисманов и UI."
			p.shake_trauma = 0.0
			p.shake_max_px = 0.0
			p.hit_stop_sec = 0.0
			p.hit_stop_scale = 1.0
			p.flash_color = Color("#ffe89e")
			p.flash_duration = 0.10
			p.recoil_px = 0.0
			p.recoil_duration = 0.10
			p.punch_scale_delta = Vector2(0.24, 0.24)
		_:
			p.display_name = "Базовый импульс"
	return p
