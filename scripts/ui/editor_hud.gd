class_name EditorHud
extends CanvasLayer
## The map editor's panel: map name, tools, save / play / leave, and a
## status line. Emits signals only; EditorMode does the work.

signal tool_selected(tool: int)
signal save_requested
signal play_requested
signal menu_requested
signal new_requested(size: int, random: bool)
## The Place island / Place mini island tools' numbers, typed in.
signal island_size_typed(diameter: float)
signal island_height_typed(height: float)
signal name_changed(text: String)
signal expand_requested
signal palette_selected(index: int)

const HELP := "WASD pan   Q/E rotate   Wheel zoom   Middle-drag tilt   1-9, 0 tools   Ctrl+wheel brush, island size or bridge width   Shift+drag island height   R turn cave   Ctrl+S save"

var _name_edit: LineEdit
var _size_label: Label
var _tool_buttons: Array[Button] = []
var _hint: Label
var _brush: Label
var _counts: Label
var _status: Label
var _expand_panel: PanelContainer
var _expand_label: Label
var _palette_buttons: Array[Button] = []
## The island tools' options (0.78): shown while Place island or Place mini
## island is picked.
var _island_box: VBoxContainer
var island_hills: CheckBox
var island_trees: CheckBox
var island_rocks: CheckBox
var _island_checks: HBoxContainer
## "Diameter (m)", or for the Bridge tool (0.80) "Width (m)".
var _diameter_label: Label
var _diameter: SpinBox
var _height_row: HBoxContainer
var _height: SpinBox
var _random_check: CheckBox


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.theme = UiTheme.get_theme()

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.custom_minimum_size.x = 380
	panel.add_child(box)
	var title := Label.new()
	title.text = "Map editor"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)

	var name_row := HBoxContainer.new()
	box.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "Name"
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.max_length = 40
	_name_edit.text_changed.connect(func(t: String) -> void: name_changed.emit(t))
	_name_edit.text_submitted.connect(func(_t: String) -> void: _name_edit.release_focus())
	name_row.add_child(_name_edit)
	_size_label = Label.new()
	_size_label.modulate = Color(1, 1, 1, 0.75)
	box.add_child(_size_label)

	box.add_child(_heading("Tools"))
	var grid := GridContainer.new()
	grid.columns = 3
	box.add_child(grid)
	var group := ButtonGroup.new()
	for k in EditorMode.TOOL_NAMES.size():
		var b := _button(("%d %s" % [(k + 1) % 10, EditorMode.TOOL_NAMES[k]]) if k < 10 else EditorMode.TOOL_NAMES[k])
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: tool_selected.emit(k))
		grid.add_child(b)
		_tool_buttons.append(b)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(380, 44)
	box.add_child(_hint)
	_build_island_options(box)
	_brush = Label.new()
	box.add_child(_brush)
	_counts = Label.new()
	_counts.modulate = Color(1, 1, 1, 0.8)
	box.add_child(_counts)

	# The colours the map is played in.
	box.add_child(_heading("Colour palette"))
	var palettes := GridContainer.new()
	palettes.columns = 4
	box.add_child(palettes)
	var palette_group := ButtonGroup.new()
	for k in Art.PALETTES.size():
		var b := _button(Art.PALETTES[k].name)
		b.toggle_mode = true
		b.button_group = palette_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "Play this map in the %s colours." % Art.PALETTES[k].name
		b.pressed.connect(func() -> void: palette_selected.emit(k))
		palettes.add_child(b)
		_palette_buttons.append(b)

	var actions := HBoxContainer.new()
	box.add_child(actions)
	var save := _button("Save")
	save.pressed.connect(func() -> void: save_requested.emit())
	actions.add_child(save)
	var play := _button("Save and play")
	play.pressed.connect(func() -> void: play_requested.emit())
	actions.add_child(play)
	var menu := _button("Main menu")
	menu.pressed.connect(func() -> void: menu_requested.emit())
	actions.add_child(menu)

	box.add_child(_heading("Start a new map"))
	var sizes := HBoxContainer.new()
	box.add_child(sizes)
	for k in Terrain.SIZES.size():
		var size: int = Terrain.SIZES[k]
		var b := _button("%s %d m" % [Terrain.SIZE_NAMES[k], size])
		b.tooltip_text = "A new map of this size: empty sky (or a random island)."
		b.pressed.connect(func() -> void: new_requested.emit(size, _random_check.button_pressed))
		sizes.add_child(b)
	_random_check = CheckBox.new()
	_random_check.text = "Random island"
	_random_check.tooltip_text = "Start the new map from a random island, with trees and rocks, instead of empty sky."
	_random_check.focus_mode = Control.FOCUS_NONE
	sizes.add_child(_random_check)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 380
	_status.modulate = Color(1.0, 0.9, 0.6)
	box.add_child(_status)

	# Asked when the land brush reaches the edge of the map square.
	_expand_panel = PanelContainer.new()
	_expand_panel.set_anchors_preset(Control.PRESET_CENTER)
	_expand_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_expand_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_expand_panel.visible = false
	root.add_child(_expand_panel)
	var ask := VBoxContainer.new()
	ask.add_theme_constant_override("separation", 10)
	_expand_panel.add_child(ask)
	_expand_label = Label.new()
	_expand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ask.add_child(_expand_label)
	var answers := HBoxContainer.new()
	answers.alignment = BoxContainer.ALIGNMENT_CENTER
	answers.add_theme_constant_override("separation", 10)
	ask.add_child(answers)
	var yes := _button("Make the map bigger")
	yes.pressed.connect(func() -> void:
		_expand_panel.visible = false
		expand_requested.emit())
	answers.add_child(yes)
	var no := _button("Not now")
	no.pressed.connect(func() -> void: _expand_panel.visible = false)
	answers.add_child(no)

	var help_panel := PanelContainer.new()
	help_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help_panel.position = Vector2(12, -12)
	help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(help_panel)
	var help := Label.new()
	help.text = HELP
	help.add_theme_font_size_override("font_size", 13)
	help_panel.add_child(help)


## The Place island tool's checkboxes and diameter, and the Place mini
## island tool's diameter and height.
func _build_island_options(box: VBoxContainer) -> void:
	_island_box = VBoxContainer.new()
	_island_box.add_theme_constant_override("separation", 4)
	_island_box.visible = false
	box.add_child(_island_box)
	_island_checks = HBoxContainer.new()
	_island_box.add_child(_island_checks)
	island_hills = _check("Generate hills", "Hills and plains like a random island's. Off: a low, almost flat meadow.")
	island_trees = _check("Generate trees", "Woods and lone trees on it, as on a random island.")
	island_rocks = _check("Generate rocks", "Boulder fields on it (villagers break them up for stone).")
	for c in [island_hills, island_trees, island_rocks]:
		_island_checks.add_child(c)
	var size_row := HBoxContainer.new()
	_island_box.add_child(size_row)
	_diameter_label = Label.new()
	_diameter_label.text = "Diameter (m)"
	_diameter_label.custom_minimum_size.x = 110
	size_row.add_child(_diameter_label)
	_diameter = SpinBox.new()
	_diameter.step = 1.0
	_diameter.custom_minimum_size.x = 110
	_diameter.value_changed.connect(func(v: float) -> void: island_size_typed.emit(v))
	_diameter.get_line_edit().text_submitted.connect(func(_t: String) -> void: _diameter.get_line_edit().release_focus())
	size_row.add_child(_diameter)
	var size_tip := Label.new()
	size_tip.text = "Ctrl + wheel"
	size_tip.modulate = Color(1, 1, 1, 0.6)
	size_row.add_child(size_tip)
	_height_row = HBoxContainer.new()
	_island_box.add_child(_height_row)
	var height_label := Label.new()
	height_label.text = "Height (m)"
	height_label.custom_minimum_size.x = 110
	_height_row.add_child(height_label)
	_height = SpinBox.new()
	_height.min_value = -40.0
	_height.max_value = 120.0
	_height.step = 0.5
	_height.custom_minimum_size.x = 110
	_height.value_changed.connect(func(v: float) -> void: island_height_typed.emit(v))
	_height.get_line_edit().text_submitted.connect(func(_t: String) -> void: _height.get_line_edit().release_focus())
	_height_row.add_child(_height)
	var height_tip := Label.new()
	height_tip.text = "Shift + drag"
	height_tip.modulate = Color(1, 1, 1, 0.6)
	_height_row.add_child(height_tip)


func _check(text: String, tip: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.tooltip_text = tip
	c.button_pressed = true
	c.focus_mode = Control.FOCUS_NONE
	return c


## Shows the island options for `tool` ("island", "mini", "bridge" or ""
## for none), with the diameter (`lo`..`hi`; a bridge's width) and height.
## `with_height` shows the height for an island too (once there is land:
## the first island goes at the standard level).
func show_island_options(tool: String, diameter: float, lo: float, hi: float, height: float, with_height := false) -> void:
	_island_box.visible = tool != ""
	_brush.visible = tool == ""
	_island_checks.visible = tool == "island"
	_height_row.visible = tool == "mini" or (tool == "island" and with_height)
	_diameter_label.text = "Width (m)" if tool == "bridge" else "Diameter (m)"
	# (Quietly: a new range would otherwise clamp the value and report it as typed.)
	_diameter.set_block_signals(true)
	_diameter.min_value = lo
	_diameter.max_value = hi
	_diameter.value = diameter
	_diameter.set_block_signals(false)
	_height.set_value_no_signal(height)


func set_island_diameter(diameter: float) -> void:
	_diameter.set_value_no_signal(diameter)


func set_island_height(height: float) -> void:
	_height.set_value_no_signal(height)


func island_height_visible() -> bool:
	return _height_row.visible


func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.modulate = Color(1.0, 0.9, 0.6)
	return label


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


func set_map(map_name: String, size: int) -> void:
	_name_edit.text = map_name
	_size_label.text = "Size: %s   (no buildings: villagers build them in the game)" % MapData.size_name(size)


func set_tool(tool: int, hint: String) -> void:
	for k in _tool_buttons.size():
		_tool_buttons[k].set_pressed_no_signal(k == tool)
	_hint.text = hint


func set_brush(radius: float) -> void:
	_brush.text = "Brush radius: %d m   ( Ctrl + wheel )" % roundi(radius)


func set_palette(index: int) -> void:
	for k in _palette_buttons.size():
		_palette_buttons[k].set_pressed_no_signal(k == index)


func set_counts(starts: int, caves: int, trees: int, rocks: int, minis := 0) -> void:
	_counts.text = "Start locations %d/%d   Caves %d   Trees %d   Rocks %d   Mini islands %d" % [starts, MapData.MAX_STARTS, caves, trees, rocks, minis]


func ask_expand(size: int, bigger: int) -> void:
	_expand_label.text = "The island has reached the edge of the map (%d m square).\nMake the map %d m square? Nothing on it moves." % [size, bigger]
	_expand_panel.visible = true


func set_status(text: String) -> void:
	_status.text = text
