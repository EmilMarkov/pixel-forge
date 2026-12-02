@tool
class_name PFGrid
extends RefCounted
## Общие утилиты единой пиксельной сетки для всей экосистемы Pixel Forge.
## Обеспечивают визуальный pixel-snap без ломки дробной физики и единый фильтр NEAREST.

static var pixel_size: float = 1.0


static func snap_float(value: float, step: float = 0.0) -> float:
	var s: float = step if step > 0.0 else pixel_size
	if s <= 0.0:
		return value
	return roundf(value / s) * s


static func snap_vec2(v: Vector2, step: float = 0.0) -> Vector2:
	var s: float = step if step > 0.0 else pixel_size
	if s <= 0.0:
		return v
	return Vector2(roundf(v.x / s) * s, roundf(v.y / s) * s)


static func snap_floor_vec2(v: Vector2, step: float = 0.0) -> Vector2:
	var s: float = step if step > 0.0 else pixel_size
	if s <= 0.0:
		return v
	return Vector2(floorf(v.x / s) * s, floorf(v.y / s) * s)


static func apply_nearest(item: CanvasItem) -> void:
	if item != null:
		item.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


static func quantize_scalar(val: float, steps: int) -> float:
	if steps <= 1:
		return clampf(val, 0.0, 1.0)
	var fsteps: float = float(steps)
	return clampf(floorf(clampf(val, 0.0, 1.0) * fsteps + 0.0001) / fsteps, 0.0, 1.0)


static func quantize_color(c: Color, levels: int) -> Color:
	if levels <= 1:
		return c
	var denom: float = float(levels - 1)
	return Color(
		roundf(c.r * denom) / denom,
		roundf(c.g * denom) / denom,
		roundf(c.b * denom) / denom,
		c.a
	)


static func damp_float(current: float, target: float, speed: float, dt: float) -> float:
	if speed <= 0.0:
		return target
	return lerpf(current, target, 1.0 - exp(-speed * maxf(0.0, dt)))


static func damp_vec2(current: Vector2, target: Vector2, speed: float, dt: float) -> Vector2:
	if speed <= 0.0:
		return target
	return current.lerp(target, 1.0 - exp(-speed * maxf(0.0, dt)))
