# Pixel Forge v4.2.1 — Техническое руководство по анимационной системе

Документ описывает финальную, стабилизированную архитектуру, публичный Animation API и строгие контракты жизненного цикла **Hybrid Pixel Animation System** (`addons/pixel_forge/animation/`) — базовой версии для разработки **Pixel Forge v5.0 (Gameplay Foundation, Gameplay Ability System, Combat Framework, Gameplay Cue System, Advanced Character Controller, Interaction Framework, VFX Sequencer)**.

---

## 1. Архитектура конвейеров и фиксированный игровой тик

### 1.1. 16-этапный конвейер персонажа (`PFAnimationController2D.step_pipeline`)

Каждый вычислительный проход выполняется строго в фиксированном порядке **без вычисления логики анимации, атласов или IK внутри `_draw()`**:

1. **Motion & Platform Sync**: `foot_stepper.sample_active_platform_motion()` вычисляет дельту движущейся/вращающейся платформы **до** расчёта фазы.
2. **Locomotion FSM**: выбор клипа (`idle`, `start_walk`, `walk`, `run`, `turn`, `stop`, `crouch`, `jump_*`, `fall`, `soft_landing`, `heavy_landing`, `dash`).
3–6. **Animation Mixer (`PFLayeredAnimator2D.evaluate_pose_into`)**: слои (`base`, `upper`, `additive`), crossfade, маски, C¹-интерполяция, выбор активного `PFSpriteFrameMeta` и постановка событий в `_pending_events` с точными временными отметками внутри тика.
7. **Distance-Synced Locomotion**: продвижение фазы `walk`/`run` строго по `rel_dx = delta_x - platform_delta.x`.
8. **Procedural Inertia & Head Look**: `PFProceduralRig2D`, `PFHeadLook2D`.
9. **Pure FK Pass (`PFPixelSkeleton2D.solve_fk_pass`)**.
10. **Contact IK & 7-State Foot Locking (`PFFootStepper2D.step_hybrid_contacts`)**.
11. **Pelvis CSP & Post-FK Contact IK (`PFPixelSkeleton2D.solve_pelvis_and_ik_pass`)** + `confirm_post_ik_contacts()`.
12. **Secondary Motion**: волосы и 4-звенная пола плаща.
13. **Pre-Draw Rendered Pose (`PFPixelSkin2D.prepare_rendered_pose`)**: Angle Atlas с гистерезисом, квантизация, ограниченное выравнивание сапог, Visual Sockets & Contacts (`diag_draw_atlas_resolves == 0`).
14. **Freeze Final Animation Snapshot**: заморозка заголовка прохода (`locomotion`, `visual_authority`, `layers`, `contact_states`, `contact_errors`) **строго до** отправки событий (геометрия материализуется лениво по первому запросу `get_final_animation_snapshot()`, без лишних аллокаций на каждом кадре).
15. **Safe Event & Contact Flush (`flush_pending_events`)**: защищённая от повторного входа отправка событий с проверкой актуального состояния отмены перед каждым элементом `batch` и обогащением Event-time / Final-pose геометрией.
16. **Pure Render Sync (`skin.sync_and_redraw(true)`)**.

### 1.2. Совместимость с фиксированным игровым тиком (`manual_step_mode`)

Для простых проектов контроллер обновляется автоматически в `_process(delta)`. Для детерминированных боевых систем и GAS включите ручное управление временем:

```gdscript
anim_controller.manual_step_mode = true  # Отключает _process() — ноль двойных обновлений!
```

Рекомендуемая последовательность внешнего фиксированного тика (например, `_physics_process(fixed_dt)`):
1. Обработка игрового ввода и команд способностей.
2. Обновление движения и физики персонажа (`set_motion_state(...)`).
3. Вызов `var tick_res: Dictionary = anim_controller.step_fixed_tick(fixed_dt)` (или `step_pipeline(fixed_dt)`): внутри него выполняются продвижение анимации, расчёт финальной позы, заморозка снимка, безопасная отправка игровых событий и синхронизация рендера.
4. Использование `tick_res["emitted_events"]`, `get_final_animation_snapshot()` и `get_weapon_segment_world(GeometrySource.LOGICAL)` для боевой логики.

При экстремальных значениях `dt` цикл `_advance_layer_time_and_events()` обрабатывает до `MAX_CYCLE_WRAPS_PER_TICK = 64` полных циклов за тик; при превышении лимита инкрементируется `diag_cycle_wrap_overflows` (также возвращается в `tick_res["cycle_wrap_overflows"]`), а остаток фазы честно приводится по модулю.

---

## 2. Стабильный публичный Animation API (`PFAnimationController2D`)

### 2.1. Атомарное воспроизведение и строгая семантика `play_oneshot()` / `play_loop()`

Все операции запуска сначала валидируют наличие аниматора, слоя, клипа, корректность `speed_scale >= 0.0` и совместимость режима воспроизведения. При ошибке метод возвращает `0`, записывает причину в `last_play_error` и **не изменяет** `current_loco_state`, скорость слоя, активный клип и не отправляет ложный `state_changed`.

| Метод | Семантика режима | При несовместимом типе клипа |
|---|---|---|
| `play_clip(clip, layer="base", fade=0.08, sync_phase=false, restart_if_same=false, cancel_policy="suppress_pending") -> int` | Использует `clip.loop` по умолчанию. | Всегда совместим. |
| `play_oneshot(clip, layer="upper", fade=0.04, speed=1.0, cancel_policy="suppress_pending", allow_mode_override=false) -> int` | Гарантирует одноразовое воспроизведение. | При `allow_mode_override=false` отклоняет `clip.loop == true` (`last_play_error = "incompatible_mode:oneshot_on_loop_clip"`, возврат `0`). При `allow_mode_override=true` переопределяет режим **только для этого экземпляра** без изменения общего ресурса `PFPixelPoseClip.loop`. |
| `play_loop(clip, layer="base", fade=0.08, speed=1.0, allow_mode_override=false) -> int` | Гарантирует циклическое воспроизведение. | При `allow_mode_override=false` отклоняет `clip.loop == false` (`last_play_error = "incompatible_mode:loop_on_oneshot_clip"`, возврат `0`). При `allow_mode_override=true` переопределяет режим только для экземпляра без мутации `clip.loop`. |
| `crossfade_clip(clip, layer="base", fade=0.12, fade_curve="ease_in_out", sync_phase=false) -> int` | Атомарный crossfade на указанный клип. | Отклоняет несуществующий клип/слой без побочных эффектов. |

Порядок сигналов при успешной замене клипа на слое `"base"`: `clip_interrupted` (старый экземпляр) → `clip_started` (новый экземпляр, `current_loco_state` уже обновлён) → `state_changed`.

### 2.2. Различия `stop_layer()`, `interrupt_layer()` и визуального `fade-out`

- **`stop_layer(layer_name, fade_sec=0.08, cancel_policy="suppress_pending")`**: немедленно завершает игровой жизненный цикл активного экземпляра (`InstanceState.STOPPED`), применяет `cancel_policy` и отправляет `clip_interrupted(..., "stopped")` ровно один раз. При `fade_sec > 0.005` снимается замороженный визуальный снимок позы (`fadeout_snapshot`), вес которого плавно падает до `0.0` — **ноль новых игровых событий во время затухания**.
- **`interrupt_layer(layer_name, reason="interrupted", fade_sec=0.03, cancel_policy="")`**: немедленно переводит активный экземпляр в `CANCELLED` (если `reason` содержит `"cancel"`) или `INTERRUPTED`, применяет `cancel_policy` и отправляет `clip_interrupted(..., reason)` ровно один раз. При `fade_sec > 0.005` визуальный слой также затухает по замороженному снимку без генерации новых событий.
- **Визуальный `fade-out`** не продолжает игровой жизненный цикл клипа и не перехватывает `visual_authority` у активных слоёв.

### 2.3. Жизненный цикл `Playback Instance` и запросы состояния

Идентификаторы `playback_instance_id` строго монотонны и уникальны **в пределах конкретного `PFLayeredAnimator2D`** (для глобальной идентификации между персонажами используйте пару `(animator_or_actor, playback_instance_id)`).

Состояния `PFLayeredAnimator2D.InstanceState`:
- `PLAYING` — экземпляр активно воспроизводится.
- `COMPLETED` — естественное завершение одноразового клипа (терминальный сигнал: `clip_finished`).
- `INTERRUPTED` — прерван заменой клипа или вызовом `interrupt_layer()` (терминальный сигнал: `clip_interrupted`).
- `CANCELLED` — отменён вызовом `interrupt_layer(..., reason)` с `"cancel"` (терминальный сигнал: `clip_interrupted`).
- `STOPPED` — остановлен вызовом `stop_layer()` (терминальный сигнал: `clip_interrupted(..., "stopped")`).
- `EVICTED` — экземпляр завершён и вытеснен из ограниченного кеша истории (`max_instance_history = 128`).
- `UNKNOWN` — неизвестный идентификатор.

Инварианты жизненного цикла:
- Один экземпляр **никогда** не может быть одновременно `COMPLETED` и `INTERRUPTED`/`CANCELLED`/`STOPPED`.
- Терминальный сигнал (`clip_finished` либо `clip_interrupted`) отправляется **не более одного раза** за жизненный цикл экземпляра.
- `is_clip_finished(layer_name, instance_id)` при указанном `instance_id > 0` возвращает `true` **только** для `COMPLETED` (не путает отмену, вытеснение или неизвестный ID с успешным завершением). Для полного разбора используйте `get_playback_instance_state(instance_id) -> Dictionary` (`state`, `state_name`, `is_active`, `is_completed`, `is_cancelled`, `is_terminated`, `evicted`, `end_reason`, `terminal_signal`).

### 2.4. Владение процедурными переопределениями и ограничения `set_interaction_target()`

- `set_procedural_override(ik_scale=1.0, proc_scale=1.0, sec_scale=1.0, owner_id=null) -> int`: возвращает токен (или привязывается к переданному `owner_id`, например `playback_instance_id`).
- `clear_procedural_override(owner_id=null) -> bool`: если передан `owner_id`, сбрасывает оверрайд **только** если им владеет именно `owner_id` (завершение старой способности не повреждает параметры, уже установленные новой!). Вызов без аргументов (`owner_id = null`) сбрасывает безусловно (обратная совместимость).
- Аналогичный параметр `owner_id` поддерживают `set_ik_temporarily_disabled(disabled, reason, owner_id)` и `set_contacts_enabled(enabled, owner_id)`.
- **`set_interaction_target(world_pos, active=true)` / `clear_interaction_target()`**: сохраняет контекстную цель взаимодействия и направляет взгляд `PFHeadLook2D`; при `active=false` или `clear_interaction_target()` восстанавливает обычный взгляд. **Не реализует полноценный Interaction IK захвата кистями** (это задача будущего Interaction Framework).

---

## 3. Безопасная модель отмены событий, повторный вход и память

### 3.1. Политики отмены (`cancel_policy`)

Состояние отмены хранится отдельно от очереди `_pending_events` в реестре экземпляров `_instance_records`. Перед отправкой **каждого** элемента локального `batch` внутри `flush_pending_events()` проверяется актуальный статус экземпляра:

- **`suppress_pending`** (по умолчанию): после отмены все ещё не отправленные события данного экземпляра — включая оставшиеся в текущем активном `batch` — немедленно подавляются. Уже переданные обработчикам события не откатываются.
- **`flush_gameplay_only`**: из событий, поставленных в очередь **до** момента отмены (`enqueued_seq <= cancelled_at_seq`), допускаются только события категории `"gameplay"`. Декоративные (`vfx`/`audio`/`artistic`/`contact`) и отложенное естественное завершение (`clip_completed`) подавляются; новые события после отмены не генерируются.
- **`flush_all`**: все обычные события, накопленные к моменту отмены (`enqueued_seq <= cancelled_at_seq`), отправляются; отложенное естественное завершение (`clip_completed`) подавляется, а новые события во время fade-out не генерируются.

### 3.2. Повторный вход в обработчик `animation_event` и правила безопасности

- `flush_pending_events()` защищён флагом `_flushing_events`: рекурсивный вызов `flush_pending_events()` или `step_pipeline()` из обработчика события безопасно блокируется (`diag_reentrant_flush_blocked += 1`).
- **Безопасные операции внутри обработчика `animation_event`**:
  - `interrupt_layer()`, `stop_layer()`, `play_clip()`, `play_oneshot()`, `play_loop()`, `crossfade_clip()`;
  - `set_layer_weight()`, `set_layer_speed()`, `set_display_mode()`;
  - `set_procedural_override()` / `clear_procedural_override(owner_id)`;
  - `get_final_animation_snapshot()`, `get_playback_state()`, `get_playback_instance_state()`, `get_socket_world()`, `get_weapon_segment_world()`.
- **Семантика очереди**: новые события, порождённые клипом, запущенным прямо из обработчика текущего события, остаются в `_pending_events` и доставляются в **следующем вычислительном проходе** (исключает бесконечные каскады событий в одном тике и сохраняет все события нового экземпляра без потерь).

### 3.3. Точные интервалы (`0.0` / `1.0`), Scrubbing и ограниченная память

- Интервалы сбора событий в `PFPixelPoseClip.collect_event_entries()`:
  - Начало цикла (`cycle_zero_pending = true`, `prev_u = 0.0`): замкнутый слева интервал `[0.0, curr_u]` (событие ровно на `0.0` срабатывает 1 раз в начале каждого цикла).
  - Последующие шаги цикла: полуоткрытый интервал `(prev_u, curr_u]` (события на стыке тиков и ровно на `1.0` не пропускаются и не дублируются).
  - При `dt <= 0.0` события не генерируются.
- **Scrubbing (`scrub_pose_layer`, `set_layer_phase(..., emit_events=false)`)**: по умолчанию (и всегда при `Engine.is_editor_hint()`) не вызывает игровых побочных эффектов.
- **Ограниченная память (`get_event_memory_diagnostics()`)**:
  - `emitted_keys` хранит номер цикла каждого ключа и автоматически очищает циклы старше `current_cycle - 2` (никогда не удаляя ключи ещё не отправленных событий из `_pending_events`). При 65+ минутах непрерывного геймплея число ключей остаётся `O(1)` (`<= 9` ключей).
  - История завершённых экземпляров ограничена `max_instance_history` (по умолчанию `128`).

---

## 4. Event-Time Geometry vs Final-Pose Geometry

Каждое событие `animation_event(info: Dictionary)` разделяет геометрию момента события и конца вычислительного прохода:

| Поле | Семантика |
|---|---|
| `event_id`, `playback_instance_id`, `cycle_index`, `simulation_tick` | Уникальная идентификация события, экземпляра, цикла и тика. |
| `event_time_in_tick`, `event_normalized_time` (`normalized_time`) | Смещение события внутри текущего тика (в секундах) и нормализованная фаза `[0..1]`. |
| `event_frame` (`frame`), `final_frame` | Индекс кадра в момент события и индекс финального кадра в конце тика. |
| `event_socket_world_logical`, `event_socket_world_visual` | Координаты сокета в момент возникновения события. |
| `final_socket_world_logical`, `final_socket_world_visual` | Координаты сокета на финальной позе вычислительного прохода. |
| `socket_world_logical`, `socket_world_visual` | Поля обратной совместимости v4.2: содержат лучшую доступную координату момента события (`event_socket_world_*`). |
| `event_geometry_source` | `"exact"` (финальный кадр без сдвига) · `"sampled"` (прочитан конкретный кадр события / read-only FK + Angle Atlas) · `"interpolated"` (с линейной интерполяцией мировой позиции персонажа внутри тика) · `"final_pose_fallback"` · `"unavailable"`. |
| `event_geometry_accuracy`, `event_geometry_valid` | Честная достоверность (`"verified"`, `"approximate"`, `"auto_estimated"`, `"unavailable"`) — приблизительные координаты никогда не маркируются как точные. |

В `FULL_SPRITE` используются метаданные **конкретного** `event_frame`, а не `final_frame`. В `HYBRID_PARTS` вспомогательное семплирование выполняется в read-only буфере (`compute_fk_joints_into` + `sample_visual_socket_readonly`) **без мутации** основного скелета, гистерезиса Angle Atlas, Foot Locking и вторичной физики.

---

## 5. Структура замороженного `Final Animation Snapshot`

`get_final_animation_snapshot()` возвращает глубокую копию последнего **завершённого** вычислительного прохода (защищена от внешней мутации и не смешивается с новым клипом, запущенным из обработчика события до следующего `step_pipeline()`):

```gdscript
{
    "pass_id": 120,
    "simulation_tick": 120,
    "sim_time": 2.0,
    "display_mode": PFAnimationController2D.DisplayMode.FULL_SPRITE,
    "facing_left": false,

    "locomotion": {
        "loco_state": "run",
        "clip_id": "run",
        "playback_instance_id": 12,
        "normalized_phase": 0.65,
        "cycle_index": 4,
        "playing": true
    },

    "visual_authority": {
        "mode": "full_sprite",          # "full_sprite" | "layered_hybrid" | "procedural"
        "has_single_art_frame": true,   # false в HYBRID_PARTS / PROCEDURAL
        "layer": "upper",
        "clip_id": "strike",
        "playback_instance_id": 13,
        "normalized_phase": 0.32,
        "cycle_index": 0,
        "frame_index": 1
    },

    "layers": { "base": {}, "upper": {}, "additive": {} },
    "logical_joints": {}, "logical_sockets": {},
    "visual_joints": {}, "visual_sockets": {}, "visual_contacts": {},
    "contact_states": {}, "contact_errors": {},
    "socket_validity": {}, "selected_textures": {}, "part_transforms": {},

    # Обратная совместимость v4.2 (все 4 поля строго от одного экземпляра visual_authority!):
    "clip_id": "strike", "playback_instance_id": 13, "normalized_phase": 0.32, "art_frame_index": 1
}
```

---

## 6. Минимальный пример будущей интеграции с Gameplay Ability System (GDScript)

```gdscript
class_name MeleeStrikeAbilityExample
extends RefCounted

var anim: PFAnimationController2D
var active_instance_id: int = 0
var hit_confirmed: bool = false

func activate(controller: PFAnimationController2D) -> bool:
	anim = controller
	hit_confirmed = false
	# 1. Атомарный запуск одноразового клипа с гарантией suppress_pending
	var iid: int = anim.play_oneshot("strike", "upper", 0.03, 1.0, "suppress_pending")
	if iid <= 0:
		return false  # Ошибка валидации доступна в anim.last_play_error
	active_instance_id = iid
	# 2. Привязываем процедурный оверрайд к владельцу active_instance_id
	anim.set_procedural_override(1.0, 0.35, 0.85, active_instance_id)
	anim.animation_event.connect(_on_anim_event)
	anim.clip_finished.connect(_on_clip_finished)
	anim.clip_interrupted.connect(_on_clip_interrupted)
	return true

func cancel(reason: String = "ability_cancelled") -> void:
	if active_instance_id <= 0:
		return
	var oid: int = active_instance_id
	# Немедленно подавляет оставшиеся события этого экземпляра (даже внутри активного batch!)
	anim.interrupt_layer("upper", reason, 0.03, "suppress_pending")
	_cleanup(oid)

func _on_anim_event(ev: Dictionary) -> void:
	# 3. Строгая фильтрация по нашему Playback Instance ID
	if int(ev.get("playback_instance_id", 0)) != active_instance_id:
		return
	if String(ev.get("event", "")) != "strike_hit":
		return
	hit_confirmed = true
	# 4. Логическая геометрия — для детерминированного хитбокса; визуальная — для VFX!
	var hitbox_seg: Dictionary = anim.get_weapon_segment_world(PFAnimationController2D.GeometrySource.LOGICAL)
	var ev_tip_logical: Vector2 = ev.get("event_socket_world_logical", hitbox_seg["tip"]) as Vector2
	var ev_tip_visual: Vector2 = ev.get("event_socket_world_visual", anim.get_socket_world("item_tip", PFAnimationController2D.GeometrySource.VISUAL)) as Vector2
	_apply_damage_query(hitbox_seg["root"] as Vector2, ev_tip_logical)
	_spawn_vfx_cue(ev_tip_visual, String(ev.get("event_geometry_source", "unavailable")))

func _on_clip_finished(layer: String, _clip: String, iid: int) -> void:
	if layer == "upper" and iid == active_instance_id:
		_cleanup(iid)

func _on_clip_interrupted(layer: String, _clip: String, iid: int, _reason: String) -> void:
	if layer == "upper" and iid == active_instance_id:
		_cleanup(iid)

func _cleanup(owner_id: int) -> void:
	# Безопасная очистка: если другая способность уже захватила оверрайд, её параметры НЕ сбросятся!
	if anim != null:
		anim.clear_procedural_override(owner_id)
		if anim.animation_event.is_connected(_on_anim_event):
			anim.animation_event.disconnect(_on_anim_event)
		if anim.clip_finished.is_connected(_on_clip_finished):
			anim.clip_finished.disconnect(_on_clip_finished)
		if anim.clip_interrupted.is_connected(_on_clip_interrupted):
			anim.clip_interrupted.disconnect(_on_clip_interrupted)
	if owner_id == active_instance_id:
		active_instance_id = 0
```

---

## 7. Известные ограничения (честный список)

- **Вспомогательные части слоевых ригов** (26 PNG-сегментов конечностей и таза в `game/assets/hybrid/`) собраны программным пиксель-арт генератором в палитре оригиналов и могут быть заменены ручным артом без изменения кода.
- **Event-time geometry в Hybrid Mode**: вычисляется лёгким read-only FK + Angle Atlas семплированием (без полного повторного IK-решателя для каждого события) и линейной интерполяцией мировой позиции внутри тика; при движении персонажа честно маркируется `"interpolated"`, а для неразмеченных сокетов — `"final_pose_fallback"` / `"unavailable"`. Полноценные Swept Hitboxes, относительное движение hurtbox, журналы анимационно-управляемых окон и строгий матчинг `playback_instance_id` реализованы в **[Combat Framework 2D v5.1.1 (docs/COMBAT_API.md)](COMBAT_API.md)**.
- **Interaction Target**: `set_interaction_target()` управляет контекстом и взглядом `PFHeadLook2D`, а не IK-захватом кистей.
- **Производительность (v4.2.1 / v5.1.1)**: `0.235 мс` на 1 персонажа и `2.380 мс/кадр` на 10 персонажей одновременно (запас ~7× к бюджету 16.6 мс).
- **Проекция**: текущие профили, Heel/Toe Pivot и Contact IK откалиброваны под 2D боковой вид.
