# Pixel Forge — 2D Game Framework v5.1.1 & Pixel Forge Studio v1.0

Чистый самостоятельный репозиторий двух независимых, взаимодополняющих продуктов для Godot 4:

1. **Pixel Forge Framework v5.1.1** (`addons/pixel_forge/`) — модульная runtime-экосистема из **35/35 независимых модулей** (Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1+** + **Advanced Combat Framework 2D v5.1.1**). Полностью независим от Studio и работает в игре без установленного редакторского аддона.
2. **Pixel Forge Studio v1.0.0** (`addons/pixel_forge_studio/`) — самостоятельный **Editor-only** аддон с главным экраном **`Studio`**, 5 унифицированными рабочими пространствами (`Overview`, `Gameplay`, `Combat`, `Animation`, `Diagnostics`), общими компонентами (`Resource Library`, `Shared Inspector`, `Isolated Preview Sandbox`, `Shared Timeline`, `Graph Editor`, `Command Palette`), пресетами раскладок, безопасным 2D `EditorFeatureProfile` и нулевыми жёсткими parse-зависимостями от Framework в ядре.

### Документация
- **Pixel Forge Studio v1.0 — Архитектура и API расширений:** **[docs/STUDIO_API.md](docs/STUDIO_API.md)**
- **Pixel Forge Studio v1.0 — Руководство пользователя:** **[docs/STUDIO_USER_GUIDE.md](docs/STUDIO_USER_GUIDE.md)**
- **Advanced Combat Framework 2D (v5.1.1 + §3.1–§3.7):** **[docs/COMBAT_API.md](docs/COMBAT_API.md)**
- **Gameplay Foundation & Ability System (v5.0.1 + v5.1):** **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- **Публичный Animation API (v4.2.1 + v5.1.1):** **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge Studio v1.0

- **Main Screen `Studio` (`addons/pixel_forge_studio/`):** Единая оболочка рядом с `2D` и `Script`, автоматическая приостановка `SubViewport` Preview при переключении экранов/пространств и сохранение открытых документов.
- **5 унифицированных Workspaces (Scene-First `.tscn`, ленивое создание и переиспользование):**
  - **Overview** — сводка проекта, живой реестр 35/35 модулей Framework, быстрый запуск 2D Feature Profile и валидации.
  - **Gameplay** — структурированный редактор `PFGameplayAbility`/`PFGameplayEffect`/`PFAttributeDefinition`, иерархический Tag Browser с поиском использований и Dependency Graph.
  - **Combat** — Static Authoring Preview (`PFCombatTimelineContract`) и полностью изолированный `Isolated Simulation Preview` (`own_world_2d = true`), общий Combat Timeline с Compound Undo/Redo, интерактивный `PFComboDefinition` Graph Editor и совместимая вкладка `PFCombatEditorPanel`.
  - **Animation** — изолированный предпросмотр `PFPixelPoseClip`/`PFRigProfile` с реальным `PFAnimationController2D.DisplayMode`, оверлеями Skeleton/Sockets/Contacts и общим Animation Timeline.
  - **Diagnostics** — честное разделение 4 источников данных (`Static Editor`, `Isolated Preview`, `Running Game` [honest Disconnected], `Replay`), ограниченный буфер событий (`500`) и сводка валидации проекта.
- **Производительность индексатора ресурсов (`S20`):** header-only сканирование `.tres` без `ResourceLoader.load` — **100 файлов: ~4.3 мс**, **1 000 файлов: ~42.5 мс**, **5 000 файлов: ~225.6 мс** (поиск по 5 000: ~5.9 мс); инициализация Studio: **~26–29 мс**.

---

## Ключевые возможности и финализация Pixel Forge Framework v5.1.1

1. **Математическая точность Swept Hitboxes и относительное движение (`PFHurtboxSnapshot`, §3.1–§3.7):**
   - Разделение `world_simulation_tick` / `world_contact_time` и `source/target_local_gameplay_time` при частичном Hit Stop (`PFCombatTime`), строгий транзитивный компаратор операций по квантованному `world_contact_quantized_key` в `PFCombatCoordinator2D`.
   - Кусочно-линейный сэмплинг сложных дуг `0° -> 90° -> 0°` (`_clip_piecewise_poses`), консервативные границы вращающегося Hurtbox (`PFHurtboxSnapshot.get_swept_bounds()`), честное разделение `sampling_error_within_tolerance` vs `guaranteed_coverage`.
   - Проверка `Dodge` с учётом `has_tag_from_other_owner("state.invulnerable", "defense:dodge_iframe")` и интеграция с реальным `PFAnimationController2D.sample_event_segment_logical()`.
2. **Подтверждённые показатели производительности Framework v5.1.1:**
   - **Локальная масштабируемость (`C14`):** `1: 0.04 мс` | `10: 1.26 мс` | `25: 3.24 мс` | `50: 6.37 мс` | `100: 12.79 мс/кадр`.
   - **Координированная масштабируемость (`C26`):** `1: 0.05 мс` | `10: 1.62 мс` | `25: 4.14 мс` | `50: 7.75 мс` | `100: 15.69 мс/кадр`.
   - **Стресс-тесты:** `C13` (**2 100 атак / 1 742 попаданий за 1 676.8 мс**, 0 утечек) и `C25` (**10 000 операций за 5 875.0 мс**, `resv = 0`).

---

## Scene-First структура проекта (`game/`)

- **`addons/pixel_forge_studio/tests/studio_qa_runner.tscn`** — полная QA-сюита Pixel Forge Studio v1.0 (**20/20 PASS: S01–S20**, Golden Workflows A–D, бенчмарк 100/1000/5000 + графические скриншоты UI).
- **`game/scenes/combat_quality_lab.tscn`** — scene-first 7-зонная боевая лаборатория + полная Combat QA-сюита (**32/32 PASS: C01–C32**).
- **`game/scenes/gameplay_systems_lab.tscn`** — scene-first 6-зонная лаборатория GAS + полная QA-сюита (**24/24 PASS: G01–G24**).
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (**52/52 PASS: T1–T43**).
- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`, **42/42 PASS**, `35/35` модулей).
- **`game/resources/{gameplay,combat,animation}/*.tres`** — 18 реальных редактируемых ресурсов Миры для работы в Pixel Forge Studio.

---

## Управление и воспроизводимый запуск всех 5 QA-сюит (170/170 PASS)

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` Light Combo 1–2–3, `K` Heavy Strike, `L` Parry, `U` Block, `Shift` Dodge/Dash, `E` взаимодействие, `1–5` GAS-способности, `6` **Combat Quality Lab**, `F7` **Animation Quality Lab**, `F11` **Live Gameplay Debugger**, `F12` **Gameplay Systems Lab**.

```sh
# 1. Pixel Forge Studio v1.0 QA + графические UI-скриншоты 1366x768 (20/20 PASS: S01–S20)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://addons/pixel_forge_studio/tests/studio_qa_runner.tscn -- --qa --shotdir=/tmp/pf_studio_shots --quit-when-done

# 2. Combat Quality Lab QA (32/32 PASS: C01–C32)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/combat_quality_lab.tscn -- --qa --quit-when-done

# 3. Gameplay Systems Lab QA (24/24 PASS: G01–G24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 4. Animation Quality Lab QA (52/52 PASS: T1–T43)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 5. Showcase QA «Ниже звона» (42/42 PASS: 35/35 модулей + Combat Framework v5.1.1)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
