@tool
class_name PFStudioEditorStyle
extends RefCounted
## Нативная визуальная интеграция с темой, иконками и масштабом редактора Godot 4.7 (§§54-59).
##
## Строгое правило: НЕ создаёт собственную глобальную тему и НЕ переопределяет цвета
## стандартных кнопок/панелей/полей ввода Godot — только семантические цвета для
## специализированных оверлеев (Hitbox, Hurtbox, Startup/Active/Recovery, IK, Sockets, Contacts)
## и доступ к нативным EditorIcons + EditorScale.

# Семантические цвета предметной области (§55)
const ROLE_STARTUP := Color("#e8a848")
const ROLE_ACTIVE := Color("#e05a5a")
const ROLE_RECOVERY := Color("#5488c7")
const ROLE_COMBO := Color("#9b7ae8")
const ROLE_CANCEL := Color("#4ec98b")
const ROLE_HITBOX := Color("#f05c5c")
const ROLE_HURTBOX := Color("#4ec98b")
const ROLE_DEFENSE := Color("#4cc9f0")
const ROLE_ARMOR := Color("#c095e4")
const ROLE_IK := Color("#48cae4")
const ROLE_BONE := Color("#7cc6fe")
const ROLE_SOCKET_LOGICAL := Color("#f0c850")
const ROLE_SOCKET_VISUAL := Color("#ff8a65")
const ROLE_CONTACT := Color("#4ec98b")
const ROLE_EVENT := Color("#f2c14e")
const ROLE_SELECTED := Color("#ffffff")
const ROLE_ERROR := Color("#ef6b73")
const ROLE_WARNING := Color("#e5b567")
const ROLE_OK := Color("#5ec98f")
const ROLE_MUTED := Color("#8c96a8")

static var _custom_icon_cache: Dictionary = {}


static func color_for_role(role: String) -> Color:
	match role:
		"startup": return ROLE_STARTUP
		"active", "hitbox": return ROLE_ACTIVE
		"recovery": return ROLE_RECOVERY
		"combo", "vfx": return ROLE_COMBO
		"cancel", "hurtbox", "ok": return ROLE_CANCEL
		"defense": return ROLE_DEFENSE
		"armor": return ROLE_ARMOR
		"animation", "ik": return ROLE_IK
		"event": return ROLE_EVENT
		"error": return ROLE_ERROR
		"warning": return ROLE_WARNING
		_: return get_theme_color(&"font_color", &"Editor", Color(0.85, 0.87, 0.90))


static func get_editor_scale() -> float:
	if Engine.is_editor_hint() and EditorInterface != null:
		return maxf(0.5, EditorInterface.get_editor_scale())
	return 1.0


static func px(logical_px: float) -> int:
	return int(roundf(logical_px * get_editor_scale()))


static func get_editor_theme() -> Theme:
	if Engine.is_editor_hint() and EditorInterface != null:
		return EditorInterface.get_editor_theme()
	return null


static func get_theme_color(color_name: StringName, theme_type: StringName = &"Editor", fallback: Color = Color(0.85, 0.87, 0.90)) -> Color:
	var th: Theme = get_editor_theme()
	if th != null and th.has_color(color_name, theme_type):
		return th.get_color(color_name, theme_type)
	return fallback


static func get_editor_icon(control: Control, icon_name: StringName) -> Texture2D:
	if control != null and control.has_theme_icon(icon_name, &"EditorIcons"):
		return control.get_theme_icon(icon_name, &"EditorIcons")
	var th: Theme = get_editor_theme()
	if th != null and th.has_icon(icon_name, &"EditorIcons"):
		return th.get_icon(icon_name, &"EditorIcons")
	return null


## Иконки для уникальных инструментов Pixel Forge (соответствуют 16x16 стилистике Godot, §57).
static func get_pf_icon(tool_id: String, fallback_control: Control = null) -> Texture2D:
	# Сначала предпочитаем нативные иконки Godot для общих концепций
	var godot_map := {
		"animation": &"AnimationPlayer",
		"gameplay": &"Node",
		"combat": &"Area2D",
		"select": &"ToolSelect",
		"play": &"MainPlay",
		"pause": &"Pause",
		"stop": &"Stop",
		"step": &"PlayStart",
		"loop": &"Loop",
		"fit": &"CenterView",
		"validate": &"StatusSuccess",
		"save": &"Save",
		"settings": &"Tools",
		"search": &"Search",
		"graph": &"GraphEdit",
		"timeline": &"KeyTrackPosition",
		"add": &"Add",
		"remove": &"Remove",
		"refresh": &"Reload",
		"inspector": &"Inspector",
	}
	if godot_map.has(tool_id):
		var native_ic: Texture2D = get_editor_icon(fallback_control, godot_map[tool_id] as StringName)
		if native_ic != null:
			return native_ic

	if _custom_icon_cache.has(tool_id):
		return _custom_icon_cache[tool_id] as Texture2D

	var tex: Texture2D = _generate_semantic_icon_16(tool_id)
	if tex != null:
		_custom_icon_cache[tool_id] = tex
		return tex
	return get_editor_icon(fallback_control, &"Node2D")


static func clear_icon_cache() -> void:
	_custom_icon_cache.clear()


static func _generate_semantic_icon_16(tool_id: String) -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var accent: Color = Color("#e0e0e0")
	match tool_id:
		"bones":
			accent = ROLE_BONE
			_draw_line_px(img, 3, 12, 8, 7, accent)
			_draw_line_px(img, 8, 7, 12, 3, accent)
			_draw_dot_px(img, 3, 12, 2, Color.WHITE)
			_draw_dot_px(img, 8, 7, 2, accent)
			_draw_dot_px(img, 12, 3, 2, Color.WHITE)
		"ik":
			accent = ROLE_IK
			_draw_line_px(img, 3, 3, 7, 8, accent)
			_draw_line_px(img, 7, 8, 12, 12, accent)
			_draw_rect_outline(img, 10, 10, 5, 5, ROLE_EVENT)
		"sockets":
			accent = ROLE_SOCKET_LOGICAL
			_draw_rect_outline(img, 4, 4, 8, 8, accent)
			_draw_line_px(img, 8, 1, 8, 4, accent)
			_draw_line_px(img, 8, 12, 8, 15, accent)
			_draw_line_px(img, 1, 8, 4, 8, accent)
			_draw_line_px(img, 12, 8, 15, 8, accent)
		"hitboxes":
			accent = ROLE_HITBOX
			_draw_rect_outline(img, 2, 3, 12, 10, accent)
			_draw_line_px(img, 4, 11, 11, 4, ROLE_EVENT)
		"hurtboxes":
			accent = ROLE_HURTBOX
			_draw_rect_outline(img, 3, 2, 10, 12, accent)
			_draw_dot_px(img, 8, 8, 2, accent)
		"ability":
			accent = ROLE_COMBO
			_draw_line_px(img, 9, 2, 5, 8, accent)
			_draw_line_px(img, 5, 8, 11, 8, accent)
			_draw_line_px(img, 11, 8, 7, 14, ROLE_EVENT)
		"effect":
			accent = ROLE_DEFENSE
			_draw_dot_px(img, 8, 9, 4, accent)
			_draw_dot_px(img, 8, 4, 2, Color.WHITE)
		"contact":
			accent = ROLE_CONTACT
			_draw_line_px(img, 2, 12, 14, 12, accent)
			_draw_dot_px(img, 8, 9, 3, ROLE_EVENT)
		"combat_tab":
			accent = ROLE_HITBOX
			_draw_line_px(img, 3, 13, 13, 3, accent)
			_draw_line_px(img, 2, 10, 6, 14, ROLE_EVENT)
			_draw_line_px(img, 10, 2, 13, 3, Color.WHITE)
		"gameplay_tab":
			accent = ROLE_COMBO
			_draw_rect_outline(img, 2, 2, 5, 5, accent)
			_draw_rect_outline(img, 9, 9, 5, 5, ROLE_DEFENSE)
			_draw_line_px(img, 7, 5, 9, 10, ROLE_EVENT)
		"animation_tab":
			accent = ROLE_IK
			_draw_dot_px(img, 8, 3, 2, Color.WHITE)
			_draw_line_px(img, 8, 5, 8, 10, accent)
			_draw_line_px(img, 4, 7, 12, 7, accent)
			_draw_line_px(img, 8, 10, 5, 14, accent)
			_draw_line_px(img, 8, 10, 11, 14, accent)
		_:
			return null
	return ImageTexture.create_from_image(img)


static func _draw_line_px(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var steps: int = maxi(1, maxi(absi(x1 - x0), absi(y1 - y0)))
	for i in steps + 1:
		var t: float = float(i) / float(steps)
		var x: int = clampi(int(roundf(lerpf(float(x0), float(x1), t))), 0, 15)
		var y: int = clampi(int(roundf(lerpf(float(y0), float(y1), t))), 0, 15)
		img.set_pixel(x, y, col)


static func _draw_dot_px(img: Image, cx: int, cy: int, r: int, col: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var x: int = cx + dx
				var y: int = cy + dy
				if x >= 0 and x < 16 and y >= 0 and y < 16:
					img.set_pixel(x, y, col)


static func _draw_rect_outline(img: Image, rx: int, ry: int, rw: int, rh: int, col: Color) -> void:
	for x in range(rx, mini(16, rx + rw)):
		if ry >= 0 and ry < 16:
			img.set_pixel(x, ry, col)
		if ry + rh - 1 >= 0 and ry + rh - 1 < 16:
			img.set_pixel(x, ry + rh - 1, col)
	for y in range(ry, mini(16, ry + rh)):
		if rx >= 0 and rx < 16:
			img.set_pixel(rx, y, col)
		if rx + rw - 1 >= 0 and rx + rw - 1 < 16:
			img.set_pixel(rx + rw - 1, y, col)
