# Pixel Forge — 2D Game Framework v5.1.1+ & Pixel Forge Studio v1.0.2

Чистый самостоятельный репозиторий двух независимых, взаимодополняющих продуктов для Godot 4:

1. **Pixel Forge Framework v5.1.1+** (`addons/pixel_forge/`) — модульная runtime-экосистема из **35/35 независимых модулей** (Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1+** + **Advanced Combat Framework 2D v5.1.1** + opt-in debug-телеметрия `pixel_forge:*` с нулевым оверхедом в release-сборках). Полностью независим от Studio и работает в игре без установленного редакторского аддона.
2. **Pixel Forge Studio v1.0.2** (`addons/pixel_forge_studio/`, `addons/pixel_forge_animation/`, `addons/pixel_forge_gameplay/`, `addons/pixel_forge_combat/`) — **универсальный, готовый к продакшену** набор **нативных Editor-only расширений редактора Godot 4.7+** с **нулевой зависимостью от шоукейса** (`res://game/`): три независимых главных экрана (**`Animation`**, **`Gameplay`**, **`Combat`**) на едином ядре `PFStudioCore`, контекстные инструменты в штатном `2D` Viewport (`Bones | IK | Sockets | Hitboxes | Hurtboxes`), расширение штатного Godot Inspector (`EditorInspectorPlugin` + `Gameplay Tag Picker` + стабильные Sub-Element Proxies), штатные нижние панели (`PF Animation`, `PF Combat`), многоакторная вкладка **`Pixel Forge`** в штатном `Debugger`, контекстные меню FileSystem / Scene Tree и добровольный обратимый профиль `PixelForge2D`.

### Документация
- **Pixel Forge Studio v1.0.2 — Универсальная архитектура и API:** **[docs/STUDIO_API.md](docs/STUDIO_API.md)**
- **Pixel Forge Studio v1.0.2 — Руководство пользователя (Clean Project + создание независимого персонажа с нуля):** **[docs/STUDIO_USER_GUIDE.md](docs/STUDIO_USER_GUIDE.md)**
- **Архитектурный план Studio v1.1 — Gameplay Designer:** **[docs/GAMEPLAY_DESIGNER_DESIGN.md](docs/GAMEPLAY_DESIGNER_DESIGN.md)**
- **Advanced Combat Framework 2D (v5.1.1 + §3.1–§3.7):** **[docs/COMBAT_API.md](docs/COMBAT_API.md)**
- **Gameplay Foundation & Ability System (v5.0.1 + v5.1):** **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- **Публичный Animation API (v4.2.1 + v5.1.1):** **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge Studio v1.0.2 (Universal Editor Hardening)

- **100% универсальность и 0 зависимостей от шоукейса:**
  - Полностью удалены все хардкод-ссылки на `res://game/`, `Mira`, `Hero`, `Watchman` и шоукейс-ассеты из всех 4 аддонов Studio (проверено автотестом `S18`: **0 leaks**).
  - Введён расширяемый контракт **`PFStudioPreviewProvider`** (регистрация через `[pixel_forge_studio] preview_providers` в `project.godot` или `PFStudioCore.register_preview_provider()`). Шоукейс-провайдер вынесен в `game/scripts/showcase_studio_preview_provider.gd`.
  - Универсальный **`PFStudioResourceIndex`** сканирует `res://` по умолчанию (пропуская `.godot`, `.git`, `.import`, `.mono`, `addons`, `orig`, `builds`, `export`).
  - Честный **`PFStudioActorPreviewRig`** поддерживает режимы **Full Artistic**, **Skeleton-Only** (без `PFPixelSkin2D`), **Rig-Only** и чистый **Empty State** без скрытых фолбэков на демо-персонажей.
  - Универсальный **`PFStudioActorContextResolver`** поддерживает произвольно вложенные иерархии (`Actor/Visuals/Skeleton`, `Actor/Gameplay/Combat`), строгую изоляцию границ акторов в многоакторных сценах (`Boss -> Turret`, `Arena -> Drone1..N`), явное разделение владения ресурсами (`[Actor]`, `[Shared]`, `[Project]`, `[Open]`), закрепление актора (`Pin`) и авто-инвалидацию при смене сцены.
- **Надёжность редактирования, Undo/Redo и Inspector Proxies:**
  - Создание ресурсов с нуля прямо в редакторах (`+ Clip`, `+ Attack`, `+ Ability`, `+ Effect`) + строгий контракт **Save / SubResource Save / Save As** с явным `error_string(err)` и предупреждением о `[Shared]`-ресурсах.
  - Безопасная отмена перетаскивания позы (`Esc`) даже на пустых клипах с 0 ключами (`_pose_drag_has_snapshot`), разрешение удаления последнего ключевого кадра и сохранение идентичности соседних `PFPixelPose` при вставках/удалениях/перетаскиваниях.
  - Исправленный **`PFStudioUndoRedoService`** с корректной маршрутизацией сцен/ресурсов (`_undo_history_stack` / `_redo_history_stack`) и **сессионным удержанием прокси без лимита в 64 объекта** (проверено на >100 подряд прокси-выборах в `S22` и `C-E08`).
  - Все 5 Inspector Proxies (`PoseKeyframe`, `AnimEvent`, `ComboNode`, `ComboTransition`, `AbilityTaskStep`) работают по стабильной идентичности элемента с защитой `is_proxy_stale()` от повреждения соседей.
- **Живая многоакторная диагностика в штатном Godot `Debugger` (`Pixel Forge`):**
  - Реальная rate-limited (100 мс) debug-only телеметрия с нулевым оверхедом в release: `pixel_forge:gameplay_snap` (из публичного `PFAbilitySystemComponent.get_debug_snapshot()`), `pixel_forge:anim_snap` (из `PFAnimationController2D.get_final_animation_snapshot()` + `get_diagnostics_snapshot()`, **0 лишних IK-расчётов**), обогащённый `pixel_forge:combat_hit` с дедупликацией по `hit_id`.
  - Многоакторный селектор `Live Actor:` с уникальным `actor_key` (различает даже 20+ одноимённых узлов `Drone`), честное состояние `Disconnected` вне сессии и полный сброс при остановке игры.
- **Честное позиционирование `Gameplay` и 5-плагинный жизненный цикл:**
  - `Gameplay` честно отображает read-only **`Ability Structure Overview`** и изолированный **`Activation Tester`** с явным отображением песочных атрибутов (`health=100, stamina=100, mana=100`), реальных кодов отказа GAS и границ охвата (полноценный Ability Composer, Simulation Lab и Balance Database спроектированы для v1.1 в [`docs/GAMEPLAY_DESIGNER_DESIGN.md`](docs/GAMEPLAY_DESIGNER_DESIGN.md)).
  - Безопасная координация всех 5 плагинов в любом порядке включения: отключение `pixel_forge_studio` (`is_core_plugin`) мгновенно возвращает legacy-доки базового Framework, а `main_editor_registered` позволяет нижним панелям автоматически подключаться к поздно включённым Main Screen редакторам.
- **Измеренные метрики производительности (`S15`, `S24`):**
  - Header-only сканирование `.tres`: **100 файлов — 4.1 мс**, **1 000 файлов — 41.5 мс**, **5 000 файлов — 218.6 мс** (поиск по 5 000 — **6.00 мс**).
  - 20 циклов открытия/закрытия редакторов (`S24`): **среднее 97.76 мс/цикл** (`1 955.2 мс` суммарно), **`child_delta = 0`** (0 утечек узлов UI).

---

## Установка в чистый проект Godot (Clean Project)

1. Скопируйте в `res://addons/` вашего проекта `addons/pixel_forge/` (runtime Framework) и `addons/pixel_forge_studio/` + нужные Main Screen плагины (`pixel_forge_animation/`, `pixel_forge_combat/`, `pixel_forge_gameplay/`).
2. Включите плагины в **Project -> Project Settings -> Plugins**.
3. Не копируйте `game/` — Studio работает полностью автономно на любых ваших сценах и `.tres`-ресурсах (пошаговое руководство по созданию первого независимого персонажа — в **[docs/STUDIO_USER_GUIDE.md](docs/STUDIO_USER_GUIDE.md)**).

---

## Ключевые возможности Pixel Forge Framework v5.1.1+

1. **Математическая точность Swept Hitboxes и относительное движение (`PFHurtboxSnapshot`, §3.1–§3.7):**
   - Разделение `world_simulation_tick` / `world_contact_time` и `source/target_local_gameplay_time` при частичном Hit Stop (`PFCombatTime`), строгий транзитивный компаратор операций по квантованному `world_contact_quantized_key` в `PFCombatCoordinator2D`.
   - Кусочно-линейный сэмплинг сложных дуг `0° -> 90° -> 0°`, консервативные границы вращающегося Hurtbox (`PFHurtboxSnapshot.get_swept_bounds()`), честное разделение `sampling_error_within_tolerance` vs `guaranteed_coverage`.
   - Декларативный экспорт `@export var pose_clips: Array[PFPixelPoseClip]` в `PFLayeredAnimator2D` (100% обратно совместим).
2. **Подтверждённые показатели производительности Framework v5.1.1:**
   - **Локальная масштабируемость (`C14`):** `1: 0.04 мс` | `10: 1.22 мс` | `25: 3.09 мс` | `50: 6.22 мс` | `100: 12.71 мс/кадр`.
   - **Координированная масштабируемость (`C26`):** `1: 0.05 мс` | `10: 1.38 мс` | `25: 3.13 мс` | `50: 6.44 мс` | `100: 13.21 мс/кадр`.
   - **Стресс-тесты:** `C13` (**2 100 атак / 1 742 попаданий**), `C25` (**10 000 операций**, `resv = 0`).

---

## Результаты всех 7 QA-сюит v1.0.2 (199/199 PASS, 0 FAIL)

| # | Сюита | Результат |
| :--- | :--- | :--- |
| 1 | **Pixel Forge Studio v1.0.2 QA (`S01–S24`)** — `addons/pixel_forge_studio/tests/studio_qa_runner.tscn` | **24/24 PASS** |
| 2 | **Clean Third-Party Project Live Godot 4.7.2 Editor QA (`C-E01–C-E09`)** — изолированный проект без `res://game/` | **9/9 PASS** |
| 3 | **Showcase Live Godot 4.7.2 Editor Visual QA (`E01–E16`)** — `editor_visual_verifier.gd` | **16/16 PASS** |
| 4 | **Combat Quality Lab QA (`C01–C32`)** — `game/scenes/combat_quality_lab.tscn` | **32/32 PASS** |
| 5 | **Gameplay Systems Lab QA (`G01–G24`)** — `game/scenes/gameplay_systems_lab.tscn` | **24/24 PASS** |
| 6 | **Hybrid Animation Quality Lab QA (`T1–T43`)** — `game/scenes/hybrid_animation_lab.tscn` | **52/52 PASS** |
| 7 | **Showcase E2E QA «Ниже звона»** — `game/scenes/main.tscn` (`35/35` модулей) | **42/42 PASS** |

### Воспроизводимый запуск QA-сюит

```sh
# 1. Pixel Forge Studio v1.0.2 QA (24/24 PASS: S01–S24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --quit-when-done

# 2. Живая графическая проверка в Godot 4.7.2 Editor (16/16 PASS + скриншоты)
PF_STUDIO_VISUAL_QA_DIR=/tmp/pf_studio_v102_shots /Applications/Godot_mono.app/Contents/MacOS/Godot --editor --windowed --resolution 1440x900 --path .

# 3. Combat Quality Lab QA (32/32 PASS: C01–C32)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/combat_quality_lab.tscn -- --qa --quit-when-done

# 4. Gameplay Systems Lab QA (24/24 PASS: G01–G24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 5. Animation Quality Lab QA (52/52 PASS: T1–T43)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 6. Showcase QA «Ниже звона» (42/42 PASS: 35/35 модулей + Combat Framework v5.1.1)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
