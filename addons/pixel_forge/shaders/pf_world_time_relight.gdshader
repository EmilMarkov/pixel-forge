shader_type canvas_item;
// Pixel Forge 4.4 Dynamic World Time — Luminance-Preserving Pixel-Art Backdrop Relighting Shader.
// Позволяет единому нарисованному фону (даже изначально ночному или пасмурному!) органично
// переходить между Ночью, Рассветом, Ясным Днём и Закатом без модификации исходных PNG:
// - Сохраняет 100% оригинальную ночную палитру при relight_strength = 0.0 (без двойного умножения!);
// - Отделяет холодные пиксели неба/облаков/воды (B - R) от нейтральной каменной и тёплой кирпичной архитектуры;
// - Учитывает вертикальный профиль неба: верхние облака светлеют в полноценный дневной/рассветный градиент,
//   а силуэты у горизонта (маяки, крыши, колокольни) сохраняют читаемый атмосферный контраст;
// - Физически корректно обрабатывает ночные ореолы фонарей (аддитивны в сумерках, без тёмных колец,
//   и полностью растворяются в дневное небо/воду без пересвета);
// - Поддерживает опциональное квантование палитры (pixel_color_steps) для пиксельной чёткости.

uniform vec4 sky_zenith_color : source_color = vec4(0.05, 0.08, 0.16, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.14, 0.20, 0.32, 1.0);
uniform vec4 cloud_highlight_color : source_color = vec4(0.85, 0.92, 1.0, 1.0);
uniform vec4 water_tint_color : source_color = vec4(0.12, 0.22, 0.34, 1.0);
uniform vec4 arch_tint_color : source_color = vec4(0.95, 0.90, 0.85, 1.0);

uniform vec2 sun_uv = vec2(0.5, 0.25);
uniform float horizon_uv : hint_range(0.05, 0.95) = 0.62;
uniform float relight_strength : hint_range(0.0, 1.0) = 0.0;
uniform float daylight_factor : hint_range(0.0, 1.0) = 0.0;
uniform float sun_glow_strength : hint_range(0.0, 1.0) = 0.0;
uniform float night_emissive_suppress : hint_range(0.0, 1.0) = 0.92;
uniform float pixel_color_steps : hint_range(0.0, 64.0) = 28.0;

varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a < 0.01 || relight_strength <= 0.001) {
		COLOR = tex * v_modulate;
	} else {
		vec3 src = tex.rgb;
		float luma = dot(src, vec3(0.299, 0.587, 0.114));

		// 1. Классификация материала пикселя по хроматическому признаку:
		//    - coolness: холодные синие/голубые пиксели неба, облаков, далёких силуэтов и воды (B - R >= 0.05..0.095);
		//      нейтральный камень (B - R ~ 0.02) и тёплый кирпич (B - R <= 0) с luma <= 0.30 остаются архитектурой!
		//    - is_lamp_halo: яркие тёплые/нейтральные ночные ореолы фонарей и туманной подсветки (luma > 0.30);
		//    - is_lamp_core: яркие центры ламп и горящих окон (luma > 0.72, R > B).
		float cool_diff = src.b - src.r;
		float coolness = smoothstep(0.045, 0.092, cool_diff);
		float is_lamp_halo = smoothstep(0.30, 0.44, luma) * (1.0 - coolness);
		float is_lamp_core = smoothstep(0.04, 0.16, src.r - src.b) * smoothstep(0.70, 0.88, luma);

		// 2. Небо, облака и силуэты у горизонта (выше horizon_uv)
		float sky_region = 1.0 - smoothstep(horizon_uv - 0.035, horizon_uv + 0.015, UV.y);
		float v_sky = clamp(UV.y / max(0.05, horizon_uv), 0.0, 1.0);

		// Опорная яркость ночного неба растёт от зенита к дымке горизонта:
		// верхние облака сохраняют мягкий рельеф, а здания/маяки у горизонта остаются чёткими силуэтами!
		float expected_sky = mix(0.155, 0.42, pow(v_sky, 1.30));
		float rel_luma = luma - expected_sky;
		float sil_depth = clamp((expected_sky - luma) / max(0.10, expected_sky), 0.0, 1.0) * smoothstep(0.30, 0.72, v_sky);
		float cloud_relief = smoothstep(-0.09, 0.18, rel_luma);

		vec3 base_sky_grad = mix(sky_zenith_color.rgb, sky_horizon_color.rgb, pow(v_sky, 1.08));
		vec3 cloud_shade = mix(sky_zenith_color.rgb * 0.78, base_sky_grad * 0.86, 0.50);
		vec3 cloud_lit = mix(base_sky_grad, cloud_highlight_color.rgb, mix(0.62, 0.44, daylight_factor));
		vec3 sil_col = mix(sky_zenith_color.rgb * 0.30, sky_horizon_color.rgb * 0.44, v_sky * 0.78);

		vec3 relit_sky = mix(cloud_shade, base_sky_grad, smoothstep(0.0, 0.50, cloud_relief));
		relit_sky = mix(relit_sky, cloud_lit, smoothstep(0.46, 1.0, cloud_relief));
		relit_sky = mix(relit_sky, sil_col, sil_depth);

		// Деликатное атмосферное рассеяние вокруг светила (без широких колец квантования на дневном небе!)
		vec2 sun_d = (UV - sun_uv) * vec2(1.55, 1.05);
		float sun_scatter = exp(-dot(sun_d, sun_d) * 9.5) * sun_glow_strength * (1.0 - sil_depth * 0.85);
		relit_sky += cloud_highlight_color.rgb * sun_scatter * 0.24;

		// 3. Вода и отражения ниже горизонта (сохраняем пиксельную рябь и без белого пересвета в полдень!)
		float water_val = smoothstep(0.03, 0.48, luma);
		vec3 water_deep = water_tint_color.rgb * 0.46;
		vec3 water_mid = water_tint_color.rgb * (0.94 + daylight_factor * 0.14);
		vec3 water_glint = mix(sky_horizon_color.rgb * 0.86, cloud_highlight_color.rgb * 0.84, 0.36);
		vec3 relit_water = mix(water_deep, water_mid, smoothstep(0.0, 0.52, water_val));
		relit_water = mix(relit_water, water_glint, smoothstep(0.48, 1.0, water_val));

		// Солнечная дорожка на воде прямо под светилом на рассвете/закате
		float water_track_x = abs(UV.x - sun_uv.x);
		float v_water = clamp((UV.y - horizon_uv) / max(0.05, 1.0 - horizon_uv), 0.0, 1.0);
		float sun_track = exp(-water_track_x * water_track_x * 28.0) * (1.0 - v_water * 0.52) * sun_glow_strength * smoothstep(0.09, 0.26, luma);
		relit_water += cloud_highlight_color.rgb * sun_track * 0.26;

		// 4. Кирпичная и каменная архитектура — дневной подъём экспозиции и атмосферный оттенок времени суток
		float arch_lift = mix(1.0, 1.38, daylight_factor) * mix(1.0, 1.14, sun_glow_strength * (1.0 - daylight_factor));
		vec3 relit_arch = src * arch_lift * mix(vec3(1.0), arch_tint_color.rgb, 0.40);

		// Сборка слоёв: холодные -> небо/вода; нейтрально-тёплые (luma <= 0.30) -> архитектура
		vec3 cool_target = mix(relit_water, relit_sky, sky_region);
		vec3 combined = mix(relit_arch, cool_target, coolness);

		// 5. Физически корректная обработка впечённых ночных ореолов фонарей и окон:
		//    - мягкий ореол в тумане/на воде аддитивен (никогда не темнее неба позади себя!),
		//      поэтому на рассвете/закате светится тепло без тёмного ободка, а днём растворяется в небо/воду;
		//    - яркая колба фонаря или горящее окно днём приглушается до спокойного дневного стекла.
		float suppress_w = clamp(daylight_factor * night_emissive_suppress, 0.0, 1.0);
		vec3 halo_ambient_target = mix(cool_target, base_sky_grad * 0.94, sky_region * 0.40);
		vec3 warm_halo_lit = max(halo_ambient_target, src * mix(vec3(0.95), cloud_highlight_color.rgb, 0.35));
		vec3 halo_resolved = mix(warm_halo_lit, halo_ambient_target, suppress_w);
		vec3 glass_day_target = mix(cool_target * 0.62, arch_tint_color.rgb * 0.48, 0.45);
		float soft_halo_mask = clamp(is_lamp_halo * (1.0 - is_lamp_core), 0.0, 1.0);
		combined = mix(combined, halo_resolved, soft_halo_mask);
		combined = mix(combined, glass_day_target, is_lamp_core * suppress_w);

		// 6. Плавное смешивание от оригинальной ночной живописи к переосвещённой палитре (без клиппинга выше bloom!)
		vec3 out_rgb = mix(src, clamp(combined, vec3(0.0), vec3(0.92)), relight_strength);

		// Опциональное аккуратное пиксельное квантование, чтобы сохранить эстетику ручной палитры
		if (pixel_color_steps >= 8.0) {
			vec3 q = floor(out_rgb * pixel_color_steps + 0.5) / pixel_color_steps;
			out_rgb = mix(out_rgb, q, 0.38 * relight_strength);
		}

		COLOR = vec4(out_rgb, tex.a) * v_modulate;
	}
}
