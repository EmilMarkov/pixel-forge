class_name OverheadCanopy
extends Area2D
## Нависающая крона / крыша / арка для Top-Down 3/4 игр.
## Рисуется поверх героя (z_index выше), а при заходе игрока внутрь плавно становится полупрозрачной,
## сохраняя видимость героя и ощущение вертикального объёма сцены!

@export var faded_alpha := 0.34
@export var fade_speed := 7.0

var _inside := 0
var _alpha := 1.0


func _ready() -> void:
	z_index = 25
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)


func _on_enter(b: Node) -> void:
	if b.is_in_group(&"player"):
		_inside += 1


func _on_exit(b: Node) -> void:
	if b.is_in_group(&"player"):
		_inside = maxi(0, _inside - 1)


func _process(delta: float) -> void:
	var target := faded_alpha if _inside > 0 else 1.0
	if not is_equal_approx(_alpha, target):
		_alpha = move_toward(_alpha, target, delta * fade_speed)
		modulate.a = _alpha
