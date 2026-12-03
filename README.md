# Pixel Forge v5.0 — Полная 2D-экосистема (34/34 модулей), Gameplay Ability System & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**34/34 независимых модулей** Godot 4 — Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`), полигона анимаций **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`) и лаборатории игровых систем **`Gameplay Systems Lab`** (`game/scenes/gameplay_systems_lab.tscn`).

- Документация по Gameplay Foundation & Ability System (v5.0): **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- Документация по публичному Animation API (v4.2.1 + §3 edge-case hardening): **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge v5.0 — Gameplay Foundation & Ability System

1. **Иерархические Gameplay Tags & Queries** (`PFGameplayTagContainer`, `PFGameplayTagQuery`, `PFGameplayTagRegistry`):
   - O(1) иерархический и точный поиск (`state.attacking.heavy` совпадает с `state.attacking`, но не exact), Reference Counting + Owner Handles, идемпотентное снятие и декларативные составные запросы (`ALL_OF`, `ANY_OF`, `NONE_OF`, вложенные подзапросы, инверсия).
2. **Атрибуты и детерминированный конвейер модификаторов** (`PFAttributeDefinition`, `PFAttributeModifier`, `PFAttributeSet`):
   - Конвейер `Base -> Flat Add -> Percent Add -> Multiply / Divide -> Priority Override -> Clamp -> Bounds` без накопления погрешности; 4 политики зависимого максимума (`PRESERVE_CURRENT`, `PRESERVE_PERCENTAGE`, `PRESERVE_MISSING`, `CLAMP_ONLY`); детекция циклических зависимостей; атомарное списание нескольких ресурсов (`try_spend_resources`); epsilon-фильтр сигналов.
3. **Gameplay Effects Engine** (`PFGameplayEffect`, `PFGameplayEffectSpec`, `PFActiveGameplayEffect`, `PFEffectExecution`):
   - `Instant`, `Duration` и `Infinite` эффекты; независимые от FPS периодические тики по игровому времени; все **6 политик стакинга** (`INDEPENDENT`, `REFRESH_DURATION`, `ADD_STACK`, `REPLACE_EXISTING`, `KEEP_STRONGEST`, `REJECT_DUPLICATE`); полная изоляция разделяемых `Resource` между акторами; расширяемые расчёты (поглощение щитом, seeded RNG криты, теговая синергия `Wet + Electric`).
4. **Gameplay Ability System & Ability Tasks** (`PFAbilitySystemComponent`, `PFGameplayAbility`, `PFAbilitySpec`, `PFAbilityInstance`, `PFAbilityTasks`):
   - Изолированный компонент на любом акторе (без синглтонов и привязки к `CharacterBody2D`), чистая диагностическая проверка `can_activate_ability()`, атомарный `Commit`/`Refund`, кулдауны на базе Gameplay Effects + Cooldown Tags (индивидуальные и групповые), полная библиотека задач и композиторов (`Sequence`, `ParallelAll`, `Race`, `Branch`, `Timeout`) с гарантией тишины после отмены и 0 утечками `RefCounted`.
   - Защита от повторного входа (10 сценариев реентрантности + бюджет цепочек событий `max_reentrancy_depth`).
5. **Адаптеры анимации, 2D Targeting и Gameplay Cues**:
   - `PFHybridAnimationAdapter` (строго через публичный API `PFAnimationController2D`), `PFAnimationPlayerAdapter` (стандартный Godot `AnimationPlayer` с честным контрактом возможностей) и animation-less режим (процедурный паук и разрушаемые объекты).
   - `PFTargetingQuery2D` поверх `PhysicsDirectSpaceState2D` (`Radius`, `Rect`, `Cone`, `Line`, `Raycast`, `AreaOverlap`, `Directional`), Line of Sight, дедупликация нескольких `CollisionShape2D` и повторная валидация целей.
   - `PFGameplayCueManager` с привязкой к Visual Sockets, Presentation Scoping (NPC не трясут камеру игрока) и доказанной 100% независимостью логики от визуала (`Cues ON == Cues OFF`).
6. **Стандартная библиотека (8 способностей + Wet/Electric синергия), интеграция в «Ниже звона» и инструменты редактора**:
   - `Dash`, `Fire Dash`, `Resonance Strike`, `Heal`, `Haste`, `Poison`, `Protective Shield`, `Passive Regeneration` + `Electric Jolt` (`status.wet -> 1.75× + Shocked`).
   - Мира (`hero.tscn`), Дозорный (`watchman.tscn`), Часовой паук (`room_workshop.tscn`) и дождь на Причале (`room_pier.gd`) переведены на `PFAbilitySystemComponent`.
   - Нижняя панель редактора **PF Gameplay** (`PFGameplayEditorDock`: Tag Browser, Validator, Actor Overview) и живой отладчик **`PFGameplayDebugger`** (`F11` в игре).
   - Производительность GAS (реальный замер): **1 актор = 0.012 мс**, **10 акторов = 0.106 мс**, **50 акторов = 0.561 мс**, **100 акторов = 1.105 мс/кадр** (~11 µs на актора при бюджете 16.6 мс).

---

## Ключевые возможности Hybrid Pixel Animation System (v4.2.1 + v5.0 §3)

1. **Закалённый жизненный цикл событий и экземпляров** (`PFLayeredAnimator2D`, `PFAnimationController2D`):
   - Безопасная отмена внутри активного `batch` (`suppress_pending`, `flush_gameplay_only`, `flush_all`), реентрантный запуск в `clip_interrupted` (§3.1), заморозка мировых матриц в ленивом снимке (§3.2), корректное завершение клипов на слоях с `weight = 0` (§3.3) и хронологическая сортировка событий между слоями в одном тике (§3.4).
   - Ограниченная история дедупликации (`emitted_keys <= 9`, `retained_instances <= 129` за 65+ минут стресс-теста) и сходимость на **30 / 60 / 120 / 144 / 200 Гц + uneven `dt`**.
2. **Единый 16-этапный конвейер, Visual Sockets & Pre-Draw Rendered Pose**:
   - **Ноль** вычислений атласов, поз и IK внутри `_draw()`, 71 гибридный PNG-ассет Миры и Дозорного.
   - Производительность: **0.234 мс** на 1 персонажа и **2.369 мс/кадр** на 10 персонажей.
3. **Многоногие существа (`PFMultiLegCreature2D`) и Fixed-Timestep ткань (`PFClothBanner2D` / `PFClothCurtain2D`)**.

---

## Scene-First структура проекта (`game/`)

- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`) с GAS-интеграцией на Мире, Дозорном, Часовом пауке и дожде.
- **`game/scenes/gameplay_systems_lab.tscn`** — интерактивная 6-зонная лаборатория GAS + полная QA-сюита (§54–§65) + профилировщик 1/10/50/100 акторов.
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (T1–T43).
- **`game/scenes/actors/{hero,watchman}.tscn`**, **`game/scenes/props/{pier_bell,great_bell}.tscn`**, **`game/resources/`** — редактируемые сцены и ресурсы Godot 4.

---

## Управление и воспроизводимый запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `1` Heal, `2` Haste, `3` Shield, `4` Fire Dash, `5` Electric Jolt, `F1` студийная панель, `F6` FK/IK диагностика, **`F7` Animation Quality Lab**, **`F11` Live Gameplay Debugger**, **`F12` Gameplay Systems Lab**.

```sh
# 1. QA-тесты и профилировщик Gameplay Systems Lab (13/13 групп PASS: §54–§65, 1/10/50/100 акторов, 0 утечек GAS)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --shotdir=/tmp/pf_v5/gameplay_lab --quit-when-done

# 2. QA-тесты и бенчмарк Animation Quality Lab (52/52 PASS: v4.2.1 + v5.0 §3 T43 + 65+ мин стресс + Multi-Hz)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_v5/anim_lab --quit-when-done

# 3. QA-прогон 3-комнатного шоукейса «Ниже звона» (42/42 PASS: 34/34 модуля + GAS на Мире/Дозорном/Пауке/Дожде)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_v5/main --quit-when-done
```
