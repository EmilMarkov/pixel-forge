class_name HybridRigAssets
extends RefCounted
## Загрузчик художественных многослойных PNG-ассетов и реальных Angle Atlas для Миры и Дозорного
## (game/assets/hybrid/{mira,watchman}/ — оригинальные ассеты в game/assets/orig/ не изменяются!).
## Хранится на стороне игры, сохраняя универсальность аддона addons/pixel_forge/.

const MIRA_HYBRID_DIR := "res://game/assets/hybrid/mira"
const WATCHMAN_HYBRID_DIR := "res://game/assets/hybrid/watchman"
const WEAPON_ANGLES: Array[float] = [-135.0, -90.0, -45.0, 0.0, 45.0, 90.0, 135.0, 180.0]


static func _tex(dir_path: String, file_name: String) -> Texture2D:
	return PFSpriteSheetAdapter.load_texture_safe(dir_path.path_join(file_name))


## Привязывает полноценный художественный многослойный риг Миры к PFPixelSkin2D!
static func apply_mira_hybrid_parts(skin: PFPixelSkin2D) -> int:
	if skin == null or skin.profile == null:
		return 0
	var bound: int = 0

	# 1. Head Angle Atlas (fwd / up / down / blink — точный профиль Миры с пучком и латунной шпилькой!)
	var h_fwd: Texture2D = _tex(MIRA_HYBRID_DIR, "head_fwd.png")
	var h_up: Texture2D = _tex(MIRA_HYBRID_DIR, "head_up.png")
	var h_dn: Texture2D = _tex(MIRA_HYBRID_DIR, "head_down.png")
	var h_bl: Texture2D = _tex(MIRA_HYBRID_DIR, "head_blink.png")
	if h_fwd != null:
		var head_cfg := PFSkinPartConfig.new()
		head_cfg.slot_name = "head"
		head_cfg.texture = h_fwd
		head_cfg.pivot = Vector2(11.0, 10.0)
		head_cfg.rotate_with_bone = false
		head_cfg.hysteresis_deg = 7.5
		head_cfg.add_angle_entry(0.0, h_fwd, Vector2(11.0, 10.0), Vector2.ZERO, false, -20.0, 22.0, "fwd")
		if h_bl != null:
			head_cfg.add_angle_entry(0.0, h_bl, Vector2(11.0, 10.0), Vector2.ZERO, false, -20.0, 22.0, "blink")
		if h_up != null:
			head_cfg.add_angle_entry(-24.0, h_up, Vector2(11.0, 8.0), Vector2.ZERO, false, -60.0, -16.0, "up")
		if h_dn != null:
			head_cfg.add_angle_entry(26.0, h_dn, Vector2(11.0, 10.0), Vector2.ZERO, false, 18.0, 60.0, "down")
		skin.bind_part_config("head", head_cfg)
		bound += 1

	# 2. Waxed Coat Torso Angle Atlas (back / upright / lean_fwd + Capelet Shoulder Joint Cap!)
	var t_up: Texture2D = _tex(MIRA_HYBRID_DIR, "torso_upright.png")
	var t_fw: Texture2D = _tex(MIRA_HYBRID_DIR, "torso_fwd.png")
	var t_bk: Texture2D = _tex(MIRA_HYBRID_DIR, "torso_back.png")
	var sh_cap: Texture2D = _tex(MIRA_HYBRID_DIR, "shoulder_cap.png")
	if t_up != null:
		var torso_cfg := PFSkinPartConfig.new()
		torso_cfg.slot_name = "torso"
		torso_cfg.texture = t_up
		torso_cfg.pivot = Vector2(8.0, 13.0)
		torso_cfg.rotate_with_bone = false
		torso_cfg.hysteresis_deg = 5.0
		torso_cfg.add_angle_entry(0.0, t_up, Vector2(8.0, 13.0), Vector2.ZERO, false, -8.0, 9.0)
		if t_fw != null:
			torso_cfg.add_angle_entry(14.0, t_fw, Vector2(8.0, 13.0), Vector2.ZERO, false, 7.0, 45.0)
		if t_bk != null:
			torso_cfg.add_angle_entry(-12.0, t_bk, Vector2(8.0, 13.0), Vector2.ZERO, false, -45.0, -6.0)
		if sh_cap != null:
			torso_cfg.joint_cap_texture = sh_cap
			torso_cfg.joint_cap_pivot = Vector2(3.0, 2.0)
		skin.bind_part_config("torso", torso_cfg)
		bound += 1

	# 3. 8-Direction Brass Tuning Fork Angle Atlas (40x40, pivot (20,20), crisp open tines!)
	var weapon_cfg := PFSkinPartConfig.new()
	weapon_cfg.slot_name = "weapon"
	weapon_cfg.rotate_with_bone = false
	weapon_cfg.hysteresis_deg = 8.0
	var w_loaded: int = 0
	for i in WEAPON_ANGLES.size():
		var ft: Texture2D = _tex(MIRA_HYBRID_DIR, "fork_%d.png" % i)
		if ft != null:
			var a: float = WEAPON_ANGLES[i]
			weapon_cfg.add_angle_entry(a, ft, Vector2(20.0, 20.0), Vector2.ZERO, false, a - 23.0, a + 23.0)
			w_loaded += 1
	if w_loaded >= 4:
		skin.bind_part_config("weapon", weapon_cfg)
		bound += 1

	# 4. Motion-Aware Cuffed Leather Boot Atlases (Near & Far: flat / heel / toe / swing)
	for pair in [["boot_near", "boot_near"], ["boot_far", "boot_far"]]:
		var slot: String = String(pair[0])
		var pfx: String = String(pair[1])
		var b_flat: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_flat.png" % pfx)
		if b_flat != null:
			var b_cfg := PFSkinPartConfig.new()
			b_cfg.slot_name = slot
			b_cfg.rotate_with_bone = false
			b_cfg.hysteresis_deg = 6.0
			b_cfg.add_angle_entry(0.0, b_flat, Vector2(4.0, 3.0), Vector2.ZERO, false, -10.0, 10.0, "flat")
			var b_heel: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_heel.png" % pfx)
			if b_heel != null:
				b_cfg.add_angle_entry(-16.0, b_heel, Vector2(4.0, 3.0), Vector2.ZERO, false, -40.0, -6.0, "heel")
			var b_toe: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_toe.png" % pfx)
			if b_toe != null:
				b_cfg.add_angle_entry(18.0, b_toe, Vector2(3.0, 2.0), Vector2.ZERO, false, 6.0, 42.0, "toe")
			var b_sw: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_swing.png" % pfx)
			if b_sw != null:
				b_cfg.add_angle_entry(8.0, b_sw, Vector2(4.0, 3.0), Vector2.ZERO, false, -30.0, 35.0, "swing")
			skin.bind_part_config(slot, b_cfg)
			bound += 1

	return bound


## Привязывает художественный многослойный риг Дозорного к PFPixelSkin2D!
static func apply_watchman_hybrid_parts(skin: PFPixelSkin2D) -> int:
	if skin == null or skin.profile == null:
		return 0
	var bound: int = 0

	var h_fwd: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "head_fwd.png")
	var h_up: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "head_up.png")
	var h_dn: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "head_down.png")
	if h_fwd != null:
		var head_cfg := PFSkinPartConfig.new()
		head_cfg.slot_name = "head"
		head_cfg.texture = h_fwd
		head_cfg.pivot = Vector2(7.0, 14.0)
		head_cfg.rotate_with_bone = false
		head_cfg.hysteresis_deg = 8.0
		head_cfg.add_angle_entry(0.0, h_fwd, Vector2(7.0, 14.0), Vector2.ZERO, false, -20.0, 22.0, "fwd")
		if h_up != null:
			head_cfg.add_angle_entry(-22.0, h_up, Vector2(7.0, 13.0), Vector2.ZERO, false, -60.0, -16.0, "up")
		if h_dn != null:
			head_cfg.add_angle_entry(24.0, h_dn, Vector2(7.0, 14.0), Vector2.ZERO, false, 18.0, 60.0, "down")
		skin.bind_part_config("head", head_cfg)
		bound += 1

	var t_tex: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "torso.png")
	var sh_cap: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "shoulder_cap.png")
	if t_tex != null:
		var torso_cfg := PFSkinPartConfig.new()
		torso_cfg.slot_name = "torso"
		torso_cfg.texture = t_tex
		torso_cfg.pivot = Vector2(9.0, 14.0)
		torso_cfg.rotate_with_bone = true
		torso_cfg.min_angle_deg = -24.0
		torso_cfg.max_angle_deg = 28.0
		if sh_cap != null:
			torso_cfg.joint_cap_texture = sh_cap
			torso_cfg.joint_cap_pivot = Vector2(3.0, 2.0)
		skin.bind_part_config("torso", torso_cfg)
		bound += 1

	var weapon_cfg := PFSkinPartConfig.new()
	weapon_cfg.slot_name = "weapon"
	weapon_cfg.rotate_with_bone = false
	weapon_cfg.hysteresis_deg = 8.0
	var w_loaded: int = 0
	for i in WEAPON_ANGLES.size():
		var mt: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "mace_%d.png" % i)
		if mt != null:
			var a: float = WEAPON_ANGLES[i]
			weapon_cfg.add_angle_entry(a, mt, Vector2(17.0, 17.0), Vector2.ZERO, false, a - 23.0, a + 23.0)
			w_loaded += 1
	if w_loaded >= 4:
		skin.bind_part_config("weapon", weapon_cfg)
		bound += 1

	for slot in ["boot_near", "boot_far"]:
		var b_flat: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_flat.png" % slot)
		if b_flat != null:
			var b_cfg := PFSkinPartConfig.new()
			b_cfg.slot_name = slot
			b_cfg.rotate_with_bone = false
			b_cfg.hysteresis_deg = 6.0
			b_cfg.add_angle_entry(0.0, b_flat, Vector2(4.0, 3.0), Vector2.ZERO, false, -10.0, 10.0, "flat")
			var b_heel: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_heel.png" % slot)
			if b_heel != null:
				b_cfg.add_angle_entry(-16.0, b_heel, Vector2(4.0, 3.0), Vector2.ZERO, false, -40.0, -6.0, "heel")
			var b_toe: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_toe.png" % slot)
			if b_toe != null:
				b_cfg.add_angle_entry(18.0, b_toe, Vector2(3.0, 2.0), Vector2.ZERO, false, 6.0, 42.0, "toe")
			var b_sw: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_swing.png" % slot)
			if b_sw != null:
				b_cfg.add_angle_entry(8.0, b_sw, Vector2(4.0, 3.0), Vector2.ZERO, false, -30.0, 35.0, "swing")
			skin.bind_part_config(slot, b_cfg)
			bound += 1

	return bound
