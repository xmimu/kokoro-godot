shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 deep : source_color;
uniform vec3 shelf : source_color;
uniform vec3 foam : source_color;
uniform vec2 coast;
varying vec2 pos;
void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}
void fragment() {
	vec2 p = pos;
	float clock = TIME * 1.25;
	float ripple = sin(p.x*2.6 + p.y*4. + clock) * .08 + sin(p.y*5. + clock*.6)*.12;
	float dist = length(p / coast) + ripple*.08;
	float crest = sin((dist - 1.)*52. - clock);
	vec3 water = mix(shelf,deep,smoothstep(.86,1.72,dist));
	water *= .99 + ripple*.32;
	water = mix(water,foam, .62 * smoothstep(.82,.98,crest) * (1.-smoothstep(.96,1.22,dist)));
	vec2 uv = p * vec2(.8,3.);
	uv.x += .22*sin(uv.y*.7 + clock);
	vec2 tile = floor(uv);
	float seed = fract(sin(dot(tile,vec2(13.715,43.238)))*5431.82);
	float glint = max(0., sin(seed*63.+clock)+.12);
	float stroke = length((fract(uv)-.5)*vec2(2.8,6.));
	water = mix(water,foam,step(.72,seed)*glint*.68*(1.-smoothstep(.58,.8,stroke)));
	ALBEDO = water;
}
