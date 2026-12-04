@tool
class_name PFStudioActorContextResolver
extends RefCounted
## Универсальный Actor-first резолвер контекста персонажа (Pixel Forge Studio v1.0.2, §§9-11).
##
## Принципы v1.0.2:
## - ZERO хардкода showcase-имён (`mira`, `watchman`, `hero`, `game/`) и эвристик по именам файлов;
## - Поддерживает произвольные вложенные иерархии узлов (`Actor/Visuals/Skeleton`, `Actor/Gameplay/ASC`),
##   явные ссылки `NodePath` (`animator_path`, `skeleton_path`, `skin_path`, `owner_actor_path`, `ability_system_path`)
##   и корректно НЕ смешивает нескольких независимых акторов в одной сцене (например `Boss -> Turret` или `Level -> EnemyA/EnemyB`);
## - Строго разделяет владение ресурсами:
##   - `"actor"`    — явно привязанный ресурс данного актора;
##   - `"shared"`   — ресурс данного актора, также используемый другим актором в сцене;
##   - `"project"`  — ресурс из общего индекса проекта (никогда не выдаётся за ресурс актора!);
##   - `"explicit"` — ресурс, явно открытый пользователем.

const COMPONENT_CLASSES: PackedStringArray = [
	"PFAnimationController2D", "PFPixelSkeleton2D", "PFPixelSkin2D",
	"PFLayeredAnimator2D", "PFFootStepper2D", "PFHeadLook2D",
	"PFProceduralRig2D", "PFAbilitySystemComponent", "PFGameplayCueManager",
	"PFCombatComponent", "PFHurtbox2D", "PFHitbox2D",
]


static func make_empty_context() -> Dictionary:
	return {
		"valid": false,
		"actor_node": null,
		"actor_name": "",
		"actor_instance_id": 0,
		"actor_node_path": "",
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
		"auto_load_standard_library": false,
		"capabilities": {
			"has_rig": false,
			"has_skin": false,
			"has_animator": false,
			"has_controller": false,
			"has_gas": false,
			"has_combat": false,
			"has_hurtboxes": false,
			"has_pose_clips": false,
			"has_manifest": false,
			"preview_tier": "none",
		},
	}


static func resolve_from_node(node: Node) -> Dictionary:
	var empty: Dictionary = make_empty_context()
	if node == null or not is_instance_valid(node):
		return empty

	var actor: Node = _find_actor_root(node)
	if actor == null or not is_instance_valid(actor):
		return empty

	var res: Dictionary = make_empty_context()
	res["actor_node"] = actor
	res["actor_name"] = String(actor.name)
	res["actor_instance_id"] = actor.get_instance_id()
	res["actor_node_path"] = String(actor.get_path()) if actor.is_inside_tree() else String(actor.name)
	res["scene_file_path"] = String(actor.scene_file_path)

	var scan_list: Array[Node] = []
	_collect_actor_owned_nodes(actor, actor, scan_list)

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
			if not hurtboxes.has(n):
				hurtboxes.append(n)

	# 2. Добираем компоненты по явным NodePath-ссылкам (если они лежат вне стандартной вложенности!)
	_resolve_linked_component_paths(res, hurtboxes)
	res["hurtboxes"] = hurtboxes

	# 3. Извлекаем реальные свойства и ресурсы с найденных компонентов
	var sk: Node = res["skeleton"] as Node
	var skin: Node = res["skin"] as Node
	var ctrl: Node = res["anim_controller"] as Node
	if sk != null and sk.get("profile") is Resource:
		res["rig_profile"] = sk.get("profile")
	elif skin != null and skin.get("profile") is Resource:
		res["rig_profile"] = skin.get("profile")

	if ctrl != null:
		res["art_manifest_path"] = String(ctrl.get("art_manifest_path")) if ctrl.get("art_manifest_path") is String else ""
		var cm: Variant = ctrl.get("art_clip_map")
		if cm is Dictionary:
			res["art_clip_map"] = (cm as Dictionary).duplicate(true)
		var em: Variant = ctrl.get("art_event_map")
		if em is Dictionary:
			res["art_event_map"] = (em as Dictionary).duplicate(true)
		res["movement_style"] = String(ctrl.get("movement_style")) if ctrl.get("movement_style") != null else "default"
		res["display_mode"] = int(ctrl.get("display_mode"))
		var auto_lib_v: Variant = ctrl.get("auto_load_standard_library")
		res["auto_load_standard_library"] = bool(auto_lib_v) if auto_lib_v is bool else true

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
	res["capabilities"] = get_actor_capabilities(res)
	return res


## Описывает фактические возможности актора для честного выбора режима предпросмотра и UI (§14).
static func get_actor_capabilities(actor_ctx: Dictionary) -> Dictionary:
	var has_sk: bool = actor_ctx.get("skeleton") != null and is_instance_valid(actor_ctx.get("skeleton"))
	var has_prof: bool = actor_ctx.get("rig_profile") is Resource
	var has_rig: bool = has_sk or has_prof
	var has_skin: bool = (actor_ctx.get("skin") != null and is_instance_valid(actor_ctx.get("skin"))) or bool(actor_ctx.get("has_skin_override", false))
	var has_anim: bool = actor_ctx.get("animator") != null and is_instance_valid(actor_ctx.get("animator"))
	var has_ctrl: bool = actor_ctx.get("anim_controller") != null and is_instance_valid(actor_ctx.get("anim_controller"))
	var has_gas: bool = actor_ctx.get("ability_system") != null and is_instance_valid(actor_ctx.get("ability_system"))
	var has_cmb: bool = actor_ctx.get("combat_component") != null and is_instance_valid(actor_ctx.get("combat_component"))
	var hbs: Array = actor_ctx.get("hurtboxes", []) as Array if actor_ctx.get("hurtboxes") is Array else []
	var has_mf: bool = String(actor_ctx.get("art_manifest_path", "")) != "" and FileAccess.file_exists(String(actor_ctx.get("art_manifest_path", "")))
	var has_clips: bool = false
	var anim_node: Node = actor_ctx.get("animator", null) as Node
	if anim_node != null and is_instance_valid(anim_node):
		var pc_v: Variant = anim_node.get("pose_clips")
		if pc_v is Array and not (pc_v as Array).is_empty():
			has_clips = true
		elif anim_node.has_method("get_pose_clip_names") and not (anim_node.call("get_pose_clip_names") as Array).is_empty():
			has_clips = true

	var tier: String = "none"
	if has_rig and has_skin:
		tier = "full"
	elif has_rig and (has_anim or has_ctrl):
		tier = "skeleton_only"
	elif has_rig:
		tier = "rig_only"
	elif has_skin:
		tier = "full"
	elif bool(actor_ctx.get("is_preview_preset", false)):
		tier = "full"

	return {
		"has_rig": has_rig,
		"has_skin": has_skin,
		"has_animator": has_anim,
		"has_controller": has_ctrl,
		"has_gas": has_gas,
		"has_combat": has_cmb,
		"has_hurtboxes": not hbs.is_empty(),
		"has_pose_clips": has_clips,
		"has_manifest": has_mf,
		"preview_tier": tier,
	}


## Ищет всех независимых совместимых персонажей Pixel Forge в сцене (корректно разделяя вложенных акторов!).
static func find_actors_in_scene(scene_root: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if scene_root == null or not is_instance_valid(scene_root):
		return out
	var seen_ids: Dictionary = {}
	_collect_actors_recursive(scene_root, seen_ids, out)
	return out


## Возвращает имена акторов в сцене, явно ссылающихся на указанный ресурс (для диагностики shared resources, §29).
static func find_resource_owners_in_scene(res: Resource, scene_root: Node) -> Array[String]:
	var owners: Array[String] = []
	if res == null or scene_root == null or not is_instance_valid(scene_root):
		return owners
	var target_path: String = res.resource_path
	for act in find_actors_in_scene(scene_root):
		var referenced: bool = false
		if _matches_res(act.get("rig_profile"), res, target_path):
			referenced = true
		if not referenced:
			for c_d in get_actor_clips(act, null, false):
				if _matches_res(c_d.get("resource"), res, target_path):
					referenced = true
					break
		if not referenced:
			for a_d in get_actor_abilities(act, null, false):
				if _matches_res(a_d.get("resource"), res, target_path):
					referenced = true
					break
		if not referenced:
			var cr: Dictionary = get_actor_combat_resources(act, null, false)
			for ad in (cr.get("attacks", []) as Array):
				if _matches_res((ad as Dictionary).get("resource"), res, target_path):
					referenced = true
					break
			if not referenced:
				for cd in (cr.get("combos", []) as Array):
					if _matches_res((cd as Dictionary).get("resource"), res, target_path):
						referenced = true
						break
		if referenced:
			owners.append(String(act["actor_name"]))
	return owners


## Собирает клипы анимации с честным разделением владения (`ownership = "actor" | "shared" | "manifest" | "project"`).
## НИКОГДА не фильтрует файлы проекта по именам `mira`/`watchman`/`hero`!
static func get_actor_clips(
	actor_ctx: Dictionary,
	resource_index: PFStudioResourceIndex = null,
	include_project_library: bool = true,
	scene_root: Node = null
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen_res_paths: Dictionary = {}
	var seen_actor_names: Dictionary = {}

	# 1. Прямо привязанные клипы актёра (PFLayeredAnimator2D.pose_clips и runtime _pose_clip_map)
	var anim_node: Node = actor_ctx.get("animator", null) as Node
	if anim_node != null and is_instance_valid(anim_node):
		var clips_v: Variant = anim_node.get("pose_clips")
		if clips_v is Array:
			for c_v in (clips_v as Array):
				var c2: Resource = c_v as Resource
				if c2 != null:
					var nm2: String = String(c2.get("clip_name"))
					if nm2 == "":
						nm2 = c2.resource_path.get_file().get_basename() if c2.resource_path != "" else "clip"
					var own: String = _classify_actor_ownership(c2, scene_root)
					seen_actor_names[nm2] = true
					if c2.resource_path != "":
						seen_res_paths[c2.resource_path] = true
					out.append({"name": nm2, "resource": c2, "path": c2.resource_path, "source": own, "ownership": own})
		if anim_node.has_method("get_pose_clip_names"):
			for k_v in anim_node.call("get_pose_clip_names"):
				var kn: String = String(k_v)
				var cr: Resource = anim_node.call("get_pose_clip", kn) as Resource
				if cr != null and not seen_actor_names.has(kn):
					var own2: String = _classify_actor_ownership(cr, scene_root)
					seen_actor_names[kn] = true
					if cr.resource_path != "":
						seen_res_paths[cr.resource_path] = true
					out.append({"name": kn, "resource": cr, "path": cr.resource_path, "source": own2, "ownership": own2})

	# 2. Ключи художественного спрайт-манифеста данного актора (art_clip_map)
	var acm: Dictionary = actor_ctx.get("art_clip_map", {}) as Dictionary
	for cm_k in acm.keys():
		var kn3: String = String(cm_k)
		if not seen_actor_names.has(kn3):
			seen_actor_names[kn3] = true
			out.append({"name": kn3, "resource": null, "path": "", "source": "manifest", "ownership": "actor"})

	# 3. Проектные .tres клипы (ЯВНО помечены как ownership="project", никогда не приписываются актору по имени!)
	if include_project_library and resource_index != null:
		for e in resource_index.query("", "Animation", "PFPixelPoseClip"):
			var p: String = String(e["path"])
			if seen_res_paths.has(p):
				continue
			var res: Resource = ResourceLoader.load(p)
			if res != null:
				var cname: String = String(res.get("clip_name"))
				if cname == "":
					cname = p.get_file().get_basename()
				seen_res_paths[p] = true
				out.append({"name": cname, "resource": res, "path": p, "source": "project", "ownership": "project"})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: int = _ownership_rank(String(a.get("ownership", "project")))
		var rb: int = _ownership_rank(String(b.get("ownership", "project")))
		if ra != rb:
			return ra < rb
		return String(a["name"]) < String(b["name"])
	)
	return out


## Собирает способности данного актора строго по явным ссылкам ASC (`initial_abilities` / granted specs),
## и опционально добавляет библиотеку проекта с пометкой `ownership = "project"`.
static func get_actor_abilities(
	actor_ctx: Dictionary,
	resource_index: PFStudioResourceIndex = null,
	include_project_library: bool = false,
	scene_root: Node = null
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen_paths: Dictionary = {}
	var seen_ids: Dictionary = {}
	var asc: Node = actor_ctx.get("ability_system", null) as Node
	if asc != null and is_instance_valid(asc):
		var init_v: Variant = asc.get("initial_abilities")
		if init_v is Array:
			for ab_v in (init_v as Array):
				var ab: Resource = ab_v as Resource
				if ab != null:
					var aid: String = String(ab.get("ability_id"))
					var own: String = _classify_actor_ownership(ab, scene_root)
					seen_ids[aid] = true
					if ab.resource_path != "":
						seen_paths[ab.resource_path] = true
					out.append({
						"id": aid,
						"display_name": _res_label(ab, aid),
						"resource": ab,
						"path": ab.resource_path,
						"source": own,
						"ownership": own,
					})
		if asc.has_method("get_granted_abilities"):
			for spec_v in asc.call("get_granted_abilities"):
				if spec_v is Object:
					var def_res: Resource = (spec_v as Object).get("definition") as Resource
					if def_res != null:
						var gid: String = String(def_res.get("ability_id"))
						if not seen_ids.has(gid):
							var own_g: String = _classify_actor_ownership(def_res, scene_root)
							seen_ids[gid] = true
							if def_res.resource_path != "":
								seen_paths[def_res.resource_path] = true
							out.append({
								"id": gid,
								"display_name": _res_label(def_res, gid),
								"resource": def_res,
								"path": def_res.resource_path,
								"source": own_g,
								"ownership": own_g,
							})
	if include_project_library and resource_index != null:
		for e in resource_index.query("", "Gameplay"):
			var tp: String = String(e["type_name"])
			if tp != "PFGameplayAbility" and tp != "PFCombatAbility" and tp != "PFRangedCombatAbility" and tp != "PFPassiveRegenerationAbility":
				continue
			var p: String = String(e["path"])
			if seen_paths.has(p):
				continue
			var ab2: Resource = ResourceLoader.load(p)
			if ab2 != null:
				var aid2: String = String(ab2.get("ability_id"))
				if not seen_ids.has(aid2) or p != "":
					seen_paths[p] = true
					out.append({
						"id": aid2,
						"display_name": _res_label(ab2, aid2),
						"resource": ab2,
						"path": p,
						"source": "project",
						"ownership": "project",
					})
	return out


## Собирает атаки и комбо-граф строго по явным ссылкам `PFCombatComponent` (`initial_attacks`, `combo_definition`),
## а проектные ресурсы добавляет только с явной пометкой `ownership = "project"`.
static func get_actor_combat_resources(
	actor_ctx: Dictionary,
	resource_index: PFStudioResourceIndex = null,
	include_project_library: bool = true,
	scene_root: Node = null
) -> Dictionary:
	var attacks: Array[Dictionary] = []
	var combos: Array[Dictionary] = []
	var seen_a_paths: Dictionary = {}
	var seen_c_paths: Dictionary = {}
	var cmb: Node = actor_ctx.get("combat_component", null) as Node
	if cmb != null and is_instance_valid(cmb):
		var init_a: Variant = cmb.get("initial_attacks")
		if init_a is Array:
			for a_v in (init_a as Array):
				var ar: Resource = a_v as Resource
				if ar != null:
					var aid: String = String(ar.get("attack_id"))
					var own: String = _classify_actor_ownership(ar, scene_root)
					if ar.resource_path != "":
						seen_a_paths[ar.resource_path] = true
					attacks.append({
						"id": aid,
						"display_name": _res_label(ar, aid),
						"resource": ar,
						"path": ar.resource_path,
						"source": own,
						"ownership": own,
					})
		var ic: Variant = cmb.get("combo_definition")
		if ic is Resource:
			var cr: Resource = ic as Resource
			var cid: String = String(cr.get("combo_id"))
			var own_c: String = _classify_actor_ownership(cr, scene_root)
			if cr.resource_path != "":
				seen_c_paths[cr.resource_path] = true
			combos.append({
				"id": cid,
				"display_name": _res_label(cr, cid),
				"resource": cr,
				"path": cr.resource_path,
				"source": own_c,
				"ownership": own_c,
			})

	if include_project_library and resource_index != null:
		for e in resource_index.query("", "Combat", "PFAttackDefinition"):
			var p: String = String(e["path"])
			if seen_a_paths.has(p):
				continue
			var ar2: Resource = ResourceLoader.load(p)
			if ar2 != null:
				seen_a_paths[p] = true
				attacks.append({
					"id": String(ar2.get("attack_id")),
					"display_name": _res_label(ar2, String(e["display_name"])),
					"resource": ar2,
					"path": p,
					"source": "project",
					"ownership": "project",
				})
		for e2 in resource_index.query("", "Combat", "PFComboDefinition"):
			var p2: String = String(e2["path"])
			if seen_c_paths.has(p2):
				continue
			var cr2: Resource = ResourceLoader.load(p2)
			if cr2 != null:
				seen_c_paths[p2] = true
				combos.append({
					"id": String(cr2.get("combo_id")),
					"display_name": _res_label(cr2, String(e2["display_name"])),
					"resource": cr2,
					"path": p2,
					"source": "project",
					"ownership": "project",
				})

	return {"attacks": attacks, "combos": combos}


# ============================================================================== ВНУТРЕННИЙ ПОИСК ГРАНИЦ АКТОРА
static func _find_actor_root(node: Node) -> Node:
	if node == null or not is_instance_valid(node):
		return null

	# 1. Начинаем с компонента (учитывая явный нестандартный owner_actor_path) либо с самого узла-подконтейнера (например Visuals/Gameplay)
	var cur: Node = node
	if _is_component_node(node):
		cur = node.get_parent()
		var oap: Variant = node.get("owner_actor_path")
		if oap is NodePath and not (oap as NodePath).is_empty():
			var oap_str: String = String(oap as NodePath)
			var target: Node = node.get_node_or_null(oap as NodePath)
			if target != null and is_instance_valid(target) and not (target is Window) and not (target is Viewport):
				if oap_str != "..":
					return target
				cur = target
		if cur == null or cur is Window or cur is Viewport:
			return node
	else:
		# Обычный узел-контейнер сцены (например ArenaRoot с несколькими акторами) не поднимается и не становится чужим актором
		if _is_multi_actor_container(node) or not _subtree_has_any_pf_component(node):
			return node

	# Поднимаемся сквозь промежуточные контейнеры (например Visuals/Gameplay/Hurtboxes),
	# но строго ОСТАНАВЛИВАЕМСЯ на границе актора (PhysicsBody2D, scene_file_path, конфликт доменов или контейнер с несколькими акторами)!
	while cur != null and not (cur is Window) and not (cur is Viewport):
		if cur is PhysicsBody2D or cur.scene_file_path != "":
			return cur
		var par: Node = cur.get_parent()
		if par == null or par is Window or par is Viewport:
			return cur
		if _is_multi_actor_container(par):
			return cur
		var cur_doms: Dictionary = _get_subtree_domains(cur, null)
		var par_other_doms: Dictionary = _get_subtree_domains(par, cur)
		# Если у родителя конфликт по тем же первичным доменам (например Boss -> Turret) — СТОП на cur!
		if _domains_conflict(cur_doms, par_other_doms):
			return cur
		# Поднимаемся к родителю, если родитель — PhysicsBody2D / сцена / имеет дополняющие домены (например Visuals + Gameplay)
		if (par is PhysicsBody2D or par.scene_file_path != "") and not _is_multi_actor_container(par):
			cur = par
			continue
		if not par_other_doms.is_empty():
			cur = par
			continue
		# Если сам cur — компонент (например вложенный PFHurtbox2D внутри другого компонента), поднимаемся
		if _is_component_node(cur):
			cur = par
			continue
		# Если par — корень сцены (без нескольких акторов) и cur — обычный узел-папка (Visuals), поднимаемся на корень
		if (par.get_parent() == null or par.get_parent() is Window) and not _has_independent_actor_children(par, cur):
			cur = par
			continue
		break
	return cur


static func _collect_actor_owned_nodes(actor_root: Node, current: Node, out: Array[Node]) -> void:
	if current == null or not is_instance_valid(current):
		return
	out.append(current)
	var root_direct_doms: Dictionary = _get_direct_component_domains(actor_root)
	var multi_child_actors: bool = _is_multi_actor_container(current)
	for ch in current.get_children():
		if ch == null or not is_instance_valid(ch):
			continue
		if _is_component_node(ch):
			_collect_actor_owned_nodes(actor_root, ch, out)
			continue
		# НЕ спускаемся в независимого дочернего актора (PhysicsBody2D, инстанс сцены, контейнер со своими доменами)!
		if _is_independent_child_actor(ch, actor_root, current, root_direct_doms, multi_child_actors):
			continue
		_collect_actor_owned_nodes(actor_root, ch, out)


static func _is_independent_child_actor(
	ch: Node,
	actor_root: Node,
	parent_node: Node,
	root_direct_doms: Dictionary,
	parent_is_multi_actor: bool
) -> bool:
	if ch is Viewport or ch is Window:
		return true
	var ch_has_pf: bool = _subtree_has_any_pf_component(ch)
	if not ch_has_pf:
		return false
	# Любой дочерний PhysicsBody2D или инстанс отдельной .tscn сцены с PF-компонентами — отдельный актор!
	if ch is PhysicsBody2D or ch.scene_file_path != "":
		return true
	# Если родитель содержит несколько независимых акторов (например Enemies -> Enemy1, Enemy2) — каждый ребёнок отдельный!
	if parent_is_multi_actor:
		return true
	var ch_doms: Dictionary = _get_subtree_domains(ch, null)
	# Если actor_root сам владеет тем же первичным доменом (Boss с Combat -> Turret с Combat) — это отдельный вложенный актор!
	if _domains_conflict(root_direct_doms, ch_doms):
		return true
	# Если parent_node НЕ является PhysicsBody2D/сценой, НЕ имеет прямых PF-компонентов и у ch есть несколько первичных доменов
	# (например Level -> PlainActorNode2D с Controller + Combat), то PlainActorNode2D — самостоятельный актор!
	if parent_node == actor_root and root_direct_doms.is_empty() and not (actor_root is PhysicsBody2D) and actor_root.scene_file_path == "":
		var sibling_doms: Dictionary = _get_subtree_domains(actor_root, ch)
		if sibling_doms.is_empty() and _count_primary_domains(ch_doms) >= 2:
			return true
		if _domains_conflict(ch_doms, sibling_doms):
			return true
	return false


static func _is_multi_actor_container(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var actor_like_children: int = 0
	var seen_domains: Dictionary = {}
	for ch in node.get_children():
		if _is_component_node(ch) or ch is Viewport or ch is Window:
			continue
		if not _subtree_has_any_pf_component(ch):
			continue
		if ch is PhysicsBody2D or ch.scene_file_path != "":
			actor_like_children += 1
			if actor_like_children >= 2:
				return true
			continue
		var d: Dictionary = _get_subtree_domains(ch, null)
		if _domains_conflict(seen_domains, d):
			return true
		for k in d.keys():
			seen_domains[k] = true
		if _count_primary_domains(d) >= 2:
			actor_like_children += 1
			if actor_like_children >= 2:
				return true
	return false


static func _has_independent_actor_children(node: Node, exclude_child: Node) -> bool:
	for ch in node.get_children():
		if ch == exclude_child or _is_component_node(ch):
			continue
		if (ch is PhysicsBody2D or ch.scene_file_path != "") and _subtree_has_any_pf_component(ch):
			return true
	return false


static func _resolve_linked_component_paths(res: Dictionary, hurtboxes: Array[Node]) -> void:
	var ctrl: Node = res["anim_controller"] as Node
	if ctrl != null and is_instance_valid(ctrl):
		var path_map := {
			"animator": "animator_path",
			"skeleton": "skeleton_path",
			"skin": "skin_path",
			"foot_ik": "foot_stepper_path",
			"head_look": "head_look_path",
			"proc_rig": "procedural_rig_path",
		}
		for rk in path_map.keys():
			if res[rk] == null:
				var np_v: Variant = ctrl.get(String(path_map[rk]))
				if np_v is NodePath and not (np_v as NodePath).is_empty():
					var target: Node = ctrl.get_node_or_null(np_v as NodePath)
					if target != null and is_instance_valid(target):
						res[rk] = target

	var sk_owner: Node = res["skin"] as Node
	if sk_owner != null and is_instance_valid(sk_owner) and res["skeleton"] == null:
		var np_s: Variant = sk_owner.get("skeleton_path")
		if np_s is NodePath and not (np_s as NodePath).is_empty():
			var t_sk: Node = sk_owner.get_node_or_null(np_s as NodePath)
			if t_sk != null and is_instance_valid(t_sk):
				res["skeleton"] = t_sk

	var anim_owner: Node = res["animator"] as Node
	if anim_owner != null and is_instance_valid(anim_owner) and res["skeleton"] == null:
		var np_a: Variant = anim_owner.get("skeleton_path")
		if np_a is NodePath and not (np_a as NodePath).is_empty():
			var t_sk2: Node = anim_owner.get_node_or_null(np_a as NodePath)
			if t_sk2 != null and is_instance_valid(t_sk2):
				res["skeleton"] = t_sk2

	var cmb: Node = res["combat_component"] as Node
	if cmb != null and is_instance_valid(cmb):
		if res["ability_system"] == null:
			var np_asc: Variant = cmb.get("ability_system_path")
			if np_asc is NodePath and not (np_asc as NodePath).is_empty():
				var t_asc: Node = cmb.get_node_or_null(np_asc as NodePath)
				if t_asc != null and is_instance_valid(t_asc):
					res["ability_system"] = t_asc
		if res["anim_controller"] == null:
			var np_ac: Variant = cmb.get("animation_controller_path")
			if np_ac is NodePath and not (np_ac as NodePath).is_empty():
				var t_ac: Node = cmb.get_node_or_null(np_ac as NodePath)
				if t_ac != null and is_instance_valid(t_ac):
					res["anim_controller"] = t_ac

	for hb in hurtboxes:
		if res["ability_system"] == null and is_instance_valid(hb):
			var np_h: Variant = hb.get("ability_system_path")
			if np_h is NodePath and not (np_h as NodePath).is_empty():
				var t_asc2: Node = hb.get_node_or_null(np_h as NodePath)
				if t_asc2 != null and is_instance_valid(t_asc2):
					res["ability_system"] = t_asc2


static func _get_component_domain(n: Node) -> String:
	if PFStudioModuleBridge.is_script_class(n, "PFAnimationController2D") or PFStudioModuleBridge.is_script_class(n, "PFPixelSkeleton2D") or PFStudioModuleBridge.is_script_class(n, "PFPixelSkin2D") or PFStudioModuleBridge.is_script_class(n, "PFLayeredAnimator2D"):
		return "anim"
	if PFStudioModuleBridge.is_script_class(n, "PFAbilitySystemComponent"):
		return "gas"
	if PFStudioModuleBridge.is_script_class(n, "PFCombatComponent"):
		return "combat"
	if PFStudioModuleBridge.is_script_class(n, "PFHurtbox2D"):
		return "hurtbox"
	return ""


static func _get_direct_component_domains(n: Node) -> Dictionary:
	var doms: Dictionary = {}
	if n == null or not is_instance_valid(n):
		return doms
	var self_d: String = _get_component_domain(n)
	if self_d != "":
		doms[self_d] = true
	for ch in n.get_children():
		var d: String = _get_component_domain(ch)
		if d != "":
			doms[d] = true
	return doms


static func _get_subtree_domains(n: Node, exclude_branch: Node, depth: int = 0) -> Dictionary:
	var doms: Dictionary = {}
	if n == null or not is_instance_valid(n) or depth > 6:
		return doms
	var self_d: String = _get_component_domain(n)
	if self_d != "":
		doms[self_d] = true
	for ch in n.get_children():
		if ch == exclude_branch or ch is Viewport or ch is Window:
			continue
		var d: String = _get_component_domain(ch)
		if d != "":
			doms[d] = true
		elif not (ch is PhysicsBody2D) and ch.scene_file_path == "":
			var sub_d: Dictionary = _get_subtree_domains(ch, null, depth + 1)
			for k in sub_d.keys():
				doms[k] = true
	return doms


static func _domains_conflict(a: Dictionary, b: Dictionary) -> bool:
	for k in ["anim", "gas", "combat"]:
		if a.has(k) and b.has(k):
			return true
	return false


static func _count_primary_domains(d: Dictionary) -> int:
	var c: int = 0
	for k in ["anim", "gas", "combat"]:
		if d.has(k):
			c += 1
	return c


static func _subtree_has_any_pf_component(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if _is_component_node(n):
		return true
	for ch in n.get_children():
		if _subtree_has_any_pf_component(ch):
			return true
	return false


static func _is_component_node(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	for cls in COMPONENT_CLASSES:
		if PFStudioModuleBridge.is_script_class(n, String(cls)):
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


static func _classify_actor_ownership(res: Resource, scene_root: Node) -> String:
	if res == null or scene_root == null or not is_instance_valid(scene_root):
		return "actor"
	var owners: Array[String] = find_resource_owners_in_scene(res, scene_root)
	return "shared" if owners.size() >= 2 else "actor"


static func _matches_res(candidate: Variant, target: Resource, target_path: String) -> bool:
	if not (candidate is Resource):
		return false
	var cr: Resource = candidate as Resource
	if cr == target:
		return true
	if target_path != "" and cr.resource_path == target_path:
		return true
	return false


static func _ownership_rank(own: String) -> int:
	match own:
		"explicit": return 0
		"actor": return 1
		"shared": return 2
		"manifest": return 3
		_: return 4


static func _res_label(res: Resource, fallback: String) -> String:
	var dn: Variant = res.get("display_name")
	if dn is String and String(dn).strip_edges() != "":
		return String(dn)
	if res.resource_name != "":
		return res.resource_name
	return fallback
