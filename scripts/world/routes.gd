class_name Routes
extends RefCounted
## Ways across bridges (0.80). Each Terrain ground has its own PathGrid; a
## bridge (IslandBridge) joins a place on one ground to a place on another
## (or on the same one). Routes.find() works out the way a walker takes:
## on its own ground the PathGrid's way, as before; where the goal is on
## another ground, or cannot be reached on this one, the shortest way
## through the bridges (Dijkstra over the bridges' ends, with the PathGrid
## ways between them). Without bridges it is exactly the old way-finding.

## How near a way must come to its goal to count as reaching it.
const REACHED := 3.0
## How long the ways between bridge ends are kept (seconds of game time).
const KEEP := 15.0

## "from|to|swim" -> {"cost": float, "way": PackedVector3Array} (cost INF:
## no way), for the ways between bridge ends; "land|k|end|swim" -> Vector3.
static var _kept := {}
static var _kept_version := -1
static var _kept_at := 0.0


## The way from `from` to `to` (points to walk through, their heights
## those of the ground they are on): empty if the straight line is clear;
## as near as can be got if the goal cannot be reached.
static func find(from: Vector3, to: Vector3, swim := false) -> PackedVector3Array:
	var start := _ground_of(from, null)
	var goal := _ground_of(to, start)
	var near := PackedVector3Array()
	if start is Terrain:
		var grid := Game.path_grid(start)
		if grid.clear_line(from, to, swim):
			if start == goal or Game.bridges.is_empty():
				return near
		else:
			near = grid.find(from, to, swim)
		if Game.bridges.is_empty() or (start == goal and _reaches(near, from, to)):
			return near
	elif start == goal or Game.bridges.is_empty():
		# Along a bridge (or on a mini island): straight on.
		return near
	var across: Variant = _across(from, to, start, goal, swim)
	return across if across != null else near


## The ground a point is on. A point whose height says nothing (it is not
## on the ground found there; a gooblin path painted in the editor is flat)
## is taken to be on `fallback`'s if that has land there, else on the
## highest island that has.
static func _ground_of(p: Vector3, fallback: Ground) -> Ground:
	var g := Game.ground_at(p + Vector3.UP * 0.5, false)
	if fallback != null and (not g.has_land(p.x, p.z) or absf(g.get_height(p.x, p.z) - p.y) > 4.0):
		if fallback.has_land(p.x, p.z):
			return fallback
		var top := Game.top_ground_at(p.x, p.z, false)
		return top if top.has_land(p.x, p.z) else fallback
	return g


static func _reaches(way: PackedVector3Array, from: Vector3, to: Vector3) -> bool:
	var last := from if way.is_empty() else way[way.size() - 1]
	return Vector2(last.x - to.x, last.z - to.z).length() < REACHED


## The way on one Terrain ground from `p` to `q`, as {"cost", "way"}; cost
## INF if `q` cannot be reached from `p`.
static func _leg(ground: Terrain, p: Vector3, q: Vector3, swim: bool) -> Dictionary:
	var grid := Game.path_grid(ground)
	if grid.clear_line(p, q, swim):
		return {"cost": _flat(p, q), "way": PackedVector3Array([q])}
	var way := grid.find(p, q, swim)
	if not _reaches(way, p, q):
		return {"cost": INF, "way": way}
	var cost := 0.0
	var last := p
	for k in way.size():
		way[k].y = ground.get_height(way[k].x, way[k].z)
		cost += _flat(last, way[k])
		last = way[k]
	way.append(q)
	return {"cost": cost + _flat(last, q), "way": way}


static func _flat(p: Vector3, q: Vector3) -> float:
	return Vector2(p.x - q.x, p.z - q.z).length()


## Where a walker steps off bridge `br` at end `at_b` onto the land: a
## little way back from the end, on a square the PathGrid walks.
static func _land(br: IslandBridge, at_b: bool, swim: bool) -> Vector3:
	var key := "land|%d|%s|%s" % [br.get_instance_id(), at_b, swim]
	if _kept.has(key):
		return _kept[key]
	var end := br.b if at_b else br.a
	var out := (br.b - br.a) if at_b else (br.a - br.b)
	out.y = 0.0
	out = out.normalized()
	var ground := Game.terrain_at(end + Vector3.UP)
	var grid := Game.path_grid(ground)
	var spot := end + out * 2.0
	for d: float in [1.5, 2.5, 3.5, 5.0, 7.0, 9.0]:
		var p := end + out * d
		if ground.is_inside(p.x, p.z) and grid.is_open(p, swim):
			spot = p
			break
	spot.y = ground.get_height(spot.x, spot.z)
	_kept[key] = spot
	return spot


## The shortest way through the bridges, or null if there is none.
static func _across(from: Vector3, to: Vector3, start: Ground, goal: Ground, swim: bool) -> Variant:
	if Game.bridges_version != _kept_version or Game.now > _kept_at + KEEP:
		_kept.clear()
		_kept_version = Game.bridges_version
		_kept_at = Game.now
	# The places: 0 the start, 1 the goal, then each bridge's two ends
	# (where a walker steps on and off it, on the land).
	var spots: Array[Vector3] = [from, to]
	var on: Array[Ground] = [start, goal]
	var bridge_of: Array[int] = [-1, -1]
	var bridges := Game.bridges.filter(func(br: IslandBridge) -> bool: return is_instance_valid(br))
	for k in bridges.size():
		var br: IslandBridge = bridges[k]
		for at_b: bool in [false, true]:
			spots.append(_land(br, at_b, swim))
			on.append(Game.terrain_at((br.b if at_b else br.a) + Vector3.UP))
			bridge_of.append(k)
	var n := spots.size()
	var dist: Array[float] = []
	var prev: Array[int] = []
	var ways: Array[PackedVector3Array] = []
	var done: Array[bool] = []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		ways.append(PackedVector3Array())
		done.append(false)
	dist[0] = 0.0
	while true:
		var u := -1
		for i in n:
			if not done[i] and dist[i] < INF and (u < 0 or dist[i] < dist[u]):
				u = i
		if u < 0 or u == 1:
			break
		done[u] = true
		for v in range(1, n):
			if done[v] or v == u:
				continue
			var step := _edge(u, v, spots, on, bridge_of, bridges, swim)
			if step.cost < INF and dist[u] + step.cost < dist[v]:
				dist[v] = dist[u] + step.cost
				prev[v] = u
				ways[v] = step.way
	if dist[1] == INF:
		return null
	var chain: Array[int] = []
	var at := 1
	while at > 0:
		chain.push_front(at)
		at = prev[at]
	var out := PackedVector3Array()
	for i in chain:
		out.append_array(ways[i])
	return out


## The way from place `u` to place `v` (see _across()), as {"cost", "way"}.
static func _edge(u: int, v: int, spots: Array[Vector3], on: Array[Ground], bridge_of: Array[int],
		bridges: Array, swim: bool) -> Dictionary:
	var none := {"cost": INF, "way": PackedVector3Array()}
	# Across a bridge: from one end to its other.
	if u >= 2 and v >= 2 and bridge_of[u] == bridge_of[v]:
		var br: IslandBridge = bridges[bridge_of[u]]
		var from_a := u % 2 == 0
		var way := PackedVector3Array([br.a if from_a else br.b])
		way.append_array(br.walk_points(from_a))
		way.append(spots[v])
		return {"cost": _flat(spots[u], way[0]) + br.length() + _flat(way[way.size() - 2], spots[v]), "way": way}
	# Along the bridge the start or the goal is on, to one of its ends.
	if on[u] is IslandBridge or on[v] is IslandBridge:
		var br := (on[u] if on[u] is IslandBridge else on[v]) as IslandBridge
		var k := bridges.find(br)
		var end := v if on[u] is IslandBridge else u
		if k < 0 or end < 2 or bridge_of[end] != k:
			return none
		var at_b := end % 2 == 1
		var tip := br.b if at_b else br.a
		return {"cost": _flat(spots[u], tip) + _flat(tip, spots[v]), "way": PackedVector3Array([tip, spots[v]])}
	# On one ground, the way the PathGrid finds.
	if on[u] != on[v] or not on[u] is Terrain:
		return none
	if u >= 2 and v >= 2:
		var key := "%d|%d|%s" % [_id(u, bridge_of, bridges), _id(v, bridge_of, bridges), swim]
		if not _kept.has(key):
			_kept[key] = _leg(on[u], spots[u], spots[v], swim)
		var kept: Dictionary = _kept[key]
		return {"cost": kept.cost, "way": kept.way.duplicate()}
	return _leg(on[u], spots[u], spots[v], swim)


## A bridge end's place, for keeping ways: the bridge and which end.
static func _id(i: int, bridge_of: Array[int], bridges: Array) -> int:
	return (bridges[bridge_of[i]] as Object).get_instance_id() * 2 + (i % 2)
