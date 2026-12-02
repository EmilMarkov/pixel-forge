@tool
class_name PFAcousticZone2D
extends Node2D
## Модуль Д11: Spatial Audio 2D — 2D-акустическая зона с эхом, реверберацией и срезом частот.
## Автоматически управляет шиной AudioServer "PF_Spatial" (AudioEffectReverb + AudioEffectLowPassFilter)
## при нахождении слушателя внутри zone_rect.

const SPATIAL_BUS_NAME := &"PF_Spatial"

@export_enum("custom", "cathedral_reverb", "open_harbor", "stone_corridor", "underwater_muffled") var preset_name: String = "cathedral_reverb":
	set(v):
		preset_name = v
		if v != "custom":
			PFAudioPreset.builtin(v).apply_to(self)

@export var zone_name: String = "BellHall"
@export var zone_rect: Rect2 = Rect2(0.0, 0.0, 720.0, 270.0):
	set(v):
		zone_rect = v
		queue_redraw()

@export var priority: int = 1
@export var enabled: bool = true

@export_group("Acoustics")
@export_range(0.0, 1.0, 0.05) var reverb_room_size: float = 0.86
@export_range(0.0, 1.0, 0.05) var reverb_wet: float = 0.42
@export_range(0.0, 1.0, 0.05) var reverb_damping: float = 0.36
@export_range(350.0, 18000.0, 50.0) var lowpass_cutoff_hz: float = 12500.0
@export_range(0.0, 0.6, 0.02) var echo_delay_sec: float = 0.18
@export_range(0.0, 0.7, 0.05) var echo_feedback: float = 0.30
@export var debug_color: Color = Color(0.55, 0.92, 0.72, 0.55)


static func ensure_spatial_bus() -> int:
	var idx: int = AudioServer.get_bus_index(SPATIAL_BUS_NAME)
	if idx >= 0:
		return idx
	idx = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, SPATIAL_BUS_NAME)
	AudioServer.set_bus_send(idx, &"Master")

	var rev := AudioEffectReverb.new()
	rev.room_size = 0.45
	rev.wet = 0.14
	rev.dry = 0.92
	rev.damping = 0.55
	AudioServer.add_bus_effect(idx, rev, 0)

	var lpf := AudioEffectLowPassFilter.new()
	lpf.cutoff_hz = 16500.0
	AudioServer.add_bus_effect(idx, lpf, 1)
	return idx


static func find_zone_at(tree: SceneTree, world_pos: Vector2) -> PFAcousticZone2D:
	if tree == null:
		return null
	var best: PFAcousticZone2D = null
	var best_prio: int = -999999
	for n in tree.get_nodes_in_group(&"pf_acoustic_zones"):
		if n is PFAcousticZone2D and is_instance_valid(n):
			var z: PFAcousticZone2D = n as PFAcousticZone2D
			if z.contains_world_point(world_pos) and z.priority >= best_prio:
				best_prio = z.priority
				best = z
	return best


func _ready() -> void:
	if not is_in_group(&"pf_acoustic_zones"):
		add_to_group(&"pf_acoustic_zones")
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFAudioPreset.builtin(preset_name).apply_to(self)
	if not Engine.is_editor_hint():
		ensure_spatial_bus()
	queue_redraw()


func contains_world_point(world_pos: Vector2) -> bool:
	if not enabled:
		return false
	return zone_rect.has_point(to_local(world_pos))


func apply_to_spatial_bus(occlusion_factor: float = 0.0) -> Dictionary:
	var eff_cutoff: float = lerpf(lowpass_cutoff_hz, 850.0, clampf(occlusion_factor, 0.0, 1.0))
	var eff_wet: float = clampf(reverb_wet * (1.0 - occlusion_factor * 0.35), 0.0, 0.9)
	if not Engine.is_editor_hint():
		var bus_idx: int = ensure_spatial_bus()
		if bus_idx >= 0 and AudioServer.get_bus_effect_count(bus_idx) >= 2:
			var rev: AudioEffectReverb = AudioServer.get_bus_effect(bus_idx, 0) as AudioEffectReverb
			var lpf: AudioEffectLowPassFilter = AudioServer.get_bus_effect(bus_idx, 1) as AudioEffectLowPassFilter
			if rev != null:
				rev.room_size = reverb_room_size
				rev.wet = eff_wet
				rev.damping = reverb_damping
			if lpf != null:
				lpf.cutoff_hz = eff_cutoff
	return {
		"zone_name": zone_name,
		"reverb_wet": eff_wet,
		"reverb_room_size": reverb_room_size,
		"cutoff_hz": eff_cutoff,
	}


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	draw_rect(zone_rect, Color(debug_color.r, debug_color.g, debug_color.b, 0.09), true)
	draw_rect(zone_rect, debug_color, false, 1.0)
