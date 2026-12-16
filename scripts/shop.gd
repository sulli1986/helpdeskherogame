extends PanelContainer
## Kit and training (Day 39): spend career pay on things that help every shift (kit.gd). Opened from
## the shift report and the title screen (K). Buying takes two presses: there are no refunds.

signal bought(id: String)  # main.gd saves it

const UI := preload("res://scripts/ui.gd")
const Kit := preload("res://scripts/kit.gd")

var buy_btns := {}  # id -> Button (the demo presses them)
var _list: VBoxContainer
var _career := {}
var _note := ""
var _asked_at := 0   # when, so a double-click on a price can't buy it
var _confirm := ""  # the item whose button has been pressed once


func _ready() -> void:
	_list = UI.sheet(self, "Kit and training")


func open(career: Dictionary, note := "") -> void:
	_career = career
	_note = note
	_confirm = ""
	(_list.get_parent() as ScrollContainer).scroll_vertical = 0
	_fill()
	get_viewport().gui_release_focus()  # the buttons or boxes underneath would still take keys
	visible = true


## First press asks, the second buys.
func press(id: String) -> void:
	if not Kit.can_buy(_career, id):
		return
	if _confirm != id:
		_confirm = id
		_asked_at = Time.get_ticks_msec()
		_fill()
		return
	_confirm = ""
	if Kit.buy(_career, id):
		bought.emit(id)
	_fill()


func _fill() -> void:
	for c in _list.get_children():
		c.queue_free()
	buy_btns.clear()
	var kit := int(_career.get("kit", 0))
	UI.label(_list, "$%s to spend" % UI.money(Kit.balance(_career)), 22, UI.GOOD)
	UI.wrap(UI.label(_list, "Everything you've earned in your career, less what you've bought here. Spending it never lowers your career total or your place on the leaderboard, and what you buy is yours for good.%s" % (" " + _note if _note != "" else ""), 14, UI.MUTED))
	for e in Kit.LIST:
		_add(e, kit)
	UI.wrap(UI.label(_list, "Today's shift is played on a standard desk, so its board stays fair: only the second monitor helps there. Your courses still add to your career pay, but not to your score on the board.", 14, UI.MUTED))


func _add(e: Dictionary, kit: int) -> void:
	var owned := Kit.has(kit, e.id)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(UI.ROW, 8, 12, UI.GOOD.darkened(0.3) if owned else Color(0, 0, 0, 0)))
	_list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	UI.wrap(UI.label(v, e.name, 18, UI.GOOD if owned else UI.TEXT))
	UI.wrap(UI.label(v, about(e), 14, UI.MUTED))
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(104, 48)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if owned:
		b.text = "Yours"
	elif _confirm == e.id:
		b.text = "Buy it?\n$%s" % UI.money(e.price)
		b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL, 6, 8, UI.ACCENT))
	else:
		b.text = "$%s" % UI.money(e.price)
	b.disabled = not Kit.can_buy(_career, e.id)
	if owned:
		b.add_theme_color_override("font_disabled_color", UI.GOOD)
	b.pressed.connect(func() -> void:
		if _confirm != e.id or Time.get_ticks_msec() - _asked_at > 400:
			press(e.id))
	row.add_child(b)
	buy_btns[e.id] = b


## What it does. A course lists its ticket kinds, so the list can't drift from what it covers.
static func about(e: Dictionary) -> String:
	if not e.has("kinds"):
		return e.about
	var names: Array = e.kinds.map(func(k: String) -> String: return UI.GUIDE_TOPICS[k])
	return "%d%% more pay on %s and %s, and the senior's first hint on each step is free." % [
		roundi(Kit.COURSE_PAY * 100), ", ".join(names.slice(0, -1)), names[-1]]


## While it's open the screen underneath mustn't hear its keys (Enter would start a shift).
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	if event.pressed and not event.echo and event.physical_keycode in [KEY_ESCAPE, KEY_K]:
		visible = false
	get_viewport().set_input_as_handled()
