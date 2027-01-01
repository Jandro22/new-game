shader_type spatial;
global uniform float rain_wetness;
// Rock laid on from three sides, with soil drawn up round the foot so no seam shows.

uniform sampler2D rock_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_arm : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 at;
varying vec3 up;
varying float height;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(MODEL_NORMAL_MATRIX * NORMAL);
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
	vec3 orm = texture(rock_arm, at.zy / 2.6).rgb * w.x
		+ texture(rock_arm, at.xz / 2.6).rgb * w.y
		+ texture(rock_arm, at.xy / 2.6).rgb * w.z;
	vec2 tx = texture(rock_nor, at.zy / 2.6).rg * 2.0 - 1.0;
	vec2 ty = texture(rock_nor, at.xz / 2.6).rg * 2.0 - 1.0;
	vec2 tz = texture(rock_nor, at.xy / 2.6).rg * 2.0 - 1.0;
	vec3 n = normalize(up);
	vec3 detail = (vec3(0.0, -tx.y, tx.x) * w.x
		+ vec3(ty.x, 0.0, -ty.y) * w.y
		+ vec3(tz.x, -tz.y, 0.0) * w.z) * (1.0 - foot);
	detail -= n * dot(detail, n);
	vec3 bumped = n + detail;
	rock = mix(rock, soil * vec3(0.8, 1.05, 0.6), moss * 0.5);
	vec3 base = mix(rock, soil, foot);
	vec2 limits = mix(vec2(0.22, 0.48), vec2(0.08, 0.18), foot);
	float luminance = dot(base, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = luminance < 0.0001 ? vec3(limits.x) : clamp(base * (clamp(luminance, limits.x, limits.y) / luminance), vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(orm.g, 0.95, max(foot, moss * 0.5));
	float rain_amount = clamp(rain_wetness, 0.0, 1.0);
	float upward = smoothstep(0.65, 0.92, n.y);
	ALBEDO *= 1.0 - 0.35 * rain_amount;
	ROUGHNESS = mix(ROUGHNESS, 0.18, rain_amount * upward);
	AO = mix(orm.r, 1.0, foot);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(bumped), 0.0)).xyz);
}
