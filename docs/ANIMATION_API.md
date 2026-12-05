# Frame-by-Frame Sprite Animation API (`Pixel Forge v2.0`)

Pixel Forge v2.0 uses **pure frame-by-frame pixel sprite animation** for all characters and creatures. Complex skeletal skinning, IK character rigs, and animation editor studios have been removed in favor of a deterministic, lightweight sprite pipeline that works identically in **Side-View** and **Top-Down 2D / 3/4**.

---

## 1. `PFSpriteClip` (`addons/pixel_forge/animation/sprite_animator/pf_sprite_clip.gd`)

Resource representing a single frame-by-frame clip with optional directional strips, per-frame timings, events, sockets, and hitboxes.

### Key Properties
- `clip_name: String` — unique clip name (`"idle"`, `"walk"`, `"slash"`, etc.).
- `fps: float` — base playback speed; overridden per frame by `frame_durations` (in seconds).
- `loop: bool` — whether playback loops automatically.
- `origin_px: Vector2` — ground-contact / pivot point in frame pixel coordinates (e.g. `Vector2(16, 38)`).
- `frame_textures: Array[Texture2D]` — default / Side-View frame array.
- `directional_textures: Dictionary` — direction key -> `Array[Texture2D]`:
  - 4-dir keys: `"down"`, `"up"`, `"right"`, `"left"` (if `"left"` is omitted and `auto_mirror_horizontal = true`, `"right"` is automatically horizontally flipped!).
  - 8-dir keys: `"s"`, `"se"`, `"e"`, `"ne"`, `"n"`, `"nw"`, `"w"`, `"sw"` (west keys auto-mirror from east keys when omitted).
- `frame_normal_textures: Array[Texture2D]` — optional 2.5D normal map strip frames.
- `events: Dictionary` — `frame_index (int) -> Array[String | Dictionary]` (e.g. `{1: ["hit_window_open"], 3: ["footstep"]}`).
- `sockets: Dictionary` — `socket_name (String) -> { frame_idx (int): Vector3(x, y, rot_deg) }`.
- `hitboxes: Dictionary` — `frame_idx (int) -> Array[Dictionary]` (`{id, x, y, w, h}`).

### Direct `pixel_kit` JSON Loading
```gdscript
var loaded: Dictionary = PFSpriteClip.load_sheet_json("res://assets/hero/hero_sheet.json")
# Returns { "clips": Dictionary[String, PFSpriteClip], "sprite_frames": SpriteFrames, "meta": Dictionary }
```

---

## 2. `PFLayeredAnimator2D` (`addons/pixel_forge/animation/sprite_animator/pf_layered_animator_2d.gd`)

Multi-layer frame-by-frame sprite playback controller (`Node2D`).

### Direction Modes
```gdscript
enum DirectionMode {
    SIDE_FLIP_H = 0,  # Side-View left/right horizontal mirror
    FOUR_DIR = 1,     # Top-Down down / up / left / right
    EIGHT_DIR = 2,    # Top-Down s / se / e / ne / n / nw / w / sw
}
```

### Quick Setup
```gdscript
var anim := PFLayeredAnimator2D.new()
var sprite := Sprite2D.new()
anim.add_child(sprite)
add_child(anim)
anim.add_layer("base", sprite, 0)

# Loads all clips, directions, events, sockets, hitboxes & auto-sets direction_mode!
anim.load_from_strip_json("res://assets/hero/hero_sheet.json")
anim.set_facing_direction(Vector2.DOWN)
anim.play("idle")
```

### Playback & Lifecycle API
- `play(clip_name, layer_name := "", speed_scale := 1.0, restart_if_same := false) -> int` (returns `instance_id`)
- `play_oneshot(clip_name, layer_name := "", speed_scale := 1.0, return_clip := "") -> int`
- `stop_layer(layer_name := "", reason := "stopped") -> bool`
- `stop_instance(instance_id, layer_name := "", reason := "cancelled") -> bool`
- `is_instance_active(instance_id) -> bool` / `get_instance_state(instance_id) -> Dictionary`
- `set_facing_direction(dir: Vector2)` / `set_facing_left(left: bool)` / `get_direction_key() -> String`
- `has_socket(socket_name)` / `get_socket_world(socket_name) -> Dictionary` / `get_socket_world_pos(socket_name) -> Vector2`
- `get_active_hitboxes(layer_name := "") -> Array`
- `step(dt: float)` (when `manual_pipeline_mode = true` for deterministic testing / simulation)

### Signals
- `clip_started(layer_name, clip_name, instance_id)`
- `clip_completed(layer_name, clip_name, instance_id)`
- `clip_interrupted(layer_name, clip_name, instance_id, reason)`
- `frame_event(layer_name, clip_name, frame_idx, event_name)`
- `categorized_event(event_info: Dictionary)` (consumed directly by GAS & Combat!)

---

## 3. GAS & Combat Integration (`PFSpriteAnimationAdapter`)

`PFAbilitySystemComponent` automatically discovers any child `PFLayeredAnimator2D` and binds `PFSpriteAnimationAdapter`. `PFCombatComponent.bind_layered_animator(anim)` wires both the combat adapter and GAS simultaneously, forwarding `instance_id`-verified frame events (`hit_window_open`, `hit_window_close`, `attack_end`) and per-frame weapon sockets directly into swept hitbox evaluation.
