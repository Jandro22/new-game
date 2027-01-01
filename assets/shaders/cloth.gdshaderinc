// Shared by uniforms, skin and weapons.

// Tilts a normal by a small one from a picture, for meshes without tangents. xy as in OpenGL normal maps.
vec3 tilt(vec3 n, vec3 p, vec2 uv, vec2 xy) {
	vec3 a = dFdx(p);
	vec3 b = dFdy(p);
	vec2 ua = dFdx(uv);
	vec2 ub = dFdy(uv);
	vec3 pb = cross(b, n);
	vec3 pa = cross(n, a);
	float s = sign(dot(a, pb));
	vec3 t = (pb * ua.x + pa * ub.x) * s;
	vec3 u = (pb * ua.y + pa * ub.y) * s;
	float k = inversesqrt(max(max(dot(t, t), dot(u, u)), 1e-20));
	return normalize(n + t * (k * xy.x) - u * (k * xy.y));
}
