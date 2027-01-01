shader_type spatial;
render_mode cull_disabled;

global uniform float rain_wetness;
global uniform vec3 wind_vec;
instance uniform float fade_distance = 75.0;
varying vec3 ground_color;

void vertex() {
	vec3 world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float distance_to_camera = distance(origin, CAMERA_POSITION_WORLD);
	float visible = 1.0 - smoothstep(max(fade_distance - 15.0, 0.0), fade_distance, distance_to_camera);
	VERTEX.y *= visible;
	ground_color = INSTANCE_CUSTOM.rgb;
	float strength = clamp(length(wind_vec.xz) / 14.0, 0.0, 1.0);
	// Scatter instances use uniform scale, so a transpose supplies the local direction cheaply.
	vec3 local_wind = transpose(mat3(MODEL_MATRIX)) * wind_vec;
	float length_wind = length(local_wind);
	if (length_wind > 0.001) {
		float gust = 0.65 + 0.35 * sin(TIME * 1.6 + dot(world_at.xz, vec2(0.13, 0.17)));
		VERTEX += local_wind / length_wind * (0.14 * strength * gust * UV.y * visible);
	}
}

void fragment() {
	float wet = clamp(rain_wetness, 0.0, 1.0);
	float root = 1.0 - smoothstep(0.0, 0.7, UV.y);
	vec3 leaf = pow(COLOR.rgb, vec3(2.2));
	vec3 ground = pow(ground_color, vec3(2.2));
	ALBEDO = mix(leaf, ground, root * 0.55) * mix(1.0, 0.5, root) * (1.0 - 0.35 * wet);
	BACKLIGHT = vec3(0.35, 0.42, 0.14) * (1.0 - root * 0.6);
	ROUGHNESS = mix(1.0, 0.48, wet);
	SPECULAR = mix(0.2, 0.35, wet);
}
