# Pixel Forge Runtime (`addons/pixel_forge/`)

**Pixel Forge v2.0** is a pure, lightweight runtime plugin for Godot 4 providing **33 independent 2D pixel-art systems** for both **Side-View** and **Top-Down 2D / 3/4** games. All legacy editor docks and skeletal character animation have been removed — character animation uses crisp **frame-by-frame sprites**, while Verlet cloth and chain/rope physics remain available for environment props.

## Module Catalog (`PFRegistry`)

| Category | Module ID | Key Nodes / Classes | Side-View & Top-Down Notes |
|---|---|---|---|
| **Core** | `pixel_perfect` | `PFGrid`, `PFPixelViewport` | Nearest filtering, integer pixel snapping, damped smoothing |
| **Animation** | `sprite_animator` | `PFLayeredAnimator2D`, `PFSpriteClip` | Multi-layer frame-by-frame (`SIDE_FLIP_H`, `FOUR_DIR`, `EIGHT_DIR`), direct `pixel_kit` JSON loader, events, sockets, hitboxes |
| **Top-Down** | `topdown_2d` | `PFTopDownController2D`, `PFYSortAnchor2D`, `PFOverheadCanopy2D` | 4/8-dir normalized movement, dash, elevation, Y-sort contact shadows, fading roofs/arches |
| **Gameplay** | `gameplay` | `PFAbilitySystemComponent`, `PFSpriteAnimationAdapter`, `PFGameplayEffect`, `PFGameplayCueManager`, `PFTargetingQuery2D` | Full GAS (Attributes, Tags, Effects, Cooldowns, Cues) natively bridged to `PFLayeredAnimator2D` |
| **Combat** | `combat` | `PFCombatComponent`, `PFHitbox2D`, `PFSweptHitbox2D`, `PFHurtbox2D`, `PFDefenseController`, `PFHitReactionController`, `PFProjectile2D` | `projection_mode`: Side-View horizontal mirror OR Top-Down 360° hitbox rotation, 2D lunges & flat knockback |
| **Lighting** | `lighting`, `materials`, `pixel_shadow`, `reflection` | `PFLight2D`, `PFLightSystem`, `PFMaterialSprite2D`, `PFShadowCaster2D`, `PFReflectionSurface2D` | Palette-friendly pixel lighting, 2.5D normal maps, shadows, water reflections |
| **Environment** | `atmosphere`, `weather`, `water_engine`, `world_time`, `parallax`, `foliage`, `smart_tilemap`, `fluid_sim` | `PFWeatherController2D`, `PFWaterBody2D`, `PFWorldClock2D`, `PFSmartTileDecorator`, `PFFoliage2D` | `PFWaterBody2D` & `PFSmartTileDecorator` support both Side-View and Top-Down `projection_mode` |
| **Environment Props** | `dynamic_cloth`, `secondary_motion` | `PFClothBanner2D`, `PFClothCurtain2D`, `PFVerletChain2D` | Verlet physics for hanging banners, curtains, ropes, chains & cables |
| **Effects** | `vfx_studio`, `trails_2d`, `decals`, `destruction`, `post_processing` | `PFVfxEmitter2D`, `PFVfxTimeline`, `PFDissolveController`, `PFAfterimageEmitter2D`, `PFMotionTrail2D`, `PFFootprintEmitter2D`, `PFDestructible2D` | `play_directed()` 360° VFX, 2.5D Z-arc top-down shards, 2D footprints, `PFLayeredAnimator2D` afterimages & trails |
| **Camera & Feel** | `game_juice`, `cinematic_cam` | `PFJuiceManager`, `PFJuiceCamera2D`, `PFCinematicCamera2D`, `PFCameraZone2D` | `look_ahead_2d` for Top-Down X+Y look-ahead, hitstop, pixel shake, hit-flash, letterbox |
| **UI & Audio** | `pixel_ui`, `spatial_audio`, `sprite_gen` | `PFAnimatedButton`, `PFTypewriterLabel`, `PFAudioManager` | Pixel HUD widgets and spatial audio pooling |

See [docs/FRAMEWORK_API.md](../../docs/FRAMEWORK_API.md) for detailed usage examples.
