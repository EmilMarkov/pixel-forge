# Pixel Forge — Дорожная карта экосистемы (5 этапов, 29 модулей)

`addons/pixel_forge/` — модульная экосистема независимых плагинов для 2D пиксельных игр в Godot 4 (без встроенных демо-сцен внутри аддона).
Единый игровой шоукейс всех активных систем расположен в корне проекта: `res://game/scenes/main.tscn` (**«Ниже звона: Испытание колоколов»**).

---

## Этап 1 — Фундамент и базовая отдача *(Реализовано и отрефакторено в v2.0)*

| № | Модуль | Каталог | Ключевые ноды и ресурсы | Статус |
|---|--------|---------|-------------------------|--------|
| 0 | **Pixel Forge Core & Studio** | `core/`, `editor/` | `PFGrid` (`damp_float`/`damp_vec2`), `PFPreset`, `PFSubPlugin`, `PFRegistry`, `PFShaderUtil`, `PFTextureUtil` (Bayer 4×4), `PFStudioDock`, `PFInspectorPlugin` | Активен |
| 1.1 | **Pixel Lighting Engine** | `rendering/lighting/` | `PFLight2D` (Bayer-dithered falloff), `PFLightEnvironment`, `PFNormalSprite2D`, `PFShadowCaster2D`, `PFLightPreset`, `pf_pixel_lit.gdshader` | Активен |
| 2.1 | **Procedural Animation Engine** | `animation/procedural/` | `PFProceduralRig2D` (sub-stepped пружины + `skeleton_path`), `PFProceduralPreset` | Активен |
| 3.2 | **Game Juice Engine** | `game_feel/` | `PFJuiceManager` (нативный flash для `PFPixelSkin2D`), `PFJuiceCamera2D` (дробная инерция + `look_ahead_px`), `PFJuicePreset` | Активен |

---

## Этап 2 — Рендеринг, материалы, тени и атмосфера *(Реализовано и отрефакторено в v2.0)*

| № | Модуль | Каталог | Ключевые ноды и шейдеры | Статус |
|---|--------|---------|-------------------------|--------|
| 1.2 | **Pixel Reflection System** | `rendering/reflections/` | `PFReflectionSurface2D`, `PFReflectionPreset`, `pf_reflection.gdshader` | Активен |
| 1.3 | **Atmospheric Engine 2D** | `environment/atmosphere/` | `PFAtmosphere2D`, `PFVolumetricFog2D`, `PFLightShaft2D`, `PFAtmospherePreset`, `pf_fog_2d.gdshader` | Активен |
| 1.4 | **Pixel Post Processing** | `rendering/post_processing/` | `PFPostProcessLayer`, `PFPostPreset`, `pf_post_process.gdshader` | Активен |
| 1.5 | **Pixel Material Studio** | `rendering/materials/` | `PFMaterialSprite2D`, `PFMaterialPreset`, `pf_pixel_material.gdshader` | Активен |
| Д1 | **Pixel Shadow Engine** | `rendering/shadows/` | `PFDropShadow2D`, `PFHeightShadow2D`, `PFShadowPreset`, `pf_shadow_silhouette.gdshader` | Активен |
| Д2 | **Pixel Perfect Renderer** | `camera/` | `PFPixelViewport`, `PFPixelSnapper`, `PFPixelPreset` | Активен |

---

## Этап 3 — Скиннинг, скелетная анимация и вторичная физика *(Реализовано в v2.0)*

| № | Модуль | Каталог | Ключевые ноды и ресурсы | Статус |
|---|--------|---------|-------------------------|--------|
| **2.0** | **Pixel Skinning System** | `animation/skinning/` | `PFPixelSkin2D`, `PFPixelSkeleton2D`, `PFPixelPose`, `PFPixelPoseClip`, `PFRigProfile`, `PFSkinPreset`, `pf_pixel_skin.gdshader` — 1:1 SubViewport, единый selout + relight, 3-ракурсные головы, динамический плащ, серп-смаз, телеграф, hit-flash, Onion Skin | **Активен (Флагман v2.0)** |
| 2.2 | **Pixel IK System** | `animation/inverse_kinematics/` | `PFIKSolver2D`, `PFFootStepper2D` (`skeleton_path`), `PFHeadLook2D` (`skeleton_path`), `PFMultiLegCreature2D`, `PFIKPreset` | Активен |
| 2.3 | **Secondary Motion 2D** | `animation/secondary_motion/` | `PFVerletChain2D` (fixed-step `1/60s`), `PFSecondaryAttach2D`, `PFSecondaryPreset` | Активен |
| 2.4 | **Advanced Sprite Animator** | `animation/sprite_animator/`, `editor/` | `PFLayeredAnimator2D` (слои `PFPixelPoseClip` + `PFSpriteClip`, интервальные события, сокеты), `PFSpriteClip`, `PFAnimationTimelineDock` | Активен |
| 2.5 | **Dynamic Cloth 2D** | `animation/cloth/` | `PFClothBanner2D` (fixed-step `1/60s`, мягкое взаимодействие по торсу), `PFClothCurtain2D`, `PFClothPreset` | Активен |

---

## Этап 4 — Визуальные эффекты и живое окружение *(Реализовано в v3.2–3.3)*

| № | Модуль | Каталог | Ключевые ноды и шейдеры | Статус |
|---|--------|---------|-------------------------|--------|
| 3.1 | **Pixel VFX Studio** | `effects/particles/` | `PFVfxEmitter2D` (7 стилей + отскок + Bayer), `PFShockwave2D` (`pf_shockwave.gdshader` + преломление), `PFDissolveController` (`pf_pixel_dissolve.gdshader` + нативный `PFPixelSkin2D`), `PFVfxTimeline`, `PFVfxCue`, `PFVfxPreset` | **Активен (v3.2)** |
| 3.3 | **Advanced Trails 2D** | `effects/trails/` | `PFAfterimageEmitter2D` (zero-readback для `PFPixelSkin2D` + пул для `Sprite2D`), `PFMotionTrail2D` (дуговая интерполяция по плечу + Catmull-Rom), `PFTrailPreset`, `pf_pixel_trail.gdshader` | **Активен (v3.2)** |
| 4.1 | **Dynamic Weather System** | `environment/weather/` | `PFWeatherController2D` (дождь, снег, ветер, ветвящиеся молнии, лужи с кругами, намокание `PFMaterialSprite2D`, плавные переходы), `PFWeatherPreset` | **Активен (v3.3)** |
| 4.2 | **Interactive Foliage** | `environment/foliage/` | `PFFoliageField2D` (пружинное отклонение травы/цветов, бегущие волны ветра, лепестки), `PFWindSwayTree2D` (качающаяся крона + осыпающиеся листья), `PFFoliagePreset` | **Активен (v3.3)** |
| 4.3 | **Pixel Water Engine** | `environment/water/` | `PFWaterBody2D` (1D симуляция волн, брызги, пена, круги, пузырьки, `pf_pixel_water.gdshader`), `PFWaterfall2D`, `PFWaterPreset` | **Активен (v3.3)** |
| 4.4 | **Dynamic World Time** | `environment/atmosphere/` | `PFWorldClock2D` (24ч цикл, градиенты неба, солнце/луна, поворот теней `PFDropShadow2D`, автовключение фонарей `PFLight2D`), `PFWorldTimePreset` | **Активен (v3.3)** |

---

## Этап 5 — Продакшн-инструменты, камера, мир и звук *(Полностью реализовано в v3.4–4.0 — 29/29 модулей!)*

| № | Модуль | Каталог | Ключевые ноды и пресеты | Статус |
|---|--------|---------|-------------------------|--------|
| Д4 | **Cinematic Camera 2D** | `camera/` | `PFCinematicCamera2D` (наследует `PFJuiceCamera2D`: плавный зум, deadzone, многоцелевой фокус, letterbox), `PFCameraZone2D`, `PFCinematicCameraPreset` | **Активен (v3.4)** |
| Д5 | **Advanced Parallax** | `camera/` | `PFParallaxRig2D`, `PFParallaxLayer2D` (псевдоглубина `depth_factor`, воздушная перспектива, автодрейф, pixel-snap), `PFParallaxPreset` | **Активен (v3.4)** |
| Д6 | **Dynamic Decals** | `effects/distortion/` | `PFDecalManager2D` (кольцевой пул следов, трещин, ожогов, рун, щепы), `PFFootprintEmitter2D` (связка с влажностью погоды), `PFDecalPreset` | **Активен (v3.4)** |
| Д7 | **Destruction 2D** | `effects/particles/` | `PFDestructible2D` (нарезка реальной текстуры на физические осколки с отскоком и декалью), `PFDestructionPreset` | **Активен (v3.4)** |
| Д8 | **Smart TileMap** | `environment/tilemap/` | `PFSmartTileDecorator` (автодетализация `TileMapLayer` и процедурного рельефа: мох, трещины, галька, заклёпки, потёки), `PFSmartTilePreset` | **Активен (v4.0)** |
| Д9 | **Pixel Fluid Simulation** | `effects/distortion/` | `PFGridFluid2D` (2D Stable Fluids с вихрями, Bayer-квантованием и реакцией на персонажей), `PFFluidPreset` | **Активен (v3.4)** |
| Д10 | **Pixel UI Engine** | `ui/` | `PFAnimatedButton` (пружинные пиксельные кнопки), `PFTypewriterLabel` (печатная машинка + `WAVE`/`SHAKE`/`RESONANCE_SHIMMER`), `PFUiPanelTransition`, `PFUiPreset` | **Активен (v4.0)** |
| Д11 | **Spatial Audio 2D** | `audio/` | `PFAcousticZone2D` (шина `PF_Spatial`: реверберация + low-pass), `PFOccludedAudio2D` (дистанция + окклюзия за стенами), `PFAudioPreset` | **Активен (v4.0)** |
| Д12 | **Sprite Generator** | `tools/` | `PFSpriteMaskTool` (1px маски контура, hit-flash силуэты, emission, palette swap, цветовые вариации, дизер-паттерны, экспорт PNG), `PFSpriteGenPreset` | **Активен (v4.0)** |
