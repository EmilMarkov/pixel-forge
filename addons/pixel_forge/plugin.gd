@tool
extends EditorPlugin
## Pixel Forge — минимальный плагин регистрации runtime-модулей фреймворка (v2.0 AI-First Template).
## Не добавляет доков/студийных редакторов: всю разработку ведёт ИИ через код и ресурсы,
## а визуальный контроль мира и локаций обеспечивает отдельный плагин `pixel_forge_world`.

const REGISTRY_SCRIPT := preload("res://addons/pixel_forge/core/pf_registry.gd")

var _registry: PFRegistry = null


func _enter_tree() -> void:
	_registry = REGISTRY_SCRIPT.new()
	_registry.build_catalog()
	_registry.register_all_enabled(self)


func _exit_tree() -> void:
	if _registry != null:
		_registry.unregister_all(self)
		_registry = null
