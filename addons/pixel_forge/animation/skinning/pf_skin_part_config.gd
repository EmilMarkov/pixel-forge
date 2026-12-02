@tool
class_name PFSkinPartConfig
extends Resource
## Конфигурация художественной спрайтовой части тела для Hybrid Pixel Skinning (Pixel Forge v4):
## Поддерживает:
## - Sprite Parts: привязка текстуры к кости с pivot, end_pivot, смещением, углами, правилами отражения, сокетом и joint_cap;
## - Angle Atlas: набор заранее нарисованных спрайтов с явными угловыми интервалами (angle_min_deg..angle_max_deg),
##   гистерезисом переключения (hysteresis_deg) и контекстными вариантами движения (Motion-Aware Variants: "heel"/"flat"/"toe"/"swing")!

@export var slot_name: String = "torso"
@export var texture: Texture2D = null
@export var pivot: Vector2 = Vector2(4.0, 4.0)
@export var end_pivot: Vector2 = Vector2(-1.0, -1.0)
@export var local_offset: Vector2 = Vector2.ZERO
@export var socket_offset: Vector2 = Vector2.ZERO
@export var z_order_offset: int = 0
@export var allow_flip: bool = true
@export var asymmetric_flip: bool = false
@export var rotate_with_bone: bool = true
@export var min_angle_deg: float = -180.0
@export var max_angle_deg: float = 180.0

@export_group("Joint Cap (перекрытие стыка сустава без разрывов)")
@export var joint_cap_texture: Texture2D = null
@export var joint_cap_pivot: Vector2 = Vector2(2.0, 2.0)

@export_group("Angle Atlas & Motion-Aware Variants")
## Записи: { "angle_deg": float, "angle_min_deg": float, "angle_max_deg": float, "context_tag": String,
##           "texture": Texture2D, "pivot": Vector2, "offset": Vector2, "flip_h": bool }
@export var angle_entries: Array[Dictionary] = []
## Гистерезис (в градусах): не переключает спрайт обратно при микродвижении на границе диапазона!
@export_range(0.0, 25.0, 0.5) var hysteresis_deg: float = 8.0


func add_angle_entry(
	angle_deg: float,
	tex: Texture2D,
	entry_pivot: Vector2 = Vector2(-1.0, -1.0),
	entry_offset: Vector2 = Vector2.ZERO,
	flip_h: bool = false,
	angle_min_deg: float = -999.0,
	angle_max_deg: float = 999.0,
	context_tag: String = ""
) -> void:
	angle_entries.append({
		"angle_deg": angle_deg,
		"angle_min_deg": angle_min_deg,
		"angle_max_deg": angle_max_deg,
		"context_tag": context_tag,
		"texture": tex,
		"pivot": pivot if entry_pivot.x < 0.0 else entry_pivot,
		"offset": entry_offset,
		"flip_h": flip_h,
	})


## Выбирает оптимальную запись из Angle Atlas с учётом контекста движения (context_tag),
## явных угловых интервалов [angle_min_deg, angle_max_deg] и гистерезиса Temporal Stability (prev_idx)!
func select_angle_index(bone_angle_deg: float, prev_idx: int = -1, context_tag: String = "") -> int:
	if angle_entries.is_empty():
		return -1
	var norm_deg: float = fposmod(bone_angle_deg + 180.0, 360.0) - 180.0
	var has_ctx_match: bool = false
	if context_tag != "":
		for ent in angle_entries:
			if String(ent.get("context_tag", "")) == context_tag:
				has_ctx_match = true
				break

	var best_i: int = 0
	var best_score: float = 99999.0
	for i in angle_entries.size():
		var ent: Dictionary = angle_entries[i]
		var tag: String = String(ent.get("context_tag", ""))
		if has_ctx_match and tag != "" and tag != context_tag:
			continue
		var a: float = float(ent.get("angle_deg", 0.0))
		var err: float = absf(fposmod(norm_deg - a + 180.0, 360.0) - 180.0)
		var lo: float = float(ent.get("angle_min_deg", -999.0))
		var hi: float = float(ent.get("angle_max_deg", 999.0))
		if lo > -500.0 and hi < 500.0:
			var inside: bool = (norm_deg >= lo and norm_deg <= hi)
			if i == prev_idx and norm_deg >= lo - hysteresis_deg and norm_deg <= hi + hysteresis_deg:
				inside = true
			if not inside:
				err += 45.0
		if i == prev_idx:
			err = maxf(0.0, err - hysteresis_deg)
		if has_ctx_match and tag == context_tag:
			err -= 4.0
		if err < best_score:
			best_score = err
			best_i = i
	return best_i


## Генерирует 8-ракурсный художественный Angle Atlas для оружия (камертон / булава / клинок)
## строго на целой пиксельной сетке с чёткими интервалами 45° и гистерезисом 8°!
static func build_demo_weapon_atlas(prof: PFRigProfile) -> PFSkinPartConfig:
	var cfg := PFSkinPartConfig.new()
	cfg.slot_name = "weapon"
	cfg.rotate_with_bone = false
	cfg.hysteresis_deg = 8.0
	var angles: Array[float] = [-135.0, -90.0, -45.0, 0.0, 45.0, 90.0, 135.0, 180.0]
	for a in angles:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		var cx: int = 16
		var cy: int = 16
		var rad: float = deg_to_rad(a)
		var dx: float = sin(rad)
		var dy: float = cos(rad)
		var px: float = -dy
		var py: float = dx
		if prof.weapon_style == 1:
			# Тяжёлая железная булава Дозорного
			for s in range(-3, 12):
				var ix: int = clampi(int(roundf(float(cx) + dx * float(s))), 1, 30)
				var iy: int = clampi(int(roundf(float(cy) + dy * float(s))), 1, 30)
				img.set_pixel(ix, iy, prof.leather_mid if s < 8 else prof.metal_dark)
				var ox: int = clampi(ix + int(roundf(px)), 1, 30)
				var oy: int = clampi(iy + int(roundf(py)), 1, 30)
				img.set_pixel(ox, oy, prof.leather_dark if s < 8 else prof.metal_mid)
			var hx: int = clampi(int(roundf(float(cx) + dx * 11.0)), 3, 28)
			var hy: int = clampi(int(roundf(float(cy) + dy * 11.0)), 3, 28)
			for dy_h in range(-2, 3):
				for dx_h in range(-2, 3):
					if dx_h * dx_h + dy_h * dy_h <= 5:
						var col: Color = prof.metal_light if (dx_h <= 0 and dy_h <= 0) else (prof.metal_mid if dx_h + dy_h <= 1 else prof.metal_dark)
						img.set_pixel(clampi(hx + dx_h, 0, 31), clampi(hy + dy_h, 0, 31), col)
		else:
			# Резонансный латунный камертон Настройщика (чистая пиксельная графика без мыла!)
			for s in range(-3, 13):
				var ix: int = int(roundf(float(cx) + dx * float(s)))
				var iy: int = int(roundf(float(cy) + dy * float(s)))
				if ix >= 2 and ix < 30 and iy >= 2 and iy < 30:
					if s < 6:
						img.set_pixel(ix, iy, prof.metal_mid)
						img.set_pixel(clampi(ix + int(roundf(px)), 0, 31), clampi(iy + int(roundf(py)), 0, 31), prof.metal_light)
					else:
						for side in [-2, 2]:
							var tx: int = clampi(int(roundf(float(ix) + px * float(side))), 0, 31)
							var ty: int = clampi(int(roundf(float(iy) + py * float(side))), 0, 31)
							img.set_pixel(tx, ty, prof.metal_light if side > 0 else prof.metal_mid)
						if s == 6:
							for mid_s in range(-2, 3):
								var mx: int = clampi(int(roundf(float(ix) + px * float(mid_s))), 0, 31)
								var my: int = clampi(int(roundf(float(iy) + py * float(mid_s))), 0, 31)
								img.set_pixel(mx, my, prof.metal_dark)
		var tex := ImageTexture.create_from_image(img)
		cfg.add_angle_entry(a, tex, Vector2(16.0, 16.0), Vector2.ZERO, false, a - 23.0, a + 23.0)
	return cfg


## Генерирует Motion-Aware Boot Atlas (4 художественных пиксельных сапога: heel / flat / toe / swing)!
static func build_demo_boot_atlas(prof: PFRigProfile, is_far: bool = false) -> PFSkinPartConfig:
	var cfg := PFSkinPartConfig.new()
	cfg.slot_name = "boot_far" if is_far else "boot_near"
	cfg.rotate_with_bone = false
	cfg.hysteresis_deg = 6.0
	var dark_c: Color = prof.leather_dark.darkened(0.14) if is_far else prof.leather_dark
	var mid_c: Color = prof.leather_dark if is_far else prof.leather_mid
	var lit_c: Color = prof.leather_mid if is_far else prof.leather_light

	# 1. FLAT (0°, полная опора)
	cfg.add_angle_entry(0.0, _make_boot_tex([
		"..MMLL...",
		"..MMML...",
		".DMMMMLL.",
		".DDDDDDDL",
		".DDDDDDDD",
	], dark_c, mid_c, lit_c), Vector2(3.0, 2.0), Vector2.ZERO, false, -10.0, 10.0, "flat")
	# 2. HEEL (-18°, касание пяткой — носок поднят вверх!)
	cfg.add_angle_entry(-18.0, _make_boot_tex([
		"......LL.",
		"..MMLMML.",
		".DMMMMMD.",
		".DDDDDD..",
		".DDDD....",
	], dark_c, mid_c, lit_c), Vector2(3.0, 2.0), Vector2.ZERO, false, -40.0, -8.0, "heel")
	# 3. TOE (+20°, толчок носком — пятка оторвана!)
	cfg.add_angle_entry(20.0, _make_boot_tex([
		".DMML....",
		"..DMML...",
		"...DMMLL.",
		"....DDDDL",
		".....DDDD",
	], dark_c, mid_c, lit_c), Vector2(3.0, 1.0), Vector2.ZERO, false, 8.0, 42.0, "toe")
	# 4. SWING (перенос ноги)
	cfg.add_angle_entry(10.0, _make_boot_tex([
		"..MMLL...",
		".DMMML...",
		".DMMMMLL.",
		"..DDDDDD.",
		"....DDD..",
	], dark_c, mid_c, lit_c), Vector2(3.0, 2.0), Vector2.ZERO, false, -30.0, 35.0, "swing")
	return cfg


static func _make_boot_tex(rows: Array[String], dark_c: Color, mid_c: Color, lit_c: Color) -> ImageTexture:
	var h: int = rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var r: String = rows[y]
		for x in r.length():
			var ch: String = r.substr(x, 1)
			if ch == "D":
				img.set_pixel(x, y, dark_c)
			elif ch == "M":
				img.set_pixel(x, y, mid_c)
			elif ch == "L":
				img.set_pixel(x, y, lit_c)
	return ImageTexture.create_from_image(img)


## Генерирует выразительный приталенный спрайтовый торс (отдельные силуэты для Миры и Дозорного!)
static func build_demo_torso_part(prof: PFRigProfile) -> PFSkinPartConfig:
	var cfg := PFSkinPartConfig.new()
	cfg.slot_name = "torso"
	cfg.rotate_with_bone = true
	var rows: Array[String]
	var piv := Vector2(6.0, 14.0)
	if prof.weapon_style == 1:
		# Широкоплечая мантия Дозорного с железным наплечником и тяжёлым ремнём
		rows = [
			"...TTTTTTT....",
			"..TLLLLLLLT...",
			".GLLCCCCCLLT..",
			".GMLCCCCCCMT..",
			"..MLCCccCCMT..",
			"..MDCCccCCMT..",
			"..MDCCCCCCMT..",
			"..MDCCccCCMT..",
			"..MDCCCCCCMT..",
			"..DBBBBBBBBT..",
			"..DBBGGGBBBT..",
			"..DCCCCCCCCM..",
			".DDCCCccCCCM..",
			".DDCCCCCCCMM..",
			"..DDDDDDDDM...",
			"...DDDDDDD....",
		]
		piv = Vector2(7.0, 13.0)
	else:
		# Приталенный вощёный плащ-туника Настройщика колоколов с пелериной и латунной пряжкой
		rows = [
			"....TTTTTT...",
			"...TLLLLLLT..",
			"..TLLCCCCLLT.",
			"..MLLCCCCLLT.",
			"...MCCCccCCT.",
			"...MCCCccCCT.",
			"...DCCCCCCCT.",
			"...DCCCccCCT.",
			"...DCCCCCCCT.",
			"...DBBBBBBBT.",
			"...DBBBGGBBT.",
			"...DCCCCCCCM.",
			"..DDCCCccCCM.",
			"..DDCCCCCCCM.",
			"..DDDDDDDDM..",
			"...DDDDDDD...",
		]
		piv = Vector2(6.0, 13.0)
	var h: int = rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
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
	for y in h:
		var r: String = rows[y]
		for x in r.length():
			var ch: String = r.substr(x, 1)
			if map.has(ch):
				img.set_pixel(x, y, map[ch] as Color)
	cfg.texture = ImageTexture.create_from_image(img)
	cfg.pivot = piv
	cfg.local_offset = Vector2(0.0, 0.0)
	cfg.joint_cap_texture = build_demo_joint_cap(prof.coat_mid, prof.coat_light)
	cfg.joint_cap_pivot = Vector2(2.0, 2.0)
	return cfg


static func build_demo_joint_cap(mid_col: Color, lit_col: Color) -> ImageTexture:
	var img := Image.create(5, 5, false, Image.FORMAT_RGBA8)
	var mask: Array[String] = [
		".LLL.",
		"LLMMM",
		"LMMMM",
		"MMMMM",
		".MMM.",
	]
	for y in 5:
		for x in 5:
			var ch: String = mask[y].substr(x, 1)
			if ch == "L":
				img.set_pixel(x, y, lit_col)
			elif ch == "M":
				img.set_pixel(x, y, mid_col)
	return ImageTexture.create_from_image(img)
