# Pixel Forge v4.2 — Техническое руководство по анимационной системе

Документ описывает финальную архитектуру, стабильный публичный API и правила интеграции **Hybrid Pixel Animation System** (`addons/pixel_forge/animation/`) для будущих игровых подсистем: **Gameplay Ability System (GAS)**, **Combat Framework**, **Gameplay Cue System**, **Advanced Character Controller**, **Interaction Framework** и **VFX Sequencer**.

---

## 1. Архитектура конвейеров

### 1.1. 16-этапный конвейер персонажа (`PFAnimationController2D.step_pipeline`)

Каждый кадр выполняется строго в фиксированном порядке **без вычисления логики анимации, атласов или IK внутри `_draw()`**:

1. **Motion & Platform Sync**: `foot_stepper.sample_active_platform_motion()` вычисляет дельту движущейся/вращающейся платформы **до** обновления фазы ходьбы.
2. **Locomotion FSM**: выбор клипа (`idle`, `start_walk`, `walk`, `run`, `turn`, `stop`, `crouch`, `jump_*`, `fall`, `soft_landing`, `heavy_landing`, `dash`).
3–6. **Animation Mixer (`PFLayeredAnimator2D`)**: `evaluate_pose_into()` — слои (`base`, `upper`, `additive`), реальный `crossfade`, маски частей тела, C¹-интерполяция, выбор активного `PFSpriteFrameMeta` и накопление событий в очередь.
7. **Distance-Synced Locomotion**: продвижение фазы `walk`/`run` строго по `rel_dx = delta_x - platform_delta.x` (нулевой дрейф при пассивной поездке и 0 при упоре в стену).
8. **Procedural Inertia & Head Look**: `PFProceduralRig2D`, `PFHeadLook2D`.
9. **Pure FK Pass (`PFPixelSkeleton2D.solve_fk_pass`)**: расчёт авторской позы `fk_joints` с точками `heel`, `sole`, `toe`, `active_pivot`.
10. **Contact IK Targets & 7-State Foot Locking (`PFFootStepper2D.step_hybrid_contacts`)**: состояния `SWING`, `CONTACT_ACQUIRE`, `LOCKED`, `RELEASING`, `RECOVERY`, `AIRBORNE`, `DISABLED`.
11. **Pelvis CSP & Post-FK Contact IK (`PFPixelSkeleton2D.solve_pelvis_and_ik_pass`)**: пересечение допустимых интервалов досягаемости обеих ног, индивидуальные веса IK, строгое сохранение длин костей.
12. **Secondary Motion**: инерция волос и 4-звенной полы плаща.
13. **Pre-Draw Rendered Pose (`PFPixelSkin2D.prepare_rendered_pose`)**: выбор дискретных кадров Angle Atlas с гистерезисом, квантованные углы, ограниченное визуальное выравнивание сапог (без искажения длин костей), вычисление **Visual Sockets**, **Visual Contacts** и раздельных ошибок (`Logical`, `Visual Contact`, `Atlas Geometry`).
14. **Final Animation Snapshot**: сборка согласованного снимка `_final_snapshot` (логические и визуальные суставы/сокеты, активный кадр, состояние контактов).
15. **Event & Contact Flush**: `animator.flush_pending_events()` (с обогащением `socket_world_visual`/`socket_world_logical`) и `foot_stepper.confirm_post_ik_contacts()` — строго **после** вычисления Rendered Pose.
16. **Pure Render Sync (`skin.sync_and_redraw(true)`)**: `_PFSkinCanvas._draw()` только отрисовывает готовый буфер `_rp_*` (`diag_draw_atlas_resolves == 0`).

### 1.2. 11-этапный конвейер процедурных существ (`PFMultiLegCreature2D.step_creature`)

Поддерживает 3 анатомических архетипа (`BodyArchetype.INSECT_6`, `ARACHNID_8`, `CENTIPEDE`) и 4 походки (`TRIPOD`, `TETRAPOD`, `WAVE`, `CUSTOM`):

1. Состояние существа, скорость, ускорение, вертикальная подвеска корпуса на ступенях и защита от телепортации.
2–4. Траектории переноса лап, планировщик шагов с контролируемым аварийным бюджетом и 2D-проверкой достижимости (`_leg_min_reach` / `_leg_max_reach` согласованы по теореме косинусов с `PFIKSolver2D.solve_two_bone`).
5–6. Предварительная адаптация корпуса и баланс по опорному пролёту с защитой клиренса брюшка над ступеньками/подиумами.
7. **Финальное 2-bone IK всех конечностей (`_solve_all_legs_ik`)** — строго в вычислительном проходе (`diag_ik_solves_in_draw == 0`).
8. **Пост-IK подтверждение опор (`_confirm_post_ik_supports`)**: опора засчитывается только если поверхность валидна, цель достижима, фактический конец IK касается опоры в пределах `support_confirm_tolerance_px` (`diag_false_support_count == 0`).
9. Ограниченное 1-проходное восстановление и Reflexive Stance Catch при резком перепаде высоты.
10. Кеширование полных состояний конечностей (`get_leg_states()`, `get_solved_foot_positions()`).
11. Чистая отрисовка в `_draw()` из кеша `_leg_states` без единого вызова IK-солвера.

---

## 2. Стабильный публичный Animation API (`PFAnimationController2D`)

Внешние игровые системы (GAS, Combat Framework, AI, Interaction) должны управлять анимацией **исключительно** через публичный API контроллера, не обращаясь напрямую к внутренним словарям `animator` / `skeleton` / `skin`.

### Воспроизведение и слои
- `play_clip(clip_name, layer_name="base", fade_sec=0.08, sync_phase=false, restart_if_same=false, cancel_policy="suppress_pending") -> int`
- `play_oneshot(clip_name, layer_name="upper", fade_sec=0.04, speed_scale=1.0, cancel_policy="suppress_pending") -> int`
- `play_loop(clip_name, layer_name="base", fade_sec=0.08, speed_scale=1.0) -> int`
- `crossfade_clip(clip_name, layer_name="base", fade_sec=0.12, fade_curve="ease_in_out", sync_phase=false) -> int`
- `stop_layer(layer_name, fade_sec=0.08)`
- `interrupt_layer(layer_name, reason="interrupted", fade_sec=0.03, cancel_policy="")`
- `set_layer_speed(layer_name, speed_scale)` / `set_layer_weight(layer_name, weight)` / `set_layer_phase(layer_name, phase_01)`

### Запросы состояния
- `is_layer_playing(layer_name="base") -> bool`
- `is_clip_finished(layer_name, instance_id=-1) -> bool`
- `can_interrupt_layer(layer_name, min_phase=0.0) -> bool`
- `get_playback_state(layer_name="base") -> Dictionary`
- `get_active_clip_name(layer_name="base") -> String`
- `get_current_phase(layer_name="base") -> float`
- `get_current_art_frame() -> int`
- `get_final_animation_snapshot() -> Dictionary`

### Процедурное управление и контакты
- `set_ik_weight(weight)` / `set_ik_temporarily_disabled(disabled, reason="override")`
- `set_contacts_enabled(enabled)`
- `set_look_target(world_pos, weight=-1.0)` / `clear_look_target()`
- `set_interaction_target(world_pos, active=true)`
- `set_secondary_motion_weight(weight)`
- `set_procedural_override(ik_scale=1.0, proc_scale=1.0, sec_scale=1.0)` / `clear_procedural_override()`
- `set_display_mode(mode: DisplayMode)`

### Геометрия и сокеты (`GeometrySource.LOGICAL` vs `VISUAL` vs `AUTHORITATIVE`)
- `get_logical_joint_world(joint_name) -> Vector2`
- `get_logical_socket_world(socket_name) -> Vector2`
- `get_visual_joint_world(joint_name) -> Vector2`
- `get_visual_socket_world(socket_name) -> Vector2`
- `get_visual_contact_world(contact_name, is_near=true) -> Vector2`
- `has_visual_socket(socket_name) -> bool`
- `get_socket_validity(socket_name) -> Dictionary` (`exact_visual`, `source`, `status`, `part`, `atlas_index`)
- `get_socket_world(socket_name, source=GeometrySource.VISUAL) -> Vector2`
- `get_weapon_segment_world(source=GeometrySource.LOGICAL) -> Dictionary` (`root`, `tip`, `grip`, `trail_start`, `trail_end`, `source`)

### Сигналы
- `clip_started(layer_name, clip_name, instance_id)`
- `clip_finished(layer_name, clip_name, instance_id)`
- `clip_interrupted(layer_name, clip_name, instance_id, reason)`
- `animation_event(event_info: Dictionary)`
- `contact_confirmed(foot_idx, world_pos, heavy)`
- `contact_lost(foot_idx, reason)`
- `state_changed(old_state, new_state)`
- `display_mode_changed(old_mode, new_mode)`

---

## 3. Logical Pose vs Rendered Pose и Visual Socket System

| Понятие | Источник | Для чего использовать |
|---|---|---|
| **Logical Pose** (`get_logical_*` / `GeometrySource.LOGICAL`) | Непрерывный математический скелет `PFPixelSkeleton2D` после FK + Pelvis CSP + Contact IK. | Детерминированные хитбоксы боя, расчёт дистанции, геймплейные проверки, не зависящие от дискретного выбора Angle Atlas. |
| **Rendered Pose** (`get_visual_*` / `GeometrySource.VISUAL`) | Предрендерный буфер `PFPixelSkin2D.prepare_rendered_pose()` с учётом выбранного кадра Angle Atlas, `flip_h`, `visual_origin`, квантованного поворота и `FULL_FRAME_OVERRIDE` `.pfmeta.json`. | Привязка VFX, искр, шлейфов оружия (`PFMotionTrail2D`), точек крепления фонарей/предметов и визуальных контактов. |

Если запрошенный визуальный сокет не размечен ни в `PFSpriteFrameMeta`, ни в активном `PFSkinPartConfig`, `has_visual_socket()` возвращает `false`, `get_socket_validity()` честно помечает `exact_visual = false, source = "logical_fallback"`, а `get_visual_socket_world()` безопасно возвращает логический фолбэк.

---

## 4. Формат Angle Atlas (`PFSkinPartConfig`) и `.pfmeta.json`

### 4.1. Структура `PFSkinPartConfig`
Каждая часть слоевого рига (`head`, `torso`, `pelvis`, `upper_arm_*`, `forearm_*`, `hand_*`, `thigh_*`, `shin_*`, `boot_*`, `weapon`) и каждая запись в `angle_entries` может хранить:
- `texture`, `pivot`, `visual_origin`, `offset`, `flip_h`;
- `segment_start`, `segment_end` (локальные пиксели оси сегмента);
- `sockets: Dictionary` (произвольные именованные сокеты, напр. `item_root`, `item_tip`, `grip`, `trail_start`, `trail_end`, `muzzle`, `lantern_hook`);
- `contacts: Dictionary` (`ankle`, `heel`, `sole`, `toe`, `active_contact`);
- `socket_status: Dictionary` (`"verified"` | `"approximate"` | `"auto_estimated"`);
- `allowed_transforms: Dictionary` (`rotate`, `flip_h`, `max_visual_offset_px`, по умолчанию `1.5 px`);
- `joint_cap_texture` / `joint_cap_end_texture` для перекрытия стыков локтей/коленей;
- `hysteresis_deg` (защита от дребезга на границах углов).

### 4.2. Sidecar-файл `.pfmeta.json` и контакт-листы проверки
Оригинальные спрайт-листы в `game/assets/orig/` остаются неизменными; вся разметка лежит рядом в `<character>.pfmeta.json` (ключи `origin_px`, `joints`, `sockets`, `cloth_anchors`, `events`, `provenance` для каждого кадра).

Для визуального аудита разметки используется:
```gdscript
var sheet: Image = PFSpriteSheetAdapter.render_verification_contact_sheet(
	hero.animator, ["idle", "walk", "run", "strike"], 3, true
)
sheet.save_png("user://mira_meta_sheet.png")
```
Цветовая кодировка статусов в контакт-листе и Debug Overlay (`F6`):
- **Зелёный (`#2ed573`)** — `verified` (проверено по пикселям текстуры);
- **Жёлтый (`#ffa502`)** — `approximate` (приближённая опорная точка);
- **Голубой (`#38d9ff`)** — `auto_estimated` (автоматическая оценка).

---

## 5. GAS-совместимые события анимации

Каждое событие сигнала `PFAnimationController2D.animation_event(info: Dictionary)` гарантированно содержит:
- `event_id: int` — монотонный уникальный ID события;
- `playback_instance_id: int` — уникальный ID запуска клипа (меняется при каждом новом `play_oneshot`/`play_clip`);
- `cycle_index: int` — номер цикла в зацикленном клипе (`0, 1, 2, ...` — повторные циклы не подавляются дедупликатором!);
- `simulation_tick: int` — номер шага симуляции;
- `category: String` (`gameplay`, `artistic`, `contact`, `audio`, `vfx`, `state`);
- `layer`, `clip`, `frame`, `normalized_time`, `source` (`pose_clip` | `sprite_frame`);
- `relevant_socket`, `socket_world_visual`, `socket_world_logical`, `socket_validity`, `payload`.

При отмене клипа `interrupt_layer(layer, reason, fade, cancel_policy)` поддерживаются политики:
- `"suppress_pending"` (по умолчанию) — отбрасывает все невыполненные события отменённого экземпляра;
- `"flush_gameplay_only"` — пропускает только события категории `gameplay`/`state`;
- `"flush_all"` — сбрасывает очередь без подавления.

---

## 6. Минимальные примеры интеграции (GDScript)

### 6.1. Боевая атака с разделением Logical Hitbox и Visual VFX (Combat Framework)
```gdscript
var active_attack_id: int = 0

func start_melee_attack(ctrl: PFAnimationController2D) -> void:
	ctrl.set_procedural_override(1.0, 0.35, 0.85)
	active_attack_id = ctrl.play_oneshot("strike", "upper", 0.03, 1.0, "suppress_pending")

func cancel_melee_attack(ctrl: PFAnimationController2D, reason: String) -> void:
	if active_attack_id > 0:
		ctrl.interrupt_layer("upper", reason, 0.02, "suppress_pending")
		ctrl.clear_procedural_override()
		active_attack_id = 0

func _on_animation_event(ev: Dictionary) -> void:
	if ev.get("event") != "strike_hit":
		return
	if int(ev.get("playback_instance_id", 0)) != active_attack_id:
		return
	# Детерминированный хитбокс — по LOGICAL-сегменту:
	var hitbox_seg: Dictionary = ctrl.get_weapon_segment_world(PFAnimationController2D.GeometrySource.LOGICAL)
	_apply_melee_sweep(hitbox_seg["root"], hitbox_seg["tip"])
	# Вспышка/искры VFX — по VISUAL-сокету фактического спрайта:
	var vfx_tip: Vector2 = ctrl.get_socket_world("item_tip", PFAnimationController2D.GeometrySource.VISUAL)
	_spawn_hit_sparks(vfx_tip)
```

### 6.2. Привязка Gameplay Ability / Interaction к жизненному циклу клипа
```gdscript
func activate_interact_ability(ctrl: PFAnimationController2D, target_pos: Vector2) -> void:
	ctrl.set_interaction_target(target_pos, true)
	var inst_id: int = ctrl.play_oneshot("interaction", "upper", 0.05, 1.0, "suppress_pending")
	ctrl.clip_finished.connect(func(layer: String, _clip: String, id: int) -> void:
		if layer == "upper" and id == inst_id:
			ctrl.set_interaction_target(Vector2.ZERO, false)
	, CONNECT_ONE_SHOT)
```

---

## 7. Создание нового гибридного рига и клипа

1. Создайте `PFRigProfile` с анатомическими длинами (`pelvis_height`, `thigh_len`, `shin_len`, `upper_arm_len`, `forearm_len`, `foot_heel_back_px`, `foot_toe_front_px`, `weapon_length`).
2. Подготовьте PNG-части и привяжите их к `PFPixelSkin2D.part_configs` через `PFSkinPartConfig` (с явными `pivot`, `sockets`, `contacts` и статусом `verified`).
3. Зарегистрируйте `PFPixelPoseClip` через `PFPoseLibrary` или `animator.register_pose_clip()`, проверив геометрическую согласованность шага методом `clip.analyze_locomotion_geometry(profile)`.
4. Если используются оригинальные цельные спрайт-листы (`FULL_SPRITE`), сгенерируйте sidecar `.pfmeta.json` и визуально проверьте разметку через `render_verification_contact_sheet()`.

---

## 8. Известные ограничения (честный список)

- **Вспомогательные части слоевых ригов** (`pelvis`, `upper_arm_*`, `forearm_*`, `hand_*`, `thigh_*`, `shin_*`, `elbow_cap`, `knee_cap` в `game/assets/hybrid/`) собраны программным пиксель-арт генератором в палитре оригинальных спрайтов Миры и Дозорного — они обеспечивают чистый бесшовный силуэт без разрывов, но для коммерческого релиза художник может доработать их вручную, просто заменив PNG-файлы без изменения кода.
- **Проверенные сокеты `.pfmeta.json`**: ключевые точки (`item_root`, `item_tip`, `hand_n`, `head`, `heel_n`, `toe_n` на боевых и опорных кадрах) имеют статус `verified`; часть второстепенных внутренних суставов (например, `pelvis`, `shoulder_f` на промежуточных кадрах) остаётся со статусом `approximate` и явно отображается жёлтым цветом в диагностике.
- **Оценка производительности**: полноценный слоевой риг из всех частей тела (71 PNG на двоих персонажей) увеличил среднее время кадра `step_pipeline()` в Lab с `0.101 мс` (v4.1 с процедурными конечностями) до **`0.214 мс`** для 1 персонажа и **`2.19 мс/кадр`** для 10 персонажей одновременно (запас > 7.5× к бюджету 16.6 мс).
- **2D боковой вид**: текущие профили, Heel/Toe Pivot и Contact IK откалиброваны под 2D side-scroller; для top-down 3/4 потребуется отдельный профиль проекции стоп и теней на следующем этапе.
