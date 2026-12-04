@tool
class_name PFStudioPreviewProvider
extends RefCounted
## Опциональный провайдер пресетов предпросмотра для Pixel Forge Studio (v1.0.2, §§5-8).
##
## Позволяет конкретному игровому проекту (например, showcase-проекту) подключать
## собственные пресеты предпросмотра и загрузчики художественных частей скина
## БЕЗ каких-либо жёстких ссылок из `addons/pixel_forge_studio/` на `res://game/`!
##
## В чистом проекте без провайдеров Studio работает на 100% универсально
## с любыми персонажами сцены и ресурсами проекта.


func get_provider_id() -> String:
	return ""


## Возвращает массив описателей пресетов:
## [{ "id": String, "label": String, "provider_id": String }]
func get_preset_entries() -> Array[Dictionary]:
	return []


## Строит словарь контекста предпросмотра (формата PFStudioActorContextResolver)
## для выбранного preset_id. Возвращает {} если пресет не принадлежит провайдеру.
func build_preset_context(_preset_id: String) -> Dictionary:
	return {}


## Опционально привязывает художественные части тела (Angle Atlas / Hybrid Parts)
## к изолированному `PreviewSkin` в песочнице, если у `PFRigProfile` ещё нет `part_configs`.
## Возвращает количество привязанных частей (0 если не применимо).
func apply_custom_skin_parts(_skin_node: Node2D, _actor_ctx: Dictionary) -> int:
	return 0
