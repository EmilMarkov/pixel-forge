shader_type canvas_item;

// Pixel Forge — Pixel-Quantized Shockwave & Screen-Space Refraction Ring (3.1 Pixel VFX Studio)
// Рисует резкое пиксельное кольцо ударной волны + опциональное квантованное преломление фона
// без размытия и субпиксельной каши.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float ring_thickness : hint_range(0.01, 0.25) = 0.065;
uniform float distortion_px : hint_range(0.0, 10.0) = 2.5;
uniform float pixel_grid_px : hint_range(1.0, 4.0, 1.0) = 1.0;
uniform vec2 virtual_resolution = vec2(480.0, 270.0);

uniform vec4 ring_color : source_color = vec4(0.55, 0.96, 0.90, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.84, 1.0);
uniform float ring_opacity : hint_range(0.0, 1.0) = 0.86;
uniform bool enable_refraction = true;
uniform bool enable_double_ring = false;
uniform float dither_fade : hint_range(0.0, 1.0) = 0.65;

float bayer4(vec2 px_coord) {
	int x = int(mod(floor(px_coord.x), 4.0));
	int y = int(mod(floor(px_coord.y), 4.0));
	int idx = y * 4 + x;
	const float m[16] = float[16](
		0.0, 8.0, 2.0, 10.0,
		12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0,
		15.0, 7.0, 13.0, 5.0
	);
	return (m[idx] + 0.5) / 16.0;
}

void fragment() {
	vec2 quad_px = floor(UV / TEXTURE_PIXEL_SIZE / max(1.0, pixel_grid_px)) * max(1.0, pixel_grid_px);
	vec2 q_uv = (quad_px + vec2(0.5)) * TEXTURE_PIXEL_SIZE;
	vec2 centered = q_uv - vec2(0.5);
	float dist = length(centered) * 2.0; // 0 в центре, 1 у кромки прямоугольника

	float r_cur = mix(0.05, 0.96, progress);
	float fade = clamp(1.0 - progress, 0.0, 1.0);
	float fade_curve = fade * fade;

	float half_w = max(0.012, ring_thickness * (0.55 + 0.45 * fade));
	float d_ring = abs(dist - r_cur);
	float band = 1.0 - smoothstep(half_w * 0.28, half_w, d_ring);

	float inner_band = 0.0;
	if (enable_double_ring) {
		float r2 = max(0.03, r_cur * 0.72);
		float d2 = abs(dist - r2);
		inner_band = (1.0 - smoothstep(half_w * 0.25, half_w * 0.75, d2)) * 0.72;
	}

	float total_band = clamp(max(band, inner_band), 0.0, 1.0);
	if (total_band <= 0.02 || dist > 0.99 || fade <= 0.005) {
		discard;
	}

	// Упорядоченный Bayer-дизеринг на затухающем хвосте кольца
	float b = bayer4(quad_px);
	float eff_alpha = total_band * fade_curve;
	if (dither_fade > 0.01 && eff_alpha < b * dither_fade * 0.65) {
		discard;
	}

	vec2 dir = dist > 0.0001 ? normalize(centered) : vec2(1.0, 0.0);
	vec4 out_col = vec4(0.0);

	if (enable_refraction && distortion_px > 0.05) {
		vec2 shift_px = round(dir * distortion_px * total_band * fade);
		vec2 uv_off = shift_px / max(vec2(1.0), virtual_resolution);
		vec4 bg = texture(screen_tex, clamp(SCREEN_UV - uv_off, vec2(0.001), vec2(0.999)));
		float core_mix = smoothstep(0.68, 0.96, band) * fade;
		vec3 tint = mix(ring_color.rgb, core_color.rgb, core_mix);
		float blend_amt = clamp(total_band * ring_opacity * (0.45 + 0.55 * fade), 0.0, 0.92);
		out_col = vec4(mix(bg.rgb, tint, blend_amt), 1.0);
	} else {
		float core_mix = smoothstep(0.66, 0.95, band) * fade;
		vec3 tint = mix(ring_color.rgb, core_color.rgb, core_mix);
		float a = clamp(total_band * ring_opacity * fade, 0.0, 1.0);
		out_col = vec4(tint, a);
	}

	COLOR = out_col;
}
