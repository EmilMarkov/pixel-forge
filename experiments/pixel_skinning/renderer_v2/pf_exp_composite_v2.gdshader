shader_type canvas_item;

// Experimental Pixel Skinning v2 — Joint-Aware Composite Shading Shader (§§23, 31)
// Ключевые улучшения относительно v1:
// 1) Различает анатомическое соединение (sep_mode=0), мягкую направленную тень перекрытия (sep_mode=1 -> -1 ступень LUT!)
//    и чёткое разделение несвязанных частей (sep_mode=2 -> -2 ступени LUT для оружия/головы/пересечения ног).
//    Полностью устраняет «эффект вырезанных бумажных деталей» из v1!
// 2) Деликатный контровой свет СТРОГО на верхне-задней внешней кромке плаща (mat 0) и волос (mat 4) —
//    убирает навязчивые яркие светлые ободки на ногах, сапогах и нижней стороне тела!
// 3) Селективная внешняя 1px обводка строго по палитре Миры + честный режим u_deformation_only (0 эффектов).

uniform sampler2D u_id_tex : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;
uniform vec4 u_outline_color : source_color = vec4(0.0863, 0.0706, 0.1020, 1.0);
uniform float u_rim_enabled = 1.0;
uniform float u_inner_sep_enabled = 1.0;
uniform float u_deformation_only = 0.0;
uniform float u_rim_max_y_uv = 0.78;

int unpack_mat(vec4 id_px) {
	int g_packed = int(round(id_px.g * 255.0));
	return clamp(g_packed % 16, 0, 7);
}

int unpack_sep(vec4 id_px) {
	int g_packed = int(round(id_px.g * 255.0));
	return g_packed / 16;
}

bool is_foreground_neighbor(vec4 me_id, vec4 nb_id, out float nb_sep_mode) {
	nb_sep_mode = 0.0;
	if (nb_id.a < 0.5) {
		return false;
	}
	float my_part = round(me_id.r * 255.0);
	float nb_part = round(nb_id.r * 255.0);
	float my_depth = round(me_id.b * 255.0);
	float nb_depth = round(nb_id.b * 255.0);
	if (abs(my_part - nb_part) > 0.5 && nb_depth > my_depth + 0.5) {
		nb_sep_mode = float(unpack_sep(nb_id));
		return nb_sep_mode > 0.5;
	}
	return false;
}

int find_shade_in_mat(vec3 rgb, int mat_id) {
	float best_d = 999.0;
	int best_c = 2;
	for (int c = 0; c < 6; c++) {
		vec3 pcol = texelFetch(u_palette_lut, ivec2(c, mat_id), 0).rgb;
		vec3 df = rgb - pcol;
		float d = dot(df, df);
		if (d < best_d) {
			best_d = d;
			best_c = c;
			if (d < 0.0002) {
				return best_c;
			}
		}
	}
	return best_c;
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
		if (u_deformation_only > 0.5) {
			// В режиме Deformation-Only — нейтральная чистая 1px обводка силуэта без селективных эффектов
			COLOR = vec4(u_outline_color.rgb, 1.0);
		} else {
			vec3 ol = u_outline_color.rgb;
			if (has_dn) {
				int mat_dn = unpack_mat(texture(u_id_tex, UV + vec2(0.0, px.y)));
				ol = texelFetch(u_palette_lut, ivec2(7, mat_dn), 0).rgb;
			} else if (has_lt && !has_up) {
				int mat_lt = unpack_mat(texture(u_id_tex, UV + vec2(-px.x, 0.0)));
				ol = texelFetch(u_palette_lut, ivec2(7, mat_lt), 0).rgb;
			}
			COLOR = vec4(ol, 1.0);
		}
	} else {
		vec3 rgb = c.rgb;
		if (u_deformation_only > 0.5) {
			COLOR = vec4(rgb, 1.0);
		} else {
			int my_mat = unpack_mat(id_c);
			int sep_drop = 0;

			// 1. Joint-Aware направленная 1px тень перекрытия (мягкое затемнение на 1-2 ступени LUT!)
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

				// Теневая сторона (свет сверху-спереди -> падающая тень снизу/сзади от передней детали)
				if (fg_up || fg_rt) {
					float max_sm = max(fg_up ? sm_u : 0.0, fg_rt ? sm_r : 0.0);
					sep_drop = (max_sm >= 1.5) ? 2 : 1;
				}
				// Полное мягкое разделение только для несвязанных частей (оружие, голова, ближняя нога поверх дальней)
				if ((fg_dn && sm_d >= 1.5) || (fg_lt && sm_l >= 1.5)) {
					sep_drop = max(sep_drop, 1);
				}
			}

			if (sep_drop > 0) {
				int cur_sh = find_shade_in_mat(rgb, my_mat);
				int new_sh = max(0, cur_sh - sep_drop);
				rgb = texelFetch(u_palette_lut, ivec2(new_sh, my_mat), 0).rgb;
			} else if (u_rim_enabled > 0.5 && !has_lt && has_rt && UV.y <= u_rim_max_y_uv) {
				// 2. Деликатный контровой свет СТРОГО по задней кромке верхнего плаща (coat) и волос (hair)!
				// Больше никаких «светящихся розовых полос» на ногах, сапогах и пучке волос!
				if (my_mat == 0 || my_mat == 4) {
					int cur_sh = find_shade_in_mat(rgb, my_mat);
					// Поднимаем лишь тёмные теневые пиксели спины до мягкого контрового тона
					if (cur_sh <= 2) {
						vec3 rim_c = texelFetch(u_palette_lut, ivec2(6, my_mat), 0).rgb;
						rgb = (my_mat == 0 && cur_sh <= 1) ? texelFetch(u_palette_lut, ivec2(3, 0), 0).rgb : rim_c;
					}
				}
			}

			COLOR = vec4(rgb, 1.0);
		}
	}
}
