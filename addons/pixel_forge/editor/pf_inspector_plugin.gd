@tool
class_name PFInspectorPlugin
extends EditorInspectorPlugin
## Контекстные кнопки и быстрые действия в инспекторе Godot для всех нод Pixel Forge.


func _can_handle(object: Object) -> bool:
	return (
		object is PFLight2D
		or object is PFMaterialSprite2D
		or object is PFNormalSprite2D
		or object is PFReflectionSurface2D
		or object is PFAtmosphere2D
		or object is PFPostProcessLayer
		or object is PFDropShadow2D
		or object is PFPixelViewport
		or object is PFAnimationController2D
		or object is PFPixelSkin2D
		or object is PFPixelSkeleton2D
		or object is PFProceduralRig2D
		or object is PFMultiLegCreature2D
		or object is PFFootStepper2D
		or object is PFIKSolver2D
		or object is PFVerletChain2D
		or object is PFLayeredAnimator2D
		or object is PFClothBanner2D
		or object is PFJuiceManager
		or object is PFVfxEmitter2D
		or object is PFShockwave2D
		or object is PFDissolveController
		or object is PFVfxTimeline
		or object is PFAfterimageEmitter2D
		or object is PFMotionTrail2D
		or object is PFWeatherController2D
		or object is PFFoliageField2D
		or object is PFWindSwayTree2D
		or object is PFWaterBody2D
		or object is PFWaterfall2D
		or object is PFWorldClock2D
		or object is PFCinematicCamera2D
		or object is PFParallaxRig2D
		or object is PFDecalManager2D
		or object is PFDestructible2D
		or object is PFGridFluid2D
		or object is PFSmartTileDecorator
		or object is PFAnimatedButton
		or object is PFTypewriterLabel
		or object is PFAcousticZone2D
		or object is PFOccludedAudio2D
		or object is PFSpriteMaskTool
	)


func _parse_begin(object: Object) -> void:
	if object is PFMaterialSprite2D:
		var ms: PFMaterialSprite2D = object as PFMaterialSprite2D
		_add_action_row([
			["Rebuild Maps & Emission", ms.rebuild_maps],
			["Cycle View (Lit/Norm/Depth/Em/Wet)", _cycle_material_debug.bind(ms)],
			["Apply Material Preset", _apply_material_preset.bind(ms)],
		])
	elif object is PFNormalSprite2D:
		var sp: PFNormalSprite2D = object as PFNormalSprite2D
		_add_action_row([
			["Rebuild Normal & Depth Maps", sp.rebuild_maps],
			["Cycle View (Lit / Normal / Depth)", _cycle_sprite_debug.bind(sp)],
		])
	elif object is PFLight2D:
		var lt: PFLight2D = object as PFLight2D
		_add_action_row([
			["Rebuild Quantized Light", lt.rebuild_lights],
			["Apply Selected Preset", _apply_light_preset.bind(lt)],
		])
	elif object is PFReflectionSurface2D:
		var rs: PFReflectionSurface2D = object as PFReflectionSurface2D
		_add_action_row([
			["Rebuild Surface", rs.rebuild_surface],
			["Apply Reflection Preset", _apply_reflection_preset.bind(rs)],
		])
	elif object is PFAtmosphere2D:
		var atmo: PFAtmosphere2D = object as PFAtmosphere2D
		_add_action_row([
			["Rebuild Motes", atmo.rebuild_motes],
			["Apply Atmosphere Preset", _apply_atmo_preset.bind(atmo)],
		])
	elif object is PFPostProcessLayer:
		var pp: PFPostProcessLayer = object as PFPostProcessLayer
		_add_action_row([
			["Apply Post Preset", _apply_post_preset.bind(pp)],
			["Toggle Grayscale Audit", _toggle_grayscale_audit.bind(pp)],
		])
	elif object is PFDropShadow2D:
		var ds: PFDropShadow2D = object as PFDropShadow2D
		_add_action_row([
			["Rebuild Shadow", ds.rebuild_shadow],
			["Apply Shadow Preset", _apply_shadow_preset.bind(ds)],
		])
	elif object is PFPixelViewport:
		var pv: PFPixelViewport = object as PFPixelViewport
		_add_action_row([
			["Apply Viewport Settings", pv.apply_settings],
			["Apply Pixel Preset", _apply_pixel_preset.bind(pv)],
		])
	elif object is PFAnimationController2D:
		var ac: PFAnimationController2D = object as PFAnimationController2D
		_add_action_row([
			["Toggle FK/IK Debug", _toggle_ctrl_debug.bind(ac)],
			["Cycle Mode (Auth/Hyb/Proc)", _cycle_ctrl_mode.bind(ac)],
			["Cycle Compare View", _cycle_ctrl_compare.bind(ac)],
		])
	elif object is PFPixelSkin2D:
		var skin: PFPixelSkin2D = object as PFPixelSkin2D
		_add_action_row([
			["Toggle Onion Skin", _toggle_skin_onion.bind(skin)],
			["Test Hit Flash", _test_skin_flash.bind(skin)],
		])
	elif object is PFPixelSkeleton2D:
		var sk: PFPixelSkeleton2D = object as PFPixelSkeleton2D
		_add_action_row([
			["Solve Skeleton", sk.solve],
		])
	elif object is PFProceduralRig2D:
		var rig: PFProceduralRig2D = object as PFProceduralRig2D
		_add_action_row([
			["Preview Land Squash", rig.trigger_land.bind(1.1)],
			["Preview Impact Bump", rig.trigger_bump.bind(Vector2.LEFT, 1.2)],
			["Reset Rest Pose", rig.reset_rest_pose],
		])
	elif object is PFMultiLegCreature2D:
		var mc: PFMultiLegCreature2D = object as PFMultiLegCreature2D
		_add_action_row([
			["Rebuild Legs", mc.rebuild_legs],
			["Apply Creature Preset", _apply_ik_creature_preset.bind(mc)],
		])
	elif object is PFFootStepper2D:
		var fs: PFFootStepper2D = object as PFFootStepper2D
		_add_action_row([
			["Snap Feet to Ground", fs.snap_feet_to_ground],
		])
	elif object is PFIKSolver2D:
		var ik: PFIKSolver2D = object as PFIKSolver2D
		_add_action_row([
			["Solve Two-Bone IK", ik.solve],
		])
	elif object is PFVerletChain2D:
		var vc: PFVerletChain2D = object as PFVerletChain2D
		_add_action_row([
			["Reset Chain", vc.reset_chain],
			["Test Wind Impulse", vc.add_impulse.bind(Vector2(240.0, -90.0))],
			["Apply Chain Preset", _apply_chain_preset.bind(vc)],
		])
	elif object is PFLayeredAnimator2D:
		var la: PFLayeredAnimator2D = object as PFLayeredAnimator2D
		_add_action_row([
			["Toggle Onion Skin", _toggle_onion_skin.bind(la)],
			["Toggle Pause", _toggle_anim_pause.bind(la)],
		])
	elif object is PFClothBanner2D:
		var cb: PFClothBanner2D = object as PFClothBanner2D
		_add_action_row([
			["Rebuild Cloth", cb.rebuild_cloth],
			["Trigger Wind Gust", cb.trigger_wind_gust.bind(Vector2(280.0, -60.0))],
			["Apply Cloth Preset", _apply_cloth_preset.bind(cb)],
		])
	elif object is PFJuiceManager:
		var jm: PFJuiceManager = object as PFJuiceManager
		_add_action_row([
			["Test Default Preset", jm.play_preset.bind(jm.default_preset_id, null, Vector2.RIGHT, null)],
		])
	elif object is PFVfxEmitter2D:
		var em: PFVfxEmitter2D = object as PFVfxEmitter2D
		_add_action_row([
			["Emit Burst", em.emit_burst.bind(-1, Vector2(INF, INF), Vector2.ZERO, Color(0, 0, 0, 0), 1.0)],
			["Clear", em.clear_particles],
			["Apply VFX Preset", _apply_vfx_preset.bind(em)],
		])
	elif object is PFShockwave2D:
		var sw: PFShockwave2D = object as PFShockwave2D
		_add_action_row([
			["Trigger Wave", sw.trigger.bind(Vector2(INF, INF), -1.0, Color(0, 0, 0, 0), -1.0, false)],
			["Double Resonance", _trigger_double_shock.bind(sw)],
			["Apply Preset", _apply_shock_preset.bind(sw)],
		])
	elif object is PFDissolveController:
		var dc: PFDissolveController = object as PFDissolveController
		_add_action_row([
			["Dissolve Out", dc.dissolve_out.bind(-1.0, Color(0, 0, 0, 0))],
			["Dissolve In", dc.dissolve_in.bind(-1.0, Color(0, 0, 0, 0))],
			["Reset", dc.reset_dissolve],
		])
	elif object is PFVfxTimeline:
		var tl: PFVfxTimeline = object as PFVfxTimeline
		_add_action_row([
			["Play Timeline", tl.play.bind(Vector2(INF, INF), 1.0)],
			["Stop", tl.stop],
			["Load Selected Preset", _load_vfx_timeline_preset.bind(tl)],
		])
	elif object is PFAfterimageEmitter2D:
		var ai: PFAfterimageEmitter2D = object as PFAfterimageEmitter2D
		_add_action_row([
			["Spawn Ghost", ai.spawn_ghost],
			["Clear Ghosts", ai.clear_ghosts],
			["Apply Trail Preset", _apply_afterimage_preset.bind(ai)],
		])
	elif object is PFMotionTrail2D:
		var mt: PFMotionTrail2D = object as PFMotionTrail2D
		_add_action_row([
			["Toggle Arc Preview", _toggle_trail_preview.bind(mt)],
			["Clear Trail", mt.clear_trail],
			["Apply Trail Preset", _apply_trail_preset.bind(mt)],
		])
	elif object is PFWeatherController2D:
		var wc: PFWeatherController2D = object as PFWeatherController2D
		_add_action_row([
			["Trigger Lightning", wc.trigger_lightning.bind(INF, 1.0)],
			["Apply Weather Preset", _apply_weather_preset.bind(wc)],
			["Refresh Links", wc.refresh_environment_links],
		])
	elif object is PFFoliageField2D:
		var ff: PFFoliageField2D = object as PFFoliageField2D
		_add_action_row([
			["Rebuild Field", ff.rebuild_field],
			["Gust Impulse", ff.apply_gust_impulse.bind(48.0)],
			["Apply Foliage Preset", _apply_foliage_preset.bind(ff)],
		])
	elif object is PFWindSwayTree2D:
		var tr: PFWindSwayTree2D = object as PFWindSwayTree2D
		_add_action_row([
			["Rebuild Tree", tr.rebuild_tree],
			["Trigger Rustle", tr.trigger_rustle.bind(1.0, 6)],
			["Apply Tree Preset", _apply_tree_preset.bind(tr)],
		])
	elif object is PFWaterBody2D:
		var wb: PFWaterBody2D = object as PFWaterBody2D
		_add_action_row([
			["Test Splash", _test_water_splash.bind(wb)],
			["Apply Water Preset", _apply_water_preset.bind(wb)],
			["Sync Shader", wb.sync_shader],
		])
	elif object is PFWaterfall2D:
		var wf: PFWaterfall2D = object as PFWaterfall2D
		_add_action_row([
			["Apply Water Preset", _apply_waterfall_preset.bind(wf)],
		])
	elif object is PFWorldClock2D:
		var clk: PFWorldClock2D = object as PFWorldClock2D
		_add_action_row([
			["Dawn 06:15", clk.set_time.bind(6.25)],
			["Noon 12:30", clk.set_time.bind(12.5)],
			["Dusk 18:30", clk.set_time.bind(18.5)],
			["Night 22:30", clk.set_time.bind(22.5)],
		])
	elif object is PFCinematicCamera2D:
		var cam: PFCinematicCamera2D = object as PFCinematicCamera2D
		_add_action_row([
			["Apply Camera Preset", _apply_cinematic_cam_preset.bind(cam)],
			["Release Focus", cam.release_focus],
		])
	elif object is PFParallaxRig2D:
		var pr: PFParallaxRig2D = object as PFParallaxRig2D
		_add_action_row([
			["Sync Layers", pr.sync_layers],
			["Apply Parallax Preset", _apply_parallax_preset.bind(pr)],
		])
	elif object is PFDecalManager2D:
		var dm: PFDecalManager2D = object as PFDecalManager2D
		_add_action_row([
			["Stamp Test Crack", dm.add_decal.bind(dm.global_position, PFDecalManager2D.DecalKind.CRACK_IMPACT, 1.0, 1.0, Color(0, 0, 0, 0), -1.0, null)],
			["Clear Decals", dm.clear_decals],
			["Apply Decal Preset", _apply_decal_preset.bind(dm)],
		])
	elif object is PFDestructible2D:
		var dest: PFDestructible2D = object as PFDestructible2D
		_add_action_row([
			["Test Shatter", dest.shatter.bind(Vector2(1.0, -0.5))],
			["Restore Prop", dest.restore],
			["Apply Preset", _apply_destruct_preset.bind(dest)],
		])
	elif object is PFGridFluid2D:
		var fl: PFGridFluid2D = object as PFGridFluid2D
		_add_action_row([
			["Swirl Impulse", _test_fluid_swirl.bind(fl)],
			["Clear Fluid", fl.clear_fluid],
			["Apply Fluid Preset", _apply_fluid_preset.bind(fl)],
		])
	elif object is PFSmartTileDecorator:
		var td: PFSmartTileDecorator = object as PFSmartTileDecorator
		_add_action_row([
			["Rebuild Tile Details", td.rebuild_details],
			["Apply Tile Preset", _apply_smart_tile_preset.bind(td)],
		])
	elif object is PFAnimatedButton:
		var btn: PFAnimatedButton = object as PFAnimatedButton
		_add_action_row([
			["Apply Pixel UI Style", btn.apply_pixel_style],
			["Apply UI Preset", _apply_ui_preset.bind(btn)],
		])
	elif object is PFTypewriterLabel:
		var twl: PFTypewriterLabel = object as PFTypewriterLabel
		_add_action_row([
			["Preview Typewriter", twl.play_text.bind(twl.full_text, -1)],
			["Skip to End", twl.skip_to_end],
			["Apply UI Preset", _apply_ui_preset.bind(twl)],
		])
	elif object is PFAcousticZone2D:
		var az: PFAcousticZone2D = object as PFAcousticZone2D
		_add_action_row([
			["Apply Acoustic Bus", az.apply_to_spatial_bus.bind(0.0)],
			["Apply Audio Preset", _apply_audio_preset.bind(az)],
		])
	elif object is PFOccludedAudio2D:
		var oa: PFOccludedAudio2D = object as PFOccludedAudio2D
		_add_action_row([
			["Evaluate Acoustics", oa.evaluate_acoustics.bind(Vector2(INF, INF))],
		])
	elif object is PFSpriteMaskTool:
		var smt: PFSpriteMaskTool = object as PFSpriteMaskTool
		_add_action_row([
			["Rebuild Masks & Variant", smt.rebuild_all_masks],
			["Apply Variant Preset", _apply_sprite_gen_preset.bind(smt)],
		])


func _cycle_sprite_debug(sp: PFNormalSprite2D) -> void:
	if is_instance_valid(sp):
		sp.debug_view = (sp.debug_view + 1) % 3
		sp.notify_property_list_changed()


func _cycle_material_debug(ms: PFMaterialSprite2D) -> void:
	if is_instance_valid(ms):
		ms.material_debug_view = (ms.material_debug_view + 1) % 5
		ms.notify_property_list_changed()


func _apply_material_preset(ms: PFMaterialSprite2D) -> void:
	if is_instance_valid(ms) and ms.material_preset != "custom":
		PFMaterialPreset.builtin(ms.material_preset).apply_to(ms)


func _apply_light_preset(lt: PFLight2D) -> void:
	if is_instance_valid(lt) and lt.preset_name != "custom":
		PFLightPreset.builtin(lt.preset_name).apply_to(lt)


func _apply_reflection_preset(rs: PFReflectionSurface2D) -> void:
	if is_instance_valid(rs) and rs.preset_name != "custom":
		PFReflectionPreset.builtin(rs.preset_name).apply_to(rs)


func _apply_atmo_preset(atmo: PFAtmosphere2D) -> void:
	if is_instance_valid(atmo) and atmo.preset_name != "custom":
		PFAtmospherePreset.builtin(atmo.preset_name).apply_to(atmo)


func _apply_post_preset(pp: PFPostProcessLayer) -> void:
	if is_instance_valid(pp) and pp.preset_name != "custom":
		PFPostPreset.builtin(pp.preset_name).apply_to(pp)


func _toggle_grayscale_audit(pp: PFPostProcessLayer) -> void:
	if is_instance_valid(pp):
		pp.grayscale_audit = not pp.grayscale_audit
		pp.notify_property_list_changed()


func _apply_shadow_preset(ds: PFDropShadow2D) -> void:
	if is_instance_valid(ds) and ds.preset_name != "custom":
		PFShadowPreset.builtin(ds.preset_name).apply_to(ds)


func _apply_pixel_preset(pv: PFPixelViewport) -> void:
	if is_instance_valid(pv) and pv.preset_name != "custom":
		PFPixelPreset.builtin(pv.preset_name).apply_to(pv)


func _apply_ik_creature_preset(mc: PFMultiLegCreature2D) -> void:
	if is_instance_valid(mc) and mc.preset_name != "custom":
		PFIKPreset.builtin(mc.preset_name).apply_to(mc)


func _apply_chain_preset(vc: PFVerletChain2D) -> void:
	if is_instance_valid(vc) and vc.preset_name != "custom":
		PFSecondaryPreset.builtin(vc.preset_name).apply_to(vc)


func _toggle_onion_skin(la: PFLayeredAnimator2D) -> void:
	if is_instance_valid(la):
		la.onion_skin_enabled = not la.onion_skin_enabled
		la.notify_property_list_changed()


func _toggle_anim_pause(la: PFLayeredAnimator2D) -> void:
	if is_instance_valid(la):
		la.set_paused(not la.is_paused())


func _apply_cloth_preset(cb: PFClothBanner2D) -> void:
	if is_instance_valid(cb) and cb.preset_name != "custom":
		PFClothPreset.builtin(cb.preset_name).apply_to(cb)


func _toggle_skin_onion(skin: PFPixelSkin2D) -> void:
	if is_instance_valid(skin):
		skin.onion_skin_enabled = not skin.onion_skin_enabled
		skin.notify_property_list_changed()


func _toggle_ctrl_debug(ac: PFAnimationController2D) -> void:
	if is_instance_valid(ac):
		ac.debug_draw_enabled = not ac.debug_draw_enabled
		ac.notify_property_list_changed()


func _cycle_ctrl_mode(ac: PFAnimationController2D) -> void:
	if is_instance_valid(ac):
		ac.animation_mode = ((int(ac.animation_mode) + 1) % 3) as PFAnimationController2D.AnimationMode
		ac.notify_property_list_changed()


func _cycle_ctrl_compare(ac: PFAnimationController2D) -> void:
	if is_instance_valid(ac):
		ac.comparison_view = ((int(ac.comparison_view) + 1) % 5) as PFAnimationController2D.ComparisonView
		ac.notify_property_list_changed()


func _test_skin_flash(skin: PFPixelSkin2D) -> void:
	if is_instance_valid(skin):
		skin.set_flash(1.0, Color("#fff5db"))


func _apply_vfx_preset(em: PFVfxEmitter2D) -> void:
	if is_instance_valid(em) and em.preset_name != "custom":
		PFVfxPreset.builtin(em.preset_name).apply_to(em)


func _trigger_double_shock(sw: PFShockwave2D) -> void:
	if is_instance_valid(sw):
		sw.play_double_resonance(sw.global_position, sw.max_radius_px, sw.ring_color, sw.core_color)


func _apply_shock_preset(sw: PFShockwave2D) -> void:
	if is_instance_valid(sw) and sw.preset_name != "custom":
		PFVfxPreset.builtin(sw.preset_name).apply_to(sw)


func _load_vfx_timeline_preset(tl: PFVfxTimeline) -> void:
	if is_instance_valid(tl) and tl.timeline_preset != "custom":
		tl.load_preset(tl.timeline_preset)
		tl.notify_property_list_changed()


func _apply_afterimage_preset(ai: PFAfterimageEmitter2D) -> void:
	if is_instance_valid(ai) and ai.preset_name != "custom":
		PFTrailPreset.builtin(ai.preset_name).apply_to(ai)


func _toggle_trail_preview(mt: PFMotionTrail2D) -> void:
	if is_instance_valid(mt):
		mt.editor_preview_arc = not mt.editor_preview_arc
		mt.queue_redraw()
		mt.notify_property_list_changed()


func _apply_trail_preset(mt: PFMotionTrail2D) -> void:
	if is_instance_valid(mt) and mt.preset_name != "custom":
		PFTrailPreset.builtin(mt.preset_name).apply_to(mt)


func _apply_weather_preset(wc: PFWeatherController2D) -> void:
	if is_instance_valid(wc) and wc.preset_name != "custom":
		PFWeatherPreset.builtin(wc.preset_name).apply_to(wc)


func _apply_foliage_preset(ff: PFFoliageField2D) -> void:
	if is_instance_valid(ff) and ff.preset_name != "custom":
		PFFoliagePreset.builtin(ff.preset_name).apply_to(ff)


func _apply_tree_preset(tr: PFWindSwayTree2D) -> void:
	if is_instance_valid(tr) and tr.preset_name != "custom":
		PFFoliagePreset.builtin(tr.preset_name).apply_to(tr)


func _test_water_splash(wb: PFWaterBody2D) -> void:
	if is_instance_valid(wb):
		wb.splash_at(wb.global_position.x + wb.water_size.x * 0.5, 85.0, true)


func _apply_water_preset(wb: PFWaterBody2D) -> void:
	if is_instance_valid(wb) and wb.preset_name != "custom":
		PFWaterPreset.builtin(wb.preset_name).apply_to(wb)


func _apply_waterfall_preset(wf: PFWaterfall2D) -> void:
	if is_instance_valid(wf) and wf.preset_name != "custom":
		PFWaterPreset.builtin(wf.preset_name).apply_to(wf)


func _apply_cinematic_cam_preset(cam: PFCinematicCamera2D) -> void:
	if is_instance_valid(cam) and cam.preset_name != "custom":
		PFCinematicCameraPreset.builtin(cam.preset_name).apply_to(cam)


func _apply_parallax_preset(pr: PFParallaxRig2D) -> void:
	if is_instance_valid(pr) and pr.preset_name != "custom":
		PFParallaxPreset.builtin(pr.preset_name).apply_to(pr)


func _apply_decal_preset(dm: PFDecalManager2D) -> void:
	if is_instance_valid(dm) and dm.preset_name != "custom":
		PFDecalPreset.builtin(dm.preset_name).apply_to(dm)


func _apply_destruct_preset(dest: PFDestructible2D) -> void:
	if is_instance_valid(dest) and dest.preset_name != "custom":
		PFDestructionPreset.builtin(dest.preset_name).apply_to(dest)


func _test_fluid_swirl(fl: PFGridFluid2D) -> void:
	if is_instance_valid(fl):
		var c: Vector2 = fl.global_position + Vector2(fl.grid_size.x * fl.cell_px * 0.5, fl.grid_size.y * fl.cell_px * 0.5)
		fl.add_density_world(c, 2.0, Vector2(18.0, -24.0), 3)


func _apply_fluid_preset(fl: PFGridFluid2D) -> void:
	if is_instance_valid(fl) and fl.preset_name != "custom":
		PFFluidPreset.builtin(fl.preset_name).apply_to(fl)


func _apply_smart_tile_preset(td: PFSmartTileDecorator) -> void:
	if is_instance_valid(td) and td.preset_name != "custom":
		PFSmartTilePreset.builtin(td.preset_name).apply_to(td)


func _apply_ui_preset(ctrl: Control) -> void:
	if is_instance_valid(ctrl) and "preset_name" in ctrl and String(ctrl.get("preset_name")) != "custom":
		PFUiPreset.builtin(String(ctrl.get("preset_name"))).apply_to(ctrl)


func _apply_audio_preset(az: PFAcousticZone2D) -> void:
	if is_instance_valid(az) and az.preset_name != "custom":
		PFAudioPreset.builtin(az.preset_name).apply_to(az)


func _apply_sprite_gen_preset(smt: PFSpriteMaskTool) -> void:
	if is_instance_valid(smt) and smt.preset_name != "custom":
		PFSpriteGenPreset.builtin(smt.preset_name).apply_to(smt)


func _add_action_row(buttons: Array[Array]) -> void:
	var box := HBoxContainer.new()
	for spec in buttons:
		var txt: String = String(spec[0])
		var cb: Callable = spec[1] as Callable
		var btn := Button.new()
		btn.text = txt
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(cb)
		box.add_child(btn)
	add_custom_control(box)
