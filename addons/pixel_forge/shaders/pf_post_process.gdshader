shader_type canvas_item;
render_mode unshaded;

// Стек постобработки Pixel Forge:
// 1) Пиксельные волновые искажения и хроматический сдвиг
// 2) Пиксельный 9-tap Bloom
// 3) Цветокоррекция (яркость, контраст, насыщенность, гамма, split-tone)
// 4) Квантованная виньетка и scanlines
// 5) Ordered Bayer 4x4 дизеринг + ограничение палитры (LUT) или ступенчатое квантование
// 6) Режим аудита силуэтов (Grayscale Audit)

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;

uniform vec2 virtual_resolution = vec2(480.0, 270.0);
uniform float anim_time = 0.0;

uniform float distortion_amount : hint_range(0.0, 6.0) = 0.0;
uniform float distortion_freq : hint_range(0.5, 40.0) = 14.0;
uniform float distortion_speed : hint_range(0.0, 12.0) = 3.0;
uniform float chromatic_px : hint_range(0.0, 4.0) = 0.0;

uniform float bloom_intensity : hint_range(0.0, 2.0) = 0.32;
uniform float bloom_threshold : hint_range(0.2, 1.0) = 0.66;
uniform float bloom_radius_px : hint_range(1.0, 6.0) = 2.0;

uniform float brightness : hint_range(-0.5, 0.5) = 0.0;
uniform float contrast : hint_range(0.4, 2.0) = 1.04;
uniform float saturation : hint_range(0.0, 2.0) = 1.04;
uniform float gamma : hint_range(0.4, 2.2) = 1.0;
uniform vec4 shadow_tint : source_color = vec4(0.10, 0.14, 0.28, 1.0);
uniform vec4 highlight_tint : source_color = vec4(1.0, 0.90, 0.74, 1.0);
uniform float split_tone_strength : hint_range(0.0, 0.6) = 0.14;

uniform float dither_strength : hint_range(0.0, 1.0) = 0.14;
uniform float color_levels : hint_range(2.0, 64.0, 1.0) = 24.0;
uniform bool palette_enabled = false;
uniform sampler2D palette_tex : filter_nearest, repeat_disable;
uniform int palette_size = 4;

uniform float vignette_strength : hint_range(0.0, 1.0) = 0.26;
uniform float vignette_steps : hint_range(2.0, 10.0, 1.0) = 5.0;
uniform vec4 vignette_color : source_color = vec4(0.03, 0.04, 0.09, 1.0);
uniform float scanline_strength : hint_range(0.0, 0.6) = 0.0;
uniform bool grayscale_audit = false;

float bayer4x4(vec2 ipx) {
	int x = int(mod(ipx.x, 4.0));
	int y = int(mod(ipx.y, 4.0));
	int idx = y * 4 + x;
	if (idx == 0) return 0.0 / 16.0;
	if (idx == 1) return 8.0 / 16.0;
	if (idx == 2) return 2.0 / 16.0;
	if (idx == 3) return 10.0 / 16.0;
	if (idx == 4) return 12.0 / 16.0;
	if (idx == 5) return 4.0 / 16.0;
	if (idx == 6) return 14.0 / 16.0;
	if (idx == 7) return 6.0 / 16.0;
	if (idx == 8) return 3.0 / 16.0;
	if (idx == 9) return 11.0 / 16.0;
	if (idx == 10) return 1.0 / 16.0;
	if (idx == 11) return 9.0 / 16.0;
	if (idx == 12) return 15.0 / 16.0;
	if (idx == 13) return 7.0 / 16.0;
	if (idx == 14) return 13.0 / 16.0;
	return 5.0 / 16.0;
}

vec3 bright_pass(vec3 c, float thr) {
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float w = clamp((lum - thr) / max(1.0 - thr, 0.05), 0.0, 1.0);
	return c * w;
}

void fragment() {
	vec2 vres = max(virtual_resolution, vec2(16.0));
	vec2 px_uv = 1.0 / vres;
	vec2 vpx = floor(SCREEN_UV * vres);

	vec2 uv = SCREEN_UV;
	if (distortion_amount > 0.001) {
		float wave = floor(sin(SCREEN_UV.y * distortion_freq + anim_time * distortion_speed) * distortion_amount + 0.5);
		uv.x += wave * px_uv.x;
	}
	uv = clamp(uv, vec2(0.001), vec2(0.999));

	vec3 col = texture(screen_tex, uv).rgb;
	if (chromatic_px > 0.01) {
		float off_x = floor(chromatic_px + 0.5) * px_uv.x;
		col.r = texture(screen_tex, clamp(uv + vec2(off_x, 0.0), vec2(0.001), vec2(0.999))).r;
		col.b = texture(screen_tex, clamp(uv - vec2(off_x, 0.0), vec2(0.001), vec2(0.999))).b;
	}

	if (bloom_intensity > 0.005) {
		vec2 r = floor(bloom_radius_px + 0.5) * px_uv;
		vec3 acc = bright_pass(col, bloom_threshold) * 0.24;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(r.x, 0.0), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.12;
		acc += bright_pass(texture(screen_tex, clamp(uv - vec2(r.x, 0.0), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.12;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(0.0, r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.12;
		acc += bright_pass(texture(screen_tex, clamp(uv - vec2(0.0, r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.12;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(r.x, r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.07;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(-r.x, r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.07;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(r.x, -r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.07;
		acc += bright_pass(texture(screen_tex, clamp(uv + vec2(-r.x, -r.y), vec2(0.001), vec2(0.999))).rgb, bloom_threshold) * 0.07;
		col += acc * bloom_intensity;
	}

	// Цветокоррекция и сплит-тонирование
	col = (col - 0.5) * contrast + 0.5 + brightness;
	float luma = clamp(dot(col, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
	col = mix(vec3(luma), col, saturation);
	col = pow(clamp(col, vec3(0.0), vec3(1.0)), vec3(1.0 / max(gamma, 0.1)));
	if (split_tone_strength > 0.001) {
		vec3 split_target = mix(shadow_tint.rgb, highlight_tint.rgb, luma);
		col = mix(col, col * 0.55 + split_target * 0.55, split_tone_strength);
	}

	// Виньетка с квантованием
	if (vignette_strength > 0.005) {
		vec2 d = (SCREEN_UV - 0.5) * 2.0;
		float raw_v = clamp((length(d) - 0.58) / 0.85, 0.0, 1.0);
		float q_v = floor(raw_v * vignette_steps) / vignette_steps;
		col = mix(col, vignette_color.rgb, q_v * vignette_strength);
	}

	// Опциональные scanlines строго по строкам виртуальной сетки
	if (scanline_strength > 0.005) {
		float line_odd = mod(vpx.y, 2.0);
		col *= 1.0 - line_odd * scanline_strength;
	}

	// Ordered Bayer 4x4 дизеринг + палитра или ступенчатое квантование
	float bayer = bayer4x4(vpx) - 0.5;
	if (palette_enabled && palette_size > 1) {
		vec3 dithered = clamp(col + bayer * dither_strength * 0.48, vec3(0.0), vec3(1.0));
		vec3 best_col = texelFetch(palette_tex, ivec2(0, 0), 0).rgb;
		float best_dist = 999.0;
		for (int i = 0; i < 16; i++) {
			if (i >= palette_size) {
				break;
			}
			vec3 pc = texelFetch(palette_tex, ivec2(i, 0), 0).rgb;
			vec3 diff = dithered - pc;
			float dist = dot(diff, vec3(0.35, 0.55, 0.25) * diff);
			if (dist < best_dist) {
				best_dist = dist;
				best_col = pc;
			}
		}
		col = best_col;
	} else if (dither_strength > 0.005 || color_levels < 60.0) {
		float lv = max(2.0, color_levels);
		col = clamp(floor(clamp(col + bayer * (dither_strength / lv) * 2.2, 0.0, 1.0) * lv + 0.5) / lv, 0.0, 1.0);
	}

	if (grayscale_audit) {
		float gray = dot(col, vec3(0.299, 0.587, 0.114));
		col = vec3(gray);
	}

	COLOR = vec4(col, 1.0);
}
