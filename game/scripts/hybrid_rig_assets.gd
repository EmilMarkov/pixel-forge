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
		head_cfg.add_angle_entry(0.0, h_fwd, Vector2(11.0, 10.0), Vector2.ZERO, false, -20.0, 22.0, "fwd", {
			"sockets": {"head_crown": Vector2(8.0, 1.0), "hair_pin": Vector2(3.0, 4.0), "eye_line": Vector2(13.0, 6.0)},
		})
		if h_bl != null:
			head_cfg.add_angle_entry(0.0, h_bl, Vector2(11.0, 10.0), Vector2.ZERO, false, -20.0, 22.0, "blink", {
				"sockets": {"head_crown": Vector2(8.0, 1.0), "hair_pin": Vector2(3.0, 4.0), "eye_line": Vector2(13.0, 6.0)},
			})
		if h_up != null:
			head_cfg.add_angle_entry(-24.0, h_up, Vector2(11.0, 8.0), Vector2.ZERO, false, -60.0, -16.0, "up", {
				"sockets": {"head_crown": Vector2(8.0, 1.0), "hair_pin": Vector2(3.0, 4.0), "eye_line": Vector2(13.0, 4.0)},
			})
		if h_dn != null:
			head_cfg.add_angle_entry(26.0, h_dn, Vector2(11.0, 10.0), Vector2.ZERO, false, 18.0, 60.0, "down", {
				"sockets": {"head_crown": Vector2(8.0, 1.0), "hair_pin": Vector2(3.0, 4.0), "eye_line": Vector2(13.0, 7.0)},
			})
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
		torso_cfg.add_angle_entry(0.0, t_up, Vector2(8.0, 13.0), Vector2.ZERO, false, -8.0, 9.0, "", {
			"sockets": {"chest_center": Vector2(8.0, 6.0), "belt_buckle": Vector2(8.0, 11.5), "cloak_top": Vector2(4.0, 4.0), "hip_pouch": Vector2(3.0, 12.0)},
		})
		if t_fw != null:
			torso_cfg.add_angle_entry(14.0, t_fw, Vector2(8.0, 13.0), Vector2.ZERO, false, 7.0, 45.0, "", {
				"sockets": {"chest_center": Vector2(9.0, 6.0), "belt_buckle": Vector2(8.0, 11.5), "cloak_top": Vector2(4.0, 4.0), "hip_pouch": Vector2(2.5, 12.0)},
			})
		if t_bk != null:
			torso_cfg.add_angle_entry(-12.0, t_bk, Vector2(8.0, 13.0), Vector2.ZERO, false, -45.0, -6.0, "", {
				"sockets": {"chest_center": Vector2(7.0, 6.0), "belt_buckle": Vector2(8.0, 11.5), "cloak_top": Vector2(3.5, 4.0), "hip_pouch": Vector2(3.0, 12.0)},
			})
		if sh_cap != null:
			torso_cfg.joint_cap_texture = sh_cap
			torso_cfg.joint_cap_pivot = Vector2(3.0, 2.0)
		skin.bind_part_config("torso", torso_cfg)
		bound += 1

	# 3. 8-Direction Brass Tuning Fork Angle Atlas (40x40, pivot (20,20), crisp open tines + точные визуальные сокеты!)
	var weapon_cfg := PFSkinPartConfig.new()
	weapon_cfg.slot_name = "weapon"
	weapon_cfg.rotate_with_bone = false
	weapon_cfg.hysteresis_deg = 8.0
	var w_loaded: int = 0
	for i in WEAPON_ANGLES.size():
		var ft: Texture2D = _tex(MIRA_HYBRID_DIR, "fork_%d.png" % i)
		if ft != null:
			var a: float = WEAPON_ANGLES[i]
			var rad: float = deg_to_rad(a)
			var dx: float = sin(rad)
			var dy: float = cos(rad)
			var grip_p := Vector2(20.0, 20.0)
			var root_p := Vector2(20.0 - dx * 4.2, 20.0 - dy * 4.2)
			var trail0 := Vector2(20.0 + dx * 9.0, 20.0 + dy * 9.0)
			var tip_p := Vector2(20.0 + dx * 17.5, 20.0 + dy * 17.5)
			weapon_cfg.add_angle_entry(a, ft, grip_p, Vector2.ZERO, false, a - 23.0, a + 23.0, "", {
				"visual_origin": grip_p,
				"segment_start": root_p,
				"segment_end": tip_p,
				"sockets": {
					"grip": grip_p,
					"item_root": root_p,
					"item_tip": tip_p,
					"weapon_fx": tip_p,
					"trail_start": trail0,
					"trail_end": tip_p,
				},
			})
			w_loaded += 1
	if w_loaded >= 4:
		skin.bind_part_config("weapon", weapon_cfg)
		bound += 1

	# 4. Motion-Aware Cuffed Leather Boot Atlases (Near & Far: flat / heel / toe / swing + точные контактные пиксели!)
	for pair in [["boot_near", "boot_near"], ["boot_far", "boot_far"]]:
		var slot: String = String(pair[0])
		var pfx: String = String(pair[1])
		var b_flat: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_flat.png" % pfx)
		if b_flat != null:
			var b_cfg := PFSkinPartConfig.new()
			b_cfg.slot_name = slot
			b_cfg.rotate_with_bone = false
			b_cfg.hysteresis_deg = 6.0
			b_cfg.add_angle_entry(0.0, b_flat, Vector2(4.0, 3.0), Vector2.ZERO, false, -10.0, 10.0, "flat", {
				"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.0, 6.0), "sole": Vector2(5.0, 6.0), "toe": Vector2(8.0, 6.0)},
			})
			var b_heel: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_heel.png" % pfx)
			if b_heel != null:
				b_cfg.add_angle_entry(-16.0, b_heel, Vector2(4.0, 3.0), Vector2.ZERO, false, -40.0, -6.0, "heel", {
					"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.0, 5.5), "sole": Vector2(4.5, 5.0), "toe": Vector2(8.0, 2.2)},
				})
			var b_toe: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_toe.png" % pfx)
			if b_toe != null:
				b_cfg.add_angle_entry(18.0, b_toe, Vector2(3.0, 2.0), Vector2.ZERO, false, 6.0, 42.0, "toe", {
					"contacts": {"ankle": Vector2(3.0, 2.0), "heel": Vector2(2.0, 3.0), "sole": Vector2(5.5, 5.0), "toe": Vector2(7.5, 6.0)},
				})
			var b_sw: Texture2D = _tex(MIRA_HYBRID_DIR, "%s_swing.png" % pfx)
			if b_sw != null:
				b_cfg.add_angle_entry(8.0, b_sw, Vector2(4.0, 3.0), Vector2.ZERO, false, -30.0, 35.0, "swing", {
					"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.5, 4.5), "sole": Vector2(5.5, 5.2), "toe": Vector2(7.5, 4.5)},
				})
			skin.bind_part_config(slot, b_cfg)
			bound += 1

	# 5. Завершение художественного рига Миры (v4.2): таз/подол, рукава, наручи с нефритом, кисти, бёдра, голени и суставные накладки!
	bound += _bind_character_limbs(
		skin, MIRA_HYBRID_DIR,
		Vector2(6.0, 2.0),   # pelvis pivot
		Vector2(2.0, 2.0),   # hand pivot
		Vector2(2.0, 1.0), Vector2(2.0, 7.5),  # upper_arm pivot & end
		Vector2(2.0, 1.0), Vector2(2.0, 7.5),  # forearm pivot & end
		Vector2(3.0, 1.0), Vector2(3.0, 10.8), # thigh pivot & end
		Vector2(2.0, 1.0), Vector2(2.0, 10.8)  # shin pivot & end
	)

	return bound


static func _bind_character_limbs(
	skin: PFPixelSkin2D,
	dir_path: String,
	pelvis_piv: Vector2,
	hand_piv: Vector2,
	uarm_piv: Vector2, uarm_end: Vector2,
	farm_piv: Vector2, farm_end: Vector2,
	thigh_piv: Vector2, thigh_end: Vector2,
	shin_piv: Vector2, shin_end: Vector2
) -> int:
	var added: int = 0
	var elb_cap: Texture2D = _tex(dir_path, "elbow_cap.png")
	var kne_cap: Texture2D = _tex(dir_path, "knee_cap.png")

	var pel_tex: Texture2D = _tex(dir_path, "pelvis.png")
	if pel_tex != null:
		var pel_cfg := PFSkinPartConfig.new()
		pel_cfg.slot_name = "pelvis"
		pel_cfg.texture = pel_tex
		pel_cfg.pivot = pelvis_piv
		pel_cfg.rotate_with_bone = true
		pel_cfg.min_angle_deg = -18.0
		pel_cfg.max_angle_deg = 22.0
		pel_cfg.set_socket("hip_anchor", pelvis_piv + Vector2(0.0, 1.0))
		pel_cfg.set_socket("cloth_anchor", pelvis_piv + Vector2(-3.0, 1.5))
		skin.bind_part_config("pelvis", pel_cfg)
		added += 1

	for hpair in [["hand_near", "hand_near.png", "wrist_n", "hand_grip_n"], ["hand_far", "hand_far.png", "wrist_f", "hand_grip_f"]]:
		var htex: Texture2D = _tex(dir_path, String(hpair[1]))
		if htex != null:
			var hcfg := PFSkinPartConfig.new()
			hcfg.slot_name = String(hpair[0])
			hcfg.texture = htex
			hcfg.pivot = hand_piv
			hcfg.rotate_with_bone = false
			hcfg.set_socket(String(hpair[2]), Vector2(hand_piv.x, 0.5))
			hcfg.set_socket(String(hpair[3]), hand_piv + Vector2(0.5, 1.0))
			skin.bind_part_config(String(hpair[0]), hcfg)
			added += 1

	var limb_specs: Array[Dictionary] = [
		{"slot": "upper_arm_near", "file": "upper_arm_near.png", "piv": uarm_piv, "end": uarm_end, "cap_end": elb_cap, "sock_a": "shoulder_anchor_n", "sock_b": "elbow_anchor_n"},
		{"slot": "upper_arm_far", "file": "upper_arm_far.png", "piv": uarm_piv, "end": uarm_end, "cap_end": elb_cap, "sock_a": "shoulder_anchor_f", "sock_b": "elbow_anchor_f"},
		{"slot": "forearm_near", "file": "forearm_near.png", "piv": farm_piv, "end": farm_end, "cap_start": elb_cap, "sock_a": "elbow_n", "sock_b": "wrist_anchor_n"},
		{"slot": "forearm_far", "file": "forearm_far.png", "piv": farm_piv, "end": farm_end, "cap_start": elb_cap, "sock_a": "elbow_f", "sock_b": "wrist_anchor_f"},
		{"slot": "thigh_near", "file": "thigh_near.png", "piv": thigh_piv, "end": thigh_end, "cap_end": kne_cap, "sock_a": "hip_anchor_n", "sock_b": "knee_anchor_n"},
		{"slot": "thigh_far", "file": "thigh_far.png", "piv": thigh_piv, "end": thigh_end, "cap_end": kne_cap, "sock_a": "hip_anchor_f", "sock_b": "knee_anchor_f"},
		{"slot": "shin_near", "file": "shin_near.png", "piv": shin_piv, "end": shin_end, "cap_start": kne_cap, "sock_a": "knee_n", "sock_b": "ankle_anchor_n"},
		{"slot": "shin_far", "file": "shin_far.png", "piv": shin_piv, "end": shin_end, "cap_start": kne_cap, "sock_a": "knee_f", "sock_b": "ankle_anchor_f"},
	]
	for sp in limb_specs:
		var ltex: Texture2D = _tex(dir_path, String(sp["file"]))
		if ltex == null:
			continue
		var lcfg := PFSkinPartConfig.new()
		lcfg.slot_name = String(sp["slot"])
		lcfg.texture = ltex
		lcfg.pivot = sp["piv"] as Vector2
		lcfg.segment_start = sp["piv"] as Vector2
		lcfg.segment_end = sp["end"] as Vector2
		lcfg.rotate_with_bone = true
		lcfg.set_socket(String(sp["sock_a"]), sp["piv"] as Vector2)
		lcfg.set_socket(String(sp["sock_b"]), sp["end"] as Vector2)
		if sp.has("cap_start") and sp["cap_start"] != null:
			lcfg.joint_cap_texture = sp["cap_start"] as Texture2D
			lcfg.joint_cap_pivot = Vector2(2.0, 2.0)
		if sp.has("cap_end") and sp["cap_end"] != null:
			lcfg.joint_cap_end_texture = sp["cap_end"] as Texture2D
			lcfg.joint_cap_end_pivot = Vector2(2.0, 2.0)
		skin.bind_part_config(lcfg.slot_name, lcfg)
		added += 1
	return added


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
		head_cfg.add_angle_entry(0.0, h_fwd, Vector2(7.0, 14.0), Vector2.ZERO, false, -20.0, 22.0, "fwd", {
			"sockets": {"head_crown": Vector2(7.0, 1.0), "eye_line": Vector2(10.0, 10.0)},
		})
		if h_up != null:
			head_cfg.add_angle_entry(-22.0, h_up, Vector2(7.0, 13.0), Vector2.ZERO, false, -60.0, -16.0, "up", {
				"sockets": {"head_crown": Vector2(7.5, 1.0), "eye_line": Vector2(10.5, 9.0)},
			})
		if h_dn != null:
			head_cfg.add_angle_entry(24.0, h_dn, Vector2(7.0, 14.0), Vector2.ZERO, false, 18.0, 60.0, "down", {
				"sockets": {"head_crown": Vector2(6.5, 1.0), "eye_line": Vector2(9.5, 11.0)},
			})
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
		torso_cfg.set_socket("chest_center", Vector2(9.0, 7.0))
		torso_cfg.set_socket("belt_buckle", Vector2(9.5, 11.0))
		torso_cfg.set_socket("cloak_top", Vector2(3.0, 5.0))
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
			var rad: float = deg_to_rad(a)
			var dx: float = sin(rad)
			var dy: float = cos(rad)
			var grip_p := Vector2(17.0, 17.0)
			var root_p := Vector2(17.0 - dx * 3.0, 17.0 - dy * 3.0)
			var trail0 := Vector2(17.0 + dx * 6.5, 17.0 + dy * 6.5)
			var tip_p := Vector2(17.0 + dx * 13.8, 17.0 + dy * 13.8)
			weapon_cfg.add_angle_entry(a, mt, grip_p, Vector2.ZERO, false, a - 23.0, a + 23.0, "", {
				"visual_origin": grip_p,
				"segment_start": root_p,
				"segment_end": tip_p,
				"sockets": {
					"grip": grip_p,
					"item_root": root_p,
					"item_tip": tip_p,
					"weapon_fx": tip_p,
					"trail_start": trail0,
					"trail_end": tip_p,
				},
			})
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
			b_cfg.add_angle_entry(0.0, b_flat, Vector2(4.0, 3.0), Vector2.ZERO, false, -10.0, 10.0, "flat", {
				"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.0, 6.0), "sole": Vector2(5.5, 6.0), "toe": Vector2(9.0, 6.0)},
			})
			var b_heel: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_heel.png" % slot)
			if b_heel != null:
				b_cfg.add_angle_entry(-16.0, b_heel, Vector2(4.0, 3.0), Vector2.ZERO, false, -40.0, -6.0, "heel", {
					"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.0, 5.5), "sole": Vector2(5.0, 4.8), "toe": Vector2(9.0, 1.5)},
				})
			var b_toe: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_toe.png" % slot)
			if b_toe != null:
				b_cfg.add_angle_entry(18.0, b_toe, Vector2(3.0, 2.0), Vector2.ZERO, false, 6.0, 42.0, "toe", {
					"contacts": {"ankle": Vector2(3.0, 2.0), "heel": Vector2(2.0, 2.8), "sole": Vector2(6.0, 4.5), "toe": Vector2(8.5, 5.5)},
				})
			var b_sw: Texture2D = _tex(WATCHMAN_HYBRID_DIR, "%s_swing.png" % slot)
			if b_sw != null:
				b_cfg.add_angle_entry(8.0, b_sw, Vector2(4.0, 3.0), Vector2.ZERO, false, -30.0, 35.0, "swing", {
					"contacts": {"ankle": Vector2(4.0, 3.0), "heel": Vector2(2.5, 4.5), "sole": Vector2(5.5, 5.2), "toe": Vector2(8.5, 4.5)},
				})
			skin.bind_part_config(slot, b_cfg)
			bound += 1

	bound += _bind_character_limbs(
		skin, WATCHMAN_HYBRID_DIR,
		Vector2(7.0, 2.0),   # pelvis pivot
		Vector2(3.0, 2.0),   # hand pivot
		Vector2(3.0, 1.0), Vector2(3.0, 8.8),  # upper_arm pivot & end
		Vector2(3.0, 1.0), Vector2(3.0, 8.8),  # forearm pivot & end
		Vector2(3.0, 1.0), Vector2(3.0, 11.8), # thigh pivot & end
		Vector2(3.0, 1.0), Vector2(3.0, 11.8)  # shin pivot & end
	)

	return bound
