# Pixel Forge v5.1.1 — Полная 2D-экосистема (35/35 модулей), GAS & Hardened Combat Framework 2D

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**35/35 независимых модулей** Godot 4 — Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1+** + **Advanced Combat Framework 2D v5.1.1 — Combat Accuracy & Lifecycle Hardening**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`), полигона анимаций **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`), scene-first лаборатории игровых систем **`Gameplay Systems Lab`** (`game/scenes/gameplay_systems_lab.tscn`) и scene-first боевой лаборатории **`Combat Quality Lab`** (`game/scenes/combat_quality_lab.tscn`).

- Документация по Advanced Combat Framework 2D (**v5.1.1** + 10 примеров GDScript): **[docs/COMBAT_API.md](docs/COMBAT_API.md)**
- Документация по Gameplay Foundation & Ability System (v5.0.1 + v5.1 §4 + v5.1.1): **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- Документация по публичному Animation API (v4.2.1 + v5.1.1): **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности и стабилизация Pixel Forge v5.1.1

1. **Математическая точность Swept Hitboxes и относительное движение (`PFHurtboxSnapshot`):**
   - Консервативный Broad Phase для вращающихся дуг (`compute_broad_phase_aabb`, `compute_piecewise_broad_phase_aabb`) — без промахов на широких взмахах `120°–175°`.
   - Честная семантика бюджета сэмплинга: `requested_intervals`, `actual_intervals`, `sample_count = actual_intervals + 1`, `guaranteed_coverage`, 5-компонентный `geometry_errors` и `"swept_budget_limited"` **без** искусственного раздувания радиуса капсулы.
   - Аналитический sweep **`Weapon(t)` против `Hurtbox(t)`** для `Circle`, `Capsule`, `Rectangle` и `Segment` без перемещения реальных `CollisionObject2D` + монотонный счётчик разрывов `PFHurtbox2D.notify_discontinuity()`.
2. **Строгий жизненный цикл атак, окон событий и владение ресурсами:**
   - Отложенное естественное завершение (`pending_natural_completion`) гарантирует разрешение попаданий на финальном тике и для коротких однотиковых атак.
   - Журнал переходов `ANIMATION_EVENT_DRIVEN` окон (без слияния повторных `OPEN/CLOSE` с уникальным `window_occurrence_id`), строгая проверка `playback_instance_id`, Hit Stop gating (`is_gameplay_frozen()`), композитные `owner_token`, подсчёт ссылок `active_hitbox_owners` и безопасная замена действия `can_activate_ability_replacing()`.
3. **Точное время контакта, опциональный `PFCombatCoordinator2D` и атомарный GAS-урон:**
   - Полуоткрытая история защитных окон **`[start, end)`** (`MAX_HISTORY_INTERVALS = 32`), оцениваемая в фактический `estimated_contact_time`; разграничение Dodge i-frames и внешнего `state.invulnerable`.
   - Опциональный сценовый `PFCombatCoordinator2D` — полная независимость взаимных атак, парирований и снарядов от порядка узлов в Scene Tree с единым детерминированным компаратором операций.
   - Одноразовый `PFHitRequest`, резервирование `PFHitRegistry` (`AVAILABLE -> RESERVED -> CONSUMED`) до `combat.hit.detected`, единая транзакция `PFAbilitySystemComponent.apply_resolved_damage()`, точная математика `actual_shield_damage` vs `shield_absorbed`, защита `custom_calculator` (`FORMULA_ONLY`), проверка «стена до цели» у `PFProjectile2D` и полная миграция атак Дозорного на `WatchmanCombat` без legacy-обхода в `main.gd`.
4. **Диагностика и готовность к Pixel Forge Studio v1.0:**
   - Стандартизованные `PFHitResult.rejection_code` (§67), хронологическая трасса тика в `PFCombatFrameInspector` и `PFCombatDebugger`, отображение Broad Phase AABB + относительного движения в `PFCombatDebugDraw2D`.
   - `PFCombatTimelineContract` (чистый безпобочный preview поверх существующих `Resource`) и отвязанный от `EditorPlugin` модуль `PFCombatEditorPanel` (сохранён совместимый `PFCombatEditorDock`).
5. **Подтверждённые показатели производительности и надёжности (v5.1.1):**
   - **Локальная масштабируемость (`C14`):** `1: 0.04 мс` | `10: 1.18 мс` | `25: 2.87 мс` | `50: 5.97 мс` | `100: 12.21 мс/кадр`.
   - **Координированная масштабируемость (`C26`):** `1: 0.05 мс` | `10: 1.57 мс` | `25: 3.46 мс` | `50: 7.18 мс` | `100: 14.49 мс/кадр` (headless: `100: 12.52 мс`).
   - **Микропрофилировщик (`C14`):** `DiscreteHB = 21.6 µs`, `SweptHB = 78.9 µs`, `HitResolver = 182.4 µs`, `HitRegistry = 1.7 µs`.
   - **Стресс-тесты:** `C13` (**2 100 атак / 1 742 попаданий за 1 590.5 мс**, 0 утечек) и `C25` (**10 000 операций за 5 789.9 мс**, `resv = 0`, все истории и буферы строго ограничены).

---

## Scene-First структура проекта (`game/`)

- **`game/scenes/combat_quality_lab.tscn`** — scene-first 7-зонная боевая лаборатория + полная Combat QA-сюита (**27/27 PASS: C01–C27**).
- **`game/scenes/gameplay_systems_lab.tscn`** — scene-first 6-зонная лаборатория GAS + полная QA-сюита (**24/24 PASS: G01–G24**).
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (**52/52 PASS: T1–T43**).
- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`, **42/42 PASS**, `35/35` модулей).
- **`game/scenes/actors/{hero,watchman,lab_spider,ranged_sentinel}.tscn`**, **`game/scenes/combat/{combat_target_dummy,combat_swept_arena,combat_projectile_wall}.tscn`** — редактируемые сцены Godot 4.

---

## Управление и воспроизводимый запуск всех 4 QA-сюит

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` Light Combo 1–2–3, `K` Heavy Strike, `L` Parry, `U` Block, `Shift` Dodge/Dash, `E` взаимодействие, `1–5` GAS-способности, `6` **Combat Quality Lab**, `F7` **Animation Quality Lab**, `F11` **Live Gameplay Debugger**, `F12` **Gameplay Systems Lab**.

```sh
# 1. Combat Quality Lab QA + визуальные контакт-листы (27/27 PASS: C01–C27)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1280x720 --path . res://game/scenes/combat_quality_lab.tscn -- --qa --shotdir=/tmp/pf_v511/combat_lab --quit-when-done

# 2. Gameplay Systems Lab QA (24/24 PASS: G01–G24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 3. Animation Quality Lab QA (52/52 PASS: T1–T43)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1280x720 --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 4. Showcase QA «Ниже звона» (42/42 PASS: 35/35 модулей + Combat Framework v5.1.1)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
