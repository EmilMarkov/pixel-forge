# Combat 2D API (`Pixel Forge v2.0`)

`addons/pixel_forge/combat/` provides a deterministic, swept-hitbox 2D combat engine layered cleanly on top of the Gameplay Ability System (`PFAbilitySystemComponent`), supporting **both Side-View and Top-Down 2D** games.

---

## 1. Architecture Overview

- **`PFCombatComponent`**: Central per-actor combat orchestrator managing attack instances, phased ticks (`begin -> collect -> resolve -> finalize`), windows, hitboxes, hurtboxes, defense, reactions, input buffer, and combos.
- **`projection_mode`**:
  - `0` (`Side-View`): uses horizontal `facing_sign`, side-view vertical knockback launch, and `front`/`back`/`top`/`bottom` relative hit classification.
  - `1` (`Top-Down`): uses full 2D `facing_direction`, rotates `PFHitboxDefinition` offsets & segments in 360° along `facing_direction`, orients attack lunges along `facing_direction`, classifies `front`/`back` strictly by 2D dot product, and applies flat ground-plane knockback!
- **Animation Binding**:
  ```gdscript
  combat.bind_layered_animator(layered_animator)
  ```
  Works seamlessly with `PFLayeredAnimator2D`, standard `AnimationPlayer`, `AnimatedSprite2D`, or animation-less actors (`PFCombatAnimationAdapter`).

---

## 2. Defining Attacks, Windows & Hitboxes

```gdscript
var atk := PFAttackDefinition.new()
atk.attack_id = "light_slash"
atk.animation_clip = "slash"
atk.startup_duration = 0.06
atk.active_duration = 0.12
atk.recovery_duration = 0.18
atk.attack_movement_velocity = Vector2(90.0, 0.0) # Auto-rotated along facing_direction in Top-Down!

var hb := PFHitboxDefinition.new()
hb.hitbox_id = "blade"
hb.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
hb.radius_px = 14.0
hb.local_offset = Vector2(18.0, 0.0)
hb.enable_swept_detection = true
atk.hitboxes = [hb]

combat.register_attack(atk, {"stamina": 12.0}, 0.25)
```

- **Time-driven & Animation-event-driven windows (`PFAttackWindow`)**: open/close hitboxes, grant temporary GAS tags (`state.hyper_armor`, `window.combo_cancel`), or apply lunge impulses.
- **Swept Hitboxes (`PFSweptHitbox2D`)**: continuous sub-stepped segment & capsule sweep against moving `PFHurtbox2D` snapshots (`PFHurtboxSnapshot`) so fast strikes never tunnel through targets.
- **Socket-bound Hitboxes**: set `attachment_mode = SWEPT_SOCKET_PAIR` with `socket_start_name = "hand"` and `socket_end_name = "weapon_tip"` to pull exact per-frame socket positions from `PFLayeredAnimator2D`.

---

## 3. Defense, Poise & Hit Reactions

- **`PFDefenseController` + `PFDefenseProfile`**: Block (directional angle check + stamina drain + Guard Break), Parry timing window (triggers counter/riposte event), and Dodge i-frames.
- **`PFHitReactionController` + `PFHitReactionProfile`**:
  - Consumes GAS `poise` attribute with delayed regeneration.
  - Respects GAS `state.super_armor` and `state.hyper_armor` tags.
  - Prioritizes `DEATH > GUARD_BREAK > STAGGER > HEAVY_FLINCH > LIGHT_FLINCH`.
  - Automatically syncs `top_down_mode = (combat.projection_mode == 1)` for authentic flat 2D knockback.

---

## 4. Input Buffer, Combos & Projectiles

- `combat.submit_action("attack.light", dir)` buffers inputs across hitstop/recovery frames (`PFCombatInputBuffer`).
- `PFComboDefinition` + `PFComboController` branch light/heavy/air chains cleanly inside cancel windows.
- `PFProjectile2D` integrates with `PFCombatComponent` & `PFHitResolver` for unified team filtering, parry reflection, and damage profiles.
- Optional `PFCombatCoordinator2D` synchronizes phased combat ticks across multiple actors simultaneously for fair trade resolution.
