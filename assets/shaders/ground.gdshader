shader_type spatial;
global uniform float rain_wetness;
// The land, painted from what shapes it. COLOR is the biome tint, UV is (wetness, rock hardness),
// UV2 is (rain, hollowness). `marks` holds distances to side tracks (R, up to 8 m) and to main
// roads (G, up to 16 m) across one chunk.
render_mode cull_disabled;

uniform sampler2D grass_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_col : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D marks : hint_default_white, repeat_disable, filter_linear;
uniform float chunk = 160.0;

varying vec3 at;
varying vec3 up;
varying vec2 local;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(mat3(MODEL_MATRIX) * NORMAL);
	local = VERTEX.xz;
}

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

// A picture sampled twice at offsets chosen by slow noise, so its repeat cannot be seen.
void untiled_pair(sampler2D picture, sampler2D normals, vec2 uv, out vec3 color, out vec2 tilt) {
	float k = noise(uv * 0.37) * 6.0;
	float f = fract(k);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec2 a = sin(vec2(3.0, 7.0) * floor(k));
	vec2 b = sin(vec2(3.0, 7.0) * (floor(k) + 1.0));
	vec3 one = textureGrad(picture, uv + a, dx, dy).rgb;
	vec3 two = textureGrad(picture, uv + b, dx, dy).rgb;
	float blend = smoothstep(0.2, 0.8, f - 0.1 * dot(one - two, vec3(1.0)));
	color = mix(one, two, blend);
	tilt = mix(textureGrad(normals, uv + a, dx, dy).xy,
		textureGrad(normals, uv + b, dx, dy).xy, blend) * 2.0 - 1.0;
}

void fragment() {
	vec3 biome = pow(COLOR.rgb, vec3(2.2));
	float wet = UV.x;
	float hard = UV.y;
	float rain = UV2.x;
	float hollow = UV2.y;
	float steep = 1.0 - abs(up.y);
	vec2 marked = texture(marks, local / chunk).rg;
	float track = marked.r * 8.0;
	float road = marked.g * 16.0;
	float broad = noise(at.xz / 47.0);
	float fine = noise(at.xz / 6.0);

	vec2 grass_uv = at.xz / 2.4;
	vec2 soil_uv = at.xz / 2.1;
	vec2 gravel_uv = at.xz / 1.7;
	vec3 grass; vec2 grass_tilt;
	vec3 soil; vec2 soil_tilt;
	vec3 gravel; vec2 gravel_tilt;
	untiled_pair(grass_col, grass_nor, grass_uv, grass, grass_tilt);
	untiled_pair(soil_col, soil_nor, soil_uv, soil, soil_tilt);
	untiled_pair(gravel_col, gravel_nor, gravel_uv, gravel, gravel_tilt);

	// Rock is laid on from three sides, its layers bent a little, so cliffs do not smear.
	vec3 w = pow(abs(up), vec3(4.0));
	w /= w.x + w.y + w.z;
	float bent = at.y + noise(at.xz / 13.0) * 2.5;
	vec3 rock = texture(rock_col, vec2(at.z, bent) / 3.6).rgb * w.x
		+ texture(rock_col, at.xz / 3.6).rgb * w.y
		+ texture(rock_col, vec2(at.x, bent) / 3.6).rgb * w.z;

	float rocky = smoothstep(0.1, 0.27, steep + hard * 0.07 + (fine - 0.5) * 0.08);
	float stony = clamp(smoothstep(0.35, 0.9, wet) + smoothstep(0.35, 0.1, rain) * smoothstep(0.55, 0.85, broad), 0.0, 1.0);
	stony = max(stony, 1.0 - smoothstep(4.4, 5.8, road + (fine - 0.5) * 1.5));
	float earthy = clamp(hollow * 1.3 + smoothstep(0.62, 0.8, broad) * 0.5
		+ smoothstep(0.75, 1.0, rain) * fine * 0.6, 0.0, 1.0);
	earthy = max(earthy, (1.0 - smoothstep(0.8, 1.9, abs(road - 6.6))) * 0.9);
	// A track: a bare bed with two ruts, and a ragged strip of grass left between them.
	float bed = 1.0 - smoothstep(1.3, 2.2, track + (fine - 0.5) * 0.9);
	float rut = 1.0 - smoothstep(0.18, 0.5, abs(track - 0.8));
	float crown = (1.0 - smoothstep(0.15, 0.45, track)) * smoothstep(0.35, 0.6, fine);
	earthy = max(earthy, bed * (1.0 - crown));

	// Materials meet along their own light and shade, so one fills the gaps in the other.
	float h_grass = (1.0 - max(max(rocky, stony), earthy)) + grass.g * 1.6;
	float h_soil = earthy + soil.r * 1.6;
	float h_gravel = stony + gravel.g * 2.2;
	float h_rock = rocky * 1.2 + rock.r * 1.2;
	float top = max(max(h_grass, h_soil), max(h_gravel, h_rock)) - 0.18;
	vec4 share = max(vec4(h_grass, h_soil, h_gravel, h_rock) - top, vec4(0.0));
	share *= step(vec4(0.001), vec4(1.0 - max(max(rocky, stony), earthy) + crown, earthy, stony, rocky));
	share /= max(share.x + share.y + share.z + share.w, 0.0001);

	vec3 green = biome * mix(vec3(1.0), grass / vec3(0.318, 0.234, 0.104), 0.85);
	vec3 albedo = green * share.x + soil * 1.05 * share.y + gravel * mix(vec3(0.95), biome * 3.2, 0.45) * share.z
		+ mix(rock, rock.ggg, 0.25) * 1.35 * share.w;
	albedo = mix(albedo, albedo * 0.72, rut * bed);
	albedo *= 0.82 + 0.36 * noise(at.xz / 31.0) * (0.6 + 0.8 * noise(at.xz / 97.0));
	float soaked = smoothstep(0.55, 1.0, wet);
	ALBEDO = albedo * mix(1.0, 0.55, soaked);
	ROUGHNESS = mix(mix(0.96, 0.8, rut * bed), 0.22, soaked);
	float rain_amount = clamp(rain_wetness, 0.0, 1.0);
	float upward = smoothstep(0.65, 0.92, normalize(up).y);
	float puddle = clamp(max(hollow, rut * bed), 0.0, 1.0) * upward;
	float porous = clamp(share.x + share.y + share.z, 0.0, 1.0);
	ALBEDO *= 1.0 - 0.4 * rain_amount * porous;
	ROUGHNESS = mix(ROUGHNESS, mix(0.26, 0.08, puddle), rain_amount * upward);
	SPECULAR = 0.2 + soaked * 0.3;
	SPECULAR = mix(SPECULAR, 0.5, rain_amount * upward);

	vec2 tilt = grass_tilt * share.x + soil_tilt * share.y + gravel_tilt * share.z;
	vec2 rock_x = texture(rock_nor, vec2(at.z, bent) / 3.6).xy * 2.0 - 1.0;
	vec2 rock_y = texture(rock_nor, at.xz / 3.6).xy * 2.0 - 1.0;
	vec2 rock_z = texture(rock_nor, vec2(at.x, bent) / 3.6).xy * 2.0 - 1.0;
	vec3 perturb = vec3(tilt.x, 0.0, -tilt.y)
		+ share.w * (vec3(0.0, rock_x.y, rock_x.x) * w.x
		+ vec3(rock_y.x, 0.0, -rock_y.y) * w.y
		+ vec3(rock_z.x, rock_z.y, 0.0) * w.z);
	perturb -= up * dot(perturb, up);
	vec3 normal = normalize(up + perturb * 0.9);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
}
