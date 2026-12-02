@tool
class_name PFSpatialAudioModule
extends PFSubPlugin
## Независимый модуль Д11: Spatial Audio 2D.

const BASE_DIR := "res://addons/pixel_forge/audio/"


func _init() -> void:
	module_id = "spatial_audio"
	display_name = "Spatial Audio 2D"
	category = "Audio"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "2D-акустические зоны (эхо, реверберация, low-pass) и пространственные источники звука с окклюзией за стенами."
	node_types = [
		{"name": "PFAcousticZone2D", "base": "Node2D", "script": BASE_DIR + "pf_acoustic_zone_2d.gd", "icon": "AudioStreamPlayer2D"},
		{"name": "PFOccludedAudio2D", "base": "Node2D", "script": BASE_DIR + "pf_occluded_audio_2d.gd", "icon": "AudioListener2D"},
	]
	preset_ids = ["cathedral_reverb", "open_harbor", "stone_corridor", "underwater_muffled"]


func create_preset(id: String) -> PFPreset:
	return PFAudioPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFAcousticZone2D
