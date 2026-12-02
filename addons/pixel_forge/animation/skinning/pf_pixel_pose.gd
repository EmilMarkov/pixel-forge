@tool
class_name PFPixelPose
extends Resource
## Непрерывная анатомическая поза скелета Pixel Skinning System (все углы в градусах, float).
## Поддерживает послойное смешивание с масками частей тела (ноги, корпус, голова, руки, оружие, ткань).

const MASK_LOWER: int = 1
const MASK_UPPER: int = 2
const MASK_HEAD: int = 4
const MASK_ARMS: int = 8
const MASK_ITEM: int = 16
const MASK_CLOTH: int = 32
const MASK_ALL: int = 63

@export var root_offset: Vector2 = Vector2.ZERO
@export var bob: float = 0.0
@export var lean_deg: float = 0.0
@export var crouch: float = 0.0
@export var head_deg: float = 0.0

## Vector2(shoulder_deg, elbow_deg): 0 вниз, +90 вперёд, 180 вверх; elbow 0..145 вперёд/вверх
@export var arm_near: Vector2 = Vector2(-8.0, 22.0)
@export var arm_far: Vector2 = Vector2(24.0, 16.0)

## Vector3(hip_deg, knee_deg, foot_deg): hip + вперёд / - назад, knee 0..145 назад
@export var leg_near: Vector3 = Vector3(-12.0, 6.0, 0.0)
@export var leg_far: Vector3 = Vector3(16.0, 10.0, 0.0)
@export_range(0.0, 1.0, 0.05) var leg_ik_weight: float = 0.0

## Предмет/оружие в руке
@export_enum("Near Hand", "Far Hand", "Back", "None") var item_hand: int = 0
@export var item_angle_deg: float = 34.0
@export_range(0.0, 1.0, 0.05) var item_grip: float = 0.16
@export var item_front: bool = true
@export_range(0.0, 1.0, 0.05) var smear_alpha: float = 0.0
@export var smear_arc_deg: float = 75.0

## Вторичная динамика плаща/волос
@export var cloth_flare: float = 0.0
@export var cloth_sway: float = 0.0
@export var cloth_lift: float = 0.0
@export var hair_lag: Vector2 = Vector2.ZERO
@export var blink: bool = false
@export_range(0.0, 1.5, 0.05) var accent_glow: float = 0.45


func clone_pose() -> PFPixelPose:
	var p := PFPixelPose.new()
	p.root_offset = root_offset
	p.bob = bob
	p.lean_deg = lean_deg
	p.crouch = crouch
	p.head_deg = head_deg
	p.arm_near = arm_near
	p.arm_far = arm_far
	p.leg_near = leg_near
	p.leg_far = leg_far
	p.leg_ik_weight = leg_ik_weight
	p.item_hand = item_hand
	p.item_angle_deg = item_angle_deg
	p.item_grip = item_grip
	p.item_front = item_front
	p.smear_alpha = smear_alpha
	p.smear_arc_deg = smear_arc_deg
	p.cloth_flare = cloth_flare
	p.cloth_sway = cloth_sway
	p.cloth_lift = cloth_lift
	p.hair_lag = hair_lag
	p.blink = blink
	p.accent_glow = accent_glow
	return p


static func blend(a: PFPixelPose, b: PFPixelPose, t: float, mask: int = MASK_ALL) -> PFPixelPose:
	var out: PFPixelPose = a.clone_pose() if a != null else PFPixelPose.new()
	if b == null:
		return out
	var u: float = clampf(t, 0.0, 1.0)

	if (mask & MASK_LOWER) != 0:
		out.root_offset = out.root_offset.lerp(b.root_offset, u)
		out.crouch = lerpf(out.crouch, b.crouch, u)
		out.leg_near = out.leg_near.lerp(b.leg_near, u)
		out.leg_far = out.leg_far.lerp(b.leg_far, u)
		out.leg_ik_weight = lerpf(out.leg_ik_weight, b.leg_ik_weight, u)

	if (mask & MASK_UPPER) != 0:
		out.bob = lerpf(out.bob, b.bob, u)
		out.lean_deg = lerpf(out.lean_deg, b.lean_deg, u)

	if (mask & MASK_HEAD) != 0:
		out.head_deg = lerpf(out.head_deg, b.head_deg, u)
		out.hair_lag = out.hair_lag.lerp(b.hair_lag, u)
		out.blink = b.blink if u >= 0.5 else out.blink

	if (mask & MASK_ARMS) != 0:
		out.arm_near = out.arm_near.lerp(b.arm_near, u)
		out.arm_far = out.arm_far.lerp(b.arm_far, u)
		out.accent_glow = lerpf(out.accent_glow, b.accent_glow, u)

	if (mask & MASK_ITEM) != 0:
		out.item_angle_deg = lerpf(out.item_angle_deg, b.item_angle_deg, u)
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

	return out


# ============================================================================== ВСТРОЕННЫЕ БИБЛИОТЕЧНЫЕ ПОЗЫ
static func preset_idle(phase_rad: float = 0.0) -> PFPixelPose:
	var p := PFPixelPose.new()
	var br: float = sin(phase_rad)
	p.bob = br * 0.85
	p.lean_deg = 2.0 + br * 1.2
	p.crouch = 0.4 + maxf(0.0, br) * 0.4
	p.head_deg = -br * 1.5
	p.arm_near = Vector2(-6.0 + br * 2.5, 22.0 + br * 3.0)
	p.arm_far = Vector2(22.0 - br * 2.0, 16.0)
	p.leg_near = Vector3(-11.0, 5.0, 0.0)
	p.leg_far = Vector3(15.0, 7.0, 0.0)
	p.leg_ik_weight = 1.0
	p.item_angle_deg = 32.0 + br * 2.5
	p.cloth_flare = 1.5 + sin(phase_rad * 0.7) * 1.2
	p.cloth_sway = sin(phase_rad * 0.9) * 0.35
	p.hair_lag = Vector2(sin(phase_rad * 0.8) * 0.4, br * 0.35)
	p.blink = fposmod(phase_rad, TAU * 2.5) > (TAU * 2.5 - 0.16)
	p.accent_glow = 0.45 + 0.18 * sin(phase_rad * 1.5)
	return p


static func preset_run(phase_01: float) -> PFPixelPose:
	# Полноценный 4-тактный цикл бега (contact / compression / passing / flight) на 60 FPS!
	var ph: float = fposmod(phase_01, 1.0) * TAU
	var s1: float = sin(ph)
	var c1: float = cos(ph)
	var s2: float = sin(ph * 2.0)

	var p := PFPixelPose.new()
	p.bob = -absf(c1) * 1.8 + 0.8
	p.crouch = 2.4 + maxf(0.0, -s2) * 1.6
	p.lean_deg = 14.5 + s2 * 2.2
	p.head_deg = -8.0 - s2 * 1.5

	# Противофазный мах ног с правильным сгибом колена в проносе
	var n_hip: float = s1 * 44.0 + 4.0
	var n_knee: float = maxf(6.0, (-c1 * 0.55 + 0.52) * 86.0)
	var f_hip: float = -s1 * 44.0 + 4.0
	var f_knee: float = maxf(6.0, (c1 * 0.55 + 0.52) * 86.0)
	p.leg_near = Vector3(n_hip, n_knee, -s1 * 12.0)
	p.leg_far = Vector3(f_hip, f_knee, s1 * 12.0)
	p.leg_ik_weight = 0.25

	# Противофазные руки: передняя рука держит инструмент чуть ниже и собраннее
	p.arm_near = Vector2(-s1 * 24.0 + 18.0, 38.0 + maxf(0.0, s1) * 28.0)
	p.arm_far = Vector2(s1 * 46.0 + 10.0, 52.0 + maxf(0.0, -s1) * 34.0)
	p.item_angle_deg = 52.0 - s1 * 16.0
	p.cloth_flare = 8.5 + s2 * 2.4
	p.cloth_sway = s1 * 0.7
	p.cloth_lift = 1.2 + absf(s1) * 1.2
	p.hair_lag = Vector2(2.4 + absf(s1) * 0.9, -s2 * 0.8)
	p.accent_glow = 0.55
	return p


static func preset_air(vy_norm: float) -> PFPixelPose:
	# vy_norm < 0 подъём, > 0 падение
	var v: float = clampf(vy_norm, -1.0, 1.0)
	var p := PFPixelPose.new()
	if v < 0.0:
		var u: float = -v
		p.lean_deg = 8.0 * u
		p.crouch = -1.0
		p.head_deg = 12.0 * u
		p.leg_near = Vector3(32.0 * u, 68.0 * u, 16.0)
		p.leg_far = Vector3(-18.0 * u, 28.0 * u, 22.0)
		p.arm_near = Vector2(28.0, 48.0)
		p.arm_far = Vector2(56.0, 54.0)
		p.item_angle_deg = 42.0
		p.cloth_flare = 4.5
		p.cloth_lift = -3.0 * u
		p.hair_lag = Vector2(1.2, 1.8 * u)
	else:
		p.lean_deg = 5.0
		p.crouch = 1.2
		p.head_deg = -14.0 * v
		p.leg_near = Vector3(16.0, 42.0, -10.0)
		p.leg_far = Vector3(-10.0, 58.0, -8.0)
		p.arm_near = Vector2(44.0, 26.0)
		p.arm_far = Vector2(96.0, 22.0)
		p.item_angle_deg = 22.0
		p.cloth_flare = 5.0
		p.cloth_lift = 5.8 * v
		p.hair_lag = Vector2(1.0, -2.4 * v)
	p.leg_ik_weight = 0.0
	return p


static func preset_dash() -> PFPixelPose:
	var p := PFPixelPose.new()
	p.lean_deg = 28.0
	p.crouch = 4.8
	p.bob = 1.2
	p.head_deg = -16.0
	p.leg_near = Vector3(44.0, 62.0, 10.0)
	p.leg_far = Vector3(-42.0, 34.0, 18.0)
	p.leg_ik_weight = 0.0
	p.arm_near = Vector2(-28.0, 22.0)
	p.arm_far = Vector2(62.0, 46.0)
	p.item_angle_deg = 12.0
	p.cloth_flare = 15.0
	p.cloth_lift = 3.5
	p.hair_lag = Vector2(4.2, -0.5)
	p.accent_glow = 1.25
	return p


static func preset_attack(t_01: float) -> PFPixelPose:
	# 4 фазы удара как на листе движения «Ниже звона»: замах → контакт со смазом → вынос → возврат
	var t: float = clampf(t_01, 0.0, 1.0)
	var p := PFPixelPose.new()
	if t < 0.24:
		var u: float = t / 0.24
		u = u * u
		p.lean_deg = lerpf(2.0, -14.0, u)
		p.crouch = lerpf(0.5, 2.2, u)
		p.head_deg = lerpf(0.0, 10.0, u)
		p.arm_near = Vector2(lerpf(-6.0, 152.0, u), lerpf(22.0, 44.0, u))
		p.arm_far = Vector2(lerpf(22.0, 56.0, u), lerpf(16.0, 62.0, u))
		p.leg_near = Vector3(-16.0, 14.0, 0.0)
		p.leg_far = Vector3(24.0, 16.0, 0.0)
		p.item_angle_deg = lerpf(32.0, 212.0, u)
		p.smear_alpha = 0.0
		p.cloth_flare = -2.5 * u
		p.accent_glow = 0.85
	elif t < 0.46:
		var u: float = (t - 0.24) / 0.22
		var e: float = 1.0 - (1.0 - u) * (1.0 - u)
		p.root_offset = Vector2(lerpf(0.0, 3.0, e), 0.0)
		p.lean_deg = lerpf(-14.0, 22.0, e)
		p.crouch = lerpf(2.2, 3.2, e)
		p.head_deg = lerpf(10.0, -8.0, e)
		p.arm_near = Vector2(lerpf(152.0, 74.0, e), lerpf(44.0, 8.0, e))
		p.arm_far = Vector2(lerpf(56.0, -24.0, e), lerpf(62.0, 28.0, e))
		p.leg_near = Vector3(28.0, 22.0, 0.0)
		p.leg_far = Vector3(-24.0, 14.0, 0.0)
		p.item_angle_deg = lerpf(212.0, 76.0, e)
		p.smear_alpha = sin(u * PI)
		p.smear_arc_deg = 105.0
		p.cloth_flare = lerpf(-2.0, 11.0, e)
		p.hair_lag = Vector2(2.8, 0.2)
		p.accent_glow = 1.45
	elif t < 0.68:
		var u: float = (t - 0.46) / 0.22
		p.root_offset = Vector2(lerpf(3.0, 2.0, u), 0.0)
		p.lean_deg = lerpf(22.0, 16.0, u)
		p.crouch = lerpf(3.2, 2.0, u)
		p.head_deg = -6.0
		p.arm_near = Vector2(lerpf(74.0, 42.0, u), lerpf(8.0, 18.0, u))
		p.arm_far = Vector2(-18.0, 24.0)
		p.leg_near = Vector3(24.0, 18.0, 0.0)
		p.leg_far = Vector3(-20.0, 12.0, 0.0)
		p.item_angle_deg = lerpf(76.0, 36.0, u)
		p.smear_alpha = maxf(0.0, (1.0 - u) * 0.55)
		p.smear_arc_deg = 62.0
		p.cloth_flare = lerpf(11.0, 6.0, u)
		p.accent_glow = 1.0
	else:
		var u: float = (t - 0.68) / 0.32
		var e: float = u * u * (3.0 - 2.0 * u)
		var base_idle: PFPixelPose = preset_idle(0.0)
		var hold: PFPixelPose = preset_attack(0.67)
		return blend(hold, base_idle, e)
	p.leg_ik_weight = 0.55
	return p
