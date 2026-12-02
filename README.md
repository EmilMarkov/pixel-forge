# Pixel Forge v4.1 — Полная 2D-экосистема (29/29 модулей) & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**все 29 из 29 независимых боевых модулей** Godot 4 — Этапы 1–5 + **Animation Polish & Artistic Quality Update v4.1**: графика и освещение, материалы, тени, отражения, атмосфера, постобработка, гибридная анимация и скиннинг, Contact IK & Foot Locking, вторичная физика, ткань Verlet Fixed-Timestep, VFX Studio, Trails, Game Juice, Погода, Интерактивная листва, Вода, Время суток, Cinematic Camera, Parallax, Decals, Destruction 2D, Fluid Simulation, Smart TileMap, Pixel UI Engine, Spatial Audio 2D и Sprite Generator), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`: Причал, Мостик, Мастерская Восьмого звона) и интерактивной лаборатории **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`).

> Главный принцип **Hybrid Pixel Animation System**: заготовленная художественная анимация определяет характер, тайминг и силуэт движения, а процедурные системы (Contact IK, Foot Locking, адаптация таза, взгляд и вторичные движения) бережно адаптируют её к игровому окружению, не разрушая пиксельный стиль.

---

## Ключевые возможности Hybrid Pixel Animation System (v4.1)

1. **Единый детерминированный 16-этапный конвейер** (`PFAnimationController2D`):
   - Единый источник состояния, времени и художественных кадров (`FULL_FRAME_OVERRIDE`, `ANGLE_ATLAS`, `SPRITE_PARTS`, `PROCEDURAL_GEOMETRY`); 7 режимов сравнения, Slow-Mo (`[3]`), пошаговый разбор (`Space` / `.`), независимые переключатели компонентов (`[0]`) и встроенный **FK/IK Debug Overlay** (`F6`).
   - Производительность: **~0.093 мс** на кадр персонажа и **~0.80 мс/кадр** для 10 персонажей одновременно (при бюджете 16.6 мс).
2. **Настоящий Animation Mixer и авторитет событий** (`PFLayeredAnimator2D`, `PFPixelPoseClip`):
   - Математически точная **C¹ Cardinal/Catmull-Rom Hermite** интерполяция на неравномерных ключах и через циклический шов `0.0 <-> 1.0`;
   - 6 категорий событий (`gameplay`, `artistic`, `contact`, `audio`, `vfx`, `state`) с подавлением скрытых визуально-звуковых событий нижнего слоя при `FULL_SPRITE`/перекрытии верхним слоем и дедупликацией в crossfade.
3. **Contact IK, Foot Locking, непрерывный Heel/Toe Pivot и Platform Sync** (`PFFootStepper2D`, `PFPixelSkeleton2D`):
   - Отложенное post-IK подтверждение контакта (`confirm_post_ik_contacts`) без дублей и ложных шагов; контролируемое восстановление опоры `RECOVERY` в статических позах (`idle`/`crouch`);
   - Непрерывный перекат `Heel -> Flat -> Toe` (**0.000 px** скачка лодыжки и нулевое проскальзывание назад);
   - Pre-phase синхронизация движущихся/вращающихся платформ до расчёта дистанционной фазы ходьбы (**0.0000** паразитного дрейфа фазы).
4. **Проверенная художественная разметка `.pfmeta.json` и слоевые гибридные ассеты**:
   - Sidecar-файлы `game/assets/orig/anim/mira/mira.pfmeta.json` (13 клипов, 80 кадров) и `watchman.pfmeta.json` (8 клипов, 48 кадров) с явной метаинформацией происхождения (`verified` vs `approximate` vs `auto_estimated`);
   - 45 слоевых пиксельных PNG-ассетов (`game/assets/hybrid/mira/` и `watchman/`: головы с морганием/углами взгляда, торсы, 8-ракурсные атласы оружия, 4-фазные атласы сапог) с Temporal Pixel Stability.
5. **Органичные процедурные существа** (`PFMultiLegCreature2D`):
   - 4 походки (**Tripod**, **Tetrapod**, **Wave**, **Custom**), контролируемый планировщик экстренных шагов (никогда не отрывает все лапы одновременно на твёрдом грунте), полная 2D-проверка достижимости после ресэмплинга, честный физический режим без «невидимого пола» над пропастью (`allow_fallback_floor = false`) и балансировка по опорному пролёту.
6. **Художественная симуляция ткани Fixed-Timestep** (`PFClothBanner2D`, `PFClothCurtain2D`, `PFClothPreset`):
   - Чистый Fixed Timestep (`1/60s`) без смешивания с переменным `dt` (**0.057 px** разброса по 30/60/120/144/200 Гц), интерполяция рендера, многоподшаговая интерполяция траектории интеракторов с защитой от телепортации, 7 физически различающихся пресетов ткани и бесшовный Gouraud-шейдинг складок.
7. **Визуальный редактор в Godot** (`PFAnimationTimelineDock` + 2D Viewport Gizmo в `plugin.gd`).

---

## Управление и запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `F1` студийная панель, `F6` FK/IK диагностика, **`F7` открыть Animation Quality Lab**.
- **В Animation Quality Lab (`game/scenes/hybrid_animation_lab.tscn`)**: `1`–`9`, `0` (переключение компонентов IK/Pelvis/Secondary), `L` (Phase Lock), `Space` / `.` (пауза и покадровый шаг), `Esc` — возврат в игру.

```sh
# 1. QA-тесты и бенчмарк Animation Quality Lab (35/35 PASS) + сравнительные ленты
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done

# 2. QA-прогон 3-комнатного шоукейса «Ниже звона» (39/39 PASS) + 9 кадров 480×270
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_shots --quit-when-done
```
