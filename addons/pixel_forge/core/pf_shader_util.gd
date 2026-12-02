@tool
class_name PFShaderUtil
extends RefCounted
## Кеширующий загрузчик .gdshader-файлов Pixel Forge (работает и без предварительного реимпорта редактором).

static var _shader_cache: Dictionary = {}


static func get_shader(res_path: String) -> Shader:
	if _shader_cache.has(res_path):
		var cached: Shader = _shader_cache[res_path] as Shader
		if is_instance_valid(cached):
			return cached
	var sh: Shader = null
	if FileAccess.file_exists(res_path):
		var code: String = FileAccess.get_file_as_string(res_path)
		if code != "":
			sh = Shader.new()
			sh.code = code
	if sh == null and ResourceLoader.exists(res_path):
		sh = ResourceLoader.load(res_path) as Shader
	if sh != null:
		_shader_cache[res_path] = sh
	return sh


static func make_material(res_path: String) -> ShaderMaterial:
	var sh: Shader = get_shader(res_path)
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat
