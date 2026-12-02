# Pixel Forge v2 & «Ниже звона: Испытание колоколов»

Чистый самостоятельный репозиторий экосистемы **`addons/pixel_forge/`** (14 активных боевых модулей для 2D пиксельных игр на Godot 4), обновлённого навыка **`.agents/skills/godot-industrial-pixel-2d/`** и лаконичного 2-комнатного игрового шоукейса **`game/`** в визуальном стиле **«Ниже звона»** (`480×270`, integer scaling, `TEXTURE_FILTER_NEAREST`).

> `addons/pixel_forge/` не содержит демо-сцен и мусора — только универсальный переносимый код плагина, готовый к подключению в любой проект Godot 4.

---

## Структура репозитория

- `addons/pixel_forge/` — модульная экосистема независимых плагинов (14 активных модулей, 15 запланировано на этапах 4–5):
  - **1.1 Pixel Lighting Engine** (`PFLightEnvironment`, `PFLight2D` с Ordered Bayer 4×4 дизерингом, `PFNormalSprite2D`, `PFShadowCaster2D`)
  - **1.2 Pixel Reflection System** (`PFReflectionSurface2D`, `pf_reflection.gdshader`)
  - **1.3 Atmospheric Engine 2D** (`PFVolumetricFog2D`, `PFLightShaft2D`, `PFAtmosphere2D`)
  - **1.4 Pixel Post Processing** (`PFPostProcessLayer`, `pf_post_process.gdshader`)
  - **1.5 Pixel Material Studio** (`PFMaterialSprite2D`, `pf_pixel_material.gdshader`)
  - **Pixel Shadow System** (`PFDropShadow2D`, `PFHeightShadow2D`)
  - **Pixel Perfect Renderer** (`PFPixelViewport`, `PFPixelSnapper`)
  - **2.0 Pixel Skinning System** *(флагман v2.0)* — `PFPixelSkin2D`, `PFPixelSkeleton2D`, `PFPixelPose`, `PFPixelPoseClip`, `PFRigProfile`, `PFSkinPreset`, `pf_pixel_skin.gdshader` (1:1 SubViewport, единый 1px selout, relight, 3-ракурсные пиксельные головы, встроенный hit-flash, телеграф атаки, динамический плащ, серп-смаз и Onion Skin)
  - **2.1 Procedural Animation Engine** (`PFProceduralRig2D` с подшаговым полунеявным интегрированием и прямой связкой со скелетом)
  - **2.2 Pixel IK System** (`PFFootStepper2D`, `PFHeadLook2D`, `PFMultiLegCreature2D`, `PFIKSolver2D`)
  - **2.3 Secondary Motion 2D** (`PFVerletChain2D`, `PFSecondaryAttach2D`)
  - **2.4 Advanced Sprite Animator** (`PFLayeredAnimator2D` с послойными `PFPixelPoseClip` + `PFSpriteClip`, событиями, сокетами и `PFAnimationTimelineDock`)
  - **2.5 Dynamic Cloth 2D** (`PFClothBanner2D`, `PFClothCurtain2D`)
  - **3.2 Game Juice Engine** (`PFJuiceManager`, `PFJuiceCamera2D` с дробной инерцией и look-ahead)
- `game/` — единый игровой проект-шоукейс **«Ниже звона: Испытание колоколов»**:
  - Комната 1: **«Колокольный причал»** (`720×270`) — ночная набережная, мокрая брусчатка, отражения в канале, знамёна, цепь крана, резонансный колокол и подъёмные ворота.
  - Комната 2: **«Зал Восьмого Звона»** (`720×270`) — бархатная входная занавеска, витражные god-rays, бой с Дозорным колокольни, часовой IK-паук на ступенях и кульминация у Великого Восьмого Колокола.
- `.agents/skills/godot-industrial-pixel-2d/` — актуальный SKILL и референсы.

---

## Управление в игре

| Клавиша | Действие |
|---|---|
| `A / D` или `← / →` | Ходьба / бег |
| `Space` / `W` | Прыжок |
| `J` / `ЛКМ` | Удар бронзовым камертоном |
| `Shift` / `K` | Рывок |
| `F1` | Показать / скрыть панель инспектора Pixel Forge |
| `F2` / `F3` / `F4` / `F5` | Пресеты PostFX / Ч/Б аудит / Onion Skin / Отладка материалов |
| `Tab` | Быстрый переход между комнатами |

---

## Запуск и проверка QA

```sh
# Перегенерация пиксельных ассетов комнат и пропов
python3 game/tools/build_assets.py

# Регистрация классов и импорт в Godot 4
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --quit --path .

# Автоматический QA-прогон обеих комнат (13/13 проверок)
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . game/scenes/main.tscn -- --qa --quit-when-done

# Съёмка 6 боевых кадров 480×270 на GPU
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_shots --quit-when-done
```
