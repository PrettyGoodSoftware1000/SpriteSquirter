class_name RtsCamera
extends Node3D
## Free-moving strategy camera.
##
## The rig orbits a focus point. Pitch is clamped so the view never looks
## straight down or straight up. The focus is on a level plane (`height`),
## so passing over higher or lower islands does not bob the view up and
## down (0.82). It knows what it is looking at, though (0.84):
##  - Panning goes as fast as the distance to the land in the middle of the
##    view says (far away: fast; close: slow), not the distance to the plane.
##  - Zooming moves the plane to that land first (the view does not move),
##    so the wheel zooms in on a low island as close as on any other.
##  - It never goes into land: over a higher island the plane rises with it
##    (and stays up until the next zoom).
##   WASD / arrows  pan        Q / E          rotate
##   mouse wheel    zoom       middle drag    rotate + tilt
##   Shift          pan faster

@export var pan_speed := 45.0
@export var rotate_speed := 1.8
@export var zoom_min := 14.0
@export var zoom_max := 230.0
@export var pitch_min_deg := 15.0
@export var pitch_max_deg := 78.0
@export var bounds := 128.0
## Radians per second the view turns by itself (the main menu backdrop).
var auto_orbit := 0.0
## Metres above the ground the view looks at (the test environment looks
## at the middle of a model, not its feet).
var focus_lift := 0.0
## The height the view looks at: the first island's (main.gd sets it).
var height := 0.0

var camera: Camera3D
var focus := Vector3.ZERO
var yaw := 0.7
var pitch := deg_to_rad(48.0)
var distance := 85.0

var _target_distance := 85.0
var _rotating := false
var _shake := 0.0
## How far the land in the middle of the view is (smoothed), for panning.
var _seen := 85.0
var _seen_wait := 0.0

## How high above land the camera always keeps.
const CLEARANCE := 3.0
## Land further above the camera than this is taken to be an island it is
## under (it may look up at it from below), not land it would be inside.
const UNDER := 30.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 55.0
	camera.near = 0.3
	camera.far = 1500.0
	add_child(camera)
	camera.make_current()


func set_zoom(value: float, instant := false) -> void:
	_target_distance = clampf(value, zoom_min, zoom_max)
	if instant:
		distance = _target_distance


## Looks at `pos` (the plane goes to its height, 0.84).
func focus_on(pos: Vector3, instant := false) -> void:
	height = pos.y
	focus = Vector3(pos.x, height + focus_lift, pos.z)
	if instant:
		_update_camera(0.0)


func add_shake(amount: float, at: Vector3) -> void:
	var falloff := clampf(1.0 - camera.global_position.distance_to(at) / 200.0, 0.0, 1.0)
	_shake = minf(1.5, _shake + amount * falloff)


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button:
		if button.ctrl_pressed and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			# Ctrl + wheel is for brush sizes, not zoom.
			return
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					zoom_by(0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					zoom_by(1.14)
			MOUSE_BUTTON_MIDDLE:
				_rotating = button.pressed
		return
	var motion := event as InputEventMouseMotion
	if motion and _rotating:
		yaw -= motion.relative.x * 0.006
		pitch = clampf(pitch + motion.relative.y * 0.004, deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))


func _process(delta: float) -> void:
	yaw += auto_orbit * delta
	var input := Vector2.ZERO
	# Typing a map name must not move the camera.
	if get_viewport().gui_get_focus_owner() is LineEdit:
		distance = lerpf(distance, _target_distance, 1.0 - exp(-10.0 * delta))
		_update_camera(delta)
		return
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input.x += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input.x -= 1.0
	if Input.is_physical_key_pressed(KEY_Q):
		yaw += rotate_speed * delta
	if Input.is_physical_key_pressed(KEY_E):
		yaw -= rotate_speed * delta

	_seen_wait -= delta
	if input != Vector2.ZERO or _seen_wait <= 0.0:
		_seen_wait = 0.2
		var d := seen_distance()
		_seen = d if input == Vector2.ZERO else lerpf(_seen, d, 1.0 - exp(-8.0 * delta))
	if input != Vector2.ZERO:
		var speed := pan_speed * clampf(_seen / 80.0, 0.4, 3.0)
		if Input.is_key_pressed(KEY_SHIFT):
			speed *= 2.5
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		focus += (forward * input.y + right * input.x).normalized() * speed * delta
		focus.x = clampf(focus.x, -bounds, bounds)
		focus.z = clampf(focus.z, -bounds, bounds)

	distance = lerpf(distance, _target_distance, 1.0 - exp(-10.0 * delta))
	focus.y = height + focus_lift
	# Over land higher than the camera would be, the plane rises with it.
	var pos := _rig_position()
	var lift := clear_height(pos) - pos.y
	if lift > 0.0:
		height += lift
		focus.y = height + focus_lift
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	_update_camera(delta)


## Zooms in (`factor` below 1) or out on the land in the middle of the
## view: the plane moves to that land first (see the class notes).
func zoom_by(factor: float) -> void:
	_anchor_on_seen()
	_target_distance = clampf(_target_distance * factor, zoom_min, zoom_max)


## Where the camera is, before it is kept out of the land.
func _rig_position() -> Vector3:
	return focus + _back() * distance


## From the focus back to the camera (a unit vector).
func _back() -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))


## The first land (any island, mini island or bridge) on the line from the
## camera through the focus, or null.
func seen_point() -> Variant:
	if not is_instance_valid(Game.terrain):
		return null
	var from := _rig_position()
	var dir := -_back()
	var all: Array = []
	all.append_array(Game.grounds if not Game.grounds.is_empty() else [Game.terrain])
	all.append_array(Game.sky_grounds)
	all.append_array(Game.bridges)
	var best: Variant = null
	var best_d := INF
	for g in all:
		if not is_instance_valid(g):
			continue
		var hit: Variant = g.raycast(from, dir, distance * 4.0 + 600.0)
		if hit != null and from.distance_to(hit) < best_d:
			best = hit
			best_d = from.distance_to(hit)
	return best


## How far the land in the middle of the view is (the distance to the
## plane if the view is on none: open sky or the void).
func seen_distance() -> float:
	var hit: Variant = seen_point()
	return distance if hit == null else maxf(_rig_position().distance_to(hit), 1.0)


## Puts the focus on the land in the middle of the view, the camera where
## it is (the distance becomes the distance to that land).
func _anchor_on_seen() -> void:
	if focus_lift != 0.0:
		return
	var hit: Variant = seen_point()
	if hit == null:
		return
	var p: Vector3 = hit
	if absf(p.x) > bounds or absf(p.z) > bounds:
		return
	var d := maxf(_rig_position().distance_to(p), 1.0)
	_target_distance = clampf(_target_distance + d - distance, zoom_min, zoom_max)
	distance = d
	height = p.y
	focus = p
	_seen = d


## The lowest the camera may be at `pos`: CLEARANCE above the land under it
## (any island or mini island, or the sea), not counting islands well above
## it.
func clear_height(pos: Vector3) -> float:
	var lowest := -INF
	if not is_instance_valid(Game.terrain):
		return lowest
	var all: Array = []
	all.append_array(Game.grounds if not Game.grounds.is_empty() else [Game.terrain])
	all.append_array(Game.sky_grounds)
	for g in all:
		var ground := g as Ground
		if ground == null or not is_instance_valid(ground):
			continue
		var top: float = ground.surface_height(pos.x, pos.z) if ground == Game.terrain else ground.get_height(pos.x, pos.z)
		if ground != Game.terrain and not ground.has_land(pos.x, pos.z):
			continue
		if top < pos.y + UNDER:
			lowest = maxf(lowest, top + CLEARANCE)
	return lowest


func _update_camera(_delta: float) -> void:
	var pos := _rig_position()
	# Never into land (any island's, 0.84) or water.
	pos.y = maxf(pos.y, clear_height(pos))
	var xf := Transform3D(Basis(), pos).looking_at(focus, Vector3.UP)
	if _shake > 0.0:
		xf.origin += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.6
	camera.global_transform = xf


## The height of the map's first island (the base ground): the middle of
## its land's heights, or its standard level when it has none yet.
static func first_island_height(t: Terrain) -> float:
	var found := PackedFloat32Array()
	var n := Terrain.N
	for j in range(0, n, 4):
		for i in range(0, n, 4):
			var k := j * n + i
			if t.island[k] == 1:
				found.append(t.heights[k])
	if found.is_empty():
		return t.base_level + EditorMode.ISLAND_LEVEL
	found.sort()
	return found[found.size() / 2]

