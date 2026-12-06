class_name MapData
extends RefCounted
## Saving and loading maps made in the map editor.
##
## A map is one compressed file in user://maps/ holding a Dictionary:
##   version, name, size, seed       (the seed rebuilds the island outline)
##   heights, bare, rivers           (the terrain, from Terrain.export_map)
##   island, water, sand, rock       (land mask, water surface, painted
##                                    layers; version 2 and later)
##   grounds: [Terrain.export_map()] (islands at other heights, 0.79: each
##                                    an upper ground with its base_level)
##   starts: PackedVector2Array      (start locations the player picks from)
##   start_heights: PackedFloat32Array (0.79: the height of each start)
##   caves:  [{pos: Vector2, facing: float, y: float}]  (y since 0.79)
##   trees:  [[x, z, rotation, seed, y]]  rocks: [[x, z, seed, scale, y]]
##                (y since 0.79: the ground they stand on)
##   sky_islands: [SkyIsland.to_data()]  (mini islands, 0.78; a map
##                without it gets the random ones older maps had)
##   sky_trees: [[x, y, z, rotation, seed]]  sky_rocks: [[x, y, z, seed, scale]]
##                (trees and rocks on the mini islands)
##   bridges: [IslandBridge.to_data()]  (0.80: {a: [x, y, z], b: [x, y, z],
##                width}, the two ends of each bridge between islands)
##   paths: [PackedVector2Array]  (the gooblins' ways, each from a cave to a
##                start; two points in a row at a bridge's two ends cross it)
##   path_pieces: [PackedVector2Array]  (0.84: the paths as drawn in the
##                editor, each between a cave, a start or a bridge's end)
## Maps never contain buildings: the player's villagers build those.

const DIR := "user://maps/"
const EXT := ".map"
const VERSION := 2
const MAX_STARTS := 8


static func path_for(map_name: String) -> String:
	var slug := ""
	for c in map_name.strip_edges().to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			slug += c
		elif not slug.ends_with("_"):
			slug += "_"
	slug = slug.trim_prefix("_").trim_suffix("_")
	if slug.is_empty():
		slug = "untitled"
	return DIR + slug + EXT


static func save(data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := path_for(data.get("name", ""))
	var file := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return FileAccess.get_open_error()
	data["version"] = VERSION
	file.store_var(data)
	file.close()
	return OK


## Returns the map, or an empty Dictionary if the file is missing or broken.
static func load_map(path: String) -> Dictionary:
	var file := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		push_warning("Could not open map %s" % path)
		return {}
	var data: Variant = file.get_var()
	file.close()
	if not data is Dictionary or not _is_valid(data):
		push_warning("Map %s is damaged or from an unknown version" % path)
		return {}
	return data


## Name, size and start count of every saved map, sorted by name.
static func list_maps() -> Array[Dictionary]:
	var maps: Array[Dictionary] = []
	var dir := DirAccess.open(DIR)
	if dir == null:
		return maps
	for file_name in dir.get_files():
		if not file_name.ends_with(EXT):
			continue
		var path := DIR + file_name
		var data := load_map(path)
		if data.is_empty():
			continue
		maps.append({"name": data.name, "path": path, "size": data.size, "starts": (data.starts as PackedVector2Array).size()})
	maps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.name).nocasecmp_to(b.name) < 0)
	return maps


## The map with `add` metres of empty sky added on every side. Things on
## the map keep their world positions, because the map stays centred.
static func expand(data: Dictionary, add: int) -> Dictionary:
	var out := _expand_layers(data, add)
	var grounds: Array = []
	for gd: Dictionary in data.get("grounds", []):
		grounds.append(_expand_layers(gd, add))
	if data.has("grounds"):
		out["grounds"] = grounds
	return out


## One ground's layers with `add` samples of sky on every side.
static func _expand_layers(data: Dictionary, add: int) -> Dictionary:
	var old_n: int = int(data.size) + 1
	var size: int = int(data.size) + add * 2
	var n := size + 1
	var out := data.duplicate()
	out.size = size
	var layers := {"heights": Terrain.VOID_HEIGHT, "bare": 0.0, "water": Terrain.NO_WATER, "sand": 0.0, "rock": 0.0}
	for key in layers:
		var src: PackedFloat32Array = data[key]
		var dst := PackedFloat32Array()
		dst.resize(n * n)
		dst.fill(layers[key])
		for j in old_n:
			for i in old_n:
				dst[(j + add) * n + i + add] = src[j * old_n + i]
		out[key] = dst
	var land := PackedByteArray()
	land.resize(n * n)
	var old_land: PackedByteArray = data.island
	for j in old_n:
		for i in old_n:
			land[(j + add) * n + i + add] = old_land[j * old_n + i]
	out.island = land
	return out


static func size_name(size: int) -> String:
	var k := Terrain.SIZES.find(size)
	return "%s (%d m)" % [Terrain.SIZE_NAMES[k] if k >= 0 else "Custom", size]


static func _is_valid(d: Dictionary) -> bool:
	for key in ["version", "name", "size", "seed", "heights", "bare", "rivers", "starts", "caves", "trees", "rocks"]:
		if not d.has(key):
			return false
	if int(d.version) > VERSION or not Terrain.valid_size(int(d.size)):
		return false
	for gd: Variant in d.get("grounds", []):
		if not gd is Dictionary or not _layers_valid(gd, int(d.size), 2):
			return false
	for bd: Variant in d.get("bridges", []):
		if not bd is Dictionary or not (bd.get("a") is Array and (bd.a as Array).size() == 3 and bd.get("b") is Array and (bd.b as Array).size() == 3):
			return false
	return _layers_valid(d, int(d.size), int(d.version)) and d.starts is PackedVector2Array


static func _layers_valid(d: Dictionary, size: int, version: int) -> bool:
	var n: int = size + 1
	if int(d.get("size", size)) != size:
		return false
	var layers := ["heights", "bare"]
	if version >= 2:
		layers.append_array(["water", "sand", "rock"])
		if not (d.get("island") is PackedByteArray and (d.island as PackedByteArray).size() == n * n):
			return false
	for key in layers:
		if not (d.get(key) is PackedFloat32Array and (d[key] as PackedFloat32Array).size() == n * n):
			return false
	return true
