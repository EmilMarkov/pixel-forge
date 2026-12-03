@tool
class_name PFStudioCanvasToolbar
extends HBoxContainer
## Контекстная панель инструментов Pixel Forge в штатном 2D Editor (`CONTAINER_CANVAS_EDITOR_MENU`, §§23, 26).
##
## Появляется ТОЛЬКО при выборе совместимого узла/персонажа Pixel Forge и скрывается на обычных узлах Godot!

signal tool_mode_changed(mode: String)
signal overlay_flags_changed(flags: Dictionary)
signal snap_toggled(enabled: bool)

const MODES: Array[Array] = [
	["select", "tool.select", "select", "Standard Godot 2D selection (pass-through)"],
	["bones", "tool.bones", "bones", "Bone Editing: select and drag skeleton joints (Esc cancels)"],
	["ik", "tool.ik", "ik", "IK Editing: drag IK targets with reachability visualization"],
	["sockets", "tool.sockets", "sockets", "Socket Editing: select and drag weapon/item sockets (Esc cancels)"],
	["hitboxes", "tool.hitboxes", "hitboxes", "Hitbox Editing: move/resize attack hitbox shapes"],
	["hurtboxes", "tool.hurtboxes", "hurtboxes", "Hurtbox Editing: move/resize actor hurtbox shapes"],
]

var active_mode: String = "select"
var snap_enabled: bool = true
var overlay_flags: Dictionary = {
	"bones": true,
	"ik": true,
	"sockets": true,
	"contacts": true,
	"hitboxes": true,
	"hurtboxes": true,
	"swept": false,
	"labels": true,
}

var _btn_group: ButtonGroup = ButtonGroup.new()
var _mode_buttons: Dictionary = {} # mode_id -> Button
var _overlays_menu_btn: MenuButton = null
var _snap_btn: Button = null


func _init() -> void:
	name = "PFCanvasToolbar"
	add_theme_constant_override("separation", 2)
	visible = false
	_build_ui()


func _build_ui() -> void:
	var sep := VSeparator.new()
	add_child(sep)

	for spec in MODES:
		var mid: String = String(spec[0])
		var l10n_k: String = String(spec[1])
		var icon_k: String = String(spec[2])
		var tip: String = String(spec[3])
		var b := Button.new()
		b.flat = true
		b.toggle_mode = true
		b.button_group = _btn_group
		b.text = PFStudioL10n.tr_key(l10n_k, mid.capitalize())
		b.tooltip_text = tip
		b.icon = PFStudioEditorStyle.get_pf_icon(icon_k, b)
		if mid == active_mode:
			b.button_pressed = true
		b.pressed.connect(func() -> void: set_active_mode(mid, true))
		add_child(b)
		_mode_buttons[mid] = b

	var sep2 := VSeparator.new()
	add_child(sep2)

	_snap_btn = Button.new()
	_snap_btn.flat = true
	_snap_btn.toggle_mode = true
	_snap_btn.button_pressed = snap_enabled
	_snap_btn.text = "1px"
	_snap_btn.tooltip_text = "Snap 2D handles to pixel grid"
	_snap_btn.toggled.connect(func(on: bool) -> void:
		snap_enabled = on
		snap_toggled.emit(on)
	)
	add_child(_snap_btn)

	_overlays_menu_btn = MenuButton.new()
	_overlays_menu_btn.flat = true
	_overlays_menu_btn.text = PFStudioL10n.tr_key("tool.overlays", "Overlays")
	_overlays_menu_btn.tooltip_text = "Toggle Pixel Forge 2D Viewport Overlays"
	var pop: PopupMenu = _overlays_menu_btn.get_popup()
	pop.hide_on_checkable_item_selection = false
	var overlay_items := [
		["bones", "Bones"],
		["ik", "IK Targets & Reach"],
		["sockets", "Sockets (Logical & Visual)"],
		["contacts", "Foot Contacts"],
		["hitboxes", "Hitboxes"],
		["hurtboxes", "Hurtboxes"],
		["swept", "Swept Geometry"],
		["labels", "Debug Labels"],
	]
	for i in overlay_items.size():
		var ok: String = String(overlay_items[i][0])
		pop.add_check_item(String(overlay_items[i][1]), i)
		pop.set_item_checked(i, bool(overlay_flags.get(ok, false)))
		pop.set_item_metadata(i, ok)
	pop.id_pressed.connect(func(id: int) -> void:
		var idx: int = pop.get_item_index(id)
		var key: String = String(pop.get_item_metadata(idx))
		var next_v: bool = not pop.is_item_checked(idx)
		pop.set_item_checked(idx, next_v)
		overlay_flags[key] = next_v
		overlay_flags_changed.emit(overlay_flags.duplicate())
	)
	add_child(_overlays_menu_btn)


func set_active_mode(mode: String, emit_sig: bool = false) -> void:
	if not _mode_buttons.has(mode):
		mode = "select"
	active_mode = mode
	var b: Button = _mode_buttons[mode] as Button
	if b != null and not b.button_pressed:
		b.button_pressed = true
	if emit_sig:
		tool_mode_changed.emit(active_mode)


func set_contextual_visibility(actor_ctx: Dictionary) -> void:
	var valid: bool = bool(actor_ctx.get("valid", false))
	visible = valid
	if not valid:
		if active_mode != "select":
			set_active_mode("select", true)
		return
	var has_skel: bool = actor_ctx.get("skeleton", null) != null
	var has_combat: bool = actor_ctx.get("combat_component", null) != null or actor_ctx.get("ability_system", null) != null
	var has_hurt: bool = not (actor_ctx.get("hurtboxes", []) as Array).is_empty()
	(_mode_buttons["bones"] as Button).visible = has_skel
	(_mode_buttons["ik"] as Button).visible = has_skel
	(_mode_buttons["sockets"] as Button).visible = has_skel
	(_mode_buttons["hitboxes"] as Button).visible = has_combat or has_skel
	(_mode_buttons["hurtboxes"] as Button).visible = has_hurt
