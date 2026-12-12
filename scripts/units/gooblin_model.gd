class_name GooblinModel
extends Node3D
## The gooblins' look (0.86): the owner's Meshy model,
## assets/gooblin/Gooblin1.glb (9,100 triangles, 1.9 m tall, a 52-bone
## Mixamo-named humanoid rig, faces +Z), cel shaded in its own painted
## texture (shaders/gooblin.gdshader, with the game's ink outline) and
## moved by its own animation clips. A plain gooblin wears it (not an
## ogre, an archer or a skeleton: they keep the old body); Villager picks
## the clip for what the gooblin is doing (Villager._animate_gooblin()).
##
## Its clips: Walking, Running, Alert (standing about), four attacks
## (Punch_Combo_5, Weapon_Combo_2, Thrust_Slash, Charged_Slash: each
## gooblin fights with one of them), Shot_and_Blown_Back (knocked over by
## a gust), Fall3 (falling), Dead and dying_backwards (dying). Not used:
## Knock_Down_1 and Walking_Scan_with_Sudden_Look_Back. The clips' own
## travel over the ground is taken out (the game moves the gooblin): their
## hips keep only their height.

const MODEL := "res://assets/gooblin/Gooblin1.glb"
## The model is 1.9 m tall; this makes it as tall as the old gooblin body
## (before each gooblin's own size).
const MODEL_SCALE := 0.92
## Metres a second the clips' feet carry the model (at scale 1): a clip is
## played this much faster or slower to match how fast the gooblin goes.
const WALK_SPEED := 1.35
const RUN_SPEED := 3.9
const LOOPS: Array[String] = ["Walking", "Running", "Alert", "Punch_Combo_5", "Weapon_Combo_2", "Thrust_Slash", "Charged_Slash"]
const ATTACKS: Array[String] = ["Punch_Combo_5", "Weapon_Combo_2", "Thrust_Slash", "Charged_Slash"]
const DEATHS: Array[String] = ["Dead", "dying_backwards"]
## Where its two eyes are on the model standing at rest (model units), for
## the pink eyes of a charmed gooblin (on its head bone: eye_spot()).
const EYES: Array[Vector3] = [Vector3(-0.19, 1.53, 0.33), Vector3(0.19, 1.53, 0.33)]

static var _scene: PackedScene
static var _material: ShaderMaterial
static var _prepared := false

var mesh: MeshInstance3D
var player: AnimationPlayer
var skeleton: Skeleton3D
## The clip playing ("" before the first).
var clip := ""
## The attack this gooblin fights with.
var attack := ""
var _head: BoneAttachment3D


func _init() -> void:
	name = "GooblinModel"
	if _scene == null:
		_scene = load(MODEL)
	var model := _scene.instantiate() as Node3D
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	player = model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	mesh = model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	if not _prepared:
		_prepare(player)
	if _material == null:
		_material = _make_material(mesh)
	mesh.material_override = _material
	attack = ATTACKS[randi() % ATTACKS.size()]


## Plays `clip_name` (from where it starts, unless it is already playing)
## at `speed`, blending over `blend` seconds from the clip before.
func play(clip_name: String, speed := 1.0, blend := 0.2) -> void:
	player.speed_scale = speed
	if clip_name == clip:
		return
	clip = clip_name
	player.play(clip_name, blend)


## Dies by one of its death clips.
func die() -> void:
	play(DEATHS[randi() % DEATHS.size()], 1.0, 0.15)


## Its head, for things to sit on (the pink eyes).
func head() -> Node3D:
	if _head == null:
		_head = BoneAttachment3D.new()
		_head.bone_name = "mixamorig_Head"
		skeleton.add_child(_head)
	return _head


## Eye `k` (0 left, 1 right) on its head bone (a child of head()).
func eye_spot(k: int) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone("mixamorig_Head")).affine_inverse() * EYES[k]


## The clips made ready once, for every gooblin: the standing about,
## walking and fighting ones loop, and the hips keep only their height.
static func _prepare(with: AnimationPlayer) -> void:
	_prepared = true
	for clip_name in with.get_animation_list():
		var anim := with.get_animation(clip_name)
		anim.loop_mode = Animation.LOOP_LINEAR if LOOPS.has(String(clip_name)) else Animation.LOOP_NONE
		for track in anim.get_track_count():
			if anim.track_get_type(track) != Animation.TYPE_POSITION_3D:
				continue
			if not String(anim.track_get_path(track)).ends_with("Hips"):
				continue
			if anim.track_get_key_count(track) == 0:
				continue
			var first: Vector3 = anim.track_get_key_value(track, 0)
			for k in anim.track_get_key_count(track):
				var v: Vector3 = anim.track_get_key_value(track, k)
				anim.track_set_key_value(track, k, Vector3(first.x, v.y, first.z))


## Its painting, cel shaded and inked like the villagers.
static func _make_material(from: MeshInstance3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Art.shader("gooblin")
	var own := from.get_active_material(0) as BaseMaterial3D
	if own != null:
		m.set_shader_parameter("albedo_tex", own.albedo_texture)
	m.next_pass = Art.outline(0.42)
	return m
