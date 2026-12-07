class_name WindGust
extends RefCounted
## Wind that pushes gooblins about: the player's Wind Gust spell, and the
## look a Storm Banshee's gust shares with it (burst()).
##
## Wind Gust (0.67) blows level across the ground, away from the camera
## (the way the player is looking, 0.72), over a patch Balance "gust_width"
## wide and "gust_length" long centred where it is cast: everyone in it,
## gooblins and villagers (0.85; not a Treant), is pushed "gust_push" metres
## and knocked over, and over the edge if the edge of a bridge or an island
## is in the way (Villager.knock_over()). Cast on the raven (within a few
## metres of it) it also gives it a tailwind: "gust_raven_speed" times as
## fast for "gust_raven_seconds". Cast on the raven itself it blows the way
## the raven is going, and lifts a raven on the ground into the air
## (cast_on_raven()).


## Casts the spell at `at`, blowing along `dir` (or, if not given, away
## from the camera). Returns how many gooblins it blew over.
static func cast(at: Vector3, dir := Vector3.ZERO) -> int:
	if dir.length_squared() < 1e-6:
		dir = camera_dir()
	dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 1e-6 else Vector3.FORWARD
	var across := Vector3(dir.z, 0.0, -dir.x)
	var half := Balance.num("gust_width") * 0.5
	var length := Balance.num("gust_length")
	var hit := 0
	for node in Game.get_tree().get_nodes_in_group("villagers"):
		var g := node as Villager
		if g == null or not g.is_alive() or g.treant:
			continue
		var rel := g.global_position - at
		rel.y = 0.0
		if absf(rel.dot(dir)) < length * 0.5 and absf(rel.dot(across)) < half:
			g.knock_over(dir, Balance.num("gust_push"))
			if g.goblin:
				hit += 1
	burst(at - dir * length * 0.5 + Vector3.UP * 1.2, dir, length, half)
	# A tailwind for the raven.
	var beast := Game.creature
	if is_instance_valid(beast) and beast.kind == "raven" and not beast.knocked_out:
		var d := Vector2(beast.global_position.x - at.x, beast.global_position.z - at.z).length()
		if d < 6.0 + 3.0 * beast.size:
			beast.start_buff("tailwind", Balance.num("gust_raven_seconds"))
	return hit


## The way the camera looks, level: the gust blows that way across the
## ground (never up or down).
static func camera_dir() -> Vector3:
	var cam: Camera3D = Game.camera_rig.camera if Game.camera_rig != null and is_instance_valid(Game.camera_rig) else null
	if cam == null:
		return Vector3.FORWARD
	var look := -cam.global_basis.z
	look.y = 0.0
	if look.length_squared() < 1e-6:
		# (Looking straight down: the way the top of the screen points.)
		look = -cam.global_basis.y
		look.y = 0.0
	return look.normalized() if look.length_squared() > 1e-6 else Vector3.FORWARD


## Cast on the raven itself (the pointer on it, in the air or on the
## ground): the gust blows from where it is the way it is going, and gives
## it its tailwind; a raven on the ground takes off on it (Creature.ride_gust()).
static func cast_on_raven(raven: Creature) -> int:
	var dir := Vector3(sin(raven.heading), 0.0, cos(raven.heading))
	var p := raven.global_position
	var hit := cast(Game.on_ground(p + Vector3.UP), dir)
	raven.ride_gust(dir)
	return hit


## Pale streaks of wind racing along `dir` from `from`, `reach` long and
## `half` either side, and a little dust. Each streak lies level, along the
## way the wind blows (a thin rod turned along its own flight, so it reads
## as a streak from any side).
static func burst(from: Vector3, dir: Vector3, reach: float, half: float) -> void:
	dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 1e-6 else Vector3.FORWARD
	var fx := CPUParticles3D.new()
	var streak := CylinderMesh.new()
	streak.top_radius = 0.07
	streak.bottom_radius = 0.07
	streak.height = 1.6
	streak.radial_segments = 4
	streak.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	streak.material = mat
	fx.mesh = streak
	# (Each streak's long axis along its velocity, and every velocity level.)
	fx.particle_flag_align_y = true
	fx.flatness = 1.0
	fx.one_shot = true
	fx.explosiveness = 0.6
	fx.amount = clampi(roundi(70.0 * half / 5.0), 70, 260)
	fx.lifetime = 0.9
	fx.local_coords = false
	fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fx.emission_box_extents = Vector3(half, 1.0, 1.5)
	fx.direction = Vector3(0, 0, 1)
	fx.spread = 4.0
	fx.gravity = Vector3.ZERO
	fx.initial_velocity_min = reach * 0.9
	fx.initial_velocity_max = reach * 1.3
	var fade := Gradient.new()
	fade.set_color(0, Color(0.85, 0.95, 1.0, 0.85))
	fade.set_color(1, Color(0.6, 0.8, 1.0, 0.0))
	fx.color_ramp = fade
	Game.world_root.add_child(fx)
	fx.global_position = from + dir * 1.5
	# (Its own +Z, which the streaks fly along, is the wind's way.)
	fx.look_at(fx.global_position - dir, Vector3.UP)
	fx.emitting = true
	fx.finished.connect(fx.queue_free)
	for k in 3:
		var p := from + dir * (3.0 + k * reach / 3.0)
		Game.effects.spawn_dust(Game.on_ground(p + Vector3.UP), 0.8 + 0.3 * k + half * 0.05)
