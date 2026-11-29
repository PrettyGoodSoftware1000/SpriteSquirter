class_name Sound
extends Node
## Sound effects (0.70). Everything that happens in the game that makes a
## sound calls Sound.play() (or Sound.loop() for something that goes on,
## like a fire) with the sound's id; nothing is heard until the owner puts
## a file for that id in the sounds folder, and nothing is even set up for
## an id with no file.
##
## Files: res://sounds/<id>.ogg (or .wav or .mp3). Several takes of the
## same sound, picked at random each time: <id>_1.ogg, <id>_2.ogg ..., or
## any files in a folder res://sounds/<id>/.
##
## Distance: each id has a distance scale in metres (Sounds.txt, next to
## project.godot): how far from the camera it is at half its volume. It
## fades smoothly from there and is gone at FADE_OUT times the scale (3: so
## a fireball with a scale of 400 m is heard almost always, a woodcutter's
## axe with one of 30 m only when the camera is close). Sounds.txt also
## gives each id a volume and how many of it may play at once.

const DIR := "res://sounds/"
const CONFIG := "res://Sounds.txt"
const EXTENSIONS := ["ogg", "wav", "mp3"]
## Silent at this many times the distance scale.
const FADE_OUT := 3.0
## The most sounds playing at once, all together.
const MOST := 48
## Used for an id Sounds.txt does not mention.
const DEFAULT_SCALE := 60.0
const DEFAULT_VOICES := 6

static var _me: Sound
## id -> {"scale": metres, "volume": 0..1, "voices": n}, from Sounds.txt.
static var _config := {}
## id -> the files found for it (paths); ids with none are not in it.
static var _files := {}
static var _scanned := false
## path -> AudioStream, loaded when first played.
static var _streams := {}
## Streams set up from code (the smoke test), id -> Array[AudioStream].
static var extra := {}

## Each sound playing: {"player": the player, "id": its id, "volume": 0..1,
## "at": where (or null to follow the player itself)}.
var _playing: Array[Dictionary] = []


# --- What the game calls ---------------------------------------------------------

## Plays the first of `ids` (an id, or a list to fall back through) that has
## a file, at `at` (Vector3.INF: not in the world, as loud everywhere).
## `opts`: "volume" (a share, 1 = as Sounds.txt says) and "pitch" (1 = as
## recorded; each play also varies it a little). Returns the player, or
## null if there is nothing to play or it would not be heard.
static func play(ids: Variant, at := Vector3.INF, opts := {}) -> Node:
	var id := _pick(ids)
	if id == "":
		return null
	var me := _manager()
	if me == null:
		return null
	var cfg := settings(id)
	var volume: float = float(cfg.volume) * float(opts.get("volume", 1.0))
	if at != Vector3.INF and gain(_listener_distance(at), cfg.scale) * volume < 0.005:
		return null
	if not me._room_for(id, cfg.voices):
		return null
	var player: Node
	if at == Vector3.INF:
		var flat := AudioStreamPlayer.new()
		flat.stream = _stream(id)
		flat.pitch_scale = _pitch(opts)
		flat.volume_db = linear_to_db(maxf(volume, 0.0001))
		player = flat
		me.add_child(flat)
		flat.finished.connect(flat.queue_free)
		flat.play()
	else:
		var spatial := _spatial(id, opts)
		me.add_child(spatial)
		spatial.global_position = at
		spatial.finished.connect(spatial.queue_free)
		player = spatial
		spatial.play()
	me._playing.append({"player": player, "id": id, "volume": volume})
	me._refresh(me._playing.back())
	return player


## Plays the first of `ids` that has a file over and over, from `node` (it
## goes where the node goes, and stops when the node is gone). Stop it
## sooner with stop(). Null if there is nothing to play.
static func loop(ids: Variant, node: Node3D, opts := {}) -> Node:
	var id := _pick(ids)
	if id == "" or not is_instance_valid(node) or not node.is_inside_tree():
		return null
	var me := _manager()
	if me == null:
		return null
	var cfg := settings(id)
	var spatial := _spatial(id, opts)
	var looped := spatial.stream.duplicate() as AudioStream
	if looped is AudioStreamOggVorbis:
		(looped as AudioStreamOggVorbis).loop = true
	elif looped is AudioStreamMP3:
		(looped as AudioStreamMP3).loop = true
	elif looped is AudioStreamWAV:
		(looped as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(looped as AudioStreamWAV).loop_end = int((looped as AudioStreamWAV).get_length() * (looped as AudioStreamWAV).mix_rate)
	spatial.stream = looped
	node.add_child(spatial)
	spatial.play()
	me._playing.append({"player": spatial, "id": id, "volume": float(cfg.volume) * float(opts.get("volume", 1.0))})
	me._refresh(me._playing.back())
	return spatial


static func stop(player: Variant) -> void:
	if is_instance_valid(player):
		(player as Node).queue_free()


## True if `id` has a file to play.
static func has(id: String) -> bool:
	_scan()
	return _files.has(id) or extra.has(id)


## How loud a sound is `distance` metres from the camera, with a distance
## scale of `scale`: 1 close by, 1/2 at the scale, falling smoothly to 0 at
## FADE_OUT times it.
static func gain(distance: float, scale: float) -> float:
	if scale <= 0.0:
		return 1.0
	var r := distance / scale
	return 1.0 / (1.0 + r * r) * (1.0 - smoothstep(FADE_OUT - 1.0, FADE_OUT, r))


## What Sounds.txt says about `id`.
static func settings(id: String) -> Dictionary:
	_read_config()
	return _config.get(id, {"scale": DEFAULT_SCALE, "volume": 1.0, "voices": DEFAULT_VOICES})


# --- Inside --------------------------------------------------------------------

static func _pick(ids: Variant) -> String:
	if ids is String:
		return ids if has(ids) else ""
	for id: Variant in ids:
		if has(str(id)):
			return str(id)
	return ""


static func _manager() -> Sound:
	if is_instance_valid(_me):
		return _me
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	_me = Sound.new()
	_me.name = "Sound"
	_me.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(_me)
	return _me


static func _spatial(id: String, opts: Dictionary) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = _stream(id)
	p.pitch_scale = _pitch(opts)
	# (The fall-off is worked out here, from the camera: see gain().)
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = 0.0
	p.panning_strength = 0.6
	return p


static func _pitch(opts: Dictionary) -> float:
	return float(opts.get("pitch", 1.0)) * randf_range(0.95, 1.05)


static func _stream(id: String) -> AudioStream:
	if extra.has(id):
		var made: Array = extra[id]
		return made[randi() % made.size()]
	var paths: Array = _files[id]
	var path: String = paths[randi() % paths.size()]
	if not _streams.has(path):
		_streams[path] = load(path)
	return _streams[path]


static func _listener_distance(at: Vector3) -> float:
	var cam: Camera3D = null
	if Game.camera_rig != null and is_instance_valid(Game.camera_rig):
		cam = Game.camera_rig.camera
	if cam == null:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			cam = tree.root.get_camera_3d()
	return cam.global_position.distance_to(at) if cam != null else 0.0


## Finds the sound files (once).
static func _scan() -> void:
	if _scanned:
		return
	_scanned = true
	_add_dir(DIR, "")


static func _add_dir(dir_path: String, folder_id: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_add_dir(dir_path + sub + "/", sub if folder_id == "" else folder_id)
	for file in dir.get_files():
		# (An exported game lists "x.ogg.import" for "x.ogg".)
		file = file.trim_suffix(".import").trim_suffix(".remap")
		if not EXTENSIONS.has(file.get_extension().to_lower()):
			continue
		var id := folder_id
		if id == "":
			id = file.get_basename()
			var cut := id.rfind("_")
			if cut > 0 and id.substr(cut + 1).is_valid_int():
				id = id.substr(0, cut)
		var list: Array = _files.get(id, [])
		if not list.has(dir_path + file):
			list.append(dir_path + file)
		_files[id] = list


## Reads Sounds.txt (once): lines like "chop = 30, 80%, 4 voices".
static func _read_config() -> void:
	if not _config.is_empty():
		return
	_config["_read"] = {"scale": DEFAULT_SCALE, "volume": 1.0, "voices": DEFAULT_VOICES}
	var file := FileAccess.open(CONFIG, FileAccess.READ)
	if file == null:
		return
	while not file.eof_reached():
		var line := file.get_line()
		var hash_at := line.find("#")
		if hash_at >= 0:
			line = line.substr(0, hash_at)
		var eq := line.find("=")
		if eq < 0:
			continue
		var id := line.substr(0, eq).strip_edges()
		var entry := {"scale": DEFAULT_SCALE, "volume": 1.0, "voices": DEFAULT_VOICES}
		var first := true
		for part in line.substr(eq + 1).split(","):
			var bit := part.strip_edges()
			if bit == "":
				continue
			if bit.ends_with("%"):
				entry.volume = bit.trim_suffix("%").to_float() / 100.0
			elif first:
				entry.scale = bit.to_float()
				first = false
			else:
				# (A bare number after the scale: the voices.)
				entry.voices = maxi(1, bit.to_int())
		if id != "":
			_config[id] = entry


func _room_for(id: String, voices: int) -> bool:
	_playing = _playing.filter(func(p: Dictionary) -> bool: return is_instance_valid(p.player))
	if _playing.size() >= MOST:
		return false
	var n := 0
	for p in _playing:
		if p.id == id:
			n += 1
	return n < voices


func _process(_delta: float) -> void:
	for p in _playing:
		if is_instance_valid(p.player):
			_refresh(p)


## A sound's volume for how far the camera is from it now.
func _refresh(p: Dictionary) -> void:
	var spatial := p.player as AudioStreamPlayer3D
	if spatial == null:
		return
	var g := gain(_listener_distance(spatial.global_position), float(settings(p.id).scale)) * float(p.volume)
	spatial.volume_db = linear_to_db(maxf(g, 0.00001))
