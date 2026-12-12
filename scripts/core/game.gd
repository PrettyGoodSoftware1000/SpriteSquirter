extends Node
## Global access point (autoload "Game") for the shared world systems.
##
## Main fills these references in when it builds the world, so any script can
## reach the terrain, effects, fire system or camera without node paths.
## The session (menu, play or map editor) and the gameplay settings live
## here too, so they survive the scene reload that starts a new world.

## Gameplay numbers the dev menu (~) can change while playing.
const DEFAULT_SETTINGS := {
	"day_minutes": 5.0, # length of the daylight (dawn to midnight)
	"night_minutes": 3.0, # length of the night (midnight to dawn)
	"lumber_rate": 6.0, # per worker per minute
	"stone_rate": 4.0, # per worker per minute
	"food_rate": 10.0, # per worker per minute
	"birth_seconds": 30.0, # time between new villagers
	"magicko_rate": 1.0, # per worshiper per minute
	"goblin_rate": 1.0, # Goblin Spawn Rate: goblins per starting cave per minute, before its buildings add more
	"creature_food": 20.0, # food a full-grown creature eats per minute
	"creature_grow_minutes": 30.0, # time for the creature to reach full size
	"goblin_build_speed": 5.0, # how many times as fast the goblins start and finish buildings
	"goblin_junk_rate": 100.0, # Gooblin Junk the gooblins get a minute on the first day (0.87: was 50)...
	"goblin_junk_per_day": 20.0, # ...and this much more a minute for every day after (0.87: was 10)
	# The creature's spell ranges (0.73): from balancing.txt's
	# creature_range_<spell> when the game starts (apply_balance_settings()).
	"creature_range_fireball": 70.0, "creature_range_lightning": 70.0, "creature_range_roots": 70.0,
	"creature_range_rain": 60.0, "creature_range_blood": 45.0,
	# Scaling difficulty (0.73; the dev menu's Scaling): each check that
	# says the player is thrashing the gooblins adds its points (percent)
	# to their spawning, junk and building speed, up to scaling_most.
	"scaling_most": 300.0,
	"scaling_fighters_many": 10.0, "scaling_fighters_many_points": 50.0,
	"scaling_fighters_most": 20.0, "scaling_fighters_most_points": 100.0,
	"scaling_losses_from_day": 5.0, "scaling_losses_per_day": 2.0, "scaling_losses_points": 75.0,
	"scaling_kills_many": 60.0, "scaling_kills_many_points": 50.0,
	"scaling_kills_most": 150.0, "scaling_kills_most_points": 100.0,
	"scaling_buildings_from_day": 4.0, "scaling_buildings_few": 3.0, "scaling_buildings_points": 75.0,
	"sapling_rate": 2.0, # saplings the village plants a minute (balancing.txt saplings_per_minute)
	"villager_detail": 300.0, # metres from the camera within which villagers are drawn in full detail (300: always)
	"construction_rate": 1.0, # how many times as fast the village's buildings go up
	"training_time": 1.0, # training times are multiplied by this
	"influence_start": 22.5, # radius in metres of a new village's influence, before its people (0.61: half what it was)
	"crop_growth_rate": 1.0, # how many times as fast wheat ripens (balancing.txt crop_grow_seconds at 1)
	"night_darkness": -100.0, # percent darker the night is than it was made (negative: lighter)
	"starve_per_minute": 6.0, # villagers who starve a minute while there is no food
}

## The creature the player chose in the main menu: a key of Creature.SPECIES.
var creature_kind := "tortoise"
## Seed for the current world. Kept here so it survives a scene reload.
var world_seed: int = 0
## Lighting mood, kept here so it survives generating a new world.
var mood_index: int = 0
## The nature palette the player picked in the dev menu (see Art.PALETTES).
## A map from the editor can choose its own, which is used while it is played.
var palette_index: int = 0
## Index into Grass.DENSITY_LEVELS (0 = full detail).
var grass_level: int = 0
## Whether the dev menu (~) is open.
var dev_menu := false
## How many neutral villages the player asked for (main menu, or while
## picking a start): each takes one of the other start locations, up to one
## fewer than there are (see NeutralVillage).
var neutral_villages := 1
## Random islands as they were before 0.54: a village of buildings and
## people at every start location, and one to three goblin camps with huts.
## Only the smoke test turns it on; a random island is otherwise bare start
## locations and one cave.
var built_up_islands := false
## Scaling difficulty (the launch screen's option, 0.73): the gooblins grow
## stronger the harder the player is beating them (GoblinRaids.scaling).
var scaling_difficulty := false
## The creature's model, for the dev menu's Creature model ("" its own; see
## Creature.models_for()).
var creature_model := ""
## The dev menu's Tweak Models (0.77; off at every start): shift-click a
## building for sliders of how its kind is drawn (ModelTweak).
var tweak_models := false
## mode: "menu", "play" or "editor". map_path: a saved map, or "" for a
## world made from world_seed. size: map size for a world made from a seed.
## map_data: a map held in memory instead of a file (the editor uses it to
## grow the map square without saving first).
var session := {"mode": "menu", "map_path": "", "size": 384, "map_data": {}}
var settings := DEFAULT_SETTINGS.duplicate()

var world_root: Node3D
var terrain: Terrain
var effects: Effects
var fire: FireSystem
var camera_rig: RtsCamera
var creature: Creature
## The player's village while playing; null in the menu and the editor.
var village: PlayerVillage
## Day and night while playing; null in the menu and the editor.
var day_cycle: DayCycle
## Seconds of game time since the program started. Timed effects (such as
## the roots spell) compare against this.
var now := 0.0


var _paths: PathGrid
## A new upper ground was made (main.gd keeps things on it grounded).
signal ground_added(g: Terrain)
## Every Terrain ground (0.79): the base (`terrain`) first, then the upper
## ones (islands at other heights, Game.add_ground()).
var grounds: Array[Terrain] = []
## The mini islands (SkyIsland), grounds a flyer can land on.
var sky_grounds: Array[SkyIsland] = []
## The bridges between islands (IslandBridge, 0.80): grounds walkers cross.
var bridges: Array[IslandBridge] = []
## Goes up whenever a bridge is put down or taken away (Routes forgets the
## ways it worked out).
var bridges_version := 0
## How far above a point's height a surface may be and still count as the
## ground under it (a foot's reach; islands overlap at least this far apart).
const GROUND_REACH := 2.5
## How far an island's land may be above a bridge's deck and the deck still
## be the ground there (more than GROUND_REACH).
const BRIDGE_OVER := 3.0
## The ground the last pick_ground() hit.
var picked_ground: Ground
## The route finder of grounds without one (bridges, mini islands): it
## finds nothing and nothing is in its way.
var _no_paths := PathGrid.new()


## The dev menu sliders whose starting values are balancing.txt's: the
## sapling rate and the creature's spell ranges.
func apply_balance_settings() -> void:
	settings.sapling_rate = Balance.num("saplings_per_minute")
	for spell: String in ["fireball", "lightning", "roots", "rain", "blood"]:
		settings["creature_range_" + spell] = Balance.num("creature_range_" + spell)


func _ready() -> void:
	Balance.load_file()
	apply_balance_settings()
	Texts.load_file()
	ActionTable.load_file()
	Villager.apply_balance()
	BuildingCatalog.apply_balance()
	world_seed = randi()


func _process(delta: float) -> void:
	now += delta


## True while main.gd is building a world (0.85): the loading screen is up.
var loading := false
var _loading_screen: LoadingScreen


## Puts up the loading screen, its bar `share` of the way (0 to 1), saying
## `what` (and `title` above the bar, if given).
func show_loading(share: float, what: String, title := "") -> void:
	if _loading_screen == null:
		_loading_screen = LoadingScreen.new()
		_loading_screen.name = "Loading"
		add_child(_loading_screen)
	_loading_screen.show_at(share, what, title)


func hide_loading() -> void:
	if _loading_screen != null:
		_loading_screen.finish()


## The route finder for a ground (the base when none is given), made on
## first use. A bridge or a mini island has none (an empty one): ways
## across bridges are Routes' (find_path()).
func path_grid(ground: Ground = null) -> PathGrid:
	if ground != null and is_instance_valid(ground) and not ground is Terrain:
		return _no_paths
	var t := ground as Terrain
	if t == null or t == terrain or not is_instance_valid(t):
		if _paths == null or not is_instance_valid(_paths.terrain) or _paths.terrain != terrain:
			_paths = PathGrid.new()
			_paths.setup(terrain)
		return _paths
	if t.paths == null:
		t.paths = PathGrid.new()
		t.paths.setup(t)
	return t.paths


## The ground under a point: the one whose surface there is highest while no
## more than GROUND_REACH above it (so a unit's own feet find the ground it
## stands on, and a falling thing the ground it will land on). With
## `minis` false, mini islands are passed over; with `with_bridges` false,
## bridges. Where there is no land at all, the base terrain.
func ground_at(p: Vector3, minis := true, with_bridges := true) -> Ground:
	if grounds.size() <= 1 and (not minis or sky_grounds.is_empty()) and (not with_bridges or bridges.is_empty()):
		return terrain
	var best: Ground = null
	var best_h := -INF
	for g in grounds:
		if is_instance_valid(g) and g.has_land(p.x, p.z):
			var h := g.get_height(p.x, p.z)
			if h <= p.y + GROUND_REACH and h > best_h:
				best = g
				best_h = h
	if minis:
		for s in sky_grounds:
			if is_instance_valid(s) and s.has_land(p.x, p.z):
				var h := s.get_height(p.x, p.z)
				if h <= p.y + GROUND_REACH and h > best_h:
					best = s
					best_h = h
	if with_bridges:
		# On a bridge's deck the deck counts, even where an island's land
		# is a little above it (where the deck meets the island's sloping
		# edge, at its ends).
		var deck: IslandBridge = null
		var deck_h := -INF
		for br in bridges:
			if is_instance_valid(br) and br.has_land(p.x, p.z):
				var h := br.get_height(p.x, p.z)
				if h <= p.y + GROUND_REACH and h > deck_h:
					deck = br
					deck_h = h
		if deck != null and deck_h > best_h - BRIDGE_OVER:
			return deck
	return best if best != null else terrain


## The Terrain ground under a point (as ground_at(), mini islands and
## bridges passed over).
func terrain_at(p: Vector3) -> Terrain:
	return ground_at(p, false, false) as Terrain


## The highest ground at x/z (seen from the sky; bridges passed over).
func top_ground_at(x: float, z: float, minis := true) -> Ground:
	return ground_at(Vector3(x, INF, z), minis, false)


## The height of the ground under a point (see ground_at(); a bridge counts).
func height_at(p: Vector3) -> float:
	return ground_at(p, false).get_height(p.x, p.z)


## The way from `from` to `to` for a walker, as points to walk through, and
## across bridges if the way is over one: empty if the straight line is
## clear (see Routes.find()).
func find_path(from: Vector3, to: Vector3, swim := false) -> PackedVector3Array:
	return Routes.find(from, to, swim)


func bridges_changed() -> void:
	bridges_version += 1


## True if `p` is near either end of a bridge (within its half width and
## `margin`, and about its height): ground kept easy to walk on and off it.
func near_bridge_end(p: Vector3, margin := IslandBridge.END_CLEAR) -> bool:
	for br in bridges:
		if not is_instance_valid(br):
			continue
		for end: Vector3 in [br.a, br.b]:
			if Vector2(p.x - end.x, p.z - end.z).length() < br.width * 0.5 + margin and absf(p.y - end.y) < 8.0:
				return true
	return false


## The islands something standing at `p` is on (0.85), as keys to compare
## (see shares_island()): one for land (each piece of land on a ground is
## its own island), and for a bridge's deck the islands at both its ends
## and the bridge itself. Empty over the void.
func islands_at(p: Vector3) -> Array[String]:
	var out: Array[String] = []
	var g := ground_at(p + Vector3.UP * 0.5)
	if g is IslandBridge:
		var br := g as IslandBridge
		out.append("bridge %d" % br.get_instance_id())
		for end: Vector3 in [br.a, br.b]:
			out.append_array(_island_keys(end, ground_at(end + Vector3.UP, true, false)))
		return out
	return _island_keys(p, g)


func _island_keys(p: Vector3, g: Ground) -> Array[String]:
	var out: Array[String] = []
	if g is Terrain:
		var k := (g as Terrain).island_at(p.x, p.z)
		if k >= 0:
			out.append("%d:%d" % [g.get_instance_id(), k])
	elif g != null and g.has_land(p.x, p.z):
		out.append("%d" % g.get_instance_id())
	return out


## True if `p` is on one of the islands in `keys` (from islands_at()): a
## walker there can get to it without crossing to another island, or is
## on a bridge from it (0.85).
func shares_island(keys: Array[String], p: Vector3) -> bool:
	for k in islands_at(p):
		if keys.has(k):
			return true
	return false


## Puts a point onto the ground under it.
func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, height_at(p), p.z)


## A new upper ground at `level` (an island at another height than the base),
## empty sky until islands are stamped into it. The base keeps its own.
func add_ground(level: float, map := {}) -> Terrain:
	var g := Terrain.new()
	g.upper = true
	g.base_level = level
	g.name = "Ground_%d" % roundi(level)
	terrain.get_parent().add_child(g)
	# (Built once, from a map's ground if given: 0.85.)
	if map.is_empty():
		g.generate_blank()
	else:
		g.load_map(map)
	grounds.append(g)
	ground_added.emit(g)
	return g


## Takes an upper ground away (the editor's undo, an emptied ground).
func remove_ground(g: Terrain) -> void:
	if g == terrain:
		return
	grounds.erase(g)
	g.queue_free()


## The upper ground at `level` (within half a metre), or null.
func ground_at_level(level: float) -> Terrain:
	for g in grounds:
		if g != terrain and is_instance_valid(g) and absf(g.base_level - level) < 0.5:
			return g
	return null


## Leaves the current world and builds a new one. With no map_path the
## world comes from a fresh random seed of the given size.
## options: more for the session ("random": true makes a new editor map
## start from a random island instead of empty sky).
func start(mode: String, map_path := "", size := 384, new_seed := true, map_data := {}, options := {}) -> void:
	session = {"mode": mode, "map_path": map_path, "size": size, "map_data": map_data}
	session.merge(options)
	if new_seed:
		world_seed = randi()
	village = null
	day_cycle = null
	# (Up at once: the old world stays in view until the new one starts.)
	loading = true
	show_loading(0.0, "", _loading_title(mode, map_path))
	get_tree().reload_current_scene()


## The big line on the loading screen for a world.
func _loading_title(mode: String, map_path := "") -> String:
	if mode == "menu":
		return "SpriteSquirter"
	if session.has("save"):
		return "Loading your game"
	if map_path != "":
		return "Loading %s" % map_path.get_file().get_basename().capitalize()
	return "Opening the map editor" if mode == "editor" else "Making a random island"


## The point on the ground under a screen position, or null.
func pick_ground(screen_pos: Vector2, minis := true, with_bridges := false) -> Variant:
	picked_ground = null
	if not is_instance_valid(camera_rig) or not is_instance_valid(terrain):
		return null
	var cam := camera_rig.camera
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	# The nearest land the ray meets, on any ground (0.79).
	var best: Variant = null
	var best_d := INF
	var all: Array[Ground] = []
	all.assign(grounds if not grounds.is_empty() else [terrain])
	if minis:
		all.append_array(sky_grounds)
	if with_bridges:
		all.append_array(bridges)
	for g in all:
		if not is_instance_valid(g):
			continue
		var hit: Variant = g.raycast(from, dir)
		if hit != null and from.distance_to(hit) < best_d:
			best = hit
			best_d = from.distance_to(hit)
			picked_ground = g
	return best


## Shakes the camera. The shake fades with distance from `at`.
func shake(amount: float, at: Vector3) -> void:
	if is_instance_valid(camera_rig):
		camera_rig.add_shake(amount, at)


## Tells every villager within `radius` of `pos` to run away from it.
func alarm(pos: Vector3, radius: float) -> void:
	for node in get_tree().get_nodes_in_group("villagers"):
		var v := node as Villager
		if v and v.global_position.distance_to(pos) < radius:
			v.flee(pos)
