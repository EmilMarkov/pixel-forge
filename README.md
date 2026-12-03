# Pixel Forge v5.1 — Полная 2D-экосистема (35/35 модулей), GAS & Advanced Combat Framework 2D

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**35/35 независимых модулей** Godot 4 — Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1 + §4 Hardening** + **Advanced Combat Framework 2D v5.1**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`), полигона анимаций **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`), scene-first лаборатории игровых систем **`Gameplay Systems Lab`** (`game/scenes/gameplay_systems_lab.tscn`) и scene-first боевой лаборатории **`Combat Quality Lab`** (`game/scenes/combat_quality_lab.tscn`).

- Документация по Advanced Combat Framework 2D (v5.1 + 10 примеров GDScript): **[docs/COMBAT_API.md](docs/COMBAT_API.md)**
- Документация по Gameplay Foundation & Ability System (v5.0.1 + v5.1 §4): **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- Документация по публичному Animation API (v4.2.1 + §3): **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge v5.1 — Advanced Combat Framework 2D

1. **Единый боевой конвейер поверх GAS (ZERO дублирования систем):**
   - `PFCombatComponent`, `PFCombatContext`, `PFCombatTime` (локальные домены Hit Stop `PRESENTATION_ONLY` / `ACTOR_COMBAT_FREEZE` / `GAMEPLAY_LOCAL_FREEZE` — без мутации `Engine.time_scale`).
   - `PFAttackDefinition` (разделяемый `Resource`), `PFAttackInstance`, `PFCombatAbility` (`extends PFGameplayAbility`), `PFAttackWindow` (`TIME_DRIVEN`, `ANIMATION_EVENT_DRIVEN`, `HYBRID_DRIVEN`) с точным вырезанием активного подинтервала даже при пересечении короткого окна за 1 тик.
2. **Реальная физика 2D + Адаптивные Swept Hitboxes & Региональные Hurtboxes:**
   - `PFHitboxDefinition`, `PFHitbox2D` (Circle, Rectangle, Capsule, Segment, Polygon напрямую через `PhysicsDirectSpaceState2D`), `PFSweptHitbox2D` (адаптивная аппроксимация линейной и угловой траектории с SLERP/LERP, Broad-Phase AABB, subinterval clipping, Teleport/Flip guards и честной диагностикой `swept_adaptive` / `swept_capped_conservative`).
   - `PFHurtbox2D` (выделенный слой 5 / bit 16, приоритет регионов, слабые точки `1.5×`, броня `0.4×`, дедупликация множественных `CollisionShape2D` и `PFHurtbox2D` одного актора).
   - `PFHitRegistry` (`ONCE_PER_ATTACK`, `ONCE_PER_ACTIVE_WINDOW`, `ONCE_PER_HIT_GROUP`, `REPEAT_AFTER_INTERVAL`, `UNLIMITED_BOUNDED`).
3. **Авторитетный `PFHitResolver`, Защита, Poise, Комбо, Буфер ввода и Снаряды:**
   - `PFDamageProfile` (мультикомпонентный урон Physical + Elemental, модели брони `FLAT` / `PERCENTAGE` / `ARMOR_CURVE` + пробитие + сопротивления, щит + overkill, seeded криты без зависимости от `simulation_tick` и глобального `hit_id`), защита от повторного `Hit ID` и реентрантных шипов.
   - `PFDefenseProfile` & `PFDefenseController`: 2D-направленный и всесторонний Block (side-view + top-down), Parry по авторитетному игровому времени, Dodge i-frames (с сохранением внешней неуязвимости!), Guard Break, Super Armor & Hyper Armor.
   - `PFHitReactionController` (включая процедурный отклик `PFMultiLegCreature2D`), `PFCombatInputBuffer` (однократное потребление), `PFComboDefinition` & `PFComboController` (ветвления, Hit-Confirm `ON_HIT` / `ON_WHIFF`, Cancel Windows, bounded cycles), `PFProjectile2D` & `PFRangedCombatAbility` (`PROJECTILE`, `HITSCAN`, `AREA`, `BEAM` — переживают завершение способности и удаление источника).
4. **Инструменты редактора, отладчик и полная миграция шоукейса «Ниже звона»:**
   - Нижняя панель редактора **`PF Combat`** (`PFCombatEditorDock`: Combat Timeline Editor с Onion Skin и Undo/Redo без игровых побочных эффектов, Hurtbox Editor, Combo Validator), `PFCombatDebugDraw2D` и `PFCombatDebugger` с **Frame Inspector**.
   - **Мира** полностью мигрирована с удалением Legacy Showcase Combat (Light 1–2–3, Heavy, Charged Resonance, Dash Strike, Aerial, Parry Counter, Block/Parry/Dodge); **Дозорный** получил 4 региональных `PFHurtbox2D` (`head 1.5×`, `torso 1.0×`, `armor_shoulder 0.4×`, `exposed_back 1.25×`); **Часовой паук** бьёт по решённой IK-геометрии конечностей; добавлен переиспользуемый **`RangedSentinel`** (`ranged_sentinel.tscn`).
5. **5 критических фиксов GAS (§4, группа `G24`) и замеры производительности Combat Framework:**
   - Атомарный откат при сбое обязательных кулдаунов, нативные Godot-сигналы с замороженным `PFGameplayEvent`, однозначные метрики фактического урона, точный учёт `unbound_stacks` в stacking leases и перенос `carryover_sim_dt` в периодических эффектах.
   - Масштабируемость Combat Framework (`C14`): **1 актор = 0.03 мс**, **10 акторов = 0.91 мс**, **25 акторов = 2.22 мс**, **50 акторов = 4.62 мс**, **100 акторов = 9.40 мс/кадр**; микропрофилировщик: `DiscreteHB = 14.9 µs`, `SweptHB = 53.6 µs`, `HitResolver = 148.1 µs`, `HitRegistry = 1.6 µs`.
   - Стресс-тест (`C13`): **2 100 атак / 1 742 попаданий за 1 239 мс**, 0 активных остатков, 0 остаточных тегов/эффектов, 0 утечек Combat/GAS.

---

## Scene-First структура проекта (`game/`)

- **`game/scenes/combat_quality_lab.tscn`** — scene-first 7-зонная боевая лаборатория (`LabMira`, `LabWatchman`, `LabDummy`, `LabSpider`, `LabSentinel`, `SweptArena`, `ProjectileWall`, `PFCombatDebugDraw2D`, `PFCombatDebugger`) + полная Combat QA-сюита (**15/15 PASS: C01–C15**).
- **`game/scenes/gameplay_systems_lab.tscn`** — scene-first 6-зонная лаборатория GAS + полная QA-сюита (**24/24 PASS: G01–G24**).
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (**52/52 PASS: T1–T43**).
- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`, **42/42 PASS**, `35/35` модулей).
- **`game/scenes/actors/{hero,watchman,lab_spider,ranged_sentinel}.tscn`**, **`game/scenes/combat/{combat_target_dummy,combat_swept_arena,combat_projectile_wall}.tscn`** — редактируемые сцены Godot 4.

---

## Управление и воспроизводимый запуск всех 4 QA-сюит

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` Light Combo 1–2–3, `K` Heavy Strike, `L` Parry, `U` Block, `Shift` Dodge/Dash, `E` взаимодействие, `1–5` GAS-способности, `6` **Combat Quality Lab**, `F7` **Animation Quality Lab**, `F11` **Live Gameplay Debugger**, `F12` **Gameplay Systems Lab**.

```sh
# 1. Combat Quality Lab QA + визуальные контакт-листы (15/15 PASS: C01–C15)
/Applications/Godot_mono.app/Contents/MacOS/Godot --resolution 1366x768 --path . res://game/scenes/combat_quality_lab.tscn -- --qa --shotdir=/tmp/pf_v51/combat_lab --quit-when-done

# 2. Gameplay Systems Lab QA + G24 v5.1 §4 fixes (24/24 PASS: G01–G24)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 3. Animation Quality Lab QA (52/52 PASS: T1–T43)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 4. Showcase QA «Ниже звона» (42/42 PASS: 35/35 модулей + Combat Framework v5.1)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
