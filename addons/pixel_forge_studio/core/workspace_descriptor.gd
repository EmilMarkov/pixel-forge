@tool
class_name PFStudioWorkspaceDescriptor
extends RefCounted
## Декларативное описание рабочего пространства Studio (§16).

var workspace_id: String = ""
var display_name: String = ""
var icon_name: String = "Tools"
var category: String = "Core"
var sort_order: int = 100
var description: String = ""
var required_modules: PackedStringArray = PackedStringArray()
var factory: Callable = Callable() # func(ctx: Object) -> Control
var default_layout_preset: String = "Standard"
var supported_resource_types: PackedStringArray = PackedStringArray()
var capabilities: Dictionary = {} # e.g. {"has_timeline": true, "has_preview": true, "uses_left_browser": true, "uses_right_inspector": true, "uses_bottom_panel": true}


static func make(
	p_id: String,
	p_name: String,
	p_order: int,
	p_factory: Callable,
	p_required_modules: PackedStringArray = PackedStringArray(),
	p_supported_types: PackedStringArray = PackedStringArray(),
	p_default_layout: String = "Standard",
	p_caps: Dictionary = {},
	p_desc: String = "",
	p_icon: String = "Tools"
) -> PFStudioWorkspaceDescriptor:
	var d := PFStudioWorkspaceDescriptor.new()
	d.workspace_id = p_id
	d.display_name = p_name
	d.sort_order = p_order
	d.factory = p_factory
	d.required_modules = p_required_modules
	d.supported_resource_types = p_supported_types
	d.default_layout_preset = p_default_layout
	d.capabilities = p_caps.duplicate(true)
	d.description = p_desc
	d.icon_name = p_icon
	return d


func supports_resource_type(type_name: String) -> bool:
	if type_name == "":
		return false
	for t in supported_resource_types:
		if String(t) == type_name:
			return true
	return false


func to_dict() -> Dictionary:
	return {
		"workspace_id": workspace_id,
		"display_name": display_name,
		"icon_name": icon_name,
		"category": category,
		"sort_order": sort_order,
		"description": description,
		"required_modules": Array(required_modules),
		"default_layout_preset": default_layout_preset,
		"supported_resource_types": Array(supported_resource_types),
		"capabilities": capabilities.duplicate(true),
	}
