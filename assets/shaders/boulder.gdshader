shader_type spatial;
// Rock laid on from three sides, with soil drawn up round the foot so no seam shows.

uniform sampler2D rock_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 at;
varying vec3 up;
varying float height;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(mat3(MODEL_MATRIX) * NORMAL);
	height = VERTEX.y;
}

void fragment() {
	vec3 w = pow(abs(up), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 rock = texture(rock_col, at.zy / 2.6).rgb * w.x
		+ texture(rock_col, at.xz / 2.6).rgb * w.y
		+ texture(rock_col, at.xy / 2.6).rgb * w.z;
	vec3 soil = texture(soil_col, at.xz / 2.0).rgb;
	float ragged = texture(soil_col, (at.xz + at.y) / 0.9).g;
	float foot = 1.0 - smoothstep(0.0, 0.42, height + ragged * 0.5 - 0.15);
	float moss = smoothstep(0.7, 0.95, up.y) * smoothstep(0.08, 0.2, ragged);
	rock = mix(rock * 1.35, soil * vec3(0.8, 1.05, 0.6), moss * 0.5);
	ALBEDO = mix(rock, soil, foot);
	ROUGHNESS = 0.92;
}
