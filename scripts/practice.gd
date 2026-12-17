extends PanelContainer
## Practise a ticket (Day 38): pick a ticket type from the title screen (P) and work it with no clock,
## pay or reputation (desk.gd `practice`). Types that went wrong on the last shift are listed first.

signal picked(kind: String)  # a Tickets.KINDS entry, or "any"

const UI := preload("res://scripts/ui.gd")
const Tickets := preload("res://scripts/tickets.gd")
## Every kind in Tickets.KINDS and the tool it's worked in (test_practice.gd checks none is missing).
const WHERE := {"phish": "Mail Console", "lockout": "Accounts", "share": "Accounts and Client Wiki", "printer": "Network Map",
	"network": "Command prompt and Network Map", "licence": "Accounts", "mfa": "Accounts", "driver": "Remote Control",
	"bitlocker": "Accounts", "laptop": "Imaging Bench", "leaver": "Accounts", "disk": "Remote Control",
	"missing": "Mail Console", "mailbox": "Accounts and Client Wiki", "phone": "Accounts", "restore": "Backups"}

var kind_btns := {}  # kind -> Button (the demo presses one)
var _list: VBoxContainer


func _ready() -> void:
	_list = UI.sheet(self, "Practise a ticket")


## kinds_done: career.kinds (the bitmask of kinds closed right in a shift). wrong: kinds that went wrong last shift.
func open(kinds_done: int, wrong: Dictionary) -> void:
	for c in _list.get_children():
		c.queue_free()
	kind_btns.clear()
	UI.wrap(UI.label(_list, "Pick a ticket and take your time: no clock, no pay, no reputation, and the senior's hints are free. Get it wrong and you can try the same one again. Nothing here counts towards your career.", 15, UI.MUTED))
	_add(_list, "any", "Surprise me\nA different kind of ticket each time", UI.ACCENT)
	var vp := get_viewport_rect().size
	var grid := GridContainer.new()
	grid.columns = 1 if vp.y > vp.x else 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(grid)
	var kinds: Array = Tickets.KINDS.filter(func(k: String) -> bool: return wrong.has(k))
	kinds.append_array(Tickets.KINDS.filter(func(k: String) -> bool: return not wrong.has(k)))
	for k in kinds:
		var done: bool = (kinds_done & (1 << Tickets.KINDS.find(k))) != 0
		var note := "went wrong last shift" if wrong.has(k) else ("closed right before" if done else "not closed right yet")
		_add(grid, k, "%s\n%s  ·  %s" % [UI.kind_name(k), WHERE[k], note],
			UI.PRIORITY[2] if wrong.has(k) else (UI.GOOD if done else UI.TEXT))
	get_viewport().gui_release_focus()  # a name or password box underneath would take the keys
	visible = true


func _add(parent: Node, kind: String, text: String, colour: Color) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 60)
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", colour)
	b.pressed.connect(func() -> void: picked.emit(kind))
	parent.add_child(b)
	kind_btns[kind] = b


## While it's open the title screen underneath mustn't hear its keys (Enter would start a shift).
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	if event.pressed and not event.echo and event.physical_keycode in [KEY_ESCAPE, KEY_P]:
		visible = false
	get_viewport().set_input_as_handled()
