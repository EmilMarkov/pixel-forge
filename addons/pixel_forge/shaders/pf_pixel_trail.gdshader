shader_type canvas_item;

// Pixel Forge — Pixelated Afterimage & Energy Trail Dissolve Shader (3.3 Advanced Trails 2D)
// Режим 0 (Sprite Afterimage): ступенчатая пикселизация, 3-цветный градиент по возрасту и Bayer 4x4 растворение.
// Режим 1 (Motion Ribbon): шлейф/лента по UV (UV.x = длина от головы 0 до хвоста 1, UV.y = поперёк ширины).

uniform int trail_mode = 0; // 0 = sprite afterimage, 1 = motion ribbon
uniform float age_norm : hint_range(0.0, 1.0) = 0.0;
uniform float pixel_step_px : hint_range(1.0, 6.0, 1.0) = 1.0;
uniform float dissolve_strength : hint_range(0.0, 1.0) = 0.85;
uniform float opacity : hint_range(0.0, 1.0) = 0.78;
uniform float energy_boost : hint_range(0.5, 2.2) = 1.18;

uniform vec4 color_start : source_color = vec4(0.84, 1.0, 0.96, 1.0);
uniform vec4 color_mid : source_color = vec4(0.36, 0.86, 0.80, 1.0);
uniform vec4 color_end : source_color = vec4(0.16, 0.30, 0.56, 1.0);
uniform float core_line_strength : hint_range(0.0, 1.0) = 0.65;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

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

vec3 sample_gradient(float t) {
	float u = clamp(t, 0.0, 1.0);
	if (u < 0.45) {
		return mix(color_start.rgb, color_mid.rgb, u / 0.45);
	}
	return mix(color_mid.rgb, color_end.rgb, (u - 0.45) / 0.55);
}

void fragment() {
	if (trail_mode == 0) {
		vec2 px = TEXTURE_PIXEL_SIZE;
		float step_p = max(1.0, floor(pixel_step_px));
		vec2 cell = floor((UV / px) / step_p);
		vec2 q_uv = (cell * step_p + vec2(step_p * 0.5)) * px;
		vec4 src = texture(TEXTURE, clamp(q_uv, vec2(0.0), vec2(1.0)));
		if (src.a < 0.35) {
			discard;
		}
		float pat = mix(hash12(cell + vec2(7.0, 13.0)), bayer4(cell), 0.55);
		float cut = age_norm * dissolve_strength;
		if (pat < cut) {
			discard;
		}
		vec3 tint = sample_gradient(age_norm);
		float luma = dot(src.rgb, vec3(0.299, 0.587, 0.114));
		vec3 rgb = tint * (0.68 + 0.48 * luma) * energy_boost;
		float a = clamp((1.0 - age_norm * 0.82) * opacity, 0.0, 1.0);
		COLOR = vec4(rgb, a);
	} else {
		// Motion Ribbon: UV.x = 0 (голова шлейфа) -> 1 (хвост), UV.y = 0..1 по ширине
		vec2 grid_p = floor(FRAGCOORD.xy / max(1.0, floor(pixel_step_px)));
		float along = clamp(UV.x, 0.0, 1.0);
		float across = abs(UV.y - 0.5) * 2.0; // 0 в центре, 1 на краю
		float edge_mask = 1.0 - smoothstep(0.65, 1.0, across);
		float tail_fade = clamp(1.0 - along, 0.0, 1.0);
		float b = bayer4(grid_p);
		float h = hash12(grid_p + vec2(floor(along * 12.0), 5.0));
		float pat = mix(b, h, 0.35);
		float density = tail_fade * edge_mask;
		if (dissolve_strength > 0.01 && density < pat * dissolve_strength * 0.85) {
			discard;
		}
		vec3 rgb = sample_gradient(along);
		float core = (1.0 - smoothstep(0.0, 0.32, across)) * tail_fade * core_line_strength;
		rgb = mix(rgb, color_start.rgb * 1.25, core) * energy_boost;
		float a = clamp(density * opacity, 0.0, 1.0);
		if (a < 0.03) {
			discard;
		}
		COLOR = vec4(rgb, a);
	}
}
