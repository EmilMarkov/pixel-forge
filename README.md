# Pixel Forge v4.2.1 — Полная 2D-экосистема (29/29 модулей) & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**29/29 независимых модулей** Godot 4 — Этапы 1–5 + **Animation API Hardening v4.2.1**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`: Причал, Мостик, Мастерская Восьмого звона) и интерактивной лаборатории **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`).

> **Pixel Forge v4.2.1** — стабильная базовая версия анимационной системы перед началом разработки **Pixel Forge v5.0 (Gameplay Foundation, Gameplay Ability System и Combat Framework)**.

Полная техническая документация по публичному API, жизненному циклу экземпляров, политикам отмены, временной геометрии событий, снимкам состояния и примерам интеграции GAS / Combat Framework: **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**.

---

## Ключевые возможности Hybrid Pixel Animation System (v4.2.1)

1. **Закалённый жизненный цикл событий и экземпляров (v4.2.1)** (`PFLayeredAnimator2D`, `PFAnimationController2D`):
   - **Безопасная отмена внутри активного `batch`**: состояние отмены хранится отдельно от очереди в реестре `Playback Instance` (`PLAYING`, `COMPLETED`, `INTERRUPTED`, `CANCELLED`, `STOPPED`, `EVICTED`, `UNKNOWN`) и проверяется перед отправкой каждого элемента `batch` с поддержкой политик `suppress_pending`, `flush_gameplay_only` и `flush_all`.
   - **Защита от повторного входа** (`flush_pending_events` и `step_pipeline` reentrancy guard), гарантия единственного терминального сигнала (`clip_finished` не смешивается с `clip_interrupted`) и ограниченная история дедупликации (`emitted_keys <= 9` ключей и `retained_instances <= 129` за 65+ минут ускоренной симуляции).
   - **Точные границы событий (`0.0` и `1.0`)** и семантическая идентичность событий на **30 / 60 / 120 / 144 / 200 Гц + uneven `dt`** (`phase_spread = 0.0000`).
2. **Event-Time vs Final-Pose Geometry & Замороженный `Final Animation Snapshot`**:
   - Каждое событие содержит `event_time_in_tick`, `event_normalized_time`, `event_frame`, `final_frame`, `event_socket_world_logical/visual`, `final_socket_world_logical/visual` и честный `event_geometry_source` (`exact` / `sampled` / `interpolated` / `final_pose_fallback` / `unavailable`) — без мутации гистерезиса атласа или IK.
   - `get_final_animation_snapshot()` возвращает замороженную неизменяемую копию завершённого прохода с раздельными блоками `locomotion`, `visual_authority` (`full_sprite` vs `layered_hybrid`) и `layers`.
3. **Атомарный публичный Animation API, владение оверрайдами и Fixed-Tick режим**:
   - Строгая семантика `play_oneshot()` и `play_loop()` с валидацией до изменения состояния (`last_play_error`, 0 ложных `state_changed`) и опциональным поэкземплярным `allow_mode_override` без мутации `PFPixelPoseClip.loop`.
   - Разделение `stop_layer()`, `interrupt_layer()` и визуального `fade-out` (замороженный `fadeout_snapshot`, 0 игровых событий во время затухания).
   - Владение процедурными переопределениями (`owner_id` / token) и явный режим фиксированного тика `manual_step_mode = true` + `step_fixed_tick()`.
4. **Единый 16-этапный конвейер, Visual Sockets & Pre-Draw Rendered Pose** (`PFPixelSkin2D`, `PFSkinPartConfig`):
   - **Ноль** вычислений атласов, поз и IK внутри `_draw()` (`diag_draw_atlas_resolves == 0`), 71 гибридный PNG-ассет Миры и Дозорного, 3× контакт-листы проверки метаданных.
   - Производительность: **0.237 мс** на 1 персонажа и **2.378 мс/кадр** на 10 персонажей одновременно (при бюджете 16.6 мс).
5. **11-этапный конвейер многоногих существ (`PFMultiLegCreature2D`) и Fixed-Timestep ткань (`PFClothBanner2D`)**:
   - 6-ногие, 8-ногие арахниды (`arachnid_stalker`) и многоножки с пост-IK подтверждением опор (`diag_ik_solves_in_draw == 0`, `diag_false_support_count == 0`, `max_ik_err = 0.00 px`).
   - Ткань на статичных (`0.0000 px`) и движущихся/вращающихся (`0.008 px`) креплениях независима от FPS (30..200 Гц + uneven `dt`).

---

## Scene-First архитектура демо-проекта (работа через редактор Godot 4)

Демонстрационный проект собран как **полноценный сценовый проект Godot 4** — каждый персонаж, интерактивный проп, комната, интерфейс и лаборатория оформлены как самостоятельные редактируемые `.tscn`-сцены и `.tres`-ресурсы, готовые к визуальной настройке и интеграции геймплейных систем (GAS, Combat, Interaction):

- **Главные сцены (`game/scenes/`):**
  - `main.tscn` — корневая сцена шоукейса (`PFPixelViewport`, `ShowcaseAudio`, `RoomHolder`, вложенный инстанс `Hero`, `ShowcaseCamera`, `JuiceManager`, `PostProcess`, `HudLayer` с `@tool`-узлом `HudCanvas`, студийной панелью `StudioBar` и 10 кнопками `PFAnimatedButton`, `@export room_scenes`).
  - `hybrid_animation_lab.tscn` — сцена полигона анимаций (`LabPixelViewport`, `LabEnv`, `LabKeyLight`, `LabRimLight`, `MovingPlatform`, вложенный `HybridHero`, `OldSineTwin`, `LabTripodSpider`, `LabWaveCentipede`, `LabVelvetCurtain`, `LabHud`).
- **Сцены акторов и пропов (`game/scenes/actors/`, `game/scenes/props/`):**
  - `actors/hero.tscn` — Мира со всеми 13 дочерними узлами Pixel Forge (`HeroShadow`, `HeroSkeleton`, `HeroSkin`, `HeroAnimator`, `HeroFootIK`, `HeroHeadLook`, `HeroProcedural`, `HeroAnimController`, VFX/Trails/Footprints), связанными через `NodePath` и общий ресурс `mira_rig_profile.tres`.
  - `actors/watchman.tscn` — Дозорный со всеми 11 узлами (`WatchmanSkeleton`, `WatchmanSkin`, `WatchmanAnimController`, `WatchmanDissolve`, `WatchmanBanishTimeline`, `WatchmanWeaponTrail`) и ресурсом `watchman_rig_profile.tres`.
  - `props/pier_bell.tscn` и `props/great_bell.tscn` — интерактивные колокола (`BellStand`, `BellPivot/BellSprite`, `BellLight`, `BellShockwave`, `BellResonanceVfx`, `BellVfxTimeline`).
- **Сцены комнат (`game/scenes/rooms/`):**
  - `rooms/room_pier.tscn` (`RoomPier`) — причал с `TileMapLayer`, `PFParallaxRig2D`, `PFSmartTileDecorator`, вложенным `PierBell`, воротами, вымпелами, цепью, камышом, водой, отражениями, погодой, мировыми часами, разрушаемыми ящиками и маркерами спавна.
  - `rooms/room_bridge.tscn` (`RoomBridge`) — служебный мостик с каналом, цепью крана, знаменем и вложенным инстансом `BridgeWatchman` (`watchman.tscn`).
  - `rooms/room_workshop.tscn` (`RoomBellHall`) — мастерская с вложенным `GreatEighthBell` (`great_bell.tscn`), бархатным занавесом `PFClothCurtain2D`, часовым пауком `PFMultiLegCreature2D`, флюидом `PFGridFluid2D`, зоной камеры `PFCameraZone2D` и окклюзией звука `PFOccludedAudio2D`.
- **Общие ресурсы (`game/resources/`):**
  - `profiles/` — `mira_rig_profile.tres`, `watchman_rig_profile.tres` (`PFRigProfile` со всеми привязанными `PFSkinPartConfig` и Angle Atlas).
  - `tilesets/` — `c1_pier_tileset.tres`, `c1_bridge_tileset.tres`, `c1_workshop_tileset.tres` (`TileSet` для нативных `TileMapLayer`).
  - `sprite_frames/` — 13 общих `SpriteFrames` `.tres` ресурсов для анимированных пропов и NPC.

---

## Управление и запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `F1` студийная панель, `F6` FK/IK + Visual Sockets диагностика, **`F7` открыть Animation Quality Lab**.
- **В Animation Quality Lab (`game/scenes/hybrid_animation_lab.tscn`)**: `1`–`9`, `0` (переключение компонентов IK/Pelvis/Secondary), `L` (Phase Lock), `Space` / `.` (пауза и покадровый шаг), `Esc` — возврат в игру.

```sh
# 1. QA-тесты и бенчмарк Animation Quality Lab (51/51 PASS: v4.2 + Группы A–F + 65+ мин стресс + Multi-Hz)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done

# 2. QA-прогон 3-комнатного шоукейса «Ниже звона» (39/39 PASS) + 9 кадров 480×270
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_shots --quit-when-done
```
