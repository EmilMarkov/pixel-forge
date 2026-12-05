# Gameplay Ability System (GAS) API (`Pixel Forge v2.0`)

`addons/pixel_forge/gameplay/` implements a clean, deterministic **Gameplay Ability System** for Godot 4 inspired by Unreal GAS — tailored for 2D Side-View and Top-Down pixel-art games.

---

## 1. Core Component: `PFAbilitySystemComponent`

Attach `PFAbilitySystemComponent` to any player, enemy, boss, or interactive actor.

### Subsystems Owned by ASC
1. **Attributes (`PFAttributeSet`):** `health`, `max_health`, `stamina`, `max_stamina`, `mana`, `max_mana`, `poise`, `max_poise`, `shield`, `move_speed`, `damage_power`, `stagger_resistance`, `knockback_resistance`, plus any custom game attributes. Supports base value + additive/multiplicative/override modifiers + automatic clamping.
2. **Hierarchical Gameplay Tags (`PFGameplayTagContainer`):** Ref-counted owned tags (`state.staggered`, `state.invulnerable`, `state.super_armor`, `team.player`, `team.enemy`, `ability.attack.light`) with dot-hierarchy matching (`state.staggered` matches `state`).
3. **Abilities (`PFGameplayAbility` & `PFAbilityInstance`):** Grant, validate (`can_activate_ability`), commit costs/cooldowns (`ON_ACTIVATION` or `EXPLICIT_TASK`), activate (`try_activate_ability`), cancel (`cancel_abilities_with_tags`), and cleanly release owned tags & animations on end/interrupt.
4. **Gameplay Effects (`PFGameplayEffect` & `PFEffectSpec`):** Instant damage/healing, finite-duration buffs/debuffs, periodic ticks (poison/burn/regen), infinite passive auras, and configurable stacking policies.
5. **Gameplay Cues (`PFGameplayCueManager` & `PFGameplayCue`):** Decoupled audiovisual feedback (sparks, shockwaves, camera shake, hitstop, SFX) triggered by tag (`cue.combat.hit`, `cue.ability.heal`) and safely disabled during headless QA.
6. **Targeting (`PFTargetingQuery2D`):** Fast 2D circle, cone, box, and line-of-sight queries with `TeamPolicy` (`ENEMIES_ONLY`, `ALLIES_ONLY`, `ANY`) and tag filtering.

---

## 2. Animation Integration (`PFSpriteAnimationAdapter`)

When `PFAbilitySystemComponent` initializes, it automatically discovers the actor's animation backend in order:
1. `PFLayeredAnimator2D` -> binds **`PFSpriteAnimationAdapter`** (`get_adapter_kind() == "sprite_animator"`).
2. `AnimationPlayer` -> binds **`PFAnimationPlayerAdapter`**.
3. Fallback -> no-op `PFAbilityAnimationAdapter` (abilities still execute cleanly in headless or animation-less actors!).

```gdscript
var asc := PFAbilitySystemComponent.new()
actor.add_child(asc)
# Automatically discovers sibling PFLayeredAnimator2D!
var ad: PFAbilityAnimationAdapter = asc.get_animation_adapter()
```

---

## 3. Common Usage Pattern

```gdscript
# 1. Setup team & starter attributes
asc.tags.add_tag("team.player")
asc.set_attribute_base_value("max_health", 100.0)
asc.set_attribute_base_value("health", 100.0)
asc.set_attribute_base_value("max_stamina", 100.0)
asc.set_attribute_base_value("stamina", 100.0)

# 2. Apply an instant damage or heal effect
var heal := PFGameplayEffect.new()
heal.effect_id = "potion_heal"
heal.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
heal.modifiers = [PFAttributeModifier.make("health", PFAttributeModifier.Op.ADD, 35.0)]
asc.apply_effect_to_self(heal)

# 3. Deterministic save/load snapshot
var snapshot: Dictionary = asc.serialize_state()
asc.deserialize_state(snapshot)
```
