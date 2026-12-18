extends Node
## Scripted autopilot for the daily promo clip (~27s Short). Launch with:
##   godot --write-movie out.avi --fixed-fps 30 -- --demo
## Renders portrait (720x1280). The clip is about TODAY's feature: the shift starts at once with
## first_kind set to the new/changed ticket, and the autopilot plays it at a watchable pace while
## the voiceover (tools/clip_script.json) explains it. Keep END_AT about 27s.

const END_AT := 27.5
const READ_TIME := 2.4      # seconds "reading" a ticket before answering
const RESULT_TIME := 1.8    # seconds showing the explanation
const WRONG_AT := 99.0      # one deliberate wrong call after the feature (off since Day 21)
const SEED := 1
const MENU_AT := 22.5       # Day 21: back to the title screen to show the new rank (not in the timeline since Day 22)
const QUICK := true         # Day 22: two tickets in one clip, so skip the extras and keep the pauses short
const ACH_LIST_AT := 19.6   # Day 27: open the Achievements list after the unlock banners
const NET_PACE := 0.6       # Day 26: the Network Map fix runs quicker, so the clip reaches the new Verify step

var main: Node
var desk: Node
var _t := 0.0
var _i := 0
var _timeline: Array = []
var _auto := false
var _step_t := 0.0
var _wrong_done := false
var _typing: Array = []     # commands still to type into a network ticket's terminal
var _typed := ""
var _plan: Array = []       # Day 9: Toolbox > Accounts moves still to make, each [callable, pause]
var _day41 := false        # Day 41 clip: the Client Wiki before each restore, and a quick hold
var _senior := false        # Day 17 clip: ask the senior for every hint on the first ticket (off since Day 18)


func start(m: Node) -> void:
	main = m
	desk = m.desk
	# Portrait render: keep the UI at 1:1, and keep it clear of the clip's text overlays
	# (title at the top, footer lower down; see tools/clip_filter.py).
	# `-- --demo --landscape` previews the desktop layout instead (not used for the clip).
	if not "--landscape" in OS.get_cmdline_user_args():
		get_window().content_scale_size = Vector2i(720, 1280)
		var pad: MarginContainer = m.get_node("Pad")
		pad.add_theme_constant_override("margin_top", 230)
		pad.add_theme_constant_override("margin_bottom", 170)
	main._news_corner.visible = false
	main.title._me = "DemoTech"
	main.title.show_leaderboard([
		{"username": "TierOneTom", "coins": 48210}, {"username": "PatchTuesdayQueen", "coins": 39870},
		{"username": "DNSdetective", "coins": 21540, "rank": 3}, {"username": "DemoTech", "coins": 8730, "rank": 2},
	])
	# An Analyst I career (Day 21's +5% pay), one ticket short of 100 for Day 27's "Century".
	var Ach := preload("res://scripts/achievements.gd")
	main.career = {"coins": 8420, "shifts": 6, "solved": 99, "best": 2900, "rank": 1,
		"ach": Ach.bit("first") | Ach.bit("promoted") | Ach.bit("round") | Ach.bit("solo"), "kinds": 0b10111011, "kit": 0}
	main._ach_banner.offset_top = 290.0  # below the clip's title overlay and the top bar
	main._ach_panel.offset_top = 240.0
	main._ach_panel.offset_bottom = -180.0

	_timeline = [
		# Day 41: the file comes back from hold. A caller can't ask for another team's file: check the
		# Client Wiki and hold. The data's owner asks in the PSA: ask if it went on purpose, put it back.
		[0.0, _start_restore_back_shift],
		[1.0, func() -> void:
			_auto = true
			_step_t = 0.4],
		[END_AT, func() -> void: get_tree().quit()],
	]


## Day 40: a shift that opens on an emptied spreadsheet on the file server.
func _start_restore_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket
	desk.calls_on = false
	desk.gen_demo = {"restore_case": "wiped", "restore_dept": "Finance", "restore_day": 1, "restore_fails": 0, "restore_mode": "replace"}
	desk.first_kind = "restore"
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	desk.start(SEED)
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


## Day 41: a shift that opens on a file the caller can't ask for; held, it comes back almost at once.
func _start_restore_back_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket
	desk.calls_on = false
	desk.gen_demo = {"restore_case": "denied", "restore_dept": "Finance", "restore_day": 0, "restore_fails": 1, "restore_wrong": false, "restore_read": false}
	desk.first_kind = "restore"
	desk.follow_scale = 100.0
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	_day41 = true
	desk.start(SEED)
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


## Day 40: ask what the outcome depends on, then compare FS01 now with each backup, newest first, until the
## right one, restore it the way the caller asked, and close it. A hold restores nothing.
func _plan_restore(t: Dictionary) -> void:
	var bu: Node = desk._backup
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.bk.goal
	_plan = []
	if _day41:  # Day 41: who's asking? The Client Wiki first, then hold, or carry on below
		_plan.append([desk.show_tab.bind("wiki"), 2.2])
		if goal.hold:
			_plan.append([desk.answer.bind(1), 3.2])
			return
	if not goal.hold:
		_plan.append([desk.show_tab.bind("msgs"), 0.5])
		for i in t.chat.asks.size():
			if t.chat.asks[i].need or i == 0:
				_plan.append([msgs.ask.bind(i), preload("res://scripts/messages.gd").REPLY_DELAY + 1.3])
	_plan.append_array([[desk.show_tab.bind("backup"), 0.1], [_scroll_to.bind(bu), 2.0]])
	for i in t.bk.points.size():
		if not t.bk.points[i].ok:
			continue
		_plan.append([bu.show_point.bind(i), 0.1 if t.bk.points[i].at == goal.point else 2.1])
		if goal.hold and i >= 2:
			break
		if t.bk.points[i].at == goal.point:
			_plan.append_array([
				[bu.pick.bind(goal.file), 0.1],
				[func() -> void: _scroll_to(bu.files_head if bu.files_head else bu), 2.4],
				[bu.restore.bind(goal.mode), 0.1],
				[_scroll_to_end, 2.2],
			])
			break
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 9.0])


## Day 39: a shift with the new kit, opening on a verified caller's lockout.
func _start_kit_shift() -> void:
	main.shop.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket
	desk.calls_on = false
	desk.gen_demo = {"lockout_again": false, "lockout_genuine": true, "lockout_exec": false}
	desk.first_kind = "lockout"
	main.start_shift()
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760
	var t: Dictionary = desk.current
	var acc: Node = desk._accounts
	var goal: Dictionary = t.acct.goal
	t.demo_planned = true
	_plan = [
		[_ask_senior, 2.6],                                   # the first hint is free
		[desk.show_tab.bind("accounts"), 0.1],
		[_scroll_to.bind(acc), 2.6],                          # the ticket's notes stay above the user list
		[acc.select.bind(goal.sam), 0.1],
		[_scroll_to.bind(acc._profile), 2.6],                 # the mobile on file against the callback number
		[acc.unlock, 1.1]]
	if goal.reset:
		_plan.append([acc.reset_password, 1.1])
	if goal.must_change:
		_plan.append([acc.set_must_change.bind(true), 1.1])
	_plan.append([desk.answer.bind(0), RESULT_TIME + 9.0])
	_auto = true
	_step_t = 1.6


const REVIEW_AT := 16.4     # Day 38: the shift review


func _light_up(b: Button) -> void:
	b.add_theme_stylebox_override("normal", main.UI.box(main.UI.ROW_SEL, 6, 8, main.UI.ACCENT))


## Day 38: practise lockouts. The first go is closed with nothing done; then it's dealt again and worked properly.
func _start_practice() -> void:
	desk.gen_demo = {"lockout_again": false, "lockout_genuine": true, "lockout_exec": false}
	main.start_practice("lockout")
	var t: Dictionary = desk.current
	t.demo_planned = true
	_plan = [[desk.answer.bind(0), 2.6]]
	_auto = true
	_step_t = 1.2


## Day 38: a shift report's review, with two made-up results: one went wrong, two right.
func _show_review() -> void:
	_auto = false
	desk.gen_demo.clear()
	desk.gen.demo.clear()
	desk.history.clear()
	for x in [["share", false, "Wrong", 0], ["phish", true, "Right", 150], ["printer", true, "Right", 170]]:
		var t: Dictionary = desk.gen.make(x[0])
		t.id = 1001 + desk.history.size()
		t.paid = x[3]
		desk._log(t, x[1], x[2])
	desk.leave_practice()
	main.practice.visible = false
	main.review.open(desk.history)
	main.move_child(main.review, -1)


## Day 37: a shift that opens on a verified caller who lost their only phone, a company one, and has the new one.
func _start_phone_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket
	desk.calls_on = false
	desk.gen_demo = {"phone_genuine": true, "phone_two": false, "phone_corp": true, "phone_new": true}
	desk.first_kind = "phone"
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	desk.start(SEED)
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


## Day 37: check the desk phone, ask which phone and about the new one, then wipe the lost phone, sign
## them out everywhere, remove its Authenticator, issue a Temporary Access Pass, and close it as Done.
func _plan_phone(t: Dictionary) -> void:
	var acc: Node = desk._accounts
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.acct.goal
	var wait: float = preload("res://scripts/messages.gd").REPLY_DELAY + 1.4
	_plan = [
		[desk.show_tab.bind("accounts"), 0.1],
		[_scroll_to.bind(acc), 0.6],
		[acc.select.bind(goal.sam), 0.1],
		[_scroll_to.bind(acc._profile), 2.2],
		[desk.show_tab.bind("msgs"), 0.5],
		[msgs.ask.bind(0), wait + 0.6],
		[msgs.ask.bind(1), wait],
		[desk.show_tab.bind("accounts"), 0.1],
		[func() -> void: _scroll_to(acc.mdm_head if acc.mdm_head else acc), 1.6],
		[acc.device_action.bind(goal.lost, goal.act), 1.6],
		[acc.revoke_sessions, 1.2],
		[func() -> void: _scroll_to(acc.auth_head if acc.auth_head else acc), 0.6],
	]
	for id in goal.remove:
		_plan.append([acc.remove_method.bind(id), 1.2])
	if goal.tap:
		_plan.append([acc.issue_tap, 1.8])
	_plan.append([desk.answer.bind(0), RESULT_TIME + 6.0])


## Day 36: a shift that opens on a verified caller locked out again by their phone on the Wi-Fi.
func _start_lockout_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket
	desk.calls_on = false
	desk.gen_demo = {"lockout_again": true, "lockout_genuine": true, "lockout_exec": false, "lockout_src": "wifi"}
	desk.first_kind = "lockout"
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	desk.start(SEED)
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


## Day 36: verify the caller, read the Lockouts (NPS01: their phone on the Wi-Fi), ask what they use, tell
## them to rejoin the Wi-Fi with the new password, then unlock (no reset) and close it as Done.
func _plan_lockout(t: Dictionary) -> void:
	var acc: Node = desk._accounts
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.acct.goal
	var tell := 0
	for i in t.chat.asks.size():
		if t.chat.asks[i].need:
			tell = i
	_plan = [
		[desk.show_tab.bind("accounts"), 0.1],
		[_scroll_to.bind(acc), 0.8],
		[acc.select.bind(goal.sam), 0.1],
		[_scroll_to.bind(acc._profile), 1.8],
		[func() -> void: _scroll_to(acc.lock_head if acc.lock_head else acc), 4.4],
		[desk.show_tab.bind("msgs"), 0.6],
		[msgs.ask.bind(1), _messages_wait() - 0.6],
		[msgs.ask.bind(tell), _messages_wait()],
		[desk.show_tab.bind("accounts"), 0.1],
		[_scroll_to.bind(acc._profile), 0.6],
		[acc.unlock, 1.6],
		[desk.answer.bind(0), RESULT_TIME + 6.0],
	]


const GUIDE_TITLE_AT := 19.0  # Day 35: back to the title screen and its Field guide button
var _guide_stop := false      # Day 35: stop at the first result to show off its Field guide link


## Day 35: a shift that opens on a reported phishing email (worked in the Mail Console).
func _start_guide_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about one ticket's result
	desk.calls_on = false
	desk.first_kind = "phish"
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	_guide_stop = true
	desk.start(SEED)
	desk.elapsed = 150.0
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


## Day 35: the result is up: light up its Field guide link (it opens /guide.html at this ticket's section).
func _pulse_guide() -> void:
	var b: Button = desk._guide_btn
	b.visible = true  # web only in the game; the clip renders on desktop
	b.flat = false
	desk._scroll_to_feedback()
	b.add_theme_stylebox_override("normal", main.UI.box(main.UI.ROW_SEL, 6, 8, main.UI.ACCENT))
	b.pivot_offset = b.size / 2.0
	var tw := create_tween().set_loops(6)
	tw.tween_property(b, "modulate", Color(1.5, 1.5, 1.5), 0.45)
	tw.tween_property(b, "modulate", Color.WHITE, 0.45)


## Day 35: the title screen, logged in, with the Field guide button above How to play.
func _show_guide_title() -> void:
	_auto = false
	desk.running = false
	_show_menu()
	var g: Button = main.title.guide_btn
	g.visible = true  # web only in the game; the clip renders on desktop
	g.flat = false
	g.add_theme_stylebox_override("normal", main.UI.box(main.UI.ROW_SEL, 6, 8, main.UI.ACCENT))
	await get_tree().process_frame
	var sc := g.get_parent()
	while sc and not sc is ScrollContainer:
		sc = sc.get_parent()
	if sc:
		(sc as ScrollContainer).ensure_control_visible(g)


## Day 34: a second mailbox request arrives, approved by someone who can't approve it.
func _queue_mailbox() -> void:
	desk.gen.demo["mbx_who"] = "lead"
	desk.gen.demo["mbx_need"] = "behalf"
	var t: Dictionary = desk.gen.make("mailbox")
	t.id = desk._next_id
	desk._next_id += 1
	desk._queue(t)


## Day 34: a caller wants into their team's shared mailbox. Approved by the data's owner; they reply
## as the team, so Full Access plus Send As (Send on Behalf would show their name).
func _start_shift() -> void:
	main.title.visible = false
	main.summary.visible = false
	desk.spawn_scale = 0.01  # no other arrivals: the clip is about the mailbox ticket
	desk.calls_on = false
	desk.gen_demo = {"mbx_who": "owner", "mbx_need": "send_as"}
	desk.first_kind = "mailbox"
	desk.pay_mult = preload("res://scripts/career.gd").pay_mult(int(main.career.rank))
	desk.start(SEED)
	desk.elapsed = 150.0  # late morning
	desk.solved = 3
	desk.correct = 3
	desk.cash = 760


const BOARD := [  # Day 33: made-up techs on today's board for the clip
	{"username": "TierOneTom", "score": 3480, "correct": 13, "worked": 14},
	{"username": "PatchTuesdayQueen", "score": 3210, "correct": 12, "worked": 13},
	{"username": "DNSdetective", "score": 2650, "correct": 11, "worked": 13},
	{"username": "TicketNinja", "score": 2410, "correct": 10, "worked": 12},
]


## Day 33: the title screen, logged in, with today's board and the new Today's shift button.
func _show_title() -> void:
	main.summary.visible = false
	desk.visible = false
	main.title.visible = true
	main.title.show_logged_in("DemoTech", main.career)
	main.title.show_daily({"day": main.perth_day(), "count": 37, "rows": BOARD}, main.day_label(main.perth_day()))


## Day 33: press Today's shift: everyone gets the same tickets today. It opens on a lockout.
func _start_daily() -> void:
	main.career.solved = 60  # Day 33: no career achievement (Century) on the shift report
	desk.spawn_scale = 0.01  # no other arrivals: the clip plays one ticket, then jumps to 5pm
	desk.calls_on = false
	desk.first_kind = "lockout"
	main.start_shift(true)


## Day 33: skip to 5pm: the shift report puts the go on today's board (made up: the demo has no server).
func _end_daily() -> void:
	_auto = false
	desk.elapsed = desk.SHIFT_SECONDS - 0.5
	desk.solved += 11
	desk.correct += 10
	desk.cash += 2500
	desk._process(1.0)
	main._ach_queue.clear()  # no banners over the report: the clip is about the board
	main._ach_banner.visible = false
	main._ach_banner_t = 0.0
	main._daily_text.visible = true
	main._daily_text.text = "Today's shift: $%s before rank and course bonuses, #3 of 38 on today's board" % main.UI.money(_base())
	main._daily_text.add_theme_color_override("font_color", main.UI.GOOD)
	main._daily_text.add_theme_font_size_override("font_size", 19)


func _base() -> int:
	return int(round(desk.cash / desk.pay_mult))


## Day 33: back to the menu, and DemoTech is third on today's board.
func _menu_with_board() -> void:
	var rows: Array = BOARD.duplicate()
	rows[2] = {"username": "DemoTech", "score": clampi(_base(), 2660, 3200), "correct": desk.correct, "worked": desk.solved}
	rows.insert(3, BOARD[2])
	_show_menu()
	main.title.show_daily({"day": main.perth_day(), "count": 38, "rows": rows,
		"me": {"score": rows[2].score, "place": 3}}, main.day_label(main.perth_day()))


## Day 31: another missing-email ticket arrives in the queue, with its case forced.
func _queue_missing(case: String) -> void:
	desk.gen.demo["missing_case"] = case
	var t: Dictionary = desk.gen.make("missing")
	t.id = desk._next_id
	desk._next_id += 1
	desk._queue(t)


## Day 30: a colleague of the outage's caller rings about it (home: working from home today).
func _ring_metoo(home: bool) -> void:
	desk.gen.demo["metoo_home"] = home
	var p: Dictionary = desk.queue[0]
	var t: Dictionary = desk.gen.me_too(p, p.id)
	t.id = desk._next_id
	desk._next_id += 1
	desk.ring(t)


## Day 30: link the open caller to the outage, or (home) talk them through their own router.
func _pick_link(link: bool) -> void:
	var opts: Array = desk.current.options
	desk.answer(opts.find(desk.current.link) if link else desk.current.answer)


## Day 29: the phone rings with a new ticket of this kind.
func _ring(kind: String) -> void:
	var t: Dictionary = desk.gen.make(kind)
	t.id = desk._next_id
	desk._next_id += 1
	desk.ring(t)


## Day 21: leave the shift report for the title screen, with the new rank and what's next.
func _show_menu() -> void:
	main.summary.visible = false
	desk.visible = false
	main.title.visible = true
	main.title.show_logged_in("DemoTech", main.career)


func _process(delta: float) -> void:
	_t += delta
	while _i < _timeline.size() and _t >= _timeline[_i][0]:
		(_timeline[_i][1] as Callable).call()
		_i += 1
	if _guide_stop and _auto and desk._answered and desk._feedback.visible:  # Day 35
		_guide_stop = false
		_auto = false
		_pulse_guide()

	if not _auto:
		return
	if not desk.running:
		_auto = false
		return
	_step_t -= delta
	if _step_t > 0.0:
		return
	if desk.current.is_empty() or desk._answered:
		var same_ticket: bool = not desk.current.is_empty() and desk.current.get("step_no", 1) > 1 and desk.queue.has(desk.current)
		desk.next_ticket()
		_typing.clear()
		_plan.clear()
		_step_t = 1.0 if same_ticket else READ_TIME  # Day 26: the next step of the same ticket needs no re-reading
	elif desk.current.has("term") and desk.current.get("term_live", true) and desk.current.get("demo_typed", 0) != desk.current.get("step_no", 1):
		desk.current.demo_typed = desk.current.get("step_no", 1)  # Day 4: investigate in the command prompt
		_typing = {"dns": ["ping 1.1.1.1", "nslookup google.com"], "wan": ["ping 1.1.1.1"]}.get(desk.current.term.fault, ["ipconfig"])  # Day 26: the test that shows it
		if desk.current.get("step_no", 1) > 1:  # Day 6: the verify step: prove the fix from the PC
			_typing = ["ipconfig /renew", "ping 1.1.1.1"] if desk.current.term.fault == "renew" else ["nslookup google.com", "ping 1.1.1.1"]
			if desk.current.get("follow", false):  # Day 24: the link is back: out past the router
				_typing = ["ping 1.1.1.1", "tracert 1.1.1.1"]
		_typed = ""
		_step_t = 0.3
	elif not _typing.is_empty():
		# Type the next command a character at a time, then run it and pause to read the output.
		var cmd: String = _typing[0]
		if _typed.length() < cmd.length():
			_typed = cmd.left(_typed.length() + 1)
			desk._term_input.text = _typed
			_step_t = 0.07
		else:
			desk.run_command(cmd)
			_typing.pop_front()
			_typed = ""
			_step_t = 1.6
	elif not _plan.is_empty():
		var move: Array = _plan.pop_front()
		(move[0] as Callable).call()
		_step_t = move[1]
	elif desk.current.has("acct") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		_plan_accounts(desk.current)
		if _senior:  # Day 17: three hints first, each shown on the ticket
			_senior = false
			var asks: Array = []
			for i in desk.current.get("hints", []).size():
				asks.append([_ask_senior, 2.7])
			_plan = asks + _plan
		_step_t = 0.2
	elif desk.current.has("rc") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		_plan_remote(desk.current)
		_step_t = 0.2
	elif desk.current.has("bench") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		_plan_bench(desk.current)
		_step_t = 0.2
	elif desk.current.has("bk") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		_plan_restore(desk.current)
		_step_t = 0.2
	elif desk.current.has("mail") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		_plan_mail(desk.current)
		_step_t = 0.2
	elif desk.current.has("net") and not desk.current.get("demo_planned", false):
		desk.current.demo_planned = true
		if desk.current.net.get("mode", "") == "office":
			_plan_office(desk.current)
		else:
			_plan_net(desk.current)
		_step_t = 0.2
	else:
		var pick: int = desk.current.answer
		if not _wrong_done and _t >= WRONG_AT:
			_wrong_done = true
			pick = (pick + 1) % desk.current.options.size()
		desk.answer(pick)
		_step_t = RESULT_TIME


## Day 9: open the Toolbox, find the caller in Accounts, then fix it there or refuse / hold.
func _plan_accounts(t: Dictionary) -> void:
	var acc: Node = desk._accounts
	var goal: Dictionary = t.acct.goal
	_plan = []
	if QUICK and goal.hold and t.get("wiki", false):  # Day 22: the wiki shows nobody who counts approved it: hold
		var w: Node = desk._wiki
		_plan.append_array([
			[desk.show_tab.bind("wiki"), 0.1],
			[func() -> void: _scroll_to(w.owners_head if w.owners_head else w), 3.2],
			[desk.answer.bind(1), RESULT_TIME + 1.4],
		])
		return
	if t.acct.get("leaver", false):  # Day 25: offboard a leaver
		_plan_leaver(t)
		return
	if t.acct.get("mailbox", false):  # Day 34: shared mailbox access
		_plan_mailbox(t)
		return
	if t.acct.get("phone", false) and not goal.hold:  # Day 37: lost phone
		_plan_phone(t)
		return
	if t.acct.get("lockout", false) and t.has("chat") and not goal.hold:  # Day 36: locked out again
		_plan_lockout(t)
		return
	if t.has("chat"):  # Day 19: ask the caller what the ticket leaves out, and wait for the reply
		var msgs: Node = desk._msgs
		_plan.append_array([
			[desk.show_tab.bind("msgs"), 1.2],
			[msgs.ask.bind(0), _messages_wait()],
		])
	if t.get("wiki", false):  # Day 18: who owns this data? The Client Wiki's data owners table
		var wiki: Node = desk._wiki
		_plan.append_array([
			[desk.show_tab.bind("wiki"), 0.1],
			[func() -> void: _scroll_to(wiki.owners_head if wiki.owners_head else wiki), 2.2 if QUICK else 4.0],
		])
	_plan.append_array([
		[desk.show_tab.bind("accounts"), 0.1],
		[_scroll_to.bind(acc), 1.0 if QUICK else 1.4],
		[acc.select.bind(goal.sam), 0.1],
		[_scroll_to.bind(acc._profile), 1.6 if QUICK else (2.4 if t.get("wiki", false) else 4.2)],  # "check their mobile on file"
	])
	if t.acct.get("security", false):  # Day 15: read the sign-in log, then contain it
		_plan.append([func() -> void: _scroll_to(acc.sec_log if acc.sec_log else acc), 3.2])
	if t.acct.get("bitlocker", false):  # Day 16: match the key ID on their screen, show it, read it out
		_plan.append([func() -> void: _scroll_to(acc.dev_head if acc.dev_head else acc), 3.4])
		if not goal.hold:
			_plan.append([acc.show_key.bind(goal.key), 1.8])
			_plan.append([acc.read_key.bind(goal.key), 2.2])
	if not goal.hold:
		if goal.unlock:
			_plan.append([acc.unlock, 0.9])
		if goal.reset:
			_plan.append([acc.reset_password, 0.9])
		if goal.must_change:
			_plan.append([acc.set_must_change.bind(true), 1.0])
		for g in goal.add:
			_plan.append([_scroll_to.bind(acc._groups), 0.8])
			_plan.append([acc.set_group.bind(g, true), 1.2])
		if goal.get("free", "") != "":  # Day 11: no spare licence: free the leaver's first
			_plan.append([_scroll_to.bind(acc._lic_head), 2.2])
			_plan.append([acc.select.bind(goal.free), 0.1])
			_plan.append([_scroll_to.bind(acc._profile), 2.6])
			_plan.append([acc.remove_licence, 1.2])
			_plan.append([acc.select.bind(goal.sam), 0.1])
			_plan.append([_scroll_to.bind(acc._profile), 1.2])
		if goal.get("revoke", false):
			_plan.append([acc.revoke_sessions, 1.2])
		for id in goal.get("remove", []):
			_plan.append([func() -> void: _scroll_to(acc.sec_log if acc.sec_log else acc), 0.6])
			_plan.append([acc.remove_method.bind(id), 1.2])
		for id in goal.get("drop", []):
			_plan.append([func() -> void: _scroll_to(acc.sec_log if acc.sec_log else acc), 0.6])
			_plan.append([acc.delete_rule.bind(id), 1.4])
		if goal.has("licence"):
			_plan.append([acc.assign_licence.bind(goal.licence), 1.2])
			_plan.append([_scroll_to.bind(acc._lic_head), 1.6])
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 1.0])


## Day 25: a leaver: ask who gets the mailbox and about an automatic reply, then block, sign out,
## convert to shared, give Full Access, turn on the reply, remove the licence, and close it as Done.
func _plan_leaver(t: Dictionary) -> void:
	var acc: Node = desk._accounts
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.acct.goal
	var wait: float = preload("res://scripts/messages.gd").REPLY_DELAY + 1.3
	_plan = [
		[desk.show_tab.bind("msgs"), 0.8],
		[msgs.ask.bind(0), wait],
		[msgs.ask.bind(1), wait],
		[desk.show_tab.bind("accounts"), 0.1],
		[acc.select.bind(goal.sam), 0.1],
		[func() -> void: _scroll_to(acc.off_head if acc.off_head else acc), 1.4],
		[acc.block_signin.bind(true), 1.0],
		[acc.revoke_sessions, 1.1],
		[func() -> void: _scroll_to(acc.mbx_head if acc.mbx_head else acc), 0.6],
		[acc.convert_shared, 1.1],
		[acc.set_access.bind(goal.delegate, true), 1.1],
		[acc.set_reply.bind(true), 1.3],
		[acc.remove_licence, 1.2],
		[desk.answer.bind(0), RESULT_TIME + 1.4],
	]


## Day 34: ask what they'll do in the mailbox, check the approver on the Client Wiki, then open the shared
## mailbox in Accounts, tick the caller's Full Access and the send right they need, and close it as Done.
func _plan_mailbox(t: Dictionary) -> void:
	var acc: Node = desk._accounts
	var msgs: Node = desk._msgs
	var wiki: Node = desk._wiki
	var goal: Dictionary = t.acct.goal
	_plan = [
		[desk.show_tab.bind("msgs"), 0.8],
		[msgs.ask.bind(0), _messages_wait() + 0.6],
		[desk.show_tab.bind("wiki"), 0.1],
		[func() -> void: _scroll_to(wiki.owners_head if wiki.owners_head else wiki), 2.4],
		[desk.show_tab.bind("accounts"), 0.1],
		[acc.select.bind(goal.mbx), 0.1],
		[_scroll_to.bind(acc._profile), 2.0],
		[func() -> void: _scroll_to(acc.perm_rows.get(goal.sam, acc)), 1.4],
		[acc.set_perm.bind(goal.sam, "full", true), 1.0],
	]
	if goal.need != "read":
		_plan.append([acc.set_perm.bind(goal.sam, goal.need, true), 1.4])
	_plan.append([desk.answer.bind(0), RESULT_TIME + 2.0])


## Day 10: Remote Control: connect to the caller's PC, read the hardware ID and the processor,
## install the matching driver from the vendor page, see it working, then close it as Done.
func _plan_remote(t: Dictionary) -> void:
	if t.rc.has("disk"):
		_plan_disk(t)
		return
	var rem: Node = desk._remote
	var goal: Dictionary = t.rc.goal
	_plan = [
		[desk.show_tab.bind("remote"), 1.6],               # the PC list: pick the caller's, not the namesake's
		[rem.connect_to.bind(goal.pc), 1.2],
		[rem.show_props, 0.1],
		[_scroll_to_end, 3.0],                            # Code 28, hardware ID PID_...
		[rem.open_app.bind("settings"), 0.1],
		[_scroll_to_end, 2.2],                            # x64 or ARM-based
		[rem.open_app.bind("browser"), 0.1],
		[func() -> void: _scroll_to(rem.pkg_buttons.get("%s|%s" % [goal.model, goal.arch], rem)), 2.4],
	]
	if not goal.hold:
		_plan.append([rem.install.bind("%s|%s" % [goal.model, goal.arch]), 1.4])
		_plan.append([_scroll_to_end, 1.0])
		_plan.append([rem.open_app.bind("devmgr"), 0.1])
		_plan.append([_scroll_to_end, 1.6])
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 1.0])


## Day 28: a full disk: connect, read Storage, ask whether Downloads can go, then remove it with
## Windows' own temporary files (never the Recycle Bin unasked) and close it as Done.
func _plan_disk(t: Dictionary) -> void:
	var rem: Node = desk._remote
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.rc.goal
	_plan = [
		[desk.show_tab.bind("remote"), 1.0],
		[rem.connect_to.bind(goal.pc), 3.2],                 # C: nearly full, Temporary files below
		[desk.show_tab.bind("msgs"), 0.6],
		[msgs.ask.bind(0), _messages_wait() - 0.6],          # "Is it OK if I clear out your Downloads folder?"
		[desk.show_tab.bind("remote"), 0.2],
		[func() -> void: _scroll_to(rem.temp_head if rem.temp_head else rem), 0.9],
	]
	for id in (["downloads", "tmp", "wu"] if goal.case == "downloads" else ["tmp", "wu", "do"]):
		_plan.append([rem.tick.bind(id), 0.6])
	_plan.append_array([
		[rem.remove_files, 0.2],
		[func() -> void: _scroll_to(rem), 2.8],              # plenty free now
		[desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 4.0],
	])


## Day 20: Imaging Bench: read the wiki's laptop standard, pick the laptop that's fit to go out, run
## its diagnostics, fix its Autopilot group tag, assign it to the user, reset it, and close it as Done.
func _plan_bench(t: Dictionary) -> void:
	var bn: Node = desk._bench
	var wiki: Node = desk._wiki
	var goal: Dictionary = t.bench.goal
	_plan = [
		[desk.show_tab.bind("wiki"), 0.1],
		[func() -> void: _scroll_to(wiki.laptop_head if wiki.laptop_head else wiki), 3.0],  # Finance staff need 32 GB
		[desk.show_tab.bind("bench"), 0.1],
		[_scroll_to.bind(bn), 1.8],                       # the bench: four laptops
	]
	if goal.hold:
		_plan.append([desk.answer.bind(1), RESULT_TIME + 1.0])
		return
	_plan.append_array([
		[bn.select.bind(goal.asset), 0.1],
		[func() -> void: _scroll_to(bn.detail if bn.detail else bn), 2.4],  # Pro, 32 GB... tagged as a shared PC
		[bn.diagnose, 0.1],
		[func() -> void: _scroll_to(bn.actions if bn.actions else bn), 1.4],
		[bn.set_tag.bind(goal.tag), 1.4],
		[bn.assign.bind(goal.user), 1.2],
		[bn.reset, 0.1],
		[_scroll_to_end, 2.0],                            # joined, enrolled, greets the user
		[desk.answer.bind(0), RESULT_TIME + 1.0],
	])


## Day 12: Mail Console: find the reported email in the message trace, read its headers, then
## delete every copy and block what fits (or release / hold), and close it as Done.
func _plan_mail(t: Dictionary) -> void:
	var mc: Node = desk._mail
	var goal: Dictionary = t.mail.goal
	if goal.kind == "where":
		_plan_missing(t)
		return
	_plan = [
		[desk.show_tab.bind("mail"), 1.8],                # the message trace: which one did they mean?
		[mc.select.bind(goal.id), 0.1],
		[func() -> void: _scroll_to(mc.headers), 4.4],    # auth passes... but the link is a fake sign-in page
	]
	if goal.kind == "phish":
		_plan.append([mc.act.bind("purge"), 1.6])
	if goal.release:
		_plan.append([mc.act.bind("release"), 1.6])
	for k in ["addr", "domain", "url"]:
		if goal.blocks[k][0] == 1:
			_plan.append([mc.act.bind(k), 1.0])
	_plan.append([_scroll_to_end, 1.4])
	_plan.append([desk.answer.bind(1 if goal.kind == "hold" else 0), RESULT_TIME + 1.0])


## Day 31: a missing email: find it in the trace and read its status, release it if it's quarantined,
## tell the caller what happened on the Messages tab, then Done (they have it) or Hold (the sender's fix).
func _plan_missing(t: Dictionary) -> void:
	var mc: Node = desk._mail
	var msgs: Node = desk._msgs
	var goal: Dictionary = t.mail.goal
	_plan = [[desk.show_tab.bind("mail"), 1.0]]
	if goal.id > 0:
		_plan.append_array([[mc.select.bind(goal.id), 0.1], [func() -> void: _scroll_to(mc.headers), 2.6]])
	if goal.release:
		_plan.append([mc.act.bind("release"), 1.2])
	_plan.append([desk.show_tab.bind("msgs"), 0.6])
	for i in t.chat.asks.size():
		if t.chat.asks[i].need:
			_plan.append([msgs.ask.bind(i), _messages_wait() - 1.0])
	_plan.append([desk.show_tab.bind("ticket"), 0.2])
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + (4.0 if t.get("follow", false) else 0.8)])  # Day 32: the resend is the clip's last ticket


## Day 13: Network Map: the print server can't reach the printer, FW01's leases show it got a new
## address, so point the queue's port at it, check it prints, reserve the address and close it as Done.
func _plan_net(t: Dictionary) -> void:
	var nm: Node = desk._net
	var goal: Dictionary = t.net.goal
	_plan = [[desk.show_tab.bind("net"), 1.2]]               # the map: PRINT01 has a problem
	if t.get("follow", false):  # Day 23: back from hold: the technician's report under Recent changes
		_plan[0][1] = 2.4
	if goal.fault == "fuser":  # Day 23: straight to the printer's panel: E-542 that survives a power cycle
		_plan.append_array([[nm.select.bind(goal.mfp), 0.1], [func() -> void: _scroll_to(nm.focus), 0.4],
			[nm.read_panel.bind(goal.mfp), 1.8], [nm.act.bind("service", goal.mfp), 0.1], [_scroll_to_end, 1.4],
			[desk.answer.bind(1), RESULT_TIME]])
		return
	_plan.append_array([
		[nm.select.bind("PRINT01"), 0.1],
		[func() -> void: _scroll_to(nm.focus), 1.0],
		[nm.ping.bind(goal.mfp), 0.1],
		[_scroll_to_end, 1.8],                               # Offline, ping times out
	])
	match goal.fault:
		"ip" when t.get("follow", false):  # Day 23: reserve its new lease, re-point the queue, test page
			_plan.append_array([
				[nm.select.bind("FW01"), 0.1],
				[func() -> void: _scroll_to(nm.focus), 2.4],  # leased today 10:xx: the new board's DHCP address
				[nm.act.bind("reserve", goal.mfp), 1.2],
				[nm.select.bind("PRINT01"), 0.1],
				[func() -> void: _scroll_to(nm.focus), 0.5],
				[func() -> void: nm._port_edit[goal.mfp].text = goal.new_ip, 0.8],
				[nm.act.bind("port", goal.mfp, goal.new_ip), 0.1],
				[func() -> void: _scroll_to(nm.focus), 0.8],
				[nm.test_page.bind(goal.mfp), 0.1],
				[_scroll_to_end, 1.4],                       # the caller: the test page came out
			])
		"ip":
			_plan.append_array([
				[nm.select.bind("FW01"), 0.1],
				[func() -> void: _scroll_to(nm.focus), 2.6],  # leased today 07:xx: a new address
				[nm.select.bind("PRINT01"), 0.1],
				[func() -> void: _scroll_to(nm.focus), 0.6],
				[func() -> void: nm._port_edit[goal.mfp].text = goal.new_ip, 0.9],
				[nm.act.bind("port", goal.mfp, goal.new_ip), 0.1],
				[func() -> void: _scroll_to(nm.focus), 1.0],
				[nm.ping.bind(goal.mfp), 0.1],
				[_scroll_to_end, 1.4],                       # Ready, replies
				[nm.select.bind("FW01"), 0.1],
				[func() -> void: _scroll_to(nm.focus), 0.8],
				[nm.act.bind("reserve", goal.mfp), 1.4],
			])
		"job", "paused":
			_plan.append([nm.act.bind("cancel" if goal.fault == "job" else "resume", goal.mfp), 1.6])
		_:
			_plan.append([nm.select.bind(goal.mfp), 0.1])
			_plan.append([nm.read_panel.bind(goal.mfp), 1.8])
			var fix: String = {"cable": "cable", "toner_spare": "spare", "toner_order": "order", "fuser": "service"}[goal.fault]
			_plan.append([nm.act.bind(fix, goal.mfp), 0.1])
			_plan.append([_scroll_to_end, 1.6])
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 1.0])


## Day 14: the fix step of "The internet is down!" on the Network Map: check DC01's forwarders, find
## why in FW01's rules and log, make the fix there (or on DC01, the modem or with the ISP), close it.
func _plan_office(t: Dictionary) -> void:
	var nm: Node = desk._net
	var goal: Dictionary = t.net.goal
	if t.get("follow", false):
		_plan_isp_back(t)
		return
	var key: String = "%s%d" % [goal.fault, goal.sub]
	var dev: String = {"dns0": "DC01", "dns1": "FW01", "wan0": "ISP", "wan1": "MODEM", "dhcp0": "DC01", "dhcp1": "DC01"}[key]
	_plan = [[desk.show_tab.bind("net"), 1.4]]                # the map: DC01 has a warning
	if key == "dns1":
		_plan.append_array([[nm.select.bind("DC01"), 0.1], [func() -> void: _scroll_to(nm.focus), 1.8]])  # forwarders time out
	_plan.append_array([[nm.select.bind(dev), 0.1], [func() -> void: _scroll_to(nm.focus), 1.2]])
	if key == "dns1":
		_plan.append([_scroll_to_end, 2.2])                    # the log: DENY by yesterday's rule
	var fix: Array = {"dns0": ["set_fwd"], "dns1": ["allow_dns"], "wan0": ["isp_fault"], "wan1": ["modem_check"],
		"dhcp0": ["start_dhcp", "recovery"], "dhcp1": ["authorize"]}[key]
	if key == "wan0" and t.net.backup:
		fix.append("failover")
	for f in fix:
		_plan.append([nm.act.bind(f, dev), 0.1])
		_plan.append([_scroll_to_end if key != "dns1" else func() -> void: _scroll_to(nm.focus), 1.6])
	_plan.append([desk.answer.bind(1 if goal.hold else 0), RESULT_TIME + 1.0])
	for move in _plan:
		move[1] *= NET_PACE


## Day 24: back from hold after an ISP outage: the ISP says it's fixed, but the modem's internet light
## is off; power-cycle it, see WAN1 come back on FW01, fail back from the 4G/5G backup, close it.
func _plan_isp_back(t: Dictionary) -> void:
	var nm: Node = desk._net
	var n: Dictionary = t.net
	_plan = [[desk.show_tab.bind("net"), 1.3],
		[nm.select.bind("ISP"), 0.1], [func() -> void: _scroll_to(nm.focus), 2.2],      # RESOLVED: power-cycle if still off
		[nm.select.bind("MODEM"), 0.1], [func() -> void: _scroll_to(nm.focus), 0.4],
		[nm.read_modem, 1.6]]                                                            # internet OFF
	if n.back != "restored":
		_plan.append_array([[nm.act.bind("modem_cycle", "MODEM"), 0.1], [_scroll_to_end, 1.9]])
	if n.back == "still":
		_plan.append_array([[nm.select.bind("ISP"), 0.1], [nm.act.bind("isp_still", "ISP"), 0.1], [_scroll_to_end, 1.6]])
	elif n.backup:
		_plan.append_array([[nm.select.bind("FW01"), 0.1], [func() -> void: _scroll_to(nm.focus), 1.3],  # WAN1 up, WAN2 active
			[nm.act.bind("failback", "FW01"), 0.1], [_scroll_to_end, 1.5]])
	_plan.append([desk.answer.bind(1 if n.goal.hold else 0), RESULT_TIME + 1.0])


## Day 19: seconds to watch a question on the Messages tab: the caller's typing, then time to read the reply.
func _messages_wait() -> float:
	return preload("res://scripts/messages.gd").REPLY_DELAY + 2.4


## Day 17: reveal the next hint and scroll the ticket so the senior's notes are on screen.
func _ask_senior() -> void:
	desk.ask_senior()
	await get_tree().process_frame
	await get_tree().process_frame
	var sc: ScrollContainer = desk._dscroll
	sc.scroll_vertical = int(desk._senior_box.get_global_rect().end.y - sc.get_global_rect().end.y + sc.scroll_vertical + 12.0)


func _scroll_to_end() -> void:
	var sc: ScrollContainer = desk._tool_scroll
	sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)


func _scroll_to(c: Control) -> void:
	var sc: ScrollContainer = desk._tool_scroll
	sc.scroll_vertical = int(c.get_global_rect().position.y - sc.get_global_rect().position.y + sc.scroll_vertical - 12.0)
