shader_type spatial;
// A painted Meshy model in Godot's ordinary (not cel) light, as it came,
// but with livelier colour: in the game's light (ACES tone mapping, sky
// reflections, haze) its painting reads washed out. The colours are made
// richer and given more contrast, and the metal and shine that grey them
// with reflected sky are turned down.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
// Roughness in green, metal in blue (the glTF way).
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform bool has_normal = false;
uniform bool has_orm = false;
uniform float saturate = 1.4;
uniform float contrast = 1.15;
uniform float brighten = 1.05;
uniform float metal = 0.25;
uniform float shine = 0.25;
uniform float min_roughness = 0.55;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * brighten;
	// Contrast about the middle grey, as it looks (in sRGB).
	vec3 s = pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
	s = clamp((s - 0.5) * contrast + 0.5, 0.0, 1.0);
	c = pow(s, vec3(2.2));
	float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = max(mix(vec3(grey), c, saturate), vec3(0.0));
	ALBEDO = c;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	vec4 orm = has_orm ? texture(orm_tex, UV) : vec4(1.0);
	ROUGHNESS = max(orm.g, min_roughness);
	METALLIC = orm.b * metal;
	SPECULAR = 0.5 * shine;
}
