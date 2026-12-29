shader_type canvas_item;

// Reveal window over the main-menu illustration (driven by ui/spotlight_art.gd).
// Inside the drifting square the artwork is shown untouched; everything outside it is
// slightly muted. A thin gold frame marks the window and slides off-screen as it grows.

uniform vec2 region_size = vec2(720.0, 720.0);
uniform vec2 spot_center = vec2(360.0, 360.0);
uniform float spot_half = 120.0;
uniform float feather = 1.6;
uniform float edge_width = 1.6;
uniform float mute_sat = 0.16;          // 0 = grey outside, 1 = keep colours
uniform float mute_bright = 0.38;       // brightness of the muted part
uniform vec3 mute_tint : source_color = vec3(0.035, 0.04, 0.06);
uniform float mute_tint_amount = 0.22;
uniform vec3 edge_color : source_color = vec3(0.902, 0.722, 0.463);
uniform float edge_alpha = 0.82;

void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;

	// signed distance to the square, in region pixels (negative inside)
	vec2 q = abs(UV * region_size - spot_center) - vec2(spot_half);
	float sd = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
	float inside = 1.0 - smoothstep(-feather, feather, sd);

	float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	vec3 muted = mix(c, vec3(lum) * vec3(0.94, 0.97, 1.04), 1.0 - mute_sat) * mute_bright;
	muted = mix(muted, mute_tint, mute_tint_amount);

	vec3 col = mix(muted, c, inside);

	// thin gold frame; fades once the window outgrows the image
	float frame = 1.0 - smoothstep(edge_width * 0.5, edge_width * 0.5 + 1.0, abs(sd));
	float room = clamp((min(region_size.x, region_size.y) * 0.5 - spot_half) / 26.0, 0.0, 1.0);
	col = mix(col, edge_color, frame * edge_alpha * room);
	COLOR = vec4(col, 1.0);
}
