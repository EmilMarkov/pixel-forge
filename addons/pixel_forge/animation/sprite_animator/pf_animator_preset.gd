@tool
class_name PFAnimatorPreset
extends PFPreset
## Пресет настроек расширенного аниматора спрайтов (кривая переходов, время смешивания, Onion Skin).

@export_range(0.0, 0.5, 0.02) var default_transition_sec: float = 0.12
@export_enum("linear", "ease_in", "ease_out", "ease_in_out", "snappy_overshoot", "stepped") var default_ease_curve: String = "ease_in_out"
@export var onion_skin_enabled: bool = false
@export_range(1, 3, 1) var onion_prev_count: int = 2
@export_range(0, 3, 1) var onion_next_count: int = 1


func apply_to(target: Node) -> void:
	if target is PFLayeredAnimator2D:
		var anim: PFLayeredAnimator2D = target as PFLayeredAnimator2D
		anim.default_transition_sec = default_transition_sec
		anim.default_ease_curve = default_ease_curve
		anim.onion_skin_enabled = onion_skin_enabled
		anim.onion_prev_count = onion_prev_count
		anim.onion_next_count = onion_next_count
		anim.queue_redraw()


func to_dict() -> Dictionary:
	var d: Dictionary = super.to_dict()
	d["default_transition_sec"] = default_transition_sec
	d["default_ease_curve"] = default_ease_curve
	d["onion_skin_enabled"] = onion_skin_enabled
	return d


static func builtin(id: String) -> PFAnimatorPreset:
	var p := PFAnimatorPreset.new()
	p.module_id = "sprite_animator"
	p.preset_id = id
	match id:
		"action_hero":
			p.display_name = "Экшн-герой (хлёсткий overshoot)"
			p.description = "Быстрые переходы (0.08с) с кривой snappy_overshoot для отзывчивых ударов и комбо."
			p.default_transition_sec = 0.08
			p.default_ease_curve = "snappy_overshoot"
			p.onion_skin_enabled = false
			p.onion_prev_count = 2
			p.onion_next_count = 1
		"pixel_boss":
			p.display_name = "Тяжёлый босс (весомый ease_in)"
			p.description = "Плавный массивный замах (0.20с, ease_in) для крупных боссов."
			p.default_transition_sec = 0.20
			p.default_ease_curve = "ease_in"
			p.onion_skin_enabled = false
			p.onion_prev_count = 2
			p.onion_next_count = 1
		"stealth_ninja":
			p.display_name = "Скрытный ниндзя (ступенчатый + Onion Skin)"
			p.description = "Мгновенная 1-кадровая смена поз (stepped) и визуальный контроль Onion Skin."
			p.default_transition_sec = 0.04
			p.default_ease_curve = "stepped"
			p.onion_skin_enabled = true
			p.onion_prev_count = 2
			p.onion_next_count = 2
		"npc_idle_loop":
			p.display_name = "Спокойный NPC (мягкий ease_in_out)"
			p.description = "Мягкое перетекание трансформаций при смене спокойных состояний."
			p.default_transition_sec = 0.16
			p.default_ease_curve = "ease_in_out"
			p.onion_skin_enabled = false
			p.onion_prev_count = 1
			p.onion_next_count = 1
		_:
			p.display_name = "Свободный аниматор"
	return p
