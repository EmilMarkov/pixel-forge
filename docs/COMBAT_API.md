# Pixel Forge v5.1 — Advanced Combat Framework 2D API & Architecture Guide

> Модульный боевой фреймворк поверх **Pixel Forge Gameplay Foundation & Ability System (GAS v5.0.1)** и **Unified Hybrid Animation System (v4.2.1)** для Godot 4.x.

---

## 1. Архитектурная философия и границы ответственности

Pixel Forge Combat Framework 2D **не создаёт вторую систему атрибутов, тегов, кулдаунов или анимаций**:

| Слой | Авторитетный владелец | Ответственность |
|---|---|---|
| **GAS (`addons/pixel_forge/gameplay/`)** | `PFAbilitySystemComponent` | `Health`, `Stamina`, `Mana`, `Poise`, `Shield`, Gameplay Tags (`state.*`, `damage.*`, `team.*`), Cooldowns, Costs, Commit/Refund, Gameplay Effects, Events, Cues |
| **Combat Framework (`addons/pixel_forge/combat/`)** | `PFCombatComponent` + `PFHitResolver` | Фазы атак (`Startup -> Active -> Recovery`), окна (`Hitbox`, `Combo`, `Cancel`, `Parry`, `Armor`), Discrete & Adaptive Swept Hitboxes, региональные Hurtboxes, Hit Registry, защита (`Block`/`Parry`/`Dodge`/`Guard Break`), Poise/Hit Reactions, Combo Graph, Input Buffer, Projectiles/Hitscan/Beam/Area |
| **Animation System (`addons/pixel_forge/animation/`)** | `PFAnimationController2D` / `AnimationPlayer` / `AnimatedSprite2D` / `PFMultiLegCreature2D` | Логическая поза (`get_logical_socket_world`), визуальные сокеты (`get_visual_socket_world`), решённые пост-IK координаты конечностей, события клипов |
| **Physics (`PhysicsServer2D`)** | `PhysicsDirectSpaceState2D` | Прямые синхронные запросы `intersect_shape` / `intersect_ray` (без отложенных сигналов `Area2D.area_entered`!) |
| **Movement (`PFCombatMovementAdapter`)** | Узкий адаптер к контроллеру движения | Запросы импульсов (`knockback`, `lunge`) с владением по `owner_id`, приоритетами и поддержкой будущего **Advanced Character Controller v5.2** |

---

## 2. Основные классы и модули (`addons/pixel_forge/combat/`)

- **Core (`core/`):** `PFCombatComponent`, `PFCombatContext`, `PFCombatTime` (локальные домены времени `PRESENTATION_ONLY` / `ACTOR_COMBAT_FREEZE` / `GAMEPLAY_LOCAL_FREEZE` — никогда не трогает глобальный `Engine.time_scale`!).
- **Attacks (`attacks/`):** `PFAttackDefinition` (неизменяемый `Resource`), `PFAttackInstance` (изолированный runtime-экземпляр), `PFCombatAbility` (`extends PFGameplayAbility`), `PFAttackWindow` (`TIME_DRIVEN` / `ANIMATION_EVENT_DRIVEN` / `HYBRID_DRIVEN`).
- **Hitboxes & Hurtboxes (`hitboxes/`, `hurtboxes/`):** `PFHitboxDefinition`, `PFHitbox2D`, `PFSweptHitbox2D`, `PFHurtbox2D` (рекомендуемый физический слой hurtbox: **Layer 5 / bit 16**).
- **Detection & Resolution (`detection/`, `resolution/`):** `PFHitCandidate`, `PFHitRegistry`, `PFDamageProfile`, `PFHitRequest`, `PFHitResult`, `PFHitResolver`.
- **Defense & Reactions (`defense/`, `reactions/`):** `PFDefenseProfile`, `PFDefenseController`, `PFHitReactionProfile`, `PFHitReactionController`.
- **Input, Combos & Ranged (`input/`, `combos/`, `projectiles/`):** `PFCombatInputBuffer`, `PFComboDefinition`, `PFComboController`, `PFProjectile2D`, `PFRangedCombatAbility`.
- **Integration, Presets & Debug (`integration/`, `presets/`, `debug/`):** `PFCombatAnimationAdapter`, `PFCombatMovementAdapter`, `PFCombatPresentationProfile`, `PFStandardCombatLibrary`, `PFCombatFrameInspector`, `PFCombatDebugDraw2D`, `PFCombatDebugger`.
- **Editor Tool (`addons/pixel_forge/editor/pf_combat_editor_dock.gd`):** нижняя панель **`PF Combat`** (Combat Timeline Editor с Onion Skin и Undo/Redo без игровых побочных эффектов, Hurtbox Editor, Combo Validator).

---

## 3. Геометрическая точность Swept Hitboxes и честные ограничения (§20, §88, §118)

`PFSweptHitbox2D` использует **адаптивную аппроксимацию непрерывного sweep последовательностью капсул**:
1. **Вырезание активного подинтервала `[sub_t0, sub_t1]`**: траектория оружия интерполируется строго внутри активного окна — участки `Startup` и `Recovery` не порождают ложных попаданий.
2. **Учёт линейного и углового движения (SLERP направления + LERP длины)**: число промежуточных сэмплов рассчитывается адаптивно по линейному смещению, длине дуги `L * Δθ` и сагитте хорды `L * (1 - cos(Δθ / 2N)) <= max_geometric_error_px`.
3. **Broad-Phase AABB Pre-Filter**: если широкий AABB всей траектории пуст, все узкие `intersect_shape` запросы пропускаются (`broad_skipped = true`).
4. **Защита от разрывов**:
   - Скачок дальше `teleport_guard_distance_px` -> `accuracy = "teleport_guard_current_only"` (проверяется только текущая поза, 0 ложных попаданий по траектории телепорта).
   - Мгновенный разворот `facing_flipped` -> `accuracy = "facing_flip_current_only"`.
   - Скачок художественного кадра `frame_swapped` -> `accuracy = "swept_adaptive_frame_bridged"`.
5. **Ограничение бюджета (`max_sweep_substeps`)**: при превышении лимита радиус капсулы консервативно расширяется, а `PFHitResult.geometry_accuracy` честно фиксирует `"swept_capped_conservative"` и расчётную погрешность `estimated_geom_error_px`.

**Честные ограничения:**
- Алгоритм является **адаптивной капсульной аппроксимацией** sweep, а не точным аналитическим continuous collision detection (CCD) произвольных вогнутых полигонов.
- При экстремальной скорости цели + оружия в противоположных направлениях, превышающей `max_sweep_substeps`, точность ограничивается консервативным расширением радиуса.
- Разделение **Logical Pose** vs **Visual Pose**: Hitbox всегда читает логическую позу (`LOGICAL_POSE`) или явно выбранный автором трек (`ART_AUTHORED_TRACK`) / решённую IK-конечность (`PROCEDURAL_SOLVED_IK`). Декоративная пиксельная квантизация, Angle Atlas и вторичное движение не влияют на попадания.

---

## 4. Готовность к v5.2 Advanced Character Controller 2D (§63)

`PFCombatMovementAdapter` намеренно реализует узкий контракт без встраивания полного платформенного контроллера:
- `request_attack_lunge(owner_id, vel, duration, priority)`
- `request_knockback(owner_id, vel, duration, decel, resistance, priority)`
- `clear_owner(owner_id)` (при отмене/прерывании старая реакция никогда не сбрасывает импульс новой!)
- `is_airborne()` / `is_grounded()` (через тег `state.airborne` или `CharacterBody2D.is_on_floor()`).

Любой будущий контроллер v5.2 подключается одним адаптером без изменения `PFCombatComponent` и `PFHitResolver`.

---

## 5. Десять минимальных рабочих примеров GDScript (§117)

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

### Пример 2. Swept Hitbox с сокетами оружия (`item_root -> item_tip`)

```gdscript
var swept_hb := PFHitboxDefinition.make_swept_weapon(
	"tuning_fork_sweep", "item_root", "item_tip", 7.5, "hitbox_main"
)
swept_hb.geometry_source_policy = PFHitboxDefinition.GeometrySourcePolicy.LOGICAL_POSE
swept_hb.max_geometric_error_px = 1.5
swept_hb.max_sweep_substeps = 12
swept_hb.teleport_guard_distance_px = 160.0
```

### Пример 3. Региональные Hurtboxes (голова 1.5×, торс 1.0×, броня 0.4×)

```gdscript
var head_hb := PFHurtbox2D.new()
head_hb.hurtbox_id = "head"
head_hb.body_region = "body.head"
head_hb.collision_layer = 16
head_hb.hurtbox_priority = 20
head_hb.damage_multiplier = 1.5
head_hb.poise_multiplier = 1.5
head_hb.is_weakpoint = true

var armor_hb := PFHurtbox2D.new()
armor_hb.hurtbox_id = "shoulder_plate"
armor_hb.body_region = "body.armor"
armor_hb.collision_layer = 16
armor_hb.hurtbox_priority = 15
armor_hb.damage_multiplier = 0.4
armor_hb.is_armored = true
armor_hb.surface_material = "metal"
```

### Пример 4. Многокомпонентный урон с бронёй, пробитием, сопротивлением и критом

```gdscript
var dp := PFDamageProfile.make("fire_blade", 30.0, "damage.physical.slash", 18.0, 20.0, 95.0)
dp.source_scaling_attribute = "attack_power"
dp.source_scaling_factor = 0.5
dp.armor_model = PFDamageProfile.ArmorModel.ARMOR_CURVE
dp.armor_curve_k = 50.0
dp.armor_penetration_percent = 0.35
dp.critical_policy = PFDamageProfile.CriticalPolicy.USE_SOURCE_ATTRIBUTE
dp.extra_damage_components = [{
	"damage_type": "damage.fire",
	"base_damage": 15.0,
	"resistance_attribute": "fire_res",
}]
```

### Пример 5. Блок (2D-угол для side-view и top-down), Парирование и Уклонение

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

### Пример 6. Ветвящееся комбо с Hit-Confirm и буфером ввода

```gdscript
var combo := PFComboDefinition.new()
combo.combo_id = "mira_combo"
combo.combo_reset_timeout_sec = 0.70
combo.add_entry("attack.light", "mira_light_1", "l1")
combo.add_entry("attack.heavy", "mira_heavy_strike", "heavy")
combo.add_transition("l1", "attack.light", "mira_light_2", "l2", PFComboDefinition.HitConfirmRequirement.ANY, true)
combo.add_transition("l1", "attack.heavy", "mira_heavy_strike", "heavy", PFComboDefinition.HitConfirmRequirement.ANY, true)
combo.add_transition("l2", "attack.light", "mira_light_3", "l3", PFComboDefinition.HitConfirmRequirement.ON_HIT, true)
combat_component.set_combo_definition(combo)

# Во время Startup/Active можно нажать заранее — буфер сохранит команду и потребит строго 1 раз:
combat_component.submit_action("attack.light", Vector2.RIGHT)
```

### Пример 7. Hit Reactions, Poise, Super Armor и Hyper Armor

```gdscript
# Загружаем стандартную лестницу реакций (Death > Guard Break > Stagger > Heavy Flinch > Light Flinch)
combat_component.hit_reaction_profiles = PFStandardCombatLibrary.make_standard_hit_reactions()
combat_component.reaction_controller.profiles = combat_component.hit_reaction_profiles

# Окно Hyper Armor на время тяжёлого замаха (сопротивляется даже Stagger, но не Death / breaks_hyper_armor!):
var armor_win := PFAttackWindow.make("hyper_armor", PFAttackWindow.WindowType.ARMOR, 0.18, 0.52)
armor_win.granted_tags = PackedStringArray(["state.hyper_armor"])
```

### Пример 8. Независимый снаряд (`PFProjectile2D`) и `PFRangedCombatAbility`

```gdscript
var ranged := PFRangedCombatAbility.new()
ranged.ability_id = "resonance_bolt"
ranged.ranged_mode = PFRangedCombatAbility.RangedMode.PROJECTILE
ranged.release_delay_sec = 0.22 # Отмена до 0.22с гарантированно НЕ создаст снаряд!
ranged.projectile_speed_px = 260.0
ranged.projectile_pierce_count = 1
ranged.projectile_bound_to_ability = false # Переживает завершение способности и удаление источника!
ranged.damage_profile = PFDamageProfile.make("dmg_bolt", 16.0, "damage.arcane", 10.0, 14.0, 80.0)
ability_system.grant_ability(ranged)
ability_system.try_activate_ability("resonance_bolt")
```

### Пример 9. Боевая атака процедурного многоногого существа (`PFMultiLegCreature2D`)

```gdscript
# Атака использует фактические решённые пост-IK координаты конечности существа!
PFStandardCombatLibrary.install_spider_combat_kit(spider_combat)
spider_combat.try_start_attack("spider_limb_strike")
```

### Пример 10. Включение визуальной отладки и Frame Inspector

```gdscript
# В сцене добавьте PFCombatDebugDraw2D и PFCombatDebugger:
combat_debugger.bind_debug_draw(combat_debug_draw)
combat_debugger.set_target_combat(hero.combat_component)

# Локальный декоративный Hit Stop (не влияет на логику и тайминг при Cues OFF):
hero.combat_component.combat_time.trigger_hitstop(
	0.045, PFCombatTime.FreezePolicy.PRESENTATION_ONLY, 1.0, hit_id
)
```

---

## 6. Команды воспроизводимой верификации (CLI)

```bash
# 1. Combat QA Suite (C01–C15: Lifecycle, Physics, Analytical Swept, Multi-Hz, Cues ON==OFF, Stress, Scalability)
Godot --resolution 1366x768 --path . res://game/scenes/combat_quality_lab.tscn -- --qa --quit-when-done

# 2. Gameplay GAS QA Suite (G01–G24, включая 5 фиксов v5.1 §4)
Godot --path . res://game/scenes/gameplay_systems_lab.tscn -- --qa --quit-when-done

# 3. Hybrid Animation QA Suite (T01–T43, 52 проверки)
Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --quit-when-done

# 4. Full Showcase QA («Ниже звона», 35/35 модулей, 42 проверки)
Godot --path . res://game/scenes/main.tscn -- --qa --quit-when-done
```
