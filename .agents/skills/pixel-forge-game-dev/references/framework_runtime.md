# Pixel Forge v2.0 Runtime Modules Reference

All 33 runtime modules live in `res://addons/pixel_forge/` and are cataloged in `PFRegistry`.

## Core (`addons/pixel_forge/core/`)
- `PFGrid`: `apply_nearest()`, `snap_vec2()`, `snap_float()`, framerate-independent `damp_float()` / `damp_vec2()`.
- `PFShaderUtil`: cached shader/material factory.
- `PFRegistry`: runtime module discovery & metadata.

## Animation & Top-Down (`animation/sprite_animator/`, `topdown/`)
- `PFSpriteClip`, `PFLayeredAnimator2D`: pure frame-by-frame multi-layer sprite animation (`SIDE_FLIP_H`, `FOUR_DIR`, `EIGHT_DIR`), direct `load_from_strip_json()`, frame events, directional sockets, clip hitboxes, onion-skin debug.
- `PFTopDownController2D`, `PFYSortAnchor2D`, `PFOverheadCanopy2D`: complete Top-Down 2D / 3/4 gameplay kit.

## Gameplay Ability System (`gameplay/`)
- `PFAbilitySystemComponent` (auto-discovers `PFLayeredAnimator2D` -> `PFSpriteAnimationAdapter` or `AnimationPlayer`).
- Attributes (`health`, `stamina`, `mana`, `poise`, `shield`), hierarchical Gameplay Tags (`state.*`, `ability.*`, `team.*`), Gameplay Effects (instant/duration/periodic/stacking), Cooldowns, Gameplay Cues, Targeting Queries, and deterministic save snapshots.

## Combat System (`combat/`)
- `PFCombatComponent` (`projection_mode`: Side-View or Top-Down), `PFAttackDefinition`, `PFAttackWindow`, `PFHitboxDefinition`, `PFHitbox2D`, `PFSweptHitbox2D`, `PFHurtbox2D`, `PFDefenseController` (Block/Parry/Dodge/Guard Break), `PFHitReactionController` (Poise/Stagger/Super Armor/2D Knockback), `PFComboController`, `PFCombatInputBuffer`, `PFProjectile2D`, `PFCombatCoordinator2D`.

## Environment, Atmosphere & Prop Physics (`environment/`, `lighting/`, `camera/`)
- **Lighting & Shadows:** `PFLight2D`, `PFLightSystem`, `PFMaterialSprite2D` (normal maps + rim light), `PFShadowCaster2D`.
- **Reflections & Water:** `PFReflectionSurface2D`, `PFWaterBody2D` (Side-View 1D spring waves & Top-Down 2D wading wake rings), `PFDripSplash2D`.
- **Atmosphere & Weather:** `PFWorldClock2D`, `PFWeatherController2D` (rain/snow/fog/wetness), `PFVolumetricLight2D`, `PFPostProcessLayer`, `PFParallaxController2D`.
- **Tiles & Prop Physics:** `PFSmartTileDecorator` (Side-View & Top-Down), `PFClothBanner2D` / `PFClothCurtain2D` (Verlet banners/curtains), `PFVerletChain2D` (hanging chains/cables/ropes).
- **Camera:** `PFJuiceCamera2D`, `PFCinematicCamera2D` (deadzone, 2D look-ahead, boss partner framing, pixel letterbox, `PFCameraZone2D`).

## Effects, Game Feel, UI & Audio (`effects/`, `game_feel/`, `ui/`, `audio/`)
- **VFX & Particles:** `PFVfxEmitter2D`, `PFShockwave2D`, `PFDissolveController`, `PFVfxTimeline` (`play` & `play_directed`), `PFDestructible2D` (Side-View gravity & Top-Down 2.5D Z-arc bounce).
- **Trails & Decals:** `PFAfterimageEmitter2D` (works with `PFLayeredAnimator2D`/`Sprite2D`/`AnimatedSprite2D`), `PFMotionTrail2D` (socket-bound ribbons), `PFDecalManager2D`, `PFFootprintEmitter2D` (Side-View & Top-Down 2D).
- **Juice, UI & Audio:** `PFJuiceManager` (real-time hitstop, slowmo, pixel screen shake, hit flash, recoil, scale punch), `PFAnimatedButton`, `PFTypewriterLabel`, `PFUiPanelTransition`, `PFAudioManager`.
