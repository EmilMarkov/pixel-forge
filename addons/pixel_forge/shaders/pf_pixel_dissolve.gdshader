shader_type canvas_item;

// Pixel Forge — Pixel-Grid Cellular & Bayer Dissolve Shader (3.1 Pixel VFX Studio)
// Растворяет любой Sprite2D / CanvasItem строго по пиксельной сетке с горящей кромкой
// и опциональным направленным фронтом (снизу вверх, сбоку и т.д.).

uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float pixel_cell_px : hint_range(1.0, 6.0, 1.0) = 1.0;
uniform float edge_width : hint_range(0.0, 0.35) = 0.12;
uniform vec4 edge_color : source_color = vec4(0.55, 0.96, 0.90, 1.0);
uniform vec4 edge_hot_color : source_color = vec4(1.0, 0.95, 0.80, 1.0);
uniform float edge_boost : hint_range(1.0, 2.5) = 1.45;
uniform vec2 sweep_direction = vec2(0.0, -1.0); // (0,-1) = растворяется снизу вверх
uniform float sweep_weight : hint_range(0.0, 0.85) = 0.45;
uniform float bayer_mix : hint_range(0.0, 1.0) = 0.38;
uniform float noise_seed = 17.0;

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

void fragment() {
	vec4 base = texture(TEXTURE, UV) * COLOR;
	if (base.a < 0.05) {
		discard;
	}
	if (dissolve_amount <= 0.001) {
		COLOR = base;
	} else {
		vec2 cell = floor((UV / TEXTURE_PIXEL_SIZE) / max(1.0, pixel_cell_px));
		float h = hash12(cell + vec2(noise_seed, noise_seed * 0.73));
		float b = bayer4(cell);
		float pattern = mix(h, b, bayer_mix);

		float dir_len = length(sweep_direction);
		float sweep = 0.5;
		if (dir_len > 0.001) {
			vec2 ndir = sweep_direction / dir_len;
			sweep = clamp(dot(UV - vec2(0.5), ndir) + 0.5, 0.0, 1.0);
		}
		float threshold_map = mix(pattern, sweep, sweep_weight);
		float cut = dissolve_amount * (1.0 + edge_width);

		if (threshold_map < cut - edge_width) {
			discard;
		} else if (threshold_map < cut && edge_width > 0.001) {
			float edge_t = clamp((threshold_map - (cut - edge_width)) / edge_width, 0.0, 1.0);
			vec3 ec = mix(edge_hot_color.rgb, edge_color.rgb, edge_t) * edge_boost;
			COLOR = vec4(ec, base.a);
		} else {
			COLOR = base;
		}
	}
}
