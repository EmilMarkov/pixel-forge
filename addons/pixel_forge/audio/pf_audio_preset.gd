@tool
class_name PFAudioPreset
extends PFPreset
## Пресеты акустических пространств для Spatial Audio 2D (PFAcousticZone2D).

@export_range(0.0, 1.0, 0.05) var reverb_room_size: float = 0.72
@export_range(0.0, 1.0, 0.05) var reverb_wet: float = 0.36
@export_range(0.0, 1.0, 0.05) var reverb_damping: float = 0.42
@export_range(350.0, 18000.0, 50.0) var lowpass_cutoff_hz: float = 14000.0
@export_range(0.0, 0.6, 0.02) var echo_delay_sec: float = 0.14
@export_range(0.0, 0.7, 0.05) var echo_feedback: float = 0.25


func apply_to(target: Node) -> void:
	if target is PFAcousticZone2D:
		var az: PFAcousticZone2D = target as PFAcousticZone2D
		az.reverb_room_size = reverb_room_size
		az.reverb_wet = reverb_wet
		az.reverb_damping = reverb_damping
		az.lowpass_cutoff_hz = lowpass_cutoff_hz
		az.echo_delay_sec = echo_delay_sec
		az.echo_feedback = echo_feedback


static func builtin(id: String) -> PFAudioPreset:
	var p := PFAudioPreset.new()
	p.preset_id = id
	p.module_id = "spatial_audio"
	match id:
		"cathedral_reverb":
			p.display_name = "Cathedral Bell Hall Reverb"
			p.description = "Глубокое гулкое эхо высокого каменного свода с долгим хвостом реверберации."
			p.reverb_room_size = 0.88
			p.reverb_wet = 0.46
			p.reverb_damping = 0.34
			p.lowpass_cutoff_hz = 12500.0
			p.echo_delay_sec = 0.18
			p.echo_feedback = 0.32
		"open_harbor":
			p.display_name = "Open Night Harbor"
			p.description = "Открытое пространство причала: лёгкое отражение от воды и чистые высокие частоты."
			p.reverb_room_size = 0.45
			p.reverb_wet = 0.14
			p.reverb_damping = 0.58
			p.lowpass_cutoff_hz = 16500.0
			p.echo_delay_sec = 0.08
			p.echo_feedback = 0.10
		"stone_corridor":
			p.display_name = "Tight Stone Corridor"
			p.description = "Короткое плотное эхо узкой галереи с мягким срезом верха."
			p.reverb_room_size = 0.56
			p.reverb_wet = 0.30
			p.reverb_damping = 0.48
			p.lowpass_cutoff_hz = 9000.0
			p.echo_delay_sec = 0.11
			p.echo_feedback = 0.24
		_:
			p.display_name = "Underwater / Behind Wall"
			p.description = "Сильное приглушение высоких частот и вязкое затухание звука."
			p.reverb_room_size = 0.64
			p.reverb_wet = 0.38
			p.reverb_damping = 0.82
			p.lowpass_cutoff_hz = 950.0
			p.echo_delay_sec = 0.06
			p.echo_feedback = 0.12
	return p
