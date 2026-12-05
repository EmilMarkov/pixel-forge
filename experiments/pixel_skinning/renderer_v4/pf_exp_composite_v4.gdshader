shader_type canvas_item;

// Experimental Pixel Skinning v4 — Direct Artwork Fidelity Composite Shader (§§10, 27, 44)
// Сохраняет оригинальные 1px контуры и светотень Master Artwork БЕЗ двойной синтетической обводки,
// БЕЗ LUT-квантизации и БЕЗ искусственного контрового света!
// В обычном режиме добавляет лишь деликатную 1px контактную тень в RGB при перекрытии несвязанных частей;
// в режиме u_deformation_only = 1.0 выводит 100% чистый необработанный результат скелетной деформации.

uniform sampler2D u_id_tex : filter_nearest, repeat_disable;
uniform float u_inner_sep_enabled = 1.0;
uniform float u_deformation_only = 0.0;

int unpack_sep(vec4 id_px) {
	int g_packed = int(round(id_px.g * 255.0));
	return g_packed / 16;
}

bool is_foreground_neighbor(vec4 me_id, vec4 nb_id, out float nb_sep_mode) {
	nb_sep_mode = 0.0;
	if (nb_id.a < 0.5) {
		return false;
	}
	float my_part = round(me_id.r * 255.0);
	float nb_part = round(nb_id.r * 255.0);
	float my_depth = round(me_id.b * 255.0);
	float nb_depth = round(nb_id.b * 255.0);
	if (abs(my_part - nb_part) > 0.5 && nb_depth > my_depth + 0.5) {
		nb_sep_mode = float(unpack_sep(nb_id));
		return nb_sep_mode > 0.5;
	}
	return false;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.a < 0.5) {
		discard;
	}
	vec3 rgb = c.rgb;
	if (u_deformation_only > 0.5 || u_inner_sep_enabled < 0.5) {
		COLOR = vec4(rgb, 1.0);
	} else {
		vec2 px = TEXTURE_PIXEL_SIZE;
		vec4 id_c = texture(u_id_tex, UV);
		vec4 id_up = texture(u_id_tex, UV + vec2(0.0, -px.y));
		vec4 id_rt = texture(u_id_tex, UV + vec2(px.x, 0.0));
		float sm_u = 0.0;
		float sm_r = 0.0;
		bool fg_up = is_foreground_neighbor(id_c, id_up, sm_u);
		bool fg_rt = is_foreground_neighbor(id_c, id_rt, sm_r);
		if (fg_up || fg_rt) {
			float max_sm = max(fg_up ? sm_u : 0.0, fg_rt ? sm_r : 0.0);
			float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
			// Не перетемняем родной 1px контур; слегка притеняем только светлую поверхность под перекрывающей деталью
			if (luma > 0.18) {
				rgb *= (max_sm >= 1.5) ? 0.80 : 0.88;
			}
		}
		COLOR = vec4(rgb, 1.0);
	}
}
