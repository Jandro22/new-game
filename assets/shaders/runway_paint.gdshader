shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

global uniform float rain_wetness;
varying vec3 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float edge = smoothstep(0.0, 0.09, min(UV.x, 1.0 - UV.x));
	edge *= smoothstep(0.0, 0.04, min(UV.y, 1.0 - UV.y));
	float wear = hash(floor(at.xz * 4.0));
	float cracks = smoothstep(0.08, 0.24, wear);
	ALBEDO = vec3(0.72, 0.72, 0.66) * mix(0.8, 1.0, wear);
	ALPHA = edge * cracks;
	ROUGHNESS = mix(0.9, 0.35, clamp(rain_wetness, 0.0, 1.0));
}
