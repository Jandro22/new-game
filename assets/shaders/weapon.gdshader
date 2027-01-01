shader_type spatial;
global uniform float rain_wetness;
render_mode cull_disabled;
// Weapons in the surfaces of real ones: every layer is cut from a photograph (tools/soldiers/gun_photos.py, art/weapons/photos).
// UV = metres (along the barrel first), UV2.x = which material, colour alpha = edges rubbed bare. See tools/soldiers/moves.py.

uniform sampler2DArray skin : source_color, repeat_enable, filter_linear_mipmap_anisotropic;    // a = polish
uniform sampler2DArray relief : repeat_enable, filter_linear_mipmap_anisotropic;

//                       steel  alloy  plastic wood  canvas paint  rubber dark   red    brass  bare steel
const float SIZE[11]  = {0.045, 0.050, 0.060, 0.075, 0.050, 0.060, 0.060, 0.045, 0.060, 0.030, 0.060};     // Metres one picture covers.
const float ROUGH[11] = {0.44, 0.55, 0.56, 0.48, 0.95, 0.62, 0.86, 0.80, 0.60, 0.30, 0.34};
const float METAL[11] = {0.75, 0.45, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.95, 0.95};
const int BARE = 10;

varying float rain_facing;

void vertex() {
	rain_facing = smoothstep(0.65, 0.92, normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	int k = clamp(int(UV2.x * 16.0), 0, 9);
	vec2 at = UV / SIZE[k];
	vec4 s = texture(skin, vec3(at, float(k)));
	vec3 c = s.rgb;
	float polish = s.a;
	// The same surface again, much larger and crosswise: no two hand's breadths of it are alike.
	float broad = texture(skin, vec3(at.yx * vec2(0.21, -0.21) + 0.37, k == 3 ? 0.0 : float(k))).a - 0.5;
	c *= 1.0 + broad * 0.7;
	float rough = ROUGH[k] - (polish - 0.5) * 0.30 - broad * 0.25;
	float metal = METAL[k];
	float edge = smoothstep(0.62, 1.0, COLOR.a + broad * 0.3 + (polish - 0.5) * 0.35);
	if (k < 2) {            // Finish worn through to the metal where it is carried against webbing.
		vec4 b = texture(skin, vec3(UV / SIZE[BARE], float(BARE)));
		c = mix(c, b.rgb * 0.55, edge * 0.42);
		rough = mix(rough, ROUGH[BARE], edge * 0.5);
	} else if (k == 3 || k == 5) {
		c = mix(c, c * 1.35, edge * 0.5);
	}
	// Dust settles where hands and cloth do not reach.
	c = mix(c, vec3(0.105, 0.088, 0.066), (1.0 - COLOR.r) * 0.16);
	ALBEDO = c * mix(0.55, 1.0, COLOR.r);
	AO = COLOR.r;
	METALLIC = metal;
	ROUGHNESS = clamp(rough, 0.22, 1.0);
	float wet = clamp(rain_wetness, 0.0, 1.0);
	float porous = (k == 3 || k == 4) ? 1.0 : 0.25;
	ALBEDO *= 1.0 - wet * 0.4 * porous;
	ROUGHNESS = mix(ROUGHNESS, 0.16, wet * rain_facing * 0.65);
	// The model carries no directions for the picture: they come from how it runs over the surface. Gone before it could glitter.
	vec3 px = dFdx(VERTEX), py = dFdy(VERTEX);
	vec2 ux = dFdx(UV), uy = dFdy(UV);
	float near = 1.0 - smoothstep(2.0, 7.0, length(VERTEX));
	float det = ux.x * uy.y - ux.y * uy.x;
	if (near > 0.0 && abs(det) > 1e-14) {
		vec3 t = normalize((px * uy.y - py * ux.y) * sign(det));
		vec3 b = normalize((py * ux.x - px * uy.x) * sign(det));
		vec3 n = texture(relief, vec3(at, float(k))).xyz * 2.0 - 1.0;
		NORMAL = normalize(NORMAL + (t * n.x - b * n.y) * near * 0.9);
	}
}
