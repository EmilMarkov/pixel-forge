# Pixel Forge v2.0 (`addons/pixel_forge/`) — Справочник по модульной экосистеме

`res://addons/pixel_forge/` — чистый, универсальный плагин для 2D пиксельных игр в Godot 4 (14 активных боевых модулей, без встроенных демо-сцен внутри аддона).
Единый эталонный проект-шоукейс, использующий все 14 систем органично: `res://game/scenes/main.tscn` (**«Ниже звона: Испытание колоколов»**, `480×270`).

---

## Флагман v2.0 — 2.0 Pixel Skinning System (`addons/pixel_forge/animation/skinning/`)

Вместо угловатых прямоугольных заготовок или смещённых mixel-спрайтов используйте полноценный скелетный пиксельный скиннинг:
- **`PFRigProfile`** — анатомические пропорции (ноги, руки, торс, 3–4-тоновые рампы материалов, тип головы, плаща и оружия). Встроенные профили: `bell_tuner`, `cathedral_watchman`, `hollow_wanderer`, `iron_sentinel` (плюс поддержка кастомных `custom_head_fwd/up/down` и `custom_weapon_tex`).
- **`PFPixelPose` & `PFPixelPoseClip`** — непрерывные float-позы с послойными масками (`MASK_LOWER`, `MASK_UPPER`, `MASK_HEAD`, `MASK_ARMS`, `MASK_ITEM`, `MASK_CLOTH`, `MASK_ALL`), встроенными позами (`preset_idle`, 4-тактный `preset_run`, `preset_air`, `preset_dash`, 4-фазный `preset_attack` с дугой смаза) и точными интервальными событиями (`collect_events`).
- **`PFPixelSkeleton2D`** — реальный 2D-скелет с FK + аналитической 2-костной IK ног, плавным экспоненциальным смешиванием поз, 4-звенной физикой полы плаща, инерцией волос и приёмом внешних каналов от других модулей (`foot_ik`, `head_look`, `external_lean/squash/bob`).
- **`PFPixelSkin2D` + `pf_pixel_skin.gdshader`** — 1:1 `SubViewport` растеризатор, накладывающий на GPU:
  1. Чёткий альфа-порог (`>= 0.45`) без сглаживания краёв;
  2. Единую 1px селективную обводку (`selout`);
  3. Силуэтное переосвещение (`relight`: тёплый ключ, холодный контровой, тень снизу);
  4. Процедурные нормали силуэта для `PFLight2D`;
  5. Нативные `set_flash()`, `set_telegraph()` (красный/золотой телеграф атаки), `set_ghost()` и `onion_skin_enabled` без подмены шейдера!

### Боевая связка персонажа без mixel-искажений
Подключайте все анимационные модули напрямую к `PFPixelSkeleton2D` через `skeleton_path`:
- `PFLayeredAnimator2D` (`add_pose_layer("base", 0, MASK_ALL)` + `add_pose_layer("upper", 10, MASK_UPPER | MASK_ARMS | MASK_ITEM)`)
- `PFFootStepper2D` (`draw_standalone_legs = false`, `skeleton_path`, `set_ground_sampler(...)`)
- `PFHeadLook2D` (`skeleton_path`)
- `PFProceduralRig2D` (`skeleton_path`, полунеявные подшаговые пружины `<= 1/120 с`)
- `PFDropShadow2D` (`contact_oval`, масштабируется по `height_px`)

---

## Все 14 активных модулей

1. **1.1 Pixel Lighting Engine (`rendering/lighting/`)**: `PFLightEnvironment`, `PFLight2D` (4×4 Ordered Bayer дизеринг затухания без жёстких колец, мерцание, `bounce`), `PFNormalSprite2D`, `PFShadowCaster2D`.
2. **1.2 Pixel Reflection System (`rendering/reflections/`)**: `PFReflectionSurface2D` (`BackBufferCopy` отражения воды/зеркал с квантованными волнами).
3. **1.3 Atmospheric Engine 2D (`environment/atmosphere/`)**: `PFVolumetricFog2D`, `PFLightShaft2D`, `PFAtmosphere2D`.
4. **1.4 Pixel Post Processing (`rendering/post_processing/`)**: `PFPostProcessLayer` (Bloom, сплит-грейд, Bayer 4×4, LUT, виньетка, `grayscale_audit`).
5. **1.5 Pixel Material Studio (`rendering/materials/`)**: `PFMaterialSprite2D` (`forged_metal`, `stained_glass`, `wet_stone`, `aged_wood`, `glowing_rune`, 5 режимов `material_debug_view`).
6. **Pixel Shadow Engine (`rendering/shadows/`)**: `PFDropShadow2D`, `PFHeightShadow2D`.
7. **Pixel Perfect Renderer (`camera/`)**: `PFPixelViewport`, `PFPixelSnapper`.
8. **2.0 Pixel Skinning System (`animation/skinning/`)**: `PFPixelSkin2D`, `PFPixelSkeleton2D`, `PFPixelPose`, `PFPixelPoseClip`, `PFRigProfile`.
9. **2.1 Procedural Animation Engine (`animation/procedural/`)**: `PFProceduralRig2D`.
10. **2.2 Pixel IK System (`animation/inverse_kinematics/`)**: `PFFootStepper2D`, `PFHeadLook2D`, `PFMultiLegCreature2D`, `PFIKSolver2D`.
11. **2.3 Secondary Motion 2D (`animation/secondary_motion/`)**: `PFVerletChain2D` (fixed-step `1/60 с`, инициализация вдоль `gravity + wind`), `PFSecondaryAttach2D`.
12. **2.4 Advanced Sprite Animator (`animation/sprite_animator/` + `editor/`)**: `PFLayeredAnimator2D`, `PFSpriteClip`, `PFAnimationTimelineDock`.
13. **2.5 Dynamic Cloth 2D (`animation/cloth/`)**: `PFClothBanner2D`, `PFClothCurtain2D` (fixed-step `1/60 с`, `interactor_offset` по торсу).
14. **3.2 Game Juice Engine (`game_feel/`)**: `PFJuiceManager`, `PFJuiceCamera2D` (дробная инерция `PFGrid.damp_vec2` + `look_ahead_px` + pixel-snap).

---

## Проверка и QA

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --quit --path .
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . game/scenes/main.tscn -- --qa --quit-when-done
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_shots --quit-when-done
```
