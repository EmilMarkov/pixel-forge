shader_type canvas_item;

// Experimental Pixel Skinning v5 — Final Synthesis Composite Shader:
//   Stage 1: 3x3 Morphological Pixel-Art Cleanup (Interior Pinhole Fill + Feature-Protected Orphan Burr Pruning)
//   Stage 2: Optional 2.5D Height-Derived Normal Quantized Dynamic Lighting (Dead Cells style, OFF by default)
//   Stage 3: Graph-Aware Strictly 4-Connected 1px Selective Outline (Sel-Out)
//            - 0 L-corner 2px blobs on exterior silhouette
//            - 0px seamless anatomical joints for matching ConnGroup (arm+hand, leg+boot, torso+pelvis+coat)
//            - Crisp 1px one-sided contact separation where a foreground ConnGroup overlaps a background part!

uniform sampler2D u_meta_tex : filter_nearest, repeat_disable;
uniform sampler2D u_flow_tex : filter_nearest, repeat_disable;

uniform float u_enable_morph = 1.0;
uniform float u_enable_selout = 1.0;
uniform float u_enable_25d_light = 0.0;
uniform vec3 u_light_dir_3d = vec3(-0.65, -0.55, 0.52);

struct CleanPx {
	vec4 color;
	float cg;
	float feat;
	float depth;
	float height;
};

float decode_height(vec4 flow_px) {
	int b_int = int(round(flow_px.b * 255.0));
	return float(b_int / 2) / 127.0;
}

void unpack_meta(vec4 m, out float cg, out float feat, out float depth) {
	int g_int = int(round(m.g * 255.0));
	cg = float(g_int / 16);
	feat = float((g_int / 8) - (g_int / 16) * 2);
	depth = m.b;
}

CleanPx eval_cleaned(sampler2D tex, vec2 uv, vec2 px) {
	CleanPx out_p;
	vec4 c0 = texture(tex, uv);
	vec4 m0 = texture(u_meta_tex, uv);
	vec4 f0 = texture(u_flow_tex, uv);

	out_p.color = c0;
	out_p.cg = 0.0;
	out_p.feat = 0.0;
	out_p.depth = 0.0;
	out_p.height = 0.0;

	if (c0.a > 0.5) {
		unpack_meta(m0, out_p.cg, out_p.feat, out_p.depth);
		out_p.height = decode_height(f0);
	}

	if (u_enable_morph < 0.5) {
		return out_p;
	}

	// Читаем 4 кардинальных соседа
	vec4 cU = texture(tex, uv + vec2(0.0, -px.y));
	vec4 cD = texture(tex, uv + vec2(0.0, px.y));
	vec4 cL = texture(tex, uv + vec2(-px.x, 0.0));
	vec4 cR = texture(tex, uv + vec2(px.x, 0.0));

	int card_n = int(cU.a > 0.5) + int(cD.a > 0.5) + int(cL.a > 0.5) + int(cR.a > 0.5);

	if (c0.a < 0.5) {
		// 1a) Заделка 1px внутренних «дырочек» (Pinholes) при плотном окружении
		if (card_n >= 3) {
			vec4 cUL = texture(tex, uv + vec2(-px.x, -px.y));
			vec4 cUR = texture(tex, uv + vec2(px.x, -px.y));
			vec4 cDL = texture(tex, uv + vec2(-px.x, px.y));
			vec4 cDR = texture(tex, uv + vec2(px.x, px.y));
			int diag_n = int(cUL.a > 0.5) + int(cUR.a > 0.5) + int(cDL.a > 0.5) + int(cDR.a > 0.5);
			if (card_n == 4 || (card_n == 3 && diag_n >= 3)) {
				// Берём ближайшего к камере непрозрачного кардинального соседа
				float best_d = -1.0;
				vec4 best_c = vec4(0.0);
				vec4 best_m = vec4(0.0);
				vec4 best_f = vec4(0.0);
				vec2 offs[4] = vec2[4](vec2(0.0, -px.y), vec2(0.0, px.y), vec2(-px.x, 0.0), vec2(px.x, 0.0));
				vec4 cs[4] = vec4[4](cU, cD, cL, cR);
				for (int i = 0; i < 4; i++) {
					if (cs[i].a > 0.5) {
						vec4 mm = texture(u_meta_tex, uv + offs[i]);
						if (mm.b > best_d) {
							best_d = mm.b;
							best_c = cs[i];
							best_m = mm;
							best_f = texture(u_flow_tex, uv + offs[i]);
						}
					}
				}
				if (best_c.a > 0.5) {
					out_p.color = vec4(best_c.rgb, 1.0);
					unpack_meta(best_m, out_p.cg, out_p.feat, out_p.depth);
					out_p.height = decode_height(best_f);
				}
			}
		}
		return out_p;
	}

	// 1b) Срезание 1px «заусенцев» (Orphan Burr Pruning) С ЗАЩИТОЙ критичных деталей (глаз/шпильки/камертона)!
	if (out_p.feat < 0.5) {
		if (card_n == 0) {
			out_p.color = vec4(0.0);
			return out_p;
		}
		if (card_n == 1) {
			vec4 cUL = texture(tex, uv + vec2(-px.x, -px.y));
			vec4 cUR = texture(tex, uv + vec2(px.x, -px.y));
			vec4 cDL = texture(tex, uv + vec2(-px.x, px.y));
			vec4 cDR = texture(tex, uv + vec2(px.x, px.y));
			int all_n = card_n + int(cUL.a > 0.5) + int(cUR.a > 0.5) + int(cDL.a > 0.5) + int(cDR.a > 0.5);
			if (all_n <= 2) {
				out_p.color = vec4(0.0);
				return out_p;
			}
		}
	}

	return out_p;
}

vec3 sel_outline_color(vec3 nb_rgb) {
	// Фирменный Selective Outline в гамме Master Artwork (глубокий сливово-графитовый + 42% оттенка материала)
	vec3 base_ink = vec3(0.072, 0.064, 0.092);
	vec3 tinted = nb_rgb * 0.24;
	return mix(base_ink, tinted, 0.42);
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	CleanPx me = eval_cleaned(TEXTURE, UV, px);

	if (me.color.a < 0.5) {
		if (u_enable_selout < 0.5) {
			discard;
		}
		// Stage 3a: Строго 4-связная внешняя 1px Sel-Out обводка (0 клякс в L-углах!)
		CleanPx nU = eval_cleaned(TEXTURE, UV + vec2(0.0, -px.y), px);
		CleanPx nD = eval_cleaned(TEXTURE, UV + vec2(0.0, px.y), px);
		CleanPx nL = eval_cleaned(TEXTURE, UV + vec2(-px.x, 0.0), px);
		CleanPx nR = eval_cleaned(TEXTURE, UV + vec2(px.x, 0.0), px);

		bool hit = false;
		float best_depth = -1.0;
		vec3 best_nb_rgb = vec3(0.0);

		if (nU.color.a > 0.5 && nU.depth > best_depth) { hit = true; best_depth = nU.depth; best_nb_rgb = nU.color.rgb; }
		if (nD.color.a > 0.5 && nD.depth > best_depth) { hit = true; best_depth = nD.depth; best_nb_rgb = nD.color.rgb; }
		if (nL.color.a > 0.5 && nL.depth > best_depth) { hit = true; best_depth = nL.depth; best_nb_rgb = nL.color.rgb; }
		if (nR.color.a > 0.5 && nR.depth > best_depth) { hit = true; best_depth = nR.depth; best_nb_rgb = nR.color.rgb; }

		if (!hit) {
			discard;
		}
		COLOR = vec4(sel_outline_color(best_nb_rgb), 1.0);
	} else {
		vec3 rgb = me.color.rgb;

		// Stage 2: Опциональное квантованное 2.5D освещение (Dead Cells-стиль по 2.5D карте нормалей!)
		if (u_enable_25d_light > 0.5) {
			float hL = decode_height(texture(u_flow_tex, UV + vec2(-px.x, 0.0)));
			float hR = decode_height(texture(u_flow_tex, UV + vec2(px.x, 0.0)));
			float hU = decode_height(texture(u_flow_tex, UV + vec2(0.0, -px.y)));
			float hD = decode_height(texture(u_flow_tex, UV + vec2(0.0, px.y)));
			vec3 N = normalize(vec3((hL - hR) * 2.8, (hU - hD) * 2.8, 0.52));
			float ndl = dot(N, normalize(u_light_dir_3d));
			// 3 чётких пиксель-арт пояса освещённости без размытия градиентов
			if (ndl > 0.42) {
				rgb = clamp(rgb * vec3(1.22, 1.16, 1.02) + vec3(0.03, 0.025, 0.01), vec3(0.0), vec3(1.0));
			} else if (ndl < -0.14) {
				rgb = rgb * vec3(0.74, 0.78, 0.92);
			}
		}

		// Stage 3b: Графовое внутреннее разделение несвязанных перекрывающихся частей (1px, строго с дальней стороны!)
		if (u_enable_selout > 0.5 && me.feat < 0.5) {
			CleanPx nU = eval_cleaned(TEXTURE, UV + vec2(0.0, -px.y), px);
			CleanPx nD = eval_cleaned(TEXTURE, UV + vec2(0.0, px.y), px);
			CleanPx nL = eval_cleaned(TEXTURE, UV + vec2(-px.x, 0.0), px);
			CleanPx nR = eval_cleaned(TEXTURE, UV + vec2(px.x, 0.0), px);

			bool has_fg_occluder = false;
			float fg_gap = 0.012;
			if (nU.color.a > 0.5 && abs(nU.cg - me.cg) > 0.5 && nU.depth > me.depth + fg_gap) { has_fg_occluder = true; }
			if (nD.color.a > 0.5 && abs(nD.cg - me.cg) > 0.5 && nD.depth > me.depth + fg_gap) { has_fg_occluder = true; }
			if (nL.color.a > 0.5 && abs(nL.cg - me.cg) > 0.5 && nL.depth > me.depth + fg_gap) { has_fg_occluder = true; }
			if (nR.color.a > 0.5 && abs(nR.cg - me.cg) > 0.5 && nR.depth > me.depth + fg_gap) { has_fg_occluder = true; }

			if (has_fg_occluder) {
				// Односторонний 1px Sel-Out шов: не перегружает силуэт и оставляет 0px на анатомических суставах!
				rgb = mix(sel_outline_color(rgb), rgb * 0.44, 0.36);
			}
		}

		COLOR = vec4(rgb, 1.0);
	}
}
