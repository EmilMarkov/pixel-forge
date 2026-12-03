# Pixel Forge v5.0 — Gameplay Foundation & Ability System API (`GAMEPLAY_API.md`)

Техническая документация и архитектурное руководство по модульной системе **Gameplay Foundation & Ability System** (`addons/pixel_forge/gameplay/`) для создания 2D-игр (метроидвании, экшен-платформеры, Action RPG, roguelike) в Godot 4.

---

## 1. Архитектурная философия

1. **Единый источник истины (Single Source of Truth):** здоровье, выносливость, мана, скорость движения, щит, кулдауны, состояния и активные способности живут внутри изолированного `PFAbilitySystemComponent` на каждом акторе — без дублирующих таймеров, флагов и глобальных синглтонов.
2. **Строгое разделение логики и презентации:** Gameplay-модули (`tags`, `attributes`, `effects`, `abilities`, `tasks`, `targeting`) полностью работают без VFX, освещения, звука и анимации. Выключение `PFGameplayCueManager.global_cues_enabled = false` даёт побитово идентичный исход симуляции.
3. **Односторонние зависимости (Zero Cycles):**
   - `animation/` **не зависит** от `gameplay/`.
   - `gameplay/integration/` подключается к `PFAnimationController2D` строго через публичный Animation API (`v4.2.1`) или к стандартному `AnimationPlayer` / работает вообще без анимации.
4. **Неизменяемые `Resource` определения:** `PFAttributeDefinition`, `PFAttributeModifier`, `PFGameplayEffect`, `PFGameplayAbility`, `PFGameplayCue`, `PFTargetingQuery2D`, `PFGameplayTagQuery` не хранят runtime-состояния и безопасно разделяются между десятками акторов. Всё изменяемое состояние изолировано в `PFActiveGameplayEffect`, `PFAbilitySpec` и `PFAbilityInstance`.
5. **Безопасность повторного входа (Reentrancy) и Multi-Hz детерминизм:** внутренние таблицы фиксируются до отправки сигналов; реактивные цепочки событий защищены бюджетом `max_reentrancy_depth`; периодические тики и таймеры задач используют игровое время (`step_gameplay_tick`), сходясь на 30 / 60 / 120 / 144 / 200 Гц и неравномерном `dt`.

---

## 2. Быстрый старт (5 шагов)

```gdscript
# 1. Добавляем PFAbilitySystemComponent на любого актора (Node2D, CharacterBody2D, StaticBody2D, Node)
var asc := PFAbilitySystemComponent.new()
add_child(asc)

# 2. Инициализируем атрибуты (например, из стандартной библиотеки)
asc.attributes.initialize_from_definitions(
    PFStandardAbilityLibrary.make_standard_actor_attributes(100.0, 100.0, 50.0, 86.0, 15.0, 2.0)
)

# 3. Выдаём стартовые теги и стандартные способности
asc.add_tag_owned("team.player", "init")
asc.add_tag_owned("state.alive", "init")
for ab in PFStandardAbilityLibrary.make_all_standard_abilities():
    asc.grant_ability(ab)

# 4. Подключаем опциональные Gameplay Cues (можно полностью отключить без влияния на логику!)
PFStandardAbilityLibrary.register_all_standard_cues(asc.cue_manager)

# 5. Активируем способность и читаем диагностический результат
var res: PFActivationResult = asc.try_activate_ability("haste")
if not res.success:
    print("Blocked: ", res.get_reason_name(), " — ", res.message)
```

---

## 3. Gameplay Tags (`gameplay/tags/`)

- **`PFGameplayTagContainer`:** иерархический контейнер с O(1) поиском и Reference Counting + Owner Handles.
  - `add_tag_owned(tag, source_id, source_type, owner_handle) -> int` — возвращает уникальный `handle`.
  - `remove_tag_handle(handle) -> bool` — идемпотентное снятие (повторный вызов безопасен, счётчик никогда не уходит `< 0`).
  - `remove_all_for_owner(owner_handle) -> int` / `remove_all_for_source(source_id) -> int`.
  - `has_tag("state.attacking")` вернёт `true`, если активен `state.attacking.heavy`; `has_tag_exact("state.attacking")` вернёт `false`.
  - `has_all(tags)`, `has_any(tags)`, `has_none(tags)`, `get_tag_count(tag)`, `get_tag_owners(tag)`.
  - Сигналы: `tag_added`, `tag_removed`, `tag_count_changed`, `tags_changed`.
- **`PFGameplayTagQuery` (`Resource`):** декларативные составные условия (`require_all`, `require_any`, `require_none`, вложенные `sub_queries` с `ALL_OF / ANY_OF / NONE_OF`, `exact_match`, `invert_result`) с защитой от циклических вложений (`validate()`).
- **`PFGameplayTagRegistry` (`Resource`):** опциональный справочник тегов для автодополнения, иерархического просмотра и валидации в панели редактора **PF Gameplay**. Пользовательские теги работают свободно и без предварительной регистрации.

---

## 4. Attributes & Modifiers (`gameplay/attributes/`)

- **`PFAttributeDefinition` (`Resource`):** `attribute_id`, `default_value`, `min_value`/`max_value`, динамические границы `min_attribute_id`/`max_attribute_id`, `is_consumable_resource`, `precision_epsilon` и 4 политики изменения зависимого максимума (`MaxChangePolicy`):
  - `PRESERVE_CURRENT` — сохраняет текущее значение (с клампом);
  - `PRESERVE_PERCENTAGE` — сохраняет процент заполнения (`50/100 -> 75/150`);
  - `PRESERVE_MISSING` — сохраняет потерянное значение (`70/100 -> 120/150`);
  - `CLAMP_ONLY` — только ограничивает новым диапазоном.
- **Детерминированный конвейер `PFAttributeSet`:**
  `Effective = Clamp(((Base + FlatAdd) * (1 + PercentAdd) * Multiply) / Divide -> PriorityOverride -> ClampMin/ClampMax -> Bounds)`
  - Все модификаторы пересчитываются с нуля от `Base Value` — **0 накопленной погрешности** после сотен циклов добавления/снятия.
  - Топологическая сортировка зависимостей + обнаружение циклов (`has_dependency_cycle`) без крашей.
  - Условные модификаторы (`required_tags` / `blocked_tags`) автоматически пересчитываются при изменении тегов.
  - Атомарное списание нескольких ресурсов `try_spend_resources(costs: Dictionary) -> bool` (при нехватке любого ресурса не списывается ни один!).
  - Epsilon-фильтрация сигналов (`attribute_changed`, `attribute_min_reached`, `attribute_max_reached`, `resource_spent`, `resource_restored`).

---

## 5. Gameplay Effects (`gameplay/effects/`)

- **`PFGameplayEffect` (`Resource`):** неизменяемое описание эффекта.
  - **Duration Policies:** `INSTANT`, `DURATION`, `INFINITE`.
  - **Периодические эффекты (`period_sec > 0`):** выполняются по накопленному игровому времени с защитой от «шторма тиков» (`max_periods_per_tick = 16`), опциями `execute_periodic_on_apply` и `execute_on_expire`.
  - **Все 6 политик стакинга (`StackingPolicy`):** `INDEPENDENT`, `REFRESH_DURATION`, `ADD_STACK` (с `max_stacks`, `refresh_duration_on_stack`, `reset_period_on_stack`, `StackExpirationPolicy`, `StackOverflowPolicy` + `overflow_effect`), `REPLACE_EXISTING`, `KEEP_STRONGEST`, `REJECT_DUPLICATE`; группировка `BY_EFFECT`, `BY_SOURCE`, `BY_TARGET`.
  - **Теговые правила:** `asset_tags`, `granted_tags`, `required_tags`, `blocked_tags`, `immunity_tags`, `removal_tags` (мгновенное снятие, например `status.wet` тушит `status.burning`), `ongoing_required_tags` / `ongoing_blocked_tags` (пауза/возобновление), `remove_effects_with_tags` (диспел/очищение).
- **`PFGameplayEffectSpec`:** мутабельная спецификация конкретного применения с `set_magnitude(key, value)` (Set-by-Caller), захватом атрибутов источника/цели и опциональным детерминированным `rng_seed`.
- **`PFEffectExecution` (`Resource`):** расширяемый расчётный блок (`SIMPLE_DELTA`, `DAMAGE_FORMULA`, `HEAL_FORMULA`, `CUSTOM_ONLY` с виртуальным `_compute_custom(...)`). Поддерживает поглощение щитом (`absorb_with_shield`), криты на seeded RNG и теговую синергию (`bonus_if_target_has_tag` -> множитель + `bonus_tag_extra_effect`, например `Wet + Electric`).

---

## 6. Gameplay Abilities, Commit, Cooldowns & Tasks (`gameplay/abilities/`, `gameplay/tasks/`)

- **`PFGameplayAbility` (`Resource`):** работает как полностью декларативно (через Инспектор), так и через наследование в GDScript (`_can_activate_custom`, `_on_activate`, `_on_tick`, `_on_event`, `_on_cancel`, `_on_end`, `_on_refund`).
  - **Политики активации:** `MANUAL`, `INPUT_TRIGGERED`, `GAMEPLAY_EVENT`, `PASSIVE_ON_GRANTED`.
  - **Политики повторного запуска:** `REJECT_WHILE_ACTIVE`, `CANCEL_PREVIOUS_AND_RESTART`, `ALLOW_PARALLEL`.
  - **Жизненный цикл `PFAbilityInstance`:** `REQUESTED -> VALIDATING -> ACTIVATING -> ACTIVE -> ENDING -> ENDED` (или `FAILED / CANCELLED / INTERRUPTED`), уникальный `activation_id` и однократная гарантированная очистка собственных задач, тегов, привязанных эффектов (`bound_to_ability_lifetime = true`), Cues, процедурных override'ов и собственных экземпляров анимации. Независимые эффекты на целях (например `Poison` или `Burning`) переживают завершение/отмену способности.
  - **`can_activate_ability(...) -> PFActivationResult`:** чистая проверка без побочных эффектов с точным `FailureReason` (`INSUFFICIENT_RESOURCES`, `COOLDOWN_ACTIVE`, `REQUIRED_TAG_MISSING`, `BLOCKED_BY_TAG`, `BLOCKED_BY_ABILITY`, `ALREADY_ACTIVE`, `OWNER_DEAD`, `ANIMATION_UNAVAILABLE`, `INVALID_TARGET`, `REENTRANCY_BUDGET_EXCEEDED`).
  - **Commit & Refund:** `ON_ACTIVATION`, `EXPLICIT_TASK`, `ON_EVENT`; защита от double-commit; политики `NO_REFUND`, `FULL_REFUND_ON_CANCEL`, `CUSTOM_REFUND`.
  - **Cooldowns на базе Gameplay Effects:** индивидуальные (`cooldown_tags`) и групповые (`cooldown_group_tags`) кулдауны автоматически масштабируются атрибутом `cooldown_multiplier`, поддерживают `get_cooldown_info()`, `reset_cooldown()` и `modify_cooldown()`.
- **Библиотека `PFAbilityTasks`:**
  - *Time:* `wait_delay`, `wait_next_tick`, `wait_duration`, `wait_until`.
  - *Animation:* `play_animation`, `wait_animation_event` (строго по `playback_instance_id`!), `wait_animation_completed`, `wait_animation_interrupted`, `set_animation_layer`, `set_procedural_override`.
  - *Effects & Commit:* `apply_effect`, `remove_effect`, `commit_ability`.
  - *Events & State:* `wait_gameplay_event`, `wait_tag_added`, `wait_tag_removed`, `wait_attribute_threshold`, `send_gameplay_event`.
  - *Targeting & Cues:* `acquire_target`, `validate_target`, `wait_target_lost`, `execute_cue`, `add_cue`, `remove_cue`, `call_action`.
  - *Композиторы:* `sequence`, `parallel_all`, `race` (мгновенно отменяет проигравшие ветки), `branch`, `timeout`. Гарантируется тишина после `cancel()` и отсутствие циклических ссылок `RefCounted`.

---

## 7. Animation Adapters, Targeting 2D & Gameplay Cues

- **Animation Adapters (`gameplay/integration/`):**
  - `PFHybridAnimationAdapter` — обёртка строго поверх публичного API `PFAnimationController2D` (проверяет владение `playback_instance_id` перед отменой, передаёт Visual/Logical Sockets и Event-time геометрию).
  - `PFAnimationPlayerAdapter` — адаптер для стандартного Godot `AnimationPlayer` (честно сообщает `visual_sockets = false`, `event_time_geometry = false`, принимает события через `notify_animation_event()`).
  - `PFAbilityAnimationAdapter` (базовый) — animation-less режим для процедурных существ (`ClockworkSpider`) и разрушаемых объектов.
- **2D Targeting (`gameplay/targeting/`):**
  - `PFTargetingQuery2D` поверх `PhysicsDirectSpaceState2D`: `SELF`, `EXPLICIT`, `WORLD_POSITION`, `NEAREST`, `RADIUS`, `RECT`, `CONE`, `LINE`, `RAYCAST`, `AREA_OVERLAP`, `DIRECTIONAL`.
  - Дедупликация нескольких `CollisionShape2D` одного актора по `entity_id`, проверка Line of Sight через луч `los_collision_mask`, фильтрация по тегам/команде/`Callable`, детерминированная сортировка (`NEAREST`, `FARTHEST`, `LOWEST_HEALTH`, `HIGHEST_HEALTH`, `ANGLE_TO_AIM`) и `PFTargetData2D.revalidate()` после уничтожения целей.
- **Gameplay Cues (`gameplay/cues/`):**
  - `PFGameplayCueManager` поддерживает `execute_cue`, `add_cue`, `update_cue`, `remove_cue` с reference counting (`INDEPENDENT`, `SHARED_PER_TARGET`, `SHARED_PER_SOURCE`, `UNIQUE_GLOBAL`), привязкой к Visual Sockets (с политиками fallback `LOGICAL_SOCKET / ACTOR_ORIGIN / EVENT_POSITION / SKIP_CUE`) и `PresentationScope` (`LOCAL_ACTOR`, `WORLD_POSITION`, `LOCAL_PLAYER_ONLY`, `GLOBAL_CAMERA`) — чтобы NPC не тряс камеру игрока.

---

## 8. Стандартная библиотека способностей (`PFStandardAbilityLibrary`)

| # | Способность (`ability_id`) | Ключевые механики |
|---|---|---|
| 1 | `dash` | Стоимость `stamina`, cooldown + `cooldown.dash.group`, `state.dashing` + `state.invulnerable`, отмена `ability.attack`, movement hook, trail/afterimage cue |
| 2 | `fire_dash` | Композиция Dash + `PFLight2D` + периодический опрос целей и наложение `ge_burning` (`status.burning`, тушится `status.wet`) |
| 3 | `resonance_strike` | `commit_policy = ON_EVENT`, `PlayAnimation` + `WaitAnimationEvent("strike_hit")` строго по `playback_instance_id`, Targeting 2D, Visual Socket `item_tip` |
| 4 | `heal` | Стоимость `mana`, мгновенное лечение с клампом к `max_health`, без зависимости от анимации/боя |
| 5 | `haste` | Duration-эффект `MULTIPLY` `movement_speed × 1.35`, `status.haste`, чистый возврат скорости по окончании |
| 6 | `poison` | Периодический + `ADD_STACK` до 5 стаков, `refresh_duration_on_stack`, масштабируемый Cue |
| 7 | `protective_shield` | Временный щит (+35 `shield`, +4 `defense`, `status.shielded`), поглощает урон, блокирует оглушение `Shocked`, обнуляется при истечении |
| 8 | `passive_regeneration` | `PASSIVE_ON_GRANTED` подкласс (`PFPassiveRegenerationAbility`), периодически восстанавливает стамину/HP и встаёт на паузу при `event.damage.received` |
| + | `electric_jolt` | Демонстрация игровой синергии `status.wet` -> `1.75×` урон + `ge_shocked` (`status.shocked` + `state.stunned`), заданной ресурсом без хардкода в ядре GAS |

---

## 9. Инструменты редактора, отладчик и подготовка к Combat Framework v5.1

- **Панель редактора `PF Gameplay` (`PFGameplayEditorDock`):** иерархический Tag Browser с поиском и добавлением пользовательских тегов, валидатор ресурсов и обзор выбранного `PFAbilitySystemComponent`.
- **Живой отладчик `PFGameplayDebugger`:** вызывается клавишей **`F11`** в `main.tscn` и всегда открыт в `gameplay_systems_lab.tscn`. Показывает атрибуты с источниками модификаторов, теги с ref-count, активные способности/задачи, эффекты, кулдауны, Cues, историю событий, причины отказов и кнопки Debug Mode (`+Haste`, `+Poison`, `+Shield`, `+Wet`, `Reset CD`, `Cues:ON/OFF`, `Pause`).
- **Готовые точки расширения для Combat Framework v5.1:**
  - `PFGameplayContext` уже несёт `hit_position`, `hit_direction`, `hit_normal`, `damage_type`, `animation_instance_id`, `target_data`;
  - `PFEffectExecution` принимает кастомные формулы урона/блока/парирования без переписывания GAS;
  - `PFAbilityTasks` (`wait_animation_event`, `wait_gameplay_event`, `race`, `timeout`) готовы к построению комбо-окон, хитбоксов и парирования поверх единого `PFAbilitySystemComponent`.
