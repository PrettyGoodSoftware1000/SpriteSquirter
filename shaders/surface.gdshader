shader_type spatial;
// Cel-shaded textured surface for buildings, rocks, trees and villagers.
// Textures are projected from three sides in object space (triplanar), so
// meshes need no UVs and pieces keep their texture when they fly apart.
// The texture is reduced to two flat tones plus black "ink" lines in its
// gaps (mortar, plank joints, scale edges), like a comic drawing.

uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 color_a : source_color = vec3(0.6);
uniform vec3 color_b : source_color = vec3(0.45);
uniform vec3 moss_color : source_color = vec3(0.2, 0.34, 0.1);
uniform float tex_scale = 0.4;
uniform float normal_strength = 0.3;
uniform float ink = 0.8;
uniform float moss = 0.0;
uniform vec3 glow_color : source_color = vec3(0.0);
uniform float glow_energy = 0.0;
// Tweak Models (0.77): halftone dots and cel bands (toon.gdshaderinc's
// TOON_TWEAK; 1 and 1 as everything is drawn).
uniform float halftone = 1.0;
uniform float cel = 1.0;

// (Each instance uniform has a slot of its own, instance_index: a mesh's
// outline pass has one too, ink_scale in slot 2, and without set slots
// it shared slot 0 with `burn`, drawing everything burnt; 0.83.)
instance uniform float burn : instance_index(0) = 0.0;
instance uniform vec3 tint : source_color, instance_index(1) = vec3(1.0);

varying vec3 o_pos;
varying vec3 o_nrm;

void vertex() {
	o_pos = VERTEX;
	o_nrm = NORMAL;
}

void fragment() {
	vec3 n = normalize(o_nrm);
	vec3 w = pow(abs(n), vec3(6.0));
	w /= (w.x + w.y + w.z);
	vec3 p = o_pos * tex_scale;

	vec3 d = texture(detail_tex, p.zy).rgb * w.x + texture(detail_tex, p.xz).rgb * w.y + texture(detail_tex, p.xy).rgb * w.z;

	vec3 tx = texture(normal_tex, p.zy).xyz * 2.0 - 1.0;
	vec3 ty = texture(normal_tex, p.xz).xyz * 2.0 - 1.0;
	vec3 tz = texture(normal_tex, p.xy).xyz * 2.0 - 1.0;
	tx = vec3(tx.xy * normal_strength + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy * normal_strength + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy * normal_strength + n.xy, abs(tz.z) * n.z);
	vec3 obj_n = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
	vec3 world_n = normalize(MODEL_NORMAL_MATRIX * obj_n);

	// Two flat tones and ink lines from the texture brightness.
	float tone = mix(0.8, 1.0, smoothstep(0.66, 0.7, d.r));
	float line = mix(1.0 - ink, 1.0, smoothstep(0.42, 0.5, d.r));
	// Vertex colours are authored like colour-picker values, so convert them.
	vec3 paint = tint * pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	vec3 albedo = mix(color_a, color_b, d.g) * tone * line * paint;
	float moss_w = moss * smoothstep(0.5, 0.56, world_n.y + (d.b - 0.5) * 0.5);
	albedo = mix(albedo, moss_color * tone, moss_w);

	// Burning: char the surface and let embers glow in the cracks.
	float flicker = 0.7 + 0.3 * sin(TIME * 9.0 + o_pos.x * 3.0 + o_pos.y * 5.0);
	float cracks = pow(clamp(1.0 - d.b, 0.0, 1.0), 9.0) * smoothstep(0.35, 0.6, fract(d.g * 3.7 + d.r * 1.3));
	float ember = smoothstep(0.02, 0.35, burn) * (1.0 - smoothstep(0.7, 1.0, burn)) * cracks * flicker;
	albedo = mix(albedo, vec3(0.035, 0.03, 0.028) * (0.5 + d.r), smoothstep(0.0, 0.85, burn));

	ALBEDO = albedo;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	EMISSION = vec3(1.0, 0.32, 0.04) * ember * 5.0 + glow_color * glow_energy * (0.7 + 0.3 * d.r) * paint;
}

#define TOON_TWEAK
#include "res://shaders/toon.gdshaderinc"
