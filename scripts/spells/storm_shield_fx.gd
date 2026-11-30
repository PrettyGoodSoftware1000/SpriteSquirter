class_name StormShieldFx
extends Node3D
## The Storm Shield's look (0.67): a few little white trails swirling round
## the creature, each a bright point with a fading streak behind it.
## A child of the creature. `body` is how tall the creature stands now, in
## metres (feet to head), set every frame (Creature._update_buffs()): the
## swirl's height, width and the trails' thickness all follow it, so the
## shield grows with the creature.

const TRAILS := 4
const TRAIL_POINTS := 10

var body := 10.0
var _t := 0.0
var _mesh := ImmediateMesh.new()
var _paths: Array[PackedVector3Array] = []
static var _material: StandardMaterial3D


func _ready() -> void:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_material.vertex_color_use_as_albedo = true
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	for k in TRAILS:
		_paths.append(PackedVector3Array())


func _process(delta: float) -> void:
	_mesh.clear_surfaces()
	if not visible:
		for k in TRAILS:
			_paths[k].clear()
		return
	_t += delta
	var cam := get_viewport().get_camera_3d()
	var root := (get_parent() as Node3D).global_position
	var radius := body * 0.42
	for k in TRAILS:
		# Each swirls round at its own height and pace, rising and falling.
		var a := _t * (2.4 + 0.35 * k) + TAU * k / TRAILS
		var y := body * (0.3 + 0.35 * (0.5 + 0.5 * sin(_t * 1.3 + k * 1.7)))
		var r := radius * (0.85 + 0.15 * sin(_t * 2.1 + k))
		var p := root + Vector3(cos(a) * r, y, sin(a) * r)
		var path := _paths[k]
		path.insert(0, p)
		if path.size() > TRAIL_POINTS:
			path.resize(TRAIL_POINTS)
		_paths[k] = path
		if path.size() < 2:
			continue
		var eye := cam.global_position if cam != null else p + Vector3.UP * 10.0
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in path.size():
			var q := path[i]
			var along := path[maxi(i - 1, 0)] - path[mini(i + 1, path.size() - 1)]
			var side := (eye - q).cross(along)
			side = side.normalized() if side.length_squared() > 1e-8 else Vector3.UP
			var fade := 1.0 - float(i) / float(path.size() - 1)
			var w := 0.012 * body * (0.3 + 0.7 * fade)
			var c := Color(1.4, 1.45, 1.6, 0.85 * fade)
			_mesh.surface_set_color(c)
			_mesh.surface_add_vertex(q + side * w)
			_mesh.surface_set_color(c)
			_mesh.surface_add_vertex(q - side * w)
		_mesh.surface_end()
