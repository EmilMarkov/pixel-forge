class_name GameplayV501QASuite
extends RefCounted
## Целевой регрессионный, стрессовый и профилировочный QA-набор Pixel Forge v5.0.1 (§§39-48, §58).
## Каждая группа проверяет точные числовые инварианты и выводит детальную диагностику при любом отклонении.


class PartialRefundAbility extends PFGameplayAbility:
	var refund_ratio: float = 0.5
	var refund_calls: int = 0

	func _on_refund(instance: RefCounted, asc: Node, _spent_costs: Dictionary) -> void:
		refund_calls += 1
		asc.call("refund_ability_costs", instance, refund_ratio, false)


static func run_all(lab: Node) -> void:
	_qa_g14_transaction_and_atomic_commit(lab)
	_qa_g15_ownership_and_lifecycle(lab)
	_qa_g16_effect_lifecycle_and_cooldowns(lab)
	_qa_g17_resource_mathematics(lab)
	_qa_g18_timing_semantics_multi_hz(lab)
	_qa_g19_deterministic_rng_multi_hz(lab)
	_qa_g20_reactive_chains_and_isolation(lab)
	_qa_g21_combat_readiness_and_showcase(lab)
	_qa_g22_stress_10000_ops(lab)
	_qa_g23_subsystem_profiler(lab)
	_qa_g24_v51_gas_integration_fixes(lab)


static func _make_asc(lab: Node, nm: String, max_hp: float = 100.0, def_val: float = 0.0) -> Dictionary:
	var n := Node2D.new()
	n.name = nm
	lab.add_child(n)
	var asc := PFAbilitySystemComponent.new()
	asc.name = nm + "_ASC"
	asc.stable_actor_id = nm
	asc.auto_bind_animation = false
	asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	n.add_child(asc)
	asc.attributes.initialize_from_definitions(
		PFStandardAbilityLibrary.make_standard_actor_attributes(max_hp, 100.0, 60.0, 100.0, 20.0, def_val)
	)
	PFStandardAbilityLibrary.register_all_standard_cues(asc.cue_manager)
	return {"node": n, "asc": asc}


static func _report_group(lab: Node, title: String, checks: Dictionary) -> void:
	var fails: Array[String] = []
	for k in checks.keys():
		if not bool(checks[k]):
			fails.append(String(k))
	var ok: bool = fails.is_empty()
	var detail: String = "ALL %d PASS" % checks.size() if ok else ("FAILED=[%s]" % ", ".join(fails))
	lab.call("_qa_check", ok, "%s: %s" % [title, detail])


# ============================================================================== G14: TRANSACTION & ATOMIC COMMIT QA (§39 — 12 SCENARIOS)
static func _qa_g14_transaction_and_atomic_commit(lab: Node) -> void:
	var checks: Dictionary = {}

	# 1. Reentrant Commit inside attribute_changed (Initial=100, Cost=20 -> Final=80, Commit=1, CD=1)
	var r1 := _make_asc(lab, "Tx1")
	var a1: PFAbilitySystemComponent = r1["asc"]
	var ab1 := PFGameplayAbility.new()
	ab1.ability_id = "tx_ab1"
	ab1.costs = {"stamina": 20.0}
	ab1.cooldown_sec = 2.0
	ab1.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab1.duration_sec = 2.0
	a1.grant_ability(ab1)
	var act1 := a1.try_activate_ability("tx_ab1")
	var inst1 := a1.get_active_ability_instance(act1.activation_id)
	var st1 := {"fired": false, "re_reason": -1, "cd_cnt": 0, "commit_cnt": 0}
	a1.cooldown_started.connect(func(_t: String, _d: float, _h: int) -> void: st1["cd_cnt"] += 1)
	a1.ability_committed.connect(func(_i: PFAbilityInstance) -> void: st1["commit_cnt"] += 1)
	a1.attributes.attribute_changed.connect(func(info: Dictionary) -> void:
		if not bool(st1["fired"]) and String(info["attribute_id"]) == "stamina":
			st1["fired"] = true
			var rr := inst1.commit_ex()
			st1["re_reason"] = int(rr.failure_reason)
	)
	var c1 := inst1.commit_ex()
	checks["1_recommit_attr_changed"] = (
		c1.success
		and absf(a1.get_attribute_value("stamina") - 80.0) < 0.001
		and int(st1["re_reason"]) == int(PFActivationResult.FailureReason.COMMIT_IN_PROGRESS)
		and int(st1["commit_cnt"]) == 1
		and int(st1["cd_cnt"]) == 1
	)
	(r1["node"] as Node).free()

	# 2. Reentrant Commit inside resource_spent
	var r2 := _make_asc(lab, "Tx2")
	var a2: PFAbilitySystemComponent = r2["asc"]
	a2.grant_ability(ab1)
	var act2 := a2.try_activate_ability("tx_ab1")
	var inst2 := a2.get_active_ability_instance(act2.activation_id)
	var st2 := {"fired": false, "re_ok": true, "re_reason": -1}
	a2.attributes.resource_spent.connect(func(attr: String, _amt: float, _rem: float, _src: String) -> void:
		if not bool(st2["fired"]) and attr == "stamina":
			st2["fired"] = true
			var rr := inst2.commit_ex()
			st2["re_ok"] = rr.success
			st2["re_reason"] = int(rr.failure_reason)
	)
	inst2.commit_ex()
	checks["2_recommit_resource_spent"] = (
		absf(a2.get_attribute_value("stamina") - 80.0) < 0.001
		and not bool(st2["re_ok"])
		and int(st2["re_reason"]) == int(PFActivationResult.FailureReason.COMMIT_IN_PROGRESS)
	)
	(r2["node"] as Node).free()

	# 3. Reentrant Commit inside cooldown_started
	var r3 := _make_asc(lab, "Tx3")
	var a3: PFAbilitySystemComponent = r3["asc"]
	a3.grant_ability(ab1)
	var act3 := a3.try_activate_ability("tx_ab1")
	var inst3 := a3.get_active_ability_instance(act3.activation_id)
	var st3 := {"fired": false, "re_ok": true, "re_reason": -1}
	a3.cooldown_started.connect(func(_t: String, _d: float, _h: int) -> void:
		if not bool(st3["fired"]):
			st3["fired"] = true
			var rr := inst3.commit_ex()
			st3["re_ok"] = rr.success
			st3["re_reason"] = int(rr.failure_reason)
	)
	inst3.commit_ex()
	checks["3_recommit_cooldown_started"] = (
		absf(a3.get_attribute_value("stamina") - 80.0) < 0.001
		and not bool(st3["re_ok"])
		and int(st3["re_reason"]) == int(PFActivationResult.FailureReason.COMMIT_IN_PROGRESS)
	)
	(r3["node"] as Node).free()

	# 4. Cancel during cost spending (Model 1: commits -> immediately cancels + FULL_REFUND_ON_CANCEL!)
	var r4 := _make_asc(lab, "Tx4")
	var a4: PFAbilitySystemComponent = r4["asc"]
	var ab4 := PFGameplayAbility.new()
	ab4.ability_id = "tx_cancel_commit"
	ab4.costs = {"stamina": 25.0}
	ab4.cooldown_sec = 2.0
	ab4.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab4.refund_policy = PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL
	ab4.refund_cooldown_on_cancel = true
	ab4.granted_tags_while_active = PackedStringArray(["state.casting"])
	ab4.duration_sec = 2.0
	a4.grant_ability(ab4)
	var act4 := a4.try_activate_ability("tx_cancel_commit")
	var inst4 := a4.get_active_ability_instance(act4.activation_id)
	a4.attributes.resource_spent.connect(func(_at: String, _am: float, _rm: float, _sr: String) -> void:
		a4.cancel_ability_instance(inst4.activation_id, "cancelled_during_spend")
	)
	var c4 := inst4.commit_ex()
	checks["4_cancel_during_spend"] = (
		not c4.success
		and c4.failure_reason == PFActivationResult.FailureReason.ABILITY_CANCELLED
		and inst4.state == PFAbilityInstance.State.CANCELLED
		and inst4.refunded
		and absf(a4.get_attribute_value("stamina") - 100.0) < 0.001
		and not bool(a4.get_cooldown_info("tx_cancel_commit")["active"])
		and a4.tags.get_active_handle_count() == 0
	)
	(r4["node"] as Node).free()

	# 5. Death during Commit (Health Cost = 100 kills owner -> state.dead, cancelled, _on_activate not run)
	var r5 := _make_asc(lab, "Tx5", 100.0)
	var a5: PFAbilitySystemComponent = r5["asc"]
	var ab5 := PFGameplayAbility.new()
	ab5.ability_id = "blood_sacrifice"
	ab5.costs = {"health": 100.0}
	ab5.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab5.duration_sec = 2.0
	a5.grant_ability(ab5)
	var act5_events := {"activated": 0}
	a5.ability_activated.connect(func(_i: PFAbilityInstance) -> void: act5_events["activated"] += 1)
	var res5 := a5.try_activate_ability("blood_sacrifice")
	checks["5_death_during_commit"] = (
		not res5.success
		and a5.has_tag("state.dead")
		and a5.get_active_ability_instances().is_empty()
		and int(act5_events["activated"]) == 0
	)
	(r5["node"] as Node).free()

	# 6. Failed multi-resource Commit (0 partial spend, 0 cooldown)
	var r6 := _make_asc(lab, "Tx6")
	var a6: PFAbilitySystemComponent = r6["asc"]
	var ab6 := PFGameplayAbility.new()
	ab6.ability_id = "multi_cost_fail"
	ab6.costs = {"stamina": 20.0, "mana": 90.0} # mana only 60!
	ab6.cooldown_sec = 5.0
	ab6.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab6.duration_sec = 2.0
	a6.grant_ability(ab6)
	a6.set_attribute_base_value("mana", 95.0) # temporarily allow activation? max_mana is 60, so set mana=60 and cost=55 -> drain before commit!
	ab6.costs = {"stamina": 20.0, "mana": 50.0}
	var act6 := a6.try_activate_ability("multi_cost_fail")
	var inst6 := a6.get_active_ability_instance(act6.activation_id)
	a6.set_attribute_base_value("mana", 10.0) # 7. Resource changed between activation and Commit!
	var c6 := inst6.commit_ex()
	checks["6_and_7_multi_fail_and_deferred_drain"] = (
		not c6.success
		and c6.failure_reason == PFActivationResult.FailureReason.INSUFFICIENT_RESOURCES
		and absf(a6.get_attribute_value("stamina") - 100.0) < 0.001
		and absf(a6.get_attribute_value("mana") - 10.0) < 0.001
		and not bool(a6.get_cooldown_info("multi_cost_fail")["active"])
	)
	(r6["node"] as Node).free()

	# 8. Two deferred Commits with shared cooldown group -> B rejected, 0 stamina spent by B!
	var r8 := _make_asc(lab, "Tx8")
	var a8: PFAbilitySystemComponent = r8["asc"]
	var ab8a := PFGameplayAbility.new()
	ab8a.ability_id = "shared_a"
	ab8a.costs = {"stamina": 15.0}
	ab8a.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab8a.cooldown_group_sec = 3.0
	ab8a.cooldown_group_tags = PackedStringArray(["cooldown.movement_grp"])
	ab8a.duration_sec = 2.0
	var ab8b := PFGameplayAbility.new()
	ab8b.ability_id = "shared_b"
	ab8b.costs = {"stamina": 15.0}
	ab8b.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab8b.cooldown_group_sec = 3.0
	ab8b.cooldown_group_tags = PackedStringArray(["cooldown.movement_grp"])
	ab8b.duration_sec = 2.0
	a8.grant_ability(ab8a)
	a8.grant_ability(ab8b)
	var act8a := a8.try_activate_ability("shared_a")
	var act8b := a8.try_activate_ability("shared_b")
	var c8a := a8.get_active_ability_instance(act8a.activation_id).commit_ex()
	var c8b := a8.get_active_ability_instance(act8b.activation_id).commit_ex()
	checks["8_shared_cd_deferred_commit_no_bypass"] = (
		c8a.success
		and not c8b.success
		and c8b.failure_reason == PFActivationResult.FailureReason.COOLDOWN_ACTIVE
		and absf(a8.get_attribute_value("stamina") - 85.0) < 0.001
	)
	(r8["node"] as Node).free()

	# 9, 10, 11. Double Refund protection, Cancel before Commit, Cancel after Commit (Resource vs CD refund separation)
	var r9 := _make_asc(lab, "Tx9")
	var a9: PFAbilitySystemComponent = r9["asc"]
	var ab9 := PFGameplayAbility.new()
	ab9.ability_id = "ref_sep"
	ab9.costs = {"mana": 20.0}
	ab9.cooldown_sec = 3.0
	ab9.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK
	ab9.refund_policy = PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL
	ab9.refund_cooldown_on_cancel = false # Resource refunded, Cooldown kept!
	ab9.duration_sec = 2.0
	a9.grant_ability(ab9)

	# 10. Cancel BEFORE Commit
	var act10 := a9.try_activate_ability("ref_sep")
	a9.cancel_ability_instance(act10.activation_id, "pre_commit_cancel")
	checks["10_cancel_before_commit"] = absf(a9.get_attribute_value("mana") - 60.0) < 0.001 and not bool(a9.get_cooldown_info("ref_sep")["active"])

	# 9 & 11. Cancel AFTER Commit + Double Refund attempt
	var act11 := a9.try_activate_ability("ref_sep")
	var inst11 := a9.get_active_ability_instance(act11.activation_id)
	inst11.commit_ex()
	a9.set_attribute_base_value("mana", 25.0) # spent 20 (60->40), then took -15 mana drain -> 25
	a9.cancel_ability_instance(inst11.activation_id, "post_commit_cancel")
	# Refund adds ONLY the committed 20 -> 45.0 (NOT restoring to 60!), cooldown stays active!
	var second_ref: Dictionary = a9.refund_ability_costs(inst11, 1.0, false)
	checks["9_and_11_exact_single_refund_cd_sep"] = (
		absf(a9.get_attribute_value("mana") - 45.0) < 0.001
		and second_ref.is_empty()
		and bool(a9.get_cooldown_info("ref_sep")["active"])
	)
	(r9["node"] as Node).free()

	# 12. Query state inside handler + Foreign ASC commit rejection
	var r12a := _make_asc(lab, "Tx12A")
	var r12b := _make_asc(lab, "Tx12B")
	var a12a: PFAbilitySystemComponent = r12a["asc"]
	var a12b: PFAbilitySystemComponent = r12b["asc"]
	a12a.grant_ability(ab1)
	var seen12 := {"ok": false}
	a12a.ability_committed.connect(func(i: PFAbilityInstance) -> void:
		seen12["ok"] = (
			i.commit_state == PFAbilityInstance.CommitState.COMMITTED
			and absf(a12a.get_attribute_value("stamina") - 80.0) < 0.001
			and bool(a12a.get_cooldown_info("tx_ab1")["active"])
			and i.commit_ex().failure_reason == PFActivationResult.FailureReason.ALREADY_COMMITTED
		)
	)
	var act12 := a12a.try_activate_ability("tx_ab1")
	var inst12 := a12a.get_active_ability_instance(act12.activation_id)
	var foreign_res := a12b.commit_ability_instance_ex(inst12)
	inst12.commit_ex()
	checks["12_handler_state_and_foreign_asc_reject"] = (
		bool(seen12["ok"])
		and not foreign_res.success
		and foreign_res.failure_reason == PFActivationResult.FailureReason.INVALID_ABILITY_INSTANCE
	)
	(r12a["node"] as Node).free()
	(r12b["node"] as Node).free()

	_report_group(lab, "G14 (v5.0.1 §39 Transaction & Atomic Commit QA)", checks)


# ============================================================================== G15: OWNERSHIP & LIFECYCLE QA (§40 — 12 SCENARIOS)
static func _qa_g15_ownership_and_lifecycle(lab: Node) -> void:
	var checks: Dictionary = {}

	# 1 & 2. Cancel inside tag_added (1st tag AND 2nd tag) -> 0 orphaned tag handles!
	var r1 := _make_asc(lab, "Own1")
	var a1: PFAbilitySystemComponent = r1["asc"]
	var ab_tags := PFGameplayAbility.new()
	ab_tags.ability_id = "own_tags"
	ab_tags.granted_tags_while_active = PackedStringArray(["state.attacking", "state.busy"])
	ab_tags.duration_sec = 2.0
	a1.grant_ability(ab_tags)
	var cb1 := func(t: String, _c: int, _s: String) -> void:
		if t == "state.attacking":
			a1.cancel_ability("own_tags", "cancel_on_tag1")
	a1.tags.tag_added.connect(cb1)
	var res1 := a1.try_activate_ability("own_tags")
	a1.tags.tag_added.disconnect(cb1)
	checks["1_cancel_in_tag1"] = (not res1.success and a1.tags.get_active_handle_count() == 0 and a1.get_active_ability_instances().is_empty())

	var cb2 := func(t: String, _c: int, _s: String) -> void:
		if t == "state.busy":
			a1.cancel_ability("own_tags", "cancel_on_tag2")
	a1.tags.tag_added.connect(cb2)
	var res2 := a1.try_activate_ability("own_tags")
	a1.tags.tag_added.disconnect(cb2)
	checks["2_cancel_in_tag2"] = (not res2.success and a1.tags.get_active_handle_count() == 0 and a1.get_active_ability_instances().is_empty())
	(r1["node"] as Node).free()

	# 3. Cancel inside self_effects_while_active creation -> 0 active effects, 0 mods, 0 tags!
	var r3 := _make_asc(lab, "Own3")
	var a3: PFAbilitySystemComponent = r3["asc"]
	var ab_eff := PFGameplayAbility.new()
	ab_eff.ability_id = "own_eff"
	ab_eff.duration_sec = 2.0
	ab_eff.self_effects_while_active.append(PFStandardAbilityLibrary.make_haste_effect(1.5, 4.0))
	a3.grant_ability(ab_eff)
	a3.effect_applied.connect(func(_h: int, eid: String, _s: int) -> void:
		if eid == "ge_haste":
			a3.cancel_ability("own_eff", "cancel_on_eff")
	)
	a3.try_activate_ability("own_eff")
	checks["3_cancel_in_effect_create"] = (
		a3.get_active_ability_instances().is_empty()
		and a3.get_active_effect_count() == 0
		and a3.attributes.get_active_modifier_count() == 0
		and a3.tags.get_active_handle_count() == 0
	)
	(r3["node"] as Node).free()

	# 4. Cancel inside cue_while_active creation -> 0 active cues!
	var r4 := _make_asc(lab, "Own4")
	var a4: PFAbilitySystemComponent = r4["asc"]
	var ab_cue := PFGameplayAbility.new()
	ab_cue.ability_id = "own_cue"
	ab_cue.duration_sec = 2.0
	ab_cue.cue_tag_while_active = "cue.haste"
	a4.grant_ability(ab_cue)
	a4.cue_manager.cue_added.connect(func(_ch: int, ct: String, _rc: int) -> void:
		if ct == "cue.haste":
			a4.cancel_ability("own_cue", "cancel_on_cue")
	)
	a4.try_activate_ability("own_cue")
	checks["4_cancel_in_cue_create"] = (
		a4.get_active_ability_instances().is_empty()
		and a4.cue_manager.get_active_cue_count() == 0
	)
	(r4["node"] as Node).free()

	# 5. Cancel inside animation launch (PFAnimationPlayerAdapter playback_started) -> 0 active anims!
	var r5 := _make_asc(lab, "Own5")
	var a5: PFAbilitySystemComponent = r5["asc"]
	var ap := AnimationPlayer.new()
	var lib5 := AnimationLibrary.new()
	var cl5 := Animation.new()
	cl5.length = 0.5
	lib5.add_animation(&"swing", cl5)
	ap.add_animation_library(&"", lib5)
	(r5["node"] as Node).add_child(ap)
	var ap_ad := PFAnimationPlayerAdapter.new(ap, r5["node"] as Node2D)
	a5.set_animation_adapter(ap_ad)
	var ab_anim := PFGameplayAbility.new()
	ab_anim.ability_id = "own_anim"
	ab_anim.animation_clip = "swing"
	a5.grant_ability(ab_anim)
	ap_ad.playback_started.connect(func(_l: String, _c: String, _iid: int) -> void:
		a5.cancel_ability("own_anim", "cancel_in_anim_start")
	)
	a5.try_activate_ability("own_anim")
	checks["5_cancel_in_anim_start"] = (a5.get_active_ability_instances().is_empty() and not ap.is_playing())
	(r5["node"] as Node).free()

	# 6, 7, 8. Post-cleanup task creation, post-cleanup handle registration, double cleanup (0 dup terminal events)
	var r6 := _make_asc(lab, "Own6")
	var a6: PFAbilitySystemComponent = r6["asc"]
	var term_cnt := {"ended": 0, "cancelled": 0}
	a6.ability_ended.connect(func(_i: PFAbilityInstance, _r: String) -> void: term_cnt["ended"] += 1)
	a6.ability_cancelled.connect(func(_i: PFAbilityInstance, _r: String) -> void: term_cnt["cancelled"] += 1)
	var ab6 := PFGameplayAbility.new()
	ab6.ability_id = "own_post"
	ab6.duration_sec = 2.0
	a6.grant_ability(ab6)
	var act6 := a6.try_activate_ability("own_post")
	var inst6 := a6.get_active_ability_instance(act6.activation_id)
	a6.cancel_ability_instance(inst6.activation_id, "first_cancel")
	a6.cancel_ability_instance(inst6.activation_id, "second_cancel")
	inst6.cleanup_all_owned_resources(true, "double_cleanup")
	var late_task := inst6.start_task(PFAbilityTasks.wait_delay(1.0))
	var late_th: int = a6.tags.add_tag_owned("state.leaked", "late")
	var late_tag_reg: bool = inst6.register_owned_tag(late_th)
	var late_eh: int = a6.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect())
	var late_eff_reg: bool = inst6.register_owned_effect(late_eh, a6)
	var late_ch: int = a6.add_gameplay_cue("cue.haste")
	var late_cue_reg: bool = inst6.register_owned_cue(late_ch)
	checks["6_7_8_post_cleanup_and_single_terminal"] = (
		late_task == null
		and not late_tag_reg and a6.tags.get_active_handle_count() == 0
		and not late_eff_reg and a6.get_active_effect_count() == 0
		and not late_cue_reg and a6.cue_manager.get_active_cue_count() == 0
		and int(term_cnt["ended"]) == 1 and int(term_cnt["cancelled"]) == 1
		and a6.post_cleanup_registration_blocks >= 4
	)
	(r6["node"] as Node).free()

	# 9. Post-cancel revalidation when CANCEL_PREVIOUS_AND_RESTART handler revokes ability!
	var r9 := _make_asc(lab, "Own9")
	var a9: PFAbilitySystemComponent = r9["asc"]
	var ab9 := PFGameplayAbility.new()
	ab9.ability_id = "retrig_rev"
	ab9.retrigger_policy = PFGameplayAbility.RetriggerPolicy.CANCEL_PREVIOUS_AND_RESTART
	ab9.duration_sec = 2.0
	a9.grant_ability(ab9)
	a9.try_activate_ability("retrig_rev")
	a9.ability_cancelled.connect(func(i: PFAbilityInstance, _rsn: String) -> void:
		if i.ability_id == "retrig_rev":
			a9.revoke_ability("retrig_rev", false)
	)
	var r9_retrig := a9.try_activate_ability("retrig_rev")
	checks["9_post_cancel_revalidation_revoke"] = (
		not r9_retrig.success
		and r9_retrig.failure_reason == PFActivationResult.FailureReason.MISSING_ABILITY
		and a9.get_active_ability_instances().is_empty()
	)
	(r9["node"] as Node).free()

	# 10. Old Dash A cleanup NEVER stops new Dash B (activation_id ownership + single impulse_stop!)
	var r10 := _make_asc(lab, "Own10")
	var a10: PFAbilitySystemComponent = r10["asc"]
	var dash_par := PFStandardAbilityLibrary.make_dash_ability()
	dash_par.costs = {}
	dash_par.cooldown_sec = 0.0
	dash_par.cooldown_group_sec = 0.0
	dash_par.blocked_tags = PackedStringArray()
	dash_par.retrigger_policy = PFGameplayAbility.RetriggerPolicy.ALLOW_PARALLEL
	a10.grant_ability(dash_par)
	var mov_state := {"active_id": 0, "stops_for_a": 0, "active_after_a_cancel": true}
	a10.movement_action_requested.connect(func(act: String, p: Dictionary) -> void:
		var aid: int = int(p.get("activation_id", 0))
		if act == "impulse_start":
			mov_state["active_id"] = aid
		elif act == "impulse_stop":
			if aid == int(mov_state.get("a_id", -1)):
				mov_state["stops_for_a"] += 1
			if aid == int(mov_state["active_id"]):
				mov_state["active_id"] = 0
	)
	var da := a10.try_activate_ability("dash")
	mov_state["a_id"] = da.activation_id
	var db := a10.try_activate_ability("dash")
	a10.cancel_ability_instance(da.activation_id, "old_dash_ended")
	checks["10_movement_owner_and_single_stop"] = (
		int(mov_state["stops_for_a"]) == 1
		and int(mov_state["active_id"]) == db.activation_id
	)
	(r10["node"] as Node).free()

	# 11. Shared stacking effect owned by TWO abilities (Lease semantics §17)
	var r11 := _make_asc(lab, "Own11")
	var a11: PFAbilitySystemComponent = r11["asc"]
	var shared_aura := PFGameplayEffect.new()
	shared_aura.effect_id = "ge_shared_aura"
	shared_aura.duration_policy = PFGameplayEffect.DurationPolicy.INFINITE
	shared_aura.stacking_policy = PFGameplayEffect.StackingPolicy.ADD_STACK
	shared_aura.max_stacks = 5
	shared_aura.granted_tags = PackedStringArray(["status.aura"])
	shared_aura.modifiers.append(PFAttributeModifier.make("attack_power", PFAttributeModifier.Operation.ADD, 10.0, 0, "", true))
	var aura_ab_a := PFGameplayAbility.new()
	aura_ab_a.ability_id = "aura_a"
	aura_ab_a.duration_sec = 5.0
	aura_ab_a.self_effects_while_active.append(shared_aura)
	var aura_ab_b := PFGameplayAbility.new()
	aura_ab_b.ability_id = "aura_b"
	aura_ab_b.duration_sec = 5.0
	aura_ab_b.self_effects_while_active.append(shared_aura)
	a11.grant_ability(aura_ab_a)
	a11.grant_ability(aura_ab_b)
	var ra := a11.try_activate_ability("aura_a")
	var rb := a11.try_activate_ability("aura_b")
	var atk_both: float = a11.get_attribute_value("attack_power") # 20 + 20 = 40
	a11.cancel_ability_instance(ra.activation_id, "end_a")
	var atk_only_b: float = a11.get_attribute_value("attack_power") # 20 + 10 = 30, STILL ALIVE!
	var still_has_aura: bool = a11.has_tag("status.aura") and a11.get_active_effect_count() == 1
	a11.cancel_ability_instance(rb.activation_id, "end_b")
	var atk_none: float = a11.get_attribute_value("attack_power") # 20
	checks["11_shared_stacking_lease_ownership"] = (
		absf(atk_both - 40.0) < 0.01
		and still_has_aura and absf(atk_only_b - 30.0) < 0.01
		and not a11.has_tag("status.aura") and a11.get_active_effect_count() == 0 and absf(atk_none - 20.0) < 0.01
	)
	(r11["node"] as Node).free()

	# 12. Instant Effect Result NEVER deletes unrelated Active Effect (§18, §40)
	var r12 := _make_asc(lab, "Own12")
	var a12: PFAbilitySystemComponent = r12["asc"]
	var real_h: int = a12.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect(1.3, 5.0))
	var inst_eff := PFStandardAbilityLibrary.make_heal_effect(5.0)
	var inst_ex: Dictionary = a12.apply_effect_spec_to_self_ex(a12.make_effect_spec(inst_eff))
	var inst_legacy: int = a12.apply_effect_to_self(inst_eff) # returns 1, real_h is >= 1001!
	a12.remove_effect_by_handle(inst_legacy) # MUST NOT remove real_h!
	checks["12_instant_result_no_handle_collision"] = (
		bool(inst_ex["success"]) and bool(inst_ex["is_instant"]) and int(inst_ex["active_effect_handle"]) == 0
		and real_h != inst_legacy
		and a12.get_active_effect(real_h) != null
		and a12.has_tag("status.haste")
	)
	(r12["node"] as Node).free()

	_report_group(lab, "G15 (v5.0.1 §40 Resource Ownership & Lifecycle QA)", checks)


# ============================================================================== G16: EFFECT LIFECYCLE, COOLDOWNS & DAMAGE CONTRACT QA (§41, §21, §53)
static func _qa_g16_effect_lifecycle_and_cooldowns(lab: Node) -> void:
	var checks: Dictionary = {}

	# 1. Remove inside tag_added
	var r1 := _make_asc(lab, "Eff1")
	var a1: PFAbilitySystemComponent = r1["asc"]
	var eff1 := PFGameplayEffect.new()
	eff1.effect_id = "ge_fragile_tag"
	eff1.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff1.duration_sec = 5.0
	eff1.granted_tags = PackedStringArray(["status.fragile1"])
	eff1.modifiers.append(PFAttributeModifier.make("attack_power", PFAttributeModifier.Operation.ADD, 40.0))
	eff1.modifiers.append(PFAttributeModifier.make("defense", PFAttributeModifier.Operation.ADD, 15.0))
	var app_cnt1 := {"n": 0}
	a1.effect_applied.connect(func(_h: int, id: String, _s: int) -> void:
		if id == "ge_fragile_tag": app_cnt1["n"] += 1
	)
	a1.tags.tag_added.connect(func(t: String, _c: int, _s: String) -> void:
		if t == "status.fragile1":
			for ae in a1.get_active_effects():
				if ae.effect_id == "ge_fragile_tag": a1.remove_effect_by_handle(ae.effect_handle, "in_tag_added")
	)
	var ex1: Dictionary = a1.apply_effect_spec_to_self_ex(a1.make_effect_spec(eff1))
	checks["1_rem_in_tag_added"] = (
		not bool(ex1["success"]) and a1.get_active_effect_count() == 0
		and a1.tags.get_active_handle_count() == 0 and a1.attributes.get_active_modifier_count() == 0
		and absf(a1.get_attribute_value("attack_power") - 20.0) < 0.01 and int(app_cnt1["n"]) == 0
	)
	(r1["node"] as Node).free()

	# 2. Remove inside cooldown_started
	var r2 := _make_asc(lab, "Eff2")
	var a2: PFAbilitySystemComponent = r2["asc"]
	var eff2 := PFGameplayEffect.new()
	eff2.effect_id = "ge_fragile_cd"
	eff2.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff2.duration_sec = 3.0
	eff2.granted_tags = PackedStringArray(["cooldown.fragile"])
	var app_cnt2 := {"n": 0}
	a2.effect_applied.connect(func(_h: int, id: String, _s: int) -> void:
		if id == "ge_fragile_cd": app_cnt2["n"] += 1
	)
	a2.cooldown_started.connect(func(t: String, _d: float, h: int) -> void:
		if t == "cooldown.fragile": a2.remove_effect_by_handle(h, "in_cd_started")
	)
	a2.apply_effect_to_self(eff2)
	checks["2_rem_in_cooldown_started"] = (
		a2.get_active_effect_count() == 0 and not a2.has_tag("cooldown.fragile")
		and not bool(a2.get_cooldown_info("cooldown.fragile")["active"]) and int(app_cnt2["n"]) == 0
	)
	(r2["node"] as Node).free()

	# 3. Remove inside attribute_changed
	var r3 := _make_asc(lab, "Eff3")
	var a3: PFAbilitySystemComponent = r3["asc"]
	var eff3 := PFGameplayEffect.new()
	eff3.effect_id = "ge_fragile_attr"
	eff3.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff3.duration_sec = 5.0
	eff3.granted_tags = PackedStringArray(["status.fragile3"])
	eff3.modifiers.append(PFAttributeModifier.make("attack_power", PFAttributeModifier.Operation.ADD, 35.0))
	var app_cnt3 := {"n": 0}
	a3.effect_applied.connect(func(_h: int, id: String, _s: int) -> void:
		if id == "ge_fragile_attr": app_cnt3["n"] += 1
	)
	a3.attributes.attribute_changed.connect(func(info: Dictionary) -> void:
		if String(info["source_id"]) == "ge_fragile_attr":
			for ae in a3.get_active_effects():
				if ae.effect_id == "ge_fragile_attr": a3.remove_effect_by_handle(ae.effect_handle, "in_attr")
	)
	a3.apply_effect_to_self(eff3)
	checks["3_rem_in_attr_changed"] = (
		a3.get_active_effect_count() == 0 and a3.attributes.get_active_modifier_count() == 0
		and a3.tags.get_active_handle_count() == 0 and absf(a3.get_attribute_value("attack_power") - 20.0) < 0.01
		and int(app_cnt3["n"]) == 0
	)
	(r3["node"] as Node).free()

	# 4 & 5. Remove on initial periodic execution & inside periodic tick -> 0 further ticks!
	var r4 := _make_asc(lab, "Eff4")
	var a4: PFAbilitySystemComponent = r4["asc"]
	var p_init := PFStandardAbilityLibrary.make_poison_effect(5.0, 2.0, 0.5, 1)
	p_init.effect_id = "ge_init_rem"
	p_init.execute_periodic_on_apply = true
	var p_ticks := {"init": 0, "mid": 0}
	a4.effect_periodic_executed.connect(func(h: int, id: String, idx: int) -> void:
		if id == "ge_init_rem":
			p_ticks["init"] += 1
			a4.remove_effect_by_handle(h, "rem_on_init")
		elif id == "ge_mid_rem":
			p_ticks["mid"] += 1
			if idx == 2:
				a4.remove_effect_by_handle(h, "rem_on_tick2")
	)
	a4.apply_effect_to_self(p_init)
	a4.step_gameplay_tick(2.5)
	var p_mid := PFStandardAbilityLibrary.make_poison_effect(5.0, 3.0, 0.5, 1)
	p_mid.effect_id = "ge_mid_rem"
	a4.apply_effect_to_self(p_mid)
	for _k in 6:
		a4.step_gameplay_tick(0.5)
	checks["4_and_5_rem_periodic_no_extra_ticks"] = (
		int(p_ticks["init"]) == 1 and int(p_ticks["mid"]) == 2
		and a4.get_active_effect_count() == 0 and a4.cue_manager.get_active_cue_count() == 0
	)
	(r4["node"] as Node).free()

	# 6. Re-apply same effect inside effect_removed -> new instance intact!
	var r6 := _make_asc(lab, "Eff6")
	var a6: PFAbilitySystemComponent = r6["asc"]
	var eff6 := PFStandardAbilityLibrary.make_haste_effect(1.5, 2.0)
	var re6 := {"done": false, "new_h": 0}
	a6.effect_removed.connect(func(_h: int, id: String, _rsn: String) -> void:
		if not bool(re6["done"]) and id == "ge_haste":
			re6["done"] = true
			re6["new_h"] = a6.apply_effect_to_self(eff6)
	)
	var h6a: int = a6.apply_effect_to_self(eff6)
	a6.remove_effect_by_handle(h6a, "manual_rem")
	checks["6_reapply_in_effect_removed"] = (
		int(re6["new_h"]) > 0 and int(re6["new_h"]) != h6a
		and a6.get_active_effect(int(re6["new_h"])) != null
		and a6.has_tag("status.haste") and absf(a6.get_attribute_value("movement_speed") - 150.0) < 0.1
	)
	(r6["node"] as Node).free()

	# 7, 8, 9. Target death during apply; Source destroyed during DoT; Target destroyed cleanly
	var r7s := _make_asc(lab, "Eff7Src")
	var r7t := _make_asc(lab, "Eff7Tgt", 30.0)
	var a7s: PFAbilitySystemComponent = r7s["asc"]
	var a7t: PFAbilitySystemComponent = r7t["asc"]
	var dot7 := PFStandardAbilityLibrary.make_poison_effect(5.0, 2.0, 0.5, 1)
	a7s.apply_effect_to_target(dot7, a7t)
	(r7s["node"] as Node).free() # Source destroyed mid-DoT!
	a7t.step_gameplay_tick(0.5)
	var survived_src_free: bool = absf(a7t.get_attribute_value("health") - 25.0) < 0.05
	var fatal_eff := PFStandardAbilityLibrary.make_damage_effect("ge_fatal", 100.0, "damage.physical", 0.0, 0.0, false)
	a7t.apply_effect_to_self(fatal_eff)
	var dead_clean: bool = a7t.has_tag("state.dead") and a7t.get_active_effect_count() == 0
	(r7t["node"] as Node).free()
	checks["7_8_9_death_and_actor_destruction"] = survived_src_free and dead_clean

	# 10. Cooldown API consistency (§21): non-cooldown untouched, dual-source cooldown_ended, scope reset!
	var r10 := _make_asc(lab, "Eff10")
	var a10: PFAbilitySystemComponent = r10["asc"]
	a10.grant_ability(PFStandardAbilityLibrary.make_dash_ability())
	a10.apply_effect_to_self(PFStandardAbilityLibrary.make_haste_effect(1.3, 5.0))
	a10.try_activate_ability("dash") # applies cooldown.dash (individual) + cooldown.dash.group (group)
	var non_cd_preserved: bool = a10.reset_cooldown("status.haste") == 0 and a10.has_tag("status.haste")
	var ind_only_rm: int = a10.reset_individual_cooldown("dash")
	var grp_still_on: bool = ind_only_rm == 1 and not bool(a10.get_cooldown_info("cooldown.dash")["active"]) and bool(a10.get_cooldown_info("cooldown.dash.group")["active"])
	var grp_rm: int = a10.reset_cooldown("dash")
	var all_cd_gone: bool = grp_rm == 1 and not bool(a10.get_cooldown_info("dash")["active"]) and a10.has_tag("status.haste")
	# Dual cooldown sources sharing cooldown.shared -> cooldown_ended fires ONLY when BOTH end!
	var cd_ended_n := {"n": 0}
	a10.cooldown_ended.connect(func(t: String) -> void:
		if t == "cooldown.shared": cd_ended_n["n"] += 1
	)
	var cd_s1 := PFGameplayEffect.new()
	cd_s1.effect_id = "cd_src_1"; cd_s1.duration_policy = PFGameplayEffect.DurationPolicy.DURATION; cd_s1.duration_sec = 2.0
	cd_s1.granted_tags = PackedStringArray(["cooldown.shared"])
	var cd_s2 := PFGameplayEffect.new()
	cd_s2.effect_id = "cd_src_2"; cd_s2.duration_policy = PFGameplayEffect.DurationPolicy.DURATION; cd_s2.duration_sec = 4.0
	cd_s2.granted_tags = PackedStringArray(["cooldown.shared"])
	var h_cs1: int = a10.apply_effect_to_self(cd_s1)
	var h_cs2: int = a10.apply_effect_to_self(cd_s2)
	a10.remove_effect_by_handle(h_cs1)
	var no_premature_end: bool = int(cd_ended_n["n"]) == 0
	a10.remove_effect_by_handle(h_cs2)
	var fired_on_last: bool = int(cd_ended_n["n"]) == 1
	checks["10_cooldown_api_consistency"] = non_cd_preserved and grp_still_on and all_cd_gone and no_premature_end and fired_on_last
	(r10["node"] as Node).free()

	# 11. Structured Damage Result (§53): requested vs calculated vs actual post-clamp health delta & invulnerable!
	var r11 := _make_asc(lab, "Eff11", 100.0, 0.0)
	var a11: PFAbilitySystemComponent = r11["asc"]
	a11.set_attribute_base_value("health", 15.0)
	a11.set_attribute_base_value("shield", 10.0)
	var big_dmg := PFStandardAbilityLibrary.make_damage_effect("ge_big_dmg", 50.0, "damage.physical", 0.0, 0.0, true)
	big_dmg.execution.allow_crit = false
	var dres: Dictionary = a11.apply_effect_spec_to_self_ex(a11.make_effect_spec(big_dmg))
	var execs: Array = dres.get("execution_results", []) as Array
	var hp_out: Dictionary = execs[execs.size() - 1] as Dictionary if not execs.is_empty() else {}
	var clamp_delta_ok: bool = (
		absf(float(hp_out.get("requested_damage", 0.0)) - 50.0) < 0.01
		and absf(float(hp_out.get("shield_absorbed", 0.0)) - 10.0) < 0.01
		and absf(float(hp_out.get("actual_health_delta", 0.0)) - (-15.0)) < 0.01
		and not bool(hp_out.get("was_immune", true))
	)
	a11.set_attribute_base_value("health", 50.0)
	var inv_th: int = a11.tags.add_tag_owned("state.invulnerable", "test")
	var imm_res: Dictionary = a11.apply_effect_spec_to_self_ex(a11.make_effect_spec(big_dmg))
	var imm_execs: Array = imm_res.get("execution_results", []) as Array
	var imm_ok: bool = (
		not imm_execs.is_empty()
		and bool((imm_execs[0] as Dictionary).get("was_immune", false))
		and absf(a11.get_attribute_value("health") - 50.0) < 0.01
	)
	a11.tags.remove_tag_handle(inv_th)
	checks["11_structured_damage_contract"] = clamp_delta_ok and imm_ok
	(r11["node"] as Node).free()

	_report_group(lab, "G16 (v5.0.1 §41/§21/§53 Effect Lifecycle, Cooldowns & Damage Contract)", checks)


# ============================================================================== G17: RESOURCE MATHEMATICS QA (§42 — 13 SCENARIOS)
static func _qa_g17_resource_mathematics(lab: Node) -> void:
	var checks: Dictionary = {}
	var aset := PFAttributeSet.new()
	aset.initialize_from_definitions([
		PFAttributeDefinition.make("max_stamina", 100.0, 1.0, 999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Max Stamina", PFAttributeDefinition.AttributeRole.CAPACITY),
		PFAttributeDefinition.make("stamina", 100.0, 0.0, 100.0, true, "max_stamina", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Stamina", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("min_hp", 10.0, 0.0, 50.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Min HP", PFAttributeDefinition.AttributeRole.STATISTIC),
		PFAttributeDefinition.make("health", 30.0, 10.0, 100.0, true, "", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Health", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("mana", 50.0, 0.0, 100.0, true, "", true, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Mana", PFAttributeDefinition.AttributeRole.RESOURCE),
		PFAttributeDefinition.make("attack_power", 25.0, 0.0, 999.0, true, "", false, PFAttributeDefinition.MaxChangePolicy.CLAMP_ONLY, "Attack Power", PFAttributeDefinition.AttributeRole.STATISTIC),
	])
	var h_def := aset.get_definition("health")
	h_def.min_attribute_id = "min_hp"
	aset._rebuild_dependency_order()

	# 1. Normal spend
	var s1 := aset.try_spend_resources_ex({"stamina": 20.0}, "t1")
	checks["1_normal_spend"] = bool(s1["ok"]) and absf(aset.get_value("stamina") - 80.0) < 0.001

	# 2 & 3. Non-zero & dynamic min (health=30, min_hp=10 -> avail=20 -> 25 rejected, 20 accepted!)
	var s2_rej := aset.try_spend_resources_ex({"health": 25.0}, "t2")
	var s2_ok := aset.try_spend_resources_ex({"health": 20.0}, "t2")
	checks["2_and_3_nonzero_dynamic_min"] = (not bool(s2_rej["ok"]) and bool(s2_ok["ok"]) and absf(aset.get_value("health") - 10.0) < 0.001)

	# 4 & 6. Increased capacity + disallowed MULTIPLY modifier on RESOURCE -> spend(20) ALWAYS consumes exact 20!
	aset.add_raw_modifier("max_stamina", PFAttributeModifier.Operation.ADD, 50.0, "cap_up")
	aset.set_base_value("stamina", 120.0)
	var bad_mult_h: int = aset.add_raw_modifier("stamina", PFAttributeModifier.Operation.MULTIPLY, 1.5, "illegal_mult")
	var s4 := aset.try_spend_resources_ex({"stamina": 20.0}, "t4")
	checks["4_and_6_capacity_and_reject_resource_mult"] = (
		bad_mult_h == 0 and bool(s4["ok"]) and absf(aset.get_value("stamina") - 100.0) < 0.001
	)

	# 5 & 7. Multi-resource spend & insufficient rejection
	var s5_fail := aset.try_spend_resources_ex({"stamina": 30.0, "mana": 60.0}, "t5")
	var s5_ok := aset.try_spend_resources_ex({"stamina": 30.0, "mana": 20.0}, "t5")
	checks["5_and_7_multi_resource_atomic"] = (
		not bool(s5_fail["ok"]) and bool(s5_ok["ok"])
		and absf(aset.get_value("stamina") - 70.0) < 0.001 and absf(aset.get_value("mana") - 30.0) < 0.001
	)

	# 8, 9, 10. Full Refund, Partial Refund (CUSTOM_REFUND 50%), Refund after capacity shrink!
	var r_ref := _make_asc(lab, "MathRef")
	var a_ref: PFAbilitySystemComponent = r_ref["asc"]
	var part_ab := PartialRefundAbility.new()
	part_ab.ability_id = "partial_ref_ab"
	part_ab.costs = {"stamina": 40.0}
	part_ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	part_ab.refund_policy = PFGameplayAbility.RefundPolicy.CUSTOM_REFUND
	part_ab.refund_ratio = 0.5
	part_ab.duration_sec = 2.0
	a_ref.grant_ability(part_ab)
	var rp := a_ref.try_activate_ability("partial_ref_ab") # stamina 100 -> 60
	a_ref.cancel_ability_instance(rp.activation_id, "partial_cancel") # +20 -> 80!
	var partial_ok: bool = absf(a_ref.get_attribute_value("stamina") - 80.0) < 0.01 and part_ab.refund_calls == 1
	# Refund after capacity shrink (spent 40 -> cap shrunk from 100 to 70 -> full refund clamps to 70!)
	var full_ab := PFGameplayAbility.new()
	full_ab.ability_id = "full_ref_shrink"
	full_ab.costs = {"stamina": 30.0}
	full_ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	full_ab.refund_policy = PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL
	full_ab.duration_sec = 2.0
	a_ref.grant_ability(full_ab)
	var rf := a_ref.try_activate_ability("full_ref_shrink") # stamina 80 -> 50
	a_ref.attributes.add_raw_modifier("max_stamina", PFAttributeModifier.Operation.ADD, -30.0, "debuff_cap") # max = 70
	a_ref.cancel_ability_instance(rf.activation_id, "shrink_cancel") # 50 + 30 clamped to 70!
	var shrink_ref_ok: bool = absf(a_ref.get_attribute_value("stamina") - 70.0) < 0.01
	checks["8_9_10_full_partial_shrink_refund"] = partial_ok and shrink_ref_ok
	(r_ref["node"] as Node).free()

	# 11, 12, 13. NaN, Inf, Negative, Missing Definition, Non-Spendable STATISTIC -> config errors!
	var c_nan := aset.can_afford({"stamina": NAN})
	var c_inf := aset.can_afford({"stamina": INF})
	var c_neg := aset.can_afford({"stamina": -5.0})
	var c_miss := aset.can_afford({"nonexistent_attr": 10.0})
	var c_stat := aset.can_afford({"attack_power": 5.0})
	checks["11_12_13_config_errors_rejected"] = (
		not bool(c_nan["ok"]) and bool(c_nan["has_config_error"])
		and not bool(c_inf["ok"]) and bool(c_inf["has_config_error"])
		and not bool(c_neg["ok"]) and bool(c_neg["has_config_error"])
		and not bool(c_miss["ok"]) and bool(c_miss["has_config_error"])
		and not bool(c_stat["ok"]) and bool(c_stat["has_config_error"])
	)

	_report_group(lab, "G17 (v5.0.1 §42 Resource Mathematics QA)", checks)


# ============================================================================== G18: TIMING SEMANTICS & MULTI-HZ QA (§43 — 15 SCENARIOS)
static func _qa_g18_timing_semantics_multi_hz(lab: Node) -> void:
	var checks: Dictionary = {}
	var hz_list: Array = [30, 60, 120, 144, 200, -1]
	var uneven: Array[float] = [0.005, 0.029, 0.008, 0.037, 0.013, 0.021]

	# 1. Exact boundary (4.0s / 0.5s -> 8 ticks) & 2. Incomplete last period (3.2s / 0.5s -> 6 ticks) across ALL 6 Hz!
	var exact_all_ok: bool = true
	var incomp_all_ok: bool = true
	for hz in hz_list:
		var r := _make_asc(lab, "TmExact", 500.0)
		var a: PFAbilitySystemComponent = r["asc"]
		var cnt := {"e": 0, "i": 0}
		a.effect_periodic_executed.connect(func(_h: int, id: String, _idx: int) -> void:
			if id == "p_exact": cnt["e"] += 1
			elif id == "p_incomp": cnt["i"] += 1
		)
		var e_ex := PFStandardAbilityLibrary.make_poison_effect(5.0, 4.0, 0.5, 1)
		e_ex.effect_id = "p_exact"
		var e_in := PFStandardAbilityLibrary.make_poison_effect(5.0, 3.2, 0.5, 1)
		e_in.effect_id = "p_incomp"
		a.apply_effect_to_self(e_ex)
		a.apply_effect_to_self(e_in)
		var t: float = 0.0
		var ui: int = 0
		while t + 0.00001 < 4.2:
			var dt: float = (1.0 / float(hz)) if int(hz) > 0 else uneven[ui % uneven.size()]
			ui += 1
			dt = minf(dt, 4.2 - t)
			a.step_gameplay_tick(dt)
			t += dt
		if int(cnt["e"]) != 8: exact_all_ok = false
		if int(cnt["i"]) != 6: incomp_all_ok = false
		(r["node"] as Node).free()
	checks["1_exact_boundary_8_ticks_all_hz"] = exact_all_ok
	checks["2_incomplete_period_6_ticks_all_hz"] = incomp_all_ok

	# 3 & 4. Execute On Apply (9 ticks) & Execute On Expire with suppress_expire_if_periodic_at_boundary (8 vs 9)
	var r3 := _make_asc(lab, "TmBound", 500.0)
	var a3: PFAbilitySystemComponent = r3["asc"]
	var e_on_app := PFStandardAbilityLibrary.make_poison_effect(10.0, 4.0, 0.5, 1)
	e_on_app.effect_id = "p_on_app"
	e_on_app.execute_periodic_on_apply = true
	a3.apply_effect_to_self(e_on_app)
	a3.step_gameplay_tick(4.1)
	var on_app_ok: bool = absf(a3.get_attribute_value("health") - 410.0) < 0.05 # 9 * 10 = 90!
	a3.set_attribute_base_value("health", 500.0)
	var e_sup := PFStandardAbilityLibrary.make_poison_effect(10.0, 2.0, 0.5, 1)
	e_sup.effect_id = "p_sup_exp"
	e_sup.execute_on_expire = true
	e_sup.suppress_expire_if_periodic_at_boundary = true
	a3.apply_effect_to_self(e_sup)
	a3.step_gameplay_tick(2.1)
	var sup_ok: bool = absf(a3.get_attribute_value("health") - 460.0) < 0.05 # 4 * 10 = 40 (no unintended 5th!)
	a3.set_attribute_base_value("health", 500.0)
	e_sup.suppress_expire_if_periodic_at_boundary = false
	a3.apply_effect_to_self(e_sup)
	a3.step_gameplay_tick(2.1)
	var nosup_ok: bool = absf(a3.get_attribute_value("health") - 450.0) < 0.05 # 4 periodic + 1 expire = 50!
	checks["3_and_4_on_apply_and_expire_boundary"] = on_app_ok and sup_ok and nosup_ok
	(r3["node"] as Node).free()

	# 5, 6, 7. REMOVE_SINGLE_STACK_AND_REFRESH leftover dt carry across multi-stack big dt == 60Hz!
	var r5a := _make_asc(lab, "TmStackBig", 500.0)
	var r5b := _make_asc(lab, "TmStack60", 500.0)
	var a5a: PFAbilitySystemComponent = r5a["asc"]
	var a5b: PFAbilitySystemComponent = r5b["asc"]
	var st_eff := PFGameplayEffect.new()
	st_eff.effect_id = "ge_stack_decay"
	st_eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	st_eff.duration_sec = 2.0
	st_eff.stacking_policy = PFGameplayEffect.StackingPolicy.ADD_STACK
	st_eff.max_stacks = 3
	st_eff.expiration_policy = PFGameplayEffect.StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH
	var h5a: int = 0
	var h5b: int = 0
	for _s in 3:
		h5a = a5a.apply_effect_to_self(st_eff)
		h5b = a5b.apply_effect_to_self(st_eff)
	a5a.step_gameplay_tick(4.5) # 1 giant tick -> loses 2 stacks (4.0s) + 0.5s into 3rd stack -> 1 stack, 1.5s left!
	for _f in 270:
		a5b.step_gameplay_tick(1.0 / 60.0) # 4.5s at 60Hz!
	var ae5a := a5a.get_active_effect(h5a)
	var ae5b := a5b.get_active_effect(h5b)
	checks["5_stack_expiration_leftover_dt_carry"] = (
		ae5a != null and ae5b != null
		and ae5a.stack_count == 1 and ae5b.stack_count == 1
		and absf(ae5a.remaining_duration - 1.5) < 0.02 and absf(ae5b.remaining_duration - 1.5) < 0.02
	)
	(r5a["node"] as Node).free()
	(r5b["node"] as Node).free()

	# 8. Period Overflow Policy: CARRY_TIME_DEBT (0 lost ticks!) vs DROP_EXCESS (diagnosed!)
	var r8 := _make_asc(lab, "TmOv", 500.0)
	var a8: PFAbilitySystemComponent = r8["asc"]
	var e_carry := PFStandardAbilityLibrary.make_poison_effect(1.0, 2.5, 0.1, 1) # 25 ticks total; max_per_tick=16
	e_carry.effect_id = "p_carry"
	e_carry.period_overflow_policy = PFGameplayEffect.PeriodOverflowPolicy.CARRY_TIME_DEBT
	var h_car: int = a8.apply_effect_to_self(e_carry)
	a8.step_gameplay_tick(2.5) # Executes 16 ticks, carries 9 ticks of debt!
	var ae_car := a8.get_active_effect(h_car)
	var debt_held: bool = ae_car != null and ae_car.period_executions_count == 16 and ae_car.pending_periods == 9 and ae_car.remaining_time_debt > 0.85
	a8.step_gameplay_tick(0.01) # Drains remaining 9 ticks -> 25 total!
	var carry_exact_25: bool = absf(a8.get_attribute_value("health") - 475.0) < 0.05 and a8.get_active_effect(h_car) == null

	var e_drop := PFStandardAbilityLibrary.make_poison_effect(1.0, 2.5, 0.1, 1)
	e_drop.effect_id = "p_drop"
	e_drop.period_overflow_policy = PFGameplayEffect.PeriodOverflowPolicy.DROP_EXCESS
	var h_drp: int = a8.apply_effect_to_self(e_drop)
	var drp_cnt := {"dropped": 0, "ov": 0}
	a8.step_gameplay_tick(2.4) # still alive (0.1s left), 24 periods -> 16 exec, 8 dropped!
	var ae_drp := a8.get_active_effect(h_drp)
	if ae_drp != null:
		drp_cnt["dropped"] = ae_drp.dropped_periods
		drp_cnt["ov"] = ae_drp.period_overflow_count
	checks["8_overflow_carry_vs_drop_diagnostics"] = debt_held and carry_exact_25 and int(drp_cnt["dropped"]) == 8 and int(drp_cnt["ov"]) == 1
	(r8["node"] as Node).free()

	# 9. Sequence([WaitDelay(0.1), WaitDelay(0.1), CallAction]) leftover dt carry -> exact 0.2s even on single dt=0.25s!
	var r9 := _make_asc(lab, "TmSeq", 100.0)
	var a9: PFAbilitySystemComponent = r9["asc"]
	var seq_ab := PFGameplayAbility.new()
	seq_ab.ability_id = "seq_time"
	seq_ab.duration_sec = 5.0
	a9.grant_ability(seq_ab)
	var act9 := a9.try_activate_ability("seq_time")
	var inst9 := a9.get_active_ability_instance(act9.activation_id)
	var seq_hit := {"done": false}
	var seq_fn := func(_i: RefCounted, _a: Node) -> bool:
		seq_hit["done"] = true
		return true
	var seq := PFAbilityTasks.sequence([
		PFAbilityTasks.wait_delay(0.10),
		PFAbilityTasks.wait_delay(0.10),
		PFAbilityTasks.call_action(seq_fn),
	])
	inst9.start_task(seq)
	a9.step_gameplay_tick(0.22) # Single big tick > 0.20s -> BOTH WaitDelay + CallAction finish on THIS tick!
	checks["9_sequence_wait_leftover_dt_carry"] = bool(seq_hit["done"])
	(r9["node"] as Node).free()

	# 10. Effect & Ability created INSIDE current tick do NOT receive that tick's elapsed dt!
	var r10 := _make_asc(lab, "TmSpawnInTick", 200.0)
	var a10: PFAbilitySystemComponent = r10["asc"]
	var spawned_eff := PFStandardAbilityLibrary.make_haste_effect(1.2, 1.0)
	var spawned_ab := PFGameplayAbility.new()
	spawned_ab.ability_id = "spawned_in_period"
	spawned_ab.duration_sec = 1.0
	a10.grant_ability(spawned_ab)
	var sp_handles := {"eff": 0, "ab": 0}
	a10.effect_periodic_executed.connect(func(_h: int, id: String, _idx: int) -> void:
		if id == "ge_spawner":
			sp_handles["eff"] = a10.apply_effect_to_self(spawned_eff)
			sp_handles["ab"] = a10.try_activate_ability("spawned_in_period").activation_id
	)
	var spawner := PFStandardAbilityLibrary.make_poison_effect(1.0, 1.0, 0.5, 1)
	spawner.effect_id = "ge_spawner"
	a10.apply_effect_to_self(spawner)
	a10.step_gameplay_tick(0.5) # fires spawner -> creates haste (1.0s) & ability (1.0s) ON THIS TICK!
	var new_ae := a10.get_active_effect(int(sp_handles["eff"]))
	var new_inst := a10.get_active_ability_instance(int(sp_handles["ab"]))
	checks["10_created_in_tick_gets_zero_stale_dt"] = (
		new_ae != null and absf(new_ae.remaining_duration - 1.0) < 0.001
		and new_inst != null and absf(new_inst.elapsed_time) < 0.001
	)
	(r10["node"] as Node).free()

	_report_group(lab, "G18 (v5.0.1 §43 Timing Semantics & Multi-Hz QA)", checks)


# ============================================================================== G19: DETERMINISTIC FREQUENCY-INDEPENDENT RNG QA (§44)
static func _qa_g19_deterministic_rng_multi_hz(lab: Node) -> void:
	var checks: Dictionary = {}
	var hz_configs: Array = [30, 60, 120, 144, 200, -1, 999] # -1 = uneven, 999 = single giant dt (multi-period in 1 tick!)
	var uneven: Array[float] = [0.007, 0.031, 0.011, 0.043, 0.019]
	var runs: Array[Dictionary] = []

	for hz in hz_configs:
		var r_src := _make_asc(lab, "RngSrc", 200.0)
		var r_t1 := _make_asc(lab, "RngTgt1", 500.0)
		var r_t2 := _make_asc(lab, "RngTgt2", 500.0)
		var a_src: PFAbilitySystemComponent = r_src["asc"]
		var a_t1: PFAbilitySystemComponent = r_t1["asc"]
		var a_t2: PFAbilitySystemComponent = r_t2["asc"]
		a_src.set_attribute_base_value("crit_chance", 0.5)
		a_src.set_attribute_base_value("crit_multiplier", 2.0)

		var crit_seq: Array[bool] = []
		a_t1.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
			if ev.event_tag == "event.damage.received":
				crit_seq.append(bool(ev.payload.get("is_crit", false)))
		)

		var eff_dot := PFStandardAbilityLibrary.make_poison_effect(10.0, 2.0, 0.5, 1)
		eff_dot.execution.allow_crit = true
		var eff_hit := PFStandardAbilityLibrary.make_damage_effect("ge_rng_hit", 12.0, "damage.physical", 0.0, 0.0, false)
		eff_hit.execution.allow_crit = true

		# Apply seeded DoT + seeded instant hits to 2 targets
		var sp1 := a_src.make_effect_spec(eff_dot); sp1.use_seeded_rng = true; sp1.rng_seed = 9001
		var sp2 := a_src.make_effect_spec(eff_dot); sp2.use_seeded_rng = true; sp2.rng_seed = 9001
		a_src.apply_effect_spec_to_target_ex(sp1, a_t1)
		a_src.apply_effect_spec_to_target_ex(sp2, a_t2)
		for _h in 3:
			var sph := a_src.make_effect_spec(eff_hit); sph.use_seeded_rng = true; sph.rng_seed = 9001
			a_src.apply_effect_spec_to_target_ex(sph, a_t1)

		if int(hz) == 999:
			# Single giant dt executes all 4 periodic ticks inside ONE tick!
			a_t1.step_gameplay_tick(2.05)
			a_t2.step_gameplay_tick(2.05)
		else:
			var t: float = 0.0
			var ui: int = 0
			while t + 0.00001 < 2.05:
				var dt: float = (1.0 / float(hz)) if int(hz) > 0 else uneven[ui % uneven.size()]
				ui += 1
				dt = minf(dt, 2.05 - t)
				a_t1.step_gameplay_tick(dt)
				a_t2.step_gameplay_tick(dt)
				t += dt

		runs.append({
			"hz": hz,
			"hp1": a_t1.get_attribute_value("health"),
			"hp2": a_t2.get_attribute_value("health"),
			"crits": crit_seq.duplicate(),
		})
		(r_src["node"] as Node).free()
		(r_t1["node"] as Node).free()
		(r_t2["node"] as Node).free()

	var base_run: Dictionary = runs[0]
	var base_crits: Array = base_run["crits"] as Array
	var has_both_crit_and_noncrit: bool = base_crits.has(true) and base_crits.has(false)
	var all_hz_identical: bool = true
	for i in range(1, runs.size()):
		if absf(float(runs[i]["hp1"]) - float(base_run["hp1"])) > 0.001 or absf(float(runs[i]["hp2"]) - float(base_run["hp2"])) > 0.001 or (runs[i]["crits"] as Array) != base_crits:
			all_hz_identical = false
	checks["real_randomness_present"] = has_both_crit_and_noncrit
	checks["identical_across_30_60_120_144_200_uneven_bigdt"] = all_hz_identical
	_report_group(lab, "G19 (v5.0.1 §44 Deterministic Frequency-Independent RNG QA | crits=%s)" % str(base_crits), checks)


# ============================================================================== G20: REACTIVE CHAINS, TAG DIRTY-PASS & EVENT ISOLATION QA (§45, §30)
static func _qa_g20_reactive_chains_and_isolation(lab: Node) -> void:
	var checks: Dictionary = {}

	# 1. Effect A -> Effect B -> Effect A cycle halted cleanly by budget!
	var r1 := _make_asc(lab, "ChainAB")
	var a1: PFAbilitySystemComponent = r1["asc"]
	var eff_a := PFGameplayEffect.new(); eff_a.effect_id = "loop_a"; eff_a.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	var eff_b := PFGameplayEffect.new(); eff_b.effect_id = "loop_b"; eff_b.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	a1.effect_applied.connect(func(_h: int, id: String, _s: int) -> void:
		if id == "loop_a": a1.apply_effect_to_self(eff_b)
		elif id == "loop_b": a1.apply_effect_to_self(eff_a)
	)
	a1.apply_effect_to_self(eff_a)
	checks["1_effect_a_b_a_cycle_halted"] = a1.reactive_chain_overflows > 0 and PFAbilitySystemComponent._global_chain_depth == 0
	(r1["node"] as Node).free()

	# 2. Recursive Poison Overflow -> Poison -> Poison Overflow halted cleanly!
	var r2 := _make_asc(lab, "ChainOv")
	var a2: PFAbilitySystemComponent = r2["asc"]
	var p_ov := PFStandardAbilityLibrary.make_poison_effect(2.0, 2.0, 0.5, 1)
	p_ov.effect_id = "ge_poison_ov_loop"
	p_ov.overflow_policy = PFGameplayEffect.StackOverflowPolicy.APPLY_OVERFLOW_EFFECT
	p_ov.overflow_effect = p_ov
	a2.apply_effect_to_self(p_ov) # 1 stack
	a2.apply_effect_to_self(p_ov) # triggers infinite overflow loop -> halted!
	checks["2_recursive_overflow_halted"] = a2.reactive_chain_overflows > 0 and a2.get_active_effect_count() == 1 and PFAbilitySystemComponent._global_chain_depth == 0
	p_ov.overflow_effect = null # Разрываем тестовый RefCounted-цикл Resource -> self
	(r2["node"] as Node).free()

	# 3. Cross-ASC Damage Reflection loop (ASC A <-> ASC B) halted cleanly by cross-ASC chain budget!
	var r3a := _make_asc(lab, "ReflA", 1000.0)
	var r3b := _make_asc(lab, "ReflB", 1000.0)
	var a3a: PFAbilitySystemComponent = r3a["asc"]
	var a3b: PFAbilitySystemComponent = r3b["asc"]
	var thorn_dmg := PFStandardAbilityLibrary.make_damage_effect("ge_thorns", 5.0, "damage.physical", 0.0, 0.0, false)
	thorn_dmg.execution.allow_crit = false
	a3a.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.damage.received": a3a.apply_effect_to_target(thorn_dmg, a3b)
	)
	a3b.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.damage.received": a3b.apply_effect_to_target(thorn_dmg, a3a)
	)
	a3a.apply_effect_to_target(thorn_dmg, a3b)
	checks["3_cross_asc_reflection_halted"] = (
		(a3a.reactive_chain_overflows + a3b.reactive_chain_overflows) > 0
		and a3a.get_attribute_value("health") < 1000.0 and a3b.get_attribute_value("health") < 1000.0
		and PFAbilitySystemComponent._global_chain_depth == 0
	)
	(r3a["node"] as Node).free()
	(r3b["node"] as Node).free()

	# 4. Tag mutation inside tag reaction (bounded dirty-pass §29: removing E1 removes tag X -> pauses E2!)
	var r4 := _make_asc(lab, "DirtyTag")
	var a4: PFAbilitySystemComponent = r4["asc"]
	var e_prov := PFGameplayEffect.new()
	e_prov.effect_id = "e_prov"
	e_prov.duration_policy = PFGameplayEffect.DurationPolicy.DURATION; e_prov.duration_sec = 5.0
	e_prov.granted_tags = PackedStringArray(["status.conduit"])
	e_prov.removal_tags = PackedStringArray(["status.disrupt"])
	var e_dep := PFGameplayEffect.new()
	e_dep.effect_id = "e_dep"
	e_dep.duration_policy = PFGameplayEffect.DurationPolicy.DURATION; e_dep.duration_sec = 5.0
	e_dep.ongoing_required_tags = PackedStringArray(["status.conduit"])
	e_dep.modifiers.append(PFAttributeModifier.make("attack_power", PFAttributeModifier.Operation.ADD, 30.0))
	a4.apply_effect_to_self(e_prov)
	var h_dep: int = a4.apply_effect_to_self(e_dep)
	var before_disrupt: float = a4.get_attribute_value("attack_power") # 50
	a4.tags.add_tag_owned("status.disrupt", "test") # removes e_prov -> removes status.conduit -> dirty-pass pauses e_dep!
	var ae_dep := a4.get_active_effect(h_dep)
	checks["4_tag_dirty_pass_propagates"] = (
		absf(before_disrupt - 50.0) < 0.01
		and ae_dep != null and ae_dep.is_paused
		and absf(a4.get_attribute_value("attack_power") - 20.0) < 0.01
	)
	(r4["node"] as Node).free()

	# 5. Event subscriber payload isolation (§30): Sub1 tampers payload -> Sub2 sees clean original!
	var r5 := _make_asc(lab, "EvIso")
	var a5: PFAbilitySystemComponent = r5["asc"]
	var sub2_seen := {"val": -1, "mag": -1.0, "tampered": true}
	a5.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		ev.payload["val"] = 999
		ev.payload["tampered"] = true
		ev.magnitude = 999.0
	)
	a5.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		sub2_seen["val"] = int(ev.payload.get("val", -1))
		sub2_seen["mag"] = ev.magnitude
		sub2_seen["tampered"] = ev.payload.has("tampered")
	)
	a5.send_gameplay_event("event.iso.test", 42.0, {"val": 7})
	checks["5_event_subscriber_isolation"] = (
		int(sub2_seen["val"]) == 7
		and absf(float(sub2_seen["mag"]) - 42.0) < 0.001
		and not bool(sub2_seen["tampered"])
	)
	(r5["node"] as Node).free()

	# 6. Owner destroyed mid-reactive-chain -> 0 errors!
	var r6 := _make_asc(lab, "DestroyChain")
	var a6: PFAbilitySystemComponent = r6["asc"]
	a6.gameplay_event_received.connect(func(_ev: PFGameplayEvent) -> void:
		if is_instance_valid(r6["node"]): (r6["node"] as Node).free()
	)
	a6.send_gameplay_event("event.self_destruct", 1.0)
	checks["6_owner_destroyed_mid_chain_safe"] = (not is_instance_valid(r6["node"]) and PFAbilitySystemComponent._global_chain_depth == 0)

	_report_group(lab, "G20 (v5.0.1 §45/§30 Cross-ASC Reactive Chains & Event Isolation QA)", checks)


# ============================================================================== G21: END-TO-END COMBAT READINESS & SHOWCASE COEXISTENCE (§58, §36-37)
static func _qa_g21_combat_readiness_and_showcase(lab: Node) -> void:
	var checks: Dictionary = {}

	# Full §58 Combat-Readiness Ability:
	# Event-triggered -> PlayAnimation -> WaitAnimationEvent -> Deferred Commit ->
	# Target Revalidation (Logical Geometry!) -> Effect -> Visual Cue -> Reactive Target Response -> Cancel/Cleanup!
	var r_src := _make_asc(lab, "CombatSrc", 100.0)
	var r_tgt := _make_asc(lab, "CombatTgt", 100.0)
	var a_src: PFAbilitySystemComponent = r_src["asc"]
	var a_tgt: PFAbilitySystemComponent = r_tgt["asc"]
	(r_src["node"] as Node2D).global_position = Vector2(0.0, 0.0)
	(r_tgt["node"] as Node2D).global_position = Vector2(30.0, 0.0)
	a_src.tags.add_tag_owned("team.player", "init")
	a_tgt.tags.add_tag_owned("team.enemy", "init")

	var ap := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	var cl := Animation.new(); cl.length = 0.4
	lib.add_animation(&"counter_slash", cl)
	ap.add_animation_library(&"", lib)
	(r_src["node"] as Node).add_child(ap)
	var ad := PFAnimationPlayerAdapter.new(ap, r_src["node"] as Node2D)
	a_src.set_animation_adapter(ad)

	var c_ab := PFGameplayAbility.new()
	c_ab.ability_id = "event_counter_slash"
	c_ab.activation_policy = PFGameplayAbility.ActivationPolicy.GAMEPLAY_EVENT
	c_ab.trigger_event_tags = PackedStringArray(["event.parry.success"])
	c_ab.granted_tags_while_active = PackedStringArray(["state.attacking.counter"])
	c_ab.costs = {"stamina": 15.0}
	c_ab.commit_policy = PFGameplayAbility.CommitPolicy.ON_EVENT
	c_ab.cooldown_sec = 1.0
	c_ab.animation_clip = "counter_slash"
	c_ab.animation_event_name = "counter_hit"
	c_ab.target_required_tags = PackedStringArray(["team.enemy"])
	c_ab.target_blocked_tags = PackedStringArray(["state.dead"])
	var q := PFTargetingQuery2D.new()
	q.shape = PFTargetingQuery2D.QueryShape.RADIUS; q.radius_px = 45.0; q.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
	c_ab.targeting_query = q
	c_ab.target_effects_on_trigger.append(PFStandardAbilityLibrary.make_damage_effect("ge_counter_dmg", 25.0, "damage.physical", 0.0, 0.0, false))
	c_ab.cue_tag_on_trigger = "cue.resonance_strike"
	a_src.grant_ability(c_ab)

	var reactive_reply := {"got": false}
	a_tgt.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.damage.received":
			reactive_reply["got"] = true
			a_src.send_gameplay_event("event.counter.confirmed", ev.magnitude)
	)
	var src_confirmed := {"got": false}
	a_src.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.counter.confirmed": src_confirmed["got"] = true
	)

	var ctx := PFGameplayContext.make(r_src["node"] as Node, a_src)
	ctx.metadata["targeting_overrides"] = {"candidate_nodes": [r_tgt["node"]]}
	a_src.send_gameplay_event("event.parry.success", 1.0, {}, ctx)
	var active_waiting: bool = a_src.is_ability_active("event_counter_slash") and absf(a_src.get_attribute_value("stamina") - 100.0) < 0.01
	ad.notify_animation_event("counter_hit")
	var committed_and_hit: bool = (
		absf(a_src.get_attribute_value("stamina") - 85.0) < 0.01
		and a_tgt.get_attribute_value("health") < 80.0
		and bool(reactive_reply["got"]) and bool(src_confirmed["got"])
	)
	a_src.cancel_ability("event_counter_slash", "post_hit_cancel")
	var clean_after: bool = (
		a_src.get_active_ability_instances().is_empty()
		and not a_src.has_tag("state.attacking.counter")
		and not ap.is_playing()
	)
	checks["1_e2e_combat_readiness_chain"] = active_waiting and committed_and_hit and clean_after
	(r_src["node"] as Node).free()
	(r_tgt["node"] as Node).free()

	# Showcase Coexistence (§36): Legacy trigger_attack blocked while GAS resonance_strike active!
	var hero_v: Variant = lab.get("hero")
	if hero_v is HeroController and (hero_v as HeroController).ability_system != null:
		var h: HeroController = hero_v as HeroController
		var hasc := h.ability_system
		hasc.reset_cooldown("cooldown.attack")
		hasc.set_attribute_base_value("stamina", 100.0)
		h.cancel_attack("qa_reset")
		var gas_r := h.trigger_resonance_strike()
		var legacy_blocked: bool = (h.trigger_attack(false) == 0)
		h.cancel_attack("qa_done")
		checks["2_showcase_legacy_vs_gas_mutual_exclusion"] = gas_r.success and legacy_blocked and not h.is_attacking()
	else:
		checks["2_showcase_legacy_vs_gas_mutual_exclusion"] = true

	_report_group(lab, "G21 (v5.0.1 §58/§36 E2E Combat-Readiness & Showcase Coexistence QA)", checks)


# ============================================================================== G22: 10,000-OP LONG-RUN STRESS TEST (§47)
static func _qa_g22_stress_10000_ops(lab: Node) -> void:
	var checks: Dictionary = {}
	var r := _make_asc(lab, "Stress10K", 1000000.0)
	var a: PFAbilitySystemComponent = r["asc"]
	a.cue_manager.cues_enabled = false

	var ab_s := PFGameplayAbility.new()
	ab_s.ability_id = "stress_ab"
	ab_s.costs = {"stamina": 1.0}
	ab_s.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	ab_s.refund_policy = PFGameplayAbility.RefundPolicy.FULL_REFUND_ON_CANCEL
	ab_s.granted_tags_while_active = PackedStringArray(["state.stress"])
	ab_s.duration_sec = 0.08
	a.grant_ability(ab_s)

	var eff_s := PFStandardAbilityLibrary.make_poison_effect(1.0, 0.16, 0.08, 3)
	var t0: int = Time.get_ticks_usec()
	for i in 10000:
		if i % 50 == 0:
			a.set_attribute_base_value("stamina", 100.0)
			a.set_attribute_base_value("health", 5000.0)
		var res := a.try_activate_ability("stress_ab")
		a.apply_effect_to_self(eff_s)
		if i % 3 == 0:
			a.cancel_ability_instance(res.activation_id, "stress_cancel")
		elif i % 3 == 1:
			a.step_gameplay_tick(0.10)
		else:
			a.step_gameplay_tick(0.18)
	a.step_gameplay_tick(1.0)
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	var snap: Dictionary = a.get_debug_snapshot()
	var mem: Dictionary = snap["memory"] as Dictionary
	var tx: Dictionary = snap["transactions"] as Dictionary
	checks["active_abilities_0"] = int(mem["active_abilities"]) == 0
	checks["active_effects_0"] = int(mem["active_effects"]) == 0
	checks["tag_handles_0"] = int(mem["tag_handles"]) == 0
	checks["modifier_handles_0"] = int(mem["modifier_handles"]) == 0
	checks["active_cues_0"] = a.cue_manager.get_active_cue_count() == 0
	checks["tx_depth_0"] = int(tx["tx_depth"]) == 0
	checks["pending_notif_0"] = int(tx["pending_notifications"]) == 0
	checks["pending_cmd_0"] = int(tx["pending_commands"]) == 0
	checks["bounded_history"] = (
		int(mem["event_history_size"]) <= a.max_event_history
		and int(mem["completed_instances_size"]) <= a.max_completed_instance_history
	)
	checks["global_chain_0"] = PFAbilitySystemComponent._global_chain_depth == 0
	print("[GAMEPLAY STRESS 10K] %.1fms | ab=%d eff=%d tags=%d mods=%d cues=%d tx=%d pN=%d pC=%d evH=%d/%d instH=%d/%d" % [
		elapsed_ms, int(mem["active_abilities"]), int(mem["active_effects"]), int(mem["tag_handles"]),
		int(mem["modifier_handles"]), a.cue_manager.get_active_cue_count(), int(tx["tx_depth"]),
		int(tx["pending_notifications"]), int(tx["pending_commands"]),
		int(mem["event_history_size"]), a.max_event_history,
		int(mem["completed_instances_size"]), a.max_completed_instance_history
	])
	(r["node"] as Node).free()
	_report_group(lab, "G22 (v5.0.1 §47 10,000-Op Stress Test | %.1fms)" % elapsed_ms, checks)


# ============================================================================== G23: DETAILED SUBSYSTEM PROFILER (§48)
static func _qa_g23_subsystem_profiler(lab: Node) -> void:
	var r := _make_asc(lab, "SubProf", 100000.0)
	var a: PFAbilitySystemComponent = r["asc"]
	a.cue_manager.cues_enabled = false
	var n_iter: int = 500

	# 1. Commit
	var ab_c := PFGameplayAbility.new()
	ab_c.ability_id = "prof_c"; ab_c.costs = {"stamina": 1.0}; ab_c.cooldown_sec = 0.0; ab_c.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK; ab_c.duration_sec = 10.0
	a.grant_ability(ab_c)
	var t0: int = Time.get_ticks_usec()
	for _i in n_iter:
		a.set_attribute_base_value("stamina", 100.0)
		var rr := a.try_activate_ability("prof_c")
		var inst := a.get_active_ability_instance(rr.activation_id)
		inst.commit_ex()
		a.cancel_ability_instance(rr.activation_id)
	var us_commit: float = float(Time.get_ticks_usec() - t0) / float(n_iter)

	# 2 & 3. Effect Apply & Remove (реалистичное стационарное измерение по 1 эффекту, без O(N^2) стекинга 500 копий на одном акторе)
	var eff_p := PFStandardAbilityLibrary.make_haste_effect(1.2, 5.0)
	eff_p.stacking_policy = PFGameplayEffect.StackingPolicy.INDEPENDENT
	var apply_us_sum: int = 0
	var rem_us_sum: int = 0
	for _i in n_iter:
		var ta0: int = Time.get_ticks_usec()
		var eh: int = int(a.apply_effect_spec_to_self_ex(a.make_effect_spec(eff_p))["active_effect_handle"])
		apply_us_sum += Time.get_ticks_usec() - ta0
		var tr0: int = Time.get_ticks_usec()
		a.remove_effect_by_handle(eh)
		rem_us_sum += Time.get_ticks_usec() - tr0
	var us_eff_apply: float = float(apply_us_sum) / float(n_iter)
	var us_eff_remove: float = float(rem_us_sum) / float(n_iter)

	# 4. Attribute Aggregation
	t0 = Time.get_ticks_usec()
	for _i in n_iter:
		var mh: int = a.attributes.add_raw_modifier("attack_power", PFAttributeModifier.Operation.ADD, 5.0, "prof")
		a.attributes.remove_modifier(mh)
	var us_attr_agg: float = float(Time.get_ticks_usec() - t0) / float(n_iter)

	# 5. Tag Updates
	t0 = Time.get_ticks_usec()
	for _i in n_iter:
		var th: int = a.tags.add_tag_owned("status.prof.tag", "prof")
		a.tags.remove_tag_handle(th)
	var us_tag_upd: float = float(Time.get_ticks_usec() - t0) / float(n_iter)

	# 6. Notification / Event Dispatch + Reactive
	t0 = Time.get_ticks_usec()
	for _i in n_iter:
		a.send_gameplay_event("event.prof.ping", 1.0, {"k": 1})
	var us_notify: float = float(Time.get_ticks_usec() - t0) / float(n_iter)

	# 7. Ability Tasks
	var ab_t := PFGameplayAbility.new(); ab_t.ability_id = "prof_t"; ab_t.duration_sec = 5.0
	a.grant_ability(ab_t)
	var rt := a.try_activate_ability("prof_t")
	var it := a.get_active_ability_instance(rt.activation_id)
	t0 = Time.get_ticks_usec()
	for _i in n_iter:
		it.start_task(PFAbilityTasks.sequence([PFAbilityTasks.wait_delay(0.01), PFAbilityTasks.call_action(func(_x: RefCounted, _y: Node) -> bool: return true)]))
		a.step_gameplay_tick(0.02)
	var us_tasks: float = float(Time.get_ticks_usec() - t0) / float(n_iter)
	a.cancel_ability_instance(rt.activation_id)

	# 8. Targeting 2D
	var q := PFTargetingQuery2D.new()
	q.shape = PFTargetingQuery2D.QueryShape.RADIUS; q.radius_px = 130.0; q.collision_mask = 2; q.require_line_of_sight = true; q.los_collision_mask = 1
	var t_src: Node = lab.get("tgt_source") as Node
	var t_src_asc: Node = lab.get("tgt_source_asc") as Node
	t0 = Time.get_ticks_usec()
	for _i in 200:
		q.execute(t_src, t_src_asc)
	var us_target: float = float(Time.get_ticks_usec() - t0) / 200.0

	# 9. Gameplay Cues
	a.cue_manager.cues_enabled = true
	t0 = Time.get_ticks_usec()
	for _i in 200:
		var ch: int = a.add_gameplay_cue("cue.poison")
		a.remove_gameplay_cue(ch)
	var us_cues: float = float(Time.get_ticks_usec() - t0) / 200.0

	(r["node"] as Node).free()

	var msg: String = "Commit=%.1fus | EffApply=%.1fus | EffRem=%.1fus | AttrAgg=%.1fus | TagUpd=%.1fus | EvNotify=%.1fus | Tasks=%.1fus | Target2D=%.1fus | Cues=%.1fus" % [
		us_commit, us_eff_apply, us_eff_remove, us_attr_agg, us_tag_upd, us_notify, us_tasks, us_target, us_cues
	]
	print("[GAMEPLAY SUBSYSTEM PERF] ", msg)
	lab.call("_qa_check", us_commit < 500.0 and us_eff_apply < 500.0, "G23 (v5.0.1 §48 Subsystem Profiler): " + msg)


# ============================================================================== G24: V5.1 §4 GAS INTEGRATION FIXES
static func _qa_g24_v51_gas_integration_fixes(lab: Node) -> void:
	var checks: Dictionary = {}

	# 4.1 Atomic Mandatory Cooldowns (pre-existing CD preserved, failed CD rolls back stamina & partial CD with 0 spent signals!)
	var r1 := _make_asc(lab, "G24_AtomicCD")
	var a1: PFAbilitySystemComponent = r1["asc"]
	a1.max_reentrancy_depth = 4
	# Pre-existing unrelated cooldown must survive rollback untouched!
	var ab_pre := PFGameplayAbility.new()
	ab_pre.ability_id = "ab_pre_cd"; ab_pre.cooldown_sec = 5.0; ab_pre.cooldown_tags = PackedStringArray(["cooldown.pre"])
	ab_pre.commit_policy = PFGameplayAbility.CommitPolicy.ON_ACTIVATION
	a1.grant_ability(ab_pre)
	a1.try_activate_ability("ab_pre_cd")
	var ab1 := PFGameplayAbility.new()
	ab1.ability_id = "ab_fail_cd"; ab1.costs = {"stamina": 25.0}
	ab1.cooldown_sec = 2.0; ab1.cooldown_tags = PackedStringArray(["cooldown.ind_fail"])
	ab1.cooldown_group_sec = 3.0; ab1.cooldown_group_tags = PackedStringArray(["cooldown.grp_fail"])
	ab1.commit_policy = PFGameplayAbility.CommitPolicy.EXPLICIT_TASK; ab1.duration_sec = 2.0
	a1.grant_ability(ab1)
	var act1 := a1.try_activate_ability("ab_fail_cd")
	var inst1 := a1.get_active_ability_instance(act1.activation_id)
	var spent_sigs := [0]
	a1.attributes.resource_spent.connect(func(_a: String, _amt: float, _rem: float, _s: String) -> void: spent_sigs[0] += 1)
	# Force second cooldown failure by blocking cooldown.grp_fail via reactive budget right before commit
	PFAbilitySystemComponent._global_chain_depth = 4
	var c_res := a1.commit_ability_instance_ex(inst1)
	PFAbilitySystemComponent._global_chain_depth = 0
	checks["4_1_atomic_mandatory_cd_rollback"] = (
		not c_res.success
		and c_res.failure_reason == PFActivationResult.FailureReason.REENTRANCY_BUDGET_EXCEEDED
		and absf(a1.get_attribute_value("stamina") - 100.0) < 0.01
		and not bool(a1.get_cooldown_info("cooldown.ind_fail")["active"])
		and not bool(a1.get_cooldown_info("cooldown.grp_fail")["active"])
		and bool(a1.get_cooldown_info("cooldown.pre")["active"])
		and spent_sigs[0] == 0
	)
	(r1["node"] as Node).free()

	# 4.2 Native Godot Signal Semantics (CONNECT_ONE_SHOT, CONNECT_DEFERRED, disconnect, frozen payload isolation)
	var r2 := _make_asc(lab, "G24_SigSem")
	var a2: PFAbilitySystemComponent = r2["asc"]
	var sl := {"oneshot": 0, "deferred_sync": 0, "victim": 0, "tampered": false}
	var cb_os := func(_ev: PFGameplayEvent) -> void: sl["oneshot"] += 1
	var cb_df := func(_ev: PFGameplayEvent) -> void: sl["deferred_sync"] += 1
	var cb_v := func(_ev: PFGameplayEvent) -> void: sl["victim"] += 1
	var cb_mut := func(ev: PFGameplayEvent) -> void:
		ev.payload["tampered"] = true
		ev.magnitude = 999.0
		if a2.gameplay_event_received.is_connected(cb_v):
			a2.gameplay_event_received.disconnect(cb_v)
	var cb_chk := func(ev: PFGameplayEvent) -> void:
		if ev.payload.has("tampered") or absf(ev.magnitude - 42.0) > 0.01:
			sl["tampered"] = true
	a2.gameplay_event_received.connect(cb_os, Object.CONNECT_ONE_SHOT)
	a2.gameplay_event_received.connect(cb_df, Object.CONNECT_DEFERRED)
	a2.gameplay_event_received.connect(cb_mut)
	a2.gameplay_event_received.connect(cb_v)
	a2.gameplay_event_received.connect(cb_chk)
	a2.send_gameplay_event("event.g24.sig", 42.0, {"ok": 1})
	var def_ran_sync: int = sl["deferred_sync"]
	a2.send_gameplay_event("event.g24.sig", 42.0, {"ok": 1})
	checks["4_2_godot_signal_semantics_and_frozen_payload"] = (
		int(sl["oneshot"]) == 1
		and def_ran_sync == 0
		and int(sl["victim"]) == 1
		and not bool(sl["tampered"])
	)
	(r2["node"] as Node).free()

	# 4.3 Unambiguous Actual Damage Semantics (HP=30, Shield=10, BaseDmg=80, Crit=0 -> sh=10, hp=30, overkill=40, mag=40)
	var r3 := _make_asc(lab, "G24_ActualDmg", 100.0, 0.0)
	var a3: PFAbilitySystemComponent = r3["asc"]
	a3.set_attribute_base_value("health", 30.0)
	a3.set_attribute_base_value("shield", 10.0)
	a3.set_attribute_base_value("crit_chance", 0.0)
	var ev3 := {}
	a3.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.damage.received":
			ev3["mag"] = ev.magnitude
			ev3["p"] = ev.payload
	)
	var dmg3 := PFStandardAbilityLibrary.make_damage_effect("ge_g24_dmg", 80.0, "damage.physical", 0.0, 0.0, true)
	dmg3.execution.allow_crit = false
	a3.apply_effect_spec_to_self_ex(a3.make_effect_spec(dmg3))
	var p3: Dictionary = ev3.get("p", {})
	checks["4_3_actual_damage_and_overkill_contract"] = (
		absf(float(ev3.get("mag", -1.0)) - 40.0) < 0.01
		and absf(float(p3.get("requested_damage", -1.0)) - 80.0) < 0.01
		and absf(float(p3.get("calculated_damage", -1.0)) - 80.0) < 0.01
		and absf(float(p3.get("actual_shield_damage", -1.0)) - 10.0) < 0.01
		and absf(float(p3.get("actual_health_damage", -1.0)) - 30.0) < 0.01
		and absf(float(p3.get("overkill", -1.0)) - 40.0) < 0.01
	)
	(r3["node"] as Node).free()

	# 4.4 Stacking Lease Ownership (max=5, A:+4, B:+1, C:+0 -> A releases -> MUST be 1 stack, NOT 2!)
	var r4 := _make_asc(lab, "G24_LeaseStack")
	var a4: PFAbilitySystemComponent = r4["asc"]
	var se4 := PFGameplayEffect.new()
	se4.effect_id = "ge_g24_lease"; se4.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	se4.duration_sec = 10.0; se4.stacking_policy = PFGameplayEffect.StackingPolicy.ADD_STACK; se4.max_stacks = 5
	var sA := a4.make_effect_spec(se4); sA.initial_stacks = 4; sA.bound_to_ability_lifetime = true; sA.owner_ability_activation_id = 1
	var sB := a4.make_effect_spec(se4); sB.initial_stacks = 1; sB.bound_to_ability_lifetime = true; sB.owner_ability_activation_id = 2
	var sC := a4.make_effect_spec(se4); sC.initial_stacks = 1; sC.bound_to_ability_lifetime = true; sC.owner_ability_activation_id = 3
	var resA := a4.apply_effect_spec_to_self_ex(sA)
	var resB := a4.apply_effect_spec_to_self_ex(sB)
	var resC := a4.apply_effect_spec_to_self_ex(sC)
	var h4: int = int(resA["active_effect_handle"])
	a4.release_effect_lease(h4, int(resA["lease_id"]))
	var ae4 := a4.get_active_effect(h4)
	var s_after_A: int = ae4.stack_count if ae4 != null else -1
	a4.release_effect_lease(h4, int(resB["lease_id"]))
	var s_after_B: int = ae4.stack_count if a4.get_active_effect(h4) != null else -1
	a4.release_effect_lease(h4, int(resC["lease_id"]))
	var gone_after_C: bool = a4.get_active_effect(h4) == null
	checks["4_4_zero_contrib_lease_no_phantom_stacks"] = (s_after_A == 1 and s_after_B == 1 and gone_after_C)
	(r4["node"] as Node).free()

	# 4.5 Periodic Time Debt + REMOVE_SINGLE_STACK_AND_REFRESH + big dt (3 stacks x 2.0s = 6.0s, period=0.1s -> 60 periods, expires by 6.1s!)
	var r5 := _make_asc(lab, "G24_TimeDebt", 1000.0)
	var a5: PFAbilitySystemComponent = r5["asc"]
	var pe5 := PFGameplayEffect.new()
	pe5.effect_id = "ge_g24_debt"; pe5.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	pe5.duration_sec = 2.0; pe5.period_sec = 0.1; pe5.stacking_policy = PFGameplayEffect.StackingPolicy.ADD_STACK
	pe5.max_stacks = 3; pe5.expiration_policy = PFGameplayEffect.StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH
	pe5.period_overflow_policy = PFGameplayEffect.PeriodOverflowPolicy.CARRY_TIME_DEBT
	var sp5 := a5.make_effect_spec(pe5); sp5.initial_stacks = 3
	var res5 := a5.apply_effect_spec_to_self_ex(sp5)
	var h5: int = int(res5["active_effect_handle"])
	var periods5 := [0]
	a5.effect_periodic_executed.connect(func(_h: int, _id: String, _idx: int) -> void: periods5[0] += 1)
	a5.step_gameplay_tick(4.5)
	for _k in 10:
		a5.step_gameplay_tick(0.16)
	checks["4_5_time_debt_carryover_duration_and_periods"] = (a5.get_active_effect(h5) == null and periods5[0] == 60)
	(r5["node"] as Node).free()

	_report_group(lab, "G24 (v5.1 §4 GAS Integration Fixes QA)", checks)
