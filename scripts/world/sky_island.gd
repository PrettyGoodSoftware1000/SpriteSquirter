class_name SkyIsland
extends Ground
## A mini island floating in the sky (0.78): a grassy top over the rock of
## an island (IslandRock). Random worlds scatter some round the island;
## in the map editor they are put down with the Place mini island tool,
## any size and at any height, and trees and rocks can be planted on them.
##
## Its top is a gentle dome of grass; top_height() says how high it is at a
## point. It is a Ground (0.79): a creature that flies there (the raven)
## lands and walks on it (Game.ground_at() finds it under its feet). It is kept in a map as
## to_data(): {"pos": Vector3 (the middle of its top), "diameter", "seed"}.

const MIN_DIAMETER := 6.0
const MAX_DIAMETER := 80.0
const DEFAULT_DIAMETER := 18.0
## How much the top rises in its middle, for its size.
const DOME := 0.07

var diameter := DEFAULT_DIAMETER
var seed_value := 0
## How many ghost trees stand on it for decoration (a random world's).
var decor_trees := 0
## The editor's preview: not a ground to stand on.
var ghost := false
var _edge := FastNoiseLite.new()


## A mini island from map data (see to_data()).
static func create(data: Dictionary) -> SkyIsland:
	var s := SkyIsland.new()
	s.diameter = clampf(float(data.get("diameter", DEFAULT_DIAMETER)), MIN_DIAMETER, MAX_DIAMETER)
	s.seed_value = int(data.get("seed", 0))
	s.decor_trees = int(data.get("decor_trees", 0))
	s.position = data.get("pos", Vector3.ZERO)
	return s


func to_data() -> Dictionary:
	var out := {"pos": global_position, "diameter": diameter, "seed": seed_value}
	if decor_trees > 0:
		out["decor_trees"] = decor_trees
	return out


func _enter_tree() -> void:
	base_level = position.y
	if not ghost and not Game.sky_grounds.has(self):
		Game.sky_grounds.append(self)


func _exit_tree() -> void:
	Game.sky_grounds.erase(self)


func _ready() -> void:
	add_to_group("sky_islands")
	_edge.seed = seed_value + 5
	_edge.frequency = 0.5
	build()


## How far its top reaches from the middle in direction `angle`.
func edge_radius(angle: float) -> float:
	return diameter * 0.5 * (0.84 + 0.16 * _edge.get_noise_2d(cos(angle) * 1.5, sin(angle) * 1.5))


## The height of its top at world x/z, or -INF where it is not.
func top_height(x: float, z: float) -> float:
	var p := Vector2(x - global_position.x, z - global_position.z)
	var r := edge_radius(p.angle())
	if p.length() > r:
		return -INF
	var t := p.length() / r
	return global_position.y + diameter * DOME * (1.0 - t * t)


func get_height(x: float, z: float) -> float:
	var top := top_height(x, z)
	return top if top > -INF else global_position.y + Terrain.VOID_HEIGHT


func has_land(x: float, z: float) -> bool:
	return top_height(x, z) > -INF


## On its top, a metre in from the edge (or the middle of a very small one).
func is_inside(x: float, z: float) -> bool:
	var p := Vector2(x - global_position.x, z - global_position.z)
	return p.length() <= maxf(edge_radius(p.angle()) - 1.0, 0.5)


func raycast(origin: Vector3, dir: Vector3, _max_dist := 4000.0) -> Variant:
	return ray_hit(origin, dir)


## Where the ray from `from` along `dir` meets its top, or null.
func ray_hit(from: Vector3, dir: Vector3) -> Variant:
	if absf(dir.y) < 0.0001:
		return null
	# The dome is low: meet the plane of its rim, then step up onto the dome.
	for k in 2:
		var h := global_position.y + (diameter * DOME * 0.6 if k == 0 else 0.0)
		var d := (h - from.y) / dir.y
		if d < 0.0:
			continue
		var p := from + dir * d
		var top := top_height(p.x, p.z)
		if top > -INF:
			return Vector3(p.x, top, p.z)
	return null


## (Re)builds its meshes, as a ghost with `ghost` (the editor's preview).
func build(ghost: Material = null) -> void:
	for child in get_children():
		child.queue_free()
	var bins := 64
	var reach := PackedFloat32Array()
	var rim := PackedFloat32Array()
	for b in bins:
		reach.append(edge_radius(TAU * b / bins))
		rim.append(0.0)
	var rock := MeshBuilder.new()
	IslandRock.add(rock, Vector2.ZERO, reach, rim, diameter * 0.75, seed_value, 0.35, 1000.0, 0.8)
	var under := MeshInstance3D.new()
	under.name = "Rock"
	under.mesh = rock.commit()
	under.material_override = ghost if ghost != null else Art.nature("underside")
	add_child(under)
	# The grass: a gentle dome with a thick rounded rim.
	var turf := MeshBuilder.new()
	var dome := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		var r := edge_radius(a) * (1.0 - v)
		var t := 1.0 - v
		return Vector3(cos(a) * r, diameter * DOME * (1.0 - t * t), sin(a) * r)
	turf.add_grid(bins, 6, dome)
	var lip := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		var r := edge_radius(a) * (1.0 + 0.04 * sin(v * PI))
		return Vector3(cos(a) * r, -0.9 * v, sin(a) * r)
	turf.add_grid(bins, 3, lip, Transform3D.IDENTITY, true)
	var top := MeshInstance3D.new()
	top.name = "Grass"
	top.mesh = turf.commit()
	top.material_override = ghost if ghost != null else Art.nature("sky_turf")
	add_child(top)
	if ghost != null:
		for child in get_children():
			(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 11
	for k in decor_trees:
		var tree := FloraFactory.create_tree(rng)
		tree.is_ghost = true
		add_child(tree)
		var at := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.3) * diameter
		tree.position = Vector3(at.x, top_height(global_position.x + at.x, global_position.z + at.y) - global_position.y, at.y)


## The mini islands a random world has round its island (the decoration
## they always had, now built as mini islands).
static func random_specs(rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for k in 9:
		var a := TAU * k / 9.0 + rng.randf_range(-0.25, 0.25)
		var dist := rng.randf_range(150.0, 230.0) * Terrain.SCALE
		var size := rng.randf_range(6.0, 16.0)
		var at := Vector3(cos(a) * dist, rng.randf_range(-25.0, 30.0), sin(a) * dist)
		out.append({"pos": at, "diameter": size * 2.0, "seed": rng.randi(), "decor_trees": rng.randi_range(1, 3)})
	return out
