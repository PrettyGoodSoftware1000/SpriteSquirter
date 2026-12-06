class_name EditorMode
extends Node3D
## The map editor. Shape the island (sculpt it, grow new land, paint sand,
## grass and water), place start locations and goblin caves, plant or clear
## trees and rocks, then save the map for play.
## Maps never get buildings: villagers build those during the game.
##
## A new map starts as empty sky (0.78; or, with "Random island", from a
## random island of the chosen size without villages): put islands down
## with Place island (hills, trees and rocks as you choose, any diameter)
## and mini islands with Place mini island (any size, at any height, a
## plain grass top to plant trees and rocks on), and join islands with
## Bridge (0.80: drag from land to land; everyone walks them). A saved map is loaded as
## it was left. The map also keeps the nature palette chosen here, and is
## played in it.
##
## Ctrl + mouse wheel changes the brush size, and Ctrl+Z undoes the last
## change (each click or stroke is one change; see _begin_undo()).

enum Tool { RAISE, LOWER, FLATTEN, SMOOTH, LAND, SAND, GRASS, WATER, START, CAVE, TREES, ROCKS, ERASE, CUT, PATH, ISLAND, MINI, BRIDGE }

## Keys 1-9 and 0 pick the first ten tools.
const TOOL_NAMES := ["Raise", "Lower", "Flatten", "Smooth", "Expand island", "Sand", "Grass", "Water",
	"Start location", "Gooblin cave", "Trees", "Rocks", "Erase", "Cut cliff", "Gooblin path", "Place island", "Place mini island", "Bridge"]
const TOOL_HINTS := [
	"Hold left mouse to raise the ground.",
	"Hold left mouse to dig the ground down. Water next to it flows in.",
	"Hold left mouse to flatten to the height where you first clicked.",
	"Hold left mouse to smooth bumps.",
	"Hold left mouse and draw out over the sky to grow the island any shape you like, at the height where you started (2.4 m when you start in the sky). At the edge of the map you are asked about making the map bigger.",
	"Hold left mouse to paint sand.",
	"Hold left mouse to paint grass. It clears sand, stone and dirt, and fills in water.",
	"Hold left mouse to flood the ground with water at the height where you first clicked. The ground is flattened under it, with a bank round it.",
	"Click to place a start location (up to 8). Players pick one when the game begins.",
	"Click to place a gooblin cave. R / Shift+R turn it. Gooblins live there.",
	"Hold left mouse to plant trees inside the brush. Trees give lumber.",
	"Click or hold to place rocks. Rocks give stone.",
	"Hold left mouse to remove trees, rocks, start locations and caves inside the brush.",
	"Click on low ground and drag into a hill: everything under the brush is sliced down to the height where you clicked, leaving a sheer cliff nobody can climb.",
	"Draw the way the gooblins take: press at a gooblin cave or a start location and drag to the other, or to one end of a bridge, and let go: the path is put down. The bridge carries it across; press at the bridge's other end and draw on to a start location, a cave or another bridge. Faint paths do not yet join a cave to a start. Right-click (or Shift+click) a path to remove it.",
	"Click to put down a floating island, the size of the outline (Ctrl + wheel or type the diameter). Generate hills, trees and rocks as you like. Land already there stays. After the first, choose each island's height: type it, or hold Shift, press the mouse and drag up or down (it is put down when you let go). A higher or lower island may hang over another, at least 8 m clear of it (the outline turns red when it is too close).",
	"Click to put down a mini island, its top at the height shown: type it, or hold Shift, press the mouse and drag up or down (it is put down when you let go). Ctrl + wheel or type its diameter. Plant trees and rocks on it with those tools. Right-click one to remove it.",
	"Press the mouse on land and drag to land on another island (or elsewhere on this one): a wide plank bridge is put down when you let go. Villagers, gooblins and walking creatures cross bridges; without one they cannot get from island to island. No steeper than 45 degrees (the outline turns red). Ctrl + wheel or type the width. Right-click a bridge to remove it.",
]
## The Place island tool's diameter: at first a small island's (Terrain
## ISLAND_RADIUS on a small map), and as small as it can be.
const ISLAND_DEFAULT := 174.0
const ISLAND_MIN := 30.0
## The height a Place island island's ground starts at (as a random one's rim).
const ISLAND_LEVEL := 2.4
## How far apart (up and down) islands over one another must be (0.79).
const MIN_ISLAND_GAP := 8.0
## How far a mini island rises (metres) for each pixel of a Shift drag.
const HEIGHT_PER_PIXEL := 0.15
## The colours of the goblin paths, in turn.
const PATH_COLORS := [Color(1.0, 0.3, 0.25), Color(0.3, 0.7, 1.0), Color(1.0, 0.85, 0.2), Color(0.5, 1.0, 0.4), Color(1.0, 0.45, 0.9),
	Color(0.3, 1.0, 0.9), Color(1.0, 0.6, 0.2), Color(0.7, 0.5, 1.0)]
## A path's ends must be this near a cave and a start location.
const PATH_SNAP := 30.0
## A path stroke ending (or starting) this near a bridge's end (0.82) goes
## over the bridge (plus half the bridge's width).
const BRIDGE_SNAP := 8.0
const BRUSH_MIN := 3.0
const BRUSH_MAX := 30.0
const START_SPACING := 14.0
const CAVE_SPACING := 30.0
## Metres of sky added on each side when the map square grows.
const GROW_BY := 64
## Undo keeps a copy of the whole map for each change, as many as fit in
## about this much memory (between 5 and 30 of them).
const UNDO_MEMORY := 160 * 1024 * 1024

var tool: Tool = Tool.START
var brush_radius := 8.0
var hud: EditorHud

var _info := {}
var _map_name := ""
var _loaded_path := ""
var _cave_facing := 0.0
var _cursor_hit: Variant = null
var _painting := false
var _flatten_height := 0.0
var _water_level := 0.0
var _land_height := 2.4
var _asked_edge := false
var _paint_timer := 0.0
var _ring: GroundRing
var _cave_ghost: Node3D
var _ghost_material := StandardMaterial3D.new()
var _dirty := false
var _confirm := ""
var _rng := RandomNumberGenerator.new()
## The gooblin paths as drawn (0.84): each piece runs between two of a
## gooblin cave, a start location and an end of a bridge, and a bridge joins
## the pieces at its two ends by itself. The ways the gooblins take (each
## from a cave to a start, the map's "paths") are worked out from them:
## _routes().
var _pieces: Array[PackedVector2Array] = []
## The path being drawn.
var _stroke := PackedVector2Array()
var _drawing := false
## Pieces on a way from a cave to a start (by index), as _routes() last
## found them.
var _on_route := {}
## The most ways the pieces make (more are left out).
const MAX_ROUTES := 64
var _path_mesh := ImmediateMesh.new()
var _path_view: MeshInstance3D
## Copies of the map from before each change, oldest first.
var _undo: Array[Dictionary] = []
## The map as it was when the mouse went down: kept once it changes.
var _pending_undo := {}
## True while an undo puts the map back (which is not itself a change).
var _restoring := false
## The island tools (0.78): the next island's and mini island's diameter,
## the mini island's height, its ghost, and a Shift drag of its height
## (where it started: the mouse's y, the height, and the spot).
var island_diameter := ISLAND_DEFAULT
var mini_diameter := SkyIsland.DEFAULT_DIAMETER
var mini_height := 25.0
## The next island's height (0.79), above (or below) the standard level of
## the first: 0 puts it into the base ground, anything else into an upper
## ground at that height (Game.add_ground()).
var island_height := 0.0
## The ground the tools work on: the one under the mouse (held while a
## stroke lasts).
var _ground: Terrain
## A second outline, on the ground under an island about to be put down.
var _shadow_ring: GroundRing
var _mini_ghost: SkyIsland
var _height_drag: Variant = null
## The mini island under the mouse (planting trees and rocks on it), or null.
var _sky_hit: SkyIsland
## The Bridge tool (0.80): the next bridge's width, where the drag began
## (on land) or null, the outline drawn while dragging, and a bridge (not
## in the world) to work its deck out with.
var bridge_width := IslandBridge.DEFAULT_WIDTH
var _bridge_from: Variant = null
var _bridge_mesh := ImmediateMesh.new()
var _bridge_view: MeshInstance3D
var _bridge_plan := IslandBridge.new()


func setup(info: Dictionary) -> void:
	_info = info


func _ready() -> void:
	_rng.randomize()
	_map_name = _info.name if _info.name != "" else "My island"
	_loaded_path = _info.get("path", "")
	var starts: PackedVector2Array = _info.starts
	for p in starts:
		_add_start(p)
	_set_pieces(_info.get("path_pieces", []), _info.get("paths", []))
	_ring = GroundRing.new()
	add_child(_ring)
	_shadow_ring = GroundRing.new()
	add_child(_shadow_ring)
	_ground = Game.terrain
	_path_view = MeshInstance3D.new()
	_path_view.mesh = _path_mesh
	var path_material := StandardMaterial3D.new()
	path_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	path_material.vertex_color_use_as_albedo = true
	path_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	path_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	path_material.no_depth_test = true
	_path_view.material_override = path_material
	_path_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_path_view.visible = false
	add_child(_path_view)
	_bridge_view = MeshInstance3D.new()
	_bridge_view.mesh = _bridge_mesh
	_bridge_view.material_override = path_material
	_bridge_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_bridge_view)
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.albedo_color = Color(0.4, 1.0, 0.5, 0.4)

	hud = EditorHud.new()
	add_child(hud)
	hud.tool_selected.connect(func(t: int) -> void: _set_tool(t as Tool))
	hud.save_requested.connect(_save)
	hud.play_requested.connect(_play)
	hud.menu_requested.connect(_leave.bind("menu", Terrain.SIZE))
	hud.new_requested.connect(func(size: int, random: bool) -> void: _leave("editor", size, random))
	hud.island_size_typed.connect(func(v: float) -> void: _set_island_size(v))
	hud.island_height_typed.connect(func(v: float) -> void:
		if tool == Tool.ISLAND:
			island_height = v
		else:
			mini_height = v)
	hud.name_changed.connect(func(text: String) -> void:
		_map_name = text
		_confirm = "")
	hud.expand_requested.connect(_expand)
	hud.palette_selected.connect(_set_palette)
	# A map grown in memory (see _expand) has not been saved yet.
	_dirty = _info.get("unsaved", false)
	hud.set_map(_map_name, Terrain.SIZE)
	hud.set_brush(brush_radius)
	hud.set_palette(Art.palette_index)
	for g in Game.grounds:
		_watch_ground(g)
	Game.ground_added.connect(_watch_ground)
	Game.camera_rig.set_zoom(150.0 * Terrain.SCALE, true)
	_set_tool(Tool.START)
	if _info.get("blank", false):
		# Empty sky: the first thing to do is put down an island.
		_set_tool(Tool.ISLAND)
		hud.set_status("Empty sky. Put down the first island with Place island (or pick Random island and start a new map).")
	_update_counts()


## Any change to a ground's land marks the map changed (and keeps the undo step).
func _watch_ground(g: Terrain) -> void:
	g.changed.connect(func(_c: Vector3, _r: float) -> void:
		if not _restoring:
			_dirty = true
			_keep_undo())


func _process(delta: float) -> void:
	var mouse := get_viewport().get_mouse_position()
	_cursor_hit = Game.pick_ground(mouse, false)
	if not _painting or not is_instance_valid(_ground):
		_ground = Game.picked_ground as Terrain if Game.picked_ground is Terrain else Game.terrain
	_sky_hit = null
	if tool == Tool.LAND and (_cursor_hit == null or not _ground._land((_cursor_hit as Vector3).x, (_cursor_hit as Vector3).z)):
		_cursor_hit = _plane_hit(mouse, _land_height)
	elif tool == Tool.ISLAND:
		_cursor_hit = _island_spot(mouse)
	elif tool == Tool.MINI:
		_cursor_hit = _mini_spot(mouse)
	elif tool in [Tool.TREES, Tool.ROCKS, Tool.ERASE]:
		_pick_sky_island(mouse)
	elif tool == Tool.BRIDGE and _bridge_from != null and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		# Let go: the bridge is put down (if it can be).
		var from: Vector3 = _bridge_from
		_bridge_from = null
		_place_bridge(from, _cursor_hit)
	_painting = _painting and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if _drawing and not _painting:
		_finish_path()
	if _painting and _cursor_hit != null:
		_paint(_cursor_hit, delta)
	_update_preview()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		var number := key.physical_keycode - KEY_1
		if key.physical_keycode == KEY_0:
			number = 9
		if number >= 0 and number < 10:
			_set_tool(number as Tool)
			return
		match key.physical_keycode:
			KEY_BRACKETLEFT:
				brush_radius = clampf(brush_radius - 1.5, BRUSH_MIN, BRUSH_MAX)
				hud.set_brush(brush_radius)
			KEY_BRACKETRIGHT:
				brush_radius = clampf(brush_radius + 1.5, BRUSH_MIN, BRUSH_MAX)
				hud.set_brush(brush_radius)
			KEY_R:
				_cave_facing += (-PI if key.shift_pressed else PI) / 8.0
			KEY_S:
				if key.ctrl_pressed:
					_save()
			KEY_Z:
				if key.ctrl_pressed:
					undo()
		return
	var button := event as InputEventMouseButton
	if button and button.pressed and button.ctrl_pressed and tool in [Tool.ISLAND, Tool.MINI, Tool.BRIDGE] \
			and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		# Ctrl + wheel: the island's diameter, or the bridge's width.
		var up := button.button_index == MOUSE_BUTTON_WHEEL_UP
		var step := 8.0 if tool == Tool.ISLAND else (1.0 if tool == Tool.BRIDGE else 2.0)
		var now := island_diameter if tool == Tool.ISLAND else (bridge_width if tool == Tool.BRIDGE else mini_diameter)
		_set_island_size(now + (step if up else -step))
		get_viewport().set_input_as_handled()
		return
	if button and button.pressed and button.ctrl_pressed \
			and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		# Ctrl + wheel changes the brush size (the camera leaves it alone).
		var grow := 1.5 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1.5
		brush_radius = clampf(brush_radius + grow, BRUSH_MIN, BRUSH_MAX)
		hud.set_brush(brush_radius)
		get_viewport().set_input_as_handled()
		return
	if button and button.pressed:
		# Clicking the world leaves the name box, so WASD moves the camera again.
		get_viewport().gui_release_focus()
	if button and button.pressed and button.button_index == MOUSE_BUTTON_LEFT and _cursor_hit != null:
		_on_click(_cursor_hit)
	elif button and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and tool == Tool.PATH and _cursor_hit != null:
		# Right-click a goblin path to remove it.
		_begin_undo()
		_remove_path(_cursor_hit)
	elif button and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and tool == Tool.MINI:
		# Right-click a mini island to remove it (and what is on it).
		_pick_sky_island(get_viewport().get_mouse_position())
		if _sky_hit != null:
			_begin_undo()
			_remove_mini(_sky_hit)
	elif button and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and tool == Tool.BRIDGE:
		# Right-click a bridge to remove it.
		Game.pick_ground(get_viewport().get_mouse_position(), false, true)
		if Game.picked_ground is IslandBridge:
			_begin_undo()
			# Gooblin paths to its ends go too.
			var br := Game.picked_ground as IslandBridge
			var before := _pieces.size()
			_remove(br)
			_prune_pieces()
			var dropped := before - _pieces.size()
			_changed()
			_draw_paths()
			hud.set_status("Bridge removed%s." % ("" if dropped == 0 else (", and the gooblin path%s over it" % ("" if dropped == 1 else "s"))))


func _set_tool(t: Tool) -> void:
	tool = t
	_painting = false
	_drawing = false
	_path_view.visible = t == Tool.PATH
	if t == Tool.PATH:
		_draw_paths()
	hud.set_tool(t, TOOL_HINTS[t])
	if t == Tool.CAVE and _cave_ghost == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		_cave_ghost = BuildingFactory.create_cave(rng)
		_cave_ghost.remove_from_group("grounded")
		add_child(_cave_ghost)
		BuildingFactory.make_ghost(_cave_ghost, _ghost_material)
		for child in _cave_ghost.get_children():
			if child is FireEmitter:
				child.queue_free()
	elif t != Tool.CAVE and _cave_ghost != null:
		_cave_ghost.queue_free()
		_cave_ghost = null
	if t == Tool.MINI and _mini_ghost == null:
		_mini_ghost = SkyIsland.new()
		_mini_ghost.ghost = true
		_mini_ghost.diameter = mini_diameter
		_mini_ghost.seed_value = 7
		_mini_ghost.ready.connect(func() -> void: _mini_ghost.build(_ghost_material))
		add_child(_mini_ghost)
		_mini_ghost.remove_from_group("sky_islands")
	elif t != Tool.MINI and _mini_ghost != null:
		_mini_ghost.queue_free()
		_mini_ghost = null
	_height_drag = null
	_bridge_from = null
	_bridge_mesh.clear_surfaces()
	match t:
		Tool.ISLAND:
			# (The first island goes at the standard level: no height to choose.)
			hud.show_island_options("island", island_diameter, ISLAND_MIN, _island_max(), island_height, _any_land())
		Tool.MINI:
			hud.show_island_options("mini", mini_diameter, SkyIsland.MIN_DIAMETER, SkyIsland.MAX_DIAMETER, mini_height)
		Tool.BRIDGE:
			hud.show_island_options("bridge", bridge_width, IslandBridge.MIN_WIDTH, IslandBridge.MAX_WIDTH, 0.0)
		_:
			hud.show_island_options("", 0.0, 0.0, 1.0, 0.0)


func _on_click(p: Vector3) -> void:
	_begin_undo()
	match tool:
		Tool.START:
			_place_start(p)
		Tool.CAVE:
			_place_cave(p)
		Tool.ISLAND:
			if Input.is_key_pressed(KEY_SHIFT) and _any_land():
				# Shift + drag: up or down first, put down on letting go.
				_height_drag = [get_viewport().get_mouse_position().y, island_height, p]
			else:
				_place_island(p)
		Tool.MINI:
			if Input.is_key_pressed(KEY_SHIFT):
				# Shift + drag: up or down first, put down on letting go.
				_height_drag = [get_viewport().get_mouse_position().y, mini_height, p]
			else:
				_place_mini(p)
		Tool.BRIDGE:
			if Game.terrain_at(p + Vector3.UP).is_inside(p.x, p.z):
				_bridge_from = p
			else:
				hud.set_status("Start a bridge on land.")
		_:
			_painting = true
			_flatten_height = p.y
			_paint_timer = 0.0
			match tool:
				Tool.ROCKS:
					_plant_rock(p)
				Tool.PATH:
					if Input.is_key_pressed(KEY_SHIFT):
						_painting = false
						_remove_path(p)
					else:
						_drawing = true
						_stroke = PackedVector2Array([Vector2(p.x, p.z)])
				Tool.WATER:
					var level := _ground.water_level_at(p.x, p.z)
					_water_level = level if level != Terrain.NO_WATER else p.y
				Tool.LAND:
					_asked_edge = false
					_land_height = p.y if _ground._land(p.x, p.z) else _ground.base_level + 2.4


# --- Tools --------------------------------------------------------------------

func _paint(p: Vector3, delta: float) -> void:
	match tool:
		Tool.RAISE, Tool.LOWER, Tool.FLATTEN, Tool.SMOOTH:
			_ground.sculpt(int(tool) as Terrain.Brush, p, brush_radius, delta, _flatten_height)
		Tool.SAND:
			_ground.paint_sand(p, brush_radius, 3.0 * delta)
			_changed()
		Tool.GRASS:
			_ground.paint_grass(p, brush_radius, 3.0 * delta)
			_changed()
		Tool.WATER:
			_ground.paint_water(p, brush_radius, _water_level)
		Tool.LAND:
			var limit := Terrain.HALF - Terrain.EDGE_MARGIN
			var hit_edge := absf(p.x) > limit or absf(p.z) > limit
			hit_edge = _ground.paint_land(p, brush_radius, _land_height) or hit_edge
			if hit_edge and not _asked_edge:
				_asked_edge = true
				_painting = false
				_ask_expand()
		Tool.TREES:
			_paint_timer -= delta
			while _paint_timer <= 0.0:
				_paint_timer += 0.05
				_plant_tree(p)
		Tool.ROCKS:
			_paint_timer -= delta
			if _paint_timer <= -0.3:
				_paint_timer = 0.0
				_plant_rock(p)
		Tool.ERASE:
			_erase(p)
		Tool.CUT:
			_ground.apply_brush(p, brush_radius, Terrain.Brush.CUT, 1.0, _flatten_height)
		Tool.PATH:
			var at := Vector2(p.x, p.z)
			if _drawing and at.distance_to(_stroke[_stroke.size() - 1]) > 4.0:
				_stroke.append(at)
				_draw_paths()


# --- Goblin paths ---------------------------------------------------------------

## The mouse was let go: the stroke is put down as a piece of path if it
## runs between two of a gooblin cave, a start location and the end of a
## bridge (0.84). A bridge carries the path across by itself; the next
## piece is drawn on from its other end.
func _finish_path() -> void:
	_drawing = false
	var stroke := _stroke
	_stroke = PackedVector2Array()
	if stroke.size() < 2:
		_draw_paths()
		return
	var first := _path_end(stroke[0])
	var tail := _path_end(stroke[stroke.size() - 1])
	var problem := ""
	if first.kind == "" or tail.kind == "":
		problem = "A gooblin path runs between gooblin caves, start locations and the ends of bridges: start and end it at one (within %d m of a cave or start, or at a bridge's end)." % int(PATH_SNAP)
	elif (first.at as Vector2).distance_to(tail.at) < 1.0 or (first.kind == "bridge" and tail.kind == "bridge" and (first.exit as Vector2).distance_to(tail.at) < 1.0):
		problem = "That path goes nowhere: draw it on to a start location, a gooblin cave or another bridge."
	elif first.kind == tail.kind and first.kind != "bridge":
		problem = "A gooblin path joins a gooblin cave to a start location (over bridges if need be), not two %s." % ("caves" if first.kind == "cave" else "start locations")
	if problem != "":
		hud.set_status(problem)
		_draw_paths()
		return
	stroke[0] = first.at
	stroke[stroke.size() - 1] = tail.at
	var routes_before := _routes().size()
	_pieces.append(stroke)
	_changed()
	var routes := _routes().size()
	if routes > routes_before:
		hud.set_status("Gooblin path put down: gooblins from that cave follow it to that start location (%d way%s in all)." % [routes, "" if routes == 1 else "s"])
	elif tail.kind == "bridge" or first.kind == "bridge":
		hud.set_status("Path put down up to the bridge, and over it. Press at the bridge's other end and draw on to a start location, a gooblin cave or another bridge.")
	else:
		hud.set_status("Path put down. It does not join a gooblin cave to a start location yet (it shows faint until it does).")
	_draw_paths()


## Sets the pieces from a map: its "path_pieces" (0.84), or for an older map
## its paths, cut where they cross bridges.
func _set_pieces(pieces: Array, paths: Array) -> void:
	_pieces.clear()
	for piece: PackedVector2Array in pieces:
		_pieces.append(piece)
	if not pieces.is_empty():
		return
	for path: PackedVector2Array in paths:
		for piece in _path_pieces(path):
			var known := false
			for other in _pieces:
				if _same_ends(piece, other):
					known = true
					break
			if not known:
				_pieces.append(piece)


static func _same_ends(p: PackedVector2Array, q: PackedVector2Array) -> bool:
	var p0 := p[0]
	var p1 := p[p.size() - 1]
	var q0 := q[0]
	var q1 := q[q.size() - 1]
	return (p0.distance_to(q0) < 1.0 and p1.distance_to(q1) < 1.0) or (p0.distance_to(q1) < 1.0 and p1.distance_to(q0) < 1.0)


## What is at a piece's end `p`: "cave", "start", "bridge" or "" (gone).
func _point_kind(p: Vector2) -> String:
	for group: String in ["caves", "start_markers"]:
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			if Vector2(n.global_position.x, n.global_position.z).distance_to(p) < 1.0:
				return "cave" if group == "caves" else "start"
	return "bridge" if _bridge_at(p) != null else ""


## The bridge with an end at `p` (within a metre), or null.
func _bridge_at(p: Vector2) -> IslandBridge:
	for br in Game.bridges:
		if is_instance_valid(br) and br.is_inside_tree():
			for end: Vector3 in [br.a, br.b]:
				if Vector2(end.x, end.z).distance_to(p) < 1.0:
					return br
	return null


## Takes away the pieces with an end at nothing any more (a cave, start or
## bridge removed).
func _prune_pieces() -> void:
	for k in range(_pieces.size() - 1, -1, -1):
		var piece := _pieces[k]
		if _point_kind(piece[0]) == "" or _point_kind(piece[piece.size() - 1]) == "":
			_pieces.remove_at(k)


## The ways the gooblins take: from each cave along the pieces, across the
## bridges at their ends, to a start location; every way that does not use
## a piece or a bridge twice (at most MAX_ROUTES). A bridge crossing is two
## points in a row, its two ends (as before 0.84). Notes the pieces used in
## `_on_route`.
func _routes() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	_on_route = {}
	for node in get_tree().get_nodes_in_group("caves"):
		var c := node as Node3D
		var at := Vector2(c.global_position.x, c.global_position.z)
		_walk(at, PackedVector2Array([at]), {}, out)
	return out


func _walk(at: Vector2, way: PackedVector2Array, used: Dictionary, out: Array[PackedVector2Array]) -> void:
	for k in _pieces.size():
		if out.size() >= MAX_ROUTES:
			return
		if used.has(k):
			continue
		var piece := _pieces[k]
		var pts := piece.duplicate()
		if piece[piece.size() - 1].distance_to(at) < 1.0:
			pts.reverse()
		elif piece[0].distance_to(at) >= 1.0:
			continue
		var end := pts[pts.size() - 1]
		pts.remove_at(0)
		var next := way.duplicate()
		next.append_array(pts)
		used[k] = true
		match _point_kind(end):
			"start":
				out.append(next)
				for u: Variant in used:
					if u is int:
						_on_route[u] = true
			"bridge":
				var br := _bridge_at(end)
				var crossed := "bridge %d" % br.get_instance_id()
				if not used.has(crossed):
					var far := br.other_end(end)
					used[crossed] = true
					next.append(Vector2(far.x, far.z))
					_walk(Vector2(far.x, far.z), next, used, out)
					used.erase(crossed)
		used.erase(k)


## What the end of a path stroke at `p` meets: {"kind": "cave", "start",
## "bridge" or "", "at": the point it snaps to, "exit": for a bridge, its
## other end}. The nearest wins.
func _path_end(p: Vector2) -> Dictionary:
	var out := {"kind": "", "at": p, "exit": p}
	var best := INF
	for group: String in ["caves", "start_markers"]:
		var q: Variant = _near(p, group)
		if q != null and (q as Vector2).distance_to(p) < best:
			best = (q as Vector2).distance_to(p)
			out = {"kind": "cave" if group == "caves" else "start", "at": q, "exit": q}
	for br in Game.bridges:
		if not is_instance_valid(br):
			continue
		for end: Vector3 in [br.a, br.b]:
			var q := Vector2(end.x, end.z)
			var d := q.distance_to(p)
			if d < BRIDGE_SNAP + br.width * 0.5 and d < best:
				best = d
				var far := br.other_end(q)
				out = {"kind": "bridge", "at": q, "exit": Vector2(far.x, far.z)}
	return out


## The nearest member of `group` to `p` (as its ground position), if it is
## within PATH_SNAP.
func _near(p: Vector2, group: String) -> Variant:
	var best: Variant = null
	var best_d := PATH_SNAP
	for node in get_tree().get_nodes_in_group(group):
		var q := Vector2((node as Node3D).global_position.x, (node as Node3D).global_position.z)
		if q.distance_to(p) < best_d:
			best_d = q.distance_to(p)
			best = q
	return best


func _remove_path(p: Vector3) -> void:
	var at := Vector2(p.x, p.z)
	var best := -1
	var best_d := 5.0
	for k in _pieces.size():
		var piece := _pieces[k]
		for j in piece.size() - 1:
			var d := Geometry2D.get_closest_point_to_segment(at, piece[j], piece[j + 1]).distance_to(at)
			if d < best_d:
				best_d = d
				best = k
	if best >= 0:
		_pieces.remove_at(best)
		_changed()
		_draw_paths()
		hud.set_status("Gooblin path removed.")


## The ways from caves to start locations, for the map (see _routes()).
func _valid_paths() -> Array[PackedVector2Array]:
	_prune_pieces()
	return _routes()


## Draws every piece of path as a ribbon on the ground (0.84): the pieces
## that join one another (at caves, starts and over bridges) in one colour,
## strong where they are on a way from a cave to a start and faint where
## they are not yet; over a bridge a ribbon runs along its deck from end to
## end. The stroke being drawn is white.
func _draw_paths() -> void:
	_path_mesh.clear_surfaces()
	_prune_pieces()
	_routes()
	# The pieces that join, by their ends (and bridges join their two ends).
	var parent := {}
	var find := func(key: String) -> String:
		while parent.get(key, key) != key:
			key = parent[key]
		return key
	var join := func(p: Vector2, q: Vector2) -> void:
		var a: String = find.call(_key(p))
		var b: String = find.call(_key(q))
		if a != b:
			parent[a] = b
	for piece in _pieces:
		join.call(piece[0], piece[piece.size() - 1])
	var crossed := {}
	for br in Game.bridges:
		if is_instance_valid(br) and br.is_inside_tree():
			join.call(Vector2(br.a.x, br.a.z), Vector2(br.b.x, br.b.z))
	var color_of := {}
	var ribbons: Array[PackedVector3Array] = []
	var colors: Array[Color] = []
	for k in _pieces.size():
		var piece := _pieces[k]
		var group: String = find.call(_key(piece[0]))
		if not color_of.has(group):
			color_of[group] = PATH_COLORS[color_of.size() % PATH_COLORS.size()]
		var color: Color = color_of[group]
		color.a = 0.85 if _on_route.has(k) else 0.3
		for tip in [piece[0], piece[piece.size() - 1]]:
			var br := _bridge_at(tip)
			if br != null and crossed.get(br, 0.0) < color.a:
				crossed[br] = color.a
				var deck := PackedVector3Array()
				var steps := maxi(4, ceili(br.length() / 3.0))
				for j in steps + 1:
					deck.append(br.point_at(j / float(steps)) + Vector3.UP * 0.35)
				ribbons.append(deck)
				colors.append(color)
		var on_land := PackedVector3Array()
		for q in piece:
			on_land.append(Vector3(q.x, NAN, q.y))
		ribbons.append(on_land)
		colors.append(color)
	if _stroke.size() >= 2:
		var drawn := PackedVector3Array()
		for q in _stroke:
			drawn.append(Vector3(q.x, NAN, q.y))
		ribbons.append(drawn)
		colors.append(Color(1, 1, 1, 0.85))
	for k in ribbons.size():
		var line := ribbons[k]
		_path_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for j in line.size():
			var along := Vector2(line[mini(j + 1, line.size() - 1)].x - line[maxi(j - 1, 0)].x, line[mini(j + 1, line.size() - 1)].z - line[maxi(j - 1, 0)].z).normalized()
			var side := Vector2(-along.y, along.x) * 0.9
			for s: float in [-1.0, 1.0]:
				var q := Vector2(line[j].x, line[j].z) + side * s
				# (On the island on top there: a path may run up onto a higher
				# one. A ribbon over a bridge keeps to its deck.)
				var y := line[j].y if not is_nan(line[j].y) else Game.top_ground_at(q.x, q.y, false).surface_height(q.x, q.y) + 0.5
				_path_mesh.surface_set_color(colors[k])
				_path_mesh.surface_add_vertex(Vector3(q.x, y, q.y))
		_path_mesh.surface_end()


static func _key(p: Vector2) -> String:
	return "%d,%d" % [roundi(p.x), roundi(p.y)]


## `path` cut where it crosses a bridge (from one end straight to the other).
func _path_pieces(path: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var piece := PackedVector2Array()
	for j in path.size():
		piece.append(path[j])
		if j + 1 < path.size() and IslandBridge.joining(path[j], path[j + 1]) != null:
			if piece.size() >= 2:
				out.append(piece)
			piece = PackedVector2Array()
	if piece.size() >= 2:
		out.append(piece)
	return out


# --- Islands and mini islands (0.78) ----------------------------------------------

func _island_max() -> float:
	return float(Terrain.SIZE - Terrain.EDGE_MARGIN * 2)


## The Place island or Place mini island tool's diameter (typed, or Ctrl + wheel).
func _set_island_size(v: float) -> void:
	if tool == Tool.ISLAND:
		island_diameter = clampf(roundf(v), ISLAND_MIN, _island_max())
		hud.set_island_diameter(island_diameter)
	elif tool == Tool.BRIDGE:
		bridge_width = clampf(roundf(v), IslandBridge.MIN_WIDTH, IslandBridge.MAX_WIDTH)
		hud.set_island_diameter(bridge_width)
	elif tool == Tool.MINI:
		mini_diameter = clampf(roundf(v), SkyIsland.MIN_DIAMETER, SkyIsland.MAX_DIAMETER)
		hud.set_island_diameter(mini_diameter)
		if _mini_ghost != null:
			_mini_ghost.diameter = mini_diameter
			_mini_ghost.build(_ghost_material)


## Puts down an island at `p` (Place island): its ground, then trees and
## rocks on it as the checkboxes say. At the standard level it joins the
## base ground; higher or lower (0.79) it goes into the upper ground at that
## height, made if there is none yet.
func _place_island(p: Vector3) -> void:
	var c := Vector2(p.x, p.z)
	var radius := island_diameter * 0.5
	var level := _island_level()
	var ground := _target_ground(level)
	var clash := _height_clash(c, radius, level, ground)
	if clash != "":
		hud.set_status(clash)
		return
	var made := ground == null
	if made:
		ground = Game.add_ground(level)
	var seed_value := _rng.randi()
	var land_before := _land_count()
	var hit_edge := ground.stamp_island(c, radius, hud.island_hills.button_pressed, seed_value)
	if _land_count() == land_before:
		if made:
			Game.remove_ground(ground)
		hud.set_status("There is land all over that spot already.")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 99
	WorldPopulator.populate_island(Game.world_root, ground, c, radius, hud.island_trees.button_pressed,
		hud.island_rocks.button_pressed, rng)
	_changed()
	var where := "" if ground == Game.terrain else ", %s m %s the first" % [str(absf(snappedf(level, 0.5))), "above" if level > 0.0 else "below"]
	hud.set_status("Island put down (%d m across%s). Put down another, or shape it with the other tools." % [roundi(island_diameter), where])
	if not hud.island_height_visible():
		_set_tool(Tool.ISLAND)
	if hit_edge:
		_ask_expand()


## Islands at other heights must keep clear of the land above or below
## them: no closer than MIN_ISLAND_GAP to another ground's land under the
## new island's outline. Returns the problem, or "".
func _height_clash(c: Vector2, radius: float, level: float, ground: Terrain) -> String:
	var rim := level + ISLAND_LEVEL
	for g in Game.grounds:
		if g == ground or not is_instance_valid(g):
			continue
		var step := 4.0
		var x := -radius
		while x <= radius:
			var z := -radius
			while z <= radius:
				if x * x + z * z <= radius * radius and g._land(c.x + x, c.y + z):
					var h := g.get_height(c.x + x, c.y + z)
					if absf(h - rim) < MIN_ISLAND_GAP:
						return "Too close to the island %s it there (%s m): put it at least %d m higher or lower." % [
							"above" if h > rim else "below", str(snappedf(absf(h - rim), 0.5)), roundi(MIN_ISLAND_GAP)]
				z += step
			x += step
	return ""


## The ground an island at `level` joins: the base at the standard level,
## else the upper ground there (null if there is none yet).
func _target_ground(level: float) -> Terrain:
	return Game.terrain if absf(level) < 0.25 else Game.ground_at_level(level)


## The height the next island goes at (the first at the standard level).
func _island_level() -> float:
	return island_height if _any_land() else 0.0


func _any_land() -> bool:
	for g in Game.grounds:
		if is_instance_valid(g) and g.island.has(1):
			return true
	return false


func _land_count() -> int:
	var count := 0
	for g in Game.grounds:
		if is_instance_valid(g):
			count += g.island.count(1)
	return count


## Where an island would go: as _mini_spot(), at the island's height.
func _island_spot(mouse: Vector2) -> Variant:
	if _height_drag != null:
		var drag: Array = _height_drag
		island_height = clampf(roundf((float(drag[1]) + (float(drag[0]) - mouse.y) * HEIGHT_PER_PIXEL) * 2.0) * 0.5, -40.0, 120.0)
		hud.set_island_height(island_height)
		var spot: Vector3 = drag[2]
		spot.y = ISLAND_LEVEL + island_height
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_height_drag = null
			_place_island(spot)
		return spot
	return _plane_hit(mouse, ISLAND_LEVEL + _island_level())


## Where a mini island would go: the mouse ray at its height, or (Shift +
## drag) the spot the drag began, raised or lowered as the mouse moves; let
## go, and it is put down there.
func _mini_spot(mouse: Vector2) -> Variant:
	if _height_drag != null:
		var drag: Array = _height_drag
		mini_height = clampf(roundf((float(drag[1]) + (float(drag[0]) - mouse.y) * HEIGHT_PER_PIXEL) * 2.0) * 0.5, -40.0, 120.0)
		hud.set_island_height(mini_height)
		var spot: Vector3 = drag[2]
		spot.y = mini_height
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_height_drag = null
			_place_mini(spot)
		return spot
	return _plane_hit(mouse, mini_height)


func _place_mini(p: Vector3) -> void:
	var limit := Terrain.HALF + 60.0
	if absf(p.x) > limit or absf(p.z) > limit:
		hud.set_status("That is too far out from the map.")
		return
	var mini := SkyIsland.create({"pos": p, "diameter": mini_diameter, "seed": _rng.randi()})
	Game.world_root.add_child(mini)
	_changed()
	hud.set_status("Mini island put down (%d m across, its top at %s m)." % [roundi(mini_diameter), str(snappedf(p.y, 0.5))])


# --- Bridges (0.80) ----------------------------------------------------------------

## Why a bridge from `a` to `b` cannot be put down, or "".
func bridge_problem(a: Variant, b: Variant) -> String:
	if a == null or b == null:
		return "Both ends of a bridge must be on land."
	var pa: Vector3 = a
	var pb: Vector3 = b
	for p: Vector3 in [pa, pb]:
		var g := Game.terrain_at(p + Vector3.UP)
		if not g.is_inside(p.x, p.z):
			return "Both ends of a bridge must be on land."
		if g.is_steep(p.x, p.z):
			return "The ends of a bridge must be on ground you can walk, not a rock slope."
	if _flat(pa, pb) < IslandBridge.MIN_LENGTH:
		return "That bridge is too short."
	var grade := IslandBridge.grade_of(pa, pb)
	if grade > IslandBridge.MAX_GRADE:
		return "Too steep: %d degrees (a bridge may be 45 at most)." % roundi(rad_to_deg(atan(grade)))
	return ""


## Puts down a bridge from `a` to `b` (both on land), if it can be.
func _place_bridge(a: Vector3, b: Variant) -> void:
	_bridge_mesh.clear_surfaces()
	var problem := bridge_problem(a, b)
	if problem != "":
		hud.set_status(problem)
		return
	var br := IslandBridge.make(a, b, bridge_width)
	Game.world_root.add_child(br)
	# Trees and rocks in its way (where the deck is near the ground) go, and
	# those round its ends (0.82).
	for group in ["trees", "rocks"]:
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			var p := n.global_position
			if (br.has_land(p.x, p.z) and absf(br.get_height(p.x, p.z) - p.y) < 6.0) or Game.near_bridge_end(p, IslandBridge.END_CLEAR + 1.0):
				_remove(n)
	_changed()
	hud.set_status("Bridge put down: %d m long, %d m wide, rising %d degrees." % [roundi(br.length()), roundi(br.width),
		roundi(rad_to_deg(atan(IslandBridge.grade_of(a, b))))])


## The outline of the bridge being dragged out: green, or red if it cannot
## be put down.
func _draw_bridge_plan() -> void:
	_bridge_mesh.clear_surfaces()
	if _bridge_from == null or _cursor_hit == null:
		return
	var a: Vector3 = _bridge_from
	var b: Vector3 = _cursor_hit
	if _flat(a, b) < 0.5:
		return
	var ok := bridge_problem(a, b) == ""
	var colour := Color(0.6, 1.0, 0.5, 0.55) if ok else Color(1.0, 0.4, 0.3, 0.55)
	_bridge_plan.setup(a, b, bridge_width)
	var side := Vector3(-(b.z - a.z), 0.0, b.x - a.x).normalized() * _bridge_plan.width * 0.5
	var steps := maxi(2, ceili(_bridge_plan.length() / 3.0))
	_bridge_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for k in steps + 1:
		var p := _bridge_plan.point_at(k / float(steps)) + Vector3.UP * 0.3
		for s: float in [-1.0, 1.0]:
			_bridge_mesh.surface_set_color(colour)
			_bridge_mesh.surface_add_vertex(p + side * s)
	_bridge_mesh.surface_end()


## Removes mini island `mini` and the trees and rocks on it.
func _remove_mini(mini: SkyIsland) -> void:
	for group in ["sky_trees", "sky_rocks"]:
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			if absf(mini.top_height(n.global_position.x, n.global_position.z) - n.global_position.y) < 1.5:
				_remove(n)
	_remove(mini)
	_sky_hit = null
	_changed()
	hud.set_status("Mini island removed.")


## Which mini island the mouse is over (nearer than the ground), into
## _sky_hit, and the spot on it into _cursor_hit.
func _pick_sky_island(mouse: Vector2) -> void:
	_sky_hit = null
	var cam := Game.camera_rig.camera
	var from := cam.project_ray_origin(mouse)
	var dir := cam.project_ray_normal(mouse)
	var best := from.distance_to(_cursor_hit) if _cursor_hit != null else INF
	for node in get_tree().get_nodes_in_group("sky_islands"):
		var mini := node as SkyIsland
		var hit: Variant = mini.ray_hit(from, dir)
		if hit != null and from.distance_to(hit) < best:
			best = from.distance_to(hit)
			_sky_hit = mini
			_cursor_hit = hit


## A tree somewhere in the brush on mini island _sky_hit.
func _plant_sky_tree(center: Vector3) -> void:
	var at := Vector2(center.x, center.z) + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * brush_radius
	var y := _sky_hit.top_height(at.x, at.y)
	if y == -INF or _sky_hit.top_height(at.x, at.y + 1.5) == -INF or _sky_hit.top_height(at.x + 1.5, at.y) == -INF:
		return
	for node in get_tree().get_nodes_in_group("sky_trees"):
		if (node as Node3D).global_position.distance_to(Vector3(at.x, y, at.y)) < 2.6:
			return
	WorldPopulator.spawn_sky_tree(Game.world_root, Vector3(at.x, y, at.y), _rng.randf() * TAU, _rng.randi())
	_changed()


## Where the mouse ray meets the flat plane at `height`, for growing land
## out over the sky.
func _plane_hit(mouse: Vector2, height: float) -> Variant:
	var cam := Game.camera_rig.camera
	var from := cam.project_ray_origin(mouse)
	var dir := cam.project_ray_normal(mouse)
	if dir.y > -0.01:
		return null
	return from + dir * ((height - from.y) / dir.y)


func _ask_expand() -> void:
	var bigger := Terrain.SIZE + GROW_BY * 2
	if bigger > Terrain.MAX_SIZE:
		hud.set_status("The island has reached the edge of the map, and the map is already as big as it can be (%d m)." % Terrain.SIZE)
		return
	hud.ask_expand(Terrain.SIZE, bigger)


## Rebuilds the editor with the map square grown on every side.
func _expand() -> void:
	var data := map_data()
	data["version"] = MapData.VERSION
	var bigger := MapData.expand(data, GROW_BY)
	Game.start("editor", _loaded_path, int(bigger.size), false, bigger)


func _place_start(p: Vector3) -> void:
	var problem := _spot_problem(p)
	var markers := get_tree().get_nodes_in_group("start_markers")
	if markers.size() >= MapData.MAX_STARTS:
		problem = "A map can have up to %d start locations." % MapData.MAX_STARTS
	for m in markers:
		if _flat(m.global_position, p) < START_SPACING:
			problem = "Too close to another start location."
	if problem != "":
		hud.set_status(problem)
		return
	_clear_flora(p, WorldPopulator.START_CLEARING)
	_add_start(Vector2(p.x, p.z), p.y)
	_changed()


## A start banner at `p`, on the ground at height `y` (the base if none).
func _add_start(p: Vector2, y := NAN) -> void:
	var m := StartMarker.new()
	m.index = get_tree().get_nodes_in_group("start_markers").size()
	add_child(m)
	var ground := Game.terrain if is_nan(y) else Game.terrain_at(Vector3(p.x, y + 1.0, p.y))
	m.global_position = Vector3(p.x, ground.get_height(p.x, p.y), p.y)


func _place_cave(p: Vector3) -> void:
	var problem := _spot_problem(p)
	for c in get_tree().get_nodes_in_group("caves"):
		if _flat(c.global_position, p) < CAVE_SPACING:
			problem = "Too close to another cave."
	if problem != "":
		hud.set_status(problem)
		return
	_clear_flora(p, WorldPopulator.CAVE_CLEARING * 0.7)
	WorldPopulator.place_cave(Game.world_root, _ground, Vector2(p.x, p.z), _cave_facing, _rng, false, false)
	_changed()


func _spot_problem(p: Vector3) -> String:
	var t := _ground
	if not t.is_dry(p.x, p.z):
		return "That needs dry land on the island."
	return ""


func _plant_tree(center: Vector3) -> void:
	if _sky_hit != null:
		_plant_sky_tree(center)
		return
	var a := _rng.randf() * TAU
	var d := sqrt(_rng.randf()) * brush_radius
	var x := center.x + cos(a) * d
	var z := center.z + sin(a) * d
	if not WorldPopulator.good_tree_spot(_ground, x, z):
		return
	var y := _ground.get_height(x, z)
	for node in get_tree().get_nodes_in_group("trees"):
		var n := node as Node3D
		if _flat(n.global_position, Vector3(x, 0, z)) < 2.6 and absf(n.global_position.y - y) < 4.0:
			return
	WorldPopulator.spawn_tree(Game.world_root, _ground, x, z, _rng.randf() * TAU, _rng.randi())
	_changed()


func _plant_rock(p: Vector3) -> void:
	if _sky_hit != null:
		if _sky_hit.top_height(p.x, p.z) > -INF:
			WorldPopulator.spawn_sky_rock(Game.world_root, p, _rng.randi(), 0.0)
			_changed()
		return
	# Rocks may sit on shores and riverbeds, but not out in the void.
	if not _ground.is_inside(p.x, p.z) or _ground.get_height(p.x, p.z) - _ground.base_level < -0.5:
		return
	WorldPopulator.spawn_rock(Game.world_root, _ground, p.x, p.z, _rng.randi())
	_changed()


func _erase(p: Vector3) -> void:
	var removed := false
	for group in ["trees", "rocks", "start_markers", "caves", "sky_trees", "sky_rocks"]:
		var up_there := String(group).begins_with("sky_")
		if up_there != (_sky_hit != null):
			# (Over a mini island the brush clears it, not the ground below.)
			continue
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			if _flat(n.global_position, p) < brush_radius and absf(n.global_position.y - p.y) < 4.0 + (0.0 if up_there else brush_radius):
				_remove(n)
				removed = true
	if removed:
		_renumber_starts()
		_changed()


func _clear_flora(p: Vector3, radius: float) -> void:
	for group in ["trees", "rocks"]:
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			if _flat(n.global_position, p) < radius and absf(n.global_position.y - p.y) < radius:
				_remove(node)


func _remove(n: Node) -> void:
	for group in n.get_groups():
		n.remove_from_group(group)
	if n is IslandBridge:
		Game.bridges.erase(n)
		Game.bridges_changed()
	n.queue_free()


func _exit_tree() -> void:
	if is_instance_valid(_bridge_plan):
		_bridge_plan.free()


func _renumber_starts() -> void:
	var k := 0
	for m in get_tree().get_nodes_in_group("start_markers"):
		(m as StartMarker).set_index(k)
		k += 1


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _changed() -> void:
	if not _restoring:
		_keep_undo()
	_dirty = true
	_confirm = ""
	_update_counts()


# --- Undo -----------------------------------------------------------------------

## Copies the map as it is now, for undo: it is kept only if something
## then changes (_keep_undo()), so a click that does nothing is not a step.
func _begin_undo() -> void:
	_pending_undo = map_data()


func _keep_undo() -> void:
	if _pending_undo.is_empty():
		return
	_undo.append(_pending_undo)
	_pending_undo = {}
	var per_copy := maxi(1, Terrain.N * Terrain.N * 21 * Game.grounds.size())
	while _undo.size() > clampi(int(float(UNDO_MEMORY) / per_copy), 5, 30):
		_undo.pop_front()


## Puts the map back as it was before the last change.
func undo() -> void:
	_painting = false
	_drawing = false
	_stroke = PackedVector2Array()
	if _undo.is_empty():
		hud.set_status("Nothing to undo.")
		return
	_pending_undo = {}
	var data: Dictionary = _undo.pop_back()
	_restoring = true
	Game.terrain.restore_layers(data)
	_restore_grounds(data.get("grounds", []))
	for group in ["trees", "rocks", "start_markers", "caves", "sky_islands", "sky_trees", "sky_rocks", "island_bridges"]:
		for node in get_tree().get_nodes_in_group(group):
			_remove(node)
	var root := Game.world_root
	for d: Dictionary in data.get("bridges", []):
		root.add_child(IslandBridge.from_data(d))
	for d: Dictionary in data.get("sky_islands", []):
		root.add_child(SkyIsland.create(d))
	for t: Array in data.get("sky_trees", []):
		WorldPopulator.spawn_sky_tree(root, Vector3(t[0], t[1], t[2]), t[3], t[4])
	for r: Array in data.get("sky_rocks", []):
		WorldPopulator.spawn_sky_rock(root, Vector3(r[0], r[1], r[2]), r[3], r[4])
	for t in data.trees:
		WorldPopulator.spawn_tree(root, WorldPopulator.ground_for(Game.terrain, t[0], t[1], t[4]), t[0], t[1], t[2], t[3])
	for r in data.rocks:
		var rock := WorldPopulator.spawn_rock(root, WorldPopulator.ground_for(Game.terrain, r[0], r[1], r[4]), r[0], r[1], r[2])
		rock.scale = Vector3(r[3], r[3] * rock.scale.y / rock.scale.x, r[3])
	for c in data.caves:
		var spot: Vector2 = c.pos
		WorldPopulator.place_cave(root, WorldPopulator.ground_for(Game.terrain, spot.x, spot.y, c.get("y")), spot, c.facing, _rng, false, false)
	var heights: PackedFloat32Array = data.get("start_heights", PackedFloat32Array())
	for k in (data.starts as PackedVector2Array).size():
		_add_start(data.starts[k], heights[k] if k < heights.size() else NAN)
	_set_pieces(data.get("path_pieces", []), data.paths)
	Art.set_palette(int(data.get("palette", Art.palette_index)))
	hud.set_palette(Art.palette_index)
	_restoring = false
	_dirty = true
	_confirm = ""
	_update_counts()
	_draw_paths()
	hud.set_status("Undone (%d more step%s can be undone)." % [_undo.size(), "" if _undo.size() == 1 else "s"])


## Puts the upper grounds back as `saved` has them (by their levels).
func _restore_grounds(saved: Array) -> void:
	var keep := {}
	for gd: Dictionary in saved:
		var level := float(gd.get("base_level", 0.0))
		var g := Game.ground_at_level(level)
		if g == null:
			g = Game.add_ground(level)
			g.load_map(gd)
		else:
			g.restore_layers(gd)
		keep[g] = true
	for g in Game.grounds.duplicate():
		if g != Game.terrain and not keep.has(g):
			Game.remove_ground(g)
	if not is_instance_valid(_ground) or not Game.grounds.has(_ground):
		_ground = Game.terrain


## The nature palette the map is played in.
func _set_palette(index: int) -> void:
	_begin_undo()
	Art.set_palette(index)
	hud.set_palette(Art.palette_index)
	_changed()


func _update_counts() -> void:
	var tree := get_tree()
	hud.set_counts(tree.get_nodes_in_group("start_markers").size(), tree.get_nodes_in_group("caves").size(),
		tree.get_nodes_in_group("trees").size() + tree.get_nodes_in_group("sky_trees").size(),
		tree.get_nodes_in_group("rocks").size() + tree.get_nodes_in_group("sky_rocks").size(), tree.get_nodes_in_group("sky_islands").size())


func _update_preview() -> void:
	if _cave_ghost:
		_cave_ghost.visible = _cursor_hit != null
		if _cursor_hit != null:
			_cave_ghost.global_position = _cursor_hit
			_cave_ghost.rotation.y = _cave_facing
	if _mini_ghost != null:
		_mini_ghost.visible = _cursor_hit != null
		if _cursor_hit != null:
			_mini_ghost.global_position = _cursor_hit
	_shadow_ring.clear()
	if tool == Tool.BRIDGE:
		_draw_bridge_plan()
	if _cursor_hit == null:
		_ring.clear()
		return
	var c: Vector3 = _cursor_hit
	if _sky_hit != null and tool in [Tool.TREES, Tool.ROCKS, Tool.ERASE]:
		_ring.draw(c, [1.5 if tool == Tool.ROCKS else brush_radius], Color(0.6, 1.0, 0.9), c.y + 0.3)
		return
	match tool:
		Tool.ISLAND:
			# The outline the island will have (its ragged edge reaches 86-100% of
			# this) at its height, and (0.79) its outline on the land under it.
			var clash := _any_land() and _height_clash(Vector2(c.x, c.z), island_diameter * 0.5, _island_level(), _target_ground(_island_level())) != ""
			var colour := Color(1.0, 0.45, 0.35) if clash else Color(0.6, 1.0, 0.5)
			_ring.draw(c, [island_diameter * 0.5, island_diameter * 0.43], colour, ISLAND_LEVEL + _island_level() + 0.3)
			var below := Game.ground_at(Vector3(c.x, c.y - 3.0, c.z), false)
			if below.has_land(c.x, c.z):
				_shadow_ring.draw(Vector3(c.x, below.get_height(c.x, c.z), c.z), [island_diameter * 0.5], Color(colour, 0.45))
		Tool.MINI:
			# A ring on the ground under it, to see where it hangs.
			var under := Game.ground_at(Vector3(c.x, c.y - 3.0, c.z), false)
			if under.has_land(c.x, c.z):
				_ring.draw(Vector3(c.x, under.get_height(c.x, c.z), c.z), [mini_diameter * 0.5], Color(0.6, 1.0, 0.5, 0.6))
			else:
				_ring.clear()
		Tool.BRIDGE:
			var on_land := Game.terrain_at(c + Vector3.UP).is_inside(c.x, c.z)
			_ring.draw(c, [bridge_width * 0.5], Color(0.6, 1.0, 0.5) if on_land else Color(1.0, 0.45, 0.35))
		Tool.START:
			_ring.draw(c, [3.0, WorldPopulator.START_CLEARING], Color(1.0, 0.85, 0.3))
		Tool.CAVE:
			_ring.clear()
		Tool.ERASE:
			_ring.draw(c, [brush_radius], Color(1.0, 0.4, 0.35))
		Tool.LAND:
			_ring.draw(c, [brush_radius], Color(0.6, 1.0, 0.5), c.y + 0.3)
		Tool.WATER:
			_ring.draw(c, [brush_radius, brush_radius + 2.5], Color(0.45, 0.75, 1.0))
		Tool.SAND:
			_ring.draw(c, [brush_radius], Color(1.0, 0.85, 0.5))
		Tool.GRASS:
			_ring.draw(c, [brush_radius], Color(0.5, 1.0, 0.4))
		Tool.ROCKS:
			_ring.draw(c, [1.5], Color(0.85, 0.85, 0.9))
		Tool.CUT:
			_ring.draw(c, [brush_radius], Color(1.0, 0.5, 0.2))
		Tool.PATH:
			_ring.draw(c, [1.2, PATH_SNAP], Color(1.0, 0.4, 0.3))
		_:
			_ring.draw(c, [brush_radius, brush_radius * 0.4], Color(1.0, 0.9, 0.3))


# --- Saving -------------------------------------------------------------------

func map_data() -> Dictionary:
	var data := Game.terrain.export_map()
	data["name"] = _map_name.strip_edges()
	# Islands at other heights (0.79), and the height of everything put on
	# the map, for the ground it stands on.
	var grounds: Array = []
	for g in Game.grounds:
		if g != Game.terrain and is_instance_valid(g) and g.island.has(1):
			grounds.append(g.export_map())
	data["grounds"] = grounds
	var starts := PackedVector2Array()
	var start_heights := PackedFloat32Array()
	for m in get_tree().get_nodes_in_group("start_markers"):
		var n := m as Node3D
		starts.append(Vector2(n.global_position.x, n.global_position.z))
		start_heights.append(n.global_position.y)
	data["starts"] = starts
	data["start_heights"] = start_heights
	var caves: Array = []
	for c in get_tree().get_nodes_in_group("caves"):
		var n := c as Node3D
		caves.append({"pos": Vector2(n.global_position.x, n.global_position.z), "facing": n.get_meta("facing", n.rotation.y), "y": n.global_position.y})
	data["caves"] = caves
	var trees: Array = []
	for t in get_tree().get_nodes_in_group("trees"):
		var n := t as Node3D
		trees.append([n.global_position.x, n.global_position.z, n.rotation.y, n.get_meta("seed", 0), n.global_position.y])
	data["trees"] = trees
	var rocks: Array = []
	for r in get_tree().get_nodes_in_group("rocks"):
		var n := r as Node3D
		rocks.append([n.global_position.x, n.global_position.z, n.get_meta("seed", 0), n.scale.x, n.global_position.y])
	data["rocks"] = rocks
	data["paths"] = _valid_paths()
	# (The pieces as drawn, for the editor, 0.84.)
	data["path_pieces"] = _pieces.duplicate()
	data["palette"] = Art.palette_index
	# Mini islands, and the trees and rocks on them (0.78).
	var minis: Array = []
	for node in get_tree().get_nodes_in_group("sky_islands"):
		minis.append((node as SkyIsland).to_data())
	data["sky_islands"] = minis
	var sky_trees: Array = []
	for node in get_tree().get_nodes_in_group("sky_trees"):
		var n := node as Node3D
		sky_trees.append([n.global_position.x, n.global_position.y, n.global_position.z, n.rotation.y, int(n.get_meta("seed", 0))])
	data["sky_trees"] = sky_trees
	var sky_rocks: Array = []
	for node in get_tree().get_nodes_in_group("sky_rocks"):
		var n := node as Node3D
		sky_rocks.append([n.global_position.x, n.global_position.y, n.global_position.z, int(n.get_meta("seed", 0)), n.scale.x])
	data["sky_rocks"] = sky_rocks
	# Bridges between islands (0.80).
	var bridges: Array = []
	for node in get_tree().get_nodes_in_group("island_bridges"):
		if not (node as Node).is_queued_for_deletion():
			bridges.append((node as IslandBridge).to_data())
	data["bridges"] = bridges
	return data


## Saves the map. Returns its path, or "" if it was not saved.
func _save() -> String:
	var map_name := _map_name.strip_edges()
	if map_name == "":
		hud.set_status("Give the map a name first.")
		return ""
	if get_tree().get_nodes_in_group("start_markers").is_empty():
		hud.set_status("Place at least one start location (tool 5) before saving.")
		return ""
	var path := MapData.path_for(map_name)
	if FileAccess.file_exists(path) and path != _loaded_path and _confirm != "overwrite":
		_confirm = "overwrite"
		hud.set_status("A map called \"%s\" already exists. Save again to replace it." % map_name)
		return ""
	var err := MapData.save(map_data())
	if err != OK:
		hud.set_status("Could not save: %s" % error_string(err))
		return ""
	_loaded_path = path
	_dirty = false
	_confirm = ""
	hud.set_status("Saved to %s" % ProjectSettings.globalize_path(path))
	return path


func _play() -> void:
	var path := _save()
	if path != "":
		Game.start("play", path, Terrain.SIZE, false)


## Leaves the editor, asking first when there are unsaved changes.
func _leave(mode: String, size: int, random := false) -> void:
	if _dirty and _confirm != "leave":
		_confirm = "leave"
		hud.set_status("You have unsaved changes. Click again to leave without saving.")
		return
	Game.start(mode, "", size, true, {}, {"random": random})
