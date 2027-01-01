shader_type spatial;
global uniform float rain_wetness;
// Faces and hands: one photographed skin, with pores, stubble, sun and dirt that differ from man to man.
#include "res://assets/shaders/cloth.gdshaderinc"

uniform sampler2D skin : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap_anisotropic;	// pores and lines, cropped hairs, where the blood shows
uniform sampler2D grime : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D print_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 hair : source_color = vec3(0.19, 0.15, 0.12);
instance uniform vec4 man = vec4(0.0, 0.5, 0.0, 1.0);	// number, stubble, face paint, tan

varying float rain_facing;

void vertex() {
	rain_facing = smoothstep(0.65, 0.92, normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	vec2 own = UV + vec2(0.37, 0.61) * man.x;
	vec3 dt = texture(detail, UV).rgb;
	vec3 g1 = texture(grime, own * 2.3).rgb;
	vec3 g2 = texture(grime, own * 9.0).rgb;
	vec3 c = texture(skin, UV).rgb * mix(vec3(0.80, 0.68, 0.62), vec3(1.0, 0.90, 0.86), g1.r) * man.w;
	c *= 0.90 + 0.20 * dt.r;
	c = mix(c, c * vec3(1.25, 0.62, 0.52), dt.b * 0.30);
	c = mix(c, vec3(0.040, 0.032, 0.028), COLOR.b * man.y * (0.16 + 0.60 * dt.g) * (1.0 - dt.b * 0.8));
	c = mix(c, hair, COLOR.g * (0.62 + 0.36 * dt.g));
	c = mix(c, vec3(0.085, 0.058, 0.038), smoothstep(0.52, 0.86, g1.r * 0.7 + g2.g * 0.3) * 0.26);
	float paint = smoothstep(0.30, 0.62, g1.r + g2.b * 0.25) * man.z;
	c = mix(c, mix(vec3(0.022, 0.026, 0.018), vec3(0.070, 0.082, 0.040), smoothstep(0.02, 0.16, texture(print_map, own * 5.5).g)), paint);
	ALBEDO = c * (0.25 + 0.75 * COLOR.r);
	AO = COLOR.r;
	ROUGHNESS = clamp(0.68 + g2.r * 0.16 - dt.r * 0.18 - 0.10 + paint * 0.15, 0.3, 1.0);
	ROUGHNESS = mix(ROUGHNESS, 0.25, clamp(rain_wetness, 0.0, 1.0) * rain_facing * 0.6);
	SPECULAR = 0.4;
	BACKLIGHT = c * vec3(0.10, 0.045, 0.03);	// Light through ears and fingers. More than this turns a whole hand pink against the sun.
	float e = float(textureSize(detail, 0).x);
	vec2 slope = vec2(dt.r - texture(detail, UV + vec2(1.5 / e, 0.0)).r, dt.r - texture(detail, UV + vec2(0.0, 1.5 / e)).r);
	NORMAL = tilt(NORMAL, VERTEX, UV, vec2(slope.x, -slope.y) * 0.55);
}
