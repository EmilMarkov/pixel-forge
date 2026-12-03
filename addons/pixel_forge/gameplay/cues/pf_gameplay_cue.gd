@tool
class_name PFGameplayCue
extends Resource
## Декларативное описание визуального/аудио/камерного отклика (Gameplay Cue) для Pixel Forge v5.0.
##
## Геймплейные системы (Abilities, Effects) вызывают Cue по тегу или ресурсу, НЕ зная о VFX/Audio/Light/Camera.
## Полное отключение PFGameplayCueManager не изменяет исход игровой логики (урон, ресурсы, теги, тайминги).

enum StackPolicy {
	INDEPENDENT = 0,
	SHARED_PER_TARGET = 1,
	SHARED_PER_SOURCE = 2,
	UNIQUE_GLOBAL = 3,
}

enum AttachmentMode {
	SPAWN_AT_SOCKET = 0,
	FOLLOW_SOCKET = 1,
	SPAWN_AT_WORLD = 2,
	ATTACH_TO_TARGET = 3,
	FOLLOW_TARGET = 4,
}

enum SocketFallbackPolicy {
	LOGICAL_SOCKET = 0,
	ACTOR_ORIGIN = 1,
	EVENT_POSITION = 2,
	SKIP_CUE = 3,
}

@export var cue_tag: String = ""
@export var display_name: String = ""
@export var stack_policy: StackPolicy = StackPolicy.INDEPENDENT
@export var attachment_mode: AttachmentMode = AttachmentMode.ATTACH_TO_TARGET
@export var socket_name: String = ""
@export var socket_fallback: SocketFallbackPolicy = SocketFallbackPolicy.LOGICAL_SOCKET
@export var presentation_scope: PFGameplayContext.PresentationScope = PFGameplayContext.PresentationScope.LOCAL_ACTOR
@export var offset_px: Vector2 = Vector2.ZERO

@export_group("Pixel VFX & Shockwave")
@export var vfx_enabled: bool = false
@export var vfx_preset: String = "sparks"
@export var vfx_color: Color = Color(1.0, 0.85, 0.45, 1.0)
@export var vfx_burst_count: int = 12
@export var vfx_continuous_rate: float = 0.0
@export var shockwave_enabled: bool = false
@export var shockwave_radius_px: float = 48.0
@export var shockwave_color: Color = Color(0.55, 0.90, 1.0, 0.9)

@export_group("Trails & Afterimages")
@export var trail_enabled: bool = false
@export var trail_color: Color = Color(0.95, 0.72, 0.35, 0.85)
@export var trail_duration_sec: float = 0.22
@export var afterimage_burst: int = 0

@export_group("Pixel Lighting")
@export var light_enabled: bool = false
@export var light_color: Color = Color(1.0, 0.72, 0.32, 1.0)
@export var light_energy: float = 1.4
@export var light_radius_px: float = 64.0
@export var light_duration_sec: float = 0.28

@export_group("Camera & Game Juice")
@export var camera_shake_trauma: float = 0.0
@export var camera_shake_max_px: float = 4.0
@export var hitstop_sec: float = 0.0
@export var squash_stretch: Vector2 = Vector2.ZERO

@export_group("Spatial Audio")
@export var audio_enabled: bool = false
@export var sfx_name: String = ""
@export var sfx_volume_db: float = -4.0
@export var sfx_pitch_scale: float = 1.0

@export_group("Skin & Material Feedback")
@export var flash_enabled: bool = false
@export var flash_color: Color = Color(1.0, 0.96, 0.88, 1.0)
@export var flash_duration_sec: float = 0.12
@export var tint_enabled: bool = false
@export var tint_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var wetness_delta: float = 0.0

@export_group("Environment & UI")
@export var foliage_impulse_radius_px: float = 0.0
@export var foliage_impulse_strength: float = 0.0
@export var decal_kind: String = ""
@export var ui_banner_text: String = ""
@export var metadata: Dictionary = {}


func validate() -> Array[String]:
	var errs: Array[String] = []
	if cue_tag.strip_edges().is_empty():
		errs.append("PFGameplayCue: cue_tag must not be empty.")
	elif not PFGameplayTagContainer.is_valid_tag(cue_tag):
		errs.append("PFGameplayCue: invalid cue_tag '%s'." % cue_tag)
	if light_enabled and light_radius_px <= 0.0:
		errs.append("PFGameplayCue '%s': light_radius_px must be > 0." % cue_tag)
	return errs
