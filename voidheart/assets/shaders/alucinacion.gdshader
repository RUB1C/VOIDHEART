shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float intensidad : hint_range(0.0, 1.0) = 0.0;
uniform float velocidad_onda : hint_range(0.1, 8.0) = 2.4;
uniform float amplitud_onda : hint_range(0.0, 0.03) = 0.0065;
uniform float aberracion_max : hint_range(0.0, 0.02) = 0.0045;
uniform vec4 color_vineta : source_color = vec4(0.32, 0.04, 0.07, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centro = uv - vec2(0.5);
	float dist = length(centro);

	// Distorsión suave tipo onda escalada por intensidad
	float onda_x = sin(uv.y * 14.0 + TIME * velocidad_onda) * cos(uv.x * 7.0 + TIME * (velocidad_onda * 0.7));
	float onda_y = cos(uv.x * 11.0 - TIME * (velocidad_onda * 0.85)) * sin(uv.y * 8.0 + TIME * (velocidad_onda * 0.6));
	vec2 desplazamiento = vec2(onda_x, onda_y) * (amplitud_onda * intensidad);
	vec2 uv_base = clamp(uv + desplazamiento, vec2(0.001), vec2(0.999));

	// Aberración cromática sutil hacia los bordes
	vec2 dir_chroma = normalize(centro + vec2(0.0001)) * (0.35 + dist) * (aberracion_max * intensidad);
	float r = texture(screen_texture, clamp(uv_base + dir_chroma, vec2(0.001), vec2(0.999))).r;
	float g = texture(screen_texture, uv_base).g;
	float b = texture(screen_texture, clamp(uv_base - dir_chroma, vec2(0.001), vec2(0.999))).b;
	vec3 escena = vec3(r, g, b);

	// Viñeta oscura (#0B0E14) con tinte rojizo en los bordes
	float pulso = 0.92 + 0.08 * sin(TIME * 3.2);
	float radio_interno = mix(0.62, 0.25, intensidad);
	float radio_externo = mix(1.05, 0.74, intensidad);
	float mascara_vineta = smoothstep(radio_interno, radio_externo, dist) * intensidad * pulso;

	vec3 base_oscura = vec3(0.043, 0.055, 0.078);
	vec3 tinte_borde = mix(base_oscura, color_vineta.rgb, smoothstep(0.22, 0.72, dist) * (0.55 + 0.45 * intensidad));
	vec3 color_final = mix(escena, tinte_borde, clamp(mascara_vineta * 0.88, 0.0, 0.92));

	COLOR = vec4(color_final, 1.0);
}
