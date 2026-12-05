shader_type canvas_item;

// Experimental Pixel Skinning v2 — 4x4 Stratified Pixel-Aware Rigid RotSprite Shader
// (Head, Hair Bun, Boots, Expressive Hands, Tool Bag, Sleek Brass Tuning Fork)
// 1) 100% жёсткое преобразование (ноль резинового растяжения).
// 2) 4x4 стратифицированный суперсэмплинг (16 субпикселей) на Scale3x-текстуре с center-weighted tie-breaking
//    -> устраняет мерцание тонких 1px зубцов камертона, глаз, пряжки и носков сапог!
// 3) Семантическая защита тонких художественных деталей (u_feature_mask_tex + защита глаза #1a1418).

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_feature_mask_tex : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;
uniform int u_has_feature_mask = 0;

uniform vec2 u_canvas_size = vec2(112.0, 104.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 112.0, 104.0);

uniform vec2 u_src_size_1x = vec2(16.0, 14.0);
uniform vec2 u_pos = vec2(56.0, 50.0);
uniform vec2 u_pivot = vec2(8.0, 12.0);
uniform float u_rot_rad = 0.0;
uniform float u_flip_x = 1.0;

uniform int u_alpha_threshold = 7;     // из 16 субпикселей (43.75%)
uniform int u_thin_alpha_threshold = 4; // для помеченных 1px тонких элементов (зубцы вилки, шпилька)
uniform float u_preserve_dark_eye = 0.0;

uniform int u_id_pass = 0;
uniform float u_part_id = 10.0;
uniform float u_depth_rank = 20.0;
uniform float u_sep_mode = 1.0;

vec4 sample_rigid_1x(vec2 P, float ca, float sa, out float feat_p) {
	feat_p = 0.0;
	vec2 rel = P - u_pos;
	vec2 unrot = vec2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
	unrot.x *= u_flip_x;
	vec2 lpx = unrot + u_pivot;
	if (lpx.x < 0.0 || lpx.y < 0.0 || lpx.x >= u_src_size_1x.x || lpx.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = lpx / u_src_size_1x;
	vec4 c = texture(u_part_tex, uv);
	if (u_has_feature_mask == 1 && c.a > 0.5) {
		feat_p = texture(u_feature_mask_tex, uv).r;
	}
	return c;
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

	// Точный 1:1 перенос при нулевом повороте (0 искажений лица и профиля!)
	if (abs(u_rot_rad) < 0.002) {
		float fp0 = 0.0;
		vec4 exact_c = sample_rigid_1x(P_center, 1.0, 0.0, fp0);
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
				vec4 sc = sample_rigid_1x(Ps, ca, sa, fp);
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
				sc += 2.2; // защита зрачка #1a1418 при повороте головы в перекате
			} else if (luma > 0.78) {
				sc += 1.1; // защита блика глаза и острой кромки бронзы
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
