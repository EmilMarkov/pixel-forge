shader_type canvas_item;

// Experimental Pixel Skinning — Continuous Curved Volume-Preserving 2-Bone & 4-Point Chain Shader
// 1) Принимает 3x EPX/Scale3x-увеличенную переиспользуемую текстуру части тела (без размытия, 100% палитра).
// 2) Выполняет 3x3 суперсэмплинг с обратным отображением на гладкую дугу сустава (квадратичный Bézier-филлет),
//    сохранением внешнего объёма колена/локтя и складкой на внутреннем сгибе (без «резинового» пережатия).
// 3) Выбирает итоговый цвет строгим палитро-сохраняющим голосованием (Mode Voting) с защитой тонких деталей.
// 4) Корректирует ступень светотени по мировой нормали деформированной кости строго внутри LUT-рампы Миры.

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;

uniform vec2 u_canvas_size = vec2(96.0, 80.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 96.0, 80.0);

// 0 = 2-bone curved limb/spine/capelet (p0 -> p1 -> p2); 1 = 4-point cloth chain (p0 -> p1 -> p2 -> p3)
uniform int u_mode = 0;
uniform vec2 u_p0 = vec2(48.0, 40.0);
uniform vec2 u_p1 = vec2(48.0, 50.0);
uniform vec2 u_p2 = vec2(48.0, 60.0);
uniform vec2 u_p3 = vec2(48.0, 70.0);

// Параметры текстурной разметки в 1x пикселях исходной части
uniform vec2 u_src_size_1x = vec2(12.0, 28.0);
uniform float u_tex_u_start = 2.0;
uniform float u_tex_u_joint = 12.5;
uniform float u_tex_u_end = 23.0;
uniform float u_tex_v_center = 5.5;
uniform float u_pad_start = 1.6;
uniform float u_pad_end = 1.8;
uniform float u_width_scale = 1.0;
uniform float u_normal_flip = 1.0;
uniform int u_swap_uv = 0; // 0: x=v, y=u (вертикальные части); 1: x=u, y=v (горизонтальная пелерина)

// Параметры сохранения объёма и складок
uniform float u_joint_roundness = 2.6;
uniform float u_volume_bulge = 0.65;
uniform float u_crease_strength = 0.85;
uniform float u_relight_strength = 0.65;
uniform int u_alpha_threshold = 5;
uniform float u_detail_priority = 1.0;

// Режим двойного вывода: 0 = ColorVP, 1 = IdVP (PartID, MatID, DepthRank, SepMode)
uniform int u_id_pass = 0;
uniform float u_part_id = 1.0;
uniform float u_depth_rank = 10.0;
uniform float u_sep_mode = 1.0; // 1 = shadow_only, 2 = full_ring
uniform float u_facing_sign = 1.0;

const vec2 KEY_LIGHT = vec2(0.4819, -0.8762); // normalize(vec2(0.55, -1.0))

struct EvalResult {
	vec4 color;
	vec2 world_normal;
	float v_sign;
	float crease;
};

vec4 sample_part_1x(float u_px, float v_px) {
	vec2 px_coord = (u_swap_uv == 0) ? vec2(v_px, u_px) : vec2(u_px, v_px);
	if (px_coord.x < 0.0 || px_coord.y < 0.0 || px_coord.x >= u_src_size_1x.x || px_coord.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = px_coord / u_src_size_1x;
	return texture(u_part_tex, uv);
}

// Проекция точки P на отрезок AB -> (t_clamped, signed_v, dist_sq)
vec3 proj_seg(vec2 P, vec2 A, vec2 B, out vec2 n_out) {
	vec2 d = B - A;
	float len2 = max(0.0001, dot(d, d));
	float len = sqrt(len2);
	vec2 tang = d / len;
	n_out = vec2(tang.y, -tang.x) * u_normal_flip;
	float t = dot(P - A, d) / len2;
	float tc = clamp(t, 0.0, 1.0);
	vec2 q = A + d * tc;
	vec2 diff = P - q;
	float v = dot(P - A, n_out);
	return vec3(t, v, dot(diff, diff));
}

EvalResult eval_2bone(vec2 P) {
	EvalResult res;
	res.color = vec4(0.0);
	res.world_normal = vec2(1.0, 0.0);
	res.v_sign = 1.0;
	res.crease = 0.0;

	vec2 d1 = u_p1 - u_p0;
	vec2 d2 = u_p2 - u_p1;
	float L1 = max(0.5, length(d1));
	float L2 = max(0.5, length(d2));
	vec2 t1 = d1 / L1;
	vec2 t2 = d2 / L2;
	vec2 n1 = vec2(t1.y, -t1.x) * u_normal_flip;
	vec2 n2 = vec2(t2.y, -t2.x) * u_normal_flip;

	float cos_th = clamp(dot(t1, t2), -1.0, 1.0);
	float theta = acos(cos_th);
	float bend_sin = sin(theta * 0.5);

	// Филлет (скругление сустава без разрыва на внешней стороне и без сжатия на внутренней)
	float f = clamp(u_joint_roundness * bend_sin, 0.0, min(L1, L2) * 0.42);
	vec2 B1 = u_p1 - t1 * f;
	vec2 B2 = u_p1 + t2 * f;

	// Контрольная точка сустава слегка выносится наружу вдоль внешней биссектрисы (сохранение объёма колена/локтя)
	vec2 out_bis = t1 - t2;
	float ob_len = length(out_bis);
	vec2 B_ctrl = u_p1;
	if (ob_len > 0.001) {
		B_ctrl += (out_bis / ob_len) * (u_volume_bulge * bend_sin);
	}

	// Максимальный допустимый полурадиус захвата по нормали (убирает любые «артефакты проекции в пустоту»!)
	float tex_half_w = (u_swap_uv == 0) ? (u_src_size_1x.x * 0.52) : (u_src_size_1x.y * 0.52);
	float max_v_r = tex_half_w * max(0.25, u_width_scale) + 0.5;
	float max_v_r2 = max_v_r * max_v_r;

	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	vec2 best_n = n1;
	int best_part = 0;

	// 1. Прямой участок 1: p0 -> B1 (с мягким вылетом u_pad_start за p0)
	float L1_seg = max(0.25, L1 - f);
	float s1_u_raw = dot(P - u_p0, t1);
	float s1_v = dot(P - u_p0, n1);
	float s1_d2 = 1e9;
	if (s1_u_raw >= -u_pad_start && s1_u_raw <= L1_seg + 0.05 && abs(s1_v) <= max_v_r) {
		vec2 q1 = u_p0 + t1 * clamp(s1_u_raw, -u_pad_start, L1_seg);
		vec2 df1 = P - q1;
		s1_d2 = dot(df1, df1);
		if (s1_u_raw < 0.0) {
			vec2 df0 = P - u_p0;
			s1_d2 = dot(df0, df0);
		}
		if (s1_d2 <= max_v_r2 && s1_d2 < best_d2) {
			best_d2 = s1_d2;
			best_u = s1_u_raw;
			best_v = s1_v;
			best_n = n1;
			best_part = 1;
		}
	}

	// 2. Прямой участок 2: B2 -> p2 (с мягким вылетом u_pad_end за p2)
	float L2_seg = max(0.25, L2 - f);
	float s2_u_local = dot(P - B2, t2);
	float s2_v = dot(P - B2, n2);
	float s2_d2 = 1e9;
	if (s2_u_local >= -0.05 && s2_u_local <= L2_seg + u_pad_end && abs(s2_v) <= max_v_r) {
		vec2 q2 = B2 + t2 * clamp(s2_u_local, 0.0, L2_seg + u_pad_end);
		vec2 df2 = P - q2;
		s2_d2 = dot(df2, df2);
		if (s2_u_local > L2_seg) {
			vec2 df_end = P - u_p2;
			s2_d2 = dot(df_end, df_end);
		}
		// Небольшой приоритет дистального звена (голень/предплечье) при перекрытии во внутреннем сгибе
		if (s2_d2 <= max_v_r2 && s2_d2 < best_d2 + 0.04) {
			best_d2 = s2_d2;
			best_u = L1 + f + s2_u_local;
			best_v = s2_v;
			best_n = n2;
			best_part = 2;
		}
	}

	// 3. Гладкая суставная дуга (6-сегментная аппроксимация квадратичного Bézier B1 -> B_ctrl -> B2)
	// Строго ограничена локальной окрестностью дуги (pr.x in [-0.15, 1.15] и pr.z <= max_v_r2)!
	if (f > 0.08) {
		vec2 prev_pt = B1;
		for (int k = 1; k <= 6; k++) {
			float s0 = float(k - 1) / 6.0;
			float s1 = float(k) / 6.0;
			float omt = 1.0 - s1;
			vec2 cur_pt = omt * omt * B1 + 2.0 * omt * s1 * B_ctrl + s1 * s1 * B2;
			vec2 seg_n;
			vec3 pr = proj_seg(P, prev_pt, cur_pt, seg_n);
			if (pr.x >= -0.18 && pr.x <= 1.18 && abs(pr.y) <= max_v_r && pr.z <= max_v_r2 && pr.z < best_d2) {
				best_d2 = pr.z;
				float s_mid = mix(s0, s1, clamp(pr.x, 0.0, 1.0));
				best_u = mix(L1 - f, L1 + f, s_mid);
				best_v = pr.y;
				best_n = seg_n;
				best_part = 3;
			}
			prev_pt = cur_pt;
		}
	}

	if (best_part == 0) {
		return res;
	}

	// Определение внутренней складки ткани при сильном сгибе (оба звена близко на вогнутой стороне!)
	if (theta > 0.45 && s1_d2 < 9.5 && s2_d2 < 9.5 && abs(sqrt(s1_d2) - sqrt(s2_d2)) < 0.85) {
		res.crease = clamp((theta - 0.45) / 1.4, 0.0, 1.0) * u_crease_strength;
	}

	// Перевод дуговой координаты best_u в локальную u-координату текстуры (сустав жёстко привязан к u_tex_u_joint!)
	float tex_u;
	if (best_u <= L1) {
		float frac1 = best_u / L1;
		tex_u = u_tex_u_start + frac1 * (u_tex_u_joint - u_tex_u_start);
	} else {
		float frac2 = (best_u - L1) / L2;
		tex_u = u_tex_u_joint + frac2 * (u_tex_u_end - u_tex_u_joint);
	}
	float tex_v = u_tex_v_center + best_v / max(0.25, u_width_scale);

	res.color = sample_part_1x(tex_u, tex_v);
	res.v_sign = (best_v >= 0.0) ? 1.0 : -1.0;
	res.world_normal = normalize(best_n * res.v_sign);
	return res;
}

EvalResult eval_4chain(vec2 P) {
	EvalResult res;
	res.color = vec4(0.0);
	res.world_normal = vec2(1.0, 0.0);
	res.v_sign = 1.0;
	res.crease = 0.0;

	vec2 pts[4];
	pts[0] = u_p0;
	pts[1] = u_p1;
	pts[2] = u_p2;
	pts[3] = u_p3;

	float lens[3];
	float total_l = 0.0;
	for (int i = 0; i < 3; i++) {
		lens[i] = max(0.25, length(pts[i + 1] - pts[i]));
		total_l += lens[i];
	}

	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	vec2 best_n = vec2(1.0, 0.0);
	float acc_l = 0.0;

	for (int i = 0; i < 3; i++) {
		vec2 seg_n;
		vec3 pr = proj_seg(P, pts[i], pts[i + 1], seg_n);
		float u_loc = pr.x * lens[i];
		float allow_lo = (i == 0) ? -u_pad_start : -0.15;
		float allow_hi = (i == 2) ? (lens[i] + u_pad_end) : (lens[i] + 0.15);
		if (u_loc >= allow_lo && u_loc <= allow_hi) {
			float d2 = pr.z;
			if (i == 0 && u_loc < 0.0) {
				vec2 df = P - pts[0];
				d2 = dot(df, df);
			} else if (i == 2 && u_loc > lens[i]) {
				vec2 df = P - pts[3];
				d2 = dot(df, df);
			}
			if (d2 < best_d2) {
				best_d2 = d2;
				best_u = acc_l + u_loc;
				best_v = pr.y;
				best_n = seg_n;
			}
		}
		acc_l += lens[i];
	}

	if (best_d2 > 1e8) {
		return res;
	}
	float frac = best_u / max(0.5, total_l);
	float tex_u = u_tex_u_start + frac * (u_tex_u_end - u_tex_u_start);
	float tex_v = u_tex_v_center + best_v / max(0.25, u_width_scale);
	res.color = sample_part_1x(tex_u, tex_v);
	res.v_sign = (best_v >= 0.0) ? 1.0 : -1.0;
	res.world_normal = normalize(best_n * res.v_sign);
	return res;
}

// Поиск ближайшей ступени в 8x8 LUT-палитре Миры (строго 100% сохранение палитры!)
ivec2 find_palette_coord(vec3 rgb) {
	float best_d = 999.0;
	ivec2 best_c = ivec2(2, 0);
	for (int r = 0; r < 8; r++) {
		for (int c = 0; c < 6; c++) {
			vec3 pcol = texelFetch(u_palette_lut, ivec2(c, r), 0).rgb;
			vec3 diff = rgb - pcol;
			float d = dot(diff, diff);
			if (d < best_d) {
				best_d = d;
				best_c = ivec2(c, r);
				if (d < 0.0002) {
					return best_c;
				}
			}
		}
	}
	return best_c;
}

float detail_bonus(vec3 rgb) {
	if (u_detail_priority < 0.5) {
		return 0.0;
	}
	// Сохраняем светлый кант (trim), бронзу, бирюзовый резонатор и блик плаща от потери при даунсэмплинге
	float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
	float sat = max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
	if (luma > 0.72) {
		return 1.35;
	}
	if (sat > 0.25 && luma > 0.42) {
		return 1.15;
	}
	return 0.0;
}

void fragment() {
	vec2 P_center = floor(UV * u_canvas_size) + vec2(0.5);
	if (P_center.x < u_bbox.x || P_center.y < u_bbox.y || P_center.x > u_bbox.z || P_center.y > u_bbox.w) {
		discard;
	}

	vec4 samples[9];
	int hit_count = 0;
	vec2 avg_norm = vec2(0.0);
	float avg_vsign = 0.0;
	float max_crease = 0.0;

	int idx = 0;
	for (int sy = -1; sy <= 1; sy++) {
		for (int sx = -1; sx <= 1; sx++) {
			vec2 Ps = P_center + vec2(float(sx), float(sy)) * 0.333333;
			EvalResult er = (u_mode == 0) ? eval_2bone(Ps) : eval_4chain(Ps);
			samples[idx] = er.color;
			if (er.color.a > 0.5) {
				hit_count += 1;
				avg_norm += er.world_normal;
				avg_vsign += er.v_sign;
				max_crease = max(max_crease, er.crease);
			}
			idx += 1;
		}
	}

	if (hit_count < u_alpha_threshold) {
		discard;
	}

	// Строгое палитро-сохраняющее голосование (Mode Voting) без интерполяции цветов!
	vec3 best_rgb = vec3(0.0);
	float best_score = -1.0;
	for (int i = 0; i < 9; i++) {
		if (samples[i].a <= 0.5) {
			continue;
		}
		float sc = detail_bonus(samples[i].rgb);
		for (int j = 0; j < 9; j++) {
			if (samples[j].a > 0.5) {
				vec3 df = samples[i].rgb - samples[j].rgb;
				if (dot(df, df) < 0.0006) {
					sc += 1.0;
				}
			}
		}
		if (sc > best_score) {
			best_score = sc;
			best_rgb = samples[i].rgb;
		}
	}

	ivec2 pal_rc = find_palette_coord(best_rgb);
	int mat_id = pal_rc.y;
	int shade_idx = pal_rc.x;

	if (u_id_pass == 1) {
		COLOR = vec4(u_part_id / 255.0, float(mat_id) / 255.0, u_depth_rank / 255.0, u_sep_mode / 255.0);
	} else {
		vec3 final_rgb = best_rgb;
		// Динамическая коррекция ступени освещённости для гибких тканей/одежды при разворотах и перекатах
		if (u_relight_strength > 0.01 && (mat_id == 0 || mat_id == 1 || mat_id == 2)) {
			vec2 wn = (length(avg_norm) > 0.001) ? normalize(avg_norm) : vec2(1.0, 0.0);
			vec2 key_dir = normalize(vec2(KEY_LIGHT.x * u_facing_sign, KEY_LIGHT.y));
			float world_lit = dot(wn, key_dir);
			float rest_lit = (avg_vsign >= 0.0 ? 1.0 : -1.0) * KEY_LIGHT.x;
			float delta_steps = (world_lit - rest_lit) * u_relight_strength * 1.45 - max_crease * 1.15;
			int max_sh = (mat_id == 0) ? 4 : ((mat_id == 1) ? 3 : 4);
			int new_sh = clamp(shade_idx + int(round(delta_steps)), 0, max_sh);
			final_rgb = texelFetch(u_palette_lut, ivec2(new_sh, mat_id), 0).rgb;
		}
		COLOR = vec4(final_rgb, 1.0);
	}
}
