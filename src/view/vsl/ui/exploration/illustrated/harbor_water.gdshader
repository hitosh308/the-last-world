shader_type canvas_item;
render_mode unshaded;

uniform float phase;
uniform bool polished = false;
uniform vec2 scene_origin;
uniform vec2 scene_scale = vec2(1.0);
varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 p = (world_position - scene_origin) / scene_scale / 24.0;
	if (polished) {
		vec2 from_quay = max(p - vec2(25.0, 16.0), vec2(0.0));
		float offshore = length(from_quay);
		float deep = smoothstep(0.5, 7.5, offshore);
		float shallows = 1.0 - smoothstep(0.2, 2.7, offshore);
		COLOR.rgb *= mix(vec3(0.92, 0.93, 0.90), vec3(0.56, 0.72, 0.81), deep);
		COLOR.rgb += vec3(0.024, 0.061, 0.043) * shallows;
	}
	float ripple = sin(p.y * 16.0 + sin(p.x * 2.7) - phase * 1.7);
	float crest = smoothstep(0.91, 1.0, ripple);
	float patches = smoothstep(0.4, 1.0, sin(p.x * 5.8 + p.y * 2.4 + phase * 0.28));
	COLOR.rgb += vec3(0.044, 0.062, 0.049) * crest * patches;
}
