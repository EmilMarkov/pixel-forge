shader_type canvas_item;
render_mode unshaded;

// Система пиксельных отражений Pixel Forge (вода, лужи, зеркала).
// Использует unshaded + hint_screen_texture + квантованную по пиксельной сетке рябь волн.

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;

uniform int reflection_mode = 0; // 0 = вода/лужа, 1 = вертикальное зеркало, 2 = рамка со смещением
uniform vec2 surface_origin_uv = vec2(0.0, 0.7);
uniform vec2 surface_size_uv = vec2(1.0, 0.3);
uniform vec2 surface_size_px = vec2(480.0, 84.0);
uniform float reflection_scale_y : hint_range(0.2, 2.0) = 0.92;

uniform float wave_amp_px : hint_range(0.0, 8.0) = 2.0;
uniform float wave_freq : hint_range(0.05, 2.0) = 0.42;
uniform float wave_speed : hint_range(0.0, 12.0) = 2.6;

uniform float reflection_opacity : hint_range(0.0, 1.0) = 0.80;
uniform float brightness : hint_range(0.2, 2.5) = 1.08;
uniform vec4 tint_color : source_color = vec4(0.08, 0.16, 0.28, 1.0);
uniform float tint_mix : hint_range(0.0, 1.0) = 0.32;
uniform vec4 shoreline_color : source_color = vec4(0.55, 0.78, 0.98, 0.85);
uniform float shoreline_px : hint_range(0.0, 4.0) = 1.0;
uniform float depth_fade : hint_range(0.0, 1.0) = 0.38;

uniform bool puddle_mask = false;
uniform bool mirror_right_edge = false;
uniform vec2 mirror_offset_uv = vec2(0.0, -0.15);
uniform float anim_time = 0.0;

void fragment() {
	vec2 size_px = max(surface_size_px, vec2(1.0));
	vec2 px = floor(UV * size_px);

	if (puddle_mask) {
		vec2 norm_p = (px + 0.5) / size_px * 2.0 - 1.0;
		float edge_n = sin(px.x * 0.45) * 0.08 + cos(px.y * 0.65) * 0.06;
		if (dot(norm_p, norm_p) + edge_n > 0.92) {
			discard;
		}
	}

	vec2 uv_per_px = surface_size_uv / size_px;
	float w1 = sin(px.y * wave_freq + anim_time * wave_speed);
	float w2 = cos((px.y * 0.55 + px.x * 0.18) * wave_freq * 1.6 - anim_time * (wave_speed * 0.72));
	float wave_px = floor((w1 * 0.65 + w2 * 0.35) * wave_amp_px + 0.5);

	vec2 ref_uv = SCREEN_UV;
	if (reflection_mode == 0) {
		float dy = SCREEN_UV.y - surface_origin_uv.y;
		ref_uv = vec2(
			SCREEN_UV.x + wave_px * uv_per_px.x,
			surface_origin_uv.y - dy * reflection_scale_y
		);
	} else if (reflection_mode == 1) {
		if (mirror_right_edge) {
			float edge_x = surface_origin_uv.x + surface_size_uv.x;
			float dx = edge_x - SCREEN_UV.x;
			ref_uv = vec2(edge_x + dx, SCREEN_UV.y + wave_px * uv_per_px.y * 0.35);
		} else {
			float dx = SCREEN_UV.x - surface_origin_uv.x;
			ref_uv = vec2(surface_origin_uv.x - dx, SCREEN_UV.y + wave_px * uv_per_px.y * 0.35);
		}
	} else {
		ref_uv = SCREEN_UV + mirror_offset_uv + vec2(wave_px * uv_per_px.x * 0.4, 0.0);
	}

	float valid = step(0.002, ref_uv.x) * step(ref_uv.x, 0.998) * step(0.002, ref_uv.y) * step(ref_uv.y, 0.998);
	vec3 sampled = texture(screen_tex, clamp(ref_uv, vec2(0.002), vec2(0.998))).rgb * brightness;
	sampled = mix(tint_color.rgb, sampled, valid);

	// Ступенчатое затухание по глубине воды (квантованные 4 шага без плавной грязи)
	float q_depth = floor(clamp(UV.y, 0.0, 0.999) * 4.0) / 4.0;
	float depth_tint = mix(tint_mix, clamp(tint_mix + depth_fade, 0.0, 0.95), q_depth);
	vec3 water_col = mix(sampled, tint_color.rgb, depth_tint);

	// Редкие горизонтальные блики 1px на гребнях ряби
	float shimmer_band = step(0.90, abs(w1 * 0.6 + w2 * 0.4)) * step(0.55, fract(sin(px.x * 0.37 + px.y * 1.91 + floor(anim_time * 4.0) * 0.23) * 43.17));
	water_col += shoreline_color.rgb * shimmer_band * 0.14 * (1.0 - q_depth * 0.6);

	// Чёткая кромка берега / рамы зеркала
	float shore_mask = 0.0;
	if (reflection_mode == 0 && shoreline_px > 0.01) {
		shore_mask = 1.0 - step(shoreline_px, px.y);
		if (puddle_mask) {
			vec2 norm_p2 = (px + 0.5) / size_px * 2.0 - 1.0;
			shore_mask = step(0.76, dot(norm_p2, norm_p2));
		}
	} else if (reflection_mode != 0 && shoreline_px > 0.01) {
		float edge_d = min(min(px.x, size_px.x - 1.0 - px.x), min(px.y, size_px.y - 1.0 - px.y));
		shore_mask = 1.0 - step(shoreline_px, edge_d);
	}

	water_col = mix(water_col, shoreline_color.rgb, shore_mask * shoreline_color.a);
	float alpha = mix(reflection_opacity, max(reflection_opacity, shoreline_color.a), shore_mask);
	COLOR = vec4(water_col, alpha);
}
