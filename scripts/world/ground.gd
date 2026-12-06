class_name Ground
extends Node3D
## Something to stand on (0.79): the base Terrain, an upper island (another
## Terrain, lifted to its own height: islands can be stacked, one hanging
## over another), a mini island (SkyIsland) or a bridge between islands
## (IslandBridge, 0.80).
##
## Every height is in world space. Game.ground_at() finds the ground under a
## point (the highest surface at or a little above its feet), so a unit asks
## the ground it stands on. Walkers change ground only over bridges
## (Routes finds the way); flyers and falling things change ground as they
## come down.

## The height of this ground's standard level (its rim and sea level): 0 for
## the base Terrain, the island's height for an upper one.
var base_level := 0.0


## Height of the ground at world x/z (anything where there is no land).
func get_height(_x: float, _z: float) -> float:
	return Terrain.VOID_HEIGHT + base_level


## True where this ground has land at x/z.
func has_land(_x: float, _z: float) -> bool:
	return false


## True if the point is on this ground, a little way in from its edge.
func is_inside(_x: float, _z: float) -> bool:
	return false


func get_normal(x: float, z: float) -> Vector3:
	var hl := get_height(x - 1.0, z)
	var hr := get_height(x + 1.0, z)
	var hd := get_height(x, z - 1.0)
	var hu := get_height(x, z + 1.0)
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


## True where the ground is a grey rock slope (see Terrain.is_steep()).
func is_steep(x: float, z: float) -> bool:
	var n := get_normal(x, z)
	return n.y < 1.0 / sqrt(1.0 + pow(Balance.num("cliff_grade"), 2.0))


## The water surface height at x/z, or Terrain.NO_WATER.
func water_level_at(_x: float, _z: float) -> float:
	return Terrain.NO_WATER


## How deep the water is at x/z (0 on dry land).
func water_depth(x: float, z: float) -> float:
	var level := water_level_at(x, z)
	if level == Terrain.NO_WATER:
		return 0.0
	return maxf(level - get_height(x, z), 0.0)


## True on the land where it is not under water.
func is_dry(x: float, z: float) -> bool:
	return is_inside(x, z) and water_depth(x, z) < Terrain.WET_DEPTH


## The top of the ground or of the water, whichever is higher.
func surface_height(x: float, z: float) -> float:
	return maxf(get_height(x, z), water_level_at(x, z))


func average_height(center: Vector3, radius: float) -> float:
	var total := get_height(center.x, center.z)
	var count := 1
	for k in 16:
		var a := TAU * k / 16.0
		for r in [radius * 0.5, radius]:
			total += get_height(center.x + cos(a) * r, center.z + sin(a) * r)
			count += 1
	return total / count


## Where a ray meets this ground's land, or null.
func raycast(_origin: Vector3, _dir: Vector3, _max_dist := 4000.0) -> Variant:
	return null


## Burn marks, worn dirt and stone (no-ops where the ground has no layers).
func add_scorch(_center: Vector3, _radius: float, _amount: float) -> void:
	pass


func add_bare(_center: Vector3, _radius: float, _amount: float) -> void:
	pass


func add_rock(_center: Vector3, _radius: float, _amount: float) -> void:
	pass
