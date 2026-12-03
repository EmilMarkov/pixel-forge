# Pixel Forge — 2D Game Framework v5.1.1 & Pixel Forge Studio v1.0.1

Чистый самостоятельный репозиторий двух независимых, взаимодополняющих продуктов для Godot 4:

1. **Pixel Forge Framework v5.1.1** (`addons/pixel_forge/`) — модульная runtime-экосистема из **35/35 независимых модулей** (Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1+** + **Advanced Combat Framework 2D v5.1.1**). Полностью независим от Studio и работает в игре без установленного редакторского аддона.
2. **Pixel Forge Studio v1.0.1** (`addons/pixel_forge_studio/`, `addons/pixel_forge_animation/`, `addons/pixel_forge_gameplay/`, `addons/pixel_forge_combat/`) — набор **нативных Editor-only расширений редактора Godot 4.7+**: три независимых главных экрана (**`Animation`**, **`Gameplay`**, **`Combat`**) на едином ядре `PFStudioCore`, контекстные инструменты в штатном `2D` Viewport (`Bones | IK | Sockets | Hitboxes | Hurtboxes`), расширение штатного Godot Inspector (`EditorInspectorPlugin` + `Gameplay Tag Picker` + Sub-Element Proxies), штатные нижние панели (`PF Animation`, `PF Combat`), нативная вкладка **`Pixel Forge`** в штатном `Debugger`, контекстные меню FileSystem / Scene Tree и добровольный обратимый профиль `PixelForge2D`.

### Документация
- **Pixel Forge Studio v1.0.1 — Нативная архитектура и API:** **[docs/STUDIO_API.md](docs/STUDIO_API.md)**
- **Pixel Forge Studio v1.0.1 — Руководство пользователя (Workflows A–G):** **[docs/STUDIO_USER_GUIDE.md](docs/STUDIO_USER_GUIDE.md)**
- **Advanced Combat Framework 2D (v5.1.1 + §3.1–§3.7):** **[docs/COMBAT_API.md](docs/COMBAT_API.md)**
- **Gameplay Foundation & Ability System (v5.0.1 + v5.1):** **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- **Публичный Animation API (v4.2.1 + v5.1.1):** **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge Studio v1.0.1 (Native Editor Integration)

- **Без монолитной оболочки `"Studio"`:** полностью удалены дублирующие `Resource Browser`, `Shared Inspector`, `Document Bar`, вложенный Bottom Panel и чужеродная цветовая тема. Studio на 100% наследует тему, масштаб (`EditorScale`), иконки (`EditorIcons`) и язык (`EN`/`RU`) редактора Godot.
- **Три независимых нативных Main Screen EditorPlugins (`Animation`, `Gameplay`, `Combat`)** на едином ref-counted ядре `PFStudioCore`:
  - **Animation** — Actor-first тулбар + реальный художественный предпросмотр персонажей через **`PFPixelSkin2D`** (`Full Sprite` по реальным кадрам `mira.json`/`watchman.json`, `Hybrid Parts` с 16 реальными Angle Atlas текстурами частей тела, `Procedural`), честная проверка доступности режимов, `Fit Character` с целочисленным масштабом и синхронизация со штатной нижней панелью **`PF Animation`** и Godot Inspector (`PFStudioAnimEventProxy`).
  - **Gameplay** — структурированный поток выполнения способности (`Ability Flow`), изолированная песочница проверки (`Stamina`/`Cooldown`), граф зависимостей, компактное окно `Tag Browser` и синхронизация этапов Ability Task (`PFStudioAbilityTaskStepProxy`) и эффектов (`PFGameplayEffect`) напрямую со штатным Godot Inspector + нативным **Gameplay Tag Picker**.
  - **Combat** — художественный `Attack Preview` (Static + Isolated Simulation в отдельном `World2D`), интерактивный `Combo Graph` (`PFStudioComboNodeProxy` / `PFStudioComboTransitionProxy` в Inspector), совместимая вкладка `Classic Panel` и штатная нижняя панель **`PF Combat`** (6 раздельных дорожек без наложения окон, `+ Window` / `Duplicate` / `Delete`, прямой выбор `PFAttackWindow` в Godot Inspector).
- **Нативный `2D` Editor Viewport:** контекстная панель `CONTAINER_CANVAS_EDITOR_MENU` (`Select | Bones | IK | Sockets | Hitboxes | Hurtboxes | 1px | Overlays`), автоматическое скрытие на обычных узлах Godot, `Escape` для отмены перетаскивания, свободный Zoom/Pan и Compound Undo/Redo.
- **Штатный Godot `Debugger` -> вкладка `Pixel Forge`** (`Gameplay | Combat | Animation | Validation`) с реальным IPC-протоколом `pixel_forge:*` и честным статусом `Disconnected` без запущенной игры.
- **Безопасная координация Legacy-доков:** при активной Studio базовый `addons/pixel_forge/plugin.gd` уступает дублирующие legacy-доки и автоматически возвращает их при отключении Studio.
- **Производительность индексатора ресурсов (`S15`):** header-only сканирование `.tres` без `ResourceLoader.load` — **100 файлов: ~4.1 мс**, **1 000 файлов: ~41.7 мс**, **5 000 файлов: ~219.9 мс** (поиск по 5 000: ~6.03 мс).

---

## Ключевые возможности Pixel Forge Framework v5.1.1

1. **Математическая точность Swept Hitboxes и относительное движение (`PFHurtboxSnapshot`, §3.1–§3.7):**
   - Разделение `world_simulation_tick` / `world_contact_time` и `source/target_local_gameplay_time` при частичном Hit Stop (`PFCombatTime`), строгий транзитивный компаратор операций по квантованному `world_contact_quantized_key` в `PFCombatCoordinator2D`.
   - Кусочно-линейный сэмплинг сложных дуг `0° -> 90° -> 0°`, консервативные границы вращающегося Hurtbox (`PFHurtboxSnapshot.get_swept_bounds()`), честное разделение `sampling_error_within_tolerance` vs `guaranteed_coverage`.
   - Интеграция с реальным `PFAnimationController2D.sample_event_segment_logical()` и безопасная опциональная runtime-телеметрия `EngineDebugger.send_message("pixel_forge:combat_hit", ...)` (только в debug-сборке при активном отладчике).
2. **Подтверждённые показатели производительности Framework v5.1.1:**
   - **Локальная масштабируемость (`C14`):** `1: 0.04 мс` | `10: 1.22 мс` | `25: 3.09 мс` | `50: 6.22 мс` | `100: 12.71 мс/кадр`.
   - **Координированная масштабируемость (`C26`):** `1: 0.05 мс` | `10: 1.38 мс` | `25: 3.13 мс` | `50: 6.44 мс` | `100: 13.21 мс/кадр`.
   - **Стресс-тесты:** `C13` (**2 100 атак / 1 742 попаданий за 1 709.9 мс**, 0 утечек) и `C25` (**10 000 операций за 6 058.8 мс**, `resv = 0`).

---

## Scene-First структура проекта (`game/`)

- **`addons/pixel_forge_studio/tests/studio_qa_runner.tscn`** — автоматическая QA-сюита Pixel Forge Studio v1.0.1 (**15/15 PASS: S01–S15**).
- **`addons/pixel_forge_studio/tests/editor_visual_verifier.gd`** — живой графический верификатор реального Godot 4.7.2 Editor (**15/15 PASS** на 1440×900 и 1280×720, 15 реальных скриншотов редактора).
- **`game/scenes/combat_quality_lab.tscn`** — scene-first 7-зонная боевая лаборатория + полная Combat QA-сюита (**32/32 PASS: C01–C32**).
- **`game/scenes/gameplay_systems_lab.tscn`** — scene-first 6-зонная лаборатория GAS + полная QA-сюита (**24/24 PASS: G01–G24**).
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (**52/52 PASS: T1–T43**).
- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`, **42/42 PASS**, `35/35` модулей).
- **`game/resources/{gameplay,combat,animation}/*.tres`** — 18 реальных редактируемых ресурсов Миры для работы в Pixel Forge Studio.

---

## Управление и воспроизводимый запуск всех 6 QA-сюит (180/180 PASS)

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` Light Combo 1–2–3, `K` Heavy Strike, `L` Parry, `U` Block, `Shift` Dodge/Dash, `E` взаимодействие, `1–5` GAS-способности, `6` **Combat Quality Lab**, `F7` **Animation Quality Lab**, `F11` **Live Gameplay Debugger**, `F12` **Gameplay Systems Lab**.

```sh
# 1. Pixel Forge Studio v1.0.1 QA (15/15 PASS: S01–S15)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --quit-when-done

# 2. Реальная живая проверка в графическом Godot 4.7.2 Editor (15/15 PASS + 15 скриншотов)
PF_STUDIO_VISUAL_QA_DIR=/tmp/pf_studio_v101_shots /Applications/Godot_mono.app/Contents/MacOS/Godot --editor --windowed --resolution 1440x900 --path .

# 3. Combat Quality Lab QA (32/32 PASS: C01–C32)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/combat_quality_lab.tscn -- --qa --quit-when-done

# 4. Gameplay Systems Lab QA (24/24 PASS: G01–G24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 5. Animation Quality Lab QA (52/52 PASS: T1–T43)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 6. Showcase QA «Ниже звона» (42/42 PASS: 35/35 модулей + Combat Framework v5.1.1)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
