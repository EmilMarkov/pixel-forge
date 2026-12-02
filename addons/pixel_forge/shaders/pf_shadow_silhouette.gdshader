shader_type canvas_item;
render_mode unshaded;

// Плоский квантованный силуэт тени (Pixel Shadow Engine).

uniform vec4 shadow_color : source_color = vec4(0.04, 0.05, 0.12, 0.54);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a < 0.15) {
		discard;
	}
	COLOR = vec4(shadow_color.rgb, shadow_color.a);
}
