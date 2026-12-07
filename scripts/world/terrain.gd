class_name Terrain
extends Ground
## Editable heightmap terrain, shaped as an island floating in the sky.
##
## Heights live in one flat array of (SIZE + 1)^2 samples spaced 1 m apart and
## centred on the origin, so the world spans x/z in [-HALF, HALF]. The visible
## mesh is split into chunks, and editing only rebuilds the chunks it touches.
##
## `island` marks which samples are land. Everything else is the void: its
## height is VOID_HEIGHT and it is not drawn. Where the land ends, a short
## band of earth hangs down from the edge (0.83: it was a 10 m wall of rock),
## and the layered rock underside (IslandRock) begins just under it, as on
## a mini island.
## The land can be grown with paint_land() and whole islands put down with
## stamp_island() (map editor; a new editor map starts blank, generate_blank()).
##
## Water is a layer of its own: `water` holds the surface height of every
## sample that is under water (NO_WATER where it is dry), so lakes can sit
## at any height. After the ground is reshaped, water flows into connected
## ground lower than its surface (settle), and wherever water reaches the
## edge of the island it pours over as a waterfall.
##
## Painted layers: `bare` (worn dirt), `scorch` (burn marks), `sand` and
## `rock` (stone ground, e.g. inside craters). They and the water depth are
## kept in textures that the terrain, grass and water shaders read (see
## Art.bind_terrain).
##
## The map size is chosen per world: call Terrain.configure() before the
## terrain (and anything that reads its size) is added to the tree. A world
## comes either from a seed (generate) or from a saved map (load_map).
##
## Upper grounds (0.79): an island at another height than the first is a
## Terrain of its own over the same map square, lifted to `base_level`
## (Game.add_ground()). Its heights, water and sea level are kept relative
## to that level, so it is built exactly like the base; every query and
## brush takes and gives world heights. It has its own copies of the ground,
## grass and water materials (bound to its own textures) and collision only
## where it has land.

signal changed(center: Vector3, radius: float)

## CUT slices everything inside the brush down to the target height, with
## no fade at the edge: it leaves a sheer cliff that cannot be climbed.
enum Brush { RAISE, LOWER, FLATTEN, SMOOTH, CUT }

## Map sizes the player can choose, in metres (multiples of CHUNK).
const SIZES := [192, 384, 768]
const SIZE_NAMES := ["Small", "Medium", "Large"]
const DEFAULT_SIZE := 384
## Limits for maps grown in the editor.
const MIN_SIZE := 128
const MAX_SIZE := 1024
## Land must stay this many samples away from the edge of the map square.
const EDGE_MARGIN := 3
const CHUNK := 32
const WATER_LEVEL := 0.0
const MIN_HEIGHT := -10.0
const MAX_HEIGHT := 60.0
const VOID_HEIGHT := -60.0
const NO_WATER := -1000.0
## How far the band of earth hangs below the edge of the land (at least:
## it reaches down to the rock under it, see _skirt_floor()).
const SKIRT_DEPTH := 1.6
## How far under the edge's ground the rock underside begins (IslandRock's
## top_drop), and how far round an edge sample the band looks for the
## lowest edge near it (the rock's top follows the lowest edge there).
const ROCK_DROP := 1.0
const SKIRT_REACH := 8
## Generated beaches fade out at this height.
const BEACH_HEIGHT := 1.1
## Water deeper than this counts as water for walking and building.
const WET_DEPTH := 0.05

# Per-world size values, set by configure(). Upper case because the rest of
# the game treats them as constants once the world exists.
static var SIZE := 384
static var HALF := 192.0
static var N := 385
static var CHUNKS := 12
## Radius of a freshly generated island.
static var ISLAND_RADIUS := 174.0
## SIZE relative to the original 256 m map, for scaling placement rules.
static var SCALE := 1.5

var world_seed := 0
var heights := PackedFloat32Array()
## 0..1 burn darkness per sample, painted by fire and explosions.
var scorch := PackedFloat32Array()
## 0..1 bare ground per sample (village squares, roads, under buildings).
var bare := PackedFloat32Array()
## 0..1 sand per sample (beaches, the editor's sand brush).
var sand := PackedFloat32Array()
## 0..1 stone ground per sample (craters).
var rock := PackedFloat32Array()
## Water surface height per sample, or NO_WATER.
var water := PackedFloat32Array()
## 1 for land, 0 for the void.
var island := PackedByteArray()
## Flat areas picked for villages: {"pos": Vector2, "radius": float, "height": float}.
var village_sites: Array[Dictionary] = []
## Centre lines of the rivers, from the spring out to the island's edge.
var rivers: Array[PackedVector2Array] = []

var grass: Grass

var _chunks: Array[MeshInstance3D] = []
var _water_chunks: Array[MeshInstance3D] = []
var _dirty := {}
var _water_dirty := {}
var _collision_dirty := false
var _collision_timer := 0.0
var _shape := HeightMapShape3D.new()
var _height_tex: ImageTexture
var _scorch_tex: ImageTexture
var _bare_tex: ImageTexture
var _ground_tex: ImageTexture
## sand, rock, water depth, unused: one RGBA float pixel per sample.
var _ground_px := PackedFloat32Array()
var _height_tex_dirty := false
var _scorch_tex_dirty := false
var _bare_tex_dirty := false
var _ground_tex_dirty := false
var _settle_rect := Rect2i()
var _settle_pending := false
var _settle_timer := 0.0
var _shape_dirty := false
var _falls_dirty := false
var _extras_timer := 0.0
var _edge_noise := FastNoiseLite.new()
var _underside: MeshInstance3D
var _falls: Node3D
## True for an upper ground (see the class notes); set before it is added.
var upper := false
## An upper ground's route finder (Game.path_grid()).
var paths: PathGrid
var _mat_terrain: ShaderMaterial
var _mat_water: ShaderMaterial
var _mat_grass: ShaderMaterial
var _body: StaticBody3D
var _chunk_shapes: Array[CollisionShape3D] = []


func _ready() -> void:
	position.y = base_level
	if upper:
		_mat_terrain = Art.ground_copy("terrain", self)
		_mat_water = Art.ground_copy("water", self)
		_mat_grass = Art.ground_copy("grass", self)
		for m in [_mat_terrain, _mat_water]:
			m.set_shader_parameter("base_level", base_level)
	else:
		_mat_terrain = Art.terrain()
		_mat_water = Art.water()
		_mat_grass = Art.grass()
	for cz in CHUNKS:
		for cx in CHUNKS:
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			add_child(mi)
			_chunks.append(mi)
			var wi := MeshInstance3D.new()
			wi.name = "Water_%d_%d" % [cx, cz]
			wi.material_override = _mat_water
			wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(wi)
			_water_chunks.append(wi)
	grass = Grass.new()
	grass.material = _mat_grass
	add_child(grass)
	_body = StaticBody3D.new()
	_body.name = "Collision"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	if upper:
		# Collision only where there is land (per chunk, see _build_chunk()):
		# a heightmap would put a floor under the island.
		for idx in CHUNKS * CHUNKS:
			var ccs := CollisionShape3D.new()
			ccs.disabled = true
			_body.add_child(ccs)
			_chunk_shapes.append(ccs)
	else:
		var cs := CollisionShape3D.new()
		cs.shape = _shape
		_body.add_child(cs)


func _exit_tree() -> void:
	if upper:
		Art.forget_ground_copies(self)


func _process(delta: float) -> void:
	if _settle_pending:
		_settle_timer -= delta
		if _settle_timer <= 0.0:
			_settle_pending = false
			_settle(_settle_rect)
	if not _dirty.is_empty():
		_rebuild_dirty_chunks()
	if not _water_dirty.is_empty():
		for key in _water_dirty.keys():
			var idx: int = key
			_build_water_chunk(idx % CHUNKS, floori(idx / float(CHUNKS)))
		_water_dirty.clear()
	if _collision_dirty:
		_collision_timer -= delta
		if _collision_timer <= 0.0:
			_collision_timer = 0.2
			_collision_dirty = false
			if not upper:
				_shape.map_data = heights
	if _height_tex_dirty:
		_height_tex_dirty = false
		_height_tex.update(_to_image(heights))
	if _scorch_tex_dirty:
		_scorch_tex_dirty = false
		_scorch_tex.update(_to_image(scorch))
	if _bare_tex_dirty:
		_bare_tex_dirty = false
		_bare_tex.update(_to_image(bare))
	if _ground_tex_dirty:
		_ground_tex_dirty = false
		_ground_tex.update(_ground_image())
	if _shape_dirty or _falls_dirty:
		_extras_timer -= delta
		if _extras_timer <= 0.0:
			if _shape_dirty:
				_shape_dirty = false
				_build_underside()
			if _falls_dirty:
				_falls_dirty = false
				_build_falls()


# --- Generation -------------------------------------------------------------

## Sets the size of the next world. Must run before the terrain is added.
static func configure(size: int) -> void:
	if not valid_size(size):
		size = DEFAULT_SIZE
	SIZE = size
	HALF = size * 0.5
	N = size + 1
	CHUNKS = floori(size / float(CHUNK))
	SCALE = size / 256.0
	ISLAND_RADIUS = 116.0 * SCALE


static func valid_size(size: int) -> bool:
	return size % CHUNK == 0 and size >= MIN_SIZE and size <= MAX_SIZE


## Builds a world from a seed. Without villages (the map editor) no village
## sites are picked, so the land is left as nature made it.
func generate(seed_value: int, with_villages := true) -> void:
	world_seed = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed

	var base := FastNoiseLite.new()
	base.seed = world_seed
	base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	base.frequency = 0.012
	base.fractal_type = FastNoiseLite.FRACTAL_FBM
	base.fractal_octaves = 5

	var mask := FastNoiseLite.new()
	mask.seed = world_seed + 17
	mask.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mask.frequency = 0.007
	mask.fractal_octaves = 2

	_edge_noise.seed = world_seed + 3
	_edge_noise.frequency = 0.55

	heights.resize(N * N)
	scorch.resize(N * N)
	scorch.fill(0.0)
	bare.resize(N * N)
	bare.fill(0.0)
	for j in N:
		for i in N:
			heights[j * N + i] = _natural_height(i - HALF, j - HALF, base, mask)

	_carve_rivers(rng)
	village_sites.clear()
	if with_villages:
		_pick_village_sites(rng)
		_flatten_village_sites()
		_paint_village_ground(world_seed)
	_cut_out_island()
	_init_layers()
	_finish()


## No land at all: the sky (a new map in the editor, 0.78, before the first
## island is put down with the Place island tool).
func generate_blank() -> void:
	world_seed = 0
	_edge_noise.seed = 3
	_edge_noise.frequency = 0.55
	heights.resize(N * N)
	heights.fill(VOID_HEIGHT)
	scorch.resize(N * N)
	scorch.fill(0.0)
	bare.resize(N * N)
	bare.fill(0.0)
	island.resize(N * N)
	island.fill(0)
	rivers.clear()
	village_sites.clear()
	_init_layers()
	_finish()


## The map editor's Place island tool (0.78): an island like a random
## world's (but without rivers), `radius` across from `center` with the same
## ragged edge, grown out of the sky. With `hills` its ground rolls into
## hills as a random island's does; without, it is a low, almost flat
## meadow. Land already there stays as it is. Returns true if it reached
## the edge of the map square (and stops short of it there).
func stamp_island(center: Vector2, radius: float, hills: bool, seed_value: int) -> bool:
	var base := FastNoiseLite.new()
	base.seed = seed_value
	base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	base.frequency = 0.012
	base.fractal_type = FastNoiseLite.FRACTAL_FBM
	base.fractal_octaves = 5
	var mask := FastNoiseLite.new()
	mask.seed = seed_value + 17
	mask.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mask.frequency = 0.007
	mask.fractal_octaves = 2
	var edge := FastNoiseLite.new()
	edge.seed = seed_value + 3
	edge.frequency = 0.55
	var c3 := Vector3(center.x, 0.0, center.y)
	var r := _rect(c3, radius + 1.0)
	var hit_edge := false
	var grew := false
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var p := Vector2(i - HALF, j - HALF) - center
			var a := p.angle()
			if p.length() >= radius * (0.86 + 0.14 * edge.get_noise_2d(cos(a), sin(a))):
				continue
			if i < EDGE_MARGIN or j < EDGE_MARGIN or i > SIZE - EDGE_MARGIN or j > SIZE - EDGE_MARGIN:
				hit_edge = true
				continue
			var k := j * N + i
			if island[k] == 1:
				continue
			var h := 2.4 + 0.8 * base.get_noise_2d(p.x, p.y)
			if hills:
				h = _natural_height(p.x, p.y, base, mask, radius)
			island[k] = 1
			heights[k] = h
			water[k] = WATER_LEVEL if h < WATER_LEVEL - 0.02 else NO_WATER
			sand[k] = 1.0 - smoothstep(0.35, BEACH_HEIGHT, h)
			rock[k] = 0.0
			bare[k] = 0.0
			grew = true
	if grew:
		_shape_dirty = true
		_falls_dirty = true
		_extras_timer = 0.05
		_bare_tex_dirty = true
		_mark_water_dirty(r)
		_heights_changed(r, c3, radius)
	return hit_edge


## Flat dry ground at `height` over the whole map square, with no water,
## rivers or village sites (the test environment's floor).
func generate_flat(height := 0.0) -> void:
	world_seed = 0
	_edge_noise.seed = 3
	_edge_noise.frequency = 0.55
	heights.resize(N * N)
	heights.fill(height)
	scorch.resize(N * N)
	scorch.fill(0.0)
	bare.resize(N * N)
	bare.fill(0.0)
	island.resize(N * N)
	for j in N:
		for i in N:
			var inside := i >= EDGE_MARGIN and j >= EDGE_MARGIN and i <= SIZE - EDGE_MARGIN and j <= SIZE - EDGE_MARGIN
			island[j * N + i] = 1 if inside else 0
	rivers.clear()
	village_sites.clear()
	_init_layers()
	_finish()


## Restores a world saved by export_map() (see MapData). Version 1 maps
## had no land, water or paint layers, so those are rebuilt from heights.
func load_map(data: Dictionary) -> void:
	world_seed = data.get("seed", 0)
	_edge_noise.seed = world_seed + 3
	_edge_noise.frequency = 0.55
	heights = (data.heights as PackedFloat32Array).duplicate()
	bare = (data.bare as PackedFloat32Array).duplicate()
	scorch.resize(N * N)
	scorch.fill(0.0)
	rivers.clear()
	for path in data.rivers:
		rivers.append(path)
	village_sites.clear()
	if data.has("island"):
		island = (data.island as PackedByteArray).duplicate()
		water = (data.water as PackedFloat32Array).duplicate()
		sand = (data.sand as PackedFloat32Array).duplicate()
		rock = (data.rock as PackedFloat32Array).duplicate()
	else:
		island.resize(N * N)
		for k in N * N:
			island[k] = 1 if heights[k] > VOID_HEIGHT + 1.0 else 0
		_init_layers()
	_finish()


## The parts of the terrain a map file needs to rebuild it.
func export_map() -> Dictionary:
	return {"seed": world_seed, "size": SIZE, "base_level": base_level, "heights": heights.duplicate(), "bare": bare.duplicate(),
		"rivers": rivers.duplicate(), "island": island.duplicate(), "water": water.duplicate(),
		"sand": sand.duplicate(), "rock": rock.duplicate()}


## Puts back land, water and paint saved by export_map() on this same map
## square (the map editor's undo), and rebuilds everything that shows them.
func restore_layers(data: Dictionary) -> void:
	heights = (data.heights as PackedFloat32Array).duplicate()
	bare = (data.bare as PackedFloat32Array).duplicate()
	island = (data.island as PackedByteArray).duplicate()
	water = (data.water as PackedFloat32Array).duplicate()
	sand = (data.sand as PackedFloat32Array).duplicate()
	rock = (data.rock as PackedFloat32Array).duplicate()
	rivers.clear()
	for path in data.rivers:
		rivers.append(path)
	_settle_pending = false
	_shape_dirty = false
	_falls_dirty = false
	_dirty.clear()
	_water_dirty.clear()
	_finish()
	_collision_dirty = true
	changed.emit(Vector3.ZERO, float(SIZE))


## Water in every hollow below sea level, and beaches on low ground.
func _init_layers() -> void:
	water.resize(N * N)
	sand.resize(N * N)
	rock.resize(N * N)
	rock.fill(0.0)
	for k in N * N:
		var h := heights[k]
		if island[k] == 1:
			water[k] = WATER_LEVEL if h < WATER_LEVEL - 0.02 else NO_WATER
			sand[k] = 1.0 - smoothstep(0.35, BEACH_HEIGHT, h)
		else:
			water[k] = NO_WATER
			sand[k] = 0.0


func _finish() -> void:
	_land_runs.clear()
	_ground_px.resize(N * N * 4)
	_refresh_ground(0, 0, SIZE, SIZE)
	_height_tex = ImageTexture.create_from_image(_to_image(heights))
	_scorch_tex = ImageTexture.create_from_image(_to_image(scorch))
	_bare_tex = ImageTexture.create_from_image(_to_image(bare))
	_ground_tex = ImageTexture.create_from_image(_ground_image())
	_ground_tex_dirty = false
	if upper:
		for m in [_mat_terrain, _mat_water, _mat_grass]:
			Art.apply_terrain_textures(m, [_height_tex, _scorch_tex, _bare_tex, _ground_tex], N)
	else:
		Art.bind_terrain(_height_tex, _scorch_tex, _bare_tex, _ground_tex, N)
		_shape.map_width = N
		_shape.map_depth = N
		_shape.map_data = heights
	for idx in _chunks.size():
		_dirty[idx] = true
	_rebuild_dirty_chunks()
	for idx in _chunks.size():
		_build_water_chunk(idx % CHUNKS, floori(idx / float(CHUNKS)))
	_water_dirty.clear()
	_build_underside()
	_build_falls()


## Distance from the centre to a generated island's edge in the given direction.
func edge_radius(angle: float) -> float:
	return ISLAND_RADIUS * (0.86 + 0.14 * _edge_noise.get_noise_2d(cos(angle), sin(angle)))


func _carve_rivers(rng: RandomNumberGenerator) -> void:
	rivers.clear()
	var spring := Vector2(rng.randf_range(-18.0, 18.0), rng.randf_range(-18.0, 18.0))
	var first := rng.randf() * TAU
	for angle in [first, first + PI + rng.randf_range(-0.7, 0.7)]:
		var dir := Vector2(cos(angle), sin(angle))
		var side := Vector2(-dir.y, dir.x)
		var length := edge_radius(angle) + 6.0 - spring.dot(dir)
		var phase := rng.randf() * TAU
		var path := PackedVector2Array()
		var steps := roundi(90 * maxf(SCALE, 1.0))
		for k in steps:
			var t := k / float(steps - 1)
			path.append(spring + dir * length * t + side * sin(t * 7.5 + phase) * 13.0 * sin(t * PI))
		rivers.append(path)
		for p in path:
			_stamp_river(p, 2.6, 8.5)
	# A pond where the rivers rise.
	_stamp_river(spring, 7.0, 14.0)


func _stamp_river(p: Vector2, bed: float, bank: float) -> void:
	var i0 := clampi(floori(p.x + HALF - bank), 0, SIZE)
	var i1 := clampi(ceili(p.x + HALF + bank), 0, SIZE)
	var j0 := clampi(floori(p.y + HALF - bank), 0, SIZE)
	var j1 := clampi(ceili(p.y + HALF + bank), 0, SIZE)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var d := Vector2(i - HALF, j - HALF).distance_to(p)
			if d < bank:
				var k := j * N + i
				heights[k] = minf(heights[k], lerpf(-1.5, maxf(heights[k], 1.2), smoothstep(bed, bank, d)))


func _river_distance(p: Vector2) -> float:
	var best := 1000.0
	for path in rivers:
		for q in path:
			best = minf(best, p.distance_to(q))
	return best


## Drops everything outside the generated island's outline into the void.
func _cut_out_island() -> void:
	island.resize(N * N)
	var limit := HALF - EDGE_MARGIN
	for j in N:
		for i in N:
			var p := Vector2(i - HALF, j - HALF)
			var inside := p.length() < edge_radius(p.angle()) and absf(p.x) < limit and absf(p.y) < limit
			island[j * N + i] = 1 if inside else 0
			if not inside:
				heights[j * N + i] = VOID_HEIGHT


## (`radius`: how far the island reaches, for levelling out its rim.)
func _natural_height(x: float, z: float, base: FastNoiseLite, mask: FastNoiseLite, radius := -1.0) -> float:
	var n := base.get_noise_2d(x, z)
	# The mask decides where the land is hilly and where it stays flat.
	var hilliness := smoothstep(0.45, 0.72, (mask.get_noise_2d(x, z) + 1.0) * 0.5)
	var plains := 1.8 + n * 4.0
	var hills := 5.0 + pow((n + 1.0) * 0.5, 1.5) * 36.0
	var h := lerpf(plains, hills, hilliness)
	# Level the land out towards the rim so the edge of the island is walkable.
	var edge := Vector2(x, z).length() / (radius if radius > 0.0 else ISLAND_RADIUS)
	return lerpf(h, 2.4 + n * 1.5, smoothstep(0.62, 0.95, edge))


func _pick_village_sites(rng: RandomNumberGenerator) -> void:
	village_sites.clear()
	var wanted := clampi(roundi(rng.randi_range(4, 5) * SCALE), 2, 8)
	var reach := 74.0 * SCALE
	# Try strict rules first, then relax them if the map is very hilly.
	for max_relief in [5.0, 9.0, 16.0, 1000.0]:
		var attempts := 0
		while village_sites.size() < wanted and attempts < 400:
			attempts += 1
			var p := Vector2(rng.randf_range(-reach, reach), rng.randf_range(-reach, reach))
			var too_close := p.length() > reach - 2.0
			var r := rng.randf_range(15.0, 21.0)
			if _river_distance(p) < r + 5.0:
				continue
			for s in village_sites:
				if p.distance_to(s.pos) < 58.0 * minf(SCALE, 1.0):
					too_close = true
					break
			if too_close:
				continue
			var h := _local_height(p.x, p.y)
			if h < 1.0 or h > 14.0 or _relief(p, r) > max_relief:
				continue
			village_sites.append({"pos": p, "radius": r, "height": h})
		if village_sites.size() >= wanted:
			break


func _relief(center: Vector2, radius: float) -> float:
	var lo := _local_height(center.x, center.y)
	var hi := lo
	for k in 12:
		var a := TAU * k / 12.0
		var h := _local_height(center.x + cos(a) * radius, center.y + sin(a) * radius)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo


func _flatten_village_sites() -> void:
	for s in village_sites:
		var c: Vector2 = s.pos
		var r: float = s.radius
		var target: float = s.height
		var reach := r + 14.0
		var i0 := clampi(floori(c.x + HALF - reach), 0, SIZE)
		var i1 := clampi(ceili(c.x + HALF + reach), 0, SIZE)
		var j0 := clampi(floori(c.y + HALF - reach), 0, SIZE)
		var j1 := clampi(ceili(c.y + HALF + reach), 0, SIZE)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var d := Vector2(i - HALF, j - HALF).distance_to(c)
				if d >= reach:
					continue
				var t := 1.0 - smoothstep(r, reach, d)
				var k := j * N + i
				heights[k] = lerpf(heights[k], target, t)


## Marks worn dirt in the village squares and along roads between villages.
## Only the samples near a village or road are visited, so big maps stay fast.
func _paint_village_ground(seed_value: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 5
	noise.frequency = 0.09
	for s in village_sites:
		var c: Vector2 = s.pos
		var r: float = s.radius
		_paint_area(c - Vector2(r, r), c + Vector2(r, r), func(p: Vector2, wobble: float) -> float:
			var d := p.distance_to(c)
			return (1.0 - smoothstep(r * 0.25, r * 0.8, d)) * (0.55 + 0.5 * wobble) if d < r else 0.0, noise)
	# Each village gets a road to the nearest village placed before it.
	for k in range(1, village_sites.size()):
		var from: Vector2 = village_sites[k].pos
		var best: Vector2 = village_sites[0].pos
		for m in k:
			var other: Vector2 = village_sites[m].pos
			if from.distance_to(other) < from.distance_to(best):
				best = other
		var lo := Vector2(minf(from.x, best.x), minf(from.y, best.y)) - Vector2(4, 4)
		var hi := Vector2(maxf(from.x, best.x), maxf(from.y, best.y)) + Vector2(4, 4)
		_paint_area(lo, hi, func(p: Vector2, wobble: float) -> float:
			var d := _segment_distance(p, from, best) + wobble * 2.5
			return (1.0 - smoothstep(0.8, 2.6, d)) * 0.75 if d < 3.0 else 0.0, noise)


func _paint_area(lo: Vector2, hi: Vector2, value: Callable, noise: FastNoiseLite) -> void:
	var i0 := clampi(floori(lo.x + HALF), 0, SIZE)
	var i1 := clampi(ceili(hi.x + HALF), 0, SIZE)
	var j0 := clampi(floori(lo.y + HALF), 0, SIZE)
	var j1 := clampi(ceili(hi.y + HALF), 0, SIZE)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var p := Vector2(i - HALF, j - HALF)
			var v: float = value.call(p, noise.get_noise_2d(p.x, p.y))
			var k := j * N + i
			bare[k] = clampf(maxf(bare[k], v), 0.0, 1.0)


func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _to_image(data: PackedFloat32Array) -> Image:
	return Image.create_from_data(N, N, false, Image.FORMAT_RF, data.to_byte_array())


func _ground_image() -> Image:
	return Image.create_from_data(N, N, false, Image.FORMAT_RGBAF, _ground_px.to_byte_array())


## Copies sand, rock and water depth into the ground texture data.
func _refresh_ground(i0: int, j0: int, i1: int, j1: int) -> void:
	i0 = clampi(i0, 0, SIZE)
	i1 = clampi(i1, 0, SIZE)
	j0 = clampi(j0, 0, SIZE)
	j1 = clampi(j1, 0, SIZE)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := j * N + i
			var w := water[k]
			_ground_px[k * 4] = sand[k]
			_ground_px[k * 4 + 1] = rock[k]
			_ground_px[k * 4 + 2] = maxf(w - heights[k], 0.0) if w != NO_WATER else 0.0
	_ground_tex_dirty = true


# --- Queries ----------------------------------------------------------------

## Height of the ground at world x/z, matching the rendered triangles.
func get_height(x: float, z: float) -> float:
	return _local_height(x, z) + base_level


## Height above this ground's own level (base_level).
func _local_height(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0.0, SIZE - 0.001)
	var fz := clampf(z + HALF, 0.0, SIZE - 0.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := heights[j * N + i]
	var h10 := heights[j * N + i + 1]
	var h01 := heights[(j + 1) * N + i]
	var h11 := heights[(j + 1) * N + i + 1]
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


## (get_normal() and is_steep() are Ground's: a grey rock slope is steeper,
## rise for every metre across, than Balance "cliff_grade". Nobody walks
## over these but the squirrel: Villager._is_cliff(), Creature._steep_towards(),
## PathGrid.)

## True if the point is on the island, at least 2 m from the edge.
func is_inside(x: float, z: float) -> bool:
	return _land(x, z) and _land(x + 2.0, z) and _land(x - 2.0, z) and _land(x, z + 2.0) and _land(x, z - 2.0)


func has_land(x: float, z: float) -> bool:
	return _land(x, z)


## Which island of this ground x/z is on (0.85): land joined to land, side
## by side, is one island. -1 off the land (a point within 3 m of land
## counts as on it). Two islands joined by a bridge are still two.
func island_at(x: float, z: float) -> int:
	if _land_runs.is_empty():
		_find_islands()
	var ci := clampi(roundi(x + HALF), 0, SIZE)
	var cj := clampi(roundi(z + HALF), 0, SIZE)
	for r in 4:
		for dj in range(-r, r + 1):
			for di in range(-r, r + 1):
				if maxi(absi(di), absi(dj)) != r:
					continue
				var found := _island_cell(ci + di, cj + dj)
				if found >= 0:
					return found
	return -1


## Each row's stretches of land, as [first, last, island] (0.85).
var _land_runs: Array[PackedInt32Array] = []


func _island_cell(i: int, j: int) -> int:
	if i < 0 or j < 0 or i > SIZE or j > SIZE:
		return -1
	var runs := _land_runs[j]
	for k in range(0, runs.size(), 3):
		if i >= runs[k] and i <= runs[k + 1]:
			return runs[k + 2]
	return -1


## Works out the islands: the stretches of land along each row, joined to
## those they touch in the row before (union-find over the stretches).
func _find_islands() -> void:
	var parent := PackedInt32Array()
	var rows: Array[PackedInt32Array] = []
	for j in N:
		var row := PackedInt32Array()
		var start := j * N
		var i := 0
		while i < N:
			var s := island.find(1, start + i)
			if s < 0 or s >= start + N:
				break
			var e := island.find(0, s)
			if e < 0 or e > start + N:
				e = start + N
			var id := parent.size()
			parent.append(id)
			row.append(s - start)
			row.append(e - 1 - start)
			row.append(id)
			i = e - start
		if j > 0:
			var before := rows[j - 1]
			for a in range(0, row.size(), 3):
				for b in range(0, before.size(), 3):
					if before[b + 1] >= row[a] and before[b] <= row[a + 1]:
						var ra := _root(parent, row[a + 2])
						var rb := _root(parent, before[b + 2])
						if ra != rb:
							parent[ra] = rb
		rows.append(row)
	for r in rows.size():
		var row := rows[r]
		for k in range(0, row.size(), 3):
			row[k + 2] = _root(parent, row[k + 2])
		rows[r] = row
	_land_runs = rows


static func _root(parent: PackedInt32Array, k: int) -> int:
	while parent[k] != k:
		parent[k] = parent[parent[k]]
		k = parent[k]
	return k


func _land(x: float, z: float) -> bool:
	var i := roundi(x + HALF)
	var j := roundi(z + HALF)
	if i < 0 or j < 0 or i > SIZE or j > SIZE:
		return false
	return island[j * N + i] == 1


## The water surface height at x/z, or NO_WATER.
func water_level_at(x: float, z: float) -> float:
	var i := clampi(roundi(x + HALF), 0, SIZE)
	var j := clampi(roundi(z + HALF), 0, SIZE)
	var level := water[j * N + i]
	return level if level == NO_WATER else level + base_level


## (water_depth(), is_dry(), surface_height() and average_height() are
## Ground's.)

## Marches a ray against the heightmap. Returns the hit point on the land
## (coming down onto it from above; the void and the underside of the land
## are passed through), or null.
func raycast(origin: Vector3, dir: Vector3, max_dist := 4000.0) -> Variant:
	var o := origin - Vector3(0.0, base_level, 0.0)
	var t := 0.0
	var prev_t := 0.0
	var above := false
	while t < max_dist:
		var p := o + dir * t
		var step := 2.0
		if absf(p.x) <= HALF and absf(p.z) <= HALF:
			var gap := p.y - _local_height(p.x, p.z)
			if gap <= 0.0:
				if above:
					var a := prev_t
					var b := t
					for k in 14:
						var m := (a + b) * 0.5
						var q := o + dir * m
						if q.y <= _local_height(q.x, q.z):
							b = m
						else:
							a = m
					var hit := o + dir * b
					# (Between land and the void the heights slope steeply down:
					# that slope is not ground.)
					if _local_height(hit.x, hit.z) > VOID_HEIGHT + 40.0:
						return hit + Vector3(0.0, base_level, 0.0)
				above = false
			else:
				above = true
				step = clampf(gap * 0.4, 0.25, 6.0)
		else:
			above = true
		prev_t = t
		t += step
	return null


# --- Editing ----------------------------------------------------------------

## Changes the terrain around `center`. `hardness` is the fraction of the
## radius that gets the full effect before it fades out.
func apply_brush(center: Vector3, radius: float, mode: Brush, amount: float, target_height := 0.0, hardness := 0.4) -> void:
	var r := _rect(center, radius)
	var source := PackedFloat32Array()
	if mode == Brush.SMOOTH:
		source = heights.duplicate()
	var touched_edge := false
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var d := Vector2(i - HALF - center.x, j - HALF - center.z).length()
			var k := j * N + i
			if d > radius or island[k] == 0:
				continue
			if not touched_edge and _on_edge(i, j):
				touched_edge = true
			var w := 1.0 - smoothstep(radius * hardness, radius, d)
			var h := heights[k]
			match mode:
				Brush.RAISE:
					h += amount * w
				Brush.LOWER:
					h -= amount * w
				Brush.FLATTEN:
					h = lerpf(h, target_height - base_level, clampf(amount * w, 0.0, 1.0))
				Brush.CUT:
					h = minf(h, target_height - base_level)
				Brush.SMOOTH:
					var avg := (_land_sample(source, i - 1, j, h) + _land_sample(source, i + 1, j, h)
						+ _land_sample(source, i, j - 1, h) + _land_sample(source, i, j + 1, h) + h) / 5.0
					h = lerpf(h, avg, clampf(amount * w, 0.0, 1.0))
			heights[k] = clampf(h, MIN_HEIGHT, MAX_HEIGHT)
	if touched_edge:
		# The underside hangs from the edge, so it follows the new edge heights.
		_shape_dirty = true
		_extras_timer = 0.4
	_heights_changed(r, center, radius)


func _on_edge(i: int, j: int) -> bool:
	return not (_in(i + 1, j) and _in(i - 1, j) and _in(i, j + 1) and _in(i, j - 1))


## One frame of a sculpt tool held down at `pos` (dev menu and map editor).
func sculpt(mode: Brush, pos: Vector3, radius: float, delta: float, flatten_height: float) -> void:
	match mode:
		Brush.RAISE, Brush.LOWER:
			apply_brush(pos, radius, mode, 8.0 * delta)
		Brush.FLATTEN:
			apply_brush(pos, radius, mode, 6.0 * delta, flatten_height)
		Brush.SMOOTH:
			apply_brush(pos, radius, mode, 6.0 * delta)


## Darkens the ground (burn marks) and burns the grass away.
func add_scorch(center: Vector3, radius: float, amount: float) -> void:
	_paint(scorch, center, radius, amount)
	_scorch_tex_dirty = true


## Wears the grass away to bare dirt (around buildings, on paths).
func add_bare(center: Vector3, radius: float, amount: float) -> void:
	_paint(bare, center, radius, amount)
	_bare_tex_dirty = true


## Turns the ground to bare stone (craters).
func add_rock(center: Vector3, radius: float, amount: float) -> void:
	_paint(rock, center, radius, amount)
	var r := _rect(center, radius)
	_refresh_ground(r.position.x, r.position.y, r.end.x, r.end.y)


## Editor brush: sand. Also clears painted stone.
func paint_sand(center: Vector3, radius: float, amount: float) -> void:
	_paint(sand, center, radius, amount)
	_paint(rock, center, radius, -amount)
	var r := _rect(center, radius)
	_refresh_ground(r.position.x, r.position.y, r.end.x, r.end.y)


## Editor brush: grass. Clears sand, stone, dirt and burn marks, and fills
## in water so the ground there becomes a grassy bank.
func paint_grass(center: Vector3, radius: float, amount: float) -> void:
	for data in [sand, rock, bare, scorch]:
		_paint(data, center, radius, -amount)
	_bare_tex_dirty = true
	_scorch_tex_dirty = true
	var r := _rect(center, radius)
	var filled := false
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var k := j * N + i
			if water[k] == NO_WATER or Vector2(i - HALF - center.x, j - HALF - center.z).length() > radius * 0.8:
				continue
			heights[k] = maxf(heights[k], water[k] + 0.15)
			water[k] = NO_WATER
			filled = true
	if filled:
		_mark_water_dirty(r)
		_falls_dirty = true
		_heights_changed(r, center, radius)
	_refresh_ground(r.position.x, r.position.y, r.end.x, r.end.y)


## Editor brush: water with its surface at `level`. The ground inside the
## brush is flattened into a shallow basin, and a bank just above the
## surface is raised round it where the land is lower, so the water stays
## put: a flat pond, even up on a hill, with slopes down from its bank.
func paint_water(center: Vector3, radius: float, level: float) -> void:
	level -= base_level
	var bank := radius + 2.5
	var r := _rect(center, bank)
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var k := j * N + i
			if island[k] == 0:
				continue
			var d := Vector2(i - HALF - center.x, j - HALF - center.z).length()
			if d < radius:
				heights[k] = level - 0.6
				water[k] = maxf(water[k], level)
			elif d < bank and water[k] == NO_WATER:
				heights[k] = maxf(heights[k], level + 0.15)
	_mark_water_dirty(r)
	_heights_changed(r, center, bank)


## Editor brush: grows the island. New land is raised to `height`.
## Returns true if the brush reached the edge of the map square (the land
## stops EDGE_MARGIN samples short of it).
func paint_land(center: Vector3, radius: float, height: float) -> bool:
	height -= base_level
	var r := _rect(center, radius)
	var hit_edge := false
	var grew := false
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			if Vector2(i - HALF - center.x, j - HALF - center.z).length() > radius:
				continue
			if i < EDGE_MARGIN or j < EDGE_MARGIN or i > SIZE - EDGE_MARGIN or j > SIZE - EDGE_MARGIN:
				hit_edge = true
				continue
			var k := j * N + i
			if island[k] == 1:
				continue
			island[k] = 1
			heights[k] = height
			water[k] = NO_WATER
			sand[k] = 0.0
			rock[k] = 0.0
			grew = true
	if grew:
		_shape_dirty = true
		_falls_dirty = true
		_extras_timer = 0.4
		_heights_changed(r, center, radius)
	return hit_edge


func _rect(center: Vector3, radius: float) -> Rect2i:
	var i0 := clampi(floori(center.x + HALF - radius), 0, SIZE)
	var i1 := clampi(ceili(center.x + HALF + radius), 0, SIZE)
	var j0 := clampi(floori(center.z + HALF - radius), 0, SIZE)
	var j1 := clampi(ceili(center.z + HALF + radius), 0, SIZE)
	return Rect2i(i0, j0, i1 - i0, j1 - j0)


## Everything that follows a change of ground height inside `r`.
func _heights_changed(r: Rect2i, center: Vector3, radius: float) -> void:
	_mark_dirty(r.position.x, r.position.y, r.end.x, r.end.y)
	_collision_dirty = true
	_height_tex_dirty = true
	_refresh_ground(r.position.x, r.position.y, r.end.x, r.end.y)
	_queue_settle(r)
	_land_runs.clear()
	changed.emit(center, radius)


func _paint(data: PackedFloat32Array, center: Vector3, radius: float, amount: float) -> void:
	var r := _rect(center, radius)
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var d := Vector2(i - HALF - center.x, j - HALF - center.z).length()
			if d > radius:
				continue
			var k := j * N + i
			var w := 1.0 - smoothstep(radius * 0.3, radius, d)
			data[k] = clampf(data[k] + amount * w, 0.0, 1.0)


## A neighbour's height for smoothing; the void counts as level ground.
func _land_sample(source: PackedFloat32Array, i: int, j: int, fallback: float) -> float:
	var k := clampi(j, 0, SIZE) * N + clampi(i, 0, SIZE)
	return source[k] if island[k] == 1 else fallback


func _mark_dirty(i0: int, j0: int, i1: int, j1: int) -> void:
	# Normals and the bands of earth round the edge use neighbouring
	# samples, so widen the range.
	var w := SKIRT_REACH + 2
	var cx0 := clampi(floori((i0 - w) / float(CHUNK)), 0, CHUNKS - 1)
	var cx1 := clampi(floori((i1 + w) / float(CHUNK)), 0, CHUNKS - 1)
	var cz0 := clampi(floori((j0 - w) / float(CHUNK)), 0, CHUNKS - 1)
	var cz1 := clampi(floori((j1 + w) / float(CHUNK)), 0, CHUNKS - 1)
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			_dirty[cz * CHUNKS + cx] = true


func _mark_water_dirty(r: Rect2i) -> void:
	var cx0 := clampi(floori((r.position.x - 1) / float(CHUNK)), 0, CHUNKS - 1)
	var cx1 := clampi(floori((r.end.x + 1) / float(CHUNK)), 0, CHUNKS - 1)
	var cz0 := clampi(floori((r.position.y - 1) / float(CHUNK)), 0, CHUNKS - 1)
	var cz1 := clampi(floori((r.end.y + 1) / float(CHUNK)), 0, CHUNKS - 1)
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			_water_dirty[cz * CHUNKS + cx] = true


# --- Water flow -----------------------------------------------------------------

func _queue_settle(r: Rect2i) -> void:
	_settle_rect = _settle_rect.merge(r) if _settle_pending else r
	if not _settle_pending:
		_settle_pending = true
		_settle_timer = 0.12


## Lets the water find its level after the ground changed inside `r`:
## ground raised above the surface dries out, and water spreads into every
## connected sample whose ground is below its surface. Water that reaches
## the edge of the island pours off it as a waterfall.
func _settle(r: Rect2i) -> void:
	r = r.grow(1).intersection(Rect2i(0, 0, SIZE, SIZE))
	var changed_rect := Rect2i()
	var any := false
	var queue := PackedInt32Array()
	for j in range(r.position.y, r.end.y + 1):
		for i in range(r.position.x, r.end.x + 1):
			var k := j * N + i
			if water[k] == NO_WATER:
				continue
			if heights[k] >= water[k] - 0.02 or island[k] == 0:
				water[k] = NO_WATER
				changed_rect = changed_rect.merge(Rect2i(i, j, 0, 0)) if any else Rect2i(i, j, 0, 0)
				any = true
			else:
				queue.append(k)
	var head := 0
	var limit := 400000
	while head < queue.size() and head < limit:
		var k := queue[head]
		head += 1
		var level := water[k]
		var i := k % N
		var j := k / N
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var ni := i + step.x
			var nj := j + step.y
			if ni < 0 or nj < 0 or ni > SIZE or nj > SIZE:
				continue
			var nk := nj * N + ni
			if island[nk] == 0 or heights[nk] >= level - 0.02:
				continue
			if water[nk] != NO_WATER and water[nk] >= level - 0.02:
				continue
			water[nk] = level
			queue.append(nk)
			changed_rect = changed_rect.merge(Rect2i(ni, nj, 0, 0)) if any else Rect2i(ni, nj, 0, 0)
			any = true
	if any:
		_mark_water_dirty(changed_rect)
		_refresh_ground(changed_rect.position.x, changed_rect.position.y, changed_rect.end.x, changed_rect.end.y)
		_falls_dirty = true
		if not _shape_dirty:
			_extras_timer = 0.3


# --- Mesh building ----------------------------------------------------------

func _rebuild_dirty_chunks() -> void:
	for key in _dirty.keys():
		var idx: int = key
		_build_chunk(idx % CHUNKS, floori(idx / float(CHUNKS)))
	_dirty.clear()


## True if any sample a triangle of chunk (cx, cz) could use is land.
func _chunk_has_land(cx: int, cz: int) -> bool:
	var i0 := cx * CHUNK
	var i1 := mini(i0 + CHUNK, SIZE)
	for j in range(cz * CHUNK, mini(cz * CHUNK + CHUNK, SIZE) + 1):
		var at := island.find(1, j * N + i0)
		if at >= 0 and at <= j * N + i1:
			return true
	return false


func _in(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i <= SIZE and j <= SIZE and island[j * N + i] == 1


## The two triangles of the grid square whose corner is sample (i, j):
## A = (i, j) (i+1, j) (i, j+1) and B = (i+1, j) (i+1, j+1) (i, j+1). Only
## triangles with all three corners on land are drawn.
func _tri_a(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i < SIZE and j < SIZE and _in(i, j) and _in(i + 1, j) and _in(i, j + 1)


func _tri_b(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i < SIZE and j < SIZE and _in(i + 1, j) and _in(i + 1, j + 1) and _in(i, j + 1)


func _vertex(i: int, j: int) -> Vector3:
	return Vector3(i - HALF, heights[j * N + i], j - HALF)


func _build_chunk(cx: int, cz: int) -> void:
	var idx := cz * CHUNKS + cx
	if not _chunk_has_land(cx, cz):
		# Nothing but sky (0.85: most of an upper ground; quick to skip).
		if grass != null:
			grass.set_chunk_land(idx, false)
		if upper:
			_chunk_shapes[idx].disabled = true
			_chunk_shapes[idx].shape = null
		_chunks[idx].mesh = null
		return
	var n := CHUNK + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(n * n)
	normals.resize(n * n)
	var k := 0
	for lj in n:
		for li in n:
			var i := cx * CHUNK + li
			var j := cz * CHUNK + lj
			verts[k] = _vertex(i, j)
			normals[k] = _grid_normal(i, j)
			k += 1

	var indices := PackedInt32Array()
	# The bands of earth round the edge: a mesh of their own, drawn like the
	# rock under them (Art.nature("underside"), coloured by vertex).
	var skirt := MeshBuilder.new()
	var floors := {}
	for lj in CHUNK:
		for li in CHUNK:
			var i := cx * CHUNK + li
			var j := cz * CHUNK + lj
			var a := lj * n + li
			var b := a + 1
			var c := a + n
			var d := c + 1
			# Godot treats clockwise triangles (seen from above) as front faces.
			var has_a := _tri_a(i, j)
			var has_b := _tri_b(i, j)
			if has_a:
				indices.append_array(PackedInt32Array([a, b, c]))
			if has_b:
				indices.append_array(PackedInt32Array([b, d, c]))
			# A band of earth hangs from every drawn edge with no triangle on
			# its other side. Each square owns its top, left and diagonal edges.
			var up := _tri_b(i, j - 1)
			var left := _tri_b(i - 1, j)
			if has_a != up:
				_add_skirt(skirt, Vector2i(i, j), Vector2i(i + 1, j), _vertex(i, j + 1) if has_a else _vertex(i + 1, j - 1), floors)
			if has_a != left:
				_add_skirt(skirt, Vector2i(i, j), Vector2i(i, j + 1), _vertex(i + 1, j) if has_a else _vertex(i - 1, j + 1), floors)
			if has_a != has_b:
				_add_skirt(skirt, Vector2i(i + 1, j), Vector2i(i, j + 1), _vertex(i, j) if has_a else _vertex(i + 1, j + 1), floors)

	var mi := _chunks[idx]
	if grass != null:
		grass.set_chunk_land(idx, not indices.is_empty())
	if upper:
		var cs := _chunk_shapes[idx]
		if indices.is_empty():
			cs.disabled = true
			cs.shape = null
		else:
			var faces := PackedVector3Array()
			faces.resize(indices.size())
			for f in indices.size():
				faces[f] = verts[indices[f]]
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(faces)
			cs.shape = shape
			cs.disabled = false
	if indices.is_empty():
		mi.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat_terrain)
	if not skirt.is_empty():
		var band := skirt.commit()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, band.surface_get_arrays(0))
		mesh.surface_set_material(1, Art.nature("underside"))
	mi.mesh = mesh


## A band of earth hanging from the edge between samples `s0` and `s1`
## down to the rock under it (_skirt_floor()), facing away from `inside` (a
## point on the land side). Earth at the top; where it is long (a hill at
## the edge), it turns to rock further down. `floors` keeps each sample's
## floor for the chunk.
func _add_skirt(mb: MeshBuilder, s0: Vector2i, s1: Vector2i, inside: Vector3, floors: Dictionary) -> void:
	var p0 := _vertex(s0.x, s0.y)
	var p1 := _vertex(s1.x, s1.y)
	var edge := p1 - p0
	var out := Vector3(edge.z, 0.0, -edge.x).normalized()
	if out.dot(inside - p0) > 0.0:
		out = -out
	if not floors.has(s0):
		floors[s0] = _skirt_floor(s0.x, s0.y)
	if not floors.has(s1):
		floors[s1] = _skirt_floor(s1.x, s1.y)
	var f0: float = floors[s0]
	var f1: float = floors[s1]
	# Rows down the band: the top, (the foot of the earth,) the bottom.
	var rows := [[p0, p1, IslandRock.EARTH]]
	if minf(p0.y - f0, p1.y - f1) > SKIRT_DEPTH + 1.0:
		rows.append([p0 + Vector3.DOWN * SKIRT_DEPTH, p1 + Vector3.DOWN * SKIRT_DEPTH, IslandRock.EARTH])
		rows.append([Vector3(p0.x, f0, p0.z), Vector3(p1.x, f1, p1.z), IslandRock.LAYER_B])
	else:
		rows.append([Vector3(p0.x, f0, p0.z), Vector3(p1.x, f1, p1.z), IslandRock.EARTH.darkened(0.1)])
	var forward := (p1 - p0).cross(Vector3.DOWN).dot(out) < 0.0
	var prev := PackedInt32Array()
	for row: Array in rows:
		mb.color = row[2]
		var a := mb._v(row[0], out)
		var b := mb._v(row[1], out)
		if not prev.is_empty():
			if forward:
				mb._quad(prev[0], prev[1], a, b)
			else:
				mb._quad(prev[1], prev[0], b, a)
		prev = PackedInt32Array([a, b])
	mb.color = Color.WHITE


## How far down the band of earth at edge sample (i, j) hangs: a little
## under where the rock underside begins there, which follows the lowest
## edge round it (Terrain._add_piece_underside()); at least SKIRT_DEPTH.
func _skirt_floor(i: int, j: int) -> float:
	var h := heights[j * N + i]
	var low := h
	for dj in range(-SKIRT_REACH, SKIRT_REACH + 1, 2):
		for di in range(-SKIRT_REACH, SKIRT_REACH + 1, 2):
			var si := i + di
			var sj := j + dj
			if si < 1 or sj < 1 or si >= SIZE or sj >= SIZE:
				continue
			var k := sj * N + si
			if island[k] == 1 and (island[k + 1] == 0 or island[k - 1] == 0 or island[k + N] == 0 or island[k - N] == 0):
				low = minf(low, heights[k])
	return minf(h - SKIRT_DEPTH, low - ROCK_DROP - 0.8)


## Flat water surfaces over every square that touches water.
func _build_water_chunk(cx: int, cz: int) -> void:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for lj in CHUNK:
		for li in CHUNK:
			var i := cx * CHUNK + li
			var j := cz * CHUNK + lj
			var k00 := j * N + i
			var levels := [water[k00], water[k00 + 1], water[k00 + N], water[k00 + N + 1]]
			var top: float = maxf(maxf(levels[0], levels[1]), maxf(levels[2], levels[3]))
			if top == NO_WATER:
				continue
			var base := verts.size()
			for c in 4:
				var level: float = levels[c]
				verts.append(Vector3(i + (c % 2) - HALF, level if level != NO_WATER else top, j + c / 2 - HALF))
			indices.append_array(PackedInt32Array([base, base + 1, base + 2, base + 1, base + 3, base + 2]))
	var wi := _water_chunks[cz * CHUNKS + cx]
	if verts.is_empty():
		wi.mesh = null
		return
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	wi.mesh = mesh


func _grid_height(i: int, j: int, fallback: float) -> float:
	var k := clampi(j, 0, SIZE) * N + clampi(i, 0, SIZE)
	return heights[k] if island[k] == 1 else fallback


## Normals ignore the void, so the land stays lit like land right to its edge.
func _grid_normal(i: int, j: int) -> Vector3:
	var h := heights[j * N + i]
	var hl := _grid_height(i - 1, j, h)
	var hr := _grid_height(i + 1, j, h)
	var hd := _grid_height(i, j - 1, h)
	var hu := _grid_height(i, j + 1, h)
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


# --- Underside and waterfalls ---------------------------------------------------

## The rocky underside (IslandRock, 0.78): one under every piece of land,
## hanging below its outline. The land's edge samples are gathered into
## pieces (those touching each other); each gets rock reaching as far as
## it does in every direction from its middle. (The edge round a hole in
## the land, its outward side facing in, gets none.)
func _build_underside() -> void:
	if _underside != null:
		_underside.queue_free()
		_underside = null
	var edge_cells := {}
	for j in range(1, SIZE):
		for i in range(1, SIZE):
			var k := j * N + i
			if island[k] == 1 and (island[k + 1] == 0 or island[k - 1] == 0 or island[k + N] == 0 or island[k - N] == 0):
				edge_cells[k] = true
	var mb := MeshBuilder.new()
	var seen := {}
	for first: int in edge_cells:
		if seen.has(first):
			continue
		var piece: Array[int] = [first]
		seen[first] = true
		var head := 0
		while head < piece.size():
			var k: int = piece[head]
			head += 1
			for dj in range(-2, 3):
				for di in range(-2, 3):
					var nk := k + dj * N + di
					if edge_cells.has(nk) and not seen.has(nk):
						seen[nk] = true
						piece.append(nk)
		if piece.size() >= 8:
			_add_piece_underside(mb, piece)
	if mb.is_empty():
		return
	_underside = MeshInstance3D.new()
	_underside.name = "Underside"
	_underside.mesh = mb.commit()
	_underside.material_override = Art.nature("underside")
	add_child(_underside)


## The rock under one piece of land, whose edge samples are `piece`.
func _add_piece_underside(mb: MeshBuilder, piece: Array[int]) -> void:
	var centre := Vector2.ZERO
	for k in piece:
		centre += Vector2(k % N - HALF, k / N - HALF)
	centre /= piece.size()
	# Round a hole, the land is on the outside: no rock.
	var facing := 0.0
	for k in piece:
		var p := Vector2(k % N - HALF, k / N - HALF)
		var out := Vector2(float(island[k + 1] == 0) - float(island[k - 1] == 0), float(island[k + N] == 0) - float(island[k - N] == 0))
		facing += out.dot(p - centre)
	if facing < 0.0:
		return
	var bins := clampi(piece.size() / 3, 24, 180)
	var reach := PackedFloat32Array()
	var rim := PackedFloat32Array()
	reach.resize(bins)
	rim.resize(bins)
	reach.fill(0.0)
	rim.fill(1000.0)
	var bin_of := PackedInt32Array()
	var dist := PackedFloat32Array()
	bin_of.resize(piece.size())
	dist.resize(piece.size())
	for e in piece.size():
		var p := Vector2(piece[e] % N - HALF, piece[e] / N - HALF) - centre
		bin_of[e] = posmod(floori(fposmod(p.angle(), TAU) / TAU * bins), bins)
		dist[e] = p.length()
		reach[bin_of[e]] = maxf(reach[bin_of[e]], dist[e])
	for e in piece.size():
		if dist[e] > reach[bin_of[e]] - 4.0:
			rim[bin_of[e]] = minf(rim[bin_of[e]], heights[piece[e]])
	# A direction no edge sample fell in takes its neighbours' reach; and
	# each reaches at least as far as its neighbours, so thin peninsulas
	# still get rock under them.
	for pass_k in 3:
		for b in bins:
			if reach[b] <= 0.0:
				reach[b] = maxf(reach[(b + 1) % bins], reach[(b + bins - 1) % bins])
	var widest := reach.duplicate()
	var mean := 0.0
	for b in bins:
		widest[b] = maxf(reach[b], maxf(reach[(b + 1) % bins], reach[(b + bins - 1) % bins]))
		if rim[b] > 999.0:
			rim[b] = 2.4
		mean += widest[b]
	mean /= bins
	if mean < 2.0:
		return
	var depth := (10.0 + 0.4 * mean) * (1.0 + 0.15 * _edge_noise.get_noise_2d(centre.x * 0.1, centre.y * 0.1))
	IslandRock.add(mb, centre, widest, rim, depth, world_seed + roundi(centre.x * 7.0 + centre.y * 13.0), ROCK_DROP)


## A waterfall wherever water reaches the edge of the land.
func _build_falls() -> void:
	if _falls != null:
		_falls.queue_free()
	_falls = Node3D.new()
	_falls.name = "Waterfalls"
	add_child(_falls)
	# Water samples on the edge of the land, and which way is out.
	var edge := {}
	for j in range(1, SIZE):
		for i in range(1, SIZE):
			var k := j * N + i
			if water[k] == NO_WATER or island[k] == 0:
				continue
			var out := Vector2.ZERO
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if island[(j + step.y) * N + i + step.x] == 0:
					out += Vector2(step)
			if out != Vector2.ZERO:
				edge[k] = out
	# Neighbouring edge samples pour together as one fall.
	var groups: Array = []
	var seen := {}
	for start: int in edge:
		if seen.has(start):
			continue
		var group: Array[int] = [start]
		seen[start] = true
		var head := 0
		while head < group.size():
			var k: int = group[head]
			head += 1
			for dj in range(-2, 3):
				for di in range(-2, 3):
					var nk := k + dj * N + di
					if edge.has(nk) and not seen.has(nk):
						seen[nk] = true
						group.append(nk)
		groups.append(group)
	groups.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
	for g: Array in groups.slice(0, 16):
		var centre := Vector2.ZERO
		var out := Vector2.ZERO
		var level := 0.0
		for k: int in g:
			centre += Vector2(k % N - HALF, k / N - HALF)
			out += edge[k]
			level += water[k]
		centre /= g.size()
		level /= g.size()
		out = out.normalized() if out.length_squared() > 0.001 else centre.normalized()
		var side := Vector2(-out.y, out.x)
		var spread := 0.0
		for k: int in g:
			spread = maxf(spread, absf((Vector2(k % N - HALF, k / N - HALF) - centre).dot(side)))
		var width := clampf(spread * 2.0 + 2.5, 3.0, 40.0)
		var across := Vector3(side.x, 0.0, side.y)
		var sheet := func(u: float, v: float) -> Vector3:
			var push := 5.0 * (1.0 - exp(-5.0 * v))
			return across * (u - 0.5) * width + Vector3(out.x, 0.0, out.y) * push + Vector3(0.0, 0.05 - 80.0 * v * v, 0.0)
		var fall := MeshBuilder.new()
		fall.add_grid(maxi(6, ceili(width / 1.5)), 24, sheet)
		var fall_mesh := MeshInstance3D.new()
		fall_mesh.name = "Waterfall"
		fall_mesh.mesh = fall.commit()
		fall_mesh.material_override = Art.waterfall()
		var lip := centre + out * 0.8
		fall_mesh.position = Vector3(lip.x, level, lip.y)
		fall_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_falls.add_child(fall_mesh)
		if is_instance_valid(Game.effects):
			var mist := Game.effects.make_mist(clampf(width * 0.4, 2.0, 8.0))
			_falls.add_child(mist)
			mist.position = fall_mesh.position + Vector3(out.x, 0.0, out.y) * 4.0 + Vector3(0, -3.0, 0)
