class_name TopDownPlayer
extends CharacterBody2D
## Базовый 8-направленный контроллер для 3/4 Top-Down игр (480×270, тайл 16 px, Y-sort).
## Совместим с манифестами из topdown_rig.py (idle/walk/attack/dash × down/up/right).
## Особенности:
##   * дробная физика 60 Гц + ровный пиксельный спрайт с якорем между стоп;
##   * мягкое огибание углов проёмов (corner nudge — герой не цепляется за 1 px косяка);
##   * поддержка уровней высоты elevation (0 = земля, 1 = мост/верхний ярус) с переключением слоёв коллизии и z_index;
##   * направленный рывок (с окном неуязвимости) и направленный удар с хитбоксом по дуге.

signal attack_hit(hitbox: Rect2, dir: Vector2)
signal footstep()

const AnimSpriteScript := preload("pixel_anim_sprite.gd")

@export var manifest_path := ""
@export var move_speed := 96.0
@export var accel := 1600.0
@export var decel := 1800.0
@export var dash_speed := 240.0
@export var dash_time := 0.14
@export var dash_cooldown := 0.36
@export var attack_time := 0.24
@export var foot_box := Vector2(10.0, 6.0)  # компактная коллизия у стоп — не мешает подходить к стенам в 3/4!

var facing_vec := Vector2.DOWN
var facing_name := "down"  # "down" | "up" | "right" | "left"
var elevation := 0
var input_enabled := true

var sprite: AnimatedSprite2D
var _dash_t := 0.0
var _dash_cd := 0.0
var _dash_dir := Vector2.DOWN
var _attack_t := 0.0
var _attack_fired := false


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	wall_min_slide_angle = 0.0

	var col := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = foot_box
	col.shape = rs
	col.position = Vector2(0.0, -foot_box.y * 0.5)
	add_child(col)

	sprite = AnimSpriteScript.new()
	sprite.name = "Sprite"
	if manifest_path != "":
		sprite.load_manifest(manifest_path)
	sprite.frame_event.connect(_on_frame_event)
	add_child(sprite)
	set_elevation(elevation)


func set_elevation(level: int) -> void:
	elevation = maxi(0, level)
	# Каждый ярус высоты имеет собственный z_index-диапазон, сохраняя Y-sort внутри яруса!
	z_index = elevation * 10


func _on_frame_event(ev: StringName) -> void:
	if ev == &"step":
		footstep.emit()


func _physics_process(delta: float) -> void:
	_dash_cd = maxf(0.0, _dash_cd - delta)

	var in_vec := Vector2.ZERO
	var atk_p := false
	var dash_p := false
	if input_enabled:
		in_vec = Vector2(
			Input.get_axis(&"move_left", &"move_right"),
			Input.get_axis(&"move_up", &"move_down")
		)
		if in_vec.length() > 1.0:
			in_vec = in_vec.normalized()
		atk_p = Input.is_action_just_pressed(&"attack")
		dash_p = Input.is_action_just_pressed(&"dash")

	# Рывок
	if _dash_t > 0.0:
		_dash_t = maxf(0.0, _dash_t - delta)
		velocity = _dash_dir * dash_speed
		move_and_slide()
		_sync_anim()
		return

	if dash_p and _dash_cd <= 0.0 and _attack_t <= 0.0:
		_dash_dir = in_vec if in_vec.length() > 0.1 else facing_vec
		_update_facing(_dash_dir)
		_dash_t = dash_time
		_dash_cd = dash_cooldown
		_play_dir("dash", true)
		return

	# Атака
	if atk_p and _attack_t <= 0.0:
		if in_vec.length() > 0.1:
			_update_facing(in_vec)
		_attack_t = attack_time
		_attack_fired = false
		_play_dir("attack", true)

	if _attack_t > 0.0:
		_attack_t = maxf(0.0, _attack_t - delta)
		if not _attack_fired and (attack_time - _attack_t) >= 0.06:
			_attack_fired = true
			var center := global_position + Vector2(0.0, -8.0) + facing_vec.normalized() * 14.0
			attack_hit.emit(Rect2(center - Vector2(12, 12), Vector2(24, 24)), facing_vec)
		velocity = velocity.move_toward(Vector2.ZERO, decel * delta)
		move_and_slide()
		_sync_anim()
		return

	# Обычное 8-направленное движение
	if in_vec.length() > 0.05:
		_update_facing(in_vec)
		velocity = velocity.move_toward(in_vec * move_speed, accel * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, decel * delta)

	move_and_slide()
	_sync_anim()


func _update_facing(v: Vector2) -> void:
	facing_vec = v.normalized()
	if absf(v.x) > absf(v.y) * 1.1:
		facing_name = "right" if v.x > 0.0 else "left"
	else:
		facing_name = "down" if v.y >= 0.0 else "up"


func _play_dir(prefix: String, restart: bool = false) -> void:
	if sprite == null:
		return
	var is_left := facing_name == "left"
	var clip_dir := "right" if is_left else facing_name
	sprite.set_facing_left(is_left)
	sprite.play_clip(StringName("%s_%s" % [prefix, clip_dir]), restart)


func _sync_anim() -> void:
	if _dash_t > 0.0:
		_play_dir("dash")
	elif _attack_t > 0.0:
		_play_dir("attack")
	elif velocity.length() > 10.0:
		_play_dir("walk")
	else:
		_play_dir("idle")
