# Pixel Forge v5.0.1 — Gameplay Foundation & Ability System API (`GAMEPLAY_API.md`)

Техническая документация и архитектурный контракт модульной системы **Gameplay Foundation & Ability System** (`addons/pixel_forge/gameplay/`) для 2D-игр в Godot 4, стабилизированный в обновлении **v5.0.1 — Gameplay Transaction & Lifecycle Hardening** перед разработкой **Combat Framework v5.1**.

---

## 1. Архитектурная философия и ключевые инварианты

1. **Единый источник истины (Single Source of Truth):** атрибуты, теги, эффекты, кулдауны и активные способности живут внутри изолированного `PFAbilitySystemComponent` на каждом акторе — без глобальных синглтонов и дублирующих таймеров.
2. **Строгое разделение логики и презентации:** все gameplay-модули (`tags`, `attributes`, `effects`, `abilities`, `tasks`, `targeting`) работают без VFX, освещения, звука и анимации. Переключение `PFGameplayCueManager.global_cues_enabled = false` даёт побитово идентичный исход симуляции.
3. **Односторонние зависимости (Zero Cycles):**
   - `animation/` **не зависит** от `gameplay/`.
   - `gameplay/integration/` подключается к `PFAnimationController2D` строго через публичный Animation API (`v4.2.1`), к стандартному `AnimationPlayer` или работает в animation-less режиме.
4. **Неизменяемые `Resource` определения:** `PFAttributeDefinition`, `PFAttributeModifier`, `PFGameplayEffect`, `PFGameplayAbility`, `PFGameplayCue`, `PFTargetingQuery2D`, `PFGameplayTagQuery` не хранят runtime-состояния и безопасно разделяются между десятками акторов.
5. **Гарантированные инварианты v5.0.1:**
   - Одна активация способности не может выполнить `Commit` дважды (включая реентрантный вызов из `attribute_changed` / `resource_spent` / `cooldown_started`).
   - Отменённая или завершённая способность не может регистрировать новые задачи, теги, эффекты, Cues, анимации и override'ы.
   - Каждый `GameplayEffect` имеет явный жизненный цикл и владельца; удаление эффекта во время применения прекращает дальнейшие побочные действия.
   - Урон, периодические эффекты и seeded RNG не зависят от частоты симуляции (30 / 60 / 120 / 144 / 200 Гц + uneven `dt`) при одинаковой последовательности игровых операций.

---

## 2. Gameplay Transaction Model и границы атомарности

Ключевые составные операции (`try_activate_ability`, `commit_ability_instance_ex`, `apply_effect_spec_to_self_ex`, `remove_effect_by_handle`, `_finish_ability_instance`) выполняются внутри компактной локальной транзакции `PFAbilitySystemComponent`:

1. **Вход в транзакцию:** `_begin_transaction()` увеличивает локальный счётчик глубины (`_transaction_depth`) и на глубине `0 -> 1` переводит `tags.begin_batch()` и `attributes.begin_batch()` в пакетный режим.
2. **Мутация внутренних реестров:** все изменения тегов, атрибутов, активных эффектов, кулдаунов и состояния экземпляра фиксируются **до** отправки внешних сигналов.
3. **Детерминированный порядок уведомлений (`Notification Ordering`):** при закрытии внешней транзакции (`_transaction_depth: 1 -> 0`) flush выполняется строго в фиксированном порядке:
   ```text
   1. tags.commit_batch()          # tag_added / tag_removed (с фильтрацией устаревших событий!)
   2. attributes.commit_batch()    # attribute_changed / min_reached / max_reached / resource_spent / resource_restored
   3. _deferred_notifications      # cooldown_started / effect_applied / cooldown_ended / effect_removed / ability_*
   4. _deferred_commands           # отложенные безопасные команды
   ```
   - Если тег был добавлен и снят внутри одной транзакции, устаревшее `tag_added` **не отправляется**; если тег всё ещё удерживается другим владельцем, `tag_removed` **не отправляется**.
   - Все очереди ограничены жёсткими лимитами (`MAX_DEFERRED_NOTIFICATIONS = 512`, `MAX_DEFERRED_COMMANDS = 256`) — при переполнении фиксируется нарушение инварианта в диагностике, неограниченный рост памяти невозможен.

> **Границы атомарности (честное ограничение):** транзакция гарантирует атомарность и согласованность **внутреннего состояния GAS** (теги, атрибуты, списание нескольких ресурсов с откатом, реестры эффектов/кулдаунов/способностей и отложенные сигналы). Произвольные внешние побочные эффекты пользовательского GDScript-кода (изменение сторонних узлов сцены, запись в файлы, вызовы внешних синглтонов внутри кастомных хуков и обработчиков сигналов) **не могут быть автоматически откатаны** транзакцией GAS.

---

## 3. Commit Lifecycle, Reentrant Commit, Cancel-During-Commit и Refund

### 3.1 Конечный автомат Commit (`PFAbilityInstance.CommitState`)

```text
NOT_COMMITTED ──► COMMITTING ──► COMMITTED
                       └───────► FAILED (сброс в NOT_COMMITTED или FAILED при отказе/отмене)
```

Каждая успешная операция `Commit` получает уникальный `commit_id`, записывает точные фактические списания в `inst.spent_records: Array[Dictionary]` и handles созданных кулдаунов в `inst.applied_cooldown_handles: Array[int]`.

- **Реентрантный Commit:** повторный вызов `commit_ability_instance_ex(inst)` пока `inst.commit_state == COMMITTING` немедленно возвращает `PFActivationResult` с причиной `COMMIT_IN_PROGRESS` без повторного списания ресурсов и без второго кулдауна. После успешного `Commit` любой повторный вызов возвращает `ALREADY_COMMITTED`.
- **Отложенный Commit (`EXPLICIT_TASK` / `ON_EVENT`) и общие кулдауны:** перед списанием `_validate_commit_requirements()` повторно проверяет:
  - принадлежность `inst.source_asc == self` и активность экземпляра (`INVALID_ABILITY_INSTANCE` / `ABILITY_CANCELLED`);
  - валидность и доступность всех ресурсов с учётом минимальных границ (`INSUFFICIENT_RESOURCES` / `INVALID_RESOURCE_CONFIGURATION`);
  - все индивидуальные и групповые кулдауны (`COOLDOWN_ACTIVE`) — два параллельных отложенных `Commit` с общим `cooldown_group_tags` не могут обойти общий кулдаун;
  - опционально `activation_required_tags` / `activation_blocked_tags` при `revalidate_tags_on_deferred_commit = true` (используя `has_tag_from_other_owner`, чтобы собственные `owned_tags` способности не блокировали её саму).
- **Отмена во время Commit (Модель 1 — Deferred Cancel During Commit):** если `cancel_ability_instance` / смерть / `revoke_ability` вызывается, когда `inst.commit_state == COMMITTING`, отмена фиксируется как `inst.has_pending_cancel = true` и завершается **сразу после** атомарной финализации `Commit` (`COMMITTED`). Это гарантирует, что политика возврата (`RefundPolicy`) всегда видит целостные `spent_records` и `applied_cooldown_handles` без полуприменённого состояния.

### 3.2 Семантика Refund

- **`NO_REFUND`:** ресурсы не возвращаются.
- **`FULL_REFUND_ON_CANCEL`:** возврат по точным записям `inst.spent_records` (через `attributes.restore_from_spent_records(spent_records, source_id, ratio)`), с клампом к актуальному `effective_max` (если максимум ёмкости снизился после `Commit`, возврат не превышает новый максимум).
- **`CUSTOM_REFUND`:** вызывает виртуальный `_on_refund(inst, asc, context)`.
- **Разделение возврата ресурсов и кулдауна:** возврат ресурсов **не сбрасывает кулдаун автоматически**, если у способности не включён явный флаг `refund_cooldown_on_cancel = true`.
- **Защита от Double Refund:** публичный метод `asc.refund_ability_costs(inst, ratio = 1.0, refund_cooldown = false) -> Dictionary` проверяет `inst.refunded` и идемпотентно возвращает `already_refunded = true` при повторной попытке. Отмена до `Commit` не вызывает `Refund` и не восстанавливает ресурсы.

---

## 4. Атрибуты: Resource vs Capacity vs Statistic (`gameplay/attributes/`)

### 4.1 Роли атрибутов (`PFAttributeDefinition.AttributeRole`)

| Роль | Назначение | Примеры | Разрешённые постоянные модификаторы |
|---|---|---|---|
| `STATISTIC` | Вычисляемая характеристика | `attack_power`, `defense`, `movement_speed`, `cooldown_multiplier`, `crit_chance` | Все операции (`ADD`, `PERCENT_ADD`, `MULTIPLY`, `DIVIDE`, `OVERRIDE`, `CLAMP_MIN`, `CLAMP_MAX`) |
| `CAPACITY` | Максимальная ёмкость ресурса | `max_health`, `max_stamina`, `max_mana` | Все операции; при изменении пересчитывает зависимый `RESOURCE` по `MaxChangePolicy` |
| `RESOURCE` | Расходуемый текущий пул | `health`, `stamina`, `mana`, `shield` | Только `CLAMP_MIN` / `CLAMP_MAX`; `ADD / PERCENT_ADD / MULTIPLY / DIVIDE / OVERRIDE` отклоняются с предупреждением (`handle == 0`), т.к. изменяют масштаб пула вместо `base_value` |

### 4.2 Проверка и атомарное списание ресурсов

- **`attributes.can_afford(costs: Dictionary) -> Dictionary`:** проверяет конечность чисел (`NaN`/`Inf` -> `config_errors`), наличие определения, роль `is_spendable_resource()`, согласованность границ `effective_min <= effective_max` и доступный запас:
  $$\text{available} = \text{current} - \text{effective\_min} \ge \text{cost} - \varepsilon$$
  Ошибки конфигурации (`has_config_error = true`) отделены от обычной нехватки ресурса (`INSUFFICIENT_RESOURCES` vs `INVALID_RESOURCE_CONFIGURATION`).
- **`attributes.try_spend_resources_ex(costs, source_id, commit_id) -> Dictionary`:** сохраняет контрольную точку `base_value` всех затрагиваемых атрибутов до списания, списывает ресурсы и сверяет фактически списанную сумму `actual_spent` с запрошенной. При любом сбое (включая взаимозависимые границы) выполняет полный откат к контрольной точке (**0 частичных списаний**). Возвращает `{ "success", "error_code", "spent", "spent_records", "missing", "config_errors" }`.
- **Детерминированный конвейер пересчёта:**
  `Effective = Clamp(((Base + FlatAdd) * (1 + PercentAdd) * Multiply) / Divide -> PriorityOverride -> ClampMin/ClampMax -> Bounds)`
  Все модификаторы пересчитываются с нуля от `Base Value` — **0 накопленной погрешности**.

---

## 5. Владение ресурсами, Post-Cleanup Guards и Stacking Leases

### 5.1 Жизненный цикл `PFAbilityInstance` и запрет пост-очистной регистрации

```text
REQUESTED -> VALIDATING -> ACTIVATING -> ACTIVE -> ENDING -> ENDED
                                       \-> CANCELLED / INTERRUPTED / FAILED
```

- Методы регистрации принадлежащих ресурсов (`start_task`, `register_owned_tag`, `register_owned_effect`, `register_owned_cue`, `register_owned_animation`, `register_owned_procedural_override`) проверяют `can_register_resources()` (`is_active() and not _cleaned_up`).
- Если регистрация вызвана после отмены или cleanup:
  - новый ресурс **не попадает** в реестр экземпляра;
  - выполняется немедленная компенсирующая очистка **только** этого отклоняемого handle (чужие ресурсы и активные способности не затрагиваются);
  - инкрементируется диагностический счётчик `post_cleanup_registration_blocks`.
- **Очистка выполняется строго один раз (`_cleaned_up`):** повторный `cancel_ability_instance()` / `cleanup_all_owned_resources()` идемпотентен и не генерирует дублирующихся терминальных сигналов.

### 5.2 Stacking Ownership Leases (`release_effect_lease`)

Если две способности A и B независимо накладывают один и тот же стакающийся эффект с `bound_to_ability_lifetime = true`, каждая способность получает собственный `lease_id` внутри `PFActiveGameplayEffect.owner_leases` вместо эксклюзивного владения `handle`:

- При завершении способности A вызывается `asc.release_effect_lease(handle, lease_id)`.
- Пока у эффекта остаётся хотя бы один активный `lease_id` (способность B) или не привязанное (`unbound`) применение, эффект **остаётся активным**.
- Эффект удаляется только тогда, когда освобождён последний lease и нет не привязанных применений.

---

## 6. Жизненный цикл Gameplay Effects и структурированный результат

### 6.1 Конечный автомат `PFActiveGameplayEffect.LifecycleState`

```text
PENDING ──► APPLYING ──► ACTIVE ──► REMOVING ──► REMOVED
```

- Если эффект удалён из callback прямо во время фазы `APPLYING` (например, из `tag_added`, `cooldown_started`, `attribute_changed` или `execute_periodic_on_apply`), его состояние мгновенно переходит в `REMOVING -> REMOVED`, все уже созданные теги/модификаторы/Cues очищаются, оставшиеся этапы применения пропускаются, а отложенное `effect_applied` подавляется.
- **Уникальность handles и защита от коллизии Instant:**
  - Рекомендуемый API — `apply_effect_spec_to_self_ex(spec) -> Dictionary` и `apply_effect_spec_to_target_ex(spec, target_asc) -> Dictionary`.
  - Возвращаемый словарь: `{ "applied": bool, "is_instant": bool, "active_effect_handle": int, "lease_id": int, "stack_count": int, "reason": String, "execution_results": Array[Dictionary] }`.
  - Для `INSTANT` эффектов `active_effect_handle` **всегда равен `0`**. Реальные handles активных эффектов начинаются с **`1001`**, поэтому legacy-вызов `apply_effect_spec_to_self()` (возвращающий `1` для `INSTANT` ради обратной совместимости) **никогда** не может случайно удалить реальный активный эффект через `remove_effect_by_handle(1)`.

### 6.2 Контракт `PFEffectExecution` (подготовка к Combat Framework v5.1)

Каждый элемент `execution_results` содержит структурированный снимок расчёта, не подменяющий фактически нанесённый урон запрошенным значением:

```gdscript
{
	"attribute_id": "health",
	"delta": -18.0,               # рассчитанное изменение до клампа
	"requested_damage": 25.0,     # запрошенный урон до щита и клампа
	"calculated_damage": 25.0,    # урон после защиты, теговых бонусов и крита
	"actual_health_delta": -18.0, # фактическое изменение health после clamp (0..max)
	"shield_absorbed": 7.0,       # сколько поглотил щит
	"was_immune": false,          # true при наличии state.invulnerable (без тихого пустого массива)
	"was_blocked": false,         # точка расширения для v5.1 Block / Parry
	"is_crit": false,
	"bonus_triggered": false,
	"damage_type": "damage.electric",
	"source_name": "Hero",
	"target_name": "Watchman",
	"failure_reason": ""          # например "IMMUNE"
}
```

---

## 7. Cooldown Semantics (`gameplay/abilities/`)

Кулдауны реализованы как обычные `PFGameplayEffect` с `DurationPolicy.DURATION` и тегами `cooldown.*`, но с единым источником истины и строгой изоляцией:

- **Собственный учёт источников:** `_cooldown_tags_active: Dictionary[String -> Array[int]]` отслеживает все активные эффекты кулдауна для каждого тега. Сигнал `cooldown_ended` отправляется **только** когда завершился последний источник данного тега.
- **Точное сопоставление vs корневое:** запрос по конкретному тегу (`cooldown.dash`) сопоставляет только этот тег (не путая с групповым `cooldown.dash.group`), а запрос по корню `"cooldown"` охватывает все кулдауны.
- **Изоляция от обычных эффектов:** `reset_cooldown` / `modify_cooldown` проверяют `_is_cooldown_effect(ae)` и **никогда** не затрагивают боевые баффы/дебаффы.
- **Публичные методы:**
  - `get_active_cooldown_sources(tag_or_ability_id = "", scope = "all") -> Array[Dictionary]`
  - `get_cooldown_info(tag_or_ability_id, scope = "all") -> Dictionary` (возвращает максимальное оставшееся время среди всех источников + `sources` + `source_count`)
  - `reset_cooldown(tag_or_ability_id, scope = "all") -> int` (`scope`: `"all"`, `"individual"`, `"group"`)
  - `reset_individual_cooldown(ability_id) -> int`
  - `reset_group_cooldown(group_tag_or_ability_id) -> int`
  - `modify_cooldown(tag_or_ability_id, delta_sec, scope = "all") -> int`

---

## 8. Временная семантика: Periodic Effects, Stack Expiration и Ability Tasks

- **Изоляция тика создания (`created_on_tick`):** эффект или способность, созданные внутри `step_gameplay_tick(dt)` (например, из периодического исполнения или `effect_removed`), помечаются текущим `simulation_tick` и начинают тикать со **следующего** тика, исключая двойное продвижение в кадре создания.
- **Границы периодического эффекта (`PFGameplayEffect`):**
  - `execute_periodic_at_expiration_boundary: bool = true` — исполнять ли тик, попадающий ровно на границу истечения длительности (с `EPS = 1e-6`).
  - `suppress_expire_if_periodic_at_boundary: bool = false` — при `true` предотвращает дублирование `execute_on_expire` в тот же момент, когда сработал граничный периодический тик.
  - `period_overflow_policy: PeriodOverflowPolicy` (`CARRY_TIME_DEBT` или `DROP_EXCESS`) — поведение при превышении `max_periods_per_tick = 16` за один огромный `dt`: накопленный остаток сохраняется в `remaining_time_debt` (`CARRY_TIME_DEBT`) или отбрасывается с записью счётчика `dropped_periods` (`DROP_EXCESS`).
- **Перенос остатка времени (`leftover_dt`):**
  - При `StackExpirationPolicy.REMOVE_SINGLE_STACK_AND_REFRESH` и большом `dt` неиспользованный остаток времени переносится на следующий стак внутри того же тика, гарантируя совпадение результатов при 30 / 60 / 120 / 144 / 200 Гц и одном большом `dt`.
  - В `WaitDelayTask`, `WaitDurationTask` и `SequenceTask` остаток `leftover_dt` передаётся следующей задаче в цепочке в том же тике, устраняя накопление кадрового дрейфа.
- **Отмена `PFAbilityTask`:** каждая задача завершается не более одного раза (`_cleanup_once()`), синхронная отмена внутри `_on_start()` (включая `PlayAnimationTask`) немедленно прерывает запущенный экземпляр анимации и не оставляет «осиротевших» задач или ссылок `RefCounted`.

---

## 9. Детерминированный RNG, независимый от частоты симуляции

`PFAbilitySystemComponent` вычисляет seed каждого случайного расчёта (`PFEffectExecution` криты и пользовательские расчёты) чистой функцией **SplitMix64 + FNV-1a** от стабильного причинного кортежа:

```text
seed = Hash(base_rng_seed, stable_source_key, stable_target_key,
            effect_id, activation_id, application_id, execution_index, rng_stream_id)
```

- **Нулевая зависимость от `simulation_tick` и `get_instance_id()`:** изменение частоты обновления (30 / 60 / 120 / 144 / 200 Гц или неравномерный `dt`) даёт идентичную последовательность критов и случайных чисел.
- Для воспроизводимости между перезапусками сцены задавайте стабильный `asc.stable_actor_id` (если пуст, используется имя узла владельца) и при необходимости `spec.rng_stream_id` для разделения независимых потоков случайности.

---

## 10. Targeting 2D, Logical vs Visual Geometry, Cues и Reactive Chains

### 10.1 Target Revalidation и разделение геометрии

- Перед применением каждого целевого эффекта `PFTargetData2D.revalidate()` проверяет валидность узла, нахождение в дереве сцены, отсутствие `state.dead`, дистанцию, обязательные/запрещённые теги цели и `target_asc != null`. Если способность требует `target_required_tags`, цель **без `PFAbilitySystemComponent` отклоняется** (bypass закрыт).
- **Разделение Logical и Visual координат:**
  - `context.event_socket_world_logical` — для игровой логики и 2D-таргетинга (`PFTargetingQuery2D`).
  - `context.event_socket_world_visual` — только для визуальной презентации (`PFGameplayCueManager`).
- Периодический опрос целей (`periodic_target_poll_sec`) выполняет 1 авторитетный запрос в текущей позиции за тик и ведёт счётчик пропущенных интервалов при больших `dt` (непрерывные swept-хитбоксы относятся к v5.1).

### 10.2 Gameplay Cue Ownership и изоляция

- `PFGameplayCueManager` поддерживает `INDEPENDENT`, `SHARED_PER_TARGET`, `SHARED_PER_SOURCE`, `UNIQUE_GLOBAL` с reference counting и `PresentationScope` (`LOCAL_ACTOR`, `WORLD_POSITION`, `LOCAL_PLAYER_ONLY`, `GLOBAL_CAMERA`).
- В `MovementAction` (`impulse_start` / `impulse_stop`) передаётся `activation_id` владельца, а `impulse_stop` отправляется строго один раз в `_on_end()`, чтобы отмена старого рывка не останавливала новый рывок.

### 10.3 Защита межобъектных реактивных цепочек (`Reactive Chain Budget`)

- `send_gameplay_event()` передаёт каждому подписчику изолированную копию `ev.duplicate_snapshot()`, чтобы мутация payload одним подписчиком не ломала других.
- Единый диагностический счётчик глубины реактивной цепочки (`max_reentrancy_depth`, по умолчанию `16`) охватывает каскады **между несколькими `PFAbilitySystemComponent`** (например `ASC_A -> ASC_B -> ASC_A` и рекурсивные `overflow_effect`). При этом в статических полях хранится **только** стек активной цепочки — никакого игрового состояния акторов.
- Если владелец (`owner` / `ASC`) синхронно уничтожается (`free()`) прямо внутри обработчика события, защитная ветка немедленно вызывает статический `_exit_reactive_chain_static()` без обращения к освобождённому `self`.
- Реакция на изменение тегов `_on_tags_changed()` использует ограниченный цикл dirty-pass (`MAX_TAG_REACTION_PASSES = 16`) вместо неограниченной рекурсии.

---

## 11. Контракт публичного Gameplay API

| Метод `PFAbilitySystemComponent` | Предусловия и область handles | Семантика ошибок и реентрантности | Поведение при отмене / уничтожении владельца |
|---|---|---|---|
| `grant_ability(def, level, source) -> int` | `def != null`; handle уникален в пределах ASC (`>= 1`) | При дубликате `ability_id` возвращает существующий handle; безопасен из callback | `PASSIVE_ON_GRANTED` активируется через `try_activate_ability` |
| `revoke_ability(id_or_h, cancel_active) -> bool` | Валидный `ability_id` или handle | Несуществующий ID -> `false`; безопасен из callback | При `cancel_active=true` отменяет активные экземпляры (через deferred cancel при `COMMITTING`) |
| `can_activate_ability(id, ctx, target) -> PFActivationResult` | Чистый read-only запрос, 0 мутаций | Возвращает точный `FailureReason` (`INSUFFICIENT_RESOURCES`, `COOLDOWN_ACTIVE`, `INVALID_RESOURCE_CONFIGURATION`, `INVALID_TARGET`, ...) | Всегда безопасен из любых callbacks |
| `try_activate_ability(id, ctx, target) -> PFActivationResult` | Актор валиден, способность выдана | Транзакционен; после отмены конфликтующих способностей выполняет **повторную валидацию**; защищён бюджетом реактивной цепочки (`REENTRANCY_BUDGET_EXCEEDED`) | При отмене во время активации немедленно очищает уже выданные ресурсы, 0 остаточных тегов |
| `commit_ability_instance_ex(inst) -> PFActivationResult` | `inst != null`, `inst.source_asc == self`, `inst.is_active()` | `COMMIT_IN_PROGRESS` при реентрантности, `ALREADY_COMMITTED` при повторе, `INVALID_ABILITY_INSTANCE` для чужого ASC, `COOLDOWN_ACTIVE` / `INSUFFICIENT_RESOURCES` / `INVALID_RESOURCE_CONFIGURATION` | При отмене внутри Commit завершает Commit и немедленно запускает финальную отмену с политикой Refund |
| `commit_ability_instance(inst) -> bool` | Обёртка обратной совместимости над `commit_ability_instance_ex` | Возвращает `res.success` | Идентично `commit_ability_instance_ex` |
| `refund_ability_costs(inst, ratio, refund_cd) -> Dictionary` | `inst.source_asc == self`, `inst.committed` | Повторный вызов возвращает `already_refunded = true` (**0 Double Refund**) | Восстанавливает по `spent_records` с клампом к актуальному `effective_max` |
| `cancel_ability_instance(activation_id, reason) -> bool` | `activation_id` принадлежит ASC | Идемпотентен; несуществующий ID -> `false` | Если `COMMITTING`, ставит `has_pending_cancel`; иначе очищает ровно 1 раз |
| `cancel_abilities_with_tags(tags, reason, exclude_id) -> int` | Иерархическое совпадение по `ability_tags` | Безопасен из callbacks; итерирует по снимку активных ID | Корректно пропускает `exclude_id` |
| `apply_effect_spec_to_self_ex(spec) -> Dictionary` | `spec != null`, `spec.effect != null` | `active_effect_handle == 0` для `INSTANT`; реальные handles `>= 1001`; проверяет `immunity_tags`, `blocked_tags`, `required_tags`, `REENTRANCY_BUDGET_EXCEEDED` | Удаление эффекта в фазе `APPLYING` немедленно прерывает применение и подавляет `effect_applied` |
| `apply_effect_spec_to_target_ex(spec, target_asc) -> Dictionary` | `target_asc != null and is_instance_valid(target_asc)` | При невалидной цели возвращает `applied = false, reason = "invalid_target"` | Безопасен при смерти или уничтожении источника/цели |
| `remove_effect_by_handle(handle, reason) -> bool` | `handle >= 1001` (уникален в ASC) | `0`, отрицательный, `1` (legacy Instant) или уже удалённый handle -> `false` (безопасный no-op) | Переводит в `REMOVING -> REMOVED`, очищает теги, модификаторы, Cues |
| `release_effect_lease(handle, lease_id, reason) -> bool` | Владелец stacking-эффекта с выданным `lease_id` | Удаляет эффект только после освобождения последнего lease и отсутствия `unbound` применений | Не трогает чужой общий stacking-эффект |
| `get_cooldown_info / reset_cooldown / modify_cooldown` | `tag_or_ability_id`, `scope` (`all`/`individual`/`group`) | Изолированы от обычных эффектов (`_is_cooldown_effect`); невалидный ID -> `0` | Безопасны из callbacks; `cooldown_ended` только при 0 оставшихся источников |
| `send_gameplay_event(tag, payload, ctx, src, tgt)` | Любой строковый тег | Изолированные снимки события per-subscriber; лимит глубины цепочки (`max_reentrancy_depth`) | Проверка `is_instance_valid(self)` после каждого подписчика (защита от `free()` в callback) |
| `step_gameplay_tick(dt)` | `dt >= 0.0` (игнорирует `NaN`/`Inf`/`<= 0`) | Обновляет активные эффекты, задачи и способности; пропускает сущности с `created_on_tick == simulation_tick` | Прекращает итерацию при уничтожении ASC |

### Диагностические причины `PFActivationResult.FailureReason`

`NONE`, `ABILITY_NOT_GRANTED`, `ALREADY_ACTIVE`, `COOLDOWN_ACTIVE`, `INSUFFICIENT_RESOURCES`, `REQUIRED_TAG_MISSING`, `BLOCKED_BY_TAG`, `BLOCKED_BY_ABILITY`, `TAG_QUERY_FAILED`, `OWNER_DEAD`, `INVALID_TARGET`, `ANIMATION_UNAVAILABLE`, `CUSTOM_CHECK_FAILED`, `REENTRANCY_BUDGET_EXCEEDED`, `INVALID_DEFINITION`, `ALREADY_COMMITTED`, `COMMIT_IN_PROGRESS`, `COMMIT_REJECTED`, `INVALID_ABILITY_INSTANCE`, `ABILITY_CANCELLED`, `TRANSACTION_DEFERRED`, `INVALID_RESOURCE_CONFIGURATION`.

---

## 12. Эталонный пример безопасной пользовательской способности (GDScript)

Пример способности с отложенным `Commit`, ожиданием `Animation Event` по `playback_instance_id`, ревалидацией цели, применением эффекта и гарантированной очисткой всех ресурсов при отмене в любой момент:

```gdscript
class_name CustomDeferredStrikeAbility
extends PFGameplayAbility

@export var impact_effect: PFGameplayEffect
@export var strike_anim_clip: String = "attack_light"
@export var hit_event_name: String = "strike_hit"


func _init() -> void:
	ability_id = "custom_deferred_strike"
	ability_tags = PackedStringArray(["ability.attack", "ability.melee"])
	owned_tags = PackedStringArray(["state.attacking", "state.busy"])
	activation_blocked_tags = PackedStringArray(["state.dead", "state.stunned"])
	costs = { "stamina": 15.0 }
	cooldown_duration = 0.65
	cooldown_tags = PackedStringArray(["cooldown.custom_strike"])
	commit_policy = CommitPolicy.EXPLICIT_TASK
	refund_policy = RefundPolicy.FULL_REFUND_ON_CANCEL
	refund_cooldown_on_cancel = false
	revalidate_tags_on_deferred_commit = true


func _on_activate(inst: PFAbilityInstance, asc: PFAbilitySystemComponent, context: PFGameplayContext) -> void:
	# 1. Запускаем анимацию и привязываем владение экземпляром к способности
	var anim_task := PFAbilityTasks.play_animation(strike_anim_clip, "base")
	inst.start_task(anim_task)

	# 2. Ждём строго событие НАШЕГО экземпляра анимации (или таймаут 0.8s)
	var wait_hit := PFAbilityTasks.wait_animation_event(hit_event_name, anim_task.playback_instance_id)
	wait_hit.task_completed.connect(func(_t: PFAbilityTask, payload: Dictionary) -> void:
		if not inst.is_active():
			return

		# 3. Атомарный отложенный Commit (проверяет ресурсы, кулдауны, чужие блок-теги и защиту от реентрантности)
		var commit_res: PFActivationResult = asc.commit_ability_instance_ex(inst)
		if not commit_res.success:
			asc.cancel_ability_instance(inst.activation_id, "commit_failed:" + commit_res.get_reason_name())
			return

		# 4. Логическая геометрия события — для геймплея, визуальная — только для Cue
		var hit_ctx := context.duplicate_context()
		if payload.has("logical_socket_world"):
			hit_ctx.event_socket_world_logical = payload["logical_socket_world"]
		if payload.has("visual_socket_world"):
			hit_ctx.event_socket_world_visual = payload["visual_socket_world"]

		# 5. Выбор и ревалидация целей перед применением эффекта
		var td: PFTargetData2D = inst.target_data
		if td != null and td.revalidate(asc):
			for tgt in td.targets:
				var tgt_asc := tgt.get_node_or_null("AbilitySystemComponent") as PFAbilitySystemComponent
				if tgt_asc != null and impact_effect != null:
					var spec := asc.make_effect_spec(impact_effect, hit_ctx)
					var eff_res: Dictionary = asc.apply_effect_spec_to_target_ex(spec, tgt_asc)
					# Если эффект привязан к жизни способности, регистрируем lease_id (не сносит чужие стаки):
					if bool(eff_res.get("applied", false)) and int(eff_res.get("active_effect_handle", 0)) > 0:
						pass # Независимый урон / DoT переживает окончание способности!

		asc.execute_gameplay_cue("cue.impact.spark", hit_ctx)
		asc._finish_ability_instance(inst, PFAbilityInstance.State.ENDED, "strike_completed")
	)

	var safety_race := PFAbilityTasks.race([wait_hit, PFAbilityTasks.wait_delay(0.8)])
	inst.start_task(safety_race)
	# При отмене способности в ЛЮБОЙ момент (до Commit, во время Commit или после Commit)
	# inst.cleanup_all_owned_resources() автоматически отменит задачи, снимет owned_tags,
	# прервёт только свой playback_instance_id и при необходимости выполнит Refund без двойного списания.
```

---

## 13. Расширенный режим `PFGameplayDebugger`

Вызывается клавишей **`F11`** в `main.tscn` и постоянно открыт в `gameplay_systems_lab.tscn`.

- **Базовый режим:** атрибуты и модификаторы, теги с ref-count, активные способности/задачи, эффекты, кулдауны, Cues, события и причины отказов.
- **Расширенный режим (кнопка `Adv` / `debugger.set_advanced_mode(true)`):** `CommitState`, `CommitID`, `Actual Spent Costs`, `Refund State`, `Transaction Depth`, `Pending Notifications / Commands`, `Reactive Chain ID / Depth`, `Effect Lifecycle State`, `Cooldown Sources`, `Periodic Time Debt`, `Period Overflows`, `Last Failed Operation` и `Last Invariant Violation`.

---

## 14. Усиление GAS в Pixel Forge v5.1 (§4) и интеграция с Combat Framework 2D

В обновлении **v5.1** устранены 5 пограничных дефектов GAS (зафиксированы в регрессионной группе **`G24`**):
1. **Атомарность обязательных Cooldowns при Commit (`§4.1`)**: добавлены `capture_batch_checkpoint` / `rollback_batch_checkpoint` для `PFAttributeSet` и `PFGameplayTagContainer` — если обязательный индивидуальный или групповой кулдаун отклонён (например, по бюджету реентрантности), все списанные ресурсы, теги и отложенные уведомления полностью откатываются (`commit_ok = false`, `spent_signals = 0`).
2. **Нативные Godot-сигналы `gameplay_event_received` (`§4.2`)**: замороженный (`freeze()`) `PFGameplayEvent` передаётся через нативный `gameplay_event_received.emit(ev)` с сохранением `CONNECT_ONE_SHOT`, `CONNECT_DEFERRED` и защитой от мутации payload (геттер возвращает deep copy).
3. **Однозначная семантика фактического урона (`§4.3`)**: `PFEffectExecution` и `PFHitResult` предоставляют согласованный набор метрик (`requested_damage`, `calculated_damage`, `mitigated_damage`, `absorbed_damage`, `actual_health_damage`, `actual_shield_damage`, `actual_total_damage`, `overkill`, `blocked_damage`, `prevented_damage`); `event.magnitude` несёт `actual_total_damage`.
4. **Корректный учёт Stacking Leases (`§4.4`)**: `PFActiveGameplayEffect` отслеживает `unbound_stacks` и вклад каждого `lease_id` (`get_total_lease_contributed_stacks`, `consume_expired_stack`) — освобождение одной способности гарантированно не сносит чужие стаки.
5. **Перенос `carryover_sim_dt` в периодических эффектах (`§4.5`)**: `CARRY_TIME_DEBT` + `REMOVE_SINGLE_STACK_AND_REFRESH` сохраняет точное число периодических тиков на любых `dt`.

Боевая система **Advanced Combat Framework 2D (v5.1)** полностью интегрирована поверх GAS без дублирования ресурсов и кулдаунов (Legacy Showcase Combat на Мире удалён). Подробнее см. **[docs/COMBAT_API.md](COMBAT_API.md)**.

### Честные ограничения GAS
1. **Внешний пользовательский код:** GAS не откатывает произвольные мутации сцены Godot, выполненные пользовательским кодом внутри сигналов и кастомных хуков.
2. **Область детерминизма:** детерминизм доказан для таймеров GAS/Combat, задач и seeded RNG при одинаковой последовательности операций — он **не** охватывает физический солвер `PhysicsServer2D`, сетевую репликацию или Rollback/Prediction.

---

## Интеграционные расширения v5.1.1 (Combat Accuracy & Lifecycle Hardening)

Для единой транзакционной интеграции с Combat Framework 2D в `PFAbilitySystemComponent` добавлены два публичных метода:
- `apply_resolved_damage(plan: Dictionary) -> Dictionary` — единая атомарная транзакция применения `guard_damage`, `shield_damage`, `health_damage` (с учётом Overkill и `allow_negative_damage_as_heal`) и `poise_damage` через авторитетный GAS.
- `can_activate_ability_replacing(ability_id: String, replaced_activation_id: int, context: PFGameplayContext = null, failure_out: Dictionary = {}) -> bool` — проверка возможности активации замещающей способности (комбо/отмена) с учётом тегов, которые освободятся при завершении `replaced_activation_id`, без преждевременной отмены активной атаки при нехватке ресурсов или активном кулдауне.

Подробные контракты боевого конвейера, `PFCombatCoordinator2D`, `PFHitRegistry` и коды отказов см. в **[docs/COMBAT_API.md](COMBAT_API.md)**.
