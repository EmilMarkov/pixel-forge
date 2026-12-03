# Pixel Forge v5.0.1 — Полная 2D-экосистема (34/34 модулей), Hardened GAS & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**34/34 независимых модулей** Godot 4 — Этапы 1–5 + **Hybrid Pixel Animation System v4.2.1** + **Gameplay Foundation & Ability System v5.0.1 — Transaction & Lifecycle Hardening**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`), полигона анимаций **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`) и лаборатории игровых систем **`Gameplay Systems Lab`** (`game/scenes/gameplay_systems_lab.tscn`).

- Документация по Gameplay Foundation & Ability System (v5.0.1): **[docs/GAMEPLAY_API.md](docs/GAMEPLAY_API.md)**
- Документация по публичному Animation API (v4.2.1 + §3 edge-case hardening): **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**

---

## Ключевые возможности Pixel Forge v5.0.1 — Gameplay Transaction & Lifecycle Hardening

1. **Транзакционная модель и атомарный Commit / Refund** (`PFAbilitySystemComponent`, `PFAbilityInstance`, `PFActivationResult`):
   - Локальные транзакции (`_begin_transaction` / `_end_transaction`) с детерминированным порядком flush (`tags -> attributes -> deferred notifications -> deferred commands`), фильтрацией устаревших теговых событий и ограниченными очередями (`512` уведомлений, `256` команд).
   - Конечный автомат `CommitState` (`NOT_COMMITTED -> COMMITTING -> COMMITTED / FAILED`): **0 реентрантных двойных Commit** (`COMMIT_IN_PROGRESS` / `ALREADY_COMMITTED`), повторная валидация отложенного `Commit` и защита общих групповых кулдаунов.
   - Безопасная отмена во время Commit (Модель 1: deferred cancel сразу после атомарной финализации), точный `Refund` по `spent_records` с защитой от Double Refund и разделением `refund_cooldown_on_cancel`.
2. **Строгое владение ресурсами и жизненный цикл Effects / Abilities** (`PFAbilityInstance`, `PFActiveGameplayEffect`, `PFEffectExecution`):
   - Запрет пост-очистной регистрации ресурсов (`can_register_resources()`) с мгновенной компенсирующей очисткой только отклонённого handle.
   - `LifecycleState` эффектов (`PENDING -> APPLYING -> ACTIVE -> REMOVING -> REMOVED`): удаление эффекта внутри `tag_added` / `attribute_changed` / `cooldown_started` / `execute_periodic_on_apply` немедленно прерывает применение без остаточных тегов, модификаторов и ложных `effect_applied`.
   - Stacking Leases (`release_effect_lease`) — завершение одной способности не сносит общий stacking-эффект другой способности.
   - Безопасные `_ex` API (`apply_effect_spec_to_self_ex`, `apply_effect_spec_to_target_ex`): `active_effect_handle == 0` для `INSTANT`, реальные handles начинаются с `1001`; структурированный результат `PFEffectExecution` (`requested_damage`, `calculated_damage`, `actual_health_delta`, `shield_absorbed`, `was_immune`, `was_blocked`, `is_crit`).
3. **Семантика атрибутов `RESOURCE / CAPACITY / STATISTIC`** (`PFAttributeDefinition`, `PFAttributeSet`):
   - Проверка доступного запаса с учётом ненулевого `effective_min`, отклонение постоянных `ADD / MULTIPLY / OVERRIDE` модификаторов на расходуемых `RESOURCE`, атомарный `try_spend_resources_ex()` с откатом контрольной точки и отделение `INVALID_RESOURCE_CONFIGURATION` от `INSUFFICIENT_RESOURCES`.
4. **Единый источник истины Cooldowns, Multi-Hz Timing & Детерминированный RNG**:
   - Многоисточниковый учёт кулдаунов (`get_active_cooldown_sources`, `reset_cooldown`, `reset_individual_cooldown`, `reset_group_cooldown`), точное сопоставление `cooldown.X` vs корень `cooldown`, полная изоляция от боевых эффектов.
   - Изоляция тика создания (`created_on_tick`), перенос `leftover_dt` при `REMOVE_SINGLE_STACK_AND_REFRESH` и в `SequenceTask`, явные политики границ периодического эффекта и `PeriodOverflowPolicy` (`CARRY_TIME_DEBT` / `DROP_EXCESS`).
   - Частотно-независимый seeded RNG на SplitMix64 + FNV-1a (без зависимости от `simulation_tick` и `get_instance_id()`), идентичный на **30 / 60 / 120 / 144 / 200 Гц + uneven `dt`**.
5. **Защита межобъектных реактивных цепочек, Targeting 2D, Cues и `PFGameplayDebugger` (`Adv`)**:
   - Меж-ASC бюджет реактивной цепочки с защитой от синхронного `free()` владельца внутри callback, изолированные снимки `PFGameplayEvent` per-subscriber и ограниченный цикл `_on_tags_changed()`.
   - Строгое разделение `event_socket_world_logical` (логика/таргетинг) и `event_socket_world_visual` (Cues), владение `activation_id` в `MovementAction`, взаимоисключаемость Legacy Showcase Combat и чистого GAS `resonance_strike` на Мире.
   - Расширенный режим **`Adv`** в `PFGameplayDebugger` (`F11`): `CommitState`, `TxDepth`, `PendingNotif/Cmd`, `ReactiveChain`, `TimeDebt`, `Cooldown Sources`, `LastFailedOp`, `Invariant Violations`.
6. **Производительность и стресс-тест (реальные замеры v5.0.1):**
   - Масштабируемость GAS: **1 актор = 0.016 мс**, **10 акторов = 0.146 мс**, **50 акторов = 0.740 мс**, **100 акторов = 1.504 мс/кадр** (~15.0 µs/актор при бюджете 16.6 мс; `10A LogicOnly = 0.050 мс vs +Cues = 0.053 мс`).
   - 10 000 операций стресс-теста: **1653.9 мс**, итоговые остатки `ab=0 eff=0 tags=0 mods=0 cues=0 tx=0 pN=0 pC=0`, **0 утечек GAS в ObjectDB**.

---

## Ключевые возможности Hybrid Pixel Animation System (v4.2.1 + v5.0 §3)

1. **Закалённый жизненный цикл событий и экземпляров** (`PFLayeredAnimator2D`, `PFAnimationController2D`):
   - Безопасная отмена внутри активного `batch` (`suppress_pending`, `flush_gameplay_only`, `flush_all`), реентрантный запуск в `clip_interrupted`, заморозка мировых матриц в ленивом снимке, корректное завершение клипов на слоях с `weight = 0` и хронологическая сортировка событий между слоями.
   - Ограниченная история дедупликации (`emitted_keys <= 9`, `retained_instances <= 129` за 65+ минут стресс-теста) и сходимость на **30 / 60 / 120 / 144 / 200 Гц + uneven `dt`**.
2. **Единый 16-этапный конвейер, Visual Sockets & Pre-Draw Rendered Pose**:
   - **Ноль** вычислений атласов, поз и IK внутри `_draw()`, 71 гибридный PNG-ассет Миры и Дозорного.
   - Производительность: **0.235 мс** на 1 персонажа и **2.383 мс/кадр** на 10 персонажей.
3. **Многоногие существа (`PFMultiLegCreature2D`) и Fixed-Timestep ткань (`PFClothBanner2D` / `PFClothCurtain2D`)**.

---

## Scene-First структура проекта (`game/`)

- **`game/scenes/main.tscn`** — 3-комнатный шоукейс «Ниже звона» (`room_pier.tscn`, `room_bridge.tscn`, `room_workshop.tscn`) с GAS-интеграцией на Мире, Дозорном, Часовом пауке и дожде.
- **`game/scenes/gameplay_systems_lab.tscn`** — интерактивная 6-зонная лаборатория GAS + полная QA-сюита (**23/23 групп G01–G23**: v5.0 + v5.0.1 Transaction/Ownership/Lifecycle/Math/Timing/RNG/Reactive/Stress/Profiler).
- **`game/scenes/hybrid_animation_lab.tscn`** — полигон анимаций и регрессионная QA-сюита (**52/52 PASS**: T1–T43).
- **`game/scenes/actors/{hero,watchman}.tscn`**, **`game/scenes/props/{pier_bell,great_bell}.tscn`**, **`game/resources/`** — редактируемые сцены и ресурсы Godot 4.

---

## Управление и воспроизводимый запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `1` Heal, `2` Haste, `3` Shield, `4` Fire Dash, `5` Electric Jolt, `F1` студийная панель, `F6` FK/IK диагностика, **`F7` Animation Quality Lab**, **`F11` Live Gameplay Debugger (`Adv` — расширенная диагностика)**, **`F12` Gameplay Systems Lab**.

```sh
# 1. QA-тесты, 10 000-op стресс-тест и профилировщик Gameplay Systems Lab (23/23 групп PASS: G01–G23, 0 утечек GAS)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/gameplay_systems_lab.tscn --resolution 1366x768 -- --qa --shotdir=/tmp/pf_v501/gameplay_lab --quit-when-done

# 2. QA-тесты и бенчмарк Animation Quality Lab (52/52 PASS: v4.2.1 + v5.0 §3 T43 + 65+ мин стресс + Multi-Hz)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_v501/anim_lab --quit-when-done

# 3. QA-прогон 3-комнатного шоукейса «Ниже звона» (42/42 PASS: 34/34 модуля + GAS на Мире/Дозорном/Пауке/Дожде)
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn --resolution 1366x768 -- --qa --shotdir=/tmp/pf_v501/main --quit-when-done
```
