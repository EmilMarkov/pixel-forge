# Pixel Forge v2.0 (`addons/pixel_forge/`)

**Pixel Forge** — модульная, производственная экосистема независимых плагинов для 2D пиксельных игр в **Godot 4**.
Внутри `addons/pixel_forge/` находится исключительно переносимый, универсальный код аддона (без демо-сцен и игровых ассетов).

---

## Активные модули v2.0 (14 из 29)

### 1. Графика, освещение, материалы и рендеринг
| Модуль | Ноды и шейдеры | Возможности |
|---|---|---|
| **1.1 Pixel Lighting Engine** | `PFLightEnvironment`, `PFLight2D`, `PFNormalSprite2D`, `PFShadowCaster2D`, `pf_pixel_lit.gdshader` | Цветные лампы с **4×4 Ordered Bayer** дизерингом (без жёстких полос), 6 режимов мерцания, отражённый свет (`bounce`), карты нормалей и глубины, чёткие пиксельные тени. |
| **1.2 Pixel Reflection System** | `PFReflectionSurface2D`, `pf_reflection.gdshader` | Живые `BackBufferCopy`-отражения воды, луж и зеркал с квантованными волнами и кромкой берега. |
| **1.3 Atmospheric Engine 2D** | `PFVolumetricFog2D`, `PFLightShaft2D`, `PFAtmosphere2D`, `pf_fog_2d.gdshader` | Квантованный 2D-туман, наклонные лучи света (God Rays), взвешенная пыль, воздушная перспектива. |
| **1.4 Pixel Post Processing** | `PFPostProcessLayer`, `pf_post_process.gdshader` | Пиксельный Bloom, сплит-грейд, Bayer 4×4 дизеринг, LUT-палитры, виньетка, Ч/Б аудит (`grayscale_audit`). |
| **1.5 Pixel Material Studio** | `PFMaterialSprite2D`, `pf_pixel_material.gdshader` | Металличность, шероховатость, влажность, витражное стекло, авто-эмиссия и 5 режимов отладки материалов. |
| **Pixel Shadow Engine** | `PFDropShadow2D`, `PFHeightShadow2D`, `pf_shadow_silhouette.gdshader` | Контактные овалы по высоте прыжка, отброшенные силуэты и 2px AO-швы. |
| **Pixel Perfect Renderer** | `PFPixelViewport`, `PFPixelSnapper` | Целочисленное масштабирование, `TEXTURE_FILTER_NEAREST` и подавление sub-pixel джиттера. |

### 2. Скиннинг, анимация персонажей и физика ткани
| Модуль | Ноды и ресурсы | Возможности |
|---|---|---|
| **2.0 Pixel Skinning System** | `PFPixelSkin2D`, `PFPixelSkeleton2D`, `PFPixelPose`, `PFPixelPoseClip`, `PFRigProfile`, `PFSkinPreset`, `pf_pixel_skin.gdshader` | Реальный скелетный пиксель-арт в 1:1 `SubViewport`: единая 1px селективная обводка (`selout`), силуэтное переосвещение (`relight`), 3-ракурсные ASCII-головы без mixel-искажений, процедурные нормали под `PFLight2D`, динамический 4-звенный плащ, серп-смаз атаки, встроенный hit-flash, телеграф атаки и Onion Skin. 4 профиля: `bell_tuner`, `cathedral_watchman`, `hollow_wanderer`, `iron_sentinel`. |
| **2.1 Procedural Animation Engine** | `PFProceduralRig2D`, `PFProceduralPreset` | Подшаговые полунеявные пружины (`<= 1/120 с`), squash & stretch, дыхание, инерция остановки, прямая подача в `PFPixelSkeleton2D` (`skeleton_path`) без mixel-поворота. |
| **2.2 Pixel IK System** | `PFFootStepper2D`, `PFHeadLook2D`, `PFMultiLegCreature2D`, `PFIKSolver2D` | 2-костная IK, адаптация ног к ступеням (с прямой связкой `skeleton_path`), поворот головы, многоногие существа с Эрмитовой походкой. |
| **2.3 Secondary Motion 2D** | `PFVerletChain2D`, `PFSecondaryAttach2D` | Физика Верле с фиксированным шагом `1/60 с` для шарфов, волос, цепей, верёвок и хвостов (инициализация вдоль результирующего вектора гравитации + ветра). |
| **2.4 Advanced Sprite Animator** | `PFLayeredAnimator2D`, `PFSpriteClip`, `PFAnimationTimelineDock` | Многослойные скелетные `PFPixelPoseClip` с масками (`MASK_LOWER`, `MASK_UPPER`, `MASK_ARMS`, `MASK_ITEM`) и спрайтовые `PFSpriteClip`, точные интервальные события, сокеты и Onion Skin. |
| **2.5 Dynamic Cloth 2D** | `PFClothBanner2D`, `PFClothCurtain2D` | 2D сетка ткани Верле с фиксированным шагом, взаимодействием по торсу персонажа (`interactor_offset`) и плавным затенением складок. |

### 3. Game Feel
| Модуль | Ноды | Возможности |
|---|---|---|
| **3.2 Game Juice Engine** | `PFJuiceManager`, `PFJuiceCamera2D`, `PFJuicePreset` | Камера с дробной экспоненциальной инерцией (`PFGrid.damp_vec2`) и упреждением (`look_ahead_px`), пиксельный Screen Shake, Hit Stop по реальному времени, нативный Hit Flash для `PFPixelSkin2D` без подмены шейдера, Recoil, Slow-Mo, Scale Punch, UI Pulse. |

---

## Ключевые архитектурные гарантии v2.0

1. **Пресеты не затирают кастомные свойства:** все ноды с пресетами применяют пресет немедленно в сеттере `preset_name` и защищены флагом `_preset_applied` в `_ready()`.
2. **Нулевые mixels и джиттер:** все модули анимации (`PFProceduralRig2D`, `PFFootStepper2D`, `PFHeadLook2D`, `PFLayeredAnimator2D`) умеют напрямую управлять `PFPixelSkeleton2D` через `skeleton_path`.
3. **Независимое подключение:** каждый из 14 модулей включается и отключается отдельно в доке **Pixel Forge Studio** с сохранением в `ProjectSettings`.
4. **Дорожная карта:** см. [ROADMAP.md](ROADMAP.md) (этапы 4–5: VFX Studio, Trails 2D, Weather, Foliage, Water Engine, World Time и др.).
