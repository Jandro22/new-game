shader_type spatial;
global uniform float rain_wetness;
global uniform vec3 wind_vec;
// Walls, crates and roofs: a photographed material laid on from three sides, then weathered.
// UV2 is metres above the foot of the piece and metres below its top.

uniform sampler2D col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D arm : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(1.0);
uniform float metres = 2.0;
uniform vec2 albedo_range = vec2(0.04, 0.65);
uniform bool weathered = true;
uniform bool vertex_dirt = false;

varying vec3 at;
varying vec3 up;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.17, 0.23));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = normalize(up);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 side = vec3(n.x < 0.0 ? -1.0 : 1.0, 0.0, n.z < 0.0 ? -1.0 : 1.0);
	vec2 ux = vec2(-side.x * at.z, -at.y) / metres;
	vec2 uy = at.xz / metres;
	vec2 uz = vec2(side.z * at.x, -at.y) / metres;

	vec3 base = (texture(col, ux).rgb * w.x + texture(col, uy).rgb * w.y
		+ texture(col, uz).rgb * w.z) * tint;
	if (vertex_dirt) {
		base *= COLOR.rgb;
	}
	vec3 orm = texture(arm, ux).rgb * w.x + texture(arm, uy).rgb * w.y
		+ texture(arm, uz).rgb * w.z;
	vec2 tx = texture(nor, ux).rg * 2.0 - 1.0;
	vec2 ty = texture(nor, uy).rg * 2.0 - 1.0;
	vec2 tz = texture(nor, uz).rg * 2.0 - 1.0;
	vec3 bumped = n + vec3(0.0, tx.y, -side.x * tx.x) * w.x
		+ vec3(ty.x, 0.0, -ty.y) * w.y
		+ vec3(side.z * tz.x, tz.y, 0.0) * w.z;

	// Broad patches, so a long wall never repeats.
	float broad = noise(at / 12.0) * 0.65 + noise(at / 3.5) * 0.35;
	base *= 1.0 + (broad - 0.5) * 0.3;
	float rough = orm.g + (noise(at / 12.0 + 19.0) - 0.5) * 0.4;

	float foot = 0.0;
	float soot = 0.0;
	if (weathered) {
		float wall = 1.0 - smoothstep(0.55, 0.8, abs(n.y));
		float tall = max(UV2.x + UV2.y, 0.001);
		float ragged = noise(at * 2.3);
		// Damp soil and moss drawn up from the ground.
		float skirt = min(0.5 + 0.6 * noise(at * 0.9), tall * 0.3);
		foot = (1.0 - smoothstep(skirt * 0.35, skirt, UV2.x + (ragged - 0.5) * 0.3)) * wall;
		vec3 damp = texture(soil_col, vec2(at.x + at.z, at.y) / 1.6).rgb;
		damp *= mix(vec3(1.0), vec3(0.7, 1.05, 0.55), smoothstep(0.45, 0.75, noise(at * 1.4 + 7.0)));
		base = mix(base, damp, foot * 0.85);
		// Rain streaks and soot running down from the top.
		float drift = dot(wind_vec.xz, vec2(0.02)) * at.y;
		float streak = smoothstep(0.35, 0.75, noise(vec3((at.x + at.z + drift) * 2.5, at.y * 0.2, 0.5)));
		float drop = min(0.3 + 0.3 * ragged, tall * 0.3);
		soot = (1.0 - smoothstep(0.0, drop, UV2.y)) * (0.35 + 0.65 * streak) * wall;
		base *= 1.0 - soot * 0.45;
	}

	vec2 limits = mix(albedo_range, vec2(0.08, 0.18), foot * 0.85);
	float luminance = dot(base, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = luminance < 0.0001 ? vec3(limits.x) : clamp(base * (clamp(luminance, limits.x, limits.y) / luminance), vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(rough + soot * 0.1 + foot * 0.1, 0.05, 1.0);
	float rain_amount = clamp(rain_wetness, 0.0, 1.0);
	float upward = smoothstep(0.65, 0.92, n.y);
	ALBEDO *= 1.0 - rain_amount * mix(0.4, 0.12, orm.b);
	ROUGHNESS = mix(ROUGHNESS, 0.16, rain_amount * upward * 0.85);
	METALLIC = orm.b * (1.0 - max(foot, soot));
	AO = orm.r;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(bumped), 0.0)).xyz);
}
