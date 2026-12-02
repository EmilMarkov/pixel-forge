# Pixel Forge v4.2 — Полная 2D-экосистема (29/29 модулей) & «Ниже звона»

Чистый самостоятельный репозиторий полной модульной экосистемы **`addons/pixel_forge/`** (**29/29 независимых модулей** Godot 4 — Этапы 1–5 + **Animation Finalization & Production Readiness v4.2**), 3-комнатного шоукейса **«Ниже звона: Испытание колоколов»** (`game/scenes/main.tscn`: Причал, Мостик, Мастерская Восьмого звона) и интерактивной лаборатории **`Animation Quality Lab`** (`game/scenes/hybrid_animation_lab.tscn`).

> Главный принцип **Hybrid Pixel Animation System**: заготовленная художественная анимация определяет характер, тайминг и силуэт движения, а процедурные системы (Contact IK, Foot Locking, адаптация таза, взгляд и вторичные движения) бережно адаптируют её к игровому окружению, не разрушая пиксельный стиль.

Полная техническая документация по API, сокетам, конвейерам и интеграции с GAS / Combat Framework: **[docs/ANIMATION_API.md](docs/ANIMATION_API.md)**.

---

## Ключевые возможности Hybrid Pixel Animation System (v4.2)

1. **Единый детерминированный 16-этапный конвейер & Pre-Draw Rendered Pose** (`PFAnimationController2D`, `PFPixelSkin2D`):
   - Полное разделение **Logical Pose** (математический скелет для хитбоксов/физики) и **Rendered Pose** (предрендерный буфер с выбранным кадром Angle Atlas, гистерезисом, `flip_h` и квантованием углов).
   - **Ноль** вычислений атласов, поз и IK внутри `_draw()` (`diag_draw_atlas_resolves == 0`).
   - Производительность (полный слоевой риг): **0.214 мс** на 1 персонажа и **2.193 мс/кадр** на 10 персонажей одновременно (при бюджете 16.6 мс).
2. **Единая система визуальных сокетов (Visual Socket System)** (`PFSkinPartConfig`, `PFPixelSkin2D`, `PFAnimationController2D`):
   - Произвольные именованные сокеты (`item_tip`, `item_root`, `grip`, `trail_start/end`, пользовательские сокеты) и контакты (`heel`, `sole`, `toe`) с явным статусом достоверности (`verified` / `approximate` / `auto_estimated`) и честным `logical_fallback`.
   - Разделение ошибок контакта на `Logical Sole Error`, `Visual Contact Error` и `Atlas Geometry Error` с ограниченной визуальной коррекцией без искажения длин костей.
3. **Стабильный публичный Animation API и GAS-события** (`PFAnimationController2D`, `PFLayeredAnimator2D`, `PFPixelPoseClip`):
   - Полный набор публичных методов (`play_clip`, `play_oneshot`, `play_loop`, `crossfade_clip`, `interrupt_layer`, `set_layer_*`, `set_ik_*`, `set_procedural_override`, `get_socket_world`, `get_weapon_segment_world`, `get_final_animation_snapshot`) и 8 сигналов жизненного цикла.
   - Структурированные события с `event_id`, `playback_instance_id`, `cycle_index`, `simulation_tick`, `relevant_socket`, `socket_world_visual/logical`, `payload` и политиками отмены `cancel_policy` (`suppress_pending` / `flush_gameplay_only` / `flush_all`).
   - Минимальный пример интеграции Combat Framework на атаке Миры (`game/scripts/hero_controller.gd`).
4. **Полные слоевые гибридные риги & визуальная верификация метаданных**:
   - **71 пиксельный PNG-ассет** в `game/assets/hybrid/` для Миры и Дозорного (головы, торсы, таз, плечи, предплечья, кисти, бёдра, голени, заглушки локтей/коленей, 8-ракурсное оружие, 4-фазные сапоги) без модификации оригиналов в `game/assets/orig/`.
   - Генерация 3× контакт-листов разметки `PFSpriteSheetAdapter.render_verification_contact_sheet()` с цветовой индикацией статуса метаданных и проверкой отражённых кадров.
5. **11-этапный конвейер многоногих существ с пост-IK подтверждением опор** (`PFMultiLegCreature2D`, `PFIKPreset`):
   - 3 анатомических архетипа (**6-ногий INSECT_6**, **8-ногий ARACHNID_8 `arachnid_stalker`**, **многоножка CENTIPEDE**) и 4 походки (**Tripod**, **Tetrapod**, **Wave**, **Custom**).
   - Весь IK перенесён в `step_creature()` (`diag_ik_solves_in_draw == 0`), опора подтверждается строго по пост-IK геометрии (`diag_false_support_count == 0`, `max_ik_err = 0.00 px`), с защитой клиренса корпуса на ступенях и честным режимом над пропастью.
6. **Точная симуляция ткани Fixed-Timestep на движущихся и вращающихся креплениях** (`PFClothBanner2D`, `PFClothCurtain2D`):
   - Чистый Fixed Timestep (`1/120s`) с семплированием `Transform2D` креплений и траекторий интеракторов в точную временную отметку каждого подшага (`0.0000 px` разброса на статичной ткани и **`0.008 px`** на движущемся и вращающемся креплении по 30/60/120/144/200 Гц + uneven `dt`).
7. **Contact IK, 7-состояний Foot Locking, Heel/Toe Pivot и Platform Sync** (`PFFootStepper2D`, `PFPixelSkeleton2D`):
   - Строгое post-IK подтверждение, честная отмена неподтверждённых контактов, восстановление в статических позах (`RECOVERY`), 0.000 px ошибка в `LOCKED`, 0.000 px скачок на перекате `Heel -> Flat -> Toe`, поддержка двух ног на разных движущихся/вращающихся платформах.

---

## Управление и запуск QA

- **В игре (`game/scenes/main.tscn`)**: `A/D` бег (`Alt` — ходьба, `S` — присед), `Space` прыжок, `J` удар, `Shift` рывок, `E` взаимодействие, `F1` студийная панель, `F6` FK/IK + Visual Sockets диагностика, **`F7` открыть Animation Quality Lab**.
- **В Animation Quality Lab (`game/scenes/hybrid_animation_lab.tscn`)**: `1`–`9`, `0` (переключение компонентов IK/Pelvis/Secondary), `L` (Phase Lock), `Space` / `.` (пауза и покадровый шаг), `Esc` — возврат в игру.

```sh
# 1. QA-тесты и бенчмарк Animation Quality Lab (44/44 PASS) + раскадровки и контакт-листы разметки
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/hybrid_animation_lab.tscn -- --qa --shotdir=/tmp/pf_lab_shots --quit-when-done

# 2. QA-прогон 3-комнатного шоукейса «Ниже звона» (39/39 PASS) + 9 кадров 480×270
/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://game/scenes/main.tscn -- --qa --shotdir=/tmp/pf_showcase_shots --quit-when-done
```
