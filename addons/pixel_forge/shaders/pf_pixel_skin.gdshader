shader_type canvas_item;

// Pixel Skinning System Shader (Pixel Forge):
// 1) Чёткий пиксельный альфа-порог (убирает сглаженные края повёрнутых костей/полигонов)
// 2) Единая селективная 1px обводка (selout) вокруг всего слитого силуэта персонажа
// 3) Динамическая подсветка контура силуэта (relight: верхний тёплый ключ, задний холодный контровой, тень снизу)
// 4) Встроенный телеграф атаки (красная/золотая обводка), вспышка удара (hit flash) и режим призрака/Onion Skin
// 5) Реальная реакция на цветные источники PFLight2D через процедурную нормаль силуэта

uniform vec4 outline_color : source_color = vec4(0.086, 0.071, 0.102, 1.0); // #16121a
uniform float outline_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float selout_lit_mix : hint_range(0.0, 1.0) = 0.46;
uniform float facing_sign = 1.0; // +1.0 вправо, -1.0 влево

uniform vec4 relight_key_color : source_color = vec4(1.0, 0.953, 0.839, 1.0);
uniform float relight_key_amt : hint_range(0.0, 0.6) = 0.24;
uniform float relight_front_amt : hint_range(0.0, 0.5) = 0.12;
uniform vec4 relight_rim_color : source_color = vec4(0.55, 0.70, 0.78, 1.0);
uniform float relight_rim_amt : hint_range(0.0, 0.7) = 0.30;
uniform vec4 relight_shade_color : source_color = vec4(0.055, 0.063, 0.102, 1.0);
uniform float relight_shade_amt : hint_range(0.0, 0.5) = 0.18;

uniform vec4 telegraph_color : source_color = vec4(0.95, 0.24, 0.22, 1.0);
uniform float telegraph_amount : hint_range(0.0, 1.0) = 0.0;

uniform vec4 flash_color : source_color = vec4(1.0, 0.96, 0.86, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

uniform vec4 ghost_color : source_color = vec4(0.42, 0.84, 0.78, 0.58);
uniform float ghost_amount : hint_range(0.0, 1.0) = 0.0;

uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve_edge_width : hint_range(0.0, 0.35) = 0.14;
uniform vec4 dissolve_edge_color : source_color = vec4(0.55, 0.96, 0.90, 1.0);
uniform vec2 dissolve_direction = vec2(0.0, -1.0);
uniform float dissolve_cell_px : hint_range(1.0, 4.0, 1.0) = 1.0;

uniform float cel_steps : hint_range(2.0, 8.0, 1.0) = 4.0;
uniform float bounce_strength : hint_range(0.0, 1.0) = 0.12;
uniform vec4 bounce_tint : source_color = vec4(0.24, 0.34, 0.48, 1.0);

varying vec3 v_bevel_n;
varying float v_is_emissive;

float pf_skin_hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float pf_skin_bayer4(vec2 px_coord) {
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
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);
	bool solid = c.a >= 0.45;

	vec4 c_up = texture(TEXTURE, UV + vec2(0.0, -px.y));
	vec4 c_dn = texture(TEXTURE, UV + vec2(0.0, px.y));
	vec4 c_lt = texture(TEXTURE, UV + vec2(-px.x, 0.0));
	vec4 c_rt = texture(TEXTURE, UV + vec2(px.x, 0.0));

	bool has_up = c_up.a >= 0.45;
	bool has_dn = c_dn.a >= 0.45;
	bool has_lt = c_lt.a >= 0.45;
	bool has_rt = c_rt.a >= 0.45;

	v_is_emissive = 0.0;

	if (!solid) {
		if (!has_up && !has_dn && !has_lt && !has_rt) {
			discard;
		}
		if (outline_enabled < 0.5 && telegraph_amount <= 0.01 && flash_amount <= 0.01) {
			discard;
		}
		// Унифицированная 1px селективная обводка силуэта
		vec3 ol = outline_color.rgb;
		// Верхняя или передняя кромка берёт затемнённый тон соседнего материала
		if (has_dn) {
			ol = mix(outline_color.rgb, c_dn.rgb * 0.44, selout_lit_mix);
		} else if (has_lt) {
			ol = mix(outline_color.rgb, c_lt.rgb * 0.38, selout_lit_mix * 0.85);
		}
		if (telegraph_amount > 0.01) {
			ol = mix(ol, telegraph_color.rgb * 1.55, telegraph_amount);
			v_is_emissive = telegraph_amount;
		}
		if (flash_amount > 0.01) {
			ol = mix(ol, flash_color.rgb * 1.65, flash_amount * 0.9);
			v_is_emissive = max(v_is_emissive, flash_amount);
		}
		float out_a = 1.0;
		if (ghost_amount > 0.01) {
			ol = mix(ol, ghost_color.rgb * 1.15, ghost_amount);
			out_a = mix(1.0, ghost_color.a, ghost_amount);
			v_is_emissive = max(v_is_emissive, ghost_amount * 0.65);
		}
		v_bevel_n = vec3(0.0, 0.0, 1.0);
		COLOR = vec4(ol, out_a);
	} else {
		vec3 rgb = c.rgb;
		// Защита ярких самосветящихся акцентов (резонатор, блики смаза, искры — не трогает тон кожи!)
		float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
		float cmax = max(rgb.r, max(rgb.g, rgb.b));
		float cmin = min(rgb.r, min(rgb.g, rgb.b));
		float sat = cmax > 0.01 ? (cmax - cmin) / cmax : 0.0;
		bool emissive = (luma > 0.94) || (sat > 0.44 && luma > 0.72 && (rgb.g > 0.78 || rgb.r > 0.92));
		v_is_emissive = emissive ? 0.75 : 0.0;

		if (!emissive) {
			// Силуэтное переосвещение (в локальном пространстве спрайта: +X вперёд, -X назад)
			bool top_edge = !has_up;
			bool front_edge = !has_rt && !top_edge;
			bool back_edge = !has_lt && !top_edge && !front_edge;
			bool under_edge = !has_dn && !top_edge && !front_edge && !back_edge;

			if (top_edge) {
				rgb = mix(rgb, relight_key_color.rgb, relight_key_amt);
			} else if (front_edge) {
				rgb = mix(rgb, relight_key_color.rgb, relight_front_amt);
			} else if (back_edge) {
				rgb = mix(rgb, relight_rim_color.rgb, relight_rim_amt);
			} else if (under_edge) {
				rgb = mix(rgb, relight_shade_color.rgb, relight_shade_amt);
			}
		}

		// Процедурная нормаль силуэта для динамических ламп PFLight2D
		float nx = ((has_lt ? 1.0 : 0.0) - (has_rt ? 1.0 : 0.0)) * 0.55 * facing_sign;
		float ny = ((has_dn ? 1.0 : 0.0) - (has_up ? 1.0 : 0.0)) * 0.55;
		v_bevel_n = normalize(vec3(nx, ny, 0.82));

		if (flash_amount > 0.01) {
			rgb = mix(rgb, flash_color.rgb * 1.75, flash_amount);
			v_is_emissive = max(v_is_emissive, flash_amount);
		}
		if (emissive && flash_amount < 0.01) {
			rgb *= 1.38;
		}
		float out_a = 1.0;
		if (ghost_amount > 0.01) {
			rgb = mix(rgb, ghost_color.rgb, ghost_amount * 0.72);
			out_a = mix(1.0, ghost_color.a, ghost_amount);
			v_is_emissive = max(v_is_emissive, ghost_amount * 0.6);
		}
		COLOR = vec4(rgb, out_a);
	}

	if (dissolve_amount > 0.001) {
		vec2 dcell = floor((UV / px) / max(1.0, dissolve_cell_px));
		float dh = pf_skin_hash12(dcell + vec2(19.0, 31.0));
		float db = pf_skin_bayer4(dcell);
		float dpat = mix(dh, db, 0.35);
		float dlen = length(dissolve_direction);
		float dsweep = dlen > 0.001 ? clamp(dot(UV - vec2(0.5), dissolve_direction / dlen) + 0.5, 0.0, 1.0) : 0.5;
		float dmap = mix(dpat, dsweep, 0.42);
		float dcut = dissolve_amount * (1.0 + dissolve_edge_width);
		if (dmap < dcut - dissolve_edge_width) {
			discard;
		} else if (dmap < dcut && dissolve_edge_width > 0.001) {
			float et = clamp((dmap - (dcut - dissolve_edge_width)) / dissolve_edge_width, 0.0, 1.0);
			vec3 hot = mix(vec3(1.0, 0.96, 0.84), dissolve_edge_color.rgb, et) * 1.4;
			COLOR = vec4(hot, COLOR.a);
			v_is_emissive = 1.0;
		}
	}
}

void light() {
	float atten = clamp(LIGHT_COLOR.a, 0.0, 1.0);
	vec3 n = normalize(v_bevel_n);
	float ndotl = clamp(dot(n, LIGHT_DIRECTION) * 0.65 + 0.45, 0.0, 1.0);
	float q_ndotl = floor(ndotl * cel_steps + 0.15) / cel_steps;
	vec3 light_rgb = LIGHT_COLOR.rgb * LIGHT_ENERGY;
	vec3 bounce = bounce_tint.rgb * bounce_strength * LIGHT_ENERGY * atten;
	vec3 raw_lit = COLOR.rgb * light_rgb * (0.26 + 0.46 * q_ndotl) * atten + COLOR.rgb * bounce;
	// Мягкая плёночная компрессия светов (Reinhard shoulder): убирает пересвет персонажа у ярких ламп и колоколов!
	vec3 lit = raw_lit / (vec3(1.0) + raw_lit * 0.62);
	LIGHT = vec4(lit, COLOR.a);
}
