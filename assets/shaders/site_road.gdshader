shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

global uniform float rain_wetness;
uniform sampler2D gravel : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
instance uniform float road_width = 7.0;
instance uniform float road_length = 20.0;
instance uniform float road_tone = 1.0;

varying vec3 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 stone = texture(gravel, at.xz / 2.5).rgb;
	float grain = texture(gravel, at.xz / 0.8).r;
	float side = abs(UV.x - 0.5) * road_width;
	float edge = road_width * 0.5 - side + (grain - 0.5) * 0.35;
	float end_distance = min(UV.y, 1.0 - UV.y) * road_length;
	float feather = smoothstep(0.0, min(0.8, road_width * 0.2), edge);
	feather *= smoothstep(0.0, min(1.0, road_length * 0.2), end_distance);
	float interior = smoothstep(0.45, 0.75, edge) * smoothstep(0.45, 0.75, end_distance);
	float lane = road_width > 15.0 ? road_width * 0.24 : min(0.8, road_width * 0.2);
	float rut = 1.0 - smoothstep(0.12, 0.42, abs(side - lane));
	float variation = 0.92 + hash(floor(at.xz / 3.0)) * 0.16;
	float wet = clamp(rain_wetness, 0.0, 1.0);
	ALBEDO = stone * vec3(1.0, 0.94, 0.85) * road_tone * variation * (1.0 - 0.2 * rut) * (1.0 - 0.4 * wet);
	ALPHA = feather * (1.0 - interior);
	ROUGHNESS = mix(mix(0.95, 0.8, rut), mix(0.3, 0.09, rut), wet);
	SPECULAR = mix(0.2, 0.5, wet);
}
