shader_type canvas_item;

// Experimental Pixel Skinning — Pixel-Aware Rigid RotSprite Shader (Head, Boots, Hands, Bag, Tuning Fork)
// 1) Жёсткое преобразование (НОЛЬ растяжения, НОЛЬ резиновости!).
// 2) Принимает 3x EPX/Scale3x-увеличенную текстуру и выполняет 3x3 суперсэмплинг с Mode Voting.
// 3) Сохраняет тонкие детали (зубцы камертона, глаза, зрачки, пряжки) через priority-защиту.

uniform sampler2D u_part_tex : filter_nearest, repeat_disable;
uniform sampler2D u_palette_lut : filter_nearest, repeat_disable;

uniform vec2 u_canvas_size = vec2(96.0, 80.0);
uniform vec4 u_bbox = vec4(0.0, 0.0, 96.0, 80.0);

uniform vec2 u_src_size_1x = vec2(16.0, 14.0);
uniform vec2 u_pos = vec2(48.0, 40.0);
uniform vec2 u_pivot = vec2(8.0, 12.0);
uniform float u_rot_rad = 0.0;
uniform float u_flip_x = 1.0; // +1.0 normal, -1.0 horizontal mirror

uniform int u_alpha_threshold = 4;
uniform float u_detail_priority = 1.0;
uniform float u_preserve_dark_eye = 0.0; // 1.0 для головы (защищает пиксель глаза #1a1418!)

uniform int u_id_pass = 0;
uniform float u_part_id = 10.0;
uniform float u_depth_rank = 20.0;
uniform float u_sep_mode = 1.0;

vec4 sample_rigid_1x(vec2 P, float ca, float sa) {
	vec2 rel = P - u_pos;
	// Обратный поворот на -u_rot_rad
	vec2 unrot = vec2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
	unrot.x *= u_flip_x;
	vec2 lpx = unrot + u_pivot;
	if (lpx.x < 0.0 || lpx.y < 0.0 || lpx.x >= u_src_size_1x.x || lpx.y >= u_src_size_1x.y) {
		return vec4(0.0);
	}
	return texture(u_part_tex, lpx / u_src_size_1x);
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

float rigid_priority(vec3 rgb) {
	if (u_detail_priority < 0.5) {
		return 0.0;
	}
	float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
	// Глаз (#1a1418) на лице не должен пропадать при повороте головы в перекате!
	if (u_preserve_dark_eye > 0.5 && luma < 0.12) {
		return 1.65;
	}
	// Яркие блики бронзы, белок глаза и бирюза
	if (luma > 0.74) {
		return 1.45;
	}
	return 0.0;
}

void fragment() {
	vec2 P_center = floor(UV * u_canvas_size) + vec2(0.5);
	if (P_center.x < u_bbox.x || P_center.y < u_bbox.y || P_center.x > u_bbox.z || P_center.y > u_bbox.w) {
		discard;
	}

	float ca = cos(u_rot_rad);
	float sa = sin(u_rot_rad);

	// Нулевой угол -> точный 1:1 пиксельный перенос без единого сдвига!
	if (abs(u_rot_rad) < 0.002) {
		vec4 exact_c = sample_rigid_1x(P_center, 1.0, 0.0);
		if (exact_c.a <= 0.5) {
			discard;
		}
		if (u_id_pass == 1) {
			int mat_id = find_palette_coord(exact_c.rgb).y;
			COLOR = vec4(u_part_id / 255.0, float(mat_id) / 255.0, u_depth_rank / 255.0, u_sep_mode / 255.0);
		} else {
			COLOR = vec4(exact_c.rgb, 1.0);
		}
	} else {
		vec4 samples[9];
		int hit_count = 0;
		int idx = 0;
		for (int sy = -1; sy <= 1; sy++) {
			for (int sx = -1; sx <= 1; sx++) {
				vec2 Ps = P_center + vec2(float(sx), float(sy)) * 0.333333;
				vec4 sc = sample_rigid_1x(Ps, ca, sa);
				samples[idx] = sc;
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
		for (int i = 0; i < 9; i++) {
			if (samples[i].a <= 0.5) {
				continue;
			}
			float sc = rigid_priority(samples[i].rgb);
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

		if (u_id_pass == 1) {
			int mat_id = find_palette_coord(best_rgb).y;
			COLOR = vec4(u_part_id / 255.0, float(mat_id) / 255.0, u_depth_rank / 255.0, u_sep_mode / 255.0);
		} else {
			COLOR = vec4(best_rgb, 1.0);
		}
	}
}
