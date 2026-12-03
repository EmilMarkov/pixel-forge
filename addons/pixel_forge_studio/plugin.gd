@tool
extends EditorPlugin
## Pixel Forge Studio v1.0 — Главный EditorPlugin (Main Screen Tab "Studio", §§10-11, 82).
##
## Гарантии жизненного цикла:
## - Создаёт Main Screen один раз при активации и переиспользует при переключениях 2D/Script/Studio;
## - Приостанавливает скрытые Preview при переходе в 2D/Script;
## - При _exit_tree() полностью освобождает UI, отключает сигналы, очищает команды/реестры
##   и безопасно восстанавливает EditorFeatureProfile, если он был применён Studio и не изменялся пользователем!

const MAIN_SCREEN_SCENE_PATH := "res://addons/pixel_forge_studio/shell/studio_main_screen.tscn"

var _ctx: PFStudioContext = null
var _main_screen: PFStudioMainScreen = null
var _studio_icon: Texture2D = null


func _enter_tree() -> void:
	_ctx = PFStudioContext.new()
	_ctx.initialize(self)

	var scene: PackedScene = load(MAIN_SCREEN_SCENE_PATH) as PackedScene
	if scene == null:
		push_error("Pixel Forge Studio: Failed to load %s" % MAIN_SCREEN_SCENE_PATH)
		return
	_main_screen = scene.instantiate() as PFStudioMainScreen
	var main_vp: Control = get_editor_interface().get_editor_main_screen()
	if main_vp != null:
		main_vp.add_child(_main_screen)
	_main_screen.setup_studio(_ctx)
	_make_visible(false)

	if not scene_changed.is_connected(_on_editor_scene_changed):
		scene_changed.connect(_on_editor_scene_changed)


func _exit_tree() -> void:
	if scene_changed.is_connected(_on_editor_scene_changed):
		scene_changed.disconnect(_on_editor_scene_changed)
	if _ctx != null:
		_ctx.feature_profiles.on_studio_disabled()
		_ctx.shutdown()
		_ctx = null
	if _main_screen != null and is_instance_valid(_main_screen):
		_main_screen.queue_free()
	_main_screen = null
	_studio_icon = null


func _has_main_screen() -> bool:
	return true


func _get_plugin_name() -> String:
	return "Studio"


func _get_plugin_icon() -> Texture2D:
	if _studio_icon == null:
		_studio_icon = _build_studio_icon()
	return _studio_icon


func _make_visible(visible_state: bool) -> void:
	if _main_screen != null and is_instance_valid(_main_screen):
		_main_screen.set_studio_visible(visible_state)
		if visible_state and _ctx != null:
			_ctx.document_manager.check_external_changes()


func _apply_changes() -> void:
	if _ctx != null:
		_ctx.save_session()


func _on_editor_scene_changed(scene_root: Node) -> void:
	if _ctx == null:
		return
	_ctx.diagnostics_bus.record_event(
		PFStudioDiagnosticsBus.SOURCE_STATIC_EDITOR, "StudioCore", "editor.scene_changed",
		scene_root.name if scene_root != null else "<none>", 0, "info",
		scene_root.scene_file_path if scene_root != null else ""
	)


func get_studio_context() -> PFStudioContext:
	return _ctx


func get_main_screen() -> PFStudioMainScreen:
	return _main_screen


static func _build_studio_icon() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var border := Color("#5bc0eb")
	var fill := Color("#23324a")
	var accent := Color("#e8a848")
	for y in range(2, 14):
		for x in range(2, 14):
			if x == 2 or x == 13 or y == 2 or y == 13:
				img.set_pixel(x, y, border)
			else:
				img.set_pixel(x, y, fill)
	for x in range(5, 11):
		img.set_pixel(x, 6, accent)
		img.set_pixel(x, 7, accent)
	for y in range(6, 12):
		img.set_pixel(5, y, accent)
		img.set_pixel(6, y, accent)
	return ImageTexture.create_from_image(img)
