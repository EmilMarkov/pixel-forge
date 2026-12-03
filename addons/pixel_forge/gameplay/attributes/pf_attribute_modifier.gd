@tool
class_name PFAttributeModifier
extends Resource
## Неизменяемое описание модификатора атрибута (Pixel Forge v5.0).
## При применении к PFAttributeSet создаётся изолированный runtime-экземпляр с уникальным modifier_handle —
## сам Resource никогда не мутируется.

enum Operation {
	ADD = 0,
	PERCENT_ADD = 1,
	MULTIPLY = 2,
	DIVIDE = 3,
	OVERRIDE = 4,
	CLAMP_MIN = 5,
	CLAMP_MAX = 6,
}

const OPERATION_NAMES: Array[String] = [
	"ADD", "PERCENT_ADD", "MULTIPLY", "DIVIDE", "OVERRIDE", "CLAMP_MIN", "CLAMP_MAX"
]

@export var attribute_id: String = ""
@export var operation: Operation = Operation.ADD
@export var magnitude: float = 0.0
## Опциональный ключ для динамического переопределения величины через PFGameplayEffectSpec.set_magnitude().
@export var set_by_caller_key: String = ""
@export var priority: int = 0
@export var required_tags: PackedStringArray = PackedStringArray()
@export var blocked_tags: PackedStringArray = PackedStringArray()
@export var scale_by_stacks: bool = true
@export var metadata: Dictionary = {}


func validate() -> Array[String]:
	var errs: Array[String] = []
	if attribute_id.strip_edges().is_empty():
		errs.append("PFAttributeModifier: attribute_id must not be empty.")
	if is_nan(magnitude) or is_inf(magnitude):
		errs.append("PFAttributeModifier '%s': magnitude is NaN/Inf." % attribute_id)
	if operation == Operation.DIVIDE and absf(magnitude) <= 0.000001 and set_by_caller_key.is_empty():
		errs.append("PFAttributeModifier '%s': DIVIDE magnitude cannot be 0." % attribute_id)
	return errs


static func make(
	p_attr: String,
	p_op: Operation,
	p_mag: float,
	p_priority: int = 0,
	p_sbc_key: String = "",
	p_scale_stacks: bool = true
) -> PFAttributeModifier:
	var m := PFAttributeModifier.new()
	m.attribute_id = p_attr
	m.operation = p_op
	m.magnitude = p_mag
	m.priority = p_priority
	m.set_by_caller_key = p_sbc_key
	m.scale_by_stacks = p_scale_stacks
	return m
