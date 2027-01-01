shader_type spatial;
global uniform float rain_wetness;
render_mode cull_disabled;
// Everything a soldier wears. The mesh says what each part is made of; see tools/soldiers/cloth.py.
#include "res://assets/shaders/cloth.gdshaderinc"

uniform sampler2DArray fabric : repeat_enable, filter_linear_mipmap_anisotropic;	// normal x, normal y, roughness, light and dark
uniform sampler2D folds : repeat_disable, filter_linear_mipmap_anisotropic;			// normal x, normal y, soft shadow, fading and stitches
uniform sampler2D grime : repeat_enable, filter_linear_mipmap_anisotropic;			// stains, splashes, scratches
uniform sampler2D print_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 palette[12] : source_color;	// alpha 1 = carries the camouflage print
instance uniform vec4 worn = vec4(1.0, 0.3, 0.0, 0.0);	// tone, dirt, and where on the roll of cloth this one was cut

const float SCALE[5] = {5.0, 4.0, 5.0, 2.5, 2.0};
const float ROUGH[5] = {0.88, 0.90, 0.93, 0.50, 0.55};

varying flat int kind;
varying flat int part;
varying float rain_facing;

void vertex() {
	kind = clamp(int(COLOR.g * 16.0 + 0.5), 0, 4);
	part = clamp(int(COLOR.b * 16.0 + 0.5), 0, 11);
	rain_facing = smoothstep(0.65, 0.92, normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	float laid = step(0.49, COLOR.a);
	float low = (COLOR.a - 0.5 * laid) * 2.0;
	float shade = min(1.0, COLOR.r / 0.75);
	float edge = max(0.0, (COLOR.r - 0.75) * 4.0);
	float soft = kind < 3 ? 1.0 : 0.0;
	float metal = part == 5 ? 1.0 : 0.0;

	vec2 uv = UV + worn.zw;
	vec4 weave = texture(fabric, vec3(UV * SCALE[kind], float(kind)));
	vec4 fold = texture(folds, UV2);
	vec3 g1 = texture(grime, uv * 1.1).rgb;
	vec3 g2 = texture(grime, uv * 3.7).rgb;

	vec4 base = palette[part];
	vec3 c = mix(base.rgb, base.rgb * texture(print_map, uv / 0.62).rgb, step(0.5, base.a));
	c *= weave.a * 2.0;

	// Sun and washing take the dye off the high places and along the seams.
	float fade = fold.a * laid * 0.62 + edge * 0.8 * smoothstep(0.15, 0.75, g2.b) + smoothstep(0.45, 0.95, g1.r) * 0.16;
	c = mix(c, mix(c * vec3(1.55, 1.50, 1.42), vec3(0.30, 0.28, 0.22), 0.35), min(fade * soft, 0.75) * mix(0.7, 1.3, worn.y));
	// Paint and leather rub through at the edges.
	float bare = smoothstep(0.55, 1.0, edge + g2.b * 0.5) * (1.0 - soft) * (kind == 4 ? 1.0 : 0.25);
	c = mix(c, vec3(0.26, 0.25, 0.24), bare);
	c *= (0.86 + 0.24 * g1.r) * worn.x;

	float hidden = shade * mix(1.0, fold.b, laid);
	c *= mix(0.45, 1.0, hidden);

	float d = low * mix(0.7, 1.25, worn.y) + (g1.r - 0.5) * 0.55;
	float dust = smoothstep(0.18, 1.05, d) * (0.20 + 0.36 * soft);
	float mud = smoothstep(0.98, 1.10, g1.g * 0.75 + d * 0.55) * 0.75;
	c = mix(c, vec3(0.165, 0.125, 0.080), dust);
	c = mix(c, vec3(0.085, 0.060, 0.036), mud);

	ALBEDO = c;
	METALLIC = max(metal * 0.8, bare * (kind == 4 ? 0.8 : 0.0)) * (1.0 - dust);
	ROUGHNESS = clamp((metal > 0.5 ? 0.42 : ROUGH[kind]) + (g1.b - 0.5) * 0.18 + dust * 0.4, 0.2, 1.0);
	float wet = clamp(rain_wetness, 0.0, 1.0);
	ALBEDO *= 1.0 - wet * mix(0.12, 0.4, soft);
	ROUGHNESS = mix(ROUGHNESS, mix(0.24, 0.16, 1.0 - soft), wet * rain_facing * 0.75);
	SPECULAR = mix(0.5, 0.25, soft);
	SPECULAR = mix(SPECULAR, 0.5, wet * rain_facing * 0.6);
	AO = hidden;
	AO_LIGHT_AFFECT = 0.15;
	vec3 n = NORMAL;
	if (laid > 0.5) {
		vec2 f = fold.rg * 2.0 - 1.0;
		n = tilt(n, VERTEX, UV2, f * 1.25 / sqrt(max(0.15, 1.0 - dot(f, f))));
	}
	NORMAL = tilt(n, VERTEX, UV, (weave.rg * 2.0 - 1.0) * mix(0.35, 0.7, soft));
}
