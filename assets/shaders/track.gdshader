shader_type spatial;
global uniform float rain_wetness;
// A dirt track laid on flat ground: two ruts, grass left on the crown, ragged soft edges.
render_mode depth_draw_never;

uniform sampler2D soil_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 soil = texture(soil_col, at.xz / 2.1).rgb;
	float ragged = texture(soil_col, at.xz / 5.3).r;
	float across = abs(UV.x - 0.5) * 3.6;
	float rut = 1.0 - smoothstep(0.18, 0.5, abs(across - 0.8));
	float crown = (1.0 - smoothstep(0.15, 0.45, across)) * smoothstep(0.1, 0.25, ragged);
	ALBEDO = soil * mix(1.15, 0.8, rut);
	ALPHA = (1.0 - smoothstep(1.1, 1.75, across + (ragged - 0.2) * 1.6)) * (1.0 - crown * 0.8);
	ROUGHNESS = mix(0.96, 0.8, rut);
	float rain_amount = clamp(rain_wetness, 0.0, 1.0);
	ALBEDO *= 1.0 - 0.4 * rain_amount;
	ROUGHNESS = mix(ROUGHNESS, mix(0.3, 0.09, rut), rain_amount);
}
