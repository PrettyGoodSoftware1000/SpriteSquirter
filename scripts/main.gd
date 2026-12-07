extends Node3D
## Entry point. Builds the world for the current session (see Game.session)
## and hands it to the matching controller:
##   "menu"    MainMenu: a random island behind the title menu
##   "play"    PlayMode: the game, on a random island or a saved map
##   "editor"  EditorMode: the map editor
##   "test"    TestEnvironment: a new model on its own, no island
##
## A world comes from a saved map file when session.map_path is set, and
## otherwise from Game.world_seed at the size in session.size.
##
## It is built a step at a time behind the loading screen (0.85), a frame
## between steps so the bar moves; nothing in the new world runs
## (_process) until it is all there. Game.loading is true until then.

var terrain: Terrain
var atmosphere: Atmosphere
var camera_rig: RtsCamera


func _ready() -> void:
	var mode: String = Game.session.mode
	if mode == "test":
		# No island: just the model, its lights and the camera.
		Game.loading = false
		Game.hide_loading()
		Game.world_root = self
		Game.terrain = null
		Game.grounds = []
		var test := TestEnvironment.new()
		test.name = "Controller"
		add_child(test)
		return
	Game.loading = true
	process_mode = Node.PROCESS_MODE_DISABLED
	await _step(0.02, "Reading the map" if Game.session.map_path != "" else "Getting started", Game._loading_title(mode, Game.session.map_path))
	var map := {}
	if not Game.session.get("map_data", {}).is_empty():
		map = Game.session.map_data
	elif Game.session.map_path != "":
		map = MapData.load_map(Game.session.map_path)
		if map.is_empty():
			push_warning("Falling back to a random island")
	Terrain.configure(int(map.size) if not map.is_empty() else int(Game.session.size))
	# A map from the editor brings its own nature palette.
	Art.set_palette(int(map.get("palette", Game.palette_index)) if not map.is_empty() else Game.palette_index)
	Grass.density = Grass.DENSITY_LEVELS[Game.grass_level]
	Game.world_root = self

	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	# The map editor is always at noon (the first mood, "Meadow day").
	atmosphere.set_mood(0 if Game.session.get("mode", "") == "editor" else Game.mood_index, 0.0)

	var effects := Effects.new()
	effects.name = "Effects"
	add_child(effects)
	Game.effects = effects

	var fire := FireSystem.new()
	fire.name = "Fires"
	add_child(fire)
	Game.fire = fire

	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	Game.terrain = terrain
	Game.grounds = [terrain]
	Game.sky_grounds = Game.sky_grounds.filter(func(s: SkyIsland) -> bool: return is_instance_valid(s) and s.is_inside_tree())
	if not Game.ground_added.is_connected(_on_ground_added):
		Game.ground_added.connect(_on_ground_added)

	# What the controller needs to know about the world it was given.
	var info := {"name": "Random island", "starts": PackedVector2Array(), "caves": [], "from_map": false}
	if not map.is_empty():
		var levels: Array = map.get("grounds", [])
		await _step(0.08, "Shaping the islands")
		terrain.load_map(map)
		# Islands at other heights (0.79): one upper ground for each level.
		for k in levels.size():
			await _step(0.08 + 0.4 * (k + 1) / (levels.size() + 1), "Shaping the islands (%d of %d)" % [k + 2, levels.size() + 1])
			var gd: Dictionary = levels[k]
			Game.add_ground(float(gd.get("base_level", 0.0)), gd)
		await _step(0.5, "Planting trees and rocks, digging caves, laying bridges")
		# (A saved game brings its own goblins.)
		WorldPopulator.populate_from_map(self, terrain, map, mode == "play" and not Game.session.has("save"))
		info = {"name": map.name, "starts": map.starts, "start_heights": map.get("start_heights", PackedFloat32Array()), "caves": map.caves, "paths": map.get("paths", []), "path_pieces": map.get("path_pieces", []), "from_map": true, "path": Game.session.map_path,
			"unsaved": not Game.session.get("map_data", {}).is_empty()}
	elif mode == "editor":
		# A new map is empty sky (0.78), or a random island if asked for.
		if Game.session.get("random", false):
			await _step(0.1, "Shaping the island")
			terrain.generate(Game.world_seed, false)
			await _step(0.5, "Planting trees and rocks")
			WorldPopulator.populate_nature(self, terrain, Game.world_seed)
		else:
			terrain.generate_blank()
			info["blank"] = true
		info.name = ""
	else:
		await _step(0.1, "Shaping the island")
		terrain.generate(Game.world_seed, true)
		await _step(0.5, "Planting trees and rocks, building villages")
		info.merge(WorldPopulator.populate(self, terrain, Game.world_seed), true)
	await _step(0.75, "Setting up the view")

	camera_rig = RtsCamera.new()
	camera_rig.name = "CameraRig"
	camera_rig.bounds = Terrain.HALF
	camera_rig.zoom_max = 230.0 * maxf(Terrain.SCALE, 1.0)
	add_child(camera_rig)
	Game.camera_rig = camera_rig
	# The view starts at the first island's height (0.82; zooming moves it to
	# the land in view, 0.84).
	camera_rig.height = RtsCamera.first_island_height(terrain)
	camera_rig.focus_on(Vector3(0.0, camera_rig.height, 0.0), true)
	terrain.changed.connect(_on_terrain_changed.bind(terrain))

	await _step(0.8, "Founding the villages" if mode == "play" else ("Opening the editor" if mode == "editor" else "Nearly there"))
	var controller: Node
	match mode:
		"play":
			var play := PlayMode.new()
			play.setup(info, atmosphere)
			controller = play
		"editor":
			var editor := EditorMode.new()
			editor.setup(info)
			controller = editor
		_:
			controller = MainMenu.new()
			camera_rig.auto_orbit = 0.04
			camera_rig.set_zoom(150.0 * Terrain.SCALE, true)
	controller.name = "Controller"
	add_child(controller)
	await _step(0.95, "Nearly there")
	process_mode = Node.PROCESS_MODE_INHERIT
	# (A frame or two for the first look at it to be drawn.)
	await get_tree().process_frame
	await get_tree().process_frame
	Game.loading = false
	Game.hide_loading()


## The loading screen at `share`, saying `what`, and a frame for it to be
## drawn before the next step.
func _step(share: float, what: String, title := "") -> void:
	Game.show_loading(share, what, title)
	await get_tree().process_frame


func _on_ground_added(g: Terrain) -> void:
	if is_ancestor_of(g):
		g.changed.connect(_on_terrain_changed.bind(g))


func _on_terrain_changed(center: Vector3, radius: float, ground: Terrain) -> void:
	# Keep buildings, trees and rocks sitting on the ground after it is
	# reshaped (only those standing on that ground).
	for node in get_tree().get_nodes_in_group("grounded"):
		var d := node as Node3D
		var flat := Vector2(d.global_position.x - center.x, d.global_position.z - center.z).length()
		if flat < radius + 6.0 and (Game.grounds.size() == 1 or Game.terrain_at(d.global_position + Vector3.UP * 3.0) == ground):
			d.global_position.y = ground.get_height(d.global_position.x, d.global_position.z)
