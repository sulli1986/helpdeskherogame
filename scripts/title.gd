extends Control
## Title screen: log in / register / guest, career stats, start shift, leaderboard.

signal start_requested
signal daily_requested         # Day 33: today's shift (the same tickets for everyone today)
signal practice_requested      # Day 38: pick a ticket type to practise (practice.gd)
signal guest_requested(daily: bool)
signal logout_requested
signal achievements_requested
signal shop_requested          # Day 39: kit and training

const UI := preload("res://scripts/ui.gd")
const Career := preload("res://scripts/career.gd")
const Achievements := preload("res://scripts/achievements.gd")
const Kit := preload("res://scripts/kit.gd")

var _api: Node
var _login_box: VBoxContainer
var _career_box: VBoxContainer
var _welcome: Label
var _career: Label
var _user: LineEdit
var _pass: LineEdit
var _status: Label
var _board: Label
var _daily_head: Label         # Day 33: "Today's shift · 11 Dec"
var _daily_board: Label
var _daily_status: Label       # under the button: how it works, or this player's go today
var _daily_btn: Button
var _daily_me := {}
var _scroll: ScrollContainer
var _lb: PanelContainer
var _layout: BoxContainer
var _ach_btn: Button
var _shop_btn: Button
var guide_btn: Button      # Day 35: the Field guide (/guide.html), web only
var _me := ""


func bind(api: Node) -> void:
	_api = api
	api.auth_failed.connect(func(msg: String) -> void: _status.text = msg)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Scrolls when the screen is too short for it (a phone on its side); centred otherwise.
	var scroll := ScrollContainer.new()
	_scroll = scroll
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
	guest.pressed.connect(func() -> void: guest_requested.emit(false))
	var guest_daily := _button(_login_box, "Today's shift as a guest (not on the board)")
	guest_daily.flat = true
	guest_daily.pressed.connect(func() -> void: guest_requested.emit(true))
	var guest_practice := _button(_login_box, "Practise a ticket: no clock, no pressure")
	guest_practice.flat = true
	guest_practice.pressed.connect(func() -> void: practice_requested.emit())

	var guest_shop := _button(_login_box, "Kit and training: what your pay can buy")
	guest_shop.flat = true
	guest_shop.pressed.connect(func() -> void: shop_requested.emit())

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
	_daily_btn = _button(_career_box, "Today's shift  (D)")
	_daily_btn.custom_minimum_size = Vector2(0, 40)
	_daily_btn.add_theme_font_size_override("font_size", 18)
	_daily_btn.pressed.connect(func() -> void: daily_requested.emit())
	_daily_status = UI.wrap(UI.label(_career_box, "", 13, UI.MUTED))
	_daily_status.custom_minimum_size = Vector2(340, 0)
	_show_daily_status()
	var prac := _button(_career_box, "Practise a ticket  (P)")
	prac.custom_minimum_size = Vector2(0, 40)
	prac.pressed.connect(func() -> void: practice_requested.emit())
	_shop_btn = _button(_career_box, "Kit and training  (K)")
	_shop_btn.custom_minimum_size = Vector2(0, 40)
	_shop_btn.pressed.connect(func() -> void: shop_requested.emit())
	_ach_btn = _button(_career_box, "Achievements")
	_ach_btn.pressed.connect(func() -> void: achievements_requested.emit())
	var out := _button(_career_box, "Log out")
	out.flat = true
	out.pressed.connect(func() -> void: logout_requested.emit())

	_status = UI.wrap(UI.label(box, "", 14, Color(1, 0.7, 0.6)))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	guide_btn = _button(box, "Field guide: the real IT behind every ticket  ›")
	guide_btn.flat = true
	guide_btn.add_theme_color_override("font_color", UI.ACCENT)
	guide_btn.add_theme_font_size_override("font_size", 14)
	guide_btn.pressed.connect(func() -> void: UI.open_guide())
	guide_btn.visible = OS.has_feature("web")  # it opens the site's /guide.html in a new tab
	var how := UI.wrap(UI.label(box, "How to play: open a ticket, read the evidence, pick the fix (tap it, or keys 1-4). When the phone rings, answer it (P) before it goes to voicemail; a missed call means ringing them back on the Messages tab before you can close it. Tools open in their own tabs beside the ticket: fix lockouts, access requests and MFA attacks on the Accounts tab, driver problems on the Remote Control tab, reported emails on the Mail Console tab, printers and internet outages on the Network Map tab, new laptops on the Imaging Bench tab, and lost or damaged files on the Backups tab (T), then press Done (or Fixed) on the Ticket tab. Internet down? Test it in the caller's command prompt before you name the fault, and prove the fix the same way. Colleagues who ring about it too: ask where they are (Messages), link the ones in the office to the outage, and they close when you fix it. The Messages tab (C) is where you ask the caller for details the ticket leaves out. The Client Wiki tab (W) has each client's notes, like who can approve access to their files. Today's shift (D) gives everyone the same tickets in the same order: your first go each day goes on today's board when you finish it. New to a ticket type, or got one wrong? Practise it (P): no clock, no pay, free hints, and you can try the same one again. The shift report's review shows every ticket you closed and why it was right or wrong. Earn achievements as you go (see them from the title screen or the shift report). Every shift ends with a promotion review: work enough tickets, then have a good shift to climb from Trainee to Service Delivery Manager, with a pay rise each rank. Spend what you earn on kit and training (K here, or the button on the shift report): a second monitor keeps the ticket on screen beside every tool, a headset gives you longer to answer calls, and courses pay more on their tickets (on Today's shift, only the monitor helps). Stuck? Ask a Senior (H) for a hint, at a quarter of the pay each. Right answers pay more the faster you are. Wrong calls and SLA breaches cost reputation. M toggles sound.", 13, UI.MUTED))
	how.custom_minimum_size = Vector2(340, 0)

	# Leaderboard
	var lb := PanelContainer.new()
	_lb = lb
	lb.custom_minimum_size = Vector2(280, 0)
	lb.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 12, 22))
	_layout.add_child(lb)
	var lbv := VBoxContainer.new()
	lb.add_child(lbv)
	UI.label(lbv, "Top techs (career $)", 18, UI.TEXT)
	_board = UI.label(lbv, "Loading...", 15, UI.MUTED)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	lbv.add_child(gap)
	_daily_head = UI.label(lbv, "Today's shift", 18, UI.ACCENT)
	_daily_board = UI.label(lbv, "Loading...", 15, UI.MUTED)

	var flip := func() -> void:
		var vp := get_viewport_rect().size
		_layout.vertical = vp.y > vp.x
	resized.connect(flip)
	get_viewport().size_changed.connect(flip)
	flip.call()


func show_logged_out() -> void:
	_me = ""
	_daily_me = {}
	_show_daily_status()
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
	_shop_btn.text = "Kit and training: $%s to spend  (K)" % UI.money(Kit.balance(career))
	_shop_btn.add_theme_color_override("font_color", UI.GOOD if Kit.any_affordable(career) else UI.TEXT)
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


## Day 33: today's board (top 10 on pay before rank bonus) and, when logged in, this player's go.
func show_daily(data: Dictionary, label: String) -> void:
	_daily_head.text = "Today's shift  ·  %s" % label
	var rows: Array = data.get("rows", []) if data.get("rows") is Array else []
	_daily_me = data.get("me", {}) if data.get("me") is Dictionary else {}
	if rows.is_empty():
		_daily_board.text = "No one's finished it yet today."
	else:
		var lines := PackedStringArray()
		for i in rows.size():
			var r: Dictionary = rows[i]
			var name := str(r.get("username", "?"))
			lines.append("%d. %s  $%s  ·  %d/%d right%s" % [i + 1, name, UI.money(int(r.get("score", 0))), int(r.get("correct", 0)),
				int(r.get("worked", 0)), "  (you)" if _me != "" and name.to_lower() == _me.to_lower() else ""])
		var n := int(data.get("count", rows.size()))
		if n > rows.size():
			lines.append("%d techs today" % n)
		if _daily_me.has("place") and int(_daily_me.get("place", 0)) > rows.size():
			lines.append("You: #%d  $%s" % [int(_daily_me.place), UI.money(int(_daily_me.get("score", 0)))])
		_daily_board.text = "\n".join(lines)
	_show_daily_status()


## Portrait screens stack the boards under the card: scroll down to today's board.
func scroll_to_board() -> void:
	_scroll.ensure_control_visible(_daily_board)


func _show_daily_status() -> void:
	if _daily_status == null:
		return
	if _daily_me.is_empty():
		_daily_status.text = "The same tickets for everyone today, in the same order. Your first go each day goes on today's board when you finish it, ranked on pay before rank and course bonuses."
	elif _daily_me.get("unfinished", false):
		_daily_status.text = "Your first go today wasn't finished, so you're not on today's board. Play it for practice: new tickets with the next daily update."
	else:
		_daily_status.text = "Your go today: $%s, #%d. Play it again for practice: only your first go counts. New tickets with the next daily update." % [
			UI.money(int(_daily_me.get("score", 0))), int(_daily_me.get("place", 0))]


func _unhandled_input(event: InputEvent) -> void:
	if not (visible and event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_P and not (_user.has_focus() or _pass.has_focus()):
		practice_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_K and not (_user.has_focus() or _pass.has_focus()):
		shop_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if not _career_box.visible:  # logged out: D is today's shift as a guest (unless typing a name or password)
		if event.physical_keycode == KEY_D and not (_user.has_focus() or _pass.has_focus()) and _api.token == "":  # not while a saved login is resuming
			guest_requested.emit(true)
			get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER:
		start_requested.emit()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_D:
		daily_requested.emit()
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
