shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, depth_test_default;

// Experimental Pixel Skinning v5 — 2.5D Hardware Z-Buffer + CleanEdge 3x3 + Analytical BoneFlow Curved Skinning Shader
// 3 прохода через один аппаратный 2.5D Z-буфер:
//   u_pass_mode == 0 : Color (прямой цвет Master Artwork без LUT, с CleanEdge 3x3 + 4x4 голосованием)
//   u_pass_mode == 1 : Meta  (R=PartID, G=ConnGroup|FeatProtect|EdgeConf, B=Depth2.5D)
//   u_pass_mode == 2 : Flow  (R=FlowX, G=FlowY, B=Height7bit|FlowValid)

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_part_tex_b : filter_nearest, repeat_disable;
uniform sampler2D u_aux_tex : filter_nearest, repeat_disable;
uniform sampler2D u_aux_tex_b : filter_nearest, repeat_disable;

uniform int u_recon_mode = 2;
uniform float u_view_t = 0.0;
uniform vec4 u_lm_a = vec4(-9.0, 0.0, 9.0, 0.0);
uniform vec4 u_lm_b = vec4(-9.0, 0.0, 9.0, 0.0);

uniform vec2 u_canvas_size = vec2(256.0, 238.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 256.0, 238.0);
uniform float u_art_scale = 2.2857;

uniform int u_mode = 0;     // 0 = 2-bone curved limb/torso/pelvis; 1 = 4-point cloth chain
uniform int u_seg_mask = 0; // 0 = full, 1 = proximal only, 2 = distal only

uniform vec2 u_p0 = vec2(128.0, 100.0);
uniform vec2 u_p1 = vec2(128.0, 120.0);
uniform vec2 u_p2 = vec2(128.0, 140.0);
uniform vec2 u_p3 = vec2(128.0, 160.0);

// Предыдущий кадр для аналитического Bone-Advected Optical Flow
uniform vec2 u_prev_p0 = vec2(128.0, 100.0);
uniform vec2 u_prev_p1 = vec2(128.0, 120.0);
uniform vec2 u_prev_p2 = vec2(128.0, 140.0);
uniform vec2 u_prev_p3 = vec2(128.0, 160.0);
uniform float u_flow_valid = 0.0;

uniform vec2 u_src_size_1x = vec2(26.0, 56.0);
uniform float u_tex_u_start = 5.0;
uniform float u_tex_u_joint = 27.5;
uniform float u_tex_u_end = 50.0;
uniform float u_tex_v_center = 13.0;
uniform float u_pad_start = 4.5;
uniform float u_pad_end = 4.0;
uniform float u_normal_flip = 1.0;
uniform int u_swap_uv = 0;

uniform vec4 u_width_profile = vec4(1.0, 1.0, 1.0, 1.0);
uniform float u_bend_thickness_comp = 0.07;
uniform float u_root_gusset = 0.0;
uniform float u_yaw_warp_px = 0.0;
uniform float u_foreshorten_w = 1.0;

uniform float u_joint_roundness = 4.8;
uniform float u_outer_cap_bulge = 1.1;
uniform float u_crease_strength = 0.25;
uniform int u_alpha_threshold = 7;

// 2.5D аппаратный Z-буфер и абляционные флаги v5
uniform float u_enable_cleanedge = 1.0;
uniform float u_enable_25d_z = 1.0;
uniform float u_reverse_z = 1.0;

uniform int u_pass_mode = 0; // 0=Color, 1=Meta, 2=Flow
uniform float u_part_id = 1.0;
uniform float u_conn_group = 1.0;
uniform float u_z_p0 = 50.0;
uniform float u_z_p1 = 50.0;
uniform float u_z_p2 = 50.0;
uniform float u_z_flat = 50.0;
uniform float u_thickness_z = 5.0;

struct SampleOut {
	vec4 color;
	float height;
	float feat;
};

struct EvalResult {
	vec4 color;
	float height;
	float feat;
	float crease;
	float z_bone;
	float u_norm;
	float best_v;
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
	return dot(d, d) < 0.028; // ~0.167 RGB euclidean distance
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

SampleOut sample_from_view(int view_idx, float u_px, float v_px) {
	SampleOut so;
	so.color = vec4(0.0);
	so.height = 0.0;
	so.feat = 0.0;

	vec2 px_coord = (u_swap_uv == 0) ? vec2(v_px, u_px) : vec2(u_px, v_px);
	if (px_coord.x < 0.0 || px_coord.y < 0.0 || px_coord.x >= u_src_size_1x.x || px_coord.y >= u_src_size_1x.y) {
		return so;
	}

	vec2 cell = floor(px_coord);
	vec4 cE = fetch_tex_cell(view_idx, cell);
	vec4 auxE = fetch_aux_cell(view_idx, cell);

	if (u_enable_cleanedge < 0.5 || auxE.g > 0.5) {
		so.color = cE;
		so.height = auxE.r;
		so.feat = auxE.g;
		return so;
	}

	// CleanEdge (torcado 2022) — аналитическая векторизация углов 1:1, 2:1 и 1:2 в текущем квадранте текселя!
	vec2 f = fract(px_coord);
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

float map_landmark_v(float v_target, vec4 lm_src, vec4 lm_mid) {
	float l_m = lm_mid.x;
	float f_m = lm_mid.y;
	float r_m = lm_mid.z;
	float l_s = lm_src.x;
	float f_s = lm_src.y;
	float r_s = lm_src.z;
	float min_span = max(0.8, 0.8 * u_art_scale);
	if (lm_mid.w > 0.5 && (f_m - l_m) > min_span && (r_m - f_m) > min_span && (f_s - l_s) > min_span && (r_s - f_s) > min_span) {
		if (v_target <= f_m) {
			float k = (v_target - l_m) / max(0.25, f_m - l_m);
			return l_s + k * (f_s - l_s);
		} else {
			float k = (v_target - f_m) / max(0.25, r_m - f_m);
			return f_s + k * (r_s - f_s);
		}
	}
	float k_lin = (v_target - l_m) / max(0.5, r_m - l_m);
	return l_s + k_lin * (r_s - l_s);
}

SampleOut sample_multiview(float u_px, float v_scaled, float tex_half_w) {
	if (u_recon_mode == 0) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		return sample_from_view(pick, u_px, u_tex_v_center + v_scaled);
	}
	if (u_recon_mode == 1) {
		int pick = (u_view_t >= 0.5) ? 1 : 0;
		float v_w = v_scaled;
		if (abs(u_yaw_warp_px) > 0.01) {
			float v_rel = clamp(v_w / max(1.0, tex_half_w), -1.0, 1.0);
			float edge_fade = 1.0 - smoothstep(0.55, 0.96, abs(v_rel));
			v_w += u_yaw_warp_px * cos(v_rel * 1.30) * edge_fade;
		}
		return sample_from_view(pick, u_px, u_tex_v_center + v_w);
	}
	float t = clamp(u_view_t, 0.0, 1.0);
	if (t <= 0.001) {
		return sample_from_view(0, u_px, u_tex_v_center + v_scaled);
	}
	if (t >= 0.999) {
		return sample_from_view(1, u_px, u_tex_v_center + v_scaled);
	}
	float both_feat = min(u_lm_a.w, u_lm_b.w);
	vec4 lm_mid = vec4(
		mix(u_lm_a.x, u_lm_b.x, t),
		mix(u_lm_a.y, u_lm_b.y, t),
		mix(u_lm_a.z, u_lm_b.z, t),
		both_feat
	);
	int dom = (t >= 0.5) ? 1 : 0;
	float v_dom = (dom == 1) ? map_landmark_v(v_scaled, u_lm_b, lm_mid) : map_landmark_v(v_scaled, u_lm_a, lm_mid);
	return sample_from_view(dom, u_px, u_tex_v_center + v_dom);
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

EvalResult eval_2bone(vec2 P) {
	EvalResult res;
	res.color = vec4(0.0);
	res.height = 0.0;
	res.feat = 0.0;
	res.crease = 0.0;
	res.z_bone = u_z_flat;
	res.u_norm = 0.0;
	res.best_v = 0.0;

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
	float max_v_r = tex_half_w * (max_w_prof + u_bend_thickness_comp + u_root_gusset) + 0.9 * u_art_scale;
	float max_v_r2 = max_v_r * max_v_r;

	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	int best_part = 0;

	float L1_seg = max(0.25, L1 - f);
	float s1_u_raw = dot(P - u_p0, t1);
	float s1_v = dot(P - u_p0, n1);
	float s1_d2 = 1e9;
	if (s1_u_raw >= -u_pad_start && s1_u_raw <= L1_seg + 0.08 * u_art_scale && abs(s1_v) <= max_v_r) {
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
			best_part = 1;
		}
	}

	float L2_seg = max(0.25, L2 - f);
	float s2_u_local = dot(P - B2, t2);
	float s2_v = dot(P - B2, n2);
	float s2_d2 = 1e9;
	if (s2_u_local >= -0.08 * u_art_scale && s2_u_local <= L2_seg + u_pad_end && abs(s2_v) <= max_v_r) {
		vec2 q2 = B2 + t2 * clamp(s2_u_local, 0.0, L2_seg + u_pad_end);
		vec2 df2 = P - q2;
		s2_d2 = dot(df2, df2);
		if (s2_u_local > L2_seg) {
			vec2 df_end = P - u_p2;
			s2_d2 = dot(df_end, df_end);
		}
		float distal_bias = ((theta > 0.6) ? 0.08 : 0.03) * u_art_scale * u_art_scale;
		if (s2_d2 <= max_v_r2 && s2_d2 < best_d2 + distal_bias) {
			best_d2 = s2_d2;
			best_u = L1 + f + s2_u_local;
			best_v = s2_v;
			best_part = 2;
		}
	}

	if (f > 0.06 * u_art_scale) {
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
	float crease_r2 = 10.5 * u_art_scale * u_art_scale;
	float crease_gap = 0.95 * u_art_scale;
	if (is_inner_side && theta > 0.45 && s1_d2 < crease_r2 && s2_d2 < crease_r2) {
		float d_gap = abs(sqrt(s1_d2) - sqrt(s2_d2));
		if (d_gap < crease_gap) {
			float c_w = (1.0 - d_gap / crease_gap) * clamp((theta - 0.45) / 1.35, 0.0, 1.0);
			res.crease = c_w * u_crease_strength;
		}
	}

	float tex_u;
	float u_norm;
	float z_interp;
	if (best_u <= L1) {
		float frac1 = best_u / L1;
		tex_u = u_tex_u_start + frac1 * (u_tex_u_joint - u_tex_u_start);
		u_norm = clamp(frac1 * 0.5, 0.0, 0.5);
		z_interp = mix(u_z_p0, u_z_p1, clamp(frac1, 0.0, 1.0));
	} else {
		float frac2 = (best_u - L1) / L2;
		tex_u = u_tex_u_joint + frac2 * (u_tex_u_end - u_tex_u_joint);
		u_norm = clamp(0.5 + frac2 * 0.5, 0.5, 1.0);
		z_interp = mix(u_z_p1, u_z_p2, clamp(frac2, 0.0, 1.0));
	}

	float w_scale = eval_width_profile(u_norm, bend_sin);
	if (!is_inner_side && theta > 0.55) {
		float cap_bell = exp(-pow((u_norm - 0.50) * 4.8, 2.0));
		w_scale *= (1.0 + 0.04 * bend_sin * cap_bell);
	}
	float v_scaled = best_v / w_scale;

	SampleOut so = sample_multiview(tex_u, v_scaled, tex_half_w);
	res.color = so.color;
	res.height = so.height;
	res.feat = so.feat;
	res.z_bone = z_interp;
	res.u_norm = u_norm;
	res.best_v = best_v;
	return res;
}

EvalResult eval_4chain(vec2 P) {
	EvalResult res;
	res.color = vec4(0.0);
	res.height = 0.0;
	res.feat = 0.0;
	res.crease = 0.0;
	res.z_bone = u_z_flat;
	res.u_norm = 0.0;
	res.best_v = 0.0;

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
	float max_r2 = pow(u_src_size_1x.x * 0.55 * max_w + 1.0 * u_art_scale, 2.0);
	float best_d2 = 1e9;
	float best_u = 0.0;
	float best_v = 0.0;
	float acc_l = 0.0;

	for (int i = 0; i < 3; i++) {
		vec2 seg_n;
		vec3 pr = proj_seg(P, pts[i], pts[i + 1], seg_n);
		float u_loc = pr.x * lens[i];
		float allow_lo = (i == 0) ? -u_pad_start : -0.18 * u_art_scale;
		float allow_hi = (i == 2) ? (lens[i] + u_pad_end) : (lens[i] + 0.18 * u_art_scale);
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
	SampleOut so = sample_multiview(tex_u, v_scaled, u_src_size_1x.x * 0.52);
	res.color = so.color;
	res.height = so.height;
	res.feat = so.feat;
	res.z_bone = mix(u_z_p0, u_z_p2, frac);
	res.u_norm = frac;
	res.best_v = best_v;
	return res;
}

vec2 compute_prev_pos_2bone(float u_norm, float best_v) {
	if (u_mode == 1) {
		// 4-point chain piecewise mapping
		float s3 = clamp(u_norm, 0.0, 1.0) * 3.0;
		vec2 A;
		vec2 B;
		float ft;
		if (s3 < 1.0) {
			A = u_prev_p0; B = u_prev_p1; ft = s3;
		} else if (s3 < 2.0) {
			A = u_prev_p1; B = u_prev_p2; ft = s3 - 1.0;
		} else {
			A = u_prev_p2; B = u_prev_p3; ft = s3 - 2.0;
		}
		vec2 d = B - A;
		float l = max(0.25, length(d));
		vec2 tg = d / l;
		vec2 nn = vec2(tg.y, -tg.x) * u_normal_flip;
		return mix(A, B, ft) + nn * best_v;
	}
	if (u_norm <= 0.5) {
		vec2 d = u_prev_p1 - u_prev_p0;
		float l = max(0.25, length(d));
		vec2 tg = d / l;
		vec2 nn = vec2(tg.y, -tg.x) * u_normal_flip;
		return mix(u_prev_p0, u_prev_p1, clamp(u_norm * 2.0, 0.0, 1.0)) + nn * best_v;
	} else {
		vec2 d = u_prev_p2 - u_prev_p1;
		float l = max(0.25, length(d));
		vec2 tg = d / l;
		vec2 nn = vec2(tg.y, -tg.x) * u_normal_flip;
		return mix(u_prev_p1, u_prev_p2, clamp((u_norm - 0.5) * 2.0, 0.0, 1.0)) + nn * best_v;
	}
}

void fragment() {
	vec2 P_center = floor(UV * u_canvas_size) + vec2(0.5);
	if (P_center.x < u_bbox.x || P_center.y < u_bbox.y || P_center.x > u_bbox.z || P_center.y > u_bbox.w) {
		discard;
	}

	vec4 samples[16];
	float s_weights[16];
	int hit_count = 0;
	float max_crease = 0.0;
	float sum_h = 0.0;
	float sum_z = 0.0;
	float max_feat = 0.0;
	float sum_un = 0.0;
	float sum_bv = 0.0;

	int idx = 0;
	for (int sy = 0; sy < 4; sy++) {
		float oy = (float(sy) - 1.5) * 0.25;
		for (int sx = 0; sx < 4; sx++) {
			float ox = (float(sx) - 1.5) * 0.25;
			vec2 Ps = P_center + vec2(ox, oy);
			EvalResult er = (u_mode == 0) ? eval_2bone(Ps) : eval_4chain(Ps);
			samples[idx] = er.color;
			bool is_inner = (sx == 1 || sx == 2) && (sy == 1 || sy == 2);
			s_weights[idx] = is_inner ? 1.10 : 1.0;
			if (er.color.a > 0.5) {
				hit_count += 1;
				max_crease = max(max_crease, er.crease);
				sum_h += er.height;
				sum_z += er.z_bone;
				max_feat = max(max_feat, er.feat);
				sum_un += er.u_norm;
				sum_bv += er.best_v;
			}
			idx += 1;
		}
	}

	if (hit_count < u_alpha_threshold) {
		discard;
	}

	float inv_hits = 1.0 / float(hit_count);
	float avg_h = sum_h * inv_hits;
	float avg_z = sum_z * inv_hits;
	float avg_un = sum_un * inv_hits;
	float avg_bv = sum_bv * inv_hits;

	// Аппаратный 2.5D Z-буфер (Smack Studio volume overlap!)
	float z_phys = (u_enable_25d_z > 0.5)
		? (avg_z + (avg_h - 0.35) * u_thickness_z)
		: u_z_flat;
	float z_norm = clamp(z_phys / 120.0, 0.01, 0.99);
	DEPTH = mix(1.0 - z_norm, z_norm, u_reverse_z);

	if (u_pass_mode == 1) {
		// Meta pass: R=PartID, G=ConnGroup(4b)|Feat(1b)|EdgeConf(3b), B=Depth2.5D
		float cg_int = clamp(round(u_conn_group), 0.0, 15.0);
		float feat_bit = (max_feat > 0.5) ? 1.0 : 0.0;
		float conf_3b = clamp(floor(float(hit_count - 1) * 0.5), 0.0, 7.0);
		float g_packed = (cg_int * 16.0 + feat_bit * 8.0 + conf_3b) / 255.0;
		ALBEDO = srgb_to_linear(vec3(u_part_id / 255.0, g_packed, z_norm));
	} else if (u_pass_mode == 2) {
		// Flow pass: R=FlowX, G=FlowY, B=Height(7b)|FlowValid(1b)
		vec2 P_prev = compute_prev_pos_2bone(avg_un, avg_bv);
		vec2 flow = P_center - P_prev;
		float fx = clamp(flow.x / 32.0 * 0.5 + 0.5, 0.0, 1.0);
		float fy = clamp(flow.y / 32.0 * 0.5 + 0.5, 0.0, 1.0);
		float h7 = clamp(floor(avg_h * 127.0 + 0.5), 0.0, 127.0);
		float fv = (u_flow_valid > 0.5) ? 1.0 : 0.0;
		float b_packed = (h7 * 2.0 + fv) / 255.0;
		ALBEDO = srgb_to_linear(vec3(fx, fy, b_packed));
	} else {
		// Color pass: кластерное голосование прямо в оригинальном sRGB Master Artwork
		vec3 best_rgb = vec3(0.0);
		float best_score = -1.0;
		for (int i = 0; i < 16; i++) {
			if (samples[i].a <= 0.5) {
				continue;
			}
			float sc = 0.0;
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
		vec3 final_rgb = best_rgb;
		if (max_crease > 0.01) {
			final_rgb *= (1.0 - clamp(max_crease * 0.16, 0.0, 0.20));
		}
		ALBEDO = srgb_to_linear(final_rgb);
	}
}
