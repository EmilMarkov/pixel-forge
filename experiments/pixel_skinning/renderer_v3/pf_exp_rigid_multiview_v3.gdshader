shader_type canvas_item;

// Experimental Pixel Skinning v3 — Multi-View Landmark-Guided 4x4 Rigid RotSprite Shader
// (Heads, Hair Buns, Boots, Hands, Tool Bags, Multi-View Brass Tuning Fork)
// Поддерживает:
//   - 0 = Nearest View Selection
//   - 1 = Single View Warp (лёгкий сдвиг внутренних черт лица/деталей без искажения контура)
//   - 2 = Landmark-Based Multi-View Reconstruction (двойной ракурс с выравниванием черт лица/носа/глаз
//         и семантическим правилом видимости поверхности §31 — без растягивания скрытого глаза и без crossfade-мыла!)
//   - Управляемое перспективное масштабирование осей (u_axis_scale) и защита тонких 1px зубцов камертона!

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_feature_mask_tex : filter_nearest, repeat_disable;
uniform sampler2D u_part_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_feature_mask_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;

uniform int u_has_feature_mask = 0;
uniform int u_has_feature_mask_b = 0;
uniform int u_recon_mode = 2; // 0=Nearest, 1=SingleWarp, 2=LandmarkMultiView
uniform float u_view_t = 0.0;
uniform float u_single_warp_px = 0.0;
// Семантические X-точки для жёсткой части: (left_x, landmark_x, right_x, landmark_vis) в 1x координатах!
uniform vec4 u_lm_a = vec4(2.0, 9.0, 16.0, 0.0);
uniform vec4 u_lm_b = vec4(2.0, 9.0, 16.0, 0.0);

uniform vec2 u_canvas_size = vec2(112.0, 104.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 112.0, 104.0);

uniform vec2 u_src_size_1x = vec2(18.0, 16.0);
uniform vec2 u_pos = vec2(56.0, 50.0);
uniform vec2 u_pivot = vec2(9.0, 13.0);
uniform float u_rot_rad = 0.0;
uniform float u_flip_x = 1.0;
uniform vec2 u_axis_scale = vec2(1.0, 1.0); // для мягкого перспективного укорочения жёстких частей!

uniform int u_alpha_threshold = 7;
uniform int u_thin_alpha_threshold = 4;
uniform float u_preserve_dark_eye = 0.0;

uniform int u_id_pass = 0;
uniform float u_part_id = 10.0;
uniform float u_depth_rank = 20.0;
uniform float u_sep_mode = 1.0;

int bayer4x4(int sx, int sy) {
	const int M[16] = int[16](
		0,  8,  2, 10,
		12, 4, 14,  6,
		3, 11,  1,  9,
		15, 7, 13,  5
	);
	return M[sy * 4 + sx];
}

float map_lm_x(float x_t, vec4 lm_src, vec4 lm_mid) {
	if (lm_mid.w > 0.5 && (lm_mid.y - lm_mid.x) > 1.2 && (lm_mid.z - lm_mid.y) > 1.2 &&
		(lm_src.y - lm_src.x) > 1.2 && (lm_src.z - lm_src.y) > 1.2) {
		if (x_t <= lm_mid.y) {
			float k = (x_t - lm_mid.x) / max(0.5, lm_mid.y - lm_mid.x);
			return lm_src.x + k * (lm_src.y - lm_src.x);
		} else {
			float k = (x_t - lm_mid.y) / max(0.5, lm_mid.z - lm_mid.y);
			return lm_src.y + k * (lm_src.z - lm_src.y);
		}
	}
	float k = (x_t - lm_mid.x) / max(1.0, lm_mid.z - lm_mid.x);
	return lm_src.x + k * (lm_src.z - lm_src.x);
}

vec4 fetch_view_px(int view_idx, vec2 lpx, out float feat_p) {
	feat_p = 0.0;
	if (lpx.x < 0.0 || lpx.y < 0.0 || lpx.x >= u_src_size_1x.x || lpx.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = lpx / u_src_size_1x;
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

vec4 sample_rigid_mv(vec2 P, float ca, float sa, int sub_rank, out float feat_p) {
	feat_p = 0.0;
	vec2 rel = P - u_pos;
	vec2 unrot = vec2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
	unrot /= max(vec2(0.45), u_axis_scale);
	unrot.x *= u_flip_x;
	vec2 lpx = unrot + u_pivot;

	if (u_recon_mode == 0) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		return fetch_view_px(pick, lpx, feat_p);
	}
	if (u_recon_mode == 1) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		vec2 lp = lpx;
		if (abs(u_single_warp_px) > 0.01) {
			float xn = clamp((lp.x - u_pivot.x) / max(2.0, u_src_size_1x.x * 0.42), -1.0, 1.0);
			float ef = 1.0 - smoothstep(0.55, 0.98, abs(xn));
			lp.x += u_single_warp_px * cos(xn * 1.25) * ef;
		}
		return fetch_view_px(pick, lp, feat_p);
	}

	float t = clamp(u_view_t, 0.0, 1.0);
	if (t <= 0.001) {
		return fetch_view_px(0, lpx, feat_p);
	}
	if (t >= 0.999) {
		return fetch_view_px(1, lpx, feat_p);
	}

	// Семантическая видимость поверхности (§31):
	// Для головы/лица (u_preserve_dark_eye > 0.5) используем Landmark-Aligned Dominant View, чтобы
	// 1px зрачок никогда не «разбавлялся» голосованием со вторым ракурсом на границе 67.5° / 112.5°!
	float both_vis = min(u_lm_a.w, u_lm_b.w);
	vec4 lm_mid = vec4(
		mix(u_lm_a.x, u_lm_b.x, t),
		mix(u_lm_a.y, u_lm_b.y, t),
		mix(u_lm_a.z, u_lm_b.z, t),
		both_vis
	);
	vec2 lpx_a = vec2(map_lm_x(lpx.x, u_lm_a, lm_mid), lpx.y);
	vec2 lpx_b = vec2(map_lm_x(lpx.x, u_lm_b, lm_mid), lpx.y);

	if (u_preserve_dark_eye > 0.5) {
		int dom = (t >= 0.5) ? 1 : 0;
		return fetch_view_px(dom, (dom == 1) ? lpx_b : lpx_a, feat_p);
	}

	int thresh = int(round(t * 16.0));
	int primary = (sub_rank < thresh) ? 1 : 0;
	float fp_p = 0.0;
	vec4 c_p = fetch_view_px(primary, (primary == 1) ? lpx_b : lpx_a, fp_p);
	if (c_p.a <= 0.5) {
		int other = 1 - primary;
		float fp_o = 0.0;
		vec4 c_o = fetch_view_px(other, (other == 1) ? lpx_b : lpx_a, fp_o);
		if (c_o.a > 0.5 && lpx.x >= lm_mid.x - 0.5 && lpx.x <= lm_mid.z + 0.5) {
			feat_p = fp_o;
			return c_o;
		}
	}
	feat_p = fp_p;
	return c_p;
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

	float ca = cos(u_rot_rad);
	float sa = sin(u_rot_rad);

	bool is_identity_exact = (abs(u_rot_rad) < 0.002) && (length(u_axis_scale - vec2(1.0)) < 0.005)
		&& ((u_recon_mode == 0) || (u_view_t <= 0.001) || (u_view_t >= 0.999));

	if (is_identity_exact) {
		float fp0 = 0.0;
		vec4 exact_c = sample_rigid_mv(P_center, 1.0, 0.0, 0, fp0);
		if (exact_c.a <= 0.5) {
			discard;
		}
		if (u_id_pass == 1) {
			int mat_id = find_palette_coord(exact_c.rgb).y;
			float g_packed = (float(mat_id) + round(u_sep_mode) * 16.0) / 255.0;
			COLOR = vec4(u_part_id / 255.0, g_packed, u_depth_rank / 255.0, 1.0);
		} else {
			COLOR = vec4(exact_c.rgb, 1.0);
		}
	} else {
		vec4 samples[16];
		float s_weights[16];
		float s_feat[16];
		int hit_count = 0;
		int thin_hits = 0;

		int idx = 0;
		for (int sy = 0; sy < 4; sy++) {
			float oy = (float(sy) - 1.5) * 0.25;
			for (int sx = 0; sx < 4; sx++) {
				float ox = (float(sx) - 1.5) * 0.25;
				vec2 Ps = P_center + vec2(ox, oy);
				float fp = 0.0;
				vec4 sc = sample_rigid_mv(Ps, ca, sa, bayer4x4(sx, sy), fp);
				samples[idx] = sc;
				s_feat[idx] = fp;
				bool is_inner = (sx == 1 || sx == 2) && (sy == 1 || sy == 2);
				s_weights[idx] = is_inner ? 1.08 : 1.0;
				if (sc.a > 0.5) {
					hit_count += 1;
					if (fp > 0.45) {
						thin_hits += 1;
					}
				}
				idx += 1;
			}
		}

		int eff_thr = (thin_hits >= 3) ? u_thin_alpha_threshold : u_alpha_threshold;
		if (hit_count < eff_thr) {
			discard;
		}

		vec3 best_rgb = vec3(0.0);
		float best_score = -1.0;
		for (int i = 0; i < 16; i++) {
			if (samples[i].a <= 0.5) {
				continue;
			}
			float sc = s_feat[i] * 1.40;
			float luma = dot(samples[i].rgb, vec3(0.299, 0.587, 0.114));
			if (u_preserve_dark_eye > 0.5 && luma < 0.12) {
				sc += 2.2;
			} else if (luma > 0.78) {
				sc += 1.05;
			}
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

		if (u_id_pass == 1) {
			int mat_id = find_palette_coord(best_rgb).y;
			float g_packed = (float(mat_id) + round(u_sep_mode) * 16.0) / 255.0;
			COLOR = vec4(u_part_id / 255.0, g_packed, u_depth_rank / 255.0, 1.0);
		} else {
			COLOR = vec4(best_rgb, 1.0);
		}
	}
}
