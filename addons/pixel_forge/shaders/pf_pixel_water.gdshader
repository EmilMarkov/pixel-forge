shader_type canvas_item;

// Pixel Forge — Pixel-Quantized Underwater Refraction & Caustics Shader (4.3 Pixel Water Engine)
// Преломляет подводную часть сцены с целым пиксельным сдвигом, накладывает градиент глубины
// и анимированные квантованные каустики света.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;

uniform vec2 virtual_resolution = vec2(480.0, 270.0);
uniform vec2 water_size_px = vec2(240.0, 48.0);
uniform float refraction_px : hint_range(0.0, 6.0) = 2.0;
uniform float wave_speed : hint_range(0.0, 10.0) = 2.4;
uniform float wave_freq : hint_range(0.05, 1.0) = 0.28;

uniform vec4 shallow_color : source_color = vec4(0.14, 0.30, 0.42, 0.56);
uniform vec4 deep_color : source_color = vec4(0.05, 0.10, 0.20, 0.86);
uniform vec4 caustic_color : source_color = vec4(0.54, 0.86, 0.92, 0.28);
uniform float caustic_strength : hint_range(0.0, 1.0) = 0.38;
uniform bool enable_refraction = true;

void fragment() {
	vec2 px_pos = floor(UV * max(vec2(1.0), water_size_px));
	float depth_u = clamp(UV.y, 0.0, 1.0);

	// Квантованный сдвиг преломления
	float ripple = sin(px_pos.y * wave_freq + TIME * wave_speed) + 0.5 * cos(px_pos.x * (wave_freq * 0.6) - TIME * wave_speed * 0.7);
	vec2 shift_px = vec2(round(ripple * refraction_px * (0.35 + 0.65 * depth_u)), 0.0);

	vec3 bg_rgb = shallow_color.rgb;
	if (enable_refraction) {
		vec2 suv = clamp(SCREEN_UV + shift_px / max(vec2(1.0), virtual_resolution), vec2(0.001), vec2(0.999));
		bg_rgb = texture(screen_tex, suv).rgb;
	}

	// Поглощение света с глубиной
	vec4 water_tint = mix(shallow_color, deep_color, pow(depth_u, 0.82));
	vec3 col = mix(bg_rgb, water_tint.rgb, water_tint.a);

	// Пиксельные каустики в верхней трети толщи воды
	float c_mask = clamp(1.0 - depth_u * 1.45, 0.0, 1.0);
	if (caustic_strength > 0.01 && c_mask > 0.02) {
		float w1 = sin(px_pos.x * 0.24 + TIME * 2.1 + sin(px_pos.y * 0.32));
		float w2 = cos(px_pos.x * 0.19 - TIME * 1.65 + px_pos.y * 0.22);
		float ridge = smoothstep(0.58, 0.86, abs(w1 * w2));
		float q_caustic = step(0.5, ridge);
		col = mix(col, caustic_color.rgb, q_caustic * caustic_color.a * caustic_strength * c_mask);
	}

	COLOR = vec4(col, 1.0);
}
