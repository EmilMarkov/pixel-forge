shader_type canvas_item;

// Experimental Pixel Skinning v5 — Bone-Advected Temporal Hysteresis Shader (Anti-Boiling Pass)
//
// Устраняет субпиксельное мерцание ("pixel boiling") на движущихся и вращающихся частях тела
// БЕЗ смешивания цветов, БЕЗ размытия и БЕЗ шлейфов (ghosting):
//   1) Адвектирует каждый пиксель назад по точному аналитическому полю скоростей костей (`u_curr_flow`).
//   2) Строго проверяет совпадение PartID, отсутствие скачка 2.5D-глубины и валидность ракурса (`flow_valid`).
//   3) Применяет 3x3 Local Support Check: удерживает предыдущий оттенок ТОЛЬКО если этот же
//      оттенок реально присутствует в текущей 3x3 окрестности (физически исключает ghosting!).

uniform sampler2D u_curr_color : filter_nearest, repeat_disable;
uniform sampler2D u_curr_meta : filter_nearest, repeat_disable;
uniform sampler2D u_curr_flow : filter_nearest, repeat_disable;
uniform sampler2D u_prev_color : filter_nearest, repeat_disable;
uniform sampler2D u_prev_meta : filter_nearest, repeat_disable;

uniform vec2 u_canvas_size = vec2(256.0, 238.0);
uniform float u_enable_temporal = 1.0;
uniform float u_has_prev = 0.0;
uniform float u_hyst_rgb = 0.28;

void fragment() {
	vec4 curr_c = texture(u_curr_color, UV);
	if (curr_c.a < 0.5) {
		COLOR = vec4(0.0);
	} else if (u_enable_temporal < 0.5 || u_has_prev < 0.5) {
		COLOR = vec4(curr_c.rgb, 1.0);
	} else {
		vec4 curr_m = texture(u_curr_meta, UV);
		vec4 curr_f = texture(u_curr_flow, UV);

		// Декодируем бит flow_valid (младший бит канала B)
		int b_int = int(round(curr_f.b * 255.0));
		int flow_valid = b_int - (b_int / 2) * 2;

		// Декодируем FeatureProtect (бит 3 канала G)
		int g_int = int(round(curr_m.g * 255.0));
		int feat_bit = (g_int / 8) - (g_int / 16) * 2;

		vec2 flow_px = (curr_f.rg * 2.0 - vec2(1.0)) * 32.0;
		float flow_len = length(flow_px);

		// Отключаем гистерезис при смене ракурса, на защищённых 1px глазах/шпильках или при резком ударе
		if (flow_valid == 0 || feat_bit == 1 || flow_len > 10.0) {
			COLOR = vec4(curr_c.rgb, 1.0);
		} else {
			vec2 uv_prev = UV - flow_px / u_canvas_size;
			if (uv_prev.x < 0.0 || uv_prev.y < 0.0 || uv_prev.x >= 1.0 || uv_prev.y >= 1.0) {
				COLOR = vec4(curr_c.rgb, 1.0);
			} else {
				vec4 prev_c = texture(u_prev_color, uv_prev);
				vec4 prev_m = texture(u_prev_meta, uv_prev);

				float curr_pid = round(curr_m.r * 255.0);
				float prev_pid = round(prev_m.r * 255.0);
				float depth_diff = abs(curr_m.b - prev_m.b);
				float col_diff = length(curr_c.rgb - prev_c.rgb);

				bool valid_match = (prev_c.a > 0.5)
					&& (abs(curr_pid - prev_pid) < 0.5)
					&& (depth_diff < 0.065)
					&& (col_diff > 0.004)
					&& (col_diff < u_hyst_rgb);

				if (!valid_match) {
					COLOR = vec4(curr_c.rgb, 1.0);
				} else {
					// 3x3 Local Support Check: удерживаем prev_c ТОЛЬКО если этот цвет реально
					// присутствует в соседней 3x3 окрестности текущего кадра (0% ghosting!)
					vec2 px = 1.0 / u_canvas_size;
					bool has_local_support = false;
					for (int dy = -1; dy <= 1; dy++) {
						for (int dx = -1; dx <= 1; dx++) {
							if (dx == 0 && dy == 0) {
								continue;
							}
							vec4 nb = texture(u_curr_color, UV + vec2(float(dx), float(dy)) * px);
							if (nb.a > 0.5) {
								vec3 df = nb.rgb - prev_c.rgb;
								if (dot(df, df) < 0.0025) {
									has_local_support = true;
								}
							}
						}
					}
					COLOR = vec4(has_local_support ? prev_c.rgb : curr_c.rgb, 1.0);
				}
			}
		}
	}
}
