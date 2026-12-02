shader_type canvas_item;

// Пиксельное квантованное освещение в стиле Pixel Forge:
// ступенчатый свет по карте нормалей, имитация отражённого света (bounce), контурный блик (rim) и глубина.

uniform float cel_steps : hint_range(2.0, 10.0, 1.0) = 4.0;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.0;
uniform vec4 bounce_tint : source_color = vec4(0.18, 0.28, 0.42, 1.0);
uniform float bounce_strength : hint_range(0.0, 1.0) = 0.22;
uniform vec4 rim_color : source_color = vec4(0.75, 0.88, 1.0, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.28;
uniform float depth_bias : hint_range(-1.0, 1.0) = 0.0;
uniform bool pixel_snap_uv = false;

void fragment() {
	vec2 uv = UV;
	if (pixel_snap_uv) {
		vec2 tex_sz = vec2(textureSize(TEXTURE, 0));
		uv = (floor(UV * tex_sz) + 0.5) / tex_sz;
	}
	vec4 tex = texture(TEXTURE, uv);
	COLOR = tex * COLOR;
}

void light() {
	vec3 n = normalize(mix(vec3(0.0, 0.0, 1.0), NORMAL, clamp(normal_strength, 0.0, 1.5)));
	float ndotl = max(0.0, dot(n, LIGHT_DIRECTION));
	ndotl = clamp(ndotl + depth_bias * 0.12, 0.0, 1.0);

	// Сохраняем плавный Bayer-дизеринг радиуса источника без грубого двойного обреза,
	// квантуя направление света по карте нормалей (q_ndotl)
	float atten = clamp(LIGHT_COLOR.a, 0.0, 1.0);
	float q_ndotl = floor(ndotl * cel_steps + 0.1) / cel_steps;
	vec3 light_rgb = LIGHT_COLOR.rgb * LIGHT_ENERGY;

	// Отражённый свет снизу (bounce fill от пола и стен)
	float upward_bounce = max(0.0, -n.y) * 0.65 + 0.28;
	vec3 bounce = bounce_tint.rgb * bounce_strength * upward_bounce * LIGHT_ENERGY * atten;

	// Контурный блик на гранях нормали (rim)
	float edge_facing = 1.0 - max(0.0, n.z);
	float rim = step(0.28, edge_facing * max(0.0, dot(n.xy, LIGHT_DIRECTION.xy) + 0.55)) * rim_strength * atten;

	vec3 lit = (COLOR.rgb * 1.10 + vec3(0.02)) * light_rgb * (0.30 + 0.85 * q_ndotl) * atten;
	lit += (COLOR.rgb + vec3(0.03)) * bounce + rim_color.rgb * rim * light_rgb * 0.45;
	LIGHT = vec4(lit, COLOR.a);
}
