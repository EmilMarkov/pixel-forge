shader_type canvas_item;

// Шейдер вспышки удара (Hit Flash) и пиксельного растворения для Game Juice Engine.
uniform vec4 flash_color : source_color = vec4(1.0, 0.96, 0.90, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float pixel_dissolve : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	if (pixel_dissolve > 0.001 && tex.a > 0.01) {
		vec2 px = floor(UV * vec2(textureSize(TEXTURE, 0)));
		int ix = int(mod(px.x, 4.0));
		int iy = int(mod(px.y, 4.0));
		// Матрица Байера 4×4 для чистого пиксельного растворения
		int idx = iy * 4 + ix;
		float bayer = 0.0;
		if (idx == 0) bayer = 0.03;
		else if (idx == 1) bayer = 0.53;
		else if (idx == 2) bayer = 0.15;
		else if (idx == 3) bayer = 0.65;
		else if (idx == 4) bayer = 0.78;
		else if (idx == 5) bayer = 0.28;
		else if (idx == 6) bayer = 0.90;
		else if (idx == 7) bayer = 0.40;
		else if (idx == 8) bayer = 0.21;
		else if (idx == 9) bayer = 0.71;
		else if (idx == 10) bayer = 0.09;
		else if (idx == 11) bayer = 0.59;
		else if (idx == 12) bayer = 0.96;
		else if (idx == 13) bayer = 0.46;
		else if (idx == 14) bayer = 0.84;
		else bayer = 0.34;
		if (pixel_dissolve > bayer) {
			discard;
		}
	}
	vec3 out_rgb = mix(tex.rgb, flash_color.rgb, clamp(flash_amount, 0.0, 1.0));
	COLOR = vec4(out_rgb, tex.a);
}
