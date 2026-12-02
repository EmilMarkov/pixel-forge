# Pixel Forge v4.0 — Полная 2D-экосистема (29/29 модулей) & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**все 29 из 29 независимых боевых модулей** Godot 4 — Этапы 1–5 завершены на 100%: графика и освещение, материалы, тени, отражения, атмосфера, постобработка, гибридная анимация и скиннинг, IK, вторичная физика, ткань, VFX Studio, Trails, Game Juice, Погода, Интерактивная листва, Вода, Время суток, Cinematic Camera, Parallax, Decals, Destruction 2D, Fluid Simulation, Smart TileMap, Pixel UI Engine, Spatial Audio 2D и Sprite Generator), обновлённого SKILL **`.agents/skills/godot-industrial-pixel-2d/`**, 2-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`) и интерактивной лаборатории **`Hybrid Animation Lab`** (`game/scenes/hybrid_animation_lab.tscn`).

> Главный принцип **Hybrid Pixel Animation System**: заготовленная художественная анимация определяет характер, тайминг и силуэт движения, а процедурные системы (Contact IK, Foot Locking, адаптация таза, взгляд и вторичные движения) бережно адаптируют её к игровому окружению.

---

## Ключевые возможности Hybrid Pixel Animation System (v3.0)

1. **Единый детерминированный 15-этапный конвейер** (`PFAnimationController2D`):
   - Исключает гонки `_process()` между микшером, скелетом, IK, процедурным ригом, скином и событиями (`manual_pipeline_mode`).
   - 3 режима: **`Authored`**, **`Hybrid`**, **`Procedural`**; 5 режимов визуального сравнения и встроенный **FK/IK Debug Overlay** (`F6`).
   - Производительность: **~0.050 мс** на 15-этапный кадр персонажа (500 шагов за 24.9 мс), zero-allocation буферы поз, нулевой GPU→CPU readback Onion Skin, Animation LOD.
2. **Настоящий Animation Mixer** (`PFLayeredAnimator2D`):
   - Честный **Crossfade** с сохранением предыдущего клипа или снимка позы при прерывании;
   - **Override** и **Additive** слои (относительно `reference_pose`), маски частей тела, синхронизация фазы (`walk ↔ run`), дистанционный шаг фазы и художественный тайминг (`animation_fps`: `8 / 12 / 16 / 20 / 24 / 30 / 60 FPS`, Frame Hold, индивидуальные кривые по частям тела).
3. **Contact IK, Foot Locking и Адаптация таза** (`PFFootStepper2D`, `PFPixelSkeleton2D`, `PFIKSolver2D`):
   - Клип управляет контактными окнами каждой стопы (`contact_near/far`, `foot_ik_weight_near/far`, `foot_pivot_near/far`);
   - Мировая и платформенная фиксация опорной стопы (**0.00 px** скольжения на 14° пандусе), адаптация таза ДО IK ног, точные лимиты колена и clamped 2-bone IK, честное освобождение над обрывом и в прыжке.
4. **Библиотека 25+ художественных клипов и 3 стиля** (`PFPoseLibrary`):
   - `idle`, `walk`, `run`, `start_walk`, `start_run`, `stop`, `turn`, `crouch`, `jump_anticipation`, `jump_takeoff`, `jump_rise`, `jump_apex`, `fall`, `soft_landing`, `heavy_landing`, `dash`, `dash_recovery`, `attack_anticipation`, `attack_action`, `attack_recovery`, `strike`, `hurt`, `stagger`, `death`, `interaction` + аддитивные `add_breath`, `add_land_impact`, `add_hurt_flinch`, `add_turn_lean`.
   - Стили: `agile_tuner` (16 FPS акценты), `heavy_watchman` (12 FPS масса и удержания), `balanced`.
5. **Гибридный Pixel Skinning (4 режима) + Temporal Pixel Stability** (`PFPixelSkin2D`, `PFSkinPartConfig`):
   - `PROCEDURAL_GEOMETRY`, `SPRITE_PARTS`, `ANGLE_ATLAS` (с угловым гистерезисом), `FULL_FRAME_OVERRIDE`.
6. **Процедурные многоногие существа** (`PFMultiLegCreature2D`):
   - 3 походки (**Tripod**, **Tetrapod**, **Wave**), проверка устойчивости, гибкий позвоночник, подстраивающийся под рельеф, и гибридные реакции.
7. **Визуальный редактор в Godot** (`PFAnimationTimelineDock` + 2D Viewport Gizmo в `plugin.gd`):
   - Перетаскивание суставов прямо в 2D-вьюпорте с **Undo/Redo**, скраббинг ключевых поз, Copy/Paste/Mirror Limbs, Contact N/F, IK-веса, FPS и сохранение `.tres`.

---

## Управление и запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `F1` студийная панель, `F6` FK/IK диагностика, **`F7` открыть Hybrid Animation Lab**.
- **В Hybrid Animation Lab (`game/scenes/hybrid_animation_lab.tscn`)**: клавиши `1`–`9` переключают режим, сравнение, скиннинг (`ProcGeo / SpriteParts / AngleAtlas / FullFrame`), стиль, художественный FPS, скорость, двойник **Old vs New**, FK/IK диагностику и Onion Skin; `Esc` — возврат в игру.

```sh
# 1. Импорт и проверка классов Godot 4
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --quit --path .

# 2. QA-тесты и бенчмарк Hybrid Animation Lab (14/14 PASS) + 4 кадра 480×270
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done

# 3. QA-прогон шоукейса «Ниже звона» (14/14 PASS) + 6 кадров 480×270
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_v3_shots --quit-when-done
```
