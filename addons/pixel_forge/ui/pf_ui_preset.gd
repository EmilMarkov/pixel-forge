@tool
class_name PFUiPreset
extends PFPreset
## Пресеты оформления для Pixel UI Engine (PFAnimatedButton, PFTypewriterLabel, PFUiPanelTransition).

@export var bg_color: Color = Color(0.06, 0.08, 0.13, 0.88)
@export var hover_bg_color: Color = Color(0.11, 0.15, 0.24, 0.94)
@export var border_color: Color = Color("#6a7d94")
@export var accent_color: Color = Color("#7cf0e4")
@export var text_color: Color = Color("#e8eef6")
@export var shadow_color: Color = Color("#0b0d14")


func apply_to(target: Node) -> void:
	if target is PFAnimatedButton:
		var b: PFAnimatedButton = target as PFAnimatedButton
		b.normal_bg = bg_color
		b.hover_bg = hover_bg_color
		b.border_color = border_color
		b.accent_color = accent_color
		b.text_color = text_color
		b.apply_pixel_style()
	elif target is PFTypewriterLabel:
		var lb: PFTypewriterLabel = target as PFTypewriterLabel
		lb.panel_bg_color = bg_color
		lb.panel_border_color = accent_color
		lb.text_color = text_color
		lb.shadow_color = shadow_color
		lb.queue_redraw()


static func builtin(id: String) -> PFUiPreset:
	var p := PFUiPreset.new()
	p.preset_id = id
	p.module_id = "pixel_ui"
	match id:
		"jade_resonance":
			p.display_name = "Jade Resonance HUD"
			p.description = "Тёмно-сланцевый интерфейс с бирюзовой резонансной рамкой «Ниже звона»."
			p.bg_color = Color(0.05, 0.07, 0.12, 0.86)
			p.hover_bg_color = Color(0.09, 0.14, 0.21, 0.94)
			p.border_color = Color("#4a6678")
			p.accent_color = Color("#7cf0e4")
			p.text_color = Color("#eef5e8")
		"cathedral_brass":
			p.display_name = "Cathedral Forged Brass"
			p.description = "Индустриально-готический интерфейс с кованой латунной кромкой."
			p.bg_color = Color(0.08, 0.07, 0.10, 0.90)
			p.hover_bg_color = Color(0.16, 0.13, 0.16, 0.95)
			p.border_color = Color("#8f7245")
			p.accent_color = Color("#f0cc7a")
			p.text_color = Color("#f7ecd2")
		"blood_gothic":
			p.display_name = "Blood Moon Gothic"
			p.description = "Контрастная готическая рамка с багровым акцентом для боссов и угроз."
			p.bg_color = Color(0.08, 0.05, 0.08, 0.90)
			p.hover_bg_color = Color(0.18, 0.08, 0.12, 0.95)
			p.border_color = Color("#78323e")
			p.accent_color = Color("#eb5258")
			p.text_color = Color("#f5dfe0")
		_:
			p.display_name = "Clean Retro Pixel"
			p.description = "Лаконичная ретро-панель высокой читаемости."
			p.bg_color = Color(0.07, 0.09, 0.14, 0.88)
			p.hover_bg_color = Color(0.14, 0.18, 0.28, 0.94)
			p.border_color = Color("#6c7e96")
			p.accent_color = Color("#a8d8ff")
			p.text_color = Color("#ffffff")
	return p
