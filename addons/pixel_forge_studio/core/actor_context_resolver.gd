@tool
class_name PFStudioActorContextResolver
extends RefCounted
## Actor-first резолвер контекста персонажа из выделения Scene Tree (§28, §35, §41).
##
## По любому выделенному узлу сцены (самому персонажу или одному из его дочерних узлов,
## например HeroAnimController / HeroSkeleton / HeroAbilitySystem / HeroCombat)
## находит корневой актор и собирает все его реальные компоненты, профили, клипы,
## способности и атаки — без жёстких зависимостей от `addons/pixel_forge/`.


static func resolve_from_node(node: Node) -> Dictionary:
	var empty: Dictionary = {
		"valid": false,
		"actor_node": null,
		"actor_name": "",
		"scene_file_path": "",
		"anim_controller": null,
		"skeleton": null,
		"skin": null,
		"animator": null,
		"foot_ik": null,
		"head_look": null,
		"proc_rig": null,
		"ability_system": null,
		"cue_manager": null,
		"combat_component": null,
		"hurtboxes": [],
		"rig_profile": null,
		"art_manifest_path": "",
		"art_clip_map": {},
		"art_event_map": {},
		"movement_style": "default",
		"display_mode": 0,
	}
	if node == null or not is_instance_valid(node):
		return empty

	# Если выделен один из компонентных дочерних узлов (HeroSkeleton, HeroCombat и т.д.),
	# поднимаемся к родительскому узлу персонажа!
	var actor: Node = _find_actor_root(node)
	if actor == null:
		return empty

	var res: Dictionary = empty.duplicate(true)
	res["actor_node"] = actor
	res["actor_name"] = String(actor.name)
	res["scene_file_path"] = String(actor.scene_file_path)

	var scan_list: Array[Node] = [actor]
	for ch in actor.get_children():
		scan_list.append(ch)
		# Один уровень вглубь для Hurtbox / вложенных узлов
		for gch in ch.get_children():
			scan_list.append(gch)

	var hurtboxes: Array[Node] = []
	for n in scan_list:
		if n == null or not is_instance_valid(n):
			continue
		if res["anim_controller"] == null and PFStudioModuleBridge.is_script_class(n, "PFAnimationController2D"):
			res["anim_controller"] = n
		elif res["skeleton"] == null and PFStudioModuleBridge.is_script_class(n, "PFPixelSkeleton2D"):
			res["skeleton"] = n
		elif res["skin"] == null and PFStudioModuleBridge.is_script_class(n, "PFPixelSkin2D"):
			res["skin"] = n
		elif res["animator"] == null and PFStudioModuleBridge.is_script_class(n, "PFLayeredAnimator2D"):
			res["animator"] = n
		elif res["foot_ik"] == null and PFStudioModuleBridge.is_script_class(n, "PFFootStepper2D"):
			res["foot_ik"] = n
		elif res["head_look"] == null and PFStudioModuleBridge.is_script_class(n, "PFHeadLook2D"):
			res["head_look"] = n
		elif res["proc_rig"] == null and PFStudioModuleBridge.is_script_class(n, "PFProceduralRig2D"):
			res["proc_rig"] = n
		elif res["ability_system"] == null and PFStudioModuleBridge.is_script_class(n, "PFAbilitySystemComponent"):
			res["ability_system"] = n
		elif res["cue_manager"] == null and PFStudioModuleBridge.is_script_class(n, "PFGameplayCueManager"):
			res["cue_manager"] = n
		elif res["combat_component"] == null and PFStudioModuleBridge.is_script_class(n, "PFCombatComponent"):
			res["combat_component"] = n
		elif PFStudioModuleBridge.is_script_class(n, "PFHurtbox2D"):
			hurtboxes.append(n)
	res["hurtboxes"] = hurtboxes

	# Собираем реальные свойства с найденных компонентов
	var sk: Node = res["skeleton"] as Node
	var skin: Node = res["skin"] as Node
	var ctrl: Node = res["anim_controller"] as Node
	if sk != null and sk.get("profile") is Resource:
		res["rig_profile"] = sk.get("profile")
	elif skin != null and skin.get("profile") is Resource:
		res["rig_profile"] = skin.get("profile")

	if ctrl != null:
		res["art_manifest_path"] = String(ctrl.get("art_manifest_path"))
		var cm: Variant = ctrl.get("art_clip_map")
		if cm is Dictionary:
			res["art_clip_map"] = (cm as Dictionary).duplicate(true)
		var em: Variant = ctrl.get("art_event_map")
		if em is Dictionary:
			res["art_event_map"] = (em as Dictionary).duplicate(true)
		res["movement_style"] = String(ctrl.get("movement_style")) if ctrl.get("movement_style") != null else "default"
		res["display_mode"] = int(ctrl.get("display_mode"))

	# Если на корне актёра задан art_manifest_path (как у HeroController), используем как fallback
	if String(res["art_manifest_path"]) == "" and actor.get("art_manifest_path") is String:
		res["art_manifest_path"] = String(actor.get("art_manifest_path"))

	res["valid"] = (
		res["anim_controller"] != null
		or res["skeleton"] != null
		or res["skin"] != null
		or res["animator"] != null
		or res["ability_system"] != null
		or res["combat_component"] != null
		or not hurtboxes.is_empty()
	)
	return res


## Ищет всех совместимых персонажей Pixel Forge в текущей открытой сцене редактора.
static func find_actors_in_scene(scene_root: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if scene_root == null or not is_instance_valid(scene_root):
		return out
	var seen_ids: Dictionary = {}
	_collect_actors_recursive(scene_root, seen_ids, out)
	return out


## Собирает реальные клипы для данного актёра (из PFLayeredAnimator2D + привязанных .tres по имени актёра).
static func get_actor_clips(actor_ctx: Dictionary, resource_index: PFStudioResourceIndex = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	var anim_node: Node = actor_ctx.get("animator", null) as Node
	if anim_node != null and is_instance_valid(anim_node):
		var clips_v: Variant = anim_node.get("pose_clips")
		if clips_v is Dictionary:
			for k in (clips_v as Dictionary).keys():
				var c: Resource = (clips_v as Dictionary)[k] as Resource
				if c != null:
					var nm: String = String(k)
					seen[nm] = true
					out.append({"name": nm, "resource": c, "path": c.resource_path, "source": "actor"})
		elif clips_v is Array:
			for c_v in (clips_v as Array):
				var c2: Resource = c_v as Resource
				if c2 != null:
					var nm2: String = String(c2.get("clip_name"))
					if nm2 != "" and not seen.has(nm2):
						seen[nm2] = true
						out.append({"name": nm2, "resource": c2, "path": c2.resource_path, "source": "actor"})

	# Добавляем клипы из art_clip_map / PFPoseLibrary для персонажа, если его инстанс ещё не запускался в игре!
	var acm: Dictionary = actor_ctx.get("art_clip_map", {}) as Dictionary
	var actor_key: String = _infer_actor_prefix(actor_ctx)
	if resource_index != null:
		for e in resource_index.query("", "Animation", "PFPixelPoseClip"):
			var p: String = String(e["path"])
			var fname: String = p.get_file().to_lower()
			if actor_key != "" and fname.find(actor_key) < 0 and not fname.begins_with("mira_") and actor_key == "mira":
				continue
			if actor_key != "" and actor_key != "mira" and fname.begins_with("mira_"):
				continue
			var res: Resource = ResourceLoader.load(p)
			if res != null:
				var cname: String = String(res.get("clip_name"))
				if cname == "":
					cname = p.get_file().get_basename()
				if not seen.has(cname):
					seen[cname] = true
					out.append({"name": cname, "resource": res, "path": p, "source": "project"})

	# Также перечисляем стандартные ключи art_clip_map (например walk/run/idle/strike/dash)
	for cm_k in acm.keys():
		var kn: String = String(cm_k)
		if not seen.has(kn):
			seen[kn] = true
			out.append({"name": kn, "resource": null, "path": "", "source": "manifest"})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["name"]) < String(b["name"])
	)
	return out


## Собирает способности данного актёра (из ASC.initial_abilities / runtime specs + привязанных .tres по префиксу актёра).
static func get_actor_abilities(actor_ctx: Dictionary, resource_index: PFStudioResourceIndex = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	var asc: Node = actor_ctx.get("ability_system", null) as Node
	if asc != null and is_instance_valid(asc):
		var init_v: Variant = asc.get("initial_abilities")
		if init_v is Array:
			for ab_v in (init_v as Array):
				var ab: Resource = ab_v as Resource
				if ab != null:
					var aid: String = String(ab.get("ability_id"))
					if not seen.has(aid):
						seen[aid] = true
						out.append({"id": aid, "display_name": _res_label(ab, aid), "resource": ab, "path": ab.resource_path, "source": "actor"})
	var prefix: String = _infer_actor_prefix(actor_ctx)
	if resource_index != null:
		for e in resource_index.query("", "Gameplay"):
			var tp: String = String(e["type_name"])
			if tp != "PFGameplayAbility" and tp != "PFCombatAbility" and tp != "PFRangedCombatAbility" and tp != "PFPassiveRegenerationAbility":
				continue
			var p: String = String(e["path"])
			if prefix != "" and p.get_file().to_lower().find(prefix) < 0:
				continue
			var ab2: Resource = ResourceLoader.load(p)
			if ab2 != null:
				var aid2: String = String(ab2.get("ability_id"))
				if not seen.has(aid2):
					seen[aid2] = true
					out.append({"id": aid2, "display_name": _res_label(ab2, aid2), "resource": ab2, "path": p, "source": "project"})
	return out


## Собирает атаки и комбо-граф данного актёра.
static func get_actor_combat_resources(actor_ctx: Dictionary, resource_index: PFStudioResourceIndex = null) -> Dictionary:
	var attacks: Array[Dictionary] = []
	var combos: Array[Dictionary] = []
	var seen_a: Dictionary = {}
	var seen_c: Dictionary = {}
	var cmb: Node = actor_ctx.get("combat_component", null) as Node
	if cmb != null and is_instance_valid(cmb):
		var init_a: Variant = cmb.get("initial_attacks")
		if init_a is Array:
			for a_v in (init_a as Array):
				var ar: Resource = a_v as Resource
				if ar != null:
					var aid: String = String(ar.get("attack_id"))
					if not seen_a.has(aid):
						seen_a[aid] = true
						attacks.append({"id": aid, "display_name": _res_label(ar, aid), "resource": ar, "path": ar.resource_path, "source": "actor"})
		var ic: Variant = cmb.get("combo_definition")
		if ic is Resource:
			var cr: Resource = ic as Resource
			var cid: String = String(cr.get("combo_id"))
			seen_c[cid] = true
			combos.append({"id": cid, "display_name": _res_label(cr, cid), "resource": cr, "path": cr.resource_path, "source": "actor"})

	var prefix: String = _infer_actor_prefix(actor_ctx)
	if resource_index != null:
		for e in resource_index.query("", "Combat", "PFAttackDefinition"):
			var p: String = String(e["path"])
			if prefix != "" and p.get_file().to_lower().find(prefix) < 0:
				continue
			var ar2: Resource = ResourceLoader.load(p)
			if ar2 != null:
				var aid2: String = String(ar2.get("attack_id"))
				if not seen_a.has(aid2):
					seen_a[aid2] = true
					attacks.append({"id": aid2, "display_name": _res_label(ar2, aid2), "resource": ar2, "path": p, "source": "project"})
		for e2 in resource_index.query("", "Combat", "PFComboDefinition"):
			var p2: String = String(e2["path"])
			if prefix != "" and p2.get_file().to_lower().find(prefix) < 0:
				continue
			var cr2: Resource = ResourceLoader.load(p2)
			if cr2 != null:
				var cid2: String = String(cr2.get("combo_id"))
				if not seen_c.has(cid2):
					seen_c[cid2] = true
					combos.append({"id": cid2, "display_name": _res_label(cr2, cid2), "resource": cr2, "path": p2, "source": "project"})

	return {"attacks": attacks, "combos": combos}


static func _find_actor_root(node: Node) -> Node:
	if _is_component_node(node):
		var p: Node = node.get_parent()
		if p != null and not (p is Window):
			# Проверяем, не является ли родитель самим Hurtbox-контейнером
			if _is_component_node(p) and p.get_parent() != null:
				return p.get_parent()
			return p
	return node


static func _is_component_node(n: Node) -> bool:
	for cls in [
		"PFAnimationController2D", "PFPixelSkeleton2D", "PFPixelSkin2D",
		"PFLayeredAnimator2D", "PFFootStepper2D", "PFHeadLook2D",
		"PFProceduralRig2D", "PFAbilitySystemComponent", "PFGameplayCueManager",
		"PFCombatComponent", "PFHurtbox2D", "PFHitbox2D",
	]:
		if PFStudioModuleBridge.is_script_class(n, cls):
			return true
	return false


static func _collect_actors_recursive(n: Node, seen_ids: Dictionary, out: Array[Dictionary]) -> void:
	if n == null or not is_instance_valid(n):
		return
	var ctx: Dictionary = resolve_from_node(n)
	if bool(ctx["valid"]):
		var act: Node = ctx["actor_node"] as Node
		if act != null and not seen_ids.has(act.get_instance_id()):
			seen_ids[act.get_instance_id()] = true
			out.append(ctx)
	for ch in n.get_children():
		_collect_actors_recursive(ch, seen_ids, out)


static func _infer_actor_prefix(actor_ctx: Dictionary) -> String:
	var nm: String = String(actor_ctx.get("actor_name", "")).to_lower()
	var sc: String = String(actor_ctx.get("scene_file_path", "")).to_lower()
	var mf: String = String(actor_ctx.get("art_manifest_path", "")).to_lower()
	if nm.find("hero") >= 0 or nm.find("mira") >= 0 or sc.find("hero") >= 0 or mf.find("mira") >= 0:
		return "mira"
	if nm.find("watchman") >= 0 or sc.find("watchman") >= 0 or mf.find("watchman") >= 0:
		return "watchman"
	return ""


static func _res_label(res: Resource, fallback: String) -> String:
	var dn: Variant = res.get("display_name")
	if dn is String and String(dn).strip_edges() != "":
		return String(dn)
	if res.resource_name != "":
		return res.resource_name
	return fallback
