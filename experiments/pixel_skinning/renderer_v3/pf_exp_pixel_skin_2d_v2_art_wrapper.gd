@tool
class_name PFExpPixelSkin2DV2ArtWrapper
extends PFExpPixelSkin2DV2
## Неинвазивная обёртка для Mira B (Experimental v2 Improved Artwork, §§41–42).
## Не изменяет ни одной строки `renderer_v2/` — исполняет 100% идентичный алгоритм `PFExpPixelSkin2DV2`,
## подставляя только каталог новых художественных текстур v3 (`mira_c_parts_v3_for_v2/`).

const V3_FOR_V2_DIR := "res://experiments/pixel_skinning/assets/mira_c_parts_v3_for_v2"

@export var custom_parts_dir: String = V3_FOR_V2_DIR


func _ready() -> void:
	super._ready()
	if custom_parts_dir != "":
		_rig = PFExpPartRigV2.get_or_load(custom_parts_dir)
		if _rig != null and _rig.palette_lut != null:
			if _comp_mat != null:
				_comp_mat.set_shader_parameter("u_palette_lut", _rig.palette_lut)
			for slot in _layers.keys():
				_set_both(String(slot), "u_palette_lut", _rig.palette_lut)
		if not manual_pipeline_mode:
			sync_and_redraw()
