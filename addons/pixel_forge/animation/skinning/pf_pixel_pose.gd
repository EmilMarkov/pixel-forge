@tool
class_name PFPixelPose
extends Resource
## Непрерывная анатомическая поза скелета Hybrid Pixel Animation System (Pixel Forge v3):
## - Индивидуальные веса IK и контактные фазы для КАЖДОЙ стопы (near / far), пятка/носок (foot_pivot);
## - Перенос веса таза (pelvis_shift) и работа плеч (shoulder_shrug);
## - Вес вторичной физики (secondary_weight: 0 = авторская траектория, 1 = полная физика);
## - Поддержка временной подмены цельным кадром (override_frame_tex);
## - Zero-allocation смешивание (blend_into) и честные аддитивные слои (apply_additive_into).

const MASK_LOWER: int = 1
const MASK_UPPER: int = 2
const MASK_HEAD: int = 4
const MASK_ARMS: int = 8
const MASK_ITEM: int = 16
const MASK_CLOTH: int = 32
const MASK_ALL: int = 63

@export_group("Root, Pelvis & Torso")
@export var root_offset: Vector2 = Vector2.ZERO
@export var pelvis_shift: Vector2 = Vector2.ZERO
@export var bob: float = 0.0
@export var lean_deg: float = 0.0
@export var crouch: float = 0.0
@export var shoulder_shrug: float = 0.0
@export var head_deg: float = 0.0

@export_group("Arms (shoulder_deg, elbow_deg)")
## 0 вниз, +90 вперёд, 180 вверх; elbow 0..145 вперёд/вверх
@export var arm_near: Vector2 = Vector2(-8.0, 22.0)
@export var arm_far: Vector2 = Vector2(24.0, 16.0)

@export_group("Legs (hip_deg, knee_deg, foot_deg)")
## hip + вперёд / - назад, knee 0..145 назад, foot_deg угол стопы
@export var leg_near: Vector3 = Vector3(-12.0, 6.0, 0.0)
@export var leg_far: Vector3 = Vector3(16.0, 10.0, 0.0)

@export_group("Per-Foot Contact & IK")
@export_range(0.0, 1.0, 0.05) var foot_ik_weight_near: float = 1.0
@export_range(0.0, 1.0, 0.05) var foot_ik_weight_far: float = 1.0
@export_range(0.0, 1.0, 0.05) var contact_near: float = 1.0
@export_range(0.0, 1.0, 0.05) var contact_far: float = 1.0
## -1.0 = удар пяткой (heel), 0.0 = полная стопа, +1.0 = отталкивание носком (toe pivot)
@export_range(-1.0, 1.0, 0.1) var foot_pivot_near: float = 0.0
@export_range(-1.0, 1.0, 0.1) var foot_pivot_far: float = 0.0

## Совместимое свойство для старых скриптов: синхронизирует обе ноги сразу.
var leg_ik_weight: float:
	get:
		return maxf(foot_ik_weight_near, foot_ik_weight_far)
	set(v):
		var c: float = clampf(v, 0.0, 1.0)
		foot_ik_weight_near = c
		foot_ik_weight_far = c

@export_group("Weapon & Smear")
@export_enum("Near Hand", "Far Hand", "Back", "None") var item_hand: int = 0
@export var item_angle_deg: float = 34.0
@export_range(0.0, 1.0, 0.05) var item_grip: float = 0.16
@export var item_front: bool = true
@export_range(0.0, 1.0, 0.05) var smear_alpha: float = 0.0
@export var smear_arc_deg: float = 75.0

@export_group("Secondary Motion & Expressive")
@export var cloth_flare: float = 0.0
@export var cloth_sway: float = 0.0
@export var cloth_lift: float = 0.0
@export_range(0.0, 1.0, 0.05) var secondary_weight: float = 1.0
@export var hair_lag: Vector2 = Vector2.ZERO
@export var blink: bool = false
@export_range(0.0, 1.5, 0.05) var accent_glow: float = 0.45

@export_group("Full Frame Override")
@export var override_frame_tex: Texture2D = null
@export var override_frame_offset: Vector2 = Vector2.ZERO


func copy_from(src: PFPixelPose) -> void:
	if src == null or src == self:
		return
	root_offset = src.root_offset
	pelvis_shift = src.pelvis_shift
	bob = src.bob
	lean_deg = src.lean_deg
	crouch = src.crouch
	shoulder_shrug = src.shoulder_shrug
	head_deg = src.head_deg
	arm_near = src.arm_near
	arm_far = src.arm_far
	leg_near = src.leg_near
	leg_far = src.leg_far
	foot_ik_weight_near = src.foot_ik_weight_near
	foot_ik_weight_far = src.foot_ik_weight_far
	contact_near = src.contact_near
	contact_far = src.contact_far
	foot_pivot_near = src.foot_pivot_near
	foot_pivot_far = src.foot_pivot_far
	item_hand = src.item_hand
	item_angle_deg = src.item_angle_deg
	item_grip = src.item_grip
	item_front = src.item_front
	smear_alpha = src.smear_alpha
	smear_arc_deg = src.smear_arc_deg
	cloth_flare = src.cloth_flare
	cloth_sway = src.cloth_sway
	cloth_lift = src.cloth_lift
	secondary_weight = src.secondary_weight
	hair_lag = src.hair_lag
	blink = src.blink
	accent_glow = src.accent_glow
	override_frame_tex = src.override_frame_tex
	override_frame_offset = src.override_frame_offset


func clone_pose() -> PFPixelPose:
	var p := PFPixelPose.new()
	p.copy_from(self)
	return p


## Зеркалирование позы для редактора (меняет местами ближнюю и дальнюю ноги/руки!)
func mirror_limbs() -> void:
	var tmp_leg: Vector3 = leg_near
	leg_near = leg_far
	leg_far = tmp_leg
	var tmp_arm: Vector2 = arm_near
	arm_near = arm_far
	arm_far = tmp_arm
	var tmp_ik: float = foot_ik_weight_near
	foot_ik_weight_near = foot_ik_weight_far
	foot_ik_weight_far = tmp_ik
	var tmp_ct: float = contact_near
	contact_near = contact_far
	contact_far = tmp_ct
	var tmp_pv: float = foot_pivot_near
	foot_pivot_near = foot_pivot_far
	foot_pivot_far = tmp_pv


## Интерполяция углов в градусах с защитой от лишних витков (кратчайшая дуга при разнице > 180°,
## если угол не намеренно раскручен для замаха оружия).
static func lerp_deg_semantic(a: float, b: float, t: float, shortest: bool = false) -> float:
	if not shortest:
		return lerpf(a, b, t)
	var diff: float = fposmod(b - a + 180.0, 360.0) - 180.0
	return a + diff * t


## Zero-allocation смешивание a -> b в готовый буфер `out`.
static func blend_into(a: PFPixelPose, b: PFPixelPose, t: float, out: PFPixelPose, mask: int = MASK_ALL) -> PFPixelPose:
	if out == null:
		out = PFPixelPose.new()
	if a != null and a != out:
		out.copy_from(a)
	if b == null:
		return out
	var u: float = clampf(t, 0.0, 1.0)
	if u <= 0.0001:
		return out
	if u >= 0.9999 and mask == MASK_ALL:
		out.copy_from(b)
		return out

	if (mask & MASK_LOWER) != 0:
		out.root_offset = out.root_offset.lerp(b.root_offset, u)
		out.pelvis_shift = out.pelvis_shift.lerp(b.pelvis_shift, u)
		out.crouch = lerpf(out.crouch, b.crouch, u)
		out.leg_near = Vector3(
			lerp_deg_semantic(out.leg_near.x, b.leg_near.x, u),
			lerpf(out.leg_near.y, b.leg_near.y, u),
			lerp_deg_semantic(out.leg_near.z, b.leg_near.z, u, true)
		)
		out.leg_far = Vector3(
			lerp_deg_semantic(out.leg_far.x, b.leg_far.x, u),
			lerpf(out.leg_far.y, b.leg_far.y, u),
			lerp_deg_semantic(out.leg_far.z, b.leg_far.z, u, true)
		)
		out.foot_ik_weight_near = lerpf(out.foot_ik_weight_near, b.foot_ik_weight_near, u)
		out.foot_ik_weight_far = lerpf(out.foot_ik_weight_far, b.foot_ik_weight_far, u)
		out.contact_near = lerpf(out.contact_near, b.contact_near, u)
		out.contact_far = lerpf(out.contact_far, b.contact_far, u)
		out.foot_pivot_near = lerpf(out.foot_pivot_near, b.foot_pivot_near, u)
		out.foot_pivot_far = lerpf(out.foot_pivot_far, b.foot_pivot_far, u)

	if (mask & MASK_UPPER) != 0:
		out.bob = lerpf(out.bob, b.bob, u)
		out.lean_deg = lerpf(out.lean_deg, b.lean_deg, u)
		out.shoulder_shrug = lerpf(out.shoulder_shrug, b.shoulder_shrug, u)

	if (mask & MASK_HEAD) != 0:
		out.head_deg = lerpf(out.head_deg, b.head_deg, u)
		out.hair_lag = out.hair_lag.lerp(b.hair_lag, u)
		out.blink = b.blink if u >= 0.5 else out.blink

	if (mask & MASK_ARMS) != 0:
		out.arm_near = Vector2(
			lerp_deg_semantic(out.arm_near.x, b.arm_near.x, u),
			lerpf(out.arm_near.y, b.arm_near.y, u)
		)
		out.arm_far = Vector2(
			lerp_deg_semantic(out.arm_far.x, b.arm_far.x, u),
			lerpf(out.arm_far.y, b.arm_far.y, u)
		)
		out.accent_glow = lerpf(out.accent_glow, b.accent_glow, u)

	if (mask & MASK_ITEM) != 0:
		out.item_angle_deg = lerp_deg_semantic(out.item_angle_deg, b.item_angle_deg, u)
		out.item_grip = lerpf(out.item_grip, b.item_grip, u)
		out.smear_alpha = lerpf(out.smear_alpha, b.smear_alpha, u)
		out.smear_arc_deg = lerpf(out.smear_arc_deg, b.smear_arc_deg, u)
		if u >= 0.5:
			out.item_hand = b.item_hand
			out.item_front = b.item_front

	if (mask & MASK_CLOTH) != 0:
		out.cloth_flare = lerpf(out.cloth_flare, b.cloth_flare, u)
		out.cloth_sway = lerpf(out.cloth_sway, b.cloth_sway, u)
		out.cloth_lift = lerpf(out.cloth_lift, b.cloth_lift, u)
		out.secondary_weight = lerpf(out.secondary_weight, b.secondary_weight, u)

	if mask == MASK_ALL:
		if b.override_frame_tex != null and u >= 0.5:
			out.override_frame_tex = b.override_frame_tex
			out.override_frame_offset = b.override_frame_offset
		elif b.override_frame_tex == null and u >= 0.5:
			out.override_frame_tex = null
	return out


## Совместимая обёртка (создаёт новый объект — в горячих путях используйте blend_into!).
static func blend(a: PFPixelPose, b: PFPixelPose, t: float, mask: int = MASK_ALL) -> PFPixelPose:
	var out := PFPixelPose.new()
	return blend_into(a, b, t, out, mask)


## Аддитивное смешивание: out += (add_pose - ref_pose) * weight строго по маске!
static func apply_additive_into(
	base: PFPixelPose,
	add_pose: PFPixelPose,
	ref_pose: PFPixelPose,
	weight: float,
	out: PFPixelPose,
	mask: int = MASK_ALL
) -> PFPixelPose:
	if out == null:
		out = PFPixelPose.new()
	if base != null and base != out:
		out.copy_from(base)
	if add_pose == null or weight <= 0.001:
		return out
	var w: float = clampf(weight, 0.0, 2.0)
	var rp: PFPixelPose = ref_pose if ref_pose != null else _default_ref()

	if (mask & MASK_LOWER) != 0:
		out.root_offset += (add_pose.root_offset - rp.root_offset) * w
		out.pelvis_shift += (add_pose.pelvis_shift - rp.pelvis_shift) * w
		out.crouch += (add_pose.crouch - rp.crouch) * w
		out.leg_near += (add_pose.leg_near - rp.leg_near) * w
		out.leg_far += (add_pose.leg_far - rp.leg_far) * w

	if (mask & MASK_UPPER) != 0:
		out.bob += (add_pose.bob - rp.bob) * w
		out.lean_deg += (add_pose.lean_deg - rp.lean_deg) * w
		out.shoulder_shrug += (add_pose.shoulder_shrug - rp.shoulder_shrug) * w

	if (mask & MASK_HEAD) != 0:
		out.head_deg += (add_pose.head_deg - rp.head_deg) * w
		out.hair_lag += (add_pose.hair_lag - rp.hair_lag) * w

	if (mask & MASK_ARMS) != 0:
		out.arm_near += (add_pose.arm_near - rp.arm_near) * w
		out.arm_far += (add_pose.arm_far - rp.arm_far) * w
		out.accent_glow = maxf(0.0, out.accent_glow + (add_pose.accent_glow - rp.accent_glow) * w)

	if (mask & MASK_ITEM) != 0:
		out.item_angle_deg += (add_pose.item_angle_deg - rp.item_angle_deg) * w

	if (mask & MASK_CLOTH) != 0:
		out.cloth_flare += (add_pose.cloth_flare - rp.cloth_flare) * w
		out.cloth_sway += (add_pose.cloth_sway - rp.cloth_sway) * w
		out.cloth_lift += (add_pose.cloth_lift - rp.cloth_lift) * w
	return out


static var _cached_zero_ref: PFPixelPose = null

static func _default_ref() -> PFPixelPose:
	if _cached_zero_ref == null:
		_cached_zero_ref = PFPixelPose.new()
		_cached_zero_ref.arm_near = Vector2.ZERO
		_cached_zero_ref.arm_far = Vector2.ZERO
		_cached_zero_ref.leg_near = Vector3.ZERO
		_cached_zero_ref.leg_far = Vector3.ZERO
		_cached_zero_ref.item_angle_deg = 0.0
		_cached_zero_ref.accent_glow = 0.0
	return _cached_zero_ref


# ============================================================================== ОБРАТНАЯ СОВМЕСТИМОСТЬ БАЗОВЫХ ПРЕСЕТОВ
# (Основная художественная библиотека из 24+ клипов живёт в PFPoseLibrary!)
static func preset_idle(phase_rad: float = 0.0) -> PFPixelPose:
	var p := PFPixelPose.new()
	var br: float = sin(phase_rad)
	p.bob = br * 0.75
	p.pelvis_shift = Vector2(-0.5 + br * 0.25, 0.0)
	p.lean_deg = 2.5 + br * 1.1
	p.crouch = 0.5 + maxf(0.0, br) * 0.35
	p.shoulder_shrug = -br * 0.5
	p.head_deg = -br * 1.4
	p.arm_near = Vector2(-8.0 + br * 2.2, 24.0 + br * 2.8)
	p.arm_far = Vector2(20.0 - br * 1.8, 18.0)
	p.leg_near = Vector3(-12.0, 7.0, 0.0)
	p.leg_far = Vector3(16.0, 8.0, 0.0)
	p.foot_ik_weight_near = 1.0
	p.foot_ik_weight_far = 1.0
	p.contact_near = 1.0
	p.contact_far = 1.0
	p.item_angle_deg = 32.0 + br * 2.2
	p.cloth_flare = 1.4 + sin(phase_rad * 0.7) * 0.9
	p.cloth_sway = sin(phase_rad * 0.9) * 0.3
	p.hair_lag = Vector2(sin(phase_rad * 0.8) * 0.35, br * 0.3)
	p.blink = fposmod(phase_rad, TAU * 2.5) > (TAU * 2.5 - 0.16)
	p.accent_glow = 0.45 + 0.18 * sin(phase_rad * 1.5)
	return p


static func preset_run(phase_01: float) -> PFPixelPose:
	# Делегирует художественному 8-ключевому клипу бега вместо плоских синусов!
	return PFPoseLibrary.sample_clip("run", phase_01, "agile_tuner")


static func preset_air(vy_norm: float) -> PFPixelPose:
	if vy_norm < -0.15:
		return PFPoseLibrary.sample_clip("jump_rise", clampf(-vy_norm, 0.0, 1.0), "agile_tuner")
	elif vy_norm < 0.20:
		return PFPoseLibrary.sample_clip("jump_apex", 0.5, "agile_tuner")
	return PFPoseLibrary.sample_clip("fall", clampf(vy_norm, 0.0, 1.0), "agile_tuner")


static func preset_dash() -> PFPixelPose:
	return PFPoseLibrary.sample_clip("dash", 0.4, "agile_tuner")


static func preset_attack(t_01: float) -> PFPixelPose:
	return PFPoseLibrary.sample_clip("strike", t_01, "agile_tuner")
