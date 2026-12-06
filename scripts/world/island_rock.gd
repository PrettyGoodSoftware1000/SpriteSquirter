class_name IslandRock
extends RefCounted
## The rock hanging under a floating island (0.78), after the owner's
## concept art: a band of earth with roots dangling out of it under the
## grass, then layer on layer of rock, each layer's lip standing out a
## little, fluted with ridges that grow sharper further down, and narrowing
## to a few long points, with stalactites hanging all over it.
##
## The island's outline is given as how far it reaches from its middle in
## each of `reach.size()` directions, and how high the ground is at the edge
## there (`rim`). The terrain makes one for every piece of land
## (Terrain._build_underside()); a mini island (SkyIsland) makes its own.
## It is drawn with Art.nature("underside"); the layers' colours are
## vertex colours.

## The colours (multiplied with the cliff material's own): the earth under
## the grass, two rock layers in turn, the stalactites and the roots.
const EARTH := Color(0.62, 0.46, 0.32)
const LAYER_A := Color(1.0, 0.97, 0.92)
const LAYER_B := Color(0.74, 0.7, 0.66)
const SPIKE := Color(0.74, 0.71, 0.69)
const ROOT := Color(0.42, 0.3, 0.2)


## Adds the rock to `mb`. `center` is the middle of the island (x, z) and
## `top` how far under the edge's ground the rock begins; `depth` is how
## far down the body reaches below that (the points go further). `cap`
## limits how high the rock's top may be. (The terrain's land has a band of
## earth a little way under its edge, and its rock begins just under the
## grass as a mini island's does, 0.83.)
static func add(mb: MeshBuilder, center: Vector2, reach: PackedFloat32Array, rim: PackedFloat32Array, depth: float,
		seed_value: int, top_drop := 5.0, cap := 1000.0, detail := 1.0) -> void:
	var bins := reach.size()
	if bins < 3:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var lump := FastNoiseLite.new()
	lump.seed = seed_value + 1
	lump.frequency = 0.9
	var ridges := FastNoiseLite.new()
	ridges.seed = seed_value + 2
	ridges.frequency = 1.0
	var mean := 0.0
	for r in reach:
		mean += r
	mean /= bins
	# How many layers of rock, and where the lowest point drifts to.
	var strata := rng.randf_range(4.5, 7.0)
	var drift := Vector2.from_angle(rng.randf() * TAU) * mean * rng.randf_range(0.05, 0.18)
	var at := func(a: float, table: PackedFloat32Array) -> float:
		var f := fposmod(a / TAU * bins, float(bins))
		var b0 := floori(f) % bins
		return lerpf(table[b0], table[(b0 + 1) % bins], f - floori(f))
	var shape := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		var dir := Vector2(cos(a), sin(a))
		var r: float = at.call(a, reach) - 0.6
		var y0: float = minf(at.call(a, rim), cap) - top_drop
		# The layers: each one's lip stands out (less, lower down).
		var layer := v * strata
		var lip := 1.0 + 0.11 * (1.0 - smoothstep(0.0, 0.32, layer - floorf(layer))) * (1.0 - v * 0.7) * smoothstep(0.03, 0.1, v)
		# Ridges running down, sharper further down.
		var crest := 1.0 - 2.0 * absf(ridges.get_noise_3d(dir.x * 3.2, dir.y * 3.2, v * 1.4))
		var flute := 1.0 + (0.03 + 0.14 * v) * crest
		var bulge := 1.0 + 0.2 * lump.get_noise_3d(dir.x * 2.0, dir.y * 2.0, v * 3.0) * sin(v * PI)
		# A few long points hang lower than the rest.
		var point := maxf(lump.get_noise_2d(dir.x * 2.2 + 9.0, dir.y * 2.2), 0.0)
		var drop := depth * (1.0 + 2.0 * pow(point, 1.3) + 0.15 * lump.get_noise_2d(dir.x + 3.0, dir.y))
		var taper := pow(1.0 - v, 0.62)
		var out := dir * r * taper * lip * flute * bulge + drift * v * v
		return Vector3(center.x + out.x, y0 - drop * pow(v, 1.12), center.y + out.y)
	var nu := clampi(bins, 24, 240)
	var nv := clampi(roundi(14.0 + depth * 0.3 * detail), 12, 40)
	var start := mb.verts.size()
	# (Flipped: its u runs round and v down, so it faces out.)
	mb.add_grid(nu, nv, shape, Transform3D.IDENTITY, true)
	# The layers' colours, darker further down; the earth at the top.
	for k in range(start, mb.verts.size()):
		var v := mb.uvs[k].y
		var c := LAYER_A if posmod(floori(v * strata + 0.15), 2) == 0 else LAYER_B
		c = c.lerp(EARTH, 1.0 - smoothstep(0.05, 0.1, v))
		mb.colors[k] = c.darkened(0.22 * v)
	# Stalactites all over it, more on a bigger island.
	mb.color = SPIKE
	var spikes := clampi(roundi(mean * 0.45 * detail), 4, 70)
	for s in spikes:
		var u := rng.randf()
		var v := rng.randf_range(0.18, 0.85)
		var p: Vector3 = shape.call(u, v)
		var axis := Vector3(center.x, p.y, center.y)
		p = p.lerp(axis, 0.12)
		var length := depth * rng.randf_range(0.12, 0.36) * (1.0 - v * 0.4)
		var width := length * rng.randf_range(0.14, 0.22)
		_spike(mb, p, length, width, rng)
	# The lowest point goes on into one long spike, and a few hang round it.
	var tip: Vector3 = shape.call(0.0, 1.0)
	var tip_axis := Vector3(center.x + drift.x, tip.y + depth * 0.12, center.y + drift.y)
	_spike(mb, tip_axis, depth * 0.38, depth * 0.09, rng)
	for s in 3:
		var off := Vector2.from_angle(rng.randf() * TAU) * depth * 0.07
		_spike(mb, tip_axis + Vector3(off.x, depth * 0.08, off.y), depth * rng.randf_range(0.15, 0.25), depth * 0.05, rng)
	# Roots dangle out of the earth under the grass.
	mb.color = ROOT
	var roots := clampi(roundi(mean * 0.35 * detail), 3, 48)
	for s in roots:
		var a := rng.randf() * TAU
		var p: Vector3 = shape.call(a / TAU, 0.03)
		var out := Vector3(cos(a), 0.0, sin(a))
		var length := rng.randf_range(2.0, 6.0) * clampf(mean / 30.0, 0.4, 1.6)
		var points := PackedVector3Array()
		var radii := PackedFloat32Array()
		var sway := rng.randf_range(-1.0, 1.0)
		for k in 6:
			var t := k / 5.0
			points.append(p + out * (0.3 + t * 0.8) + Vector3(-out.z, 0.0, out.x) * sway * t * t * 1.5 + Vector3.DOWN * length * t)
			radii.append(lerpf(0.22, 0.04, t) * clampf(mean / 30.0, 0.6, 1.5))
		mb.add_tube(points, radii, 4)
	mb.color = Color.WHITE


## A faceted stalactite hanging from `root`.
static func _spike(mb: MeshBuilder, root: Vector3, length: float, width: float, rng: RandomNumberGenerator) -> void:
	var lean := Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12))
	var basis := Basis(Vector3.UP.cross(Vector3.UP + lean).normalized() if lean.length() > 0.01 else Vector3.RIGHT,
		lean.length() * 0.5 if lean.length() > 0.01 else 0.0)
	var xf := Transform3D(basis.rotated(Vector3.UP, rng.randf() * TAU), root)
	var profile := PackedVector2Array([Vector2(0.0, -length), Vector2(width * 0.28, -length * 0.72),
		Vector2(width * 0.62, -length * 0.38), Vector2(width, 0.0), Vector2(width * 0.75, width * 1.6)])
	mb.add_lathe(profile, rng.randi_range(5, 7), xf, 0, 0.0, true)
