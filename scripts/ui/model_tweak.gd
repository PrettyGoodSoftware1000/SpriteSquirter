class_name ModelTweak
extends PanelContainer
## Tweak Models (the dev menu's checkbox, 0.77): shift-click a building and
## this panel opens at the top left with sliders for how that kind of
## building is drawn: its outline, cel shading, halftone dots, ink lines,
## tones, paint texture, colour, brightness, contrast, metal and shine
## (only the ones its materials have). A change goes to every building of
## that kind at once, the ones already standing and the ones built later
## (each kind gets its own copies of its materials the first time it is
## tweaked: see apply()). The game is paused while the panel is open; the
## camera still moves. Changes last for the game, not in a save; Copy puts
## the numbers on the clipboard.
##
## (0.78) It opens on a creature too: shift-click a giant in the test
## environment (open_on()); every giant of that kind there changes.
##
## (0.83) Export writes the kind's slider values to ModelTweaks.txt (one
## line a kind, as Copy gives it: "kind: id value, id value, ..."), and
## every kind saved there is drawn that way from then on, in every game
## (apply_key()). "Apply saved..." puts any saved line's values on the kind
## that is open, so one model's look can go on others. The file can be
## edited by hand; it is read again each time the panel opens.

## [id, label, lowest, highest, step]. "outline" is the width of the ink
## outline (the material's next pass); "roughness" is a Vibrant model's
## least roughness; on a raw model (a StandardMaterial3D) "metal", "shine"
## and "roughness" are its metallic, specular and roughness. Every other id
## is a shader uniform of that name.
const SLIDERS := [
	["outline", "Outline", 0.0, 3.0, 0.01],
	["cel", "Cel shading", 0.0, 1.0, 0.01],
	["halftone", "Halftone dots", 0.0, 1.0, 0.01],
	["ink_edges", "Ink lines", 0.0, 1.0, 0.01],
	["ink", "Ink lines", 0.0, 1.0, 0.01],
	["ink_width", "Ink line width", 0.25, 4.0, 0.05],
	["ink_from", "Fewer ink lines", 0.0, 0.6, 0.01],
	["posterize", "Tones (0: smooth)", 0.0, 12.0, 1.0],
	["detail", "Paint texture", 0.0, 1.0, 0.01],
	["saturate", "Colour", 0.0, 2.5, 0.01],
	["brighten", "Brightness", 0.3, 2.5, 0.01],
	["contrast", "Contrast", 0.5, 2.0, 0.01],
	["metal", "Metal", 0.0, 1.0, 0.01],
	["shine", "Shine", 0.0, 1.0, 0.01],
	["roughness", "Roughness", 0.0, 1.0, 0.01],
]

## The shaders' own defaults for the sliders' uniforms, for when the
## renderer cannot say (with no window: the smoke test).
const DEFAULTS := {"cel": 1.0, "halftone": 1.0, "ink_edges": 0.0, "ink": 0.8, "ink_width": 2.0, "ink_from": 0.08,
	"posterize": 0.0, "detail": 0.0, "saturate": 1.0, "brighten": 1.0, "contrast": 1.15, "metal": 0.25, "shine": 0.25,
	"min_roughness": 0.55, "width": 1.0}

## key -> {a material it was built with: the copy the sliders change}. A
## building's key is its kind; a giant's "creature:<what it is>".
static var _copies := {}
## key -> {slider id: the value it was set to}, so a model made later with
## materials of its own (each creature has its own) gets them too.
static var _values := {}

## The settings file (0.83). Run from the project, it is the project's own
## (so it can go into the game); an exported game cannot write there, so it
## keeps its own in user://, read after the project's. (The smoke test
## points this at a file of its own.)
const FILE := "res://ModelTweaks.txt"
const USER_FILE := "user://ModelTweaks.txt"
static var file_path := ""
## key -> {slider id: value}, as saved in the file; read when first needed.
static var _saved := {}
static var _saved_read := false

## The key (a building's kind) being tweaked.
var kind := ""
var _title: Label
var _rows: VBoxContainer
var _note: Label
var _saved_list: OptionButton
## The keys behind _saved_list's items (item k is _saved_keys[k - 1]).
var _saved_keys: PackedStringArray = []
var _was_paused := false
var _camera_mode := Node.PROCESS_MODE_INHERIT
## The panel opens at the top, just right of this one (the HUD's village
## numbers), so it covers neither them nor much of the view.
var beside: Control


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(10, 64)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 13)
	box.add_child(_title)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 0)
	box.add_child(_rows)
	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	for entry: Array in [["Reset", _reset], ["Copy", _copy_values], ["Export", export_values], ["Close (Esc)", close]]:
		var b := Button.new()
		b.text = entry[0]
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(entry[1])
		if entry[0] == "Export":
			b.tooltip_text = "Save these settings to ModelTweaks.txt: every one of this kind looks like this from now on."
		buttons.add_child(b)
	_saved_list = OptionButton.new()
	_saved_list.focus_mode = Control.FOCUS_NONE
	_saved_list.add_theme_font_size_override("font_size", 12)
	_saved_list.tooltip_text = "Put another model's saved settings (ModelTweaks.txt) on this one."
	_saved_list.item_selected.connect(func(index: int) -> void:
		if index > 0:
			apply_saved(_saved_keys[index - 1])
		_saved_list.select(0))
	box.add_child(_saved_list)
	_note = Label.new()
	_note.add_theme_font_size_override("font_size", 11)
	_note.modulate = Color(1, 1, 1, 0.7)
	box.add_child(_note)


## Opens the panel for building `b`'s kind, and pauses the game.
func open(b: Node3D) -> void:
	var of_kind := String(b.get_meta("kind", ""))
	if of_kind == "":
		return
	var nodes: Array[Node] = [b]
	for node in get_tree().get_nodes_in_group("buildings"):
		if String(node.get_meta("kind", "")) == of_kind:
			nodes.append(node)
	open_on(of_kind, "%s  (every one)" % BuildingCatalog.title(of_kind), nodes)


## Opens the panel for `nodes` (every model the sliders change, which share
## the key `key`), titled `title`, and pauses the game.
func open_on(key: String, title: String, nodes: Array[Node]) -> void:
	kind = key
	var map: Dictionary = _copies.get_or_add(kind, {})
	for node in nodes:
		_swap(node, map, true)
	_title.text = title
	position = Vector2(beside.get_global_rect().end.x + 8.0 if beside != null else 10.0, 10.0)
	_build_rows()
	read_saved()
	_fill_saved_list()
	_note.text = ""
	if not visible:
		_was_paused = get_tree().paused
		var cam := Game.camera_rig
		if cam != null:
			_camera_mode = cam.process_mode
			cam.process_mode = Node.PROCESS_MODE_ALWAYS
	visible = true
	get_tree().paused = true


## Closes the panel; the game goes on.
func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = _was_paused
	if Game.camera_rig != null:
		Game.camera_rig.process_mode = _camera_mode


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key != null and key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


## The sliders this kind's materials have, at their values now.
func _build_rows() -> void:
	for child in _rows.get_children():
		child.queue_free()
	var mats := materials(kind)
	for s: Array in SLIDERS:
		var id: String = s[0]
		var value: Variant = null
		for m in mats:
			value = value_of(m, id)
			if value != null:
				break
		if value == null:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_rows.add_child(row)
		var name_label := Label.new()
		name_label.text = s[1]
		name_label.custom_minimum_size.x = 104
		name_label.add_theme_font_size_override("font_size", 12)
		row.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = s[2]
		slider.max_value = s[3]
		slider.step = s[4]
		slider.custom_minimum_size = Vector2(130, 16)
		slider.focus_mode = Control.FOCUS_NONE
		slider.set_value_no_signal(float(value))
		row.add_child(slider)
		var shown := Label.new()
		shown.custom_minimum_size.x = 36
		shown.add_theme_font_size_override("font_size", 12)
		shown.text = _num(float(value))
		row.add_child(shown)
		slider.value_changed.connect(func(v: float) -> void:
			set_value(kind, id, v)
			shown.text = _num(v))


## The materials the sliders change for `kind` (its copies).
static func materials(of_kind: String) -> Array[Material]:
	var out: Array[Material] = []
	for m: Material in (_copies.get(of_kind, {}) as Dictionary).values():
		out.append(m)
	return out


## Sets slider `id` to `v` on every one of `of_kind`'s materials that has it.
static func set_value(of_kind: String, id: String, v: float) -> void:
	(_values.get_or_add(of_kind, {}) as Dictionary)[id] = v
	for m in materials(of_kind):
		_set_on(m, id, v)


## Slider `id`'s value in material `m`, or null if `m` has no such thing.
static func value_of(m: Material, id: String) -> Variant:
	if id == "outline":
		var o := m.next_pass as ShaderMaterial
		return _param(o, "width") if o != null else null
	if m is ShaderMaterial:
		return _param(m, "min_roughness" if id == "roughness" else id)
	if m is BaseMaterial3D:
		var base := m as BaseMaterial3D
		match id:
			"metal":
				return base.metallic
			"shine":
				return base.metallic_specular
			"roughness":
				return base.roughness
	return null


static func _set_on(m: Material, id: String, v: float) -> void:
	if value_of(m, id) == null:
		return
	if id == "outline":
		(m.next_pass as ShaderMaterial).set_shader_parameter("width", v)
	elif m is ShaderMaterial:
		(m as ShaderMaterial).set_shader_parameter("min_roughness" if id == "roughness" else id, v)
	elif m is BaseMaterial3D:
		var base := m as BaseMaterial3D
		match id:
			"metal":
				base.metallic = v
			"shine":
				base.metallic_specular = v
			"roughness":
				base.roughness = v


## A shader material's uniform `uniform_name` (its default if never set),
## or null if its shader has none.
static func _param(m: ShaderMaterial, uniform_name: String) -> Variant:
	if m == null or m.shader == null:
		return null
	for u: Dictionary in m.shader.get_shader_uniform_list():
		if u.name == uniform_name:
			if u.type != TYPE_FLOAT and u.type != TYPE_INT:
				return null
			var v: Variant = m.get_shader_parameter(uniform_name)
			if v == null:
				v = RenderingServer.shader_get_parameter_default(m.shader.get_rid(), uniform_name)
			if v == null:
				v = DEFAULTS.get(uniform_name, null)
			return float(v) if v != null else null
	return null


## Building `b` (just made by BuildingFactory) wears its kind's tweaked
## materials, if its kind has been tweaked.
static func apply(b: Node) -> void:
	apply_key(b, String(b.get_meta("kind", "")))


## `node` wears the tweaked materials of key `key`, if it has been tweaked
## (in this game, or saved in ModelTweaks.txt).
static func apply_key(node: Node, key: String) -> void:
	if not _copies.has(key):
		if not _saved_read:
			read_saved()
		if not _saved.has(key):
			return
		_copies[key] = {}
		_values[key] = (_saved[key] as Dictionary).duplicate()
	var map: Dictionary = _copies[key]
	var before := map.size()
	_swap(node, map, true)
	if map.size() > before:
		# (Copies of materials of its own: the sliders' values go on them.)
		var values: Dictionary = _values.get(key, {})
		for m: Material in map.values().slice(before):
			for id: String in values:
				_set_on(m, id, values[id])


## Puts on every mesh of `node` the copy in `map` of each material it wears
## (making copies, with their outlines, if `make`).
static func _swap(node: Node, map: Dictionary, make: bool) -> void:
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		meshes.append(node)
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.material_override != null:
			mi.material_override = _copy(map, mi.material_override, make)
			continue
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s)
			if m == null:
				m = mi.mesh.surface_get_material(s)
			if m != null:
				mi.set_surface_override_material(s, _copy(map, m, make))


static func _copy(map: Dictionary, m: Material, make: bool) -> Material:
	if map.has(m):
		return map[m]
	if not make or map.values().has(m):
		return m
	var c := m.duplicate() as Material
	if m.next_pass != null:
		c.next_pass = m.next_pass.duplicate() as Material
	map[m] = c
	return c


## Every slider back to how the kind was built.
func _reset() -> void:
	var map: Dictionary = _copies.get(kind, {})
	for original: Material in map:
		for s: Array in SLIDERS:
			var v: Variant = value_of(original, s[0])
			if v != null:
				_set_on(map[original], s[0], float(v))
	_values.erase(kind)
	_build_rows()
	_note.text = "Back to how it was built."


## The numbers, one line, onto the clipboard (to keep or pass on).
func _copy_values() -> void:
	var line := line_of(kind, values_now(kind))
	DisplayServer.clipboard_set(line)
	_note.text = "Copied: " + line


## The slider values of `of_kind`'s materials now, slider id -> value.
static func values_now(of_kind: String) -> Dictionary:
	var mats := materials(of_kind)
	var out := {}
	for s: Array in SLIDERS:
		for m in mats:
			var v: Variant = value_of(m, s[0])
			if v != null:
				out[s[0]] = float(v)
				break
	return out


## One line of the settings file (and of Copy): "kind: id value, ...".
static func line_of(of_kind: String, values: Dictionary) -> String:
	var parts := PackedStringArray()
	for id: String in values:
		parts.append("%s %s" % [id, _num(float(values[id]))])
	return "%s: %s" % [of_kind, ", ".join(parts)]


## A line of the settings file as [kind, {slider id: value}], or [] if it
## is not one (a comment or blank).
static func parse_line(line: String) -> Array:
	var text := line.strip_edges()
	var colon := text.find(":")
	if text == "" or text.begins_with("#") or colon < 1:
		return []
	var values := {}
	for part in text.substr(colon + 1).split(",", false):
		var bits := part.strip_edges().split(" ", false)
		if bits.size() == 2 and bits[1].is_valid_float():
			values[bits[0]] = bits[1].to_float()
	return [text.substr(0, colon).strip_edges(), values]


static func _files() -> PackedStringArray:
	if file_path != "":
		return PackedStringArray([file_path])
	if OS.has_feature("template"):
		return PackedStringArray([FILE, USER_FILE])
	return PackedStringArray([FILE])


## (Re)reads the saved settings (ModelTweaks.txt).
static func read_saved() -> void:
	_saved_read = true
	_saved.clear()
	for path in _files():
		if not FileAccess.file_exists(path):
			continue
		for line in FileAccess.get_file_as_string(path).split("\n"):
			var entry := parse_line(line)
			if not entry.is_empty() and not (entry[1] as Dictionary).is_empty():
				_saved[entry[0]] = entry[1]


## The saved settings of every kind, key -> {slider id: value}.
static func saved() -> Dictionary:
	if not _saved_read:
		read_saved()
	return _saved


## Writes the open kind's settings to the file (its line replaced, or
## added), so every one of the kind is drawn that way from now on.
func export_values() -> void:
	var values := values_now(kind)
	if values.is_empty():
		return
	var path := _files()[_files().size() - 1]
	var lines := PackedStringArray()
	if FileAccess.file_exists(path):
		lines = FileAccess.get_file_as_string(path).split("\n")
	else:
		lines = PackedStringArray(["# Tweak Models settings (the dev menu's Tweak Models, Export button).",
			"# One line a model: its kind, then each slider and its value. Every model",
			"# of a kind listed here is drawn this way. Lines can be edited or deleted.", ""])
	var line := line_of(kind, values)
	var found := false
	for k in lines.size():
		var entry := parse_line(lines[k])
		if not entry.is_empty() and entry[0] == kind:
			lines[k] = line
			found = true
			break
	if not found:
		while not lines.is_empty() and lines[lines.size() - 1].strip_edges() == "":
			lines.remove_at(lines.size() - 1)
		lines.append(line)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_note.text = "Could not write %s." % path
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	read_saved()
	_fill_saved_list()
	_note.text = "Saved to %s." % path.get_file()


## Puts the saved settings of `key` on the open kind (the sliders it has).
func apply_saved(key: String) -> void:
	var values: Dictionary = saved().get(key, {})
	for id: String in values:
		set_value(kind, id, float(values[id]))
	_build_rows()
	_note.text = "%s's settings put on these." % _title_of(key)


func _fill_saved_list() -> void:
	_saved_list.clear()
	_saved_list.add_item("Apply saved settings...")
	_saved_keys.clear()
	var keys := saved().keys()
	keys.sort()
	for key: String in keys:
		_saved_keys.append(key)
		_saved_list.add_item(_title_of(key))
	_saved_list.disabled = _saved_keys.is_empty()
	_saved_list.select(0)


static func _title_of(key: String) -> String:
	return key.trim_prefix("creature:").capitalize() if key.begins_with("creature:") else BuildingCatalog.title(key)


static func _num(v: float) -> String:
	return str(roundi(v)) if is_equal_approx(v, roundf(v)) else ("%.2f" % v)
