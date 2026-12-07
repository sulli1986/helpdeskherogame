extends Control
## Title screen: log in / register / guest, career stats, start shift, leaderboard.

signal start_requested
signal guest_requested
signal logout_requested
signal achievements_requested

const UI := preload("res://scripts/ui.gd")
const Career := preload("res://scripts/career.gd")
const Achievements := preload("res://scripts/achievements.gd")

var _api: Node
var _login_box: VBoxContainer
var _career_box: VBoxContainer
var _welcome: Label
var _career: Label
var _user: LineEdit
var _pass: LineEdit
var _status: Label
var _board: Label
var _layout: BoxContainer
var _ach_btn: Button
var _me := ""


func bind(api: Node) -> void:
	_api = api
	api.auth_failed.connect(func(msg: String) -> void: _status.text = msg)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Scrolls when the screen is too short for it (a phone on its side); centred otherwise.
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_layout = BoxContainer.new()
	_layout.add_theme_constant_override("separation", 16)
	center.add_child(_layout)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(400, 0)
	card.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 12, 26))
	_layout.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	var t := UI.label(box, "HELPDESK HERO", 38, UI.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var s := UI.wrap(UI.label(box, "Run the helpdesk at an MSP. Beat the SLA, keep the clients, make the cash. A new change every day.", 14, UI.MUTED))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.custom_minimum_size = Vector2(340, 0)

	# Logged out
	_login_box = VBoxContainer.new()
	_login_box.add_theme_constant_override("separation", 8)
	box.add_child(_login_box)
	_user = LineEdit.new()
	_user.placeholder_text = "Username"
	_user.max_length = 20
	_login_box.add_child(_user)
	_pass = LineEdit.new()
	_pass.placeholder_text = "Password (8+ chars)"
	_pass.secret = true
	_pass.text_submitted.connect(func(_t: String) -> void: _do_auth(false))
	_login_box.add_child(_pass)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_login_box.add_child(row)
	_button(row, "Log in").pressed.connect(_do_auth.bind(false))
	_button(row, "Register").pressed.connect(_do_auth.bind(true))
	var guest := _button(_login_box, "Play as guest (no saving)")
	guest.flat = true
	guest.pressed.connect(func() -> void: guest_requested.emit())

	# Logged in
	_career_box = VBoxContainer.new()
	_career_box.add_theme_constant_override("separation", 8)
	_career_box.visible = false
	box.add_child(_career_box)
	_welcome = UI.label(_career_box, "", 20, UI.TEXT)
	_career = UI.wrap(UI.label(_career_box, "", 14, UI.MUTED))
	_career.custom_minimum_size = Vector2(340, 0)
	var go := _button(_career_box, "Start shift  (Enter)")
	go.custom_minimum_size = Vector2(0, 46)
	go.add_theme_font_size_override("font_size", 20)
	go.pressed.connect(func() -> void: start_requested.emit())
	_ach_btn = _button(_career_box, "Achievements")
	_ach_btn.pressed.connect(func() -> void: achievements_requested.emit())
	var out := _button(_career_box, "Log out")
	out.flat = true
	out.pressed.connect(func() -> void: logout_requested.emit())

	_status = UI.wrap(UI.label(box, "", 14, Color(1, 0.7, 0.6)))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var how := UI.wrap(UI.label(box, "How to play: open a ticket, read the evidence, pick the fix (tap it, or keys 1-4). When the phone rings, answer it (P) before it goes to voicemail; a missed call means ringing them back on the Messages tab before you can close it. Tools open in their own tabs beside the ticket: fix lockouts, access requests and MFA attacks on the Accounts tab, driver problems on the Remote Control tab, reported emails on the Mail Console tab, printers and internet outages on the Network Map tab, and new laptops on the Imaging Bench tab (T), then press Done (or Fixed) on the Ticket tab. Internet down? Test it in the caller's command prompt before you name the fault, and prove the fix the same way. Colleagues who ring about it too: ask where they are (Messages), link the ones in the office to the outage, and they close when you fix it. The Messages tab (C) is where you ask the caller for details the ticket leaves out. The Client Wiki tab (W) has each client's notes, like who can approve access to their files. Earn achievements as you go (see them from the title screen or the shift report). Every shift ends with a promotion review: work enough tickets, then have a good shift to climb from Trainee to Service Delivery Manager, with a pay rise each rank. Stuck? Ask a Senior (H) for a hint, at a quarter of the pay each. Right answers pay more the faster you are. Wrong calls and SLA breaches cost reputation. M toggles sound.", 13, UI.MUTED))
	how.custom_minimum_size = Vector2(340, 0)

	# Leaderboard
	var lb := PanelContainer.new()
	lb.custom_minimum_size = Vector2(280, 0)
	lb.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 12, 22))
	_layout.add_child(lb)
	var lbv := VBoxContainer.new()
	lb.add_child(lbv)
	UI.label(lbv, "Top techs (career $)", 18, UI.TEXT)
	_board = UI.label(lbv, "Loading...", 15, UI.MUTED)

	var flip := func() -> void:
		var vp := get_viewport_rect().size
		_layout.vertical = vp.y > vp.x
	resized.connect(flip)
	get_viewport().size_changed.connect(flip)
	flip.call()


func show_logged_out() -> void:
	_me = ""
	_login_box.visible = true
	_career_box.visible = false
	_status.text = ""


func show_logged_in(username: String, career: Dictionary) -> void:
	_me = username
	_login_box.visible = false
	_career_box.visible = true
	_status.text = ""
	_welcome.text = "Welcome back, %s" % username
	_career.text = "Career: $%s  ·  %d shifts  ·  %d tickets  ·  best shift $%s" % [
		UI.money(int(career.get("coins", 0))), int(career.get("shifts", 0)),
		int(career.get("solved", 0)), UI.money(int(career.get("best", 0)))] \
		+ "\n" + Career.progress_line(int(career.get("rank", 0)), int(career.get("solved", 0)))
	_ach_btn.text = "Achievements  (%d/%d)" % [Achievements.count(career), Achievements.LIST.size()]


func show_leaderboard(rows: Array) -> void:
	if rows.is_empty():
		_board.text = "No one yet. Be first!"
		return
	var lines := PackedStringArray()
	for i in rows.size():
		var r: Dictionary = rows[i]
		var name := str(r.get("username", "?"))
		lines.append("%d. %s  $%s%s%s" % [i + 1, name, UI.money(int(r.get("coins", 0))), "" if r.get("rank") == null else "  " + Career.short(int(r.rank)), "  (you)" if name.to_lower() == _me.to_lower() and _me != "" else ""])
	_board.text = "\n".join(lines)


func _unhandled_input(event: InputEvent) -> void:
	if visible and _career_box.visible and event is InputEventKey and event.pressed and not event.echo \
			and (event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER):
		start_requested.emit()
		get_viewport().set_input_as_handled()


func _do_auth(register: bool) -> void:
	_status.text = "Creating account..." if register else "Logging in..."
	if register:
		_api.register(_user.text.strip_edges(), _pass.text)
	else:
		_api.login(_user.text.strip_edges(), _pass.text)


func _button(parent: Node, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b
