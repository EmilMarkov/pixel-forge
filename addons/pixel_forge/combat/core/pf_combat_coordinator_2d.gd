@tool
class_name PFCombatCoordinator2D
extends Node
## Опциональный сценовый координатор многоакторного боевого тика (Pixel Forge v5.1.1, §§30-35, 56).
##
## Назначение:
## - НЕ является обязательным глобальным singleton — добавляется в сцену или на арену по необходимости;
## - Устраняет зависимость исхода взаимных атак, одновременного парирования и пересечения снарядов от порядка узлов в Scene Tree!
## - Исполняет строгий пофазный боевой тик:
##     1. Захват согласованных геометрических снимков всех Hurtboxes (PFHurtboxSnapshot);
##     2. `begin_combat_tick(dt)` для всех зарегистрированных акторов в детерминированном порядке по `stable_actor_key`;
##     3. `advance_attacks_and_collect_candidates(all_snapshots)` + сбор кандидатов от всех зарегистрированных PFProjectile2D;
##     4. Единая детерминированная сортировка всех операций боя:
##        `estimated_contact_time ASC -> attack_priority DESC -> hitbox_priority DESC -> hurtbox_priority DESC ->
##         source_stable_id ASC -> target_stable_id ASC -> attack_instance_id ASC -> window_occurrence_id ASC -> candidate_id ASC`;
##     5. Последовательное авторитетное разрешение через `PFHitResolver.resolve_hit(req)` с проверкой смерти/отмены после каждого удара;
##     6. `finalize_combat_tick()` для всех акторов (буфер ввода после Hit Confirm, естественное завершение атак, Frame Inspector).

signal coordinated_tick_completed(tick: int, resolved_count: int)

enum CoordinatorSimulationMode {
	PHYSICS_PROCESS = 0, ## Автоматический пофазный шаг в _physics_process
	MANUAL = 1,          ## Ручное управление через step_coordinated_tick(dt)
}

@export var simulation_mode: CoordinatorSimulationMode = CoordinatorSimulationMode.PHYSICS_PROCESS
@export var auto_discover_scene_components: bool = false
@export var include_unregistered_scene_hurtboxes: bool = true

var _components: Array[PFCombatComponent] = []
var _projectiles: Array[PFProjectile2D] = []
var _unowned_hurtbox_snapshots: Dictionary = {} # hb_iid -> PFHurtboxSnapshot
var _coordinator_tick: int = 0
var _world_time: float = 0.0
var _last_tick_cpu_usec: int = 0
var _last_resolved_results: Array[PFHitResult] = []
var _last_operation_log: Array[Dictionary] = []


func get_world_time() -> float:
	return _world_time


func get_coordinator_tick() -> int:
	return _coordinator_tick


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group("pf_combat_coordinator")
	if auto_discover_scene_components:
		discover_scene_components()


func discover_scene_components() -> void:
	if not is_inside_tree():
		return
	for n in get_tree().get_nodes_in_group("pf_combat_component"):
		if n is PFCombatComponent:
			register_combat_component(n as PFCombatComponent)


func register_combat_component(cc: PFCombatComponent) -> void:
	if cc == null or not is_instance_valid(cc):
		return
	if not _components.has(cc):
		_components.append(cc)
	cc.simulation_mode = PFCombatComponent.CombatSimulationMode.COORDINATED


func unregister_combat_component(cc: PFCombatComponent, restore_mode: PFCombatComponent.CombatSimulationMode = PFCombatComponent.CombatSimulationMode.PHYSICS_PROCESS) -> void:
	if cc == null:
		return
	_components.erase(cc)
	if is_instance_valid(cc):
		cc.simulation_mode = restore_mode


func register_projectile(proj: PFProjectile2D) -> void:
	if proj == null or not is_instance_valid(proj):
		return
	if not _projectiles.has(proj):
		_projectiles.append(proj)
	proj.set_coordinated_mode(true)


func unregister_projectile(proj: PFProjectile2D) -> void:
	if proj == null:
		return
	_projectiles.erase(proj)
	if is_instance_valid(proj):
		proj.set_coordinated_mode(false)


func get_registered_components() -> Array[PFCombatComponent]:
	_prune_invalid()
	return _components.duplicate()


func get_registered_projectiles() -> Array[PFProjectile2D]:
	_prune_invalid()
	return _projectiles.duplicate()


## Захватывает начальные снимки поз всех Hurtboxes ДО первого боевого тика (удобно для детерминированных сцен и тестов!).
func snapshot_initial_poses() -> void:
	_prune_invalid()
	var sorted_comps: Array[PFCombatComponent] = _get_sorted_components()
	for cc in sorted_comps:
		cc.capture_hurtbox_snapshots(true, "initial_pose", _coordinator_tick)
	_capture_unowned_scene_hurtboxes(true, "initial_pose")


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or simulation_mode != CoordinatorSimulationMode.PHYSICS_PROCESS:
		return
	step_coordinated_tick(delta)


func step_coordinated_tick(raw_dt: float) -> Array[PFHitResult]:
	var t0_us: int = Time.get_ticks_usec()
	_last_resolved_results.clear()
	_last_operation_log.clear()
	if raw_dt <= 0.0 or is_nan(raw_dt) or is_inf(raw_dt):
		return _last_resolved_results

	_prune_invalid()
	_coordinator_tick += 1
	var world_tick_start: float = _world_time
	_world_time += raw_dt

	# Сортируем акторов строго по стабильному ключу (независимо от порядка узлов в Scene Tree! §34)
	var sorted_comps: Array[PFCombatComponent] = _get_sorted_components()

	# ФАЗА 1: Захват согласованных геометрических снимков ВСЕХ Hurtboxes до шага атак! (§§8, 31)
	var all_snapshots: Array = []
	var owned_hb_ids: Dictionary = {}
	for cc in sorted_comps:
		var snaps: Array[PFHurtboxSnapshot] = cc.capture_hurtbox_snapshots(false, "", _coordinator_tick)
		for s in snaps:
			all_snapshots.append(s)
			owned_hb_ids[s.hurtbox_instance_id] = true

	if include_unregistered_scene_hurtboxes:
		var extra_snaps: Array[PFHurtboxSnapshot] = _capture_unowned_scene_hurtboxes(false, "", owned_hb_ids)
		for es in extra_snaps:
			all_snapshots.append(es)

	# ФАЗА 2: Начало тика всех акторов в ЕДИНОМ мировом домене времени (§3.1)
	for cc in sorted_comps:
		if is_instance_valid(cc):
			cc.begin_combat_tick(raw_dt, true, world_tick_start, _coordinator_tick)

	# ФАЗА 3: Продвижение всех Attack Instances + Projectiles и сбор всех PFHitRequest
	# Каждая операция: { "req": PFHitRequest, "kind": "melee"|"projectile", "projectile": PFProjectile2D|null, "owner_cc": PFCombatComponent|null }
	var pending_ops: Array[Dictionary] = []
	for cc in sorted_comps:
		if not is_instance_valid(cc):
			continue
		var reqs: Array[PFHitRequest] = cc.advance_attacks_and_collect_candidates(all_snapshots)
		for r in reqs:
			r.compute_world_contact_quantized_key()
			pending_ops.append({
				"req": r,
				"kind": "melee",
				"projectile": null,
				"owner_cc": cc,
				"sort_time_key": r.world_contact_quantized_key,
			})

	# Снаряды участвуют в том же пофазном тике и едином мировом домене времени (§3.1, §56)!
	var sorted_projs: Array[PFProjectile2D] = _get_sorted_projectiles()
	for proj in sorted_projs:
		if not is_instance_valid(proj) or proj.is_despawned:
			continue
		var p_ops: Array[Dictionary] = proj.step_and_collect_requests(raw_dt, all_snapshots, world_tick_start, _coordinator_tick)
		for po in p_ops:
			var pr: PFHitRequest = po.get("req", null) as PFHitRequest
			if pr != null:
				pr.compute_world_contact_quantized_key()
				po["sort_time_key"] = pr.world_contact_quantized_key
			pending_ops.append(po)

	# ФАЗА 4: Единая детерминированная сортировка ВСЕХ боевых операций тика (строгое слабое упорядочение, §3.6)!
	pending_ops.sort_custom(_compare_operations_deterministic)

	# ФАЗА 5: Последовательное авторитетное разрешение (согласованность при смерти/парировании/отмене в середине тика! §32)
	for op in pending_ops:
		var req: PFHitRequest = op["req"] as PFHitRequest
		if req == null:
			continue
		var kind: String = String(op["kind"])
		var proj: PFProjectile2D = op.get("projectile", null) as PFProjectile2D

		if kind == "projectile":
			if proj == null or not is_instance_valid(proj) or proj.is_despawned:
				continue
			var pres: PFHitResult = PFHitResolver.resolve_hit(req)
			_last_resolved_results.append(pres)
			proj.apply_coordinated_hit_result(pres, req.candidate)
			_last_operation_log.append({
				"kind": "projectile",
				"source": req.source_stable_id,
				"target": req.candidate.target_stable_id if req.candidate != null else "",
				"contact_time": pres.estimated_contact_time,
				"outcome": pres.get_outcome_name(),
				"rejection_code": pres.rejection_code,
			})
			continue

		# Melee / ability attack
		if req.source_asc != null and is_instance_valid(req.source_asc) and req.source_asc.has_method("has_tag") and bool(req.source_asc.call("has_tag", "state.dead")):
			continue
		if req.attack_instance != null and req.attack_instance.is_terminated() and not req.allow_natural_completion_grace:
			continue
		var hres: PFHitResult = PFHitResolver.resolve_hit(req)
		_last_resolved_results.append(hres)
		var occ: PFCombatComponent = op.get("owner_cc", null) as PFCombatComponent
		if occ != null and is_instance_valid(occ):
			occ._last_hit_result = hres
		_last_operation_log.append({
			"kind": "melee",
			"source": req.source_stable_id,
			"target": req.candidate.target_stable_id if req.candidate != null else "",
			"contact_time": hres.estimated_contact_time,
			"attack_priority": req.attack_priority,
			"outcome": hres.get_outcome_name(),
			"rejection_code": hres.rejection_code,
		})

	# ФАЗА 6: Финализация тика всех акторов и снарядов (буфер ввода после Hit Confirm, естественное завершение атак, Frame Inspector)
	for proj in sorted_projs:
		if is_instance_valid(proj) and not proj.is_despawned:
			proj.finalize_coordinated_step()
	for cc in sorted_comps:
		if is_instance_valid(cc):
			cc.finalize_combat_tick()

	_last_tick_cpu_usec = Time.get_ticks_usec() - t0_us
	coordinated_tick_completed.emit(_coordinator_tick, _last_resolved_results.size())
	return _last_resolved_results


static func _compare_operations_deterministic(a: Dictionary, b: Dictionary) -> bool:
	var ra: PFHitRequest = a["req"] as PFHitRequest
	var rb: PFHitRequest = b["req"] as PFHitRequest
	if ra == null or rb == null:
		return ra != null
	# 1. Предвычисленный квантованный ключ МИРОВОГО времени контакта (100% транзитивное строгое слабое упорядочение! §3.1, §3.6)
	var ka: int = int(a.get("sort_time_key", ra.compute_world_contact_quantized_key()))
	var kb: int = int(b.get("sort_time_key", rb.compute_world_contact_quantized_key()))
	if ka != kb:
		return ka < kb
	# 2. Приоритет атаки (высший побеждает при одновременном контакте!)
	if ra.attack_priority != rb.attack_priority:
		return ra.attack_priority > rb.attack_priority
	var ca: PFHitCandidate = ra.candidate
	var cb: PFHitCandidate = rb.candidate
	# 3. Приоритет Hitbox
	var hpa: int = ca.hitbox_priority if ca != null else 10
	var hpb: int = cb.hitbox_priority if cb != null else 10
	if hpa != hpb:
		return hpa > hpb
	# 4. Приоритет Hurtbox
	var rpa: int = ca.hurtbox_priority if ca != null else 10
	var rpb: int = cb.hurtbox_priority if cb != null else 10
	if rpa != rpb:
		return rpa > rpb
	# 5. Стабильный идентификатор атакующего (НЕ зависит от порядка узлов в Scene Tree! §34)
	if ra.source_stable_id != rb.source_stable_id:
		return ra.source_stable_id < rb.source_stable_id
	# 6. Стабильный идентификатор цели
	var tsa: String = ca.target_stable_id if ca != null else ""
	var tsb: String = cb.target_stable_id if cb != null else ""
	if tsa != tsb:
		return tsa < tsb
	# 7. ID экземпляра атаки / окна / кандидата
	if ra.attack_instance_id != rb.attack_instance_id:
		return ra.attack_instance_id < rb.attack_instance_id
	if ra.window_occurrence_id != rb.window_occurrence_id:
		return ra.window_occurrence_id < rb.window_occurrence_id
	var cia: int = ca.candidate_id if ca != null else 0
	var cib: int = cb.candidate_id if cb != null else 0
	return cia < cib


func _get_sorted_components() -> Array[PFCombatComponent]:
	var arr: Array[PFCombatComponent] = []
	for cc in _components:
		if cc != null and is_instance_valid(cc):
			arr.append(cc)
	arr.sort_custom(func(a: PFCombatComponent, b: PFCombatComponent) -> bool:
		var ka: String = a.get_stable_actor_key()
		var kb: String = b.get_stable_actor_key()
		if ka != kb:
			return ka < kb
		return a.get_instance_id() < b.get_instance_id()
	)
	return arr


func _get_sorted_projectiles() -> Array[PFProjectile2D]:
	var arr: Array[PFProjectile2D] = []
	for p in _projectiles:
		if p != null and is_instance_valid(p) and not p.is_despawned:
			arr.append(p)
	arr.sort_custom(func(a: PFProjectile2D, b: PFProjectile2D) -> bool:
		if a.projectile_stable_id != b.projectile_stable_id:
			return a.projectile_stable_id < b.projectile_stable_id
		return a.get_instance_id() < b.get_instance_id()
	)
	return arr


func _capture_unowned_scene_hurtboxes(explicit_disc: bool, reason: String, owned_ids: Dictionary = {}) -> Array[PFHurtboxSnapshot]:
	var out: Array[PFHurtboxSnapshot] = []
	if not is_inside_tree():
		return out
	var seen_unowned: Dictionary = {}
	for hb_v in get_tree().get_nodes_in_group("pf_hurtbox_2d"):
		var hb := hb_v as PFHurtbox2D
		if hb == null or not is_instance_valid(hb):
			continue
		var iid: int = hb.get_instance_id()
		if owned_ids.has(iid):
			continue
		seen_unowned[iid] = true
		var snap: PFHurtboxSnapshot = _unowned_hurtbox_snapshots.get(iid, null) as PFHurtboxSnapshot
		if snap == null:
			snap = PFHurtboxSnapshot.new()
			_unowned_hurtbox_snapshots[iid] = snap
		snap.capture_from_hurtbox(hb, _coordinator_tick, explicit_disc, reason)
		if snap.is_valid_for_query():
			out.append(snap)
	for existing_id in _unowned_hurtbox_snapshots.keys().duplicate():
		if not seen_unowned.has(existing_id):
			_unowned_hurtbox_snapshots.erase(existing_id)
	return out


func _prune_invalid() -> void:
	for i in range(_components.size() - 1, -1, -1):
		if _components[i] == null or not is_instance_valid(_components[i]):
			_components.remove_at(i)
	for i in range(_projectiles.size() - 1, -1, -1):
		var p: PFProjectile2D = _projectiles[i]
		if p == null or not is_instance_valid(p) or p.is_despawned:
			_projectiles.remove_at(i)


func get_debug_dict() -> Dictionary:
	return {
		"coordinator_tick": _coordinator_tick,
		"component_count": _components.size(),
		"projectile_count": _projectiles.size(),
		"last_tick_cpu_usec": _last_tick_cpu_usec,
		"last_resolved_count": _last_resolved_results.size(),
		"last_operations": _last_operation_log.duplicate(true),
	}
