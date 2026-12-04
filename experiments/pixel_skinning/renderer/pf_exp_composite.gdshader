shader_type canvas_item;

// Experimental Pixel Skinning — Pass 2 Composite Shader
// 1) 1px внутренние тени разделения между перекрывающимися частями тела (PartID + DepthRank), как в эталоне Миры!
// 2) Холодный контровой свет по заднему краю силуэта строго из палитры Миры (LUT col 6).
// 3) Селективная внешняя 1px обводка (LUT col 7 на освещённой стороне, #16121a на теневой).

uniform sampler2D u_id_tex : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;
uniform vec4 u_outline_color : source_color = vec4(0.0863, 0.0706, 0.1020, 1.0); // #16121a
uniform float u_rim_enabled = 1.0;
uniform float u_inner_sep_enabled = 1.0;
uniform float u_rim_max_y_uv = 0.72; // выше пояса — яркий контровой, ниже — мягкий

bool is_foreground_neighbor(vec4 me_id, vec4 nb_id, out float nb_sep_mode) {
	nb_sep_mode = 0.0;
	if (nb_id.a <= 0.001) {
		return false;
	}
	float my_part = round(me_id.r * 255.0);
	float nb_part = round(nb_id.r * 255.0);
	float my_depth = round(me_id.b * 255.0);
	float nb_depth = round(nb_id.b * 255.0);
	if (abs(my_part - nb_part) > 0.5 && nb_depth > my_depth + 0.5) {
		nb_sep_mode = round(nb_id.a * 255.0);
		return true;
	}
	return false;
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);
	vec4 id_c = texture(u_id_tex, UV);
	bool solid = c.a >= 0.5;

	vec4 c_up = texture(TEXTURE, UV + vec2(0.0, -px.y));
	vec4 c_dn = texture(TEXTURE, UV + vec2(0.0, px.y));
	vec4 c_lt = texture(TEXTURE, UV + vec2(-px.x, 0.0));
	vec4 c_rt = texture(TEXTURE, UV + vec2(px.x, 0.0));

	bool has_up = c_up.a >= 0.5;
	bool has_dn = c_dn.a >= 0.5;
	bool has_lt = c_lt.a >= 0.5;
	bool has_rt = c_rt.a >= 0.5;

	if (!solid) {
		if (!has_up && !has_dn && !has_lt && !has_rt) {
			discard;
		}
		// Селективная 1px внешняя обводка (как _finish в эталонной Мире!)
		vec3 ol = u_outline_color.rgb;
		if (has_dn) {
			int mat_dn = clamp(int(round(texture(u_id_tex, UV + vec2(0.0, px.y)).g * 255.0)), 0, 7);
			ol = texelFetch(u_palette_lut, ivec2(7, mat_dn), 0).rgb;
		} else if (has_lt && !has_up) {
			int mat_lt = clamp(int(round(texture(u_id_tex, UV + vec2(-px.x, 0.0)).g * 255.0)), 0, 7);
			ol = texelFetch(u_palette_lut, ivec2(7, mat_lt), 0).rgb;
		}
		COLOR = vec4(ol, 1.0);
	} else {
		vec3 rgb = c.rgb;
		int my_mat = clamp(int(round(id_c.g * 255.0)), 0, 7);

		// 1. 1px внутренние разделительные тени между перекрывающимися частями (убирает «слипание» руки и торса!)
		bool inner_shadow = false;
		if (u_inner_sep_enabled > 0.5) {
			vec4 id_up = texture(u_id_tex, UV + vec2(0.0, -px.y));
			vec4 id_dn = texture(u_id_tex, UV + vec2(0.0, px.y));
			vec4 id_lt = texture(u_id_tex, UV + vec2(-px.x, 0.0));
			vec4 id_rt = texture(u_id_tex, UV + vec2(px.x, 0.0));

			float sm_u, sm_d, sm_l, sm_r;
			bool fg_up = is_foreground_neighbor(id_c, id_up, sm_u);
			bool fg_rt = is_foreground_neighbor(id_c, id_rt, sm_r);
			bool fg_dn = is_foreground_neighbor(id_c, id_dn, sm_d);
			bool fg_lt = is_foreground_neighbor(id_c, id_lt, sm_l);

			// Теневая сторона: передняя часть сверху или справа (свет сверху-спереди)
			if (fg_up || fg_rt) {
				inner_shadow = true;
			}
			// Для выделенных частей (оружие, голова, ближняя нога поверх дальней) — полный тонкий контур разделения
			if ((fg_dn && sm_d >= 1.5) || (fg_lt && sm_l >= 1.5)) {
				inner_shadow = true;
			}
		}

		if (inner_shadow) {
			// Берём самый тёмный тон собственного материала (col 0) или селективную обводку
			rgb = texelFetch(u_palette_lut, ivec2(0, my_mat), 0).rgb;
		} else if (u_rim_enabled > 0.5 && !has_lt) {
			// 2. Холодный контровой свет по заднему краю силуэта (строго по материалам Миры)
			if (my_mat == 0 || my_mat == 4 || my_mat == 1 || my_mat == 2) {
				if (UV.y <= u_rim_max_y_uv) {
					rgb = texelFetch(u_palette_lut, ivec2(6, my_mat), 0).rgb;
				} else if (my_mat != 2) {
					// Ниже пояса — мягкое высветление на 1 ступень вместо яркого контрового
					rgb = texelFetch(u_palette_lut, ivec2(3, my_mat), 0).rgb;
				}
			}
		}

		COLOR = vec4(rgb, 1.0);
	}
}
