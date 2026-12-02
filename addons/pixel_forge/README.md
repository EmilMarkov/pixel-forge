# Pixel Forge v3.0 (`addons/pixel_forge/`)

**Pixel Forge** — модульная производственная экосистема независимых плагинов для 2D пиксельных игр в **Godot 4** (14 активных модулей, без демо-сцен внутри аддона).

---

## Флагман v3.0 — Hybrid Pixel Animation System

Полностью переработанная гибридная анимационная архитектура поверх модулей `2.0`, `2.1`, `2.2`, `2.3`, `2.4`:

| Компонент | Файл | Назначение |
|---|---|---|
| **Конвейер 15 этапов + Диагностика** | `animation/skinning/pf_animation_controller_2d.gd` | `PFAnimationController2D` — единый порядок вычислений (`manual_pipeline_mode`), режимы `AUTHORED / HYBRID / PROCEDURAL`, 5 видов сравнения, машина локомоции с синхронизацией шага и FK/IK Debug Overlay. |
| **Библиотека 25+ клипов** | `animation/skinning/pf_pose_library.gd` | `PFPoseLibrary` — авторские ключевые позы (25 базовых + 4 аддитивных клипа) в 3 стилях (`agile_tuner`, `heavy_watchman`, `balanced`) с явными окнами контакта и длиной шага. |
| **Поза и Клип** | `pf_pixel_pose.gd`, `pf_pixel_pose_clip.gd` | Поножные веса `foot_ik_weight_near/far`, `contact_near/far`, `foot_pivot_near/far`, `pelvis_shift`, `shoulder_shrug`, `secondary_weight`, `animation_fps`, Frame Hold, кривые по частям тела, zero-alloc `blend_into` / `apply_additive_into`. |
| **Микшер** | `animation/sprite_animator/pf_layered_animator_2d.gd` | `PFLayeredAnimator2D` — честный **Crossfade** со снимками прерываний, Override + Additive слои, синхронизация фаз, дистанционный шаг и отложенная синхронизированная отправка событий (`flush_pending_events`). |
| **Скелет и Pelvis Adaptation** | `animation/skinning/pf_pixel_skeleton_2d.gd` | `PFPixelSkeleton2D` — двухпроходный `solve_fk_pass` + `solve_pelvis_and_ik_pass`, честный `weight=-1.0`, адаптация таза, двойной буфер `fk_joints`/`joints`, лимиты колена и наклон стоп. |
| **Contact IK & Foot Locking** | `animation/inverse_kinematics/pf_foot_stepper_2d.gd`, `pf_ik_solver_2d.gd` | `PFFootStepper2D` (режимы `HYBRID_CONTACT_LOCK` / `PROCEDURAL_STEPPER`), фиксация стоп на рельефе и движущихся платформах, `PFIKSolver2D.solve_vertical_ik` с расчётом обеих костей по ограниченной цели. |
| **Гибридный скиннинг (4 режима)** | `pf_pixel_skin_2d.gd`, `pf_skin_part_config.gd`, `pf_pixel_skin.gdshader` | `PROCEDURAL_GEOMETRY`, `SPRITE_PARTS`, `ANGLE_ATLAS` (с угловым гистерезисом), `FULL_FRAME_OVERRIDE`, Temporal Pixel Stability, zero-readback Onion Skin и Animation LOD. |
| **Многоногие существа** | `animation/inverse_kinematics/pf_multi_leg_creature_2d.gd` | `PFMultiLegCreature2D` — походки `TRIPOD / TETRAPOD / WAVE`, проверка устойчивости, гибкий позвоночник и гибридные реакции. |
| **Визуальный редактор** | `editor/pf_animation_timeline_dock.gd`, `plugin.gd` | Панель `PF Animator v3` (Keyframes, Hold, Contact N/F, IK, Copy/Paste/Mirror, FPS, `.tres`, Undo/Redo) + перетаскивание суставов прямо в 2D-вьюпорте Godot. |

### Известные ограничения и дальнейшее развитие
- Встроенные демонстрационные текстуры для режимов `SPRITE_PARTS`, `ANGLE_ATLAS` и `FULL_FRAME_OVERRIDE` генерируются процедурно как стартовый шаблон; для финального арт-пайплайна художник назначает собственные пиксельные PNG через `PFSkinPartConfig` и `PFPixelPose.override_frame_tex`.
- Интерактивный 2D-гизмо в `plugin.gd` охватывает 6 ключевых ручек (`pelvis`, `neck`, `hand_n/f`, `ankle_n/f`); ручки вращения оружия и кривых контакта редактируются в доке `PF Animator` и Инспекторе.
- Модули Этапов 4–5 (VFX Studio, Trails 2D, Dynamic Weather, Interactive Foliage, Pixel Water Engine, Dynamic World Time) описаны в [ROADMAP.md](ROADMAP.md).
