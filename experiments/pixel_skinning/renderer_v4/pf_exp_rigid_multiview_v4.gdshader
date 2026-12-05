shader_type canvas_item;

// Experimental Pixel Skinning v4 — Direct Artwork Rigid Multi-View RotSprite Shader
// (Heads, Capelets, Boots, Hands, Tool Bags, Brass Tuning Fork)
// Сохраняет 100% оригинальных пикселей Master Artwork без LUT-квантизации и без Байер-ряби.

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_part_tex_b : filter_nearest, repeat_disable;

uniform int u_recon_mode = 2; // 0=Nearest, 1=SingleWarp, 2=LandmarkMultiView
uniform float u_view_t = 0.0;
uniform float u_single_warp_px = 0.0;
uniform vec4 u_lm_a = vec4(8.0, 21.0, 34.0, 0.0);
uniform vec4 u_lm_b = vec4(8.0, 21.0, 34.0, 0.0);

uniform vec2 u_canvas_size = vec2(264.0, 256.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 264.0, 256.0);
uniform float u_art_scale = 2.2857;

uniform vec2 u_src_size_1x = vec2(42.0, 36.0);
uniform vec2 u_pos = vec2(132.0, 100.0);
uniform vec2 u_pivot = vec2(21.0, 28.0);
uniform float u_rot_rad = 0.0;
uniform float u_flip_x = 1.0;
uniform vec2 u_axis_scale = vec2(1.0, 1.0);

uniform int u_alpha_threshold = 7;
uniform float u_preserve_dark_eye = 0.0;

uniform int u_id_pass = 0;
uniform float u_part_id = 10.0;
uniform float u_depth_rank = 20.0;
uniform float u_sep_mode = 1.0;

float map_lm_x(float x_t, vec4 lm_src, vec4 lm_mid) {
	float min_span = max(1.2, 1.2 * u_art_scale);
	if (lm_mid.w > 0.5 && (lm_mid.y - lm_mid.x) > min_span && (lm_mid.z - lm_mid.y) > min_span &&
		(lm_src.y - lm_src.x) > min_span && (lm_src.z - lm_src.y) > min_span) {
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

vec4 fetch_view_px(int view_idx, vec2 lpx) {
	if (lpx.x < 0.0 || lpx.y < 0.0 || lpx.x >= u_src_size_1x.x || lpx.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = lpx / u_src_size_1x;
	return (view_idx == 1) ? texture(u_part_tex_b, uv) : texture(u_part_tex, uv);
}

vec4 sample_rigid_mv(vec2 P, float ca, float sa) {
	vec2 rel = P - u_pos;
	vec2 unrot = vec2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
	unrot /= max(vec2(0.45), u_axis_scale);
	unrot.x *= u_flip_x;
	vec2 lpx = unrot + u_pivot;

	if (u_recon_mode == 0) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		return fetch_view_px(pick, lpx);
	}
	if (u_recon_mode == 1) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		vec2 lp = lpx;
		if (abs(u_single_warp_px) > 0.01) {
			float xn = clamp((lp.x - u_pivot.x) / max(2.0, u_src_size_1x.x * 0.42), -1.0, 1.0);
			float ef = 1.0 - smoothstep(0.55, 0.98, abs(xn));
			lp.x += u_single_warp_px * cos(xn * 1.25) * ef;
		}
		return fetch_view_px(pick, lp);
	}

	float t = clamp(u_view_t, 0.0, 1.0);
	if (t <= 0.001) {
		return fetch_view_px(0, lpx);
	}
	if (t >= 0.999) {
		return fetch_view_px(1, lpx);
	}

	float both_vis = min(u_lm_a.w, u_lm_b.w);
	vec4 lm_mid = vec4(
		mix(u_lm_a.x, u_lm_b.x, t),
		mix(u_lm_a.y, u_lm_b.y, t),
		mix(u_lm_a.z, u_lm_b.z, t),
		both_vis
	);
	int dom = (t >= 0.5) ? 1 : 0;
	vec2 lpx_d = vec2(map_lm_x(lpx.x, (dom == 1) ? u_lm_b : u_lm_a, lm_mid), lpx.y);
	return fetch_view_px(dom, lpx_d);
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
		vec4 exact_c = sample_rigid_mv(P_center, 1.0, 0.0);
		if (exact_c.a <= 0.5) {
			discard;
		}
		if (u_id_pass == 1) {
			float g_packed = (round(u_sep_mode) * 16.0) / 255.0;
			COLOR = vec4(u_part_id / 255.0, g_packed, u_depth_rank / 255.0, 1.0);
		} else {
			COLOR = vec4(exact_c.rgb, 1.0);
		}
	} else {
		vec4 samples[16];
		float s_weights[16];
		int hit_count = 0;

		int idx = 0;
		for (int sy = 0; sy < 4; sy++) {
			float oy = (float(sy) - 1.5) * 0.25;
			for (int sx = 0; sx < 4; sx++) {
				float ox = (float(sx) - 1.5) * 0.25;
				vec2 Ps = P_center + vec2(ox, oy);
				vec4 sc = sample_rigid_mv(Ps, ca, sa);
				samples[idx] = sc;
				bool is_inner = (sx == 1 || sx == 2) && (sy == 1 || sy == 2);
				s_weights[idx] = is_inner ? 1.10 : 1.0;
				if (sc.a > 0.5) {
					hit_count += 1;
				}
				idx += 1;
			}
		}

		if (hit_count < u_alpha_threshold) {
			discard;
		}

		vec3 best_rgb = vec3(0.0);
		float best_score = -1.0;
		for (int i = 0; i < 16; i++) {
			if (samples[i].a <= 0.5) {
				continue;
			}
			float sc = 0.0;
			float luma = dot(samples[i].rgb, vec3(0.299, 0.587, 0.114));
			bool is_gold_metal = (luma > 0.52) && ((samples[i].r - samples[i].b) > 0.16);
			if (u_preserve_dark_eye > 0.5 && luma < 0.14) {
				sc += 1.65;
			} else if (is_gold_metal) {
				// Сохраняем чёткое золотистое тело тонких зубцов латунного камертона при любых углах поворота!
				sc += 2.10;
			} else if (luma < 0.14 && hit_count < 11) {
				sc += 0.90;
			} else if (luma > 0.80) {
				sc += 0.95;
			}
			for (int j = 0; j < 16; j++) {
				if (samples[j].a > 0.5) {
					vec3 df = samples[i].rgb - samples[j].rgb;
					if (dot(df, df) < 0.0045) {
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
			float g_packed = (round(u_sep_mode) * 16.0) / 255.0;
			COLOR = vec4(u_part_id / 255.0, g_packed, u_depth_rank / 255.0, 1.0);
		} else {
			COLOR = vec4(best_rgb, 1.0);
		}
	}
}
