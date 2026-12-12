shader_type spatial;
// A gooblin in its painted texture (the owner's Meshy model, 0.86), cel
// shaded like everything else (toon.gdshaderinc) and inked by the outline
// pass. Like the villagers' surface.gdshader it takes each gooblin's own
// `burn` (charred black with embers glowing) and `tint` (the hit flash,
// a charmed or soaked look), set per mesh (Villager._set_tint/_set_burn).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
// The painting brightened and its colour strengthened (1: as painted).
uniform float brighten = 1.0;
uniform float saturate = 1.0;
// toon.gdshaderinc's TOON_TWEAK: halftone dots and flat cel bands.
uniform float halftone = 1.0;
uniform float cel = 1.0;

// (The same slots as surface.gdshader's; the outline's ink_scale is 2.)
instance uniform float burn : instance_index(0) = 0.0;
instance uniform vec3 tint : source_color, instance_index(1) = vec3(1.0);

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * brighten;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = max(mix(vec3(grey), c, saturate), vec3(0.0)) * tint;
	// Burning: charred, with embers glowing in a crackle over it.
	float crackle = smoothstep(0.8, 0.95, fract(sin(dot(floor(UV * 90.0), vec2(12.9898, 78.233))) * 43758.5453));
	float flicker = 0.7 + 0.3 * sin(TIME * 9.0 + UV.x * 40.0 + UV.y * 60.0);
	float ember = smoothstep(0.02, 0.35, burn) * (1.0 - smoothstep(0.7, 1.0, burn)) * crackle * flicker;
	c = mix(c, vec3(0.035, 0.03, 0.028) * (0.5 + grey), smoothstep(0.0, 0.85, burn));
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = vec3(1.0, 0.32, 0.04) * ember * 5.0;
}

#define TOON_TWEAK
#include "res://shaders/toon.gdshaderinc"
