class_name GooblinModel
extends Node3D
## The gooblins' look (0.86): the owner's Meshy models, cel shaded in their
## own painted textures (shaders/gooblin.gdshader, with the game's ink
## outline) and moved by their own animation clips. A plain gooblin wears
## one of them, picked at random (not an ogre, an archer or a skeleton:
## they keep the old body); Villager picks what it is doing and play_role()
## plays that variant's clip for it (Villager._animate_gooblin()).
##
## The variants (VARIANTS), each 1.9 m tall, faces +Z, a Mixamo-named
## humanoid rig:
## - Gooblin1 (0.86): 9,100 triangles, 52 bones. Not used: Knock_Down_1
##   and Walking_Scan_with_Sudden_Look_Back.
## - Gooblin2 (0.87, the helmeted one with the fur collar): 28 bones (no
##   fingers), fewer clips: it fights with Thrust_Slash or Weapon_Combo_2,
##   is knocked flat by Knock_Down, and dies by Dead,
##   Shot_and_Slow_Fall_Backward or Strangled_and_Fall_Forward.
## The clips' own travel over the ground is taken out (the game moves the
## gooblin): their hips keep only their height.

## Each variant: its model, its two eyes on the model standing at rest
## (model units, for the pink eyes of a charmed gooblin), and its clip for
## each thing a gooblin does: "idle" (standing about), "walk", "run",
## "work", "blown" (knocked flat by a gust), "fall" (falling), and lists
## for "attacks" (each gooblin fights with one) and "deaths". A clip name
## may be "name@speed" to play it that much faster.
const VARIANTS: Array[Dictionary] = [
	{
		"model": "res://assets/gooblin/Gooblin1.glb",
		"eyes": [Vector3(-0.19, 1.53, 0.33), Vector3(0.19, 1.53, 0.33)],
		"idle": "Alert", "walk": "Walking", "run": "Running", "work": "Weapon_Combo_2",
		"blown": "Shot_and_Blown_Back", "fall": "Fall3",
		"attacks": ["Punch_Combo_5", "Weapon_Combo_2", "Thrust_Slash", "Charged_Slash"],
		"deaths": ["Dead", "dying_backwards"],
	},
	{
		"model": "res://assets/gooblin/Gooblin2.glb",
		"eyes": [Vector3(-0.115, 1.55, 0.25), Vector3(0.115, 1.55, 0.25)],
		"idle": "Alert", "walk": "Walking", "run": "Running", "work": "Weapon_Combo_2",
		"blown": "Knock_Down", "fall": "Knock_Down",
		"attacks": ["Thrust_Slash", "Weapon_Combo_2"],
		"deaths": ["Dead", "Shot_and_Slow_Fall_Backward@1.5", "Strangled_and_Fall_Forward@2.5"],
	},
]
## The models are 1.9 m tall; this makes them as tall as the old gooblin
## body (before each gooblin's own size).
const MODEL_SCALE := 0.92
## Metres a second the clips' feet carry the model (at scale 1): a clip is
## played this much faster or slower to match how fast the gooblin goes.
## (Both variants have the same Walking and Running.)
const WALK_SPEED := 1.35
const RUN_SPEED := 3.9
## The clips that loop (in either variant).
const LOOPS: Array[String] = ["Walking", "Running", "Alert", "Punch_Combo_5", "Weapon_Combo_2", "Thrust_Slash", "Charged_Slash"]

## Each model's scene and material, made once (by path).
static var _scenes := {}
static var _materials := {}

## Which of VARIANTS this one is.
var variant := 0
var mesh: MeshInstance3D
var player: AnimationPlayer
var skeleton: Skeleton3D
## The clip playing ("" before the first).
var clip := ""
## The attack this gooblin fights with.
var attack := ""
var _head: BoneAttachment3D


## A gooblin model: variant `which` of VARIANTS, or one at random (-1).
func _init(which := -1) -> void:
	name = "GooblinModel"
	variant = which if which >= 0 else randi() % VARIANTS.size()
	var path: String = VARIANTS[variant].model
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var model := (_scenes[path] as PackedScene).instantiate() as Node3D
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	player = model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	mesh = model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	if not _materials.has(path):
		_prepare(player)
		_materials[path] = _make_material(mesh)
	mesh.material_override = _materials[path]
	var attacks: Array = VARIANTS[variant].attacks
	attack = attacks[randi() % attacks.size()]


## Plays its clip for `role` ("idle", "walk", "run", "work", "blown",
## "fall", "attack" or "death"), `speed` times as fast as that clip goes.
func play_role(role: String, speed := 1.0, blend := 0.2) -> void:
	var entry: String
	match role:
		"attack":
			entry = attack
		"death":
			var deaths: Array = VARIANTS[variant].deaths
			entry = deaths[randi() % deaths.size()]
		_:
			entry = VARIANTS[variant][role]
	var at := entry.find("@")
	if at >= 0:
		speed *= entry.substr(at + 1).to_float()
		entry = entry.substr(0, at)
	play(entry, speed, blend)


## The clip names of `role` ("attacks", "deaths" or one role) in this variant.
func clips_of(role: String) -> Array[String]:
	var out: Array[String] = []
	var entries = VARIANTS[variant][role]
	for entry in (entries if entries is Array else [entries]):
		out.append(String(entry).get_slice("@", 0))
	return out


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
	play_role("death", 1.0, 0.15)


## Its head, for things to sit on (the pink eyes).
func head() -> Node3D:
	if _head == null:
		_head = BoneAttachment3D.new()
		_head.bone_name = "mixamorig_Head"
		skeleton.add_child(_head)
	return _head


## Eye `k` (0 left, 1 right) on its head bone (a child of head()).
func eye_spot(k: int) -> Vector3:
	var eyes: Array = VARIANTS[variant].eyes
	return skeleton.get_bone_global_rest(skeleton.find_bone("mixamorig_Head")).affine_inverse() * (eyes[k] as Vector3)


## A model's clips made ready once, for every gooblin wearing it: the
## standing about, walking and fighting ones loop, and the hips keep only
## their height.
static func _prepare(with: AnimationPlayer) -> void:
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
