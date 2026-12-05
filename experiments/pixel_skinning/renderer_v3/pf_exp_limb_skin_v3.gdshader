shader_type canvas_item;

// Experimental Pixel Skinning v3 — Multi-View Landmark-Guided Continuous Skinning Shader
// Сохраняет 100% проверенной корректирующей деформации v2 (4x4 стратифицированный суперсэмплинг,
// 4-зонный анатомический профиль толщины, раздельная коррекция внешней/внутренней сторон сустава,
// 8-сегментный Безье-филлет, локальное перекрытие сегментов u_seg_mask, потерь-устойчивый A=1.0 ID-буфер)
// и добавляет:
//   1) Три честных режима реконструкции ракурса (u_recon_mode, §29, §43, §66):
//      - 0 = Nearest View Selection (дискретный baseline на новом атласе)
//      - 1 = Single View Warp (развитие v2: цилиндрический сдвиг одного ближайшего ракурса)
//      - 2 = Landmark-Based Multi-View Reconstruction (двойной ракурс View A + View B с кусочно-линейным
//            выравниванием по семантическим контрольным точкам u_lm_a / u_lm_b и ZERO-CROSSFADE
//            дискретной палитро-сохраняющей реконструкцией без двойных контуров и мыла!)
//   2) Управляемое перспективное укорочение конечности (u_foreshorten_w) с сохранением толщины и деталей.

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_feature_mask_tex : filter_nearest, repeat_disable;
uniform sampler2D u_part_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_feature_mask_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;

uniform int u_has_feature_mask = 0;
uniform int u_has_feature_mask_b = 0;
uniform int u_recon_mode = 2; // 0=Nearest, 1=SingleWarp, 2=LandmarkMultiView
uniform float u_view_t = 0.0; // 0..1 между View A и View B
// Семантические контрольные точки по поперечной оси v: (left_edge, feature_landmark, right_edge, feature_valid)
uniform vec4 u_lm_a = vec4(-4.5, 0.0, 4.5, 0.0);
uniform vec4 u_lm_b = vec4(-4.5, 0.0, 4.5, 0.0);

uniform vec2 u_canvas_size = vec2(112.0, 104.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 112.0, 104.0);

uniform int u_mode = 0;     // 0 = 2-bone curved anatomical limb/torso/pelvis/capelet; 1 = 4-point cloth chain
uniform int u_seg_mask = 0; // 0 = full, 1 = proximal only, 2 = distal only

uniform vec2 u_p0 = vec2(56.0, 50.0);
uniform vec2 u_p1 = vec2(56.0, 60.0);
uniform vec2 u_p2 = vec2(56.0, 70.0);
uniform vec2 u_p3 = vec2(56.0, 80.0);

uniform vec2 u_src_size_1x = vec2(14.0, 28.0);
uniform float u_tex_u_start = 2.0;
uniform float u_tex_u_joint = 12.5;
uniform float u_tex_u_end = 23.0;
uniform float u_tex_v_center = 6.5;
uniform float u_pad_start = 1.8;
uniform float u_pad_end = 1.8;
uniform float u_normal_flip = 1.0;
uniform int u_swap_uv = 0;

uniform vec4 u_width_profile = vec4(1.0, 1.0, 1.0, 1.0);
uniform float u_bend_thickness_comp = 0.08;
uniform float u_root_gusset = 0.0;
uniform float u_yaw_warp_px = 0.0;
uniform float u_foreshorten_w = 1.0; // >1.0 мягко поддерживает объём при перспективном укорочении конечности!

uniform float u_joint_roundness = 2.2;
uniform float u_outer_cap_bulge = 0.50;
uniform float u_crease_strength = 0.70;
uniform float u_relight_strength = 0.45;
uniform int u_alpha_threshold = 7;

uniform int u_id_pass = 0;
uniform float u_part_id = 1.0;
uniform float u_depth_proximal = 10.0;
uniform float u_depth_distal = 10.0;
uniform float u_sep_mode = 1.0;
uniform float u_facing_sign = 1.0;

const vec2 KEY_LIGHT = vec2(0.4819, -0.8762);

// Детерминированная 4x4 Байеровская матрица (0..15) для стабильного бесшовного отбора субпикселей без мерцания!
int bayer4x4(int sx, int sy) {
	const int M[16] = int[16](
		0,  8,  2, 10,
		12, 4, 14,  6,
		3, 11,  1,  9,
		15, 7, 13,  5
	);
	return M[sy * 4 + sx];
}

struct EvalResult {
	vec4 color;
	float feat_prio;
	vec2 world_normal;
	float v_sign;
	float crease;
	float is_distal;
};

vec4 sample_from_view(int view_idx, float u_px, float v_px, out float feat_p) {
	feat_p = 0.0;
	vec2 px_coord = (u_swap_uv == 0) ? vec2(v_px, u_px) : vec2(u_px, v_px);
	if (px_coord.x < 0.0 || px_coord.y < 0.0 || px_coord.x >= u_src_size_1x.x || px_coord.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = px_coord / u_src_size_1x;
	if (view_idx == 1) {
		vec4 cb = texture(u_part_tex_b, uv);
		if (u_has_feature_mask_b == 1 && cb.a > 0.5) {
			feat_p = texture(u_feature_mask_tex_b, uv).r;
		}
		return cb;
	}
	vec4 ca = texture(u_part_tex, uv);
	if (u_has_feature_mask == 1 && ca.a > 0.5) {
		feat_p = texture(u_feature_mask_tex, uv).r;
	}
	return ca;
}

// Кусочно-линейное преобразование поперечной координаты v через семантические контрольные точки (§30)!
// Отображает точку v_target относительно интерполированного контура [L_mid, F_mid, R_mid]
// в локальное пространство исходного ракурса [L_src, F_src, R_src].
float map_landmark_v(float v_target, vec4 lm_src, vec4 lm_mid) {
	float l_m = lm_mid.x;
	float f_m = lm_mid.y;
	float r_m = lm_mid.z;
	float l_s = lm_src.x;
	float f_s = lm_src.y;
	float r_s = lm_src.z;
	// Если центральный семантический ориентир (кант/пряжка) виден в обоих соседних ракурсах —
	// выполняем точный двухсегментный piecewise-linear warp (левый край -> ориентир -> правый край)!
	if (lm_mid.w > 0.5 && (f_m - l_m) > 0.8 && (r_m - f_m) > 0.8 && (f_s - l_s) > 0.8 && (r_s - f_s) > 0.8) {
		if (v_target <= f_m) {
			float t = (v_target - l_m) / max(0.25, f_m - l_m);
			return l_s + t * (f_s - l_s);
		} else {
			float t = (v_target - f_m) / max(0.25, r_m - f_m);
			return f_s + t * (r_s - f_s);
		}
	}
	// Иначе — строго согласованное масштабирование контура [L_mid, R_mid] -> [L_src, R_src] (ноль скачка ширины!)
	float t_lin = (v_target - l_m) / max(0.5, r_m - l_m);
	return l_s + t_lin * (r_s - l_s);
}

vec4 sample_multiview(float u_px, float v_scaled, float tex_half_w, int sub_rank, out float feat_p) {
	feat_p = 0.0;
	if (u_recon_mode == 0) {
		// Режим 0: чистый дискретный Nearest View Selection (§29 baseline)
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		return sample_from_view(pick, u_px, u_tex_v_center + v_scaled, feat_p);
	}
	if (u_recon_mode == 1) {
		// Режим 1: Single View Warp (развитие подхода v2)
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		float v_w = v_scaled;
		if (abs(u_yaw_warp_px) > 0.01) {
			float v_rel = clamp(v_w / max(1.0, tex_half_w), -1.0, 1.0);
			float edge_fade = 1.0 - smoothstep(0.55, 0.96, abs(v_rel));
			v_w += u_yaw_warp_px * cos(v_rel * 1.30) * edge_fade;
		}
		return sample_from_view(pick, u_px, u_tex_v_center + v_w, feat_p);
	}
	// Режим 2: Landmark-Based Multi-View Reconstruction (§§29–33, ZERO crossfade blur!)
	float t = clamp(u_view_t, 0.0, 1.0);
	if (t <= 0.001) {
		return sample_from_view(0, u_px, u_tex_v_center + v_scaled, feat_p);
	}
	if (t >= 0.999) {
		return sample_from_view(1, u_px, u_tex_v_center + v_scaled, feat_p);
	}
	float both_feat = min(u_lm_a.w, u_lm_b.w);
	vec4 lm_mid = vec4(
		mix(u_lm_a.x, u_lm_b.x, t),
		mix(u_lm_a.y, u_lm_b.y, t),
		mix(u_lm_a.z, u_lm_b.z, t),
		both_feat
	);
	float v_a = map_landmark_v(v_scaled, u_lm_a, lm_mid);
	float v_b = map_landmark_v(v_scaled, u_lm_b, lm_mid);

	// Детерминированное пространственное распределение субпикселей по порогу Байера (никакого RGB-смешивания!)
	// Оба ракурса предварительно выровнены по семантическим точкам -> тонкие детали плавно «скользят» без двоения!
	int thresh = int(round(t * 16.0));
	int primary = (sub_rank < thresh) ? 1 : 0;
	float fp_p = 0.0;
	vec4 c_p = sample_from_view(primary, u_px, u_tex_v_center + ((primary == 1) ? v_b : v_a), fp_p);
	// Проверка согласованности силуэта: если выбранный субпиксель попал на край, проверяем второй выровненный ракурс
	// только для сохранения плавной промежуточной ширины контура без «дырок» на стыке 22.5°!
	if (c_p.a <= 0.5) {
		int other = 1 - primary;
		float fp_o = 0.0;
		vec4 c_o = sample_from_view(other, u_px, u_tex_v_center + ((other == 1) ? v_b : v_a), fp_o);
		if (c_o.a > 0.5 && v_scaled >= lm_mid.x - 0.45 && v_scaled <= lm_mid.z + 0.45) {
			feat_p = fp_o;
			return c_o;
		}
	}
	feat_p = fp_p;
	return c_p;
}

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

float eval_width_profile(float u_norm, float bend_sin) {
	float w;
	if (u_norm < 0.25) {
		w = mix(u_width_profile.x, u_width_profile.y, smoothstep(0.0, 0.25, u_norm));
	} else if (u_norm < 0.55) {
		w = mix(u_width_profile.y, u_width_profile.z, smoothstep(0.25, 0.55, u_norm));
	} else {
		w = mix(u_width_profile.z, u_width_profile.w, smoothstep(0.55, 1.0, u_norm));
	}
	float joint_bell = exp(-pow((u_norm - 0.50) * 3.1, 2.0));
	w *= (1.0 + u_bend_thickness_comp * bend_sin * joint_bell);
	if (u_root_gusset > 0.001) {
		float root_bell = 1.0 - smoothstep(0.0, 0.30, u_norm);
		w *= (1.0 + u_root_gusset * root_bell);
	}
	w *= u_foreshorten_w;
	return max(0.35, w);
}

EvalResult eval_2bone(vec2 P, int sub_rank) {
	EvalResult res;
	res.color = vec4(0.0);
	res.feat_prio = 0.0;
	res.world_normal = vec2(1.0, 0.0);
	res.v_sign = 1.0;
	res.crease = 0.0;
	res.is_distal = 0.0;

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
	vec2 out_bis = t1 - t2;
	float ob_len = length(out_bis);
	float outer_v_sign = (dot(out_bis, n1 + n2) >= 0.0) ? 1.0 : -1.0;

	float f = clamp(u_joint_roundness * pow(bend_sin, 0.92), 0.0, min(L1, L2) * 0.44);
	vec2 B1 = u_p1 - t1 * f;
	vec2 B2 = u_p1 + t2 * f;

	vec2 B_ctrl = u_p1;
	if (ob_len > 0.001) {
		B_ctrl += (out_bis / ob_len) * (u_outer_cap_bulge * pow(bend_sin, 1.15));
	}

	float max_w_prof = max(max(u_width_profile.x, u_width_profile.y), max(u_width_profile.z, u_width_profile.w)) * u_foreshorten_w;
	float tex_half_w = (u_swap_uv == 0) ? (u_src_size_1x.x * 0.54) : (u_src_size_1x.y * 0.54);
	float max_v_r = tex_half_w * (max_w_prof + u_bend_thickness_comp + u_root_gusset) + 0.9;
	float max_v_r2 = max_v_r * max_v_r;

	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	vec2 best_n = n1;
	int best_part = 0;

	float L1_seg = max(0.25, L1 - f);
	float s1_u_raw = dot(P - u_p0, t1);
	float s1_v = dot(P - u_p0, n1);
	float s1_d2 = 1e9;
	if (s1_u_raw >= -u_pad_start && s1_u_raw <= L1_seg + 0.08 && abs(s1_v) <= max_v_r) {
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

	float L2_seg = max(0.25, L2 - f);
	float s2_u_local = dot(P - B2, t2);
	float s2_v = dot(P - B2, n2);
	float s2_d2 = 1e9;
	if (s2_u_local >= -0.08 && s2_u_local <= L2_seg + u_pad_end && abs(s2_v) <= max_v_r) {
		vec2 q2 = B2 + t2 * clamp(s2_u_local, 0.0, L2_seg + u_pad_end);
		vec2 df2 = P - q2;
		s2_d2 = dot(df2, df2);
		if (s2_u_local > L2_seg) {
			vec2 df_end = P - u_p2;
			s2_d2 = dot(df_end, df_end);
		}
		float distal_bias = (theta > 0.6) ? 0.08 : 0.03;
		if (s2_d2 <= max_v_r2 && s2_d2 < best_d2 + distal_bias) {
			best_d2 = s2_d2;
			best_u = L1 + f + s2_u_local;
			best_v = s2_v;
			best_n = n2;
			best_part = 2;
		}
	}

	if (f > 0.06) {
		vec2 prev_pt = B1;
		for (int k = 1; k <= 8; k++) {
			float s0 = float(k - 1) / 8.0;
			float s1 = float(k) / 8.0;
			float omt = 1.0 - s1;
			vec2 cur_pt = omt * omt * B1 + 2.0 * omt * s1 * B_ctrl + s1 * s1 * B2;
			vec2 seg_n;
			vec3 pr = proj_seg(P, prev_pt, cur_pt, seg_n);
			if (pr.x >= -0.16 && pr.x <= 1.16 && abs(pr.y) <= max_v_r && pr.z <= max_v_r2 && pr.z < best_d2) {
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
	if (u_seg_mask == 1 && best_u > L1) {
		return res;
	}
	if (u_seg_mask == 2 && best_u <= L1) {
		return res;
	}

	bool is_inner_side = (best_v * outer_v_sign) < 0.0;
	if (is_inner_side && theta > 0.45 && s1_d2 < 10.5 && s2_d2 < 10.5) {
		float d_gap = abs(sqrt(s1_d2) - sqrt(s2_d2));
		if (d_gap < 0.95) {
			float c_w = (1.0 - d_gap / 0.95) * clamp((theta - 0.45) / 1.35, 0.0, 1.0);
			res.crease = c_w * u_crease_strength;
		}
	}

	float tex_u;
	float u_norm;
	if (best_u <= L1) {
		float frac1 = best_u / L1;
		tex_u = u_tex_u_start + frac1 * (u_tex_u_joint - u_tex_u_start);
		u_norm = clamp(frac1 * 0.5, 0.0, 0.5);
	} else {
		float frac2 = (best_u - L1) / L2;
		tex_u = u_tex_u_joint + frac2 * (u_tex_u_end - u_tex_u_joint);
		u_norm = clamp(0.5 + frac2 * 0.5, 0.5, 1.0);
	}

	float w_scale = eval_width_profile(u_norm, bend_sin);
	if (!is_inner_side && theta > 0.55) {
		float cap_bell = exp(-pow((u_norm - 0.50) * 4.8, 2.0));
		w_scale *= (1.0 + 0.04 * bend_sin * cap_bell);
	}
	float v_scaled = best_v / w_scale;

	float fp = 0.0;
	res.color = sample_multiview(tex_u, v_scaled, tex_half_w, sub_rank, fp);
	res.feat_prio = fp;
	res.v_sign = (best_v >= 0.0) ? 1.0 : -1.0;
	res.world_normal = normalize(best_n * res.v_sign);
	res.is_distal = (best_u > L1) ? 1.0 : 0.0;
	return res;
}

EvalResult eval_4chain(vec2 P, int sub_rank) {
	EvalResult res;
	res.color = vec4(0.0);
	res.feat_prio = 0.0;
	res.world_normal = vec2(1.0, 0.0);
	res.v_sign = 1.0;
	res.crease = 0.0;
	res.is_distal = 0.0;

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

	float max_w = max(u_width_profile.x, u_width_profile.w);
	float max_r2 = pow(u_src_size_1x.x * 0.55 * max_w + 1.0, 2.0);
	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	vec2 best_n = vec2(1.0, 0.0);
	float acc_l = 0.0;

	for (int i = 0; i < 3; i++) {
		vec2 seg_n;
		vec3 pr = proj_seg(P, pts[i], pts[i + 1], seg_n);
		float u_loc = pr.x * lens[i];
		float allow_lo = (i == 0) ? -u_pad_start : -0.18;
		float allow_hi = (i == 2) ? (lens[i] + u_pad_end) : (lens[i] + 0.18);
		if (u_loc >= allow_lo && u_loc <= allow_hi) {
			float d2 = pr.z;
			if (i == 0 && u_loc < 0.0) {
				vec2 df = P - pts[0];
				d2 = dot(df, df);
			} else if (i == 2 && u_loc > lens[i]) {
				vec2 df = P - pts[3];
				d2 = dot(df, df);
			}
			if (d2 <= max_r2 && d2 < best_d2) {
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
	float frac = clamp(best_u / max(0.5, total_l), 0.0, 1.0);
	float w_sc = mix(u_width_profile.x, u_width_profile.w, frac);
	float tex_u = u_tex_u_start + (best_u / max(0.5, total_l)) * (u_tex_u_end - u_tex_u_start);
	float v_scaled = best_v / max(0.35, w_sc);
	float fp = 0.0;
	res.color = sample_multiview(tex_u, v_scaled, u_src_size_1x.x * 0.52, sub_rank, fp);
	res.feat_prio = fp;
	res.v_sign = (best_v >= 0.0) ? 1.0 : -1.0;
	res.world_normal = normalize(best_n * res.v_sign);
	return res;
}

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

void fragment() {
	vec2 P_center = floor(UV * u_canvas_size) + vec2(0.5);
	if (P_center.x < u_bbox.x || P_center.y < u_bbox.y || P_center.x > u_bbox.z || P_center.y > u_bbox.w) {
		discard;
	}

	vec4 samples[16];
	float s_weights[16];
	float s_feat[16];
	int hit_count = 0;
	int feat_hits = 0;
	vec2 avg_norm = vec2(0.0);
	float avg_vsign = 0.0;
	float max_crease = 0.0;
	float distal_votes = 0.0;

	int idx = 0;
	for (int sy = 0; sy < 4; sy++) {
		float oy = (float(sy) - 1.5) * 0.25;
		for (int sx = 0; sx < 4; sx++) {
			float ox = (float(sx) - 1.5) * 0.25;
			vec2 Ps = P_center + vec2(ox, oy);
			int sub_rank = bayer4x4(sx, sy);
			EvalResult er = (u_mode == 0) ? eval_2bone(Ps, sub_rank) : eval_4chain(Ps, sub_rank);
			samples[idx] = er.color;
			s_feat[idx] = er.feat_prio;
			bool is_inner = (sx == 1 || sx == 2) && (sy == 1 || sy == 2);
			s_weights[idx] = is_inner ? 1.08 : 1.0;
			if (er.color.a > 0.5) {
				hit_count += 1;
				if (er.feat_prio > 0.45) {
					feat_hits += 1;
				}
				avg_norm += er.world_normal;
				avg_vsign += er.v_sign;
				max_crease = max(max_crease, er.crease);
				distal_votes += er.is_distal;
			}
			idx += 1;
		}
	}

	int eff_thr = (feat_hits >= 4) ? max(5, u_alpha_threshold - 2) : u_alpha_threshold;
	if (hit_count < eff_thr) {
		discard;
	}

	vec3 best_rgb = vec3(0.0);
	float best_score = -1.0;
	for (int i = 0; i < 16; i++) {
		if (samples[i].a <= 0.5) {
			continue;
		}
		float sc = s_feat[i] * 1.15;
		for (int j = 0; j < 16; j++) {
			if (samples[j].a > 0.5) {
				vec3 df = samples[i].rgb - samples[j].rgb;
				if (dot(df, df) < 0.0006) {
					sc += s_weights[j];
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
		float eff_depth = (distal_votes > float(hit_count) * 0.5) ? u_depth_distal : u_depth_proximal;
		float g_packed = (float(mat_id) + round(u_sep_mode) * 16.0) / 255.0;
		COLOR = vec4(u_part_id / 255.0, g_packed, eff_depth / 255.0, 1.0);
	} else {
		vec3 final_rgb = best_rgb;
		if (u_relight_strength > 0.01 && (mat_id == 0 || mat_id == 1 || mat_id == 2)) {
			vec2 wn = (length(avg_norm) > 0.001) ? normalize(avg_norm) : vec2(1.0, 0.0);
			vec2 key_dir = normalize(vec2(KEY_LIGHT.x * u_facing_sign, KEY_LIGHT.y));
			float world_lit = dot(wn, key_dir);
			float rest_lit = (avg_vsign >= 0.0 ? 1.0 : -1.0) * KEY_LIGHT.x;
			float raw_diff = (world_lit - rest_lit) * u_relight_strength;
			float stable_diff = (abs(raw_diff) > 0.22) ? (raw_diff - sign(raw_diff) * 0.22) * 1.35 : 0.0;
			float delta_steps = stable_diff - max_crease * 0.95;
			int max_sh = (mat_id == 0) ? 4 : ((mat_id == 1) ? 3 : 4);
			int new_sh = clamp(shade_idx + int(round(delta_steps)), 0, max_sh);
			final_rgb = texelFetch(u_palette_lut, ivec2(new_sh, mat_id), 0).rgb;
		}
		COLOR = vec4(final_rgb, 1.0);
	}
}
