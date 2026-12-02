@tool
class_name PFSkinPreset
extends PFPreset
## Пресет модели и скиннинга персонажа для Pixel Skinning System.

@export var profile_id: String = "bell_tuner"


func apply_to(target: Node) -> void:
	if target is PFPixelSkin2D:
		var sk: PFPixelSkin2D = target as PFPixelSkin2D
		sk.profile_preset = profile_id
	elif target is PFPixelSkeleton2D:
		var bone_sk: PFPixelSkeleton2D = target as PFPixelSkeleton2D
		bone_sk.profile = PFRigProfile.builtin(profile_id)


static func builtin(id: String) -> PFSkinPreset:
	var p := PFSkinPreset.new()
	p.module_id = "pixel_skinning"
	p.preset_id = id
	p.profile_id = id
	var prof: PFRigProfile = PFRigProfile.builtin(id)
	p.display_name = prof.display_name
	p.description = "Готовый анатомический профиль '%s' с единой селективной 1px обводкой и динамической подсветкой." % id
	return p
