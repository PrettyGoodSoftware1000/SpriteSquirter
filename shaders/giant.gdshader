shader_type spatial;
// A giant with a painted texture (a Meshy model, UV mapped), cel shaded like
// everything else: flat bands of light from toon.gdshaderinc, and the ink
// outline as a second pass. The hottest parts of the texture glow: the
// bright, strongly coloured spots (lava cracks, a fiery mouth, glowing
// armour and eyes) breathe like embers in a draught. Dull or dark colours
// (hide, horn, bone, iron) never glow.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
// How brightly the hot spots glow, and from how bright and how strongly
// coloured a texel counts as hot.
uniform float glow = 1.6;
uniform float glow_from = 0.55;
uniform float glow_saturation = 0.55;
// The texture brightened and its colour strengthened (1 = as painted): a
// dark painted model reads too dark in the flat toon light.
uniform float brighten = 1.0;
uniform float saturate = 1.0;
// Flattens the painted colours into this many steps of brightness (0: as
// painted), so a detailed painting reads like the game's flat paint.
uniform float posterize = 0.0;
// Inks the painting's own edges (0: none): where its brightness changes
// sharply (a plank's edge, a window frame, a leaf against the sky), a dark
// line, like the ink on the game's other buildings. `ink_width` in texels;
// `ink_from`: how sharp a change must be to be inked (higher: fewer lines).
uniform float ink_edges = 0.0;
uniform float ink_width = 2.0;
uniform float ink_from = 0.08;
// The game's own paint over the painting (0: none): the buildings' detail
// texture (Art.surface) laid on from three sides in the model's own space,
// `detail_scale` repeats a model unit, giving its two flat tones and, by
// `detail_ink`, its ink lines.
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail = 0.0;
uniform float detail_scale = 1.0;
uniform float detail_ink = 0.0;
// How strongly the shade breaks into halftone dots (1: as everything else;
// 0: a plain band of shade), and how much the light falls in flat cel
// bands (1) or smoothly (0) (toon.gdshaderinc's TOON_TWEAK).
uniform float halftone = 1.0;
uniform float cel = 1.0;

varying vec3 o_pos;
varying vec3 o_nrm;

void vertex() {
	o_pos = VERTEX;
	o_nrm = NORMAL;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec3 c = tex.rgb * brighten;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = max(mix(vec3(grey), c, saturate), vec3(0.0));
	if (posterize > 0.5) {
		float v = max(c.r, max(c.g, c.b));
		float vs = pow(v, 1.0 / 2.2);
		float stepped = pow(floor(vs * posterize + 0.5) / posterize, 2.2);
		c *= v > 0.0001 ? stepped / v : 0.0;
	}
	float top = max(c.r, max(c.g, c.b));
	float low = min(c.r, min(c.g, c.b));
	float sat = top > 0.001 ? (top - low) / top : 0.0;
	// Measured in the texture's own (sRGB) brightness, so the cut-offs read
	// as they look in an image editor.
	vec3 srgb = pow(c, vec3(1.0 / 2.2));
	float bright = max(srgb.r, max(srgb.g, srgb.b));
	float hot = smoothstep(glow_from, glow_from + 0.2, bright) * smoothstep(glow_saturation, glow_saturation + 0.2, sat);
	float ember = 0.75 + 0.25 * sin(TIME * 2.6 + UV.x * 23.0 + UV.y * 17.0);
	if (ink_edges > 0.0) {
		vec2 px = ink_width / vec2(textureSize(albedo_tex, 0));
		vec3 lum = vec3(0.299, 0.587, 0.114);
		float l = dot(texture(albedo_tex, UV + vec2(-px.x, 0.0)).rgb, lum);
		float r = dot(texture(albedo_tex, UV + vec2(px.x, 0.0)).rgb, lum);
		float u = dot(texture(albedo_tex, UV + vec2(0.0, -px.y)).rgb, lum);
		float d = dot(texture(albedo_tex, UV + vec2(0.0, px.y)).rgb, lum);
		float edge = length(vec2(r - l, d - u));
		c = mix(c, vec3(0.045, 0.035, 0.055), smoothstep(ink_from, ink_from + 0.12, edge) * ink_edges);
	}
	if (detail > 0.0) {
		vec3 n = normalize(o_nrm);
		vec3 w = pow(abs(n), vec3(6.0));
		w /= (w.x + w.y + w.z);
		vec3 p = o_pos * detail_scale;
		float d = texture(detail_tex, p.zy).r * w.x + texture(detail_tex, p.xz).r * w.y + texture(detail_tex, p.xy).r * w.z;
		float tone = mix(0.8, 1.0, smoothstep(0.66, 0.7, d));
		float line = mix(1.0 - detail_ink, 1.0, smoothstep(0.42, 0.5, d));
		c *= mix(1.0, tone * line, detail);
	}
	ALBEDO = c;
	EMISSION = c * hot * glow * ember;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#define TOON_TWEAK
#include "res://shaders/toon.gdshaderinc"
