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


## Возвращает чёткий нативный UI-шрифт редактора Godot (без размытого fallback-масштабирования).
static func get_ui_font(control: Control = null) -> Font:
	var th: Theme = get_editor_theme()
	if th != null:
		if th.has_font(&"main", &"EditorFonts"):
			return th.get_font(&"main", &"EditorFonts")
		if th.has_font(&"font", &"Label"):
			return th.get_font(&"font", &"Label")
	if control != null and control.has_theme_font(&"font", &"Label"):
		return control.get_theme_font(&"font", &"Label")
	return ThemeDB.fallback_font


## Рисует чёткий экранный бейдж-подпись с тёмной подложкой, цветным акцентом и защитой от обрезки у краёв.
static func draw_overlay_tag(
	canvas: CanvasItem,
	anchor_pos: Vector2,
	text: String,
	accent_col: Color,
	font_size: int = 0,
	clamp_bounds: Rect2 = Rect2()
) -> Rect2:
	if canvas == null or text == "":
		return Rect2()
	var ctrl: Control = canvas as Control
	var fnt: Font = get_ui_font(ctrl)
	if fnt == null:
		return Rect2()
	var fsz: int = font_size if font_size > 0 else px(11)
	var text_sz: Vector2 = fnt.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
	var pad_x: float = 6.0 * get_editor_scale()
	var pad_y: float = 3.0 * get_editor_scale()
	var accent_w: float = 2.5 * get_editor_scale()
	var box_sz := Vector2(text_sz.x + pad_x * 2.0 + accent_w, maxf(text_sz.y, float(fsz)) + pad_y * 2.0)
	var box_pos := Vector2(anchor_pos.x, anchor_pos.y - box_sz.y * 0.5)
	if clamp_bounds.size.x > 8.0 and clamp_bounds.size.y > 8.0:
		var m: float = 4.0
		box_pos.x = clampf(box_pos.x, clamp_bounds.position.x + m, maxf(clamp_bounds.position.x + m, clamp_bounds.end.x - box_sz.x - m))
		box_pos.y = clampf(box_pos.y, clamp_bounds.position.y + m, maxf(clamp_bounds.position.y + m, clamp_bounds.end.y - box_sz.y - m))
	var rect := Rect2(box_pos.round(), box_sz.round())
	canvas.draw_rect(rect, Color(0.07, 0.09, 0.13, 0.90), true)
	canvas.draw_rect(Rect2(rect.position, Vector2(accent_w, rect.size.y)), accent_col, true)
	canvas.draw_rect(rect, Color(accent_col.r, accent_col.g, accent_col.b, 0.55), false, 1.0)
	var text_col: Color = accent_col.lerp(Color.WHITE, 0.42)
	text_col.a = 1.0
	var baseline_y: float = rect.position.y + pad_y + fnt.get_ascent(fsz)
	canvas.draw_string(fnt, Vector2(rect.position.x + accent_w + pad_x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, text_col)
	return rect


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
