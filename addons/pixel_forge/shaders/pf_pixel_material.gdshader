shader_type canvas_item;

// Материальный пиксельный шейдер Pixel Forge (Модуль 1.5 Pixel Material Studio):
// - Металличность, шероховатость и влажность (влажность темнит альбедо и обостряет пиксельный блик)
// - Квантованный диффуз + квантованный Blinn-Phong specular + Fresnel rim + bounce fill
// - Поддержка отладочного вида Wetness/Spec (debug_mode == 4)

uniform float cel_steps : hint_range(2.0, 10.0, 1.0) = 4.0;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.15;
uniform float roughness : hint_range(0.05, 1.0) = 0.65;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float spec_intensity : hint_range(0.0, 3.0) = 0.85;
uniform float glass_alpha : hint_range(0.1, 1.0) = 1.0;

uniform vec4 bounce_tint : source_color = vec4(0.18, 0.28, 0.42, 1.0);
uniform float bounce_strength : hint_range(0.0, 1.0) = 0.24;
uniform vec4 rim_color : source_color = vec4(0.75, 0.88, 1.0, 1.0);
uniform float fresnel_rim : hint_range(0.0, 1.5) = 0.30;
uniform float depth_bias : hint_range(-1.0, 1.0) = 0.0;
uniform int debug_mode = 0; // 0 = Lit, 4 = Wetness/Spec visualization

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	float eff_rough = clamp(roughness * (1.0 - wetness * 0.62), 0.06, 1.0);
	if (debug_mode == 4) {
		COLOR = vec4(metallic, 1.0 - eff_rough, wetness, tex.a);
	} else {
		float wet_darken = mix(1.0, 1.0 - wetness * 0.22, 1.0 - metallic * 0.65);
		COLOR = vec4(tex.rgb * wet_darken, tex.a * glass_alpha);
	}
}

void light() {
	if (debug_mode == 4) {
		LIGHT = vec4(COLOR.rgb * max(LIGHT_ENERGY, 0.6), COLOR.a);
	} else {
		vec3 n = normalize(mix(vec3(0.0, 0.0, 1.0), NORMAL, clamp(normal_strength, 0.0, 1.5)));
		float ndotl = clamp(max(0.0, dot(n, LIGHT_DIRECTION)) + depth_bias * 0.12, 0.0, 1.0);

		float atten = clamp(LIGHT_COLOR.a, 0.0, 1.0);
		float q_ndotl = floor(ndotl * cel_steps + 0.1) / cel_steps;

		vec3 light_rgb = LIGHT_COLOR.rgb * LIGHT_ENERGY;

		// Квантованный Blinn-Phong блик (усиливается влажностью и глянцем/металлом)
		vec3 view_dir = vec3(0.0, 0.0, 1.0);
		vec3 half_v = normalize(LIGHT_DIRECTION + view_dir);
		float eff_rough = clamp(roughness * (1.0 - wetness * 0.62), 0.06, 1.0);
		float shininess = mix(44.0, 6.0, eff_rough);
		float raw_spec = pow(max(0.0, dot(n, half_v)), shininess);
		float spec_mask = step(0.42, raw_spec) * 0.65 + step(0.75, raw_spec) * 0.55;
		float spec_power = spec_mask * spec_intensity * (0.22 + metallic * 0.72 + wetness * 0.85) * atten;
		vec3 spec_col = mix(vec3(1.0), COLOR.rgb * 1.35 + vec3(0.15), metallic);

		// Отражённый свет (bounce) и контурный Fresnel блик
		float upward_bounce = max(0.0, -n.y) * 0.65 + 0.28;
		vec3 bounce = bounce_tint.rgb * bounce_strength * upward_bounce * LIGHT_ENERGY * atten;
		float edge_facing = 1.0 - max(0.0, n.z);
		float rim = step(0.28, edge_facing * (max(0.0, dot(n.xy, LIGHT_DIRECTION.xy) + 0.55))) * fresnel_rim * (1.0 + wetness * 0.45) * atten;

		float diff_scale = mix(1.0, 0.76, metallic * 0.50);
		vec3 raw_lit = (COLOR.rgb * 0.96 + vec3(0.02)) * light_rgb * (0.20 + 0.74 * q_ndotl) * diff_scale * atten;
		raw_lit += spec_col * light_rgb * spec_power * 0.68;
		raw_lit += (COLOR.rgb + vec3(0.03)) * bounce * 0.65;
		raw_lit += rim_color.rgb * rim * light_rgb * 0.42;
		// Мягкое сжатие пиковых светов: бронза и камень сохраняют фактуру и не выбиваются в белый пересвет!
		vec3 lit = raw_lit / (vec3(1.0) + raw_lit * 0.52);
		LIGHT = vec4(lit, COLOR.a);
	}
}
