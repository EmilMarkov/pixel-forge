@tool
class_name PFStudioTheme
extends RefCounted
## Локальные Theme Overrides и цветовые роли Pixel Forge Studio v1.0 (§§71-73).
## НИКОГДА не мутирует глобальную тему Godot Editor!

const COL_BG_DARK := Color("#161922")
const COL_BG_PANEL := Color("#1e222e")
const COL_BG_ELEVATED := Color("#262b3a")
const COL_BG_HEADER := Color("#1a1e29")
const COL_BORDER := Color("#333b4f")
const COL_BORDER_ACCENT := Color("#4ea8de")
const COL_ACCENT := Color("#5bc0eb")
const COL_TEXT := Color("#e4eaf5")
const COL_TEXT_MUTED := Color("#8f9cb5")

# Семантические роли цветов Timeline и Validation (§71 — всегда сопровождаются текстовыми метками/иконками!)
const ROLE_STARTUP := Color("#e8a848")   # Тёплый янтарный
const ROLE_ACTIVE := Color("#e05252")    # Красный (Active Hitbox)
const ROLE_RECOVERY := Color("#5582b8")  # Приглушённый синий
const ROLE_CANCEL := Color("#4ec98b")    # Зелёный (Cancel / Combo Window)
const ROLE_ANIMATION := Color("#4cc9f0") # Голубой (Animation)
const ROLE_VFX := Color("#a876f5")       # Фиолетовый (VFX / Cues)
const ROLE_EVENT := Color("#d8c27a")     # Нейтральный акцентный (Gameplay Events)
const ROLE_DEFENSE := Color("#6ec2a8")   # Бирюзовый (Parry / Armor / Invuln)
const ROLE_ERROR := Color("#f25c5c")
const ROLE_WARNING := Color("#ebb24c")
const ROLE_INFO := Color("#6cb4ee")
const ROLE_OK := Color("#57d48b")


static func make_panel_style(bg: Color = COL_BG_PANEL, border: Color = COL_BORDER, pad: int = 6, radius: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	return sb


static func make_toolbar_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_BG_HEADER
	sb.border_color = COL_BORDER
	sb.border_width_bottom = 1
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func make_active_tab_button_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#28344a")
	sb.border_color = COL_ACCENT
	sb.border_width_bottom = 2
	sb.border_width_top = 1
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func make_inactive_tab_button_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#1b1f2b")
	sb.border_color = COL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func build_studio_theme() -> Theme:
	var th := Theme.new()
	th.set_stylebox("panel", "PanelContainer", make_panel_style(COL_BG_PANEL, COL_BORDER, 6, 3))
	th.set_color("font_color", "Label", COL_TEXT)
	th.set_color("font_color", "Button", COL_TEXT)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_stylebox("normal", "Button", make_panel_style(COL_BG_ELEVATED, COL_BORDER, 5, 3))
	th.set_stylebox("hover", "Button", make_panel_style(Color("#30384c"), COL_BORDER_ACCENT, 5, 3))
	th.set_stylebox("pressed", "Button", make_panel_style(Color("#20293a"), COL_ACCENT, 5, 3))
	th.set_stylebox("normal", "LineEdit", make_panel_style(COL_BG_DARK, COL_BORDER, 4, 3))
	th.set_stylebox("focus", "LineEdit", make_panel_style(COL_BG_DARK, COL_ACCENT, 4, 3))
	th.set_stylebox("panel", "Tree", make_panel_style(COL_BG_DARK, COL_BORDER, 4, 3))
	th.set_stylebox("panel", "ItemList", make_panel_style(COL_BG_DARK, COL_BORDER, 4, 3))
	th.set_color("font_color", "Tree", COL_TEXT)
	th.set_color("font_color", "ItemList", COL_TEXT)
	return th


static func color_for_role(role: String) -> Color:
	match role:
		"startup": return ROLE_STARTUP
		"active", "hitbox": return ROLE_ACTIVE
		"recovery": return ROLE_RECOVERY
		"cancel", "combo": return ROLE_CANCEL
		"animation", "keyframe", "pose": return ROLE_ANIMATION
		"vfx", "cue": return ROLE_VFX
		"event": return ROLE_EVENT
		"defense", "parry", "armor", "contact": return ROLE_DEFENSE
		"error": return ROLE_ERROR
		"warning": return ROLE_WARNING
		"ok": return ROLE_OK
		_: return ROLE_INFO
