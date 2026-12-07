class_name LoadingScreen
extends CanvasLayer
## The loading screen (0.85): covers the window while main.gd builds a
## world (a map, a saved game, a random island or the menu's island), with
## a bar for how far along it is and a line saying what it is doing.
## Game keeps one (Game.show_loading() and Game.hide_loading()), so it
## lasts through the scene reload that starts a new world.

var _bar: ProgressBar
var _what: Label
var _title: Label


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var back := ColorRect.new()
	back.color = Color(0.06, 0.07, 0.09)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(back)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(520, 0)
	box.position = Vector2(-260, -50)
	box.add_theme_constant_override("separation", 12)
	back.add_child(box)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", Color(1.0, 0.93, 0.75))
	box.add_child(_title)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(520, 22)
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.show_percentage = false
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color(0.14, 0.15, 0.19)
	groove.border_color = Color(1.0, 0.9, 0.6, 0.25)
	groove.set_border_width_all(1)
	groove.set_corner_radius_all(8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.75, 0.35)
	fill.set_corner_radius_all(8)
	_bar.add_theme_stylebox_override("background", groove)
	_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(_bar)
	_what = Label.new()
	_what.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_what.add_theme_color_override("font_color", Color(0.8, 0.82, 0.88))
	box.add_child(_what)
	visible = false


## Shows it, the bar at `share` of the way (0 to 1), saying `what`; `title`
## (if given) is the big line above the bar.
func show_at(share: float, what: String, title := "") -> void:
	# (Never back along while it is up.)
	var s := clampf(share, 0.0, 1.0)
	_bar.value = s if not visible else maxf(_bar.value, s)
	visible = true
	_what.text = what
	if title != "":
		_title.text = title


func finish() -> void:
	visible = false
	_bar.value = 0.0
