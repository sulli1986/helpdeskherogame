extends PanelContainer
## The shift review (Day 38), opened from the shift report: every ticket closed this shift (desk.gd
## `history`), wrong ones first. Tap one for why it was right or wrong, then practise that kind or
## read its Field guide section.

signal practise(kind: String)

const UI := preload("res://scripts/ui.gd")
const Tickets := preload("res://scripts/tickets.gd")

var _list: VBoxContainer


func _ready() -> void:
	_list = UI.sheet(self, "Shift review")


func open(entries: Array) -> void:
	for c in _list.get_children():
		c.queue_free()
	var wrong: Array = entries.filter(func(e: Dictionary) -> bool: return not e.ok)
	var right: Array = entries.filter(func(e: Dictionary) -> bool: return e.ok)
	UI.wrap(UI.label(_list, "%d right, %d wrong or out of time. Tap a ticket to see why." % [right.size(), wrong.size()], 15, UI.MUTED))
	for i in wrong.size():
		_add(wrong[i], i == 0)  # the first one that went wrong starts open
	for e in right:
		_add(e, false)
	get_viewport().gui_release_focus()  # the shift report's buttons underneath would still take Enter
	visible = true


func _add(e: Dictionary, opened: bool) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	_list.add_child(col)
	var head := Button.new()
	var result: String = e.result
	if not e.ok and e.step != "":
		result += " (%s step)" % e.step.to_lower()
	if e.pay > 0:
		result += "  +$%d" % e.pay
	head.text = "%s\n#%d  %s  ·  %s" % [result, e.id, e.subject, e.client]
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.focus_mode = Control.FOCUS_NONE
	head.custom_minimum_size = Vector2(0, 56)
	head.add_theme_font_size_override("font_size", 15)
	head.add_theme_color_override("font_color", UI.GOOD if e.ok else UI.BAD)
	col.add_child(head)
	var body := PanelContainer.new()
	body.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 12))
	body.visible = opened
	col.add_child(body)
	head.pressed.connect(func() -> void: body.visible = not body.visible)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	body.add_child(v)
	UI.wrap(UI.label(v, e.why, 15, UI.TEXT))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	v.add_child(row)
	if e.kind in Tickets.KINDS:  # not a colleague ringing about an outage: there's no outage to link it to
		_button(row, "Practise %s" % UI.GUIDE_TOPICS[e.kind]).pressed.connect(func() -> void: practise.emit(e.kind))
	if OS.has_feature("web"):  # the site's /guide.html, in a new tab
		_button(row, "Field guide  ›").pressed.connect(func() -> void: UI.open_guide(e.kind))


func _button(parent: Node, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_color_override("font_color", UI.ACCENT)
	parent.add_child(b)
	return b


## Keys before anything underneath sees them (arrows would focus the shift report's buttons).
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	if event.pressed and event.physical_keycode == KEY_ESCAPE:
		visible = false
	get_viewport().set_input_as_handled()
