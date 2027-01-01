shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(0.3, 0.3, 0.3, 0.5);
uniform float depth_fade = 1.0;

varying float seed;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	seed = dot(MODEL_MATRIX[3].xz, vec2(0.031, 0.047));
	mat4 billboard = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz) * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * length(MODEL_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * billboard;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float ragged = noise(UV * 6.0 + vec2(seed, TIME * 0.035)) * 0.7
		+ noise(UV * 13.0 - vec2(seed * 0.3)) * 0.3;
	float shape = 1.0 - length(q) + (ragged - 0.5) * 0.45;
	float alpha = smoothstep(0.0, 0.32, shape);
	float depth = texture(scene_depth, SCREEN_UV).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth * 2.0 - 1.0);
	#else
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	#endif
	vec4 surface = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float scene_distance = -surface.z / surface.w;
	float soft_intersection = smoothstep(0.0, max(depth_fade, 0.01), scene_distance + VERTEX.z);
	ALBEDO = tint.rgb * COLOR.rgb * mix(0.8, 1.1, ragged);
	ALPHA = tint.a * COLOR.a * alpha * soft_intersection;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	NORMAL = normalize(vec3(q.x * 0.6, -q.y * 0.6, sqrt(max(1.0 - dot(q, q) * 0.36, 0.05))));
}

void light() {
	float wrap = clamp((dot(NORMAL, LIGHT) + 0.5) / 1.5, 0.0, 1.0);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * wrap / PI;
}
