# Pixel Forge v4.0 (`addons/pixel_forge/`) — Полный справочник экосистемы (29/29)

`res://addons/pixel_forge/` — чистый универсальный плагин для 2D пиксельных игр в Godot 4 (**все 29 из 29 активных боевых модулей**, Этапы 1–5 завершены, без `demo/` внутри аддона).
Эталонный шоукейс: `res://game/scenes/main.tscn`; интерактивный стенд сравнения и отладки анимаций: `res://game/scenes/hybrid_animation_lab.tscn`.

---

## Hybrid Pixel Animation System (v3.0)

**Принцип:** заготовленная художественная анимация определяет силуэт, тайминг и характер, а процедурные системы (Contact IK, Foot Locking, адаптация таза, взгляд и вторичные движения) бережно подстраивают её под рельеф.

### Детерминированная сборка персонажа (без гонок `_process()`)
Подключайте все компоненты к единому **`PFAnimationController2D`** — он переводит их в `manual_pipeline_mode = true` и исполняет строгий 15-этапный конвейер:
1. `PFPixelSkeleton2D` (`enable_direct_smoothing = false`, `pelvis_adaptation_enabled = true`)
2. `PFPixelSkin2D` (`PROCEDURAL_GEOMETRY` / `SPRITE_PARTS` / `ANGLE_ATLAS` / `FULL_FRAME_OVERRIDE`, zero-readback Onion Skin, Temporal Stability)
3. `PFLayeredAnimator2D` (настоящий Crossfade со снимком прерываемой позы, Override + Additive слои, `animation_fps`: `8/12/16/20/24/30/60`, `flush_pending_events()` после финальной позы)
4. `PFFootStepper2D` (`HYBRID_CONTACT_LOCK`: фазы шага берутся из контактных окон клипа, стопа фиксируется на земле и движущихся платформах с проверкой досягаемости)
5. `PFHeadLook2D` + `PFProceduralRig2D` (инерция корпуса и взгляд)
6. `PFPoseLibrary.register_all_to(animator, style)` — 25 авторских клипов (`idle`, `walk`, `run`, `start_walk`, `start_run`, `stop`, `turn`, `crouch`, 5 фаз прыжка, `soft/heavy_landing`, `dash/recovery`, 3 фазы атаки + `strike`, `hurt`, `stagger`, `death`, `interaction`) + 4 аддитивных клипа в 3 стилях (`agile_tuner`, `heavy_watchman`, `balanced`).

### Процедурные существа (`PFMultiLegCreature2D`)
3 походки (`TRIPOD`, `TETRAPOD`, `WAVE`), проверка устойчивости (минимум опорных лап), гибкий позвоночник под рельеф и гибридные реакции (`trigger_alert_crouch`, `trigger_recoil`).

---

## Этап 4A — Визуальные эффекты и следы (v3.2)

### 3.1 Pixel VFX Studio (`addons/pixel_forge/effects/particles/`)
- **`PFVfxEmitter2D`** — пул-эмиттер без аллокаций в кадре (7 стилей: `PIXEL_SQUARE`, `VELOCITY_STREAK`, `STAR_FLASH`, `SMOKE_PUFF`, `FLAME_TONGUE`, `ARCANE_DIAMOND`, `RING_PULSE`), отскок от рельефа (`set_ground_sampler`), вихрь, 3-цветная рампа, Bayer-растворение, 8 встроенных пресетов `PFVfxPreset` (`hit_sparks`, `resonance_burst`, `arcane_sigil`, `torch_fire`, `chimney_smoke`, `footstep_dust`, `ember_dissolve`, `bell_shockwave`).
- **`PFShockwave2D`** — квантованная ударная волна с опциональным GPU-преломлением фона (`pf_shockwave.gdshader` + `BackBufferCopy`) и пулом параллельных резонансных колец (`trigger()`, `play_double_resonance()`).
- **`PFDissolveController`** — пиксельное растворение с горящей кромкой и направленным фронтом: нативно работает с `PFPixelSkin2D` (без потери selout/relight) и с любым `Sprite2D`/`CanvasItem` (`pf_pixel_dissolve.gdshader`), с синхронным выбросом пепла в `PFVfxEmitter2D`.
- **`PFVfxTimeline` + `PFVfxCue`** — композитор составных VFX с временной шкалой (`bell_climax_combo`, `boss_banish_combo`, `parry_spark_combo`), предпросмотром и скраббингом в инспекторе.

### 3.3 Advanced Trails 2D (`addons/pixel_forge/effects/trails/`)
- **`PFAfterimageEmitter2D`** — пиксельные afterimage-призраки с укрупнением пикселей (`1→3px`), 3-цветным градиентом и Bayer-растворением. Для `PFPixelSkin2D` использует zero-readback снимок силуэта, для `Sprite2D`/`AnimatedSprite2D` — пул штампов с `pf_pixel_trail.gdshader`.
- **`PFMotionTrail2D`** — Catmull-Rom шлейф по `Node2D` или сокету `PFPixelSkeleton2D` (`item_tip`, `hand_n`), квантованный на целую сетку пикселей, с 1px ярким ядром и пиксельным распадом хвоста.
- 5 встроенных пресетов `PFTrailPreset`: `jade_dash_ghost`, `crimson_blood_echo`, `golden_resonance_arc`, `shadow_blade_ribbon`, `comet_energy_tail`.

---

## Этап 4B — Живое окружение (v3.3)

### 4.1 Dynamic Weather System (`addons/pixel_forge/environment/weather/`)
- **`PFWeatherController2D`** (`PFWeatherPreset`: `clear_night`, `drizzle_mist`, `harbor_rain`, `thunderstorm`, `gentle_snow`, `blizzard`) — многослойные пиксельные осадки (дождь/снег), порывистый пространственный ветер (`get_wind_vector`), ветвящиеся пиксельные молнии с мягкой вспышкой, растущие лужи с кругами от капель (`puddle_zones`), автоматическое намокание `PFMaterialSprite2D`, связка ветра с `PFClothBanner2D`/`PFVerletChain2D` и плавные переходы `transition_to()`.

### 4.2 Interactive Foliage (`addons/pixel_forge/environment/foliage/`)
- **`PFFoliageField2D`** (`PFFoliagePreset`: `harbor_reeds`, `dark_forest_grass`, `autumn_meadow`, `courtyard_willow`) — пружинное отклонение травы, камыша и цветов от персонажей, бегущие волны ветра (синхронизированы с погодой) и осыпание лепестков при быстром проходе; корни жёстко сажаются на рельеф через `set_ground_sampler()`.
- **`PFWindSwayTree2D`** — процедурное дерево с многослойной кроной, дифференциальным покачиванием на ветру и осыпающейся листвой (`trigger_rustle()`).

### 4.3 Pixel Water Engine (`addons/pixel_forge/environment/water/`)
- **`PFWaterBody2D`** (`PFWaterPreset`: `harbor_canal`, `clear_mountain_pool`, `underground_cistern`, `mire_bog`) — 1D-симуляция волн мелкой воды (fixed-step `1/60s`), брызги, пена, круги на воде, подводные пузырьки, квантованное преломление и каустики (`pf_pixel_water.gdshader`) или режим `surface_overlay_only = true` поверх `PFReflectionSurface2D`.
- **`PFWaterfall2D`** — пиксельный водопад/водосток с бегущими полосами пены, кипящим туманом у подножия и подачей волн в связанный `PFWaterBody2D`.

### 4.4 Dynamic World Time (`addons/pixel_forge/environment/atmosphere/`)
- **`PFWorldClock2D`** (`PFWorldTimePreset`: `moonlit_bell_night`, `midnight_vigil`, `golden_dawn`, `clear_noon`, `crimson_dusk`) — 24-часовой цикл с градиентами неба, орбитой солнца/луны, автоматическим поворотом теней `PFDropShadow2D`, автовключением фонарей `PFLight2D` и эмиссии `PFMaterialSprite2D`, а также синхронизацией `PFLightEnvironment` и `PFVolumetricFog2D`.

---

## Этап 5A — Камера, параллакс, декали, разрушения и флюиды (v3.4)

- **Cinematic Camera 2D (`addons/pixel_forge/camera/`):** `PFCinematicCamera2D` (наследует `PFJuiceCamera2D`: зум, deadzone, многоцелевое кадрирование `set_framing_partner()`, кинематографический наезд `play_cinematic_pan()` с pixel letterbox) + `PFCameraZone2D` + 4 пресета `PFCinematicCameraPreset`.
- **Advanced Parallax (`addons/pixel_forge/camera/`):** `PFParallaxRig2D` + `PFParallaxLayer2D` (глубина `depth_factor`, автоматическая воздушная перспектива `aerial_haze_color`, автодрейф облаков/дымки и `pixel_snap`).
- **Dynamic Decals (`addons/pixel_forge/effects/distortion/`):** `PFDecalManager2D` (кольцевой пул следов ног, трещин, ожогов, щепы и рун со ступенчатым пиксельным затуханием) + `PFFootprintEmitter2D` (авто-отпечатки по шагам с учётом влажности `PFWeatherController2D`).
- **Destruction 2D (`addons/pixel_forge/effects/particles/`):** `PFDestructible2D` (нарезка реальной текстуры пропса на физические пиксельные осколки с гравитацией, отскоком от рельефа `set_ground_sampler()`, трещинами при уроне и декалью обломков).
- **Pixel Fluid Simulation (`addons/pixel_forge/effects/distortion/`):** `PFGridFluid2D` (2D Stable Fluids с проекцией несжимаемости, вихрями от проходящих персонажей и 3-ступенчатым Bayer-рендером; пресеты `incense_smoke`, `arcane_jade_mist`, `boiler_steam`, `crimson_miasma`).

---

## Этап 5B — Smart TileMap, Pixel UI, Spatial Audio и Sprite Generator (v4.0 — 29/29!)

- **Smart TileMap (`addons/pixel_forge/environment/tilemap/`):** `PFSmartTileDecorator` (автоматическая детализация `TileMapLayer` и процедурного рельефа `set_terrain_sampler()`: мох по кромкам, трещины, галька, заклёпки, потёки; пресеты `harbor_masonry`, `cathedral_ruins`, `mossy_cavern`, `wooden_docks`).
- **Pixel UI Engine (`addons/pixel_forge/ui/`):** `PFAnimatedButton` (пружинный пиксельный отклик, 1px рамки, `ui_sound_requested`), `PFTypewriterLabel` (печатная машинка с паузами на пунктуации и эффектами `WAVE` / `SHAKE` / `RESONANCE_SHIMMER`), `PFUiPanelTransition` (квантованные переходы панелей), пресеты `PFUiPreset`.
- **Spatial Audio 2D (`addons/pixel_forge/audio/`):** `PFAcousticZone2D` (автоматическая шина `PF_Spatial` с `AudioEffectReverb` и `AudioEffectLowPassFilter`; пресеты `cathedral_reverb`, `open_harbor`, `stone_corridor`, `underwater_muffled`) + `PFOccludedAudio2D` (дистанция, панорама и окклюзия звука за препятствиями через `Physics2D` или `occlusion_walls`).
- **Sprite Generator (`addons/pixel_forge/tools/`):** `PFSpriteMaskTool` (генерация 1px масок контура `generate_outline_mask`, силуэтов `generate_flash_silhouette`, `generate_palette_swap`, сохраняющих контраст вариаций `generate_color_variation`, тайловых дизер-паттернов `generate_dither_pattern` и экспорт PNG на диск).

### Проверка и QA

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --quit --path .
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_v3_shots --quit-when-done
```
