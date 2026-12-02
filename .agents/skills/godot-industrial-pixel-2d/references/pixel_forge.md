# Pixel Forge v3.0 (`addons/pixel_forge/`) — Справочник по гибридной экосистеме

`res://addons/pixel_forge/` — чистый универсальный плагин для 2D пиксельных игр в Godot 4 (14 активных боевых модулей, без `demo/` внутри аддона).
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

### Проверка и QA

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --quit --path .
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . --resolution 480x270 game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_v3_shots --quit-when-done
```
