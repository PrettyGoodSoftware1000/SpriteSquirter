class_name IslandBridge
extends Ground
## A wide plank bridge with rope rails (0.80), made in the map editor between
## two points on land: two islands at different heights, or two places on
## one. It is a Ground of its own: walkers (villagers, gooblins, walking
## creatures) take their height from its deck, and the ways they find
## (Routes) cross it. No steeper than 45 degrees (rise over run at most 1,
## MAX_GRADE); the deck sags a little in the middle, less on a steep one so
## that no part of it is steeper than that.
##
## Maps and saved games keep it as its two ends and its width (to_data()).
## Nothing burns or breaks it yet, and only the editor makes one.

const MIN_WIDTH := 4.0
const MAX_WIDTH := 16.0
const DEFAULT_WIDTH := 8.0
const MIN_LENGTH := 6.0
## Rise over run at the steepest a bridge may be (45 degrees).
const MAX_GRADE := 1.0
## How far in from its sides a walker keeps.
const SIDE_MARGIN := 0.6

## The two ends (the middle of each end of the deck, on land), world space.
var a := Vector3.ZERO
var b := Vector3.ZERO
var width := DEFAULT_WIDTH
## How far the middle of the deck hangs below the straight line.
var sag := 0.0

var _dir := Vector2.RIGHT
var _side := Vector2.UP
var _run := 1.0


static func make(from: Vector3, to: Vector3, w := DEFAULT_WIDTH) -> IslandBridge:
	var br := IslandBridge.new()
	br.name = "Island bridge"
	br.setup(from, to, w)
	return br


## How far round each end the ground is kept easy to walk (0.82): the
## PathGrid does not count rock slopes there, walkers step over them, and
## nothing is built there (see Game.near_bridge_end()).
const END_CLEAR := 3.0


## The bridge whose two ends are `p` and `q` (either way round, within a
## metre), or null. (A gooblin path crossing a bridge keeps its two ends.)
static func joining(p: Vector2, q: Vector2) -> IslandBridge:
	for br in Game.bridges:
		if not is_instance_valid(br):
			continue
		var ea := Vector2(br.a.x, br.a.z)
		var eb := Vector2(br.b.x, br.b.z)
		if (ea.distance_to(p) < 1.0 and eb.distance_to(q) < 1.0) or (eb.distance_to(p) < 1.0 and ea.distance_to(q) < 1.0):
			return br
	return null


## The end of this bridge at x/z `p` (within a metre): a or b.
func end_at(p: Vector2) -> Vector3:
	return a if Vector2(a.x, a.z).distance_to(p) < Vector2(b.x, b.z).distance_to(p) else b


## The other end from the one at x/z `p`.
func other_end(p: Vector2) -> Vector3:
	return b if Vector2(a.x, a.z).distance_to(p) < Vector2(b.x, b.z).distance_to(p) else a


## The steepest the straight line from `from` to `to` is (rise over run).
static func grade_of(from: Vector3, to: Vector3) -> float:
	var run := Vector2(to.x - from.x, to.z - from.z).length()
	return INF if run < 0.01 else absf(to.y - from.y) / run


func setup(from: Vector3, to: Vector3, w: float) -> void:
	a = from
	b = to
	width = clampf(w, MIN_WIDTH, MAX_WIDTH)
	var flat := Vector2(b.x - a.x, b.z - a.z)
	_run = maxf(flat.length(), 0.01)
	_dir = flat / _run
	_side = Vector2(-_dir.y, _dir.x)
	# A gentle sag, less the steeper it is (at its ends the deck is steeper
	# than the line by 4 * sag / run).
	var room := maxf(0.0, MAX_GRADE - grade_of(a, b)) * _run / 4.0
	sag = minf(minf(_run * 0.03, 2.5), room)
	base_level = minf(a.y, b.y)


func _enter_tree() -> void:
	add_to_group("island_bridges")
	if not Game.bridges.has(self):
		Game.bridges.append(self)
		Game.bridges_changed()
	if get_child_count() == 0:
		build()


func _exit_tree() -> void:
	if Game.bridges.has(self):
		Game.bridges.erase(self)
		Game.bridges_changed()


func to_data() -> Dictionary:
	return {"a": [a.x, a.y, a.z], "b": [b.x, b.y, b.z], "width": width}


static func from_data(d: Dictionary) -> IslandBridge:
	var pa: Array = d.get("a", [0, 0, 0])
	var pb: Array = d.get("b", [0, 0, 0])
	return make(Vector3(pa[0], pa[1], pa[2]), Vector3(pb[0], pb[1], pb[2]), float(d.get("width", DEFAULT_WIDTH)))


## How far along the bridge (0 at `a`, 1 at `b`) and how far to its side
## x/z is.
func along(x: float, z: float) -> Vector2:
	var q := Vector2(x - a.x, z - a.z)
	return Vector2(q.dot(_dir) / _run, q.dot(_side))


## The height of the deck at `t` along it (0 to 1).
func deck_height(t: float) -> float:
	return lerpf(a.y, b.y, t) - sag * 4.0 * t * (1.0 - t)


## The middle of the deck at `t` along it, world space.
func point_at(t: float) -> Vector3:
	var f := Vector2(a.x, a.z) + _dir * _run * t
	return Vector3(f.x, deck_height(t), f.y)


func length() -> float:
	return _run


## The way along the deck, from end `from_a` (true: from a) to the other.
func walk_points(from_a: bool) -> PackedVector3Array:
	var out := PackedVector3Array()
	var steps := maxi(2, ceili(_run / 12.0))
	for k in steps + 1:
		out.append(point_at(k / float(steps) if from_a else 1.0 - k / float(steps)))
	return out


func get_height(x: float, z: float) -> float:
	var s := along(x, z)
	if s.x < 0.0 or s.x > 1.0:
		return Terrain.VOID_HEIGHT + base_level
	return deck_height(s.x)


func has_land(x: float, z: float) -> bool:
	var s := along(x, z)
	return s.x >= 0.0 and s.x <= 1.0 and absf(s.y) <= width * 0.5


## Like has_land(), with `extra` metres more to each side (0.85: a giant's
## feet reach past the rails, and stand at the height of the deck).
func spans(x: float, z: float, extra: float) -> bool:
	var s := along(x, z)
	return s.x >= 0.0 and s.x <= 1.0 and absf(s.y) <= width * 0.5 + extra


## `p` moved sideways onto the deck, `margin` in from its sides (its height
## and how far along it is are kept).
func onto_deck(p: Vector3, margin := SIDE_MARGIN + 0.05) -> Vector3:
	var s := along(p.x, p.z)
	var half := maxf(0.0, width * 0.5 - margin)
	var f := Vector2(a.x, a.z) + _dir * _run * s.x + _side * clampf(s.y, -half, half)
	return Vector3(f.x, p.y, f.y)


func is_inside(x: float, z: float) -> bool:
	var s := along(x, z)
	return s.x >= 0.0 and s.x <= 1.0 and absf(s.y) <= width * 0.5 - SIDE_MARGIN


func get_normal(x: float, z: float) -> Vector3:
	var s := along(x, z)
	var t := clampf(s.x, 0.0, 1.0)
	var dt := 1.0 / _run
	var slope := (deck_height(minf(t + dt, 1.0)) - deck_height(maxf(t - dt, 0.0))) / (_run * (minf(t + dt, 1.0) - maxf(t - dt, 0.0)))
	var fwd := Vector3(_dir.x, slope, _dir.y)
	var side := Vector3(_side.x, 0.0, _side.y)
	return side.cross(fwd).normalized() if side.cross(fwd).y > 0.0 else fwd.cross(side).normalized()


## A bridge is never too steep to walk (the editor keeps it to 45 degrees).
func is_steep(_x: float, _z: float) -> bool:
	return false


func raycast(origin: Vector3, dir: Vector3, max_dist := 4000.0) -> Variant:
	var steps := maxi(2, ceili(_run / 4.0))
	var half := Vector3(_side.x, 0.0, _side.y) * width * 0.5
	var best: Variant = null
	var best_d := max_dist
	for k in steps:
		var p0 := point_at(k / float(steps))
		var p1 := point_at((k + 1) / float(steps))
		for tri: Array in [[p0 - half, p0 + half, p1 + half], [p0 - half, p1 + half, p1 - half]]:
			var hit: Variant = Geometry3D.ray_intersects_triangle(origin, dir, tri[0], tri[1], tri[2])
			if hit != null and origin.distance_to(hit) < best_d:
				best = hit
				best_d = origin.distance_to(hit)
	return best


## (Re)builds its planks, beams, posts and rope rails.
func build() -> void:
	for child in get_children():
		child.queue_free()
	var right := Vector3(_side.x, 0.0, _side.y)
	var fwd := Vector3(_dir.x, 0.0, _dir.y)
	var steps := maxi(4, ceili(_run / 0.7))
	var planks := MeshBuilder.new()
	for k in steps:
		var t := (k + 0.5) / steps
		var c := point_at(t)
		var slope := (deck_height(minf(t + 0.01, 1.0)) - deck_height(maxf(t - 0.01, 0.0))) / (_run * 0.02)
		var along_dir := Vector3(fwd.x, slope, fwd.z).normalized()
		var up := along_dir.cross(right).normalized()
		if up.y < 0.0:
			up = -up
		var basis := Basis(up.cross(along_dir).normalized(), up, along_dir)
		# Planks a little uneven in length and colour.
		var jag := (hash(k) % 7) * 0.04
		planks.color = Art.WOOD.lightened(0.12) if k % 2 == 0 else Art.WOOD
		planks.add_box(Vector3(width - 0.1 - jag, 0.12, _run / steps * 0.88), 0.02, Transform3D(basis, c - up * 0.06))
		if k % 40 == 39 or k == steps - 1:
			_part(planks.commit(), Art.paint("planks", 0.6))
			planks = MeshBuilder.new()
	# Beams under the deck, posts along its sides and rope rails between them.
	var beams := MeshBuilder.new()
	var spans := maxi(3, ceili(_run / 2.6))
	for lane: float in [-0.42, 0.0, 0.42]:
		var line := PackedVector3Array()
		var radii := PackedFloat32Array()
		for k in spans + 1:
			line.append(point_at(k / float(spans)) + right * lane * width - Vector3.UP * 0.22)
			radii.append(0.16)
		beams.color = Art.WOOD_DARK
		beams.add_tube(line, radii, 6)
	for sx: float in [-1.0, 1.0]:
		var edge := right * sx * (width * 0.5 - 0.15)
		var low := PackedVector3Array()
		var high := PackedVector3Array()
		for k in spans + 1:
			var p := point_at(k / float(spans)) + edge
			var end := k == 0 or k == spans
			var top := 1.45 if end else 1.15
			beams.color = Art.WOOD_DARK
			beams.add_tube(PackedVector3Array([p - Vector3.UP * 0.4, p + Vector3.UP * top]),
				PackedFloat32Array([0.16 if end else 0.1, 0.13 if end else 0.08]), 6)
			low.append(p + Vector3.UP * 0.55)
			high.append(p + Vector3.UP * 1.05)
		var thin := PackedFloat32Array()
		thin.resize(spans + 1)
		thin.fill(0.05)
		beams.color = BuildingFactory.ROPE
		beams.add_tube(low, thin, 5)
		beams.add_tube(high, thin, 5)
	_part(beams.commit(), Art.paint("planks", 0.5))


func _part(mesh: Mesh, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
