@tool
class_name PFAttributeDefinition
extends Resource
## Декларативное описание игрового атрибута (Pixel Forge v5.0).
## Полностью неизменяемый Resource — разделяется между любым числом акторов без общего runtime-состояния.

enum MaxChangePolicy {
	PRESERVE_CURRENT = 0,
	PRESERVE_PERCENTAGE = 1,
	PRESERVE_MISSING = 2,
	CLAMP_ONLY = 3,
}

@export var attribute_id: String = ""
@export var display_name: String = ""
@export var is_consumable_resource: bool = false
@export var default_value: float = 0.0
@export var min_value: float = 0.0
@export var use_min_clamp: bool = true
@export var max_value: float = 100.0
@export var use_max_clamp: bool = false
@export var min_attribute_id: String = ""
@export var max_attribute_id: String = ""
@export var max_change_policy: MaxChangePolicy = MaxChangePolicy.CLAMP_ONLY
@export_range(0.000001, 0.1, 0.00001) var precision_epsilon: float = 0.00001
@export var metadata: Dictionary = {}


func validate() -> Array[String]:
	var errs: Array[String] = []
	var aid: String = attribute_id.strip_edges()
	if aid.is_empty():
		errs.append("PFAttributeDefinition: attribute_id must not be empty.")
	if is_nan(default_value) or is_inf(default_value):
		errs.append("PFAttributeDefinition '%s': default_value is NaN/Inf." % aid)
	if use_min_clamp and use_max_clamp and min_attribute_id.is_empty() and max_attribute_id.is_empty():
		if min_value > max_value:
			errs.append("PFAttributeDefinition '%s': min_value (%.2f) > max_value (%.2f)." % [aid, min_value, max_value])
	if min_attribute_id != "" and min_attribute_id == aid:
		errs.append("PFAttributeDefinition '%s': self-referential min_attribute_id." % aid)
	if max_attribute_id != "" and max_attribute_id == aid:
		errs.append("PFAttributeDefinition '%s': self-referential max_attribute_id." % aid)
	return errs


static func make(
	p_id: String,
	p_default: float,
	p_min: float = 0.0,
	p_max: float = 0.0,
	p_use_max: bool = false,
	p_max_attr: String = "",
	p_consumable: bool = false,
	p_max_policy: MaxChangePolicy = MaxChangePolicy.CLAMP_ONLY,
	p_display_name: String = ""
) -> PFAttributeDefinition:
	var d := PFAttributeDefinition.new()
	d.attribute_id = p_id
	d.display_name = p_display_name if p_display_name != "" else p_id.capitalize()
	d.default_value = p_default
	d.min_value = p_min
	d.use_min_clamp = true
	d.max_value = p_max
	d.use_max_clamp = p_use_max or (p_max_attr != "")
	d.max_attribute_id = p_max_attr
	d.is_consumable_resource = p_consumable
	d.max_change_policy = p_max_policy
	return d
