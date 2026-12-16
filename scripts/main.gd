extends Control
## Entry point. Builds the UI in code so each daily change stays a small, readable diff.
## Screens: title (login + leaderboard) -> desk (a shift) -> summary.

const UI := preload("res://scripts/ui.gd")
const Api := preload("res://scripts/api.gd")
const Desk := preload("res://scripts/desk.gd")
const Title := preload("res://scripts/title.gd")
const Career := preload("res://scripts/career.gd")
const Achievements := preload("res://scripts/achievements.gd")

const Practice := preload("res://scripts/practice.gd")
const ShiftLog := preload("res://scripts/shift_log.gd")
const Kit := preload("res://scripts/kit.gd")
const Shop := preload("res://scripts/shop.gd")

const CASH_SAVE_DELAY := 2.0  # save shortly after earning, batching quick tickets

var api: Node
var title: Control
var desk: Control
var news: PanelContainer
var sfx: Node
var summary: PanelContainer
var _summary_text: Label
var _report_scroll: ScrollContainer
var _promo_text: Label
var _daily_text: Label            # Day 33: today's shift, on the shift report (place on today's board)
var _daily_wait := false          # a finished go at today's shift is being posted
var _daily_go := ""               # this go at today's shift: "first", "replay", or "unknown" (the start didn't reach the server)
var build_day := 0                # this build's day number (the top CHANGELOG heading): today's tickets depend on it
var _news_corner: MarginContainer
var _ach_banner: PanelContainer   # "Achievement unlocked" slides in at the top, one at a time
var _ach_banner_label: Label
var _ach_queue: Array = []        # unlocked entries still to show
var _ach_banner_t := 0.0
var _ach_shift: Array = []        # names unlocked this shift, for the shift report
var _ach_panel: PanelContainer    # the full list (title screen and shift report)
var _ach_list: VBoxContainer
var practice: PanelContainer      # Day 38: pick a ticket type to practise
var review: PanelContainer        # Day 38: every ticket of the last shift, and why it was right or wrong
var _review_btn: Button
var shop: PanelContainer          # Day 39: kit and training, bought with career pay
var _shop_btn: Button
var _practice_from_report := false  # practice started from the shift report: go back to it afterwards

# Career (persisted). coins = career cash; that's what the leaderboard ranks.
# rank = index into Career.RANKS (Day 21), earned at the end-of-shift promotion review.
# ach / kinds (Day 27) = bitmasks of achievements earned and ticket kinds closed right (achievements.gd).
# kit (Day 39) = bitmask of kit and courses bought (kit.gd works out what's left to spend).
var career := {"coins": 0, "shifts": 0, "solved": 0, "best": 0, "rank": 0, "ach": 0, "kinds": 0, "kit": 0}
var playtime := 0.0
var _logged_in := false
var _save_seq := 0  # bumps on every save; newest copy (server vs browser) wins on load
var _cash_save_timer := -1.0
var _unload_timer := 0.0
var _board_timer := 0.0
var _demo := false


func _ready() -> void:
	_demo = "--demo" in OS.get_cmdline_user_args()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	build_day = _read_build_day()

	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	api = Api.new()
	api.name = "Api"
	add_child(api)

	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	add_child(pad)

	title = Title.new()
	title.name = "Title"
	pad.add_child(title)
	title.bind(api)
	title.start_requested.connect(start_shift)
	title.daily_requested.connect(start_shift.bind(true))
	title.guest_requested.connect(func(daily: bool) -> void:
		_logged_in = false
		start_shift(daily))
	title.achievements_requested.connect(show_achievements)
	title.practice_requested.connect(show_practice)
	title.shop_requested.connect(show_shop)
	title.logout_requested.connect(func() -> void:
		api.logout()
		_logged_in = false
		for k in career.keys():  # the next person at this screen starts as a fresh guest
			career[k] = 0
		playtime = 0.0
		_save_seq = 0
		_cash_save_timer = -1.0
		title.show_logged_out())

	add_child(preload("res://scripts/touch_scroll.gd").new())  # drag-to-scroll anywhere on phones

	sfx = preload("res://scripts/sfx.gd").new()
	sfx.name = "Sfx"
	add_child(sfx)

	desk = Desk.new()
	desk.name = "Desk"
	desk.sfx = sfx
	desk.visible = false
	pad.add_child(desk)
	desk.shift_ended.connect(_on_shift_ended)
	desk.cash_earned.connect(_on_cash_earned)
	desk.ticket_closed.connect(func(info: Dictionary) -> void: _unlocked(Achievements.on_ticket(career, info)))

	_build_summary()
	_build_achievements()
	review = ShiftLog.new()
	add_child(review)
	review.practise.connect(start_practice)
	shop = Shop.new()
	add_child(shop)
	shop.bought.connect(_on_bought)
	practice = Practice.new()
	add_child(practice)
	practice.picked.connect(start_practice)
	desk.practice_left.connect(_on_practice_left)
	desk.practice_closed.connect(func(kind: String, ok: bool) -> void: track("practice_ticket", {"kind": kind, "ok": ok}))

	# What's new button (bottom-left) + panel
	_news_corner = MarginContainer.new()
	_news_corner.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_news_corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_news_corner.add_theme_constant_override("margin_left", 16)
	_news_corner.add_theme_constant_override("margin_bottom", 12)
	add_child(_news_corner)
	news = preload("res://scripts/whats_new.gd").new()
	news.name = "WhatsNew"
	add_child(news)
	news.setup(_news_corner)

	api.logged_in.connect(_on_logged_in)
	api.leaderboard_received.connect(title.show_leaderboard)
	api.daily_received.connect(_on_daily)
	api.daily_started.connect(func(first: bool) -> void:
		if _daily_go != "unknown" or not desk.running:
			return
		_daily_go = "first" if first else "replay"
		if not first:
			desk.show_toast("Practice go: only your first go today counts", UI.ACCENT))
	api.daily_failed.connect(func(msg: String) -> void:
		if _daily_wait:
			_daily_wait = false
			_daily_text.text = "Today's shift: not on the board (%s)" % msg)

	if not _demo:  # the demo sets its own fixed portrait scale
		get_window().size_changed.connect(_fit_ui_scale)
		_fit_ui_scale()

	if _demo:
		var d := preload("res://scripts/demo.gd").new()
		add_child(d)
		d.start(self)
		return
	_request_boards()
	api.try_resume()
	_follow_practice_link()


## Phones get a phone-sized canvas; otherwise the 1280x720 desktop layout is shrunk to a
## third of the screen and too small to read or tap. Portrait: 480 wide. Landscape on a short
## screen (a phone on its side, under ~600 CSS px tall): 480 tall.
func _fit_ui_scale() -> void:
	var w := get_window()
	var portrait := w.size.y > w.size.x
	var css_h: float = w.size.y / maxf(DisplayServer.screen_get_scale(), 1.0)
	if portrait:
		w.content_scale_size = Vector2i(480, 854)
	elif css_h < 600.0:
		w.content_scale_size = Vector2i(roundi(480.0 * w.size.x / w.size.y), 480)
	else:
		w.content_scale_size = Vector2i(1280, 720)


func _process(delta: float) -> void:
	_tick_banner(delta)
	if desk.running and desk.practice == "":
		playtime += delta
	if title.visible:
		_board_timer += delta
		if _board_timer >= 15.0:
			_board_timer = 0.0
			_request_boards()
	if not _logged_in:
		return
	if _cash_save_timer >= 0.0:
		_cash_save_timer -= delta
		if _cash_save_timer < 0.0:
			save_game()
	# Keep the latest state ready for the browser to send if the tab closes or reloads.
	_unload_timer += delta
	if _unload_timer >= 1.0:
		_unload_timer = 0.0
		var snap := _save_payload()
		api.cache_local(snap)
		api.set_unload_save(snap)


## daily: Day 33's today's shift (the same tickets for everyone today, with its own board).
func start_shift(daily := false) -> void:
	title.visible = false
	summary.visible = false
	_ach_panel.visible = false
	practice.visible = false
	review.visible = false
	shop.visible = false
	desk.practice = ""
	_ach_shift.clear()
	_news_corner.visible = false  # it sat over the ticket on phones; V still opens What's new
	desk.pay_mult = Career.pay_mult(int(career.rank))
	desk.kit = int(career.get("kit", 0))
	desk.daily = perth_day() if daily else -1
	desk.daily_build = build_day
	_daily_go = ""
	if daily and _logged_in:
		_daily_go = "unknown"
		api.start_daily(desk.daily, build_day)
	elif daily:
		_daily_go = "guest"  # started logged out: never posts, even if a resume logs in meanwhile
	desk.start()
	track("shift_start", {"mode": "member" if _logged_in else "guest", "daily": daily})


# ------------------------------------------------------------------ kit and training (Day 39)
func show_shop() -> void:
	shop.open(career, "" if _logged_in or _demo else "You're a guest: log in to keep what you earn and buy.")
	move_child(shop, -1)


func _on_bought(id: String) -> void:
	_sfx("promo")
	track("kit_bought", {"id": id})
	_unlocked(Achievements.on_login(career))  # "Fully equipped", once it's all bought
	if _logged_in:
		save_game()
		title.show_logged_in(api.username, career)
	_update_shop_btn()


func _update_shop_btn() -> void:
	_shop_btn.text = "Kit and training  ($%s to spend)" % UI.money(Kit.balance(career))
	_shop_btn.add_theme_color_override("font_color", UI.GOOD if Kit.any_affordable(career) else UI.TEXT)


# ------------------------------------------------------------------ practice (Day 38)
func show_practice() -> void:
	var wrong := {}
	for e in desk.history:
		if not e.ok:
			wrong[e.kind] = true
	practice.open(int(career.kinds), wrong)
	move_child(practice, -1)


## Practise one kind of ticket, or "any": no clock, and nothing counts towards the career.
func start_practice(kind: String) -> void:
	_practice_from_report = summary.visible
	title.visible = false
	summary.visible = false
	_ach_panel.visible = false
	practice.visible = false
	review.visible = false
	shop.visible = false
	_news_corner.visible = false
	desk.daily = -1
	desk.practice = kind
	desk.kit = int(career.get("kit", 0))
	desk.start()
	track("practice_start", {"kind": kind})


func _on_practice_left() -> void:
	desk.visible = false
	_news_corner.visible = not _demo
	if _practice_from_report:
		summary.visible = true
		return
	title.visible = true
	_request_boards()
	show_practice()


## The Field guide links to /play.html#practise=<kind>: go straight into that practice.
func _follow_practice_link() -> void:
	if not OS.has_feature("web"):
		return
	var kind: Variant = JavaScriptBridge.eval("(function(){var m=/^#practise=([a-z]+)$/.exec(location.hash);if(!m)return '';"
		+ "history.replaceState(null,'',location.pathname+location.search);return m[1];})()", true)
	if kind is String and Practice.WHERE.has(kind):
		start_practice(kind)


# ------------------------------------------------------------------ today's shift (Day 33)
## Today's number in Perth (UTC+8, no daylight saving), the same day number the server uses.
static func perth_day() -> int:
	return int(floor((Time.get_unix_time_from_system() + 8 * 3600) / 86400.0))


## "11 Dec" for a Perth day number.
static func day_label(day: int) -> String:
	var d := Time.get_date_dict_from_unix_time(day * 86400)
	return "%d %s" % [d.day, ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(d.month) - 1]]


## The day number in the top CHANGELOG heading ("## Day 33 — ..."), 0 if there isn't one.
static func _read_build_day() -> int:
	var f := FileAccess.open("res://CHANGELOG.md", FileAccess.READ)
	while f and not f.eof_reached():
		var l := f.get_line()
		if l.begins_with("## Day "):
			return l.substr(7).get_slice(" ", 0).to_int()
	return 0


func _request_boards() -> void:
	api.request_leaderboard()
	api.request_daily(perth_day(), build_day)


## Today's board arrived (on the title screen, or after posting a finished go).
func _on_daily(data: Dictionary) -> void:
	title.show_daily(data, day_label(int(data.get("day", perth_day()))))
	if not _daily_wait or not data.has("kept"):  # only the answer to the finished go, not a board refresh
		return
	_daily_wait = false
	var me: Dictionary = data.get("me", {}) if data.get("me") is Dictionary else {}
	if me.get("unfinished", false):
		_daily_text.text = "Not on today's board: your first go today didn't finish, and only the first go counts. New tickets with the next daily update"
		return
	if me.is_empty():
		_daily_text.text = "Practice go: not on today's board"
		return
	var place := "#%d of %d on today's board" % [int(me.get("place", 0)), maxi(int(data.get("count", 0)), int(me.get("place", 0)))]
	if data.get("kept", false):
		_daily_text.text = "Today's shift: $%s before rank and course bonuses, %s" % [UI.money(int(me.score)), place]
		_daily_text.add_theme_color_override("font_color", UI.GOOD)
		track("daily_posted", {"place": int(me.get("place", 0))})
	else:
		_daily_text.text = "Practice go. Your first go today is on the board: $%s, %s" % [UI.money(int(me.score)), place]


func _post_daily(stats: Dictionary) -> void:
	_daily_text.visible = true
	_daily_text.add_theme_color_override("font_color", UI.ACCENT)
	if not _logged_in or _daily_go == "guest":
		_daily_text.text = "Today's shift: $%s before rank and course bonuses. Log in before your next go to get on today's board" % UI.money(int(stats.base))
		return
	_daily_text.text = "Today's shift: $%s before rank and course bonuses. Putting it on today's board..." % UI.money(int(stats.base))
	_daily_wait = true
	api.post_daily({"day": int(stats.daily), "v": build_day, "go": _daily_go, "score": int(stats.base),
		"correct": int(stats.correct), "worked": int(stats.solved), "rep": int(stats.rep)})


func _on_cash_earned(amount: int, resolved: bool) -> void:
	career.coins += amount
	career.solved += int(resolved)  # a multi-step ticket pays per step but counts once
	if _logged_in:
		_cash_save_timer = CASH_SAVE_DELAY


func _on_shift_ended(stats: Dictionary) -> void:
	career.shifts += 1
	# Wrong answers also count as tickets worked (correct ones were counted as they paid out).
	career.solved += int(stats.solved) - int(stats.correct)
	career.best = maxi(int(career.best), int(stats.cash))
	var review := Career.review(int(career.rank), int(career.solved), stats)
	career.rank = review.rank
	_promo_text.text = review.text
	_promo_text.add_theme_color_override("font_color", UI.GOOD if review.promoted else UI.MUTED)
	_promo_text.add_theme_font_size_override("font_size", 20 if review.promoted else 15)
	if review.promoted:
		_sfx("promo")
		track("promoted", {"rank": career.rank})
	_unlocked(Achievements.on_shift(career, stats))
	if _logged_in:
		save_game()
	var acc := 0 if int(stats.solved) == 0 else int(round(100.0 * stats.correct / stats.solved))
	var stars := 1 + int(acc >= 60) + int(acc >= 80) + int(stats.breaches <= 2) + int(stats.cash >= 3000)
	var hints := int(stats.get("hints", 0))
	var back := int(stats.get("returned", 0))
	var calls := int(stats.get("calls", 0))
	var missed := int(stats.get("missed", 0))
	var linked := int(stats.get("linked", 0))
	_summary_text.text = "%s\n\nEarned: $%s\nTickets: %d worked, %d right (%d%%)\nSLA breaches: %d\nReputation: %d/100%s%s%s%s\n\n%s%s\n\nCareer: $%s%s" % [
		stats.reason, UI.money(stats.cash), stats.solved, stats.correct, acc, stats.breaches, stats.rep,
		"\nAsked a senior: %d hint%s" % [hints, "" if hints == 1 else "s"] if hints > 0 else "",
		"\nBack from hold: %d ticket%s" % [back, "" if back == 1 else "s"] if back > 0 else "",
		"\nPhone: %d of %d call%s answered" % [calls - missed, calls, "" if calls == 1 else "s"] if calls > 0 else "",
		"\nLinked to an outage: %d ticket%s" % [linked, "" if linked == 1 else "s"] if linked > 0 else "",
		"★".repeat(stars) + "☆".repeat(5 - stars),
		"\nNew achievement%s: %s" % ["" if _ach_shift.size() == 1 else "s", ", ".join(_ach_shift)] if not _ach_shift.is_empty() else "",
		UI.money(career.coins),
		"" if _logged_in or _demo else "\n(Guest: log in to save your career)"]
	var wrong: int = desk.history.filter(func(e: Dictionary) -> bool: return not e.ok).size()
	_review_btn.visible = not desk.history.is_empty()
	_review_btn.text = "Review your tickets%s" % ("  (%d went wrong)" % wrong if wrong > 0 else "")
	_update_shop_btn()
	_daily_text.visible = false
	if int(stats.get("daily", -1)) >= 0 and not _demo:
		_post_daily(stats)
	summary.visible = true
	_news_corner.visible = not _demo
	track("shift_end", {"cash": stats.cash, "accuracy": acc})


func _on_logged_in(_username: String, save: Dictionary) -> void:
	_logged_in = true
	# The server may answer from a lagging replica; use the browser's copy if it's newer.
	var local: Dictionary = api.load_local()
	var server_rank: Variant = save.get("rank")  # kept: an older day build's local copy has no rank
	var newer_locally := int(local.get("seq", -1)) > int(save.get("seq", 0))
	var server_bits := [int(save.get("ach", 0)), int(save.get("kinds", 0)), int(save.get("kit", 0))]  # bitmasks, kept from both copies
	if newer_locally:
		save = local
	_save_seq = int(save.get("seq", 0))
	for k in career.keys():
		career[k] = int(save.get(k, 0))
	career["ach"] = int(career.ach) | server_bits[0] | int(local.get("ach", 0))
	career["kinds"] = int(career.kinds) | server_bits[1] | int(local.get("kinds", 0))
	career["kit"] = int(career.kit) | server_bits[2] | int(local.get("kit", 0))
	if desk.running and desk.practice != "":  # opened from a Field guide link before the saved login came back
		desk.kit = int(career.kit)
		desk._relayout()
	# Saves from before Day 21 have no rank: start at the rank their ticket count already covers.
	# A rank in either copy wins (the higher one); only when neither has one is it set from tickets.
	var ranks: Array = [save.get("rank"), server_rank].filter(func(v: Variant) -> bool: return v != null)
	career.rank = Career.clamp_rank(int(ranks.max()) if not ranks.is_empty() else Career.from_tickets(int(career.solved)))
	Achievements.on_login(career)  # saves from before Day 27: the career-wide ones they've already earned
	playtime = float(save.get("playtime", 0))
	title.show_logged_in(api.username, career)
	_request_boards()  # today's board again, now with this player's own go
	if newer_locally:
		save_game()  # push the newer copy back up
	if shop.visible:  # opened before the saved login came back
		show_shop()


func save_game() -> void:
	_save_seq += 1
	var data := _save_payload()
	api.cache_local(data)
	api.save(data)


func _save_payload() -> Dictionary:
	var d := career.duplicate()
	d["playtime"] = int(playtime)
	d["seq"] = _save_seq
	return d


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _logged_in:
		save_game()


func _sfx(id: String) -> void:
	if sfx:
		sfx.play(id)


## Analytics custom event to Umami and GA4 (no-op outside the browser or if a script is blocked).
func track(event: String, data: Dictionary = {}) -> void:
	if OS.has_feature("web"):
		var e := JSON.stringify(event)
		var d := JSON.stringify(data)
		JavaScriptBridge.eval("window.umami && umami.track(%s, %s); window.gtag && gtag('event', %s, %s)" % [e, d, e, d], true)


func _build_summary() -> void:
	summary = PanelContainer.new()
	summary.visible = false
	summary.custom_minimum_size = Vector2(420, 0)
	summary.add_theme_stylebox_override("panel", UI.box(UI.PANEL.lightened(0.05), 12, 26, UI.ACCENT))
	var centre := CenterContainer.new()  # keeps it centred as _fit_report() changes its height
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	centre.add_child(summary)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	summary.add_child(v)
	UI.label(v, "Shift report", 26, UI.ACCENT)
	# The text scrolls when the screen is too short for it, so the buttons under it are always in reach.
	_report_scroll = ScrollContainer.new()
	_report_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_report_scroll)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 12)
	_report_scroll.add_child(text)
	text.minimum_size_changed.connect(_fit_report)
	get_viewport().size_changed.connect(_fit_report)
	_summary_text = UI.wrap(UI.label(text, "", 17, UI.TEXT))
	_promo_text = UI.wrap(UI.label(text, "", 15, UI.MUTED))  # the promotion review (career.gd)
	_daily_text = UI.wrap(UI.label(text, "", 15, UI.ACCENT))
	_daily_text.visible = false
	_review_btn = Button.new()
	_review_btn.custom_minimum_size = Vector2(0, 44)
	_review_btn.add_theme_color_override("font_color", UI.ACCENT)
	_review_btn.pressed.connect(func() -> void:
		review.open(desk.history)
		move_child(review, -1))
	v.add_child(_review_btn)
	_shop_btn = Button.new()
	_shop_btn.custom_minimum_size = Vector2(0, 44)
	_shop_btn.pressed.connect(show_shop)
	v.add_child(_shop_btn)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var again := Button.new()
	again.text = "Next shift"
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again.pressed.connect(start_shift)
	row.add_child(again)
	var menu := Button.new()
	menu.text = "Menu"
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.pressed.connect(func() -> void:
		summary.visible = false
		desk.visible = false
		title.visible = true
		if _logged_in:
			title.show_logged_in(api.username, career)
		_request_boards())
	row.add_child(menu)
	var ach := Button.new()
	ach.text = "Achievements"
	ach.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ach.pressed.connect(show_achievements)
	row.add_child(ach)


## The shift report is as tall as its text, up to what fits with the title and buttons around it.
func _fit_report() -> void:
	var want: float = _report_scroll.get_child(0).get_combined_minimum_size().y
	var rest: float = summary.get_combined_minimum_size().y - _report_scroll.custom_minimum_size.y
	_report_scroll.custom_minimum_size.y = clampf(get_viewport_rect().size.y - rest - 16.0, 60.0, maxf(want, 60.0))


# ------------------------------------------------------------------ achievements (Day 27)
## Newly earned achievements: a banner each (queued), a fanfare, and a line on the shift report.
func _unlocked(entries: Array) -> void:
	for e in entries:
		_ach_queue.append(e)
		_ach_shift.append(e.name)
		track("achievement", {"id": e.id})
	if not entries.is_empty() and _logged_in:
		_cash_save_timer = CASH_SAVE_DELAY


func _tick_banner(delta: float) -> void:
	if _ach_banner_t > 0.0:
		_ach_banner_t -= delta
		_ach_banner.modulate.a = clampf(_ach_banner_t / 0.5, 0.0, 1.0)
		if _ach_banner_t <= 0.0:
			_ach_banner.visible = false
		return
	if _ach_queue.is_empty():
		return
	var e: Dictionary = _ach_queue.pop_front()
	_ach_banner_label.text = "★ Achievement unlocked: %s\n%s" % [e.name, e.about]
	_ach_banner.visible = true
	move_child(_ach_banner, -1)
	_ach_banner.modulate.a = 1.0
	_ach_banner_t = 3.2
	_sfx("promo")


func _build_achievements() -> void:
	_ach_banner = PanelContainer.new()
	_ach_banner.visible = false
	_ach_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ach_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_ach_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_ach_banner.offset_top = 60
	_ach_banner.custom_minimum_size = Vector2(400, 0)
	_ach_banner.add_theme_stylebox_override("panel", UI.box(UI.PANEL.lightened(0.08), 10, 14, UI.GOOD))
	add_child(_ach_banner)
	_ach_banner_label = UI.wrap(UI.label(_ach_banner, "", 17, UI.GOOD))
	_ach_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_ach_panel = PanelContainer.new()
	add_child(_ach_panel)
	_ach_list = UI.sheet(_ach_panel, "Achievements")


func show_achievements() -> void:
	for c in _ach_list.get_children():
		c.queue_free()
	UI.wrap(UI.label(_ach_list, "%d of %d earned.%s" % [Achievements.count(career), Achievements.LIST.size(),
		"" if _logged_in or _demo else " Playing as a guest: only logged-in players keep them."], 15, UI.MUTED))
	for line in Achievements.lines(career):
		UI.wrap(UI.label(_ach_list, line.text, 16, UI.GOOD if line.got else UI.MUTED))
	_ach_panel.visible = true
	move_child(_ach_panel, -1)
