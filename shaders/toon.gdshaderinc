// Cel shading shared by every lit shader, in the style of an inked and
// screen-printed comic: sunlight is either on or off, and the edge between
// the two (the shaded side of a shape, the rim of a cast shadow) breaks up
// into halftone dots. A second, brighter band picks out faces turned
// straight at the sun. Shadows get their colour from the ambient light.
//
// A shader that defines TOON_TWEAK before including this has two more
// uniforms (Tweak Models, 0.77): `halftone` (1 all dots, 0 a plain band of
// light and shade) and `cel` (1 flat cel bands, 0 ordinary smooth light).
// One that defines TOON_NO_SHADOW is not darkened by shadows cast on it
// (0.82: waterfalls, which a shadow made look almost see-through).

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
#ifdef TOON_NO_SHADOW
		float shade = 1.0;
#else
		float shade = smoothstep(0.3, 0.6, ATTENUATION);
#endif
		float tone = min(smoothstep(-0.04, 0.2, ndl), shade);
		// Dots on a grid turned 45 degrees, 6 pixels apart. They grow with
		// `tone` until they merge into full light.
		vec2 cell = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * FRAGCOORD.xy / 6.0;
		float dots = length(fract(cell) - 0.5);
		float lit = 1.0 - smoothstep(tone * 0.8 - 0.03, tone * 0.8, dots);
#ifdef TOON_TWEAK
		lit = mix(tone, lit, halftone);
#endif
		float bright = smoothstep(0.52, 0.58, ndl) * shade;
		float toon = lit * 0.66 + bright * 0.34;
#ifdef TOON_TWEAK
		toon = mix(clamp(ndl, 0.0, 1.0) * shade, toon, cel);
#endif
		DIFFUSE_LIGHT += toon * LIGHT_COLOR / PI;
	} else {
		// Fires and lamps: two flat bands, fading with distance.
		float band = smoothstep(-0.02, 0.04, ndl) * 0.6 + smoothstep(0.5, 0.56, ndl) * 0.4;
#ifdef TOON_TWEAK
		band = mix(clamp(ndl, 0.0, 1.0), band, cel);
#endif
		DIFFUSE_LIGHT += band * ATTENUATION * LIGHT_COLOR / PI;
	}
}
