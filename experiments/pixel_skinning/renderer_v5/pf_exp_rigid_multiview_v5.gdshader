shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, depth_test_default;

// Experimental Pixel Skinning v5 — 2.5D Hardware Z-Buffer + CleanEdge 3x3 + Analytical BoneFlow Rigid Multi-View Shader
// (Heads, Capelets, Boots, Hands, Tool Bags, Brass Tuning Fork)

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_part_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_aux_tex : filter_nearest, repeat_disable;
uniform sampler2D u_aux_tex_b : filter_nearest, repeat_disable;

uniform int u_recon_mode = 2;
uniform float u_view_t = 0.0;
uniform float u_single_warp_px = 0.0;
uniform vec4 u_lm_a = vec4(8.0, 21.0, 34.0, 0.0);
uniform vec4 u_lm_b = vec4(8.0, 21.0, 34.0, 0.0);

uniform vec2 u_canvas_size = vec2(256.0, 238.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 256.0, 238.0);
uniform float u_art_scale = 2.2857;

uniform vec2 u_src_size_1x = vec2(42.0, 36.0);
uniform vec2 u_pos = vec2(128.0, 100.0);
uniform vec2 u_pivot = vec2(21.0, 28.0);
uniform float u_rot_rad = 0.0;
uniform float u_flip_x = 1.0;
uniform vec2 u_axis_scale = vec2(1.0, 1.0);

// Предыдущий кадр для аналитического Bone-Advected Optical Flow
uniform vec2 u_prev_pos = vec2(128.0, 100.0);
uniform float u_prev_rot_rad = 0.0;
uniform float u_prev_flip_x = 1.0;
uniform vec2 u_prev_axis_scale = vec2(1.0, 1.0);
uniform float u_flow_valid = 0.0;

uniform int u_alpha_threshold = 7;
uniform float u_preserve_dark_eye = 0.0;

// 2.5D аппаратный Z-буфер и абляционные флаги v5
uniform float u_enable_cleanedge = 1.0;
uniform float u_enable_25d_z = 1.0;
uniform float u_reverse_z = 1.0;

uniform int u_pass_mode = 0; // 0=Color, 1=Meta, 2=Flow
uniform float u_part_id = 10.0;
uniform float u_conn_group = 2.0;
uniform float u_z_base = 76.0;
uniform float u_z_tilt_x = 0.0;
uniform float u_z_tilt_y = 0.0;
uniform float u_z_flat = 76.0;
uniform float u_thickness_z = 6.0;

struct SampleOut {
	vec4 color;
	float height;
	float feat;
};

vec3 srgb_to_linear(vec3 c) {
	vec3 cc = clamp(c, vec3(0.0), vec3(1.0));
	return mix(cc / 12.92, pow((cc + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), cc));
}

bool ce_similar(vec4 a, vec4 b) {
	bool ta = a.a < 0.5;
	bool tb = b.a < 0.5;
	if (ta && tb) {
		return true;
	}
	if (ta != tb) {
		return false;
	}
	vec3 d = a.rgb - b.rgb;
	return dot(d, d) < 0.028;
}

vec4 fetch_tex_cell(int view_idx, vec2 cell) {
	if (cell.x < 0.0 || cell.y < 0.0 || cell.x >= u_src_size_1x.x || cell.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = (cell + vec2(0.5)) / u_src_size_1x;
	return (view_idx == 1) ? texture(u_part_tex_b, uv) : texture(u_part_tex, uv);
}

vec4 fetch_aux_cell(int view_idx, vec2 cell) {
	if (cell.x < 0.0 || cell.y < 0.0 || cell.x >= u_src_size_1x.x || cell.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	vec2 uv = (cell + vec2(0.5)) / u_src_size_1x;
	return (view_idx == 1) ? texture(u_aux_tex_b, uv) : texture(u_aux_tex, uv);
}

SampleOut fetch_view_px(int view_idx, vec2 lpx) {
	SampleOut so;
	so.color = vec4(0.0);
	so.height = 0.0;
	so.feat = 0.0;

	if (lpx.x < 0.0 || lpx.y < 0.0 || lpx.x >= u_src_size_1x.x || lpx.y >= u_src_size_1x.y) {
		return so;
	}

	vec2 cell = floor(lpx);
	vec4 cE = fetch_tex_cell(view_idx, cell);
	vec4 auxE = fetch_aux_cell(view_idx, cell);

	if (u_enable_cleanedge < 0.5 || auxE.g > 0.5) {
		so.color = cE;
		so.height = auxE.r;
		so.feat = auxE.g;
		return so;
	}

	// CleanEdge (torcado 2022) — 1:1, 2:1 и 1:2 аналитическая реконструкция границ
	vec2 f = fract(lpx);
	float sx = (f.x < 0.5) ? -1.0 : 1.0;
	float sy = (f.y < 0.5) ? -1.0 : 1.0;
	float qx = (f.x < 0.5) ? f.x : (1.0 - f.x);
	float qy = (f.y < 0.5) ? f.y : (1.0 - f.y);

	vec4 Nx = fetch_tex_cell(view_idx, cell + vec2(sx, 0.0));
	vec4 Ny = fetch_tex_cell(view_idx, cell + vec2(0.0, sy));

	if (ce_similar(Nx, Ny) && !ce_similar(cE, Nx)) {
		vec4 Nxy = fetch_tex_cell(view_idx, cell + vec2(sx, sy));
		vec4 Nx2 = fetch_tex_cell(view_idx, cell + vec2(-sx, 0.0));
		vec4 Ny2 = fetch_tex_cell(view_idx, cell + vec2(0.0, -sy));
		vec4 N_ny_nx2 = fetch_tex_cell(view_idx, cell + vec2(-sx, sy));
		vec4 N_nx_ny2 = fetch_tex_cell(view_idx, cell + vec2(sx, -sy));

		bool shallow_2_1 = ce_similar(Ny, N_ny_nx2) && ce_similar(cE, Nx2) && !ce_similar(cE, N_ny_nx2);
		bool steep_1_2 = ce_similar(Nx, N_nx_ny2) && ce_similar(cE, Ny2) && !ce_similar(cE, N_nx_ny2);

		bool take_nb = false;
		vec2 nb_off = vec2(sx, 0.0);
		if (shallow_2_1 && (0.5 * qx + qy < 0.5)) {
			take_nb = true;
			nb_off = vec2(0.0, sy);
		} else if (steep_1_2 && (qx + 0.5 * qy < 0.5)) {
			take_nb = true;
			nb_off = vec2(sx, 0.0);
		} else if ((qx + qy < 0.5) && (!ce_similar(cE, Nxy) || Nx.a < 0.5)) {
			take_nb = true;
			nb_off = (qx < qy) ? vec2(sx, 0.0) : vec2(0.0, sy);
		}

		if (take_nb) {
			vec4 nb_c = fetch_tex_cell(view_idx, cell + nb_off);
			vec4 nb_a = fetch_aux_cell(view_idx, cell + nb_off);
			so.color = nb_c;
			so.height = nb_a.r;
			so.feat = nb_a.g;
			return so;
		}
	}

	so.color = cE;
	so.height = auxE.r;
	so.feat = auxE.g;
	return so;
}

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

SampleOut sample_rigid_mv(vec2 P, float ca, float sa, out vec2 lpx_out) {
	vec2 rel = P - u_pos;
	vec2 unrot = vec2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
	unrot /= max(vec2(0.45), u_axis_scale);
	unrot.x *= u_flip_x;
	vec2 lpx = unrot + u_pivot;
	lpx_out = lpx;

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

vec2 compute_prev_pos_rigid(vec2 lpx) {
	vec2 loc = lpx - u_pivot;
	loc.x *= u_prev_flip_x;
	loc *= u_prev_axis_scale;
	float pca = cos(u_prev_rot_rad);
	float psa = sin(u_prev_rot_rad);
	return u_prev_pos + vec2(loc.x * pca - loc.y * psa, loc.x * psa + loc.y * pca);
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

	vec3 chosen_rgb = vec3(0.0);
	float avg_h = 0.0;
	float max_feat = 0.0;
	int hit_count = 16;
	vec2 lpx_center = u_pivot;

	if (is_identity_exact) {
		SampleOut ex = sample_rigid_mv(P_center, 1.0, 0.0, lpx_center);
		if (ex.color.a <= 0.5) {
			discard;
		}
		chosen_rgb = ex.color.rgb;
		avg_h = ex.height;
		max_feat = ex.feat;
		hit_count = 16;
	} else {
		vec4 samples[16];
		float s_weights[16];
		float s_feats[16];
		hit_count = 0;
		float sum_h = 0.0;
		vec2 sum_lpx = vec2(0.0);

		int idx = 0;
		for (int sy = 0; sy < 4; sy++) {
			float oy = (float(sy) - 1.5) * 0.25;
			for (int sx = 0; sx < 4; sx++) {
				float ox = (float(sx) - 1.5) * 0.25;
				vec2 Ps = P_center + vec2(ox, oy);
				vec2 lp;
				SampleOut sc = sample_rigid_mv(Ps, ca, sa, lp);
				samples[idx] = sc.color;
				s_feats[idx] = sc.feat;
				bool is_inner = (sx == 1 || sx == 2) && (sy == 1 || sy == 2);
				s_weights[idx] = is_inner ? 1.10 : 1.0;
				if (sc.color.a > 0.5) {
					hit_count += 1;
					sum_h += sc.height;
					max_feat = max(max_feat, sc.feat);
					sum_lpx += lp;
				}
				idx += 1;
			}
		}

		if (hit_count < u_alpha_threshold) {
			discard;
		}

		float inv_h = 1.0 / float(hit_count);
		avg_h = sum_h * inv_h;
		lpx_center = sum_lpx * inv_h;

		vec3 best_rgb = vec3(0.0);
		float best_score = -1.0;
		for (int i = 0; i < 16; i++) {
			if (samples[i].a <= 0.5) {
				continue;
			}
			float sc = 0.0;
			float luma = dot(samples[i].rgb, vec3(0.299, 0.587, 0.114));
			bool is_gold_metal = (luma > 0.50) && ((samples[i].r - samples[i].b) > 0.16);
			if (u_preserve_dark_eye > 0.5 && s_feats[i] > 0.5 && luma < 0.22) {
				sc += 2.15;
			} else if (is_gold_metal) {
				sc += 2.05;
			} else if (luma > 0.80) {
				sc += 0.90;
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
		chosen_rgb = best_rgb;
	}

	vec2 rel_loc = (lpx_center - u_pivot) / max(vec2(1.0), u_src_size_1x);
	float z_tilt = rel_loc.x * u_z_tilt_x + rel_loc.y * u_z_tilt_y;
	float z_phys = (u_enable_25d_z > 0.5)
		? (u_z_base + z_tilt + (avg_h - 0.35) * u_thickness_z)
		: u_z_flat;
	float z_norm = clamp(z_phys / 120.0, 0.01, 0.99);
	DEPTH = mix(1.0 - z_norm, z_norm, u_reverse_z);

	if (u_pass_mode == 1) {
		float cg_int = clamp(round(u_conn_group), 0.0, 15.0);
		float feat_bit = (max_feat > 0.5) ? 1.0 : 0.0;
		float conf_3b = clamp(floor(float(hit_count - 1) * 0.5), 0.0, 7.0);
		float g_packed = (cg_int * 16.0 + feat_bit * 8.0 + conf_3b) / 255.0;
		ALBEDO = srgb_to_linear(vec3(u_part_id / 255.0, g_packed, z_norm));
	} else if (u_pass_mode == 2) {
		vec2 P_prev = compute_prev_pos_rigid(lpx_center);
		vec2 flow = P_center - P_prev;
		float fx = clamp(flow.x / 32.0 * 0.5 + 0.5, 0.0, 1.0);
		float fy = clamp(flow.y / 32.0 * 0.5 + 0.5, 0.0, 1.0);
		float h7 = clamp(floor(avg_h * 127.0 + 0.5), 0.0, 127.0);
		float fv = (u_flow_valid > 0.5) ? 1.0 : 0.0;
		float b_packed = (h7 * 2.0 + fv) / 255.0;
		ALBEDO = srgb_to_linear(vec3(fx, fy, b_packed));
	} else {
		ALBEDO = srgb_to_linear(chosen_rgb);
	}
}
