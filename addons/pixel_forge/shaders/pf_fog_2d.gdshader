shader_type canvas_item;
render_mode unshaded;

// Квантованный 2D объёмный туман / дым / стелющаяся дымка Pixel Forge.
// Вычисляется на дискретной пиксельной сетке с Ordered Bayer 2x2 дизерингом на границах слоёв.

uniform vec2 area_size_px = vec2(480.0, 96.0);
uniform float pixel_block_size : hint_range(1.0, 8.0, 1.0) = 2.0;
uniform vec4 fog_color : source_color = vec4(0.58, 0.72, 0.90, 0.42);
uniform vec4 fog_shadow_color : source_color = vec4(0.18, 0.24, 0.38, 0.28);
uniform vec2 drift_velocity = vec2(12.0, -2.0);
uniform float noise_scale : hint_range(0.01, 0.25) = 0.055;
uniform float density : hint_range(0.0, 2.0) = 0.85;
uniform float threshold : hint_range(0.0, 0.9) = 0.34;
uniform float band_steps : hint_range(2.0, 8.0, 1.0) = 4.0;
uniform float ground_hug : hint_range(0.0, 2.0) = 0.65;
uniform float top_fade : hint_range(0.0, 1.0) = 0.45;
uniform float anim_time = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = value_noise(p) * 0.64;
	v += value_noise(p * 2.07 + vec2(7.3, 13.1)) * 0.36;
	return v;
}

float bayer2x2(vec2 ipx) {
	int x = int(mod(ipx.x, 2.0));
	int y = int(mod(ipx.y, 2.0));
	int idx = y * 2 + x;
	if (idx == 0) return 0.0;
	if (idx == 1) return 0.5;
	if (idx == 2) return 0.75;
	return 0.25;
}

void fragment() {
	vec2 grid_px = floor(UV * max(area_size_px, vec2(1.0)) / max(pixel_block_size, 1.0));
	vec2 sample_pos = grid_px * noise_scale - (drift_velocity / max(pixel_block_size, 1.0)) * noise_scale * anim_time;

	float n1 = fbm2(sample_pos);
	float n2 = fbm2(sample_pos * 1.45 + vec2(anim_time * 0.06, -anim_time * 0.03));
	float n = n1 * 0.65 + n2 * 0.35;

	float vert = clamp((UV.y - top_fade * 0.25) / max(1.0 - top_fade * 0.25, 0.05), 0.0, 1.0);
	float hug_profile = mix(1.0, pow(vert, ground_hug), clamp(ground_hug, 0.0, 1.0));
	float top_cut = smoothstep(0.0, max(top_fade, 0.01), UV.y);
	float val = clamp((n * hug_profile * top_cut - threshold) * density * 1.55, 0.0, 1.0);

	float bayer = (bayer2x2(grid_px) - 0.375) * 0.22;
	float q = clamp(floor((val + bayer) * band_steps) / band_steps, 0.0, 1.0);
	if (q <= 0.001) {
		discard;
	}

	vec4 col = mix(fog_shadow_color, fog_color, q);
	COLOR = vec4(col.rgb, col.a * q);
}
