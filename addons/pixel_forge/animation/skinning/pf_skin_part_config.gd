@tool
class_name PFSkinPartConfig
extends Resource
## Конфигурация художественной спрайтовой части тела для Hybrid Pixel Skinning (Pixel Forge v3):
## Поддерживает:
## - Sprite Parts: привязка текстуры к кости с pivot, смещением, углами, правилами отражения и сокетом;
## - Angle Atlas: набор заранее нарисованных спрайтов под разные углы с гистерезисом переключения
##   (устраняет дрожание соседних углов и разрушение контуров при вращении!).

@export var slot_name: String = "torso"
@export var texture: Texture2D = null
@export var pivot: Vector2 = Vector2(4.0, 4.0)
@export var local_offset: Vector2 = Vector2.ZERO
@export var socket_offset: Vector2 = Vector2.ZERO
@export var z_order_offset: int = 0
@export var allow_flip: bool = true
@export var rotate_with_bone: bool = true
@export var min_angle_deg: float = -180.0
@export var max_angle_deg: float = 180.0

@export_group("Angle Atlas (без искажения поворотом!)")
## Записи: { "angle_deg": float, "texture": Texture2D, "pivot": Vector2, "offset": Vector2, "flip_h": bool }
@export var angle_entries: Array[Dictionary] = []
## Гистерезис (в градусах): не переключает спрайт обратно при микродвижении на границе диапазона!
@export_range(0.0, 25.0, 0.5) var hysteresis_deg: float = 8.0


func add_angle_entry(
	angle_deg: float,
	tex: Texture2D,
	entry_pivot: Vector2 = Vector2(-1.0, -1.0),
	entry_offset: Vector2 = Vector2.ZERO,
	flip_h: bool = false
) -> void:
	angle_entries.append({
		"angle_deg": angle_deg,
		"texture": tex,
		"pivot": pivot if entry_pivot.x < 0.0 else entry_pivot,
		"offset": entry_offset,
		"flip_h": flip_h,
	})


## Выбирает оптимальную запись из Angle Atlas с учётом Temporal Hysteresis (prev_idx).
## Возвращает индекс записи (или -1, если angle_entries пуст).
func select_angle_index(bone_angle_deg: float, prev_idx: int = -1) -> int:
	if angle_entries.is_empty():
		return -1
	var best_i: int = 0
	var best_err: float = 9999.0
	for i in angle_entries.size():
		var a: float = float(angle_entries[i].get("angle_deg", 0.0))
		var err: float = absf(fposmod(bone_angle_deg - a + 180.0, 360.0) - 180.0)
		if i == prev_idx:
			err = maxf(0.0, err - hysteresis_deg)
		if err < best_err:
			best_err = err
			best_i = i
	return best_i


## Генерирует чистый пиксельный Angle Atlas для орудия / конечности (5 углов: 0°, 45°, 90°, 135°, 180°)
## для мгновенного тестирования и демонстрации режима Angle Atlas без внешних PNG.
static func build_demo_weapon_atlas(prof: PFRigProfile) -> PFSkinPartConfig:
	var cfg := PFSkinPartConfig.new()
	cfg.slot_name = "weapon"
	cfg.rotate_with_bone = false
	cfg.hysteresis_deg = 8.0
	var angles: Array[float] = [0.0, 45.0, 90.0, 135.0, 180.0, -45.0]
	for a in angles:
		var img := Image.create(28, 28, false, Image.FORMAT_RGBA8)
		var cx: int = 14
		var cy: int = 14
		var rad: float = deg_to_rad(a)
		var dx: float = sin(rad)
		var dy: float = cos(rad)
		var px: float = -dy
		var py: float = dx
		# Пиксельный рендер камертона / клинка строго на целой сетке для данного ракурса
		for s in range(-3, 12):
			var ix: int = int(roundf(float(cx) + dx * float(s)))
			var iy: int = int(roundf(float(cy) + dy * float(s)))
			if ix >= 1 and ix < 27 and iy >= 1 and iy < 27:
				if s < 5:
					img.set_pixel(ix, iy, prof.metal_mid)
					img.set_pixel(clampi(ix + int(roundf(px)), 0, 27), clampi(iy + int(roundf(py)), 0, 27), prof.metal_light)
				else:
					# Зубцы камертона строго без размытия поворотом!
					for side in [-2, 2]:
						var tx: int = clampi(int(roundf(float(ix) + px * float(side))), 0, 27)
						var ty: int = clampi(int(roundf(float(iy) + py * float(side))), 0, 27)
						img.set_pixel(tx, ty, prof.metal_light if side > 0 else prof.metal_mid)
					if s == 5:
						for mid_s in range(-2, 3):
							var mx: int = clampi(int(roundf(float(ix) + px * float(mid_s))), 0, 27)
							var my: int = clampi(int(roundf(float(iy) + py * float(mid_s))), 0, 27)
							img.set_pixel(mx, my, prof.metal_dark)
		var tex := ImageTexture.create_from_image(img)
		cfg.add_angle_entry(a, tex, Vector2(14.0, 14.0), Vector2.ZERO, false)
	return cfg


## Генерирует чёткий спрайтовый торс-жилет для режима Sprite Parts.
static func build_demo_torso_part(prof: PFRigProfile) -> PFSkinPartConfig:
	var cfg := PFSkinPartConfig.new()
	cfg.slot_name = "torso"
	cfg.rotate_with_bone = false
	var img := Image.create(12, 16, false, Image.FORMAT_RGBA8)
	var rows: Array[String] = [
		"..LLLLLLLL..",
		".LCCCCCCCCL.",
		".LCCCccCCCL.",
		".MCCCccCCCM.",
		".MCCCCCCCCM.",
		".MCCCccCCCT.",
		".DCCCccCCCT.",
		".DCCCCCCCCT.",
		".DCCCccCCCT.",
		".DBBBBBBBBT.",
		".DBBBGGBBBT.",
		".DCCCCCCCCM.",
		".DCCCccCCCM.",
		"..DCCCCCCT..",
		"..DDDDDDDD..",
		"............",
	]
	var map: Dictionary = {
		"L": prof.coat_light,
		"C": prof.coat_mid,
		"c": prof.coat_light.lightened(0.08),
		"M": prof.coat_mid,
		"D": prof.coat_dark,
		"T": prof.trim_color,
		"B": prof.leather_dark,
		"G": prof.metal_light,
	}
	for y in rows.size():
		var r: String = rows[y]
		for x in r.length():
			var ch: String = r.substr(x, 1)
			if map.has(ch):
				img.set_pixel(x, y, map[ch] as Color)
	cfg.texture = ImageTexture.create_from_image(img)
	cfg.pivot = Vector2(6.0, 13.0)
	cfg.local_offset = Vector2(0.0, 0.0)
	return cfg
