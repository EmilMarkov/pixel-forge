# Pixel Forge v5.1.1 — Advanced Combat Framework 2D API & Architecture Guide

> Стабилизированный модульный боевой фреймворк (**Combat Accuracy & Lifecycle Hardening v5.1.1**) поверх **Pixel Forge Gameplay Foundation & Ability System (GAS v5.0.1+)** и **Unified Hybrid Animation System (v4.2.1)** для Godot 4.x.

---

## 1. Архитектурная философия и границы ответственности

Pixel Forge Combat Framework 2D **не создаёт вторую систему атрибутов, тегов, кулдаунов или анимаций**:

| Слой | Авторитетный владелец | Ответственность |
|---|---|---|
| **GAS (`addons/pixel_forge/gameplay/`)** | `PFAbilitySystemComponent` | `Health`, `Stamina`, `Mana`, `Poise`, `Shield`, Gameplay Tags (`state.*`, `damage.*`, `team.*`), Cooldowns, Costs, Commit/Refund, `apply_resolved_damage()` (единая атомарная транзакция), `can_activate_ability_replacing()`, Gameplay Effects, Events, Cues |
| **Combat Framework (`addons/pixel_forge/combat/`)** | `PFCombatComponent` + `PFHitResolver` + опциональный `PFCombatCoordinator2D` | Фазы атак (`Startup -> Active -> Recovery`), окна (`Hitbox`, `Combo`, `Cancel`, `Parry`, `Armor`), Discrete & Adaptive Swept Hitboxes (с относительным движением `PFHurtboxSnapshot`), региональные Hurtboxes, резервирующий `PFHitRegistry`, защита с историей окон `[start, end)`, Poise/Hit Reactions, Combo Graph, реентрантно-безопасный Input Buffer, Projectiles/Hitscan/Beam/Area |
| **Animation System (`addons/pixel_forge/animation/`)** | `PFAnimationController2D` / `AnimationPlayer` / `AnimatedSprite2D` / `PFMultiLegCreature2D` | Логическая поза (`get_logical_socket_world`), визуальные сокеты (`get_visual_socket_world`), решённые пост-IK координаты конечностей, события клипов со строгим `playback_instance_id` |
| **Physics (`PhysicsServer2D`)** | `PhysicsDirectSpaceState2D` | Прямые синхронные запросы `intersect_shape` / `intersect_ray` (без отложенных сигналов `Area2D.area_entered`) + аналитические проверки `Weapon(t) vs Hurtbox(t)` по `PFHurtboxSnapshot` |
| **Movement (`PFCombatMovementAdapter`)** | Узкий адаптер к контроллеру движения | Запросы импульсов (`knockback`, `lunge`) с композитными `owner_token`, приоритетами, уведомлениями о разрывах (`notify_discontinuity`) и готовностью к **Advanced Character Controller v5.2** |
| **Editor & Studio (`addons/pixel_forge/editor/`)** | `PFCombatTimelineContract` + `PFCombatEditorPanel` + `PFCombatEditorDock` | Чистый безпобочный preview таймлайна поверх существующих `Resource`, decoupled панель для Godot Dock и будущего **Pixel Forge Studio v1.0** |

---

## 2. Основные классы и модули (`addons/pixel_forge/combat/`)

- **Core (`core/`):** `PFCombatComponent`, `PFCombatCoordinator2D` (опциональный сценовый пофазный координатор), `PFCombatContext`, `PFCombatTime` (локальные домены времени `PRESENTATION_ONLY` / `ACTOR_COMBAT_FREEZE` / `GAMEPLAY_LOCAL_FREEZE` + `is_gameplay_frozen()`, `get_last_tick_start_time()`, `get_last_tick_duration()` — никогда не трогает глобальный `Engine.time_scale`).
- **Attacks (`attacks/`):** `PFAttackDefinition` (неизменяемый `Resource`), `PFAttackInstance` (изолированный runtime-экземпляр с композитным `owner_token`, журналом переходов окон `window_transitions`, счётчиком `window_occurrence_counter`, отложенным естественным завершением `pending_natural_completion`), `PFCombatAbility` (`extends PFGameplayAbility`), `PFAttackWindow` (`TIME_DRIVEN` / `ANIMATION_EVENT_DRIVEN` / `HYBRID_DRIVEN`), `PFCombatTimelineContract`.
- **Hitboxes & Hurtboxes (`hitboxes/`, `hurtboxes/`):** `PFHitboxDefinition`, `PFHitbox2D`, `PFSweptHitbox2D`, `PFHurtbox2D` (слой **Layer 5 / bit 16**, неразрушающий монотонный счётчик `discontinuity_seq` + `notify_discontinuity(reason)`), `PFHurtboxSnapshot` (компактный снимок `prev_transform -> curr_transform` для `Circle`, `Capsule`, `Rectangle`, `Segment`).
- **Detection & Resolution (`detection/`, `resolution/`):** `PFHitCandidate`, `PFHitRegistry` (`AVAILABLE -> RESERVED -> CONSUMED`), `PFDamageProfile` (`CustomCalculatorMode.FORMULA_ONLY` / `FULL_OVERRIDE_EXPLICIT`), `PFHitRequest` (одноразовый `operation_token` + `valid_until_tick`), `PFHitResult` (стандартизованный `rejection_code`, `actual_shield_damage`, `shield_absorbed`, `actual_total_damage`, `combined_resource_damage`, `killed_by_on_hit_effect`), `PFHitResolver`.
- **Defense & Reactions (`defense/`, `reactions/`):** `PFDefenseProfile`, `PFDefenseController` (ограниченная история защитных окон `[start, end)` + чистое планирование `evaluate_defense_plan` / `commit_defense_side_effects`), `PFHitReactionProfile`, `PFHitReactionController`.
- **Input, Combos & Ranged (`input/`, `combos/`, `projectiles/`):** `PFCombatInputBuffer` (`AVAILABLE -> PROCESSING -> CONSUMED / REJECTED / EXPIRED`), `PFComboDefinition`, `PFComboController`, `PFProjectile2D` (стена-до-цели, движущийся hurtbox, участие в `PFCombatCoordinator2D`), `PFRangedCombatAbility`.
- **Integration, Presets & Debug (`integration/`, `presets/`, `debug/`):** `PFCombatAnimationAdapter`, `PFCombatMovementAdapter`, `PFCombatPresentationProfile`, `PFStandardCombatLibrary`, `PFCombatFrameInspector` (хронологический лог событий тика), `PFCombatDebugDraw2D` (Broad Phase AABB + относительное движение + бейджи точности), `PFCombatDebugger`.
- **Editor & Studio Tools (`addons/pixel_forge/editor/`):** `PFCombatEditorPanel` (переиспользуемый модуль интерфейса без зависимости от `EditorPlugin`) и тонкая обёртка `PFCombatEditorDock` (нижняя панель **`PF Combat`**).

---

## 3. Геометрическая точность Swept Hitboxes, Broad Phase и относительное движение (v5.1.1 §§1–11)

### 3.1. Консервативный Broad Phase для вращающихся дуг (§§1–4)
`PFSweptHitbox2D.compute_broad_phase_aabb()` и `compute_piecewise_broad_phase_aabb()` **не строят AABB только по конечным точкам** `(root0, tip0, root1, tip1)` — при больших углах поворота (`120°–175°`) промежуточная вершина дуги выходит далеко за прямоугольник концов. Вместо этого:
- Дуга поворота разбивается аналитически (для углов `> 90°` — на 2 поддуги) с расчётом консервативного радиального/углового охвата относительно движущейся базы `root(t)` + радиуса капсулы + запаса сагитты.
- При угловом скачке `>= 162°` (около `180°`, где кратчайшая дуга SLERP становится неоднозначной) возвращается честный статус `"swept_nonlinear_approx"`, `guaranteed_coverage = false` и увеличенный `guaranteed_error_bound_px`.

### 3.2. Честная семантика интервалов, кусочные траектории и бюджет сэмплинга (§§5–7, §3.2, §3.4)
В v5.1.1 полностью устранено искусственное раздувание радиуса капсулы при превышении лимита сэмплов и разделены 4 метрики точности:
- `requested_intervals` — сколько интервалов требовалось для целевой ошибки `max_geometric_error_px`.
- `actual_intervals = min(requested_intervals, sampling_budget)` — фактическое число интервалов; `sample_count = actual_intervals + 1` (конечные точки всегда включены).
- **Кусочные траектории (`compute_piecewise_sweep_plan`):** для траекторий с промежуточными ключевыми позами (включая возвратные дуги вида `0° -> 90° -> 0°`, где начальная и конечная позы совпадают) план сэмплирования рассчитывается по каждому участку отдельно, а все внутренние ключевые моменты `t_k` гарантированно включаются в расписание проверок.
- **Честный контракт точности (§3.4):**
  - `sampling_error_within_tolerance: bool` — укладывается ли дискретная капсульная аппроксимация в `max_geometric_error_px` без превышения бюджета и нелинейной неоднозначности.
  - `estimated_error_px: float` — расчётная погрешность.
  - `guaranteed_error_bound_px: float` — доказанная верхняя граница ошибки дискретизации (или `-1.0` при превышении бюджета / неоднозначности / разрыве).
  - `guaranteed_coverage: bool` — `true` **только** для доказанной статической проверки нулевого движения (`exact_discrete`); для дискретного многосэмплового sweep всегда `false` (не выдаётся за доказанный аналитический CCD!).
- При `requested_intervals > sampling_budget`:
  - **Радиус капсулы НЕ раздувается** (`effective_radius == radius_px`), чтобы не порождать ложных попаданий за пределами оружия.
  - `accuracy = "swept_budget_limited"`, `sampling_error_within_tolerance = false`, `guaranteed_coverage = false`, `sampling_budget_exceeded = true`.
  - В поле `errors` (`PFHitCandidate.geometry_errors` / `PFHitResult`) честно разделены 5 компонент: `trajectory_reconstruction_error_px`, `sampling_error_px`, `shape_approximation_error_px`, `target_motion_error_px`, `contact_position_error_px`.

### 3.3. Относительное движение и вращающиеся Hurtboxes (`PFHurtboxSnapshot`, §§8–11, §3.3)
- Перед проверкой столкновений захватываются компактные снимки `PFHurtboxSnapshot` (`prev_transform -> curr_transform`, `prev_bounds -> curr_bounds`) без копирования ресурсов и без перемещения реальных `CollisionObject2D` в физическом мире Godot.
- Для вращающихся форм (`Rectangle`, `Capsule`, `Segment`) `get_swept_bounds()` строит математически консервативный AABB через максимальный локальный радиус вращения вокруг отрезка перемещения центра (включая вырожденный случай поворота `0° -> 180°`).
- Для поддерживаемых форм (`Circle`, `Capsule`, `Rectangle`, `Segment`) `PFSweptHitbox2D` проверяет аналитическое пересечение **`Weapon(t)` против `Hurtbox(t)`** на каждом подшаге `t ∈ [0, 1]`, предотвращая туннелирование встречного движения и ложные попадания по точке, которую цель уже покинула.
- **Разрывы hurtbox (`PFHurtbox2D.notify_discontinuity(reason)`):** телепорт, смена формы/родителя, резкий масштаб (`SCALE_DISCONTINUITY_EPS`) или смена зеркалирования увеличивают монотонный счётчик `discontinuity_seq` (безопасен для нескольких наблюдателей — не теряется при чтении). На тике разрыва проверяется только текущая поза (`curr_transform`).
- Для неподдерживаемых форм (произвольный `ConvexPolygonShape2D` или несколько `CollisionShape2D` на одном `PFHurtbox2D`) выполняется автоматический fallback на прямой `PhysicsDirectSpaceState2D.intersect_shape`.

---

## 4. Жизненный цикл атак, окон событий и владение ресурсами (v5.1.1 §§12–25)

1. **Финализация атак и короткие атаки за 1 тик (§§12–15):**
   - `PFAttackInstance.attack_instance_id` и композитный `owner_token` (`"attack:<id>:<actor_key>:<gen>"`) назначаются **до** любых внешних событий и выдачи тегов/импульсов.
   - При естественном завершении (`elapsed >= total_duration`) атака помечается `pending_natural_completion = true` и завершается в фазе `finalize_combat_tick()` **после** разрешения всех `PFHitRequest`, собранных в этом тике (включая однотиковые атаки `active_duration < dt` и финальный тик активного окна).
   - Если атака создана в середине тика (например, через комбо-переход или буфер), `created_mid_tick = true` защищает её от лишнего двойного шага `dt` в том же тике.
2. **Анимационно-управляемые окна и строгий `Playback Instance ID` (§§16–20):**
   - Каждое `ANIMATION_EVENT_DRIVEN` / `HYBRID_DRIVEN` окно ведёт упорядоченный журнал переходов `window_transitions` — множественные пары `OPEN -> CLOSE -> OPEN -> CLOSE` внутри одного тика реконструируются как отдельные активные интервалы с уникальным `window_occurrence_id` (не сливаются!).
   - Сигналы `animation_event` и `clip_finished` принимаются только при точном совпадении ненулевого `playback_instance_id` с текущим экземпляром атаки (`playback_instance_id <= 0` и события старых клипов отклоняются).
   - При активном Hit Stop с заморозкой логики (`combat_time.is_gameplay_frozen()`) завершение атаки по окончанию клипа откладывается (`pending_animation_complete`) до разморозки.
3. **Владение тегами, хитбоксами и безопасная замена действий (§§21–25, §§49–53):**
   - При реентрантной отмене атаки прямо из события открытия окна `open_attack_window()` все теги, выданные на этом шаге, гарантированно откатываются.
   - Перекрывающиеся окна одного хитбокса используют подсчёт ссылок `active_hitbox_owners` — закрытие одного окна не выключает хитбокс, пока активно другое.
   - Перед отменой текущей атаки ради комбо/отмены вызывается `asc.can_activate_ability_replacing(next_id, replaced_activation_id)` — если на следующую способность не хватает Stamina или она на Cooldown, **текущая атака не прерывается**.
   - Реакции, окна и импульсы используют композитные `owner_token`, поэтому отложенное снятие старой реакции никогда не заденет новую.

---

## 5. Время контакта, защита, опциональный координатор и идемпотентность (v5.1.1 §§26–48)

### 5.1. Мировое vs локальное время контакта и история защитных окон (§§26–29, §3.1, §3.5)
- Каждый `PFHitRequest` и `PFHitResult` строго разделяют временные домены:
  - `world_simulation_tick`, `world_contact_fraction`, `world_contact_time` (и предвычисленный целый ключ `world_contact_quantized_key` для строгого компаратора) — в общем мировом домене тика (с учётом частичного Hit Stop внутри тика через `PFCombatTime.local_fraction_to_world_fraction()`); снаряды никогда не подставляют собственный `elapsed_time` в качестве мирового времени.
  - `source_local_gameplay_time` — в локальных часах атакующего.
  - `target_local_gameplay_time` — проекция `world_contact_fraction` в локальные часы **защитника** (`world_fraction_to_local_time()`).
- `PFDefenseController` хранит ограниченную историю интервалов (`MAX_HISTORY_INTERVALS = 32`) с полуоткрытой семантикой **`[start, end)`** (`t >= start and t < end`) для Block, Parry, Perfect Parry и Dodge i-frames и оценивает их строго в **`target_local_gameplay_time`** (работает корректно даже после расхождения часов из-за Hit Stop или `time_scale`).
- Проверка общей неуязвимости `state.invulnerable` всегда исключает собственный тег Dodge (`"defense:dodge_iframe"`) через `has_tag_from_other_owner` — если Dodge i-frames ещё не действовали в момент контакта, но включились к концу тика, удар честно проходит, а внешняя неуязвимость сохраняется.

### 5.2. Опциональный `PFCombatCoordinator2D` и строгий компаратор (§§30–35, §3.6)
- `PFCombatCoordinator2D` — **опциональный сценовый узел** (не глобальный singleton). При локальной работе `PFCombatComponent` (`PHYSICS_PROCESS` или `MANUAL`) использует те же 4 фазы (`begin_combat_tick -> advance_attacks_and_collect_candidates -> resolve_pending_requests -> finalize_combat_tick`).
- При подключении акторов (`register_combat_component`) и снарядов (`register_projectile`) координатор гарантирует **независимость исхода от порядка узлов в Scene Tree** за счёт строгого транзитивного компаратора операций:
  1. `world_contact_quantized_key` (ASC — целый квантованный ключ `world_contact_time`, без нетранзитивного epsilon!)
  2. `attack_priority` (DESC)
  3. `hitbox_priority` (DESC)
  4. `hurtbox_priority` (DESC)
  5. `source_stable_id` (ASC) -> `target_stable_id` (ASC) -> `attack_instance_id` (ASC) -> `window_occurrence_id` (ASC) -> `candidate_id` (ASC)

### 5.3. Идемпотентность, резервирование `PFHitRegistry` и транзакция урона (§§36–48)
- **Одноразовый `PFHitRequest`:** защищён флагом `_processed_once`, `operation_token`, кольцевым буфером обработанных `hit_id` и сроком годности `valid_until_tick` (сравнивается в домене `combat_time.get_combat_tick()`).
- **Резервирование до событий:** `PFHitRegistry` реализует состояния **`AVAILABLE -> RESERVED -> CONSUMED`**. Резервирование выполняется **до** публикации `combat.hit.detected` — реентрантный дубль из обработчика события гарантированно получает отказ `ALREADY_HIT_RESERVED`; при последующей отмене резервация освобождается (`release_reservation`), не «сжигая» попытку. Ключ дедупликации `ONCE_PER_ACTIVE_WINDOW` включает `window_occurrence_id`.
- **Единая транзакция урона в GAS (`PFAbilitySystemComponent.apply_resolved_damage`):** `Guard`, `Shield`, `Health` (включая Overkill) и `Poise` применяются единым атомарным планом через GAS; `PFHitReactionController` не вычитает Poise повторно.
- **Точная математика щита и урона:**
  - `actual_shield_damage` — сколько реально снято с атрибута `shield` (с учётом `shield_damage_multiplier`).
  - `shield_absorbed` — сколько исходного урона поглощено щитом до переноса остатка на `health`.
  - `actual_total_damage` — фактический урон по `health`; `combined_resource_damage = actual_shield_damage + actual_total_damage`.
  - При `FULL BLOCK` (`block_damage_reduction >= 1.0`) `min_damage` не порождает фантомный урон; при `CHIP DAMAGE` публикуются согласованные `combat.damage.dealt` и `combat.damage.received`.
  - Если цель погибает от `on_hit_effects` после выживания от базового урона, фиксируется `killed_by_on_hit_effect = true` без дублирования события смерти.
- **Защита `custom_calculator`:** режим по умолчанию `CustomCalculatorMode.FORMULA_ONLY` пропускает результат формулы через обязательные проверки защиты (Immunity / Dodge / Parry / Block / Hurtbox Immunity / NaN-Inf / min-max). Полное переопределение требует явного `CustomCalculatorMode.FULL_OVERRIDE_EXPLICIT`.

### 5.4. Стандартизованные коды отказов (`PFHitResult.rejection_code`, §67)
| `rejection_code` | Смысл |
|---|---|
| `NONE` | Запрос применён (или обработан защитой: `BLOCKED` / `PARRIED` / `DODGED` / `IMMUNE` и т.д.) |
| `INVALID_REQUEST` | Отсутствует запрос, источник или цель |
| `DUPLICATE_HIT_REQUEST` | Повторный `hit_id` или повторная подача того же `PFHitRequest` |
| `STALE_HIT_REQUEST` | Истёк `valid_until_tick` в боевом тике |
| `SOURCE_INVALID_OR_DEAD` | Источник мёртв или уничтожен (для melee/привязанных атак) |
| `TARGET_INVALID_OR_DEAD` | Цель уже мертва или уничтожена |
| `TEAM_FRIENDLY_FIRE_BLOCKED` | Блокировка дружественного огня по `team.*` |
| `ATTACK_INACTIVE_OR_CANCELLED` | Атака отменена/неактивна (вне grace-окна естественного завершения) |
| `ALREADY_HIT` / `ALREADY_HIT_RESERVED` | Дедупликация `PFHitRegistry` или активная реентрантная резервация |
| `MULTI_HURTBOX_COLLAPSED` | Вторичный hurtbox той же цели свёрнут в пользу более приоритетного |
| `BLOCKED_BY_CALLBACK_STATE_CHANGE` | Цель/источник стали невалидны или получили иммунитет в обработчике `combat.hit.detected` |
| `CUSTOM_CALC_INVALID_VALUE` | Пользовательская формула вернула `NaN` или `Inf` |

---

## 6. Готовность к v5.2 Advanced Character Controller 2D и Pixel Forge Studio v1.0

- **v5.2 Movement Contract (`PFCombatMovementAdapter`):** узкий контракт (`request_attack_lunge`, `request_knockback`, `clear_owner`, `is_airborne`, `is_grounded`) + хук уведомления о разрывах перемещения (`PFHurtbox2D.notify_discontinuity("teleport")`), чтобы контроллер v5.2 подключался без переписывания боевого конвейера.
- **Pixel Forge Studio v1.0 (`PFCombatTimelineContract` + `PFCombatEditorPanel`):** `PFCombatEditorPanel` полностью отвязан от `EditorPlugin` и работает поверх `PFCombatTimelineContract.build_from_attack()` / `evaluate_preview_at()`. Preview на 100% чистый и не вызывает игровых побочных эффектов. `PFCombatEditorDock` остался тонкой совместимой обёрткой в редакторе Godot.

---

## 7. Честные ограничения v5.1.1

1. **Swept Hitbox Approximation:** алгоритм является адаптивной капсульной аппроксимацией с аналитической проверкой `Weapon(t) vs Hurtbox(t)` для `Circle`, `Capsule`, `Rectangle` и `Segment` — **не** точным аналитическим continuous collision detection (CCD) для произвольных вогнутых/многофигурных полигонов (для них используется fallback на `PhysicsDirectSpaceState2D.intersect_shape`).
2. **Углы `>= 162°` за 1 тик и бюджет сэмплов:** при вращении почти на `180°` за один тик или при превышении `max_sweep_substeps` система не раздувает радиус и не обещает невозможное — честно выставляет `guaranteed_coverage = false`, `"swept_nonlinear_approx"` / `"swept_budget_limited"` и точные компоненты ошибки в `geometry_errors`.
3. **Область детерминизма:** детерминированный порядок `PFCombatCoordinator2D` и seeded RNG гарантированы при одинаковых входных данных и позах — **не** покрывают внутренний порядок солвера `PhysicsServer2D`, сетевую репликацию или Rollback/Prediction.
4. **Несколько `CollisionShape2D` на одном `PFHurtbox2D`:** снимок `PFHurtboxSnapshot` оптимизирован под 1 активный примитив на hurtbox; для многофигурных hurtbox автоматически используется fallback на мировой `intersect_shape` (без аналитического относительного sweep).

---

## 8. Десять рабочих примеров GDScript (v5.1.1)

### Пример 1. Базовая ближняя атака с Hitbox и Hurtbox

```gdscript
var atk := PFAttackDefinition.new()
atk.attack_id = "quick_slash"
atk.startup_duration = 0.06
atk.active_duration = 0.12
atk.recovery_duration = 0.14

var hb := PFHitboxDefinition.new()
hb.hitbox_id = "slash_arc"
hb.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
hb.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
hb.local_offset = Vector2(22.0, -16.0)
hb.radius_px = 14.0
hb.collision_mask = 16 # Слой PFHurtbox2D
atk.hitboxes = [hb]
atk.damage_profile = PFDamageProfile.make("dmg_slash", 16.0, "damage.physical.slash", 12.0, 14.0, 80.0)

combat_component.register_attack(atk, {"stamina": 10.0}, 0.20)
combat_component.try_start_attack("quick_slash")
```

### Пример 2. Swept Hitbox с честной диагностикой бюджета и сокетами оружия

```gdscript
var swept_hb := PFHitboxDefinition.make_swept_weapon(
	"tuning_fork_sweep", "item_root", "item_tip", 7.5, "hitbox_main"
)
swept_hb.geometry_source_policy = PFHitboxDefinition.GeometrySourcePolicy.LOGICAL_POSE
swept_hb.max_geometric_error_px = 1.5
swept_hb.max_sweep_substeps = 12
swept_hb.teleport_guard_distance_px = 160.0

# Проверка честного покрытия после попадания:
# result.guaranteed_coverage (bool), result.geometry_accuracy ("swept_adaptive" | "swept_budget_limited" | ...)
```

### Пример 3. Региональные Hurtboxes и уведомление о телепорте (v5.1.1)

```gdscript
var head_hb := PFHurtbox2D.new()
head_hb.hurtbox_id = "head"
head_hb.body_region = "body.head"
head_hb.collision_layer = 16
head_hb.hurtbox_priority = 20
head_hb.damage_multiplier = 1.5
head_hb.poise_multiplier = 1.5
head_hb.is_weakpoint = true

# При телепорте персонажа уведомляем hurtbox — на этом тике sweep не даст ложных попаданий:
actor.global_position = blink_target
head_hb.notify_discontinuity("blink_teleport")
```

### Пример 4. Многокомпонентный урон и защищённый `custom_calculator` (`FORMULA_ONLY`)

```gdscript
var dp := PFDamageProfile.make("fire_blade", 30.0, "damage.physical.slash", 18.0, 20.0, 95.0)
dp.armor_model = PFDamageProfile.ArmorModel.ARMOR_CURVE
dp.armor_curve_k = 50.0
dp.armor_penetration_percent = 0.35
dp.extra_damage_components = [{
	"damage_type": "damage.fire",
	"base_damage": 15.0,
	"resistance_attribute": "fire_res",
}]
# По умолчанию CustomCalculatorMode.FORMULA_ONLY сохраняет Immunity/Dodge/Parry/Block и NaN-защиту!
dp.custom_calculator_mode = PFDamageProfile.CustomCalculatorMode.FORMULA_ONLY
dp.custom_calculator = func(_prof, _req, _src, _tgt, _rng) -> Dictionary:
	return {"raw_damage": 42.0, "final_damage": 42.0, "is_critical": false}
```

### Пример 5. Опциональный `PFCombatCoordinator2D` для детерминированных дуэлей (v5.1.1)

```gdscript
var coord := PFCombatCoordinator2D.new()
coord.simulation_mode = PFCombatCoordinator2D.CoordinatorSimulationMode.PHYSICS_PROCESS
add_child(coord)
coord.register_combat_component(hero_combat)
coord.register_combat_component(boss_combat)
coord.snapshot_initial_poses()

# Исход одновременных ударов, парирований и снарядов больше не зависит от порядка узлов в Scene Tree!
```

### Пример 6. Блок, Парирование и Уклонение с оценкой в `estimated_contact_time`

```gdscript
var def_prof := PFDefenseProfile.new()
def_prof.block_direction_mode = PFDefenseProfile.BlockDirectionMode.DIRECTIONAL_2D_ANGLE
def_prof.block_half_angle_deg = 75.0
def_prof.block_damage_reduction = 0.80
def_prof.parry_startup_sec = 0.02
def_prof.parry_active_window_sec = 0.16
def_prof.perfect_parry_window_sec = 0.07
def_prof.dodge_iframe_duration_sec = 0.20
def_prof.enable_perfect_dodge = true
combat_component.set_defense_profile(def_prof)

combat_component.submit_action("defense.parry", aim_dir)
combat_component.submit_action("defense.block", aim_dir)
combat_component.submit_action("defense.dodge", move_dir)
```

### Пример 7. Ветвящееся комбо, Hit-Confirm и безопасная замена действия

```gdscript
var combo := PFComboDefinition.new()
combo.combo_id = "mira_combo"
combo.combo_reset_timeout_sec = 0.70
combo.add_entry("attack.light", "mira_light_1", "l1")
combo.add_transition("l1", "attack.light", "mira_light_2", "l2", PFComboDefinition.HitConfirmRequirement.ANY, true)
combo.add_transition("l2", "attack.light", "mira_light_3", "l3", PFComboDefinition.HitConfirmRequirement.ON_HIT, true)
combat_component.set_combo_definition(combo)

# Если на l2 не хватает Stamina или она на Cooldown, текущая l1 не будет прервана!
combat_component.submit_action("attack.light", Vector2.RIGHT)
```

### Пример 8. Независимый снаряд (`PFProjectile2D`) с проверкой «стена до цели»

```gdscript
var ranged := PFRangedCombatAbility.new()
ranged.ability_id = "resonance_bolt"
ranged.ranged_mode = PFRangedCombatAbility.RangedMode.PROJECTILE
ranged.release_delay_sec = 0.22
ranged.projectile_speed_px = 260.0
ranged.projectile_pierce_count = 1
ranged.projectile_bound_to_ability = false # Переживает завершение способности и гибель источника
ranged.damage_profile = PFDamageProfile.make("dmg_bolt", 16.0, "damage.arcane", 10.0, 14.0, 80.0)
ability_system.grant_ability(ranged)
ability_system.try_activate_ability("resonance_bolt")
```

### Пример 9. Чистый безпобочный preview таймлайна (`PFCombatTimelineContract`, Studio-ready)

```gdscript
var contract: Dictionary = PFCombatTimelineContract.build_from_attack(my_attack_def, my_combo_def)
var preview: Dictionary = PFCombatTimelineContract.evaluate_preview_at(my_attack_def, 0.14)
# preview содержит phase, active_windows, active_hitboxes, granted_tags без единой мутации GAS/сцены!
```

### Пример 10. Диагностика: Frame Inspector, хронологический лог тика и коды отказов

```gdscript
combat_debugger.bind_debug_draw(combat_debug_draw)
combat_debugger.set_target_combat(hero.combat_component)

# Хронологическая трасса последнего тика (begin -> sweep -> hit_resolved -> finalize):
var trace_text: String = hero.combat_component.frame_inspector.format_tick_trace_text(0)
# При отказе попадания проверяйте структурированный код (§67):
# if result.rejection_code == "ALREADY_HIT": ...
```

---

## 9. Команды воспроизводимой верификации (CLI)

```bash
# 1. Combat QA Suite (C01–C32: v5.1 Core + v5.1.1 Hardening + §3.1–3.7 World Time, Piecewise, Rotating Bounds, Dodge, Real Hybrid Animation)
Godot --resolution 1280x720 --path . res://game/scenes/combat_quality_lab.tscn -- --qa --quit-when-done

# 2. Gameplay GAS QA Suite (G01–G24)
Godot --headless --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 3. Hybrid Animation QA Suite (T01–T43, 52 проверки)
Godot --resolution 1280x720 --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 4. Full Showcase QA («Ниже звона», 35/35 модулей, 42 проверки)
Godot --resolution 1366x768 --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
