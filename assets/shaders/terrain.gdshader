shader_type spatial;
global uniform float rain_wetness;
// The land keeps its biome colours; photographs supply the grain and relief.
render_mode cull_disabled;

uniform sampler2D flat_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D flat_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D steep_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 flat_mean = vec3(0.3);
uniform vec3 steep_mean = vec3(0.2);
uniform float metres = 2.5;

varying vec3 at;
varying vec3 up;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	float steep = smoothstep(0.86, 0.68, abs(up.y));
	vec3 near = texture(flat_col, at.xz / metres).rgb / flat_mean;
	vec3 broad = texture(flat_col, at.xz / (metres * 17.0)).rgb / flat_mean;
	vec3 rock = texture(steep_col, vec2(at.x + at.z, at.y) / 4.0).rgb / steep_mean;
	vec3 grain = mix(near * mix(vec3(1.0), broad, 0.5), rock, steep);
	ALBEDO = base * mix(vec3(1.0), grain, 0.85);
	vec2 tilt = texture(flat_nor, at.xz / metres).xy * 2.0 - 1.0;
	vec3 normal = normalize(up + vec3(tilt.x, 0.0, -tilt.y) * 0.7 * (1.0 - steep));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	float rain_amount = clamp(rain_wetness, 0.0, 1.0);
	float upward = smoothstep(0.65, 0.92, normalize(up).y);
	float puddle = clamp(UV2.y, 0.0, 1.0) * upward;
	ALBEDO *= 1.0 - 0.4 * rain_amount * (1.0 - steep * 0.4);
	ROUGHNESS = mix(ROUGHNESS, mix(0.28, 0.1, puddle), rain_amount * upward);
	SPECULAR = mix(SPECULAR, 0.5, rain_amount * upward);
}
