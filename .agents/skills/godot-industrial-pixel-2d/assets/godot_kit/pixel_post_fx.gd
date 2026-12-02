class_name PixelPostFx
extends CanvasLayer
## Автономный слой постобработки (layer 5 — выше мира, ниже HUD).
## Поддерживает мягкий mip-bloom, раздельное тонирование теней/светов, виньетку
## и ч/б режим проверки контраста силуэтов (set_grayscale(true)).

const SHADER_CODE := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float bloom = 0.42;
uniform float threshold = 0.62;
uniform float gamma = 0.95;
uniform float contrast = 1.05;
uniform float saturation = 1.06;
uniform float vignette = 0.30;
uniform vec3 shadow_tint = vec3(0.84, 0.93, 1.04);
uniform vec3 light_tint = vec3(1.04, 0.99, 0.92);
uniform vec3 bloom_tint = vec3(1.0, 0.90, 0.74);
uniform float enabled = 1.0;
uniform float grayscale = 0.0;

vec3 bright(vec2 uv, float lod, vec2 px) {
	float s = exp2(lod) * 0.5;
	vec3 a = textureLod(screen_tex, uv + vec2(-s, -s) * px, lod).rgb;
	vec3 b = textureLod(screen_tex, uv + vec2(s, -s) * px, lod).rgb;
	vec3 c = textureLod(screen_tex, uv + vec2(-s, s) * px, lod).rgb;
	vec3 d = textureLod(screen_tex, uv + vec2(s, s) * px, lod).rgb;
	vec3 m = (a + b + c + d) * 0.25;
	float l = max(m.r, max(m.g, m.b));
	return m * smoothstep(threshold, threshold + 0.35, l);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 col = textureLod(screen_tex, uv, 0.0).rgb;
	if (enabled > 0.5) {
		vec3 bl = bright(uv, 1.0, px) * 0.30 + bright(uv, 2.0, px) * 0.34
			+ bright(uv, 3.0, px) * 0.24 + bright(uv, 4.0, px) * 0.12;
		col += bl * bloom_tint * bloom;
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		col *= mix(shadow_tint, light_tint, smoothstep(0.05, 0.55, lum));
		col = pow(max(col, vec3(0.0)), vec3(gamma));
		col = (col - 0.5) * contrast + 0.5;
		float g = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(g), col, saturation);
		vec2 d = (uv - 0.5) * vec2(1.0, 0.82);
		float v = smoothstep(0.38, 0.86, length(d) * 1.45);
		col *= 1.0 - v * vignette;
	}
	if (grayscale > 0.5) {
		float g2 = dot(col, vec3(0.299, 0.587, 0.114));
		col = vec3(g2);
	}
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
"""

var _mat: ShaderMaterial


func _ready() -> void:
	layer = 5
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	rect.material = _mat
	add_child(rect)


func set_enabled(v: bool) -> void:
	if _mat != null:
		_mat.set_shader_parameter("enabled", 1.0 if v else 0.0)


func set_grayscale(v: bool) -> void:
	if _mat != null:
		_mat.set_shader_parameter("grayscale", 1.0 if v else 0.0)


func apply_preset(cfg: Dictionary) -> void:
	if _mat == null:
		return
	for k in ["bloom", "threshold", "gamma", "contrast", "saturation", "vignette"]:
		if cfg.has(k):
			_mat.set_shader_parameter(k, float(cfg[k]))
	for ck in ["shadow_tint", "light_tint", "bloom_tint"]:
		if cfg.has(ck):
			var c := Color.from_string(String(cfg[ck]), Color.WHITE)
			_mat.set_shader_parameter(ck, Vector3(c.r, c.g, c.b))
