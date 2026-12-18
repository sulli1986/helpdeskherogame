extends Control
## One helpdesk shift. Tickets queue on the left (top in portrait), the open ticket on the right.
## Answer with the option buttons or keys 1-4, Enter for the next ticket, Tab / arrows to switch.
## Toolbox: each tool is its own tab beside the Ticket tab (like a separate admin app). T switches
## between the ticket and the tool it needs (Accounts, Remote Control, Mail Console, Network Map, Imaging Bench or Backups). Tickets fixed in a tool are
## closed on the Ticket tab with "Done" / "Hold". The Client Wiki tab (W) is open on every ticket: the
## client's notes (data owners, procedures); tickets with t.wiki need something from it.
## Ask a Senior (H, or the button under the answers): each press reveals the next of the step's three
## hints (t.hints), and each one revealed takes HINT_COST off what that step pays.
## Messages tab (C): a chat with the caller on tickets with t.chat, for details the ticket leaves out.
## Questions the outcome depends on (ask.need) must have been asked when the ticket is closed.
## On hold: a ticket held for the right reason that's waiting on someone (t.fu: an approval, a purchase,
## a delivery) leaves the queue and comes back HOLD_WAIT seconds later, ready to finish (Tickets.follow_up).
## Practice (Day 38): start() with `practice` set deals one ticket at a time of that kind: no clock, pay,
## reputation, calls or career. A wrong one can be tried again (dealt again from the same random state).
## Kit (Day 39): `kit` is what the player has bought (kit.gd). With the second monitor the ticket stays on
## screen while a tool is open: beside it on wide screens, as notes pinned above it on upright ones.

signal shift_ended(stats: Dictionary)
signal cash_earned(amount: int, resolved: bool)  # resolved: the ticket is closed (not just one step)
signal practice_left  # Day 38: "Finish" on the practice bar
signal practice_closed(kind: String, ok: bool)
signal ticket_closed(info: Dictionary)  # every step done (or held): kind, ok, priority, left, follow, verified (achievements.gd)

const Tickets := preload("res://scripts/tickets.gd")
const UI := preload("res://scripts/ui.gd")
const Terminal := preload("res://scripts/terminal.gd")
const Accounts := preload("res://scripts/accounts.gd")
const Remote := preload("res://scripts/remote.gd")
const Mail := preload("res://scripts/mail.gd")
const NetMap := preload("res://scripts/netmap.gd")
const Bench := preload("res://scripts/bench.gd")
const Backup := preload("res://scripts/backup.gd")
const Wiki := preload("res://scripts/wiki.gd")
const Messages := preload("res://scripts/messages.gd")
const Kit := preload("res://scripts/kit.gd")

const SHIFT_SECONDS := 600.0           # 8:00am to 5:00pm in ten real minutes
const START_HOUR := 8.0
const END_HOUR := 17.0
const SLA := {1: 180.0, 2: 270.0, 3: 360.0, 4: 480.0}  # real seconds, for a one-step ticket
const SLA_PER_STEP := 75.0             # extra time for each later step (diagnose, fix, verify all take work)
const SPAWN_GAP := [50.0, 36.0]        # seconds between arrivals, start to end of the shift
const MAX_UNREAD := 3                  # arrivals hold off while this many tickets wait unopened
const PAY := {1: 300, 2: 200, 3: 120, 4: 80}
const REP_WRONG := 8.0
const REP_BREACH := 12.0
const REP_RIGHT := 2.0
const STEP_PAY := 0.5                  # multi-step tickets: each step pays this share of the ticket's pay
const MAX_QUEUE := 8
const HINT_COST := 0.25                # Ask a Senior: each hint revealed takes this share off the step's pay
const HOLD_WAIT := [70.0, 110.0]       # seconds a held ticket waits for its approval / purchase / delivery
# Day 29: the phone. Some problems arrive as calls: answer before it rings out (P, or the Answer
# button) and it's logged straight into the queue. Miss it and it's a voicemail: a few vague words,
# the time it rang already off the SLA, reputation lost, and it can't be closed (and the command
# prompt stays shut) until you call them back on the Messages tab.
# Share of each kind that rings for you. The caller who "is on the phone" always rings; for the
# others ("Call notes") the rest were taken and written up by a colleague.
const CALL_KINDS := {"lockout": 1.0, "bitlocker": 1.0, "network": 1.0, "mfa": 0.55, "printer": 0.55, "driver": 0.55, "disk": 0.55, "missing": 0.55, "restore": 0.55}
const RING_SECONDS := 12.0             # then it goes to voicemail
const RING_EVERY := 2.2                # seconds between rings
const REP_MISSED := 3.0
const VM_GIST := {
	"lockout": "I can't get into my account and I've got a meeting soon.",
	"mfa": "Something weird's going on with my phone and my sign-ins.",
	"bitlocker": "My laptop's stuck on a blue screen asking for some kind of key.",
	"printer": "The printer's not working.",
	"network": "Nothing's working here, I think it's the internet.",
	"driver": "My new scanner won't work.",
	"disk": "My computer keeps saying it's running out of space.",
	"restore": "Something's happened to a file on the server.",
	"missing": "I'm waiting on an important email and it still hasn't come.",
	"metoo": "I think the internet's down, nothing will load.",
}
# Day 30: one outage, many callers. While a client's internet is down (an open network ticket, in
# the queue or on hold), colleagues ring about it too (Tickets.me_too). Link the ones in the office
# to the open incident: they leave the queue and close with it, each paying LINK_PAY of a P3 when
# it's fixed (nothing if it fails or breaches). Callers at home are on their own internet.
const METOO_FIRST := [25.0, 45.0]      # seconds after the outage is logged before the first colleague rings
const METOO_GAP := [35.0, 55.0]        # then between calls
const METOO_CALLS := [1, 3]            # colleagues who ring per outage
const LINK_PAY := 0.5
const TOOL_ABOUT := {
	"accounts": "Accounts: the client's users, groups, licences and sign-in settings. Nothing on this ticket needs a change here.",
	"remote": "Remote Control: connect to one of the client's PCs and work on it. Nothing on this ticket needs it.",
	"mail": "Mail Console: the client's message trace, quarantine and block list. Nothing on this ticket needs it.",
	"net": "Network Map: the client's ISP link, firewall, servers, switch and printers. Nothing on this ticket needs it.",
	"bench": "Imaging Bench: the laptops on our bench for this client, set up with Autopilot. Nothing on this ticket needs it.",
	"backup": "Backups: the client's file server, backed up twice a day. Nothing on this ticket needs a restore.",
	"msgs": "Messages: chat with the caller. Everything they've told us is already on the Ticket tab, so there's nothing to ask on this ticket.",
}
## Commands offered as tap-to-run buttons under the prompt on touchscreens.
const TERM_CHIPS := ["ipconfig", "ping 192.168.1.1", "ping 1.1.1.1", "nslookup google.com", "tracert 1.1.1.1",
	"ipconfig /renew", "ping google.com", "nslookup google.com 8.8.8.8"]

var gen: RefCounted
var sfx: Node              # scripts/sfx.gd, set by main before _ready
var running := false
var elapsed := 0.0
var cash := 0
var rep := 100.0
var solved := 0
var correct := 0
var breaches := 0
var hints_asked := 0       # Ask a Senior: hints revealed this shift
var spawn_scale := 1.0     # demo speeds up arrivals
var clock_scale := 1.0     # demo runs the shift clock faster
var first_kind := ""       # demo forces the first ticket's type
var pay_mult := 1.0        # career rank bonus (career.gd), set by main before each shift
var kit := 0               # Day 39: what the player owns (kit.gd bitmask), set by main before each shift
var follow_scale := 1.0    # demo: held tickets come back sooner
var gen_demo := {}         # demo: cases to force in the ticket generator (Tickets.demo)
var waiting: Array = []    # on hold: [{t, left (seconds), what}], back in the queue when left runs out
var returned := 0          # held tickets that came back this shift
var queue: Array = []      # open tickets (Dictionaries), each with "age" and "row"
var current: Dictionary = {}
var _answered := false
var _next_spawn := 0.0
var _next_id := 1001
var _end_reason := ""
var ringing: Dictionary = {}  # Day 29: the call ringing now: {t (the ticket it becomes), left, ring}
var calls_answered := 0
var calls_missed := 0
var ring_scale := 1.0        # demo: how fast an unanswered call rings out
var calls_on := true         # demo: no random calls (it rings the ones it wants with ring())
var linked := 0              # Day 30: tickets linked to an open outage this shift
var metoo_scale := 1.0       # demo: colleagues ring sooner
var _call_rng := RandomNumberGenerator.new()  # its own stream, so calls don't change which tickets arrive
# Day 33: today's shift. daily = the Perth day number (main.gd sets it, -1 for an ordinary shift).
# Every new arrival is made from its own seed (the day, the build and its place in the line), so
# everyone on today's build gets the same new tickets in the same order, whether they ring, and the
# same gap before the next one, whatever they did in between (calls, holds, hints).
var daily := -1
var daily_build := 0         # the build's day number: a new day's build makes different tickets
var base_cash := 0           # this shift's pay before the rank bonus (today's board ranks on it)
var _made := 0               # new tickets made this shift (not follow-ups or colleagues' calls)
var _daily_gap := 1.0        # today's shift: the next arrival gap's random factor, drawn with the last ticket
# Day 38: practice. "" = an ordinary shift, else a ticket kind, or "any" for a random one each time.
var practice := ""
var _practice_ok := false    # the last practice ticket was closed right
var _fresh := {}             # how to deal the open practice ticket again: {kind, back (the held ticket it follows), mins, state}
var _practice_bar: PanelContainer
var _practice_label: Label
var _other_btn: Button       # after a wrong practice ticket: a different one instead of the same again
var _shift_only: Array = []  # top bar items that mean nothing in practice (pay, reputation)
# Day 38: every ticket closed this shift, for the shift review (shift_log.gd):
# {id, kind, subject, client, ok, result, pay, step, why}. Practice leaves it alone.
var history: Array = []
var _call_bar: PanelContainer
var _shift_tag: Label        # "Shift" in the top bar ("Today's shift" on Day 33's daily shift)
var _call_label: Label
var _call_btn: Button

# UI
var _layout: BoxContainer
var _queue_panel: PanelContainer
var _queue_list: VBoxContainer
var _hold_label: Label         # under the queue: tickets on hold and what they're waiting on
var _queue_head: Label
var _detail_panel: PanelContainer
var _empty: Label
var _detail: VBoxContainer
var _subject: Label
var _meta: Label
var _body: Label
var _info_title: Label
var _info: Label
var _info_scroll: ScrollContainer  # grows to fit, except terminal tickets: fixed height, follows output
var _term_row: HBoxContainer   # command prompt under the evidence box (network tickets)
var _term_prompt: Label
var _term_input: LineEdit
var _term_chips: HBoxContainer   # tap-to-run commands (one swipeable row), so phones don't need the keyboard
var _chip_scroll: ScrollContainer
var _press_at := Vector2.ZERO  # where a press on the feedback panel started (tap vs scroll)
var _touch := false            # touchscreen: show the chips and "tap" wording
var _term_hist: Array = []
var _term_hist_i := 0
var _question: Label
var _opts: VBoxContainer
var _feedback: PanelContainer
var _feedback_label: Label
var _dscroll: ScrollContainer
var _clock: Label
var _cash_label: Label
var _rep_bar: ProgressBar
var _toast: Label
var _toast_t := 0.0
var _sound_btn: Button
var _brand: Label
var _top_row: HBoxContainer
var _compact := false          # phone portrait: queue and ticket are separate screens
var _view_queue := false       # compact only: showing the queue screen rather than the ticket
var _back: Button              # compact only: "< Queue (n)" above the ticket
var _next_btn: Button          # under the result: next ticket / next step
var _guide_btn: Button         # under the result: this ticket kind's section of the Field guide (Day 35)
var _tabs: HFlowContainer      # Toolbox tabs: Ticket, Messages, Accounts, Remote Control, Mail Console... (wrap on phones)
var _tab_btns := {}            # tab name -> Button
var _tab := "ticket"           # the tab on show; each ticket remembers its own in t.tab
var _tool_scroll: ScrollContainer  # holds the tool tabs' content
var _work: BoxContainer        # the ticket and the tool: one at a time, or both with a second monitor (Day 39)
var _pin: PanelContainer       # second monitor, upright screens: the ticket's notes above the tool
var _pin_btn: Button
var _pin_scroll: ScrollContainer
var _pin_text: Label
var _pin_info: Label
var _pin_open := true
var _accounts: Node            # scripts/accounts.gd, the Accounts tab
var _remote: Node              # scripts/remote.gd, the Remote Control tab
var _mail: Node                # scripts/mail.gd, the Mail Console tab
var _net: Node                 # scripts/netmap.gd, the Network Map tab
var _bench: Node               # scripts/bench.gd, the Imaging Bench tab
var _backup: Node              # scripts/backup.gd, the Backups tab
var _wiki: Node                # scripts/wiki.gd, the Client Wiki tab (read-only, every ticket)
var _wiki_ticket := -1         # the ticket the wiki was last opened for
var _msgs: Node                # scripts/messages.gd, the Messages tab (tickets with t.chat)
var _tool_empty: Label         # a tool tab on a ticket that doesn't need it
var _senior_btn: Button        # Ask a Senior, under the answers
var _senior_box: PanelContainer
var _senior_label: Label       # the hints revealed so far on this step
var _tool_hint: Label          # the latest hint, repeated at the top of the tool tabs


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	resized.connect(_relayout)
	get_viewport().size_changed.connect(_relayout)
	_relayout()


func start(seed_value := -1) -> void:
	var r := RandomNumberGenerator.new()
	if seed_value >= 0:
		r.seed = seed_value
	else:
		r.randomize()
	if daily >= 0:
		r.seed = hash("daily-%d-v%d" % [daily, daily_build])
		_daily_gap = 1.0
	gen = Tickets.new(r)
	gen.demo = gen_demo
	_call_rng.seed = r.seed + 29
	_made = 0
	ringing = {}
	calls_answered = 0
	calls_missed = 0
	linked = 0
	for t in queue:
		t.row.queue_free()
	queue.clear()
	waiting.clear()
	returned = 0
	current = {}
	elapsed = 0.0
	cash = 0
	base_cash = 0
	rep = 100.0
	solved = 0
	correct = 0
	breaches = 0
	hints_asked = 0
	_end_reason = ""
	_next_spawn = 20.0 / spawn_scale
	running = true
	visible = true
	var practising := practice != ""
	_practice_bar.visible = practising
	_other_btn.visible = false
	for c in _shift_only:
		c.visible = not practising
	_shift_tag.text = "Practice" if practising else ("Today's shift" if daily >= 0 else "Shift")
	_shift_tag.add_theme_color_override("font_color", UI.ACCENT if daily >= 0 else UI.MUTED)
	_show_ticket({})
	_update_hold_label()
	if practising:
		_practice_label.text = "Practice: %s. No clock, no pay, and hints are free." % (
			"any ticket" if practice == "any" else UI.GUIDE_TOPICS[practice])
		_practice_new()
		return
	history.clear()
	_spawn({}, false)  # opens the first ticket straight away (never a call)
	_update_bar()


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t / 0.4, 0.0, 1.0)
	if not running or practice != "":
		return
	elapsed += delta * clock_scale
	_next_spawn -= delta
	if _next_spawn <= 0.0:
		var progress := elapsed / SHIFT_SECONDS
		var gap_roll: float = _daily_gap if daily >= 0 else gen.rng.randf_range(0.7, 1.3)
		_next_spawn = lerpf(SPAWN_GAP[0], SPAWN_GAP[1], progress) * gap_roll / spawn_scale
		var unread := queue.filter(func(q: Dictionary) -> bool: return not q.get("seen", false)).size() + int(not ringing.is_empty())
		if queue.size() < MAX_QUEUE and unread < MAX_UNREAD:
			_spawn()
		else:  # held back: try again soon rather than after a whole gap
			_next_spawn = 5.0 / spawn_scale
	if not ringing.is_empty():
		ringing.left -= delta * ring_scale
		ringing.ring -= delta
		if ringing.left <= 0.0:
			_miss_call()
		else:
			if ringing.ring <= 0.0:
				ringing.ring = RING_EVERY
				_sfx("ring")
			_update_call_bar()
	_ring_me_too(delta)
	for w in waiting.duplicate():  # on hold: back once what it waited on arrives (and there's room)
		w.left -= delta * follow_scale
		if w.left <= 0.0 and queue.size() < MAX_QUEUE:
			_return_from_hold(w)

	for t in queue.duplicate():
		if not t in queue:  # removed this frame (an outage's callers go with it)
			continue
		t.age += delta
		var left: float = t.sla - t.age
		var bar: ProgressBar = t.row.get_meta("bar")
		bar.value = clampf(left / t.sla * 100.0, 0.0, 100.0)
		bar.modulate = Color(1, 0.3, 0.3) if left < 10.0 else Color.WHITE
		if left < 10.0 and left > 0.0 and not t.get("warned", false):
			t.warned = true
			_sfx("warn")
		var secs := maxi(0, ceili(left))
		@warning_ignore("integer_division")
		(t.row.get_meta("time") as Label).text = "%d:%02d" % [secs / 60, secs % 60]
		if left <= 0.0:
			_breach(t)

	if elapsed >= SHIFT_SECONDS:
		_end("5:00pm. Shift over.")
	elif rep <= 0.0:
		_end("The client cancelled their contract.")
	_update_bar()


# ------------------------------------------------------------------ kit (Day 39)
## Owned, and allowed on this shift: today's shift is played on a standard desk so its board is fair.
func _perk(id: String) -> bool:
	return daily < 0 and Kit.has(kit, id)


func _ring_time() -> float:
	return Kit.RING_SECONDS if _perk("headset") else RING_SECONDS


func _rep_loss(points: float) -> float:
	return points * (Kit.REP_SHARE if _perk("manager") else 1.0)


## A course's extra pay on its own tickets (career pay only, like the rank bonus: never base_cash).
func _course_mult(kind: String) -> float:
	return 1.0 + (0.0 if Kit.course(kit, kind).is_empty() else Kit.COURSE_PAY)


## Hints on each step the course for this ticket covers (not on today's shift).
func _free_hints(t: Dictionary) -> int:
	return 0 if daily >= 0 or Kit.course(kit, t.kind).is_empty() else 1


## Hints used on this step that cost something.
func _paid_hints(t: Dictionary) -> int:
	return maxi(0, int(t.get("hints_used", 0)) - _free_hints(t))


# ------------------------------------------------------------------ actions
func answer(i: int) -> void:
	if current.is_empty() or _answered or not running:
		return
	var opts: Array = current.options
	if i < 0 or i >= opts.size():
		return
	if current.has("vm"):  # Day 29: a voicemail is all there is until you call them back
		_show_toast("Call %s back first (Messages tab)" % current.user.get_slice(" ", 0), UI.ACCENT)
		return
	if _uses_tool(current):  # Toolbox tickets: "Done" or "Hold", judged on what was done in the tool
		show_tab("ticket")  # the result shows on the ticket
		var held: bool = i == opts.size() - 1
		var problems: Array
		if current.has("acct"):
			problems = Accounts.check(current.acct, held)
		elif current.has("rc"):
			problems = Remote.check(current.rc, held)
		elif current.has("net"):
			problems = NetMap.check(current.net, held)
		elif current.has("bench"):
			problems = Bench.check(current.bench, held)
		elif current.has("bk"):
			if not Messages.check(current.chat).is_empty():
				current.bk.erase("blind")  # never asked at all: Messages.check says so below
				current.bk.erase("early")
			problems = Backup.check(current.bk, held)
		else:
			problems = Mail.check(current.mail, held)
		if current.has("chat") and (problems.is_empty() or not held):  # questions the outcome depended on (Messages tab)
			problems = problems + Messages.check(current.chat)
		if not problems.is_empty():
			current.explain = "%s.\n%s" % [".\n".join(problems), current.explain]
		elif held and current.has("fu"):  # waiting on someone: it comes back when they deliver
			_put_on_hold(current)
			current.parked = true  # a held step ends the ticket for now: its later steps come back with it
		current.acct_ok = problems.is_empty()
		_resolve(problems.is_empty(), i)
		return
	var ok: bool = i == current.answer
	current.erase("proof_ok")
	if ok and current.has("proof") and current.has("term"):  # Day 26: a network diagnosis or proof needs the test behind it
		var missing: Array = Terminal.check(current.term, current.proof)
		if not missing.is_empty():
			ok = false
			current.proof_ok = false
			var lead := "" if current.get("step_name", "") == "Verify" else "Right fault, but you named it before a test showed it.\n"
			current.explain = "%s%s.\n%s" % [lead, ".\n".join(missing), current.explain]
	if ok and current.has("chat"):  # Day 30: a question the right answer depended on (Messages tab)
		var unasked: Array = Messages.check(current.chat)
		if not unasked.is_empty():
			ok = false
			current.proof_ok = false
			current.explain = "Right call, but a guess.\n%s.\n%s" % [".\n".join(unasked), current.explain]
	if ok and current.get("link", "") == current.options[i]:
		_link(i)
		return
	_resolve(ok, i)


## T: flip between the Ticket tab and the tool this ticket needs (Accounts if none).
func toggle_toolbox() -> void:
	show_tab((_tool_for(current) if _tab == "ticket" else "ticket"))


## Ask a Senior: reveal the next hint for this step. Each one costs HINT_COST of the step's pay.
func ask_senior() -> void:
	if current.is_empty() or _answered or not running:
		return
	var hints: Array = current.get("hints", [])
	var used: int = current.get("hints_used", 0)
	if used >= hints.size():
		return
	current.hints_used = used + 1
	hints_asked += 1
	if practice != "":
		_show_toast("Senior's hint: free in practice", UI.ACCENT)
	elif used < _free_hints(current):
		_show_toast("Senior's hint: free (%s)" % Kit.course(kit, current.kind).name, UI.ACCENT)
	else:
		_show_toast("Senior's hint: -%d%% pay" % int(HINT_COST * 100), UI.ACCENT)
	_sfx("type")
	_update_senior()
	if _tab != "ticket":
		show_tab(_tab)  # refresh the hint line at the top of the tool


## The Ask a Senior button and the hints revealed so far on this step.
func _update_senior() -> void:
	var hints: Array = current.get("hints", [])
	var used: int = current.get("hints_used", 0)
	_senior_btn.visible = not current.is_empty() and not hints.is_empty()
	_senior_btn.disabled = _answered or used >= hints.size()
	if used >= hints.size():
		_senior_btn.text = "The senior has told you all they know"
	else:
		var cost := "-%d%% of this step's pay" % int(HINT_COST * 100)
		if practice != "":
			cost = "free in practice"
		elif used < _free_hints(current):
			cost = "free: %s" % Kit.course(kit, current.kind).name
		_senior_btn.text = "%s  (%s)%s" % ["Ask a Senior" if used == 0 else "Ask the senior again", cost, "" if _touch else "   H"]
	_senior_box.visible = used > 0
	var lines: Array = []
	for i in mini(used, hints.size()):
		lines.append("%d. %s" % [i + 1, hints[i]])
	_senior_label.text = "Senior tech:\n" + "\n".join(lines)


func _tool_for(t: Dictionary) -> String:
	if t.has("net"):
		return "net"
	if t.has("bench"):
		return "bench"
	if t.has("bk"):
		return "backup"
	return "remote" if t.has("rc") else ("mail" if t.has("mail") else "accounts")


## Is this ticket worked in a Toolbox tool and closed with Done / Hold?
func _uses_tool(t: Dictionary) -> bool:
	return t.has("acct") or t.has("rc") or t.has("mail") or t.has("net") or t.has("bench") or t.has("bk")


## Switch the work area to a tab: the ticket itself, or one of the Toolbox tools.
func show_tab(name: String) -> void:
	if current.is_empty() or not running:
		name = "ticket"
	_tab = name
	if not current.is_empty():
		current.tab = name
	_tabs.visible = not current.is_empty()
	_tool_scroll.visible = name != "ticket"
	_apply_monitor()
	for k in _tab_btns:
		var b: Button = _tab_btns[k]
		var on: bool = k == name
		b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL if on else UI.ROW, 6, 8, UI.ACCENT if on else Color(0, 0, 0, 0)))
		b.add_theme_color_override("font_color", UI.TEXT if on else UI.MUTED)
	var tool: String = "" if current.is_empty() or not _uses_tool(current) else _tool_for(current)
	_tab_btns.ticket.text = "Ticket #%d" % current.id if not current.is_empty() else "Ticket"
	var need_wiki: bool = current.get("wiki", false)
	var chat: bool = current.has("chat")
	_tab_btns.msgs.text = ("Messages  ●" if chat and name != "msgs" else "Messages") + ("" if _touch else "  (C)")
	_tab_btns.wiki.text = ("Client Wiki  ●" if need_wiki and name != "wiki" else "Client Wiki") + ("" if _touch else "  (W)")
	for k in [["accounts", "Accounts"], ["remote", "Remote Control"], ["mail", "Mail Console"], ["net", "Network Map"], ["bench", "Imaging Bench"], ["backup", "Backups"]]:
		_tab_btns[k[0]].text = ("%s  ●" % k[1] if tool == k[0] and name != k[0] else k[1]) + ("  (T)" if tool == k[0] and not _touch else "")
	_accounts.visible = name == "accounts" and tool == "accounts"
	_remote.visible = name == "remote" and tool == "remote"
	_mail.visible = name == "mail" and tool == "mail"
	_net.visible = name == "net" and tool == "net"
	_bench.visible = name == "bench" and tool == "bench"
	_backup.visible = name == "backup" and tool == "backup"
	_wiki.visible = name == "wiki" and not current.is_empty()
	_msgs.visible = name == "msgs" and chat
	var on_tool: bool = tool == name or (name == "wiki" and need_wiki) or (name == "msgs" and chat)  # a tab this ticket is worked in
	_tool_empty.visible = name != "ticket" and name != "wiki" and tool != name and not (name == "msgs" and chat)
	_tool_empty.text = TOOL_ABOUT.get(name, "")
	_tool_hint.visible = name != "ticket" and on_tool and not _answered and current.get("hints_used", 0) > 0
	if _tool_hint.visible:
		_tool_hint.text = "Senior: %s" % current.hints[current.hints_used - 1]
	if _wiki.visible and _wiki_ticket != current.id:  # each ticket opens on its own client's page
		_wiki_ticket = current.id
		_wiki.open(current.client)
	if _msgs.visible:
		_msgs.touch = _touch
		_msgs.open(current.chat, current.client, not _answered)
	if _accounts.visible:
		_accounts.touch = _touch
		_accounts.open(current.acct, current.client, not _answered)
	elif _remote.visible:
		_remote.touch = _touch
		_remote.open(current.rc, current.client, not _answered)
	elif _mail.visible:
		_mail.touch = _touch
		_mail.open(current.mail, current.client, not _answered)
	elif _net.visible:
		_net.touch = _touch
		_net.open(current.net, current.client, not _answered)
	elif _bench.visible:
		_bench.touch = _touch
		_bench.open(current.bench, current.client, not _answered)
	elif _backup.visible:
		_backup.touch = _touch
		_backup.open(current.bk, current.client, not _answered)


## Day 39: what shares the screen with the tool. Without the second monitor, nothing. With it, the whole
## ticket beside the tool on wide screens (a short one, like a phone on its side, drops the queue to
## make room), or the ticket's notes pinned above the tool on upright ones.
func _apply_monitor() -> void:
	var both: bool = _tab != "ticket" and not current.is_empty() and Kit.has(kit, "monitor")
	_dscroll.visible = _tab == "ticket" or (both and not _compact)
	_pin.visible = both and _compact
	if _pin.visible:
		_pin_text.text = current.body
		_pin_info.text = current.info
		_pin_btn.text = "Ticket notes  ·  tap to %s" % ("hide" if _pin_open else "show")
		_pin_scroll.visible = _pin_open
	_queue_panel.visible = _queue_shown()


func _queue_shown() -> bool:
	var cramped: bool = _dscroll.visible and _tool_scroll.visible and get_viewport_rect().size.x < 1200.0
	return practice == "" and (not _compact or _view_queue) and not cramped


func _resolve(ok: bool, i: int) -> void:
	_answered = true
	var more: bool = ok and not current.get("steps", []).is_empty() and not current.get("parked", false)  # right, but there's another step
	if not more and practice == "":
		solved += 1
	var pay := 0
	if practice != "":  # Day 38: nothing at stake
		_practice_ok = ok
		_show_toast("Right" if ok else "Not right yet", UI.GOOD if ok else UI.BAD)
		_sfx("right" if ok else "wrong")
	elif ok:
		var left_frac: float = clampf(1.0 - current.age / current.sla, 0.0, 1.0)
		var share: float = STEP_PAY if current.has("steps") else 1.0
		share *= 1.0 - HINT_COST * _paid_hints(current)
		pay = int(round(PAY[current.priority] * share * (1.0 + 0.5 * left_frac) * pay_mult * _course_mult(current.kind) / 10.0)) * 10
		cash += pay
		current.paid = current.get("paid", 0) + pay  # over all its steps, for the shift review
		base_cash += int(round(PAY[current.priority] * share * (1.0 + 0.5 * left_frac) / 10.0)) * 10
		if not more:
			correct += 1
			rep = minf(100.0, rep + REP_RIGHT)
		cash_earned.emit(pay, not more)
		_show_toast("+$%d" % pay, UI.GOOD)
		_sfx("right")
	else:
		var lost := _rep_loss(REP_WRONG)
		rep -= lost
		_sfx("wrong")
		_show_toast("Escalated: -%d rep" % lost, UI.BAD)
	_mark_options(i)
	_term_input.release_focus()  # so Enter goes to the next ticket
	_term_input.editable = false
	_term_input.focus_mode = Control.FOCUS_NONE
	for chip in _term_chips.get_children():
		chip.disabled = true
	_show_feedback(ok, pay, more)
	_update_senior()
	if more:
		_advance_step(current)
	else:
		if not current.get("parked", false):
			var also := _close_linked(current, ok)
			if also != "":
				_feedback_label.text += "\n\n" + also
		_remove(current)
		if practice != "":
			practice_closed.emit(current.kind, ok)
			return
		_log(current, ok, ("Held" if current.get("parked", false) else "Right") if ok else "Wrong")
		ticket_closed.emit({"kind": current.kind, "ok": ok, "priority": current.priority,
			"left": clampf(1.0 - current.age / current.sla, 0.0, 1.0), "held": current.get("parked", false),
			"follow": current.get("follow", false) and not current.get("parked", false),
			"verified": ok and current.get("step_name", "") == "Verify"})


## Load a multi-step ticket's next step into it. It stays in the queue (SLA still running) and
## opens at the new step on Enter / tap, or whenever the player comes back to it.
func _advance_step(t: Dictionary) -> void:
	t.why_steps = t.get("why_steps", "") + "%s: %s\n\n" % [t.step_name, t.explain]  # for the shift review
	var st: Dictionary = t.steps.pop_front()
	t.step_no = t.get("step_no", 1) + 1
	t.step_name = st.name
	t.info += st.info_add
	t.term_live = st.get("live", false)  # this step reopens the command prompt
	if st.has("term_fault"):
		t.term.fault = st.term_fault
	if st.has("proof"):  # Day 26: only tests run from now on count as proof
		t.proof = st.proof
		t.term.seen = []
	else:
		t.erase("proof")
	for k in ["question", "explain"]:
		t[k] = st[k]
	if st.has("fu"):  # held right at this step, it comes back later (an ISP outage)
		t.fu = st.fu
	else:
		t.erase("fu")
	if st.has("net"):  # this step is worked on the Network Map, then closed Fixed / Hold
		t.net = st.net
	else:
		t.erase("net")
		t.tab = "ticket"
	t.options = st.options
	t.answer = st.answer
	t.hints = st.get("hints", [])
	t.hints_used = 0  # a new step: the senior starts over, and so does the cost
	_update_row_subject(t)


func next_ticket() -> void:
	if not running:
		return
	if practice != "":
		_practice_next()
		return
	_show_ticket(current if current in queue and _answered else _most_urgent())


func select_offset(step: int) -> void:
	if queue.is_empty():
		return
	var i := queue.find(current)
	i = 0 if i < 0 else wrapi(i + step, 0, queue.size())
	_show_ticket(queue[i])


func open_ticket(t: Dictionary) -> void:
	_show_ticket(t)


func _unhandled_input(event: InputEvent) -> void:
	if not running or not visible or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = event.physical_keycode
	if k >= KEY_1 and k <= KEY_9:
		answer(k - KEY_1)
	elif k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
		if _answered or current.is_empty():
			next_ticket()
	elif k == KEY_T:
		toggle_toolbox()
	elif k == KEY_H:
		ask_senior()
	elif k == KEY_P:
		answer_call()
	elif k == KEY_W:
		show_tab("ticket" if _tab == "wiki" else "wiki")
	elif k == KEY_C:
		show_tab("ticket" if _tab == "msgs" else "msgs")
	elif k == KEY_TAB or k == KEY_DOWN:
		select_offset(1)
	elif k == KEY_UP:
		select_offset(-1)
	else:
		return
	get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ practice (Day 38)
## A new ticket of the kind being practised. The clock stands still at a random time of day.
func _practice_new() -> void:
	elapsed = gen.rng.randf_range(0.15, 0.7) * SHIFT_SECONDS
	var kind := practice
	if kind == "any":
		var kinds: Array = Tickets.KINDS.filter(func(k: String) -> bool: return k != _fresh.get("kind", ""))
		kind = kinds[gen.rng.randi() % kinds.size()]
	_fresh = {"kind": kind, "back": {}}
	_practice_mark()
	_practice_deal()


## Remember the clock and the random state, so _practice_deal() can make this very ticket again.
func _practice_mark() -> void:
	_fresh.mins = _now_mins()
	_fresh.state = gen.rng.state


func _practice_deal() -> void:
	gen.now_mins = _fresh.mins
	gen.rng.state = _fresh.state
	var t: Dictionary
	if _fresh.back.is_empty():
		t = gen.make(_fresh.kind)
		if not _fresh.has("id"):  # tried again, it keeps its number
			_fresh.id = _next_id
			_next_id += 1
		t.id = _fresh.id
	else:
		t = gen.follow_up(_fresh.back)
		t.id = _fresh.back.id
	_queue(t)
	_show_ticket(t)
	_update_bar()


## Enter / the button under the result: the ticket's next step, its return from hold (no wait in
## practice), the same ticket again if it went wrong, or a new one.
func _practice_next() -> void:
	if not _answered:
		return
	if current in queue:
		_show_ticket(current)
	elif not waiting.is_empty():
		_fresh = {"kind": current.kind, "back": waiting[0].t}
		waiting.clear()
		elapsed += HOLD_WAIT[0]
		_practice_mark()
		_practice_deal()
	elif not _practice_ok:
		_practice_deal()
	else:
		_practice_new()


func leave_practice() -> void:
	if practice == "" or not running:
		return
	running = false
	_practice_bar.visible = false
	practice_left.emit()


# ------------------------------------------------------------------ queue
## Keep a closed ticket for the shift review: what it was, how it went and why.
func _log(t: Dictionary, ok: bool, result: String) -> void:
	history.append({"id": t.id, "kind": t.kind, "subject": t.subject, "client": t.client, "ok": ok, "result": result,
		"pay": t.get("paid", 0), "step": t.get("step_name", ""),
		"why": t.get("why_steps", "") + ("%s: " % t.step_name if t.has("why_steps") else "") + t.get("why_held", t.explain)})


## The shift clock, in minutes after midnight.
func _now_mins() -> int:
	return int((START_HOUR + (END_HOUR - START_HOUR) * clampf(elapsed / SHIFT_SECONDS, 0.0, 1.0)) * 60.0)


## Put a rightly held ticket on hold until what it's waiting on arrives (see _return_from_hold).
func _put_on_hold(t: Dictionary) -> void:
	var w := {"t": t, "left": gen.rng.randf_range(HOLD_WAIT[0], HOLD_WAIT[1]), "what": t.fu.waiting}
	waiting.append(w)
	t.why_held = "%s\nHeld: waiting on %s." % [t.explain, w.what]  # for the shift review
	t.explain += ("\nOn hold: waiting on %s. In practice there's no wait: carry on when you're ready." if practice != ""
		else "\nOn hold: waiting on %s. It comes back to your queue when that happens.") % w.what
	_update_hold_label()


## What a held ticket waited on has arrived: it's back in the queue as a fresh step to finish.
func _return_from_hold(w: Dictionary) -> void:
	waiting.erase(w)
	_update_hold_label()
	gen.now_mins = _now_mins()  # Day 32: the resent email's trace time
	var t: Dictionary = gen.follow_up(w.t)
	if t.is_empty():
		return
	returned += 1
	t.id = w.t.id
	if w.t.has("linked"):  # Day 30: callers linked to an outage stay linked while it's on hold
		t.linked = w.t.linked
	_queue(t)
	_show_toast("Back from hold: #%d" % t.id, UI.ACCENT)


func _update_hold_label() -> void:
	_hold_label.visible = not waiting.is_empty()
	var lines: Array = []
	for w in waiting:
		lines.append("#%d %s: waiting on %s" % [w.t.id, w.t.subject, w.what])
	_hold_label.text = "On hold (%d)\n%s" % [waiting.size(), "\n".join(lines)]


func _spawn(t: Dictionary = {}, can_ring := true) -> void:
	if t.is_empty():
		gen.now_mins = _now_mins()
		var ring_roll := -1.0
		if daily >= 0:  # Day 33: the same ticket for everyone at this place in today's line
			gen.rng.seed = hash("daily-%d-v%d-%d" % [daily, daily_build, _made])
			ring_roll = gen.rng.randf()  # drawn before make(): whether it rings doesn't depend on its content
			_daily_gap = gen.rng.randf_range(0.7, 1.3)
		_made += 1
		t = gen.make(first_kind)
		first_kind = ""
		t.id = _next_id
		_next_id += 1
		if can_ring and calls_on and ringing.is_empty() and (ring_roll if ring_roll >= 0.0 else _call_rng.randf()) < CALL_KINDS.get(t.kind, 0.0):
			ring(t)
			return
	_queue(t)


## Into the queue (a new arrival, an answered call or voicemail, or a ticket back from hold).
func _queue(t: Dictionary) -> void:
	t.age = 0.0
	t.sla = SLA[t.priority] + SLA_PER_STEP * t.get("steps", []).size()
	if t.kind == "network" and not t.has("metoo"):  # Day 30: the rest of the office will ring about it too
		t.metoo = {"left": _call_rng.randi_range(METOO_CALLS[0], METOO_CALLS[1]), "next": _call_rng.randf_range(METOO_FIRST[0], METOO_FIRST[1])}
	t.row = _make_row(t)
	queue.append(t)
	_queue_list.add_child(t.row)
	_update_queue_count()
	_sfx("new")
	if current.is_empty() and not _answered:
		_show_ticket(t)


# ------------------------------------------------------------------ phone (Day 29)
## The phone rings with ticket t: it's only logged once answered, or once it goes to voicemail.
func ring(t: Dictionary) -> void:
	ringing = {"t": t, "left": _ring_time(), "ring": RING_EVERY}
	_sfx("ring")
	_update_call_bar()


## Pick up: the caller explains and it's logged as a ticket, the SLA starting now.
func answer_call() -> void:
	if ringing.is_empty() or not running:
		return
	var t: Dictionary = ringing.t
	ringing = {}
	_update_call_bar()
	calls_answered += 1
	_queue(t)
	_show_toast("Call logged: #%d" % t.id, UI.GOOD)


## Rang out: a voicemail with almost nothing in it. The ticket arrives with the ring time already
## gone from its SLA, and the details (and any command prompt) stay hidden until the caller is
## rung back on the Messages tab.
func _miss_call() -> void:
	var t: Dictionary = ringing.t
	ringing = {}
	_update_call_bar()
	calls_missed += 1
	rep -= REP_MISSED
	var first: String = t.user.get_slice(" ", 0)
	var body: String = t.body
	var quote := body.substr(body.find("\"") + 1, body.rfind("\"") - body.find("\"") - 1) if body.count("\"") >= 2 else body
	if not t.has("chat"):
		t.chat = {"with": t.user, "about": "Chat with %s, who left a voicemail." % t.user, "log": [], "asks": []}
	t.vm = {"body": body, "info": t.info, "info_title": t.info_title}
	t.chat.log = []  # the caller's opening line was for a live call: the callback replaces it
	t.chat.asks.push_front({"id": "callback", "q": "Sorry I missed your call. What's going on?", "a": quote, "need": false})
	t.body = "Voicemail from %s, %s: \"Hi, it's %s from %s. %s Can someone call me back, please?\"" % [
		t.user, _clock.text, first, t.client, VM_GIST.get(t.kind, "Something's not working.")]
	t.info_title = "Voicemail"
	t.info = "You missed the call, so this voicemail is all there is.\nCall %s back on the Messages tab%s to find out what's wrong: you can't close it until you have." % [
		first, "" if _touch else " (C)"]
	_queue(t)
	t.age = _ring_time()  # the SLA started when they rang
	_show_toast("Missed call: -%d rep. Voicemail from %s" % [int(REP_MISSED), first], UI.BAD)
	_sfx("warn")


## Messages changed: a voicemail whose caller has been rung back now has the real details.
func _on_chat_changed() -> void:
	_sfx("type")
	for t in queue:
		if not t.has("vm"):
			continue
		var back := false
		for a in t.chat.asks:
			back = back or (a.get("id", "") == "callback" and a.get("heard", false))
		if not back:
			continue
		t.body = t.vm.body
		t.info = t.vm.info
		t.info_title = t.vm.info_title
		t.erase("vm")
		if is_same(t, current) and not _answered:
			_body.text = t.body
			_info.text = t.info
			_info_title.text = t.info_title
			var live_term: bool = t.has("term") and t.get("term_live", true)
			_term_row.visible = live_term
			_chip_scroll.visible = live_term and _touch
			_size_console()
			_apply_monitor()  # the notes pinned above a tool
			if _tab == "msgs":
				show_tab("msgs")
			_show_toast("Called back: the details are on the ticket", UI.GOOD)


func _update_call_bar() -> void:
	if _call_bar == null:
		return
	_call_bar.visible = not ringing.is_empty() and running
	if ringing.is_empty():
		return
	var t: Dictionary = ringing.t
	_call_label.text = "Incoming call  ·  %s, %s  ·  voicemail in %ds" % [t.user, t.client, maxi(1, ceili(ringing.left / ring_scale))]
	_call_btn.text = "Answer" if _touch else "Answer  (P)"


# ------------------------------------------------------------------ one outage, many callers (Day 30)
## An open ticket (in the queue or on hold) by number, or {}.
func _find_open(id: int) -> Dictionary:
	for t in queue:
		if t.id == id:
			return t
	for w in waiting:
		if w.t.id == id:
			return w.t
	return {}


## While a network ticket is open, colleagues at the same client ring about the outage too.
func _ring_me_too(delta: float) -> void:
	var open: Array = queue.duplicate()
	for w in waiting:
		open.append(w.t)
	for p in open:
		if not p.has("metoo") or p.metoo.left <= 0:
			continue
		# Only while the office is really down: not once it's fixed (Verify), on the 4G/5G backup, or back from hold.
		if p.get("step_name", "") == "Verify" or p.get("follow", false) or (p.has("net") and p.net.get("on_wan2", false)):
			continue
		p.metoo.next -= delta * metoo_scale
		if p.metoo.next > 0.0:
			continue
		if not calls_on or not ringing.is_empty() or queue.size() >= MAX_QUEUE:
			p.metoo.next = 5.0  # the line's busy: they try again shortly
			continue
		p.metoo.left -= 1
		p.metoo.next = _call_rng.randf_range(METOO_GAP[0], METOO_GAP[1])
		var t: Dictionary = gen.me_too(p, p.id)
		t.id = _next_id
		_next_id += 1
		ring(t)
		return


## Link the open me-too ticket to its outage: it leaves the queue and closes when that's fixed.
func _link(i: int) -> void:
	var p := _find_open(current.parent)
	_answered = true
	solved += 1
	correct += 1
	linked += 1
	rep = minf(100.0, rep + REP_RIGHT)
	var base: float = PAY[3] * LINK_PAY * (1.0 - HINT_COST * _paid_hints(current))
	var pay := int(round(base * pay_mult * _course_mult(current.kind) / 10.0)) * 10
	var head := "Linked to #%d. It closes when the outage is fixed, and pays $%d then (nothing if the outage escalates or breaches)." % [current.parent, pay]
	if p.is_empty():  # the outage closed while this one was open on screen: it goes with it, unpaid
		head = "Right call, but #%d is already closed (%s), so this one closes with it: no pay." % [current.parent,
			"fixed" if current.get("parent_ok", false) else "escalated to Tier 2"]
	else:
		if not p.has("linked"):
			p.linked = []
		p.linked.append({"id": current.id, "user": current.user, "pay": pay,
			"base": int(round(base / 10.0)) * 10})
		if p.has("row") and is_instance_valid(p.row) and p in queue:
			_update_row_subject(p)
	cash_earned.emit(0, true)  # worked and right now; the pay comes when the outage is fixed
	_show_toast("Linked to #%d" % current.parent, UI.GOOD)
	_sfx("right")
	_mark_options(i)
	_feedback_label.text = "%s\n\n%s" % [head, current.explain]
	_next_btn.text = _next_hint()
	_feedback.add_theme_stylebox_override("panel", UI.box(UI.GOOD.darkened(0.6), 8, 14))
	_feedback.visible = true
	_set_guide_link()
	_scroll_to_feedback()
	_update_senior()
	_remove(current)
	_log(current, true, "Linked")
	ticket_closed.emit({"kind": current.kind, "ok": true, "priority": current.priority,
		"left": clampf(1.0 - current.age / current.sla, 0.0, 1.0), "held": false, "follow": false, "verified": false})


## The outage t is closed (fixed if ok): its linked tickets close with it, and colleagues still in the
## queue (or ringing) about it are told it's back. Returns a line for the feedback panel, or "".
func _close_linked(t: Dictionary, ok: bool) -> String:
	var links: Array = t.get("linked", [])
	var gone: Array = []  # unlinked office callers: it's working for them again, nothing to do
	for q in queue.duplicate():
		if q.get("parent", -1) == t.id:
			q.parent_ok = ok  # for the one left open on screen (see _link)
		if q.get("parent", -1) == t.id and not q.get("home", false) and not (is_same(q, current) and not _answered):
			gone.append("#%d" % q.id)
			_remove(q)
	if not ringing.is_empty() and ringing.t.get("parent", -1) == t.id and not ringing.t.get("home", false):
		ringing = {}
		_update_call_bar()
	t.erase("metoo")
	var out := ""
	for e in history:  # the shift review: what each linked ticket came to
		for l in links:
			if e.result == "Linked" and e.id == l.id:
				e.pay = int(l.pay) if ok else 0
				e.result = "Linked: closed with the outage" if ok else "Linked: the outage wasn't fixed, so no pay"
	if not links.is_empty():
		var ids := ", ".join(links.map(func(l: Dictionary) -> String: return "#%d" % l.id))
		if ok:
			var pay := 0
			for l in links:
				pay += int(l.pay)
				base_cash += int(l.get("base", l.pay))
			cash += pay
			cash_earned.emit(pay, false)
			out = "Linked ticket%s %s closed with it: +$%d." % ["" if links.size() == 1 else "s", ids, pay]
			_show_toast("+$%d linked" % pay, UI.GOOD)
		else:
			out = "Linked ticket%s %s stay%s down with it: no pay for %s." % ["" if links.size() == 1 else "s", ids, "s" if links.size() == 1 else "", "it" if links.size() == 1 else "them"]
	if not gone.is_empty():
		out += ("\n" if out != "" else "") + "%s rang about the same outage: %s." % [", ".join(gone),
			("it's working for them again, so %s off the queue" % ("it's" if gone.size() == 1 else "they're")) if ok
			else "Tier 2 took %s with the outage" % ("it" if gone.size() == 1 else "them")]
	return out


## The queue row's subject line: the step it's on and how many callers are linked to it.
func _row_text(t: Dictionary) -> String:
	var s: String = t.subject
	if t.has("step_name") and t.get("step_no", 1) > 1:
		s = "%s  (step %d: %s)" % [t.subject, t.step_no, t.step_name]
	var n: int = t.get("linked", []).size()
	return s if n == 0 else "%s  ·  %d linked" % [s, n]


func _update_row_subject(t: Dictionary) -> void:
	(t.row.get_meta("subject") as Label).text = _row_text(t)


func _breach(t: Dictionary) -> void:
	breaches += 1
	rep -= _rep_loss(REP_BREACH)
	_show_toast("SLA breached: %s" % t.client, UI.BAD)
	_sfx("wrong")
	if t.id == current.get("id", -1) and not _answered:
		_answered = true
		show_tab("ticket")
		_mark_options(-1)
		_term_input.release_focus()
		_term_input.editable = false
		_term_input.focus_mode = Control.FOCUS_NONE
		for chip in _term_chips.get_children():
			chip.disabled = true
		_update_senior()
		_feedback_label.text = "SLA breached. The client escalated to their account manager.\n\n%s" % t.explain
		_next_btn.text = _next_hint()
		_feedback.add_theme_stylebox_override("panel", UI.box(UI.BAD.darkened(0.6), 8, 14))
		_feedback.visible = true
		_set_guide_link()
		_scroll_to_feedback()
	elif t.id == current.get("id", -1):  # breached between steps: the next step is gone
		_feedback_label.text = "SLA breached before you finished. The client escalated to their account manager."
		_next_btn.text = _next_hint()
		_feedback.add_theme_stylebox_override("panel", UI.box(UI.BAD.darkened(0.6), 8, 14))
	var also := _close_linked(t, false)
	if also != "" and t.id == current.get("id", -1):
		_feedback_label.text += "\n\n" + also
	_log(t, false, "SLA breached")
	_remove(t)


func _remove(t: Dictionary) -> void:
	queue.erase(t)
	if is_instance_valid(t.row):
		t.row.queue_free()
	_update_queue_count()


func _most_urgent() -> Dictionary:
	var best: Dictionary = {}
	var best_left := INF
	for t in queue:
		var left: float = t.sla - t.age
		if left < best_left:
			best_left = left
			best = t
	return best


func _end(reason: String) -> void:
	running = false
	_end_reason = reason
	ringing = {}
	_update_call_bar()
	shift_ended.emit({
		"cash": cash, "solved": solved, "correct": correct, "breaches": breaches,
		"rep": int(maxf(rep, 0.0)), "reason": reason, "hints": hints_asked, "returned": returned,
		"calls": calls_answered + calls_missed, "missed": calls_missed, "linked": linked,
		"at_five": reason.begins_with("5:00pm"),  # made it to 5pm (the client didn't walk)
		"daily": daily,
		"base": base_cash,  # Day 33: pay before the rank bonus (today's board)
	})


# ------------------------------------------------------------------ view
func _update_queue_count() -> void:
	_queue_head.text = "Queue (%d)%s" % [queue.size(), "  ·  tap a ticket to open it" if _compact else ""]
	_back.text = "‹  Queue (%d)" % queue.size()


## Phones: show the queue or the ticket full-screen. Wider screens show both side by side.
func _apply_view() -> void:
	var practising := practice != ""  # one ticket at a time: no queue to show
	_queue_panel.visible = _queue_shown()
	_detail_panel.visible = practising or not _compact or not _view_queue
	_back.visible = _compact and not practising
	_update_queue_count()


func show_queue() -> void:
	_view_queue = true
	_apply_view()


func _show_ticket(t: Dictionary) -> void:
	current = t
	if not t.is_empty():
		t.seen = true  # opened at least once (unread tickets hold off new arrivals)
	_answered = false
	_feedback.visible = false
	if not t.is_empty() or queue.is_empty():
		_view_queue = false
		_apply_view()
	for row in _queue_list.get_children():
		row.add_theme_stylebox_override("panel", UI.box(UI.ROW, 6, 10))
	if t.is_empty():
		_detail.visible = false
		show_tab("ticket")
		_empty.visible = true
		_empty.text = "Queue clear. Grab a coffee." if running else ""
		return
	_detail.visible = true
	_empty.visible = false
	_dscroll.scroll_vertical = 0
	t.row.add_theme_stylebox_override("panel", UI.box(UI.ROW_SEL, 6, 10, UI.ACCENT))
	_subject.text = "#%d  %s" % [t.id, t.subject]
	_meta.text = "P%d  ·  %s  ·  %s" % [t.priority, t.client, t.user]
	if t.has("step_name"):
		var total: int = t.get("step_no", 1) + t.steps.size()
		_meta.text += "  ·  Step %d of %d: %s" % [t.get("step_no", 1), total, t.step_name]
	var links: Array = t.get("linked", [])
	if not links.is_empty():
		_meta.text += "  ·  Linked: %s" % ", ".join(links.map(func(l: Dictionary) -> String: return "#%d" % l.id))
	_meta.add_theme_color_override("font_color", UI.PRIORITY[t.priority])
	_body.text = t.body
	_info_title.text = t.info_title
	_info.text = t.info
	_size_console()
	var live_term: bool = t.has("term") and t.get("term_live", true) and not t.has("vm")  # the fix step: the console is evidence only
	_term_row.visible = live_term
	_chip_scroll.visible = live_term and _touch
	_chip_scroll.scroll_horizontal = 0
	for chip in _term_chips.get_children():
		chip.disabled = false
	_term_input.text = ""
	# Touchscreens use the command buttons: the on-screen keyboard covered the ticket.
	_term_input.editable = not _touch
	_term_input.focus_mode = Control.FOCUS_NONE if _touch else Control.FOCUS_ALL
	if t.has("term"):
		_term_prompt.text = t.prompt
	else:
		_term_input.release_focus()
	_question.text = t.question
	_update_senior()
	if t.has("acct") and not is_same(_accounts.acct, t.acct):
		_accounts.selected = ""  # a different ticket: start from the user list
	_tool_scroll.scroll_vertical = 0
	_pin_scroll.scroll_vertical = 0
	show_tab(t.get("tab", "ticket"))
	if t.has("term") and t.get("step_no", 1) > 1:
		_console_to_end()  # the new step's evidence was added at the bottom
	for c in _opts.get_children():
		c.queue_free()
	for i in t.options.size():
		var b := Button.new()
		b.text = "%d   %s" % [i + 1, t.options[i]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 52 if _touch else 40)
		b.pressed.connect(answer.bind(i))
		_opts.add_child(b)


## Run a command in the open ticket's simulated command prompt and append the output.
func run_command(line: String) -> void:
	if current.is_empty() or not current.has("term") or not running or _answered or not current.get("term_live", true) or current.has("vm"):
		return
	line = line.strip_edges()
	_term_input.text = ""
	if line != "":
		_term_hist.append(line)
	_term_hist_i = _term_hist.size()
	if line.to_lower() == "cls":
		current.info = ""
	else:
		var out := Terminal.run(line, current.term)
		current.info += "\n%s %s\n%s\n" % [current.prompt, line, out] if out != "" else "\n%s\n" % current.prompt
		var lines: PackedStringArray = current.info.split("\n")
		if lines.size() > 80:  # keep the box from growing forever
			current.info = "\n".join(lines.slice(lines.size() - 80))
	_info.text = current.info
	_sfx("type")
	_console_to_end()


func _console_to_end() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_info_scroll.scroll_vertical = int(_info_scroll.get_v_scroll_bar().max_value)


## Terminal tickets get a fixed-height console that follows the output; shorter in portrait so
## the answers stay on screen under it.
func _size_console() -> void:
	var term: bool = not current.is_empty() and current.has("term")
	var vp := get_viewport_rect().size
	_info_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if term else ScrollContainer.SCROLL_MODE_DISABLED
	_info_scroll.custom_minimum_size.y = clampf(vp.y * (0.2 if vp.y > vp.x else 0.3), 150.0, 320.0) if term else 0.0


func _on_term_key(e: InputEvent) -> void:
	# Up/Down recall earlier commands (and must not switch tickets while typing).
	if not (e is InputEventKey) or not e.pressed:
		return
	var k: int = e.physical_keycode
	if k == KEY_TAB:  # leave the prompt and switch ticket, as Tab does everywhere else
		_term_input.release_focus()
		_term_input.accept_event()
		select_offset(1)
	elif k == KEY_UP or k == KEY_DOWN:
		if not _term_hist.is_empty():
			_term_hist_i = clampi(_term_hist_i + (-1 if k == KEY_UP else 1), 0, _term_hist.size())
			_term_input.text = _term_hist[_term_hist_i] if _term_hist_i < _term_hist.size() else ""
			_term_input.caret_column = _term_input.text.length()
		_term_input.accept_event()
	elif k == KEY_ESCAPE:
		_term_input.release_focus()
		_term_input.accept_event()


func _mark_options(chosen: int) -> void:
	var btns := _opts.get_children()
	if _uses_tool(current):  # Done / Hold: only right if the tool was left right too
		_accounts.set_enabled(false)
		_remote.set_enabled(false)
		_mail.set_enabled(false)
		_net.set_enabled(false)
		_bench.set_enabled(false)
		_backup.set_enabled(false)
		if chosen >= 0:
			for b in btns:
				b.disabled = true
			btns[chosen].add_theme_stylebox_override("disabled", UI.box((UI.GOOD if current.get("acct_ok", false) else UI.BAD).darkened(0.55), 6, 8))
			return
	for i in btns.size():
		var b: Button = btns[i]
		b.disabled = true
		if i == chosen and not current.get("proof_ok", true):  # the right pick, with no test behind it
			b.add_theme_stylebox_override("disabled", UI.box(UI.BAD.darkened(0.55), 6, 8))
		elif i == current.answer:
			b.add_theme_stylebox_override("disabled", UI.box(UI.GOOD.darkened(0.55), 6, 8))
		elif i == chosen:
			b.add_theme_stylebox_override("disabled", UI.box(UI.BAD.darkened(0.55), 6, 8))


func _show_feedback(ok: bool, pay: int, more := false) -> void:
	var head := ("Resolved. +$%d" % pay) if ok else "Wrong call. Escalated to Tier 2."
	if more:
		head = "%s: right. +$%d" % [current.step_name, pay]
	if practice != "":
		head = ("%s: right." % current.step_name if more else "Right.") if ok else "Not right yet. Nothing lost: it's practice. Here's why, then try it again."
	var used := _paid_hints(current)
	if ok and used > 0 and practice == "":
		head += "  (the senior's %d paid hint%s cost %d%% of it)" % [used, "" if used == 1 else "s", int(HINT_COST * 100) * used]
	var course := Kit.course(kit, current.kind)
	if ok and not course.is_empty() and practice == "":
		head += "\n%s: %d%% more pay on this one" % [course.name, roundi(Kit.COURSE_PAY * 100)]
	_feedback_label.text = "%s\n\n%s" % [head, current.explain]
	_next_btn.text = _next_hint(more)
	_other_btn.visible = practice != "" and not ok
	_feedback.add_theme_stylebox_override("panel", UI.box((UI.GOOD if ok else UI.BAD).darkened(0.6), 8, 14))
	_feedback.visible = true
	_set_guide_link()
	_scroll_to_feedback()


## The result panel's link to this ticket kind's section of the Field guide (opens in a new tab).
func _set_guide_link() -> void:
	var kind: String = current.get("kind", "")
	var anchor: String = kind if UI.GUIDE_TOPICS.has(kind) else "basics"
	_guide_btn.set_meta("anchor", anchor)
	_guide_btn.text = "Field guide: the real IT behind %s  ›" % UI.GUIDE_TOPICS.get(anchor, "the service desk")


func _next_hint(step := false) -> String:
	var what := "Next step" if step else "Next ticket"
	if practice != "" and not step:
		if not waiting.is_empty():
			what = "Skip the wait: it's back from hold"
		elif not _practice_ok:
			what = "Try the same one again"
		else:
			what = "Another ticket" if practice == "any" else "Another one like this"
	return "%s  ›" % what if _touch else "%s  ›   (Enter)" % what


func _scroll_to_feedback() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_dscroll.scroll_vertical = int(_dscroll.get_v_scroll_bar().max_value)


func _sfx(id: String) -> void:
	if sfx:
		sfx.play(id)


func _update_sound_btn(muted: bool) -> void:
	_sound_btn.text = "Sound: off" if muted else "Sound: on"
	_sound_btn.tooltip_text = "Toggle sound (M)"


func show_toast(text: String, colour: Color) -> void:
	_show_toast(text, colour)


func _show_toast(text: String, colour: Color) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", colour)
	_toast_t = 1.6


func _update_bar() -> void:
	var hours := START_HOUR + (END_HOUR - START_HOUR) * clampf(elapsed / SHIFT_SECONDS, 0.0, 1.0)
	var h := int(hours)
	var m := int((hours - h) * 60.0)
	_clock.text = "%d:%02d%s" % [(h - 1) % 12 + 1, m, "am" if h < 12 else "pm"]
	_cash_label.text = "$%s" % UI.money(cash)
	_rep_bar.value = rep
	_rep_bar.modulate = UI.GOOD if rep > 60 else (Color(1, 0.75, 0.3) if rep > 30 else UI.BAD)


func _make_row(t: Dictionary) -> PanelContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UI.box(UI.ROW, 6, 10))
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.gui_input.connect(func(e: InputEvent) -> void:
		# Open on a tap/click (press and release in the same place), so a drag can scroll the list.
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				row.set_meta("press_at", e.global_position)
			elif running and e.global_position.distance_to(row.get_meta("press_at", Vector2.INF)) < 12.0:
				open_ticket(t))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var p := UI.label(top, "P%d" % t.priority, 15, UI.PRIORITY[t.priority])
	p.custom_minimum_size = Vector2(30, 0)
	var client := UI.label(top, t.client, 15, UI.TEXT)
	client.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	client.clip_text = true
	var time := UI.label(top, "", 15, UI.MUTED)
	var subj := UI.label(v, t.subject, 14, UI.MUTED)
	subj.clip_text = true
	row.set_meta("subject", subj)
	if t.has("step_name") and t.get("step_no", 1) > 1 or not t.get("linked", []).is_empty():
		subj.text = _row_text(t)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 5)
	bar.value = 100
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.08), 2, 0))
	bar.add_theme_stylebox_override("fill", UI.box(UI.PRIORITY[t.priority], 2, 0))
	v.add_child(bar)
	row.set_meta("bar", bar)
	row.set_meta("time", time)
	return row


func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	# Top bar: clock, shift cash, reputation
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 8, 12))
	root.add_child(bar)
	var hb := HBoxContainer.new()
	_top_row = hb
	hb.add_theme_constant_override("separation", 18)
	bar.add_child(hb)
	_brand = UI.label(hb, "HELPDESK HERO", 18, UI.ACCENT)
	_clock = UI.label(hb, "8:00am", 18, UI.TEXT)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(spacer)
	_shift_tag = UI.label(hb, "Shift", 14, UI.MUTED)
	_cash_label = UI.label(hb, "$0", 18, UI.GOOD)
	var rep_tag := UI.label(hb, "Rep", 14, UI.MUTED)
	_rep_bar = ProgressBar.new()
	_rep_bar.show_percentage = false
	_rep_bar.custom_minimum_size = Vector2(110, 12)
	_rep_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rep_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.08), 4, 0))
	_rep_bar.add_theme_stylebox_override("fill", UI.box(Color.WHITE, 4, 0))
	hb.add_child(_rep_bar)
	_shift_only = [_cash_label, rep_tag, _rep_bar]
	_sound_btn = Button.new()
	_sound_btn.focus_mode = Control.FOCUS_NONE
	_sound_btn.add_theme_font_size_override("font_size", 13)
	hb.add_child(_sound_btn)
	if sfx:
		_sound_btn.pressed.connect(sfx.toggle_mute)
		sfx.mute_changed.connect(_update_sound_btn)
		_update_sound_btn(sfx.muted)
	else:
		_sound_btn.visible = false

	# Day 29: the phone, under the top bar so it shows on every screen
	_call_bar = PanelContainer.new()
	_call_bar.add_theme_stylebox_override("panel", UI.box(UI.ACCENT.darkened(0.55), 8, 10, UI.ACCENT))
	_call_bar.visible = false
	root.add_child(_call_bar)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 12)
	_call_bar.add_child(ch)
	_call_label = UI.wrap(UI.label(ch, "", 16, UI.TEXT))
	_call_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_call_btn = Button.new()
	_call_btn.focus_mode = Control.FOCUS_NONE
	_call_btn.custom_minimum_size = Vector2(110, 44)
	_call_btn.pressed.connect(answer_call)
	ch.add_child(_call_btn)

	# Day 38: practice: what's being practised, and the way out
	_practice_bar = PanelContainer.new()
	_practice_bar.add_theme_stylebox_override("panel", UI.box(UI.ROW_SEL, 8, 10))
	_practice_bar.visible = false
	root.add_child(_practice_bar)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 12)
	_practice_bar.add_child(ph)
	_practice_label = UI.wrap(UI.label(ph, "", 15, UI.TEXT))
	_practice_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var leave := Button.new()
	leave.text = "Finish"
	leave.focus_mode = Control.FOCUS_NONE
	leave.custom_minimum_size = Vector2(96, 40)
	leave.pressed.connect(leave_practice)
	ph.add_child(leave)

	_layout = BoxContainer.new()
	_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layout.add_theme_constant_override("separation", 10)
	root.add_child(_layout)

	# Queue
	_queue_panel = PanelContainer.new()
	_queue_panel.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 8, 10))
	_layout.add_child(_queue_panel)
	var qv := VBoxContainer.new()
	qv.add_theme_constant_override("separation", 8)
	_queue_panel.add_child(qv)
	_queue_head = UI.label(qv, "Queue", 16, UI.MUTED)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	qv.add_child(scroll)
	_queue_list = VBoxContainer.new()
	_queue_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_queue_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_queue_list)
	_hold_label = UI.label(qv, "", 13, UI.MUTED)
	_hold_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hold_label.visible = false

	# Ticket detail
	_detail_panel = PanelContainer.new()
	_detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 8, 16))
	_layout.add_child(_detail_panel)
	var dcol := VBoxContainer.new()
	dcol.add_theme_constant_override("separation", 8)
	_detail_panel.add_child(dcol)
	_back = Button.new()
	_back.focus_mode = Control.FOCUS_NONE
	_back.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_back.custom_minimum_size = Vector2(0, 44)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(show_queue)
	_back.visible = false
	dcol.add_child(_back)
	# Toolbox tabs: the ticket, and each tool in its own tab, like separate admin apps
	_tabs = HFlowContainer.new()
	_tabs.add_theme_constant_override("h_separation", 6)
	_tabs.add_theme_constant_override("v_separation", 6)
	dcol.add_child(_tabs)
	for k in ["ticket", "msgs", "accounts", "remote", "mail", "net", "bench", "backup", "wiki"]:
		var tb := Button.new()
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(0, 44 if DisplayServer.is_touchscreen_available() else 34)
		tb.pressed.connect(show_tab.bind(k))
		_tabs.add_child(tb)
		_tab_btns[k] = tb
	_pin = PanelContainer.new()
	_pin.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 8))
	_pin.visible = false
	dcol.add_child(_pin)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	_pin.add_child(pv)
	_pin_btn = Button.new()
	_pin_btn.flat = true
	_pin_btn.focus_mode = Control.FOCUS_NONE
	_pin_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_pin_btn.custom_minimum_size = Vector2(0, 40)
	_pin_btn.add_theme_font_size_override("font_size", 14)
	_pin_btn.add_theme_color_override("font_color", UI.ACCENT)
	_pin_btn.pressed.connect(func() -> void:
		_pin_open = not _pin_open
		_apply_monitor())
	pv.add_child(_pin_btn)
	_pin_scroll = ScrollContainer.new()
	_pin_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pin_scroll.custom_minimum_size = Vector2(0, 130)
	pv.add_child(_pin_scroll)
	var pt := VBoxContainer.new()
	pt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pin_scroll.add_child(pt)
	_pin_text = UI.wrap(UI.label(pt, "", 14, UI.TEXT))
	_pin_info = UI.wrap(UI.label(pt, "", 12, Color("b8f5c8")))
	_pin_info.add_theme_font_override("font", UI.mono())
	_work = BoxContainer.new()
	_work.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_work.add_theme_constant_override("separation", 14)
	dcol.add_child(_work)
	_tool_scroll = ScrollContainer.new()
	_tool_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tool_scroll.visible = false
	var tcol := VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_scroll.add_child(tcol)
	_tool_hint = UI.wrap(UI.label(tcol, "", 14, UI.ACCENT))
	_tool_hint.visible = false
	_accounts = Accounts.new()
	_accounts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_accounts.changed.connect(func() -> void: _sfx("type"))
	tcol.add_child(_accounts)
	_remote = Remote.new()
	_remote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_remote.changed.connect(func() -> void: _sfx("type"))
	tcol.add_child(_remote)
	_mail = Mail.new()
	_mail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mail.changed.connect(func() -> void: _sfx("type"))
	tcol.add_child(_mail)
	_net = NetMap.new()
	_net.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net.changed.connect(func() -> void: _sfx("type"))
	tcol.add_child(_net)
	_bench = Bench.new()
	_bench.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bench.changed.connect(func() -> void: _sfx("type"))
	tcol.add_child(_bench)
	_backup = Backup.new()
	_backup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_backup.changed.connect(func() -> void:
		_sfx("type")
		Backup.note_ask(current.bk, current.chat))
	tcol.add_child(_backup)
	_wiki = Wiki.new()
	_wiki.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wiki.visible = false
	tcol.add_child(_wiki)
	_msgs = Messages.new()
	_msgs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msgs.visible = false
	_msgs.changed.connect(_on_chat_changed)
	tcol.add_child(_msgs)
	_tool_empty = UI.wrap(UI.label(tcol, "", 15, UI.MUTED))
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_work.add_child(dscroll)
	_work.add_child(_tool_scroll)
	_dscroll = dscroll
	var dwrap := VBoxContainer.new()
	dwrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dwrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dscroll.add_child(dwrap)
	_empty = UI.label(dwrap, "", 20, UI.MUTED)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 8)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dwrap.add_child(_detail)
	_subject = UI.wrap(UI.label(_detail, "", 22, UI.TEXT))  # long subjects ran off phone screens
	_meta = UI.wrap(UI.label(_detail, "", 14, UI.MUTED))
	_body = UI.wrap(UI.label(_detail, "", 16, UI.TEXT))
	_info_title = UI.wrap(UI.label(_detail, "", 13, UI.MUTED))
	var info_box := PanelContainer.new()
	info_box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 10))
	_detail.add_child(info_box)
	_info_scroll = ScrollContainer.new()
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_box.add_child(_info_scroll)
	_info = UI.wrap(UI.label(_info_scroll, "", 13, Color("b8f5c8")))
	_info.add_theme_font_override("font", UI.mono())
	_term_row = HBoxContainer.new()
	_term_row.add_theme_constant_override("separation", 6)
	_detail.add_child(_term_row)
	_term_prompt = UI.label(_term_row, "C:\\>", 13, Color("b8f5c8"))
	_term_prompt.add_theme_font_override("font", UI.mono())
	_term_input = LineEdit.new()
	_term_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_term_input.placeholder_text = "type a command, Enter to run (Esc to leave)"
	_term_input.add_theme_font_override("font", UI.mono())
	_term_input.add_theme_font_size_override("font_size", 13)
	_term_input.add_theme_color_override("font_color", Color("b8f5c8"))
	_term_input.context_menu_enabled = false
	_term_input.text_submitted.connect(run_command)
	_term_input.gui_input.connect(_on_term_key)
	_term_row.add_child(_term_input)
	_touch = DisplayServer.is_touchscreen_available()
	_chip_scroll = ScrollContainer.new()
	_chip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chip_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER  # swipe; no bar
	_detail.add_child(_chip_scroll)
	_term_chips = HBoxContainer.new()
	_term_chips.add_theme_constant_override("separation", 8)
	_chip_scroll.add_child(_term_chips)
	for cmd in TERM_CHIPS:
		var chip := Button.new()
		chip.text = cmd
		chip.focus_mode = Control.FOCUS_NONE
		chip.add_theme_font_override("font", UI.mono())
		chip.add_theme_font_size_override("font_size", 13)
		chip.custom_minimum_size = Vector2(0, 46)
		chip.pressed.connect(run_command.bind(cmd))
		_term_chips.add_child(chip)
	if _touch:
		_term_input.placeholder_text = "tap a command below (swipe for more)"
		_term_input.editable = false
		_term_input.focus_mode = Control.FOCUS_NONE
	_question = UI.wrap(UI.label(_detail, "", 16, UI.ACCENT))
	_opts = VBoxContainer.new()
	_opts.add_theme_constant_override("separation", 6)
	_detail.add_child(_opts)
	_senior_btn = Button.new()
	_senior_btn.focus_mode = Control.FOCUS_NONE
	_senior_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_senior_btn.custom_minimum_size = Vector2(0, 44 if DisplayServer.is_touchscreen_available() else 34)
	_senior_btn.add_theme_font_size_override("font_size", 14)
	_senior_btn.pressed.connect(ask_senior)
	_detail.add_child(_senior_btn)
	_senior_box = PanelContainer.new()
	_senior_box.add_theme_stylebox_override("panel", UI.box(UI.ROW, 6, 10, UI.ACCENT))
	_senior_box.visible = false
	_detail.add_child(_senior_box)
	_senior_label = UI.wrap(UI.label(_senior_box, "", 14, UI.TEXT))
	_feedback = PanelContainer.new()
	_feedback.visible = false
	_detail.add_child(_feedback)
	var fcol := VBoxContainer.new()
	fcol.add_theme_constant_override("separation", 10)
	fcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback.add_child(fcol)
	_feedback_label = UI.wrap(UI.label(fcol, "", 15, UI.TEXT))
	_next_btn = Button.new()
	_next_btn.focus_mode = Control.FOCUS_NONE
	_next_btn.custom_minimum_size = Vector2(0, 50)
	_next_btn.pressed.connect(next_ticket)
	fcol.add_child(_next_btn)
	_other_btn = Button.new()
	_other_btn.text = "A different one instead"
	_other_btn.focus_mode = Control.FOCUS_NONE
	_other_btn.custom_minimum_size = Vector2(0, 44)
	_other_btn.visible = false
	_other_btn.pressed.connect(_practice_new)
	fcol.add_child(_other_btn)
	_guide_btn = Button.new()
	_guide_btn.flat = true
	_guide_btn.focus_mode = Control.FOCUS_NONE
	_guide_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_guide_btn.add_theme_font_size_override("font_size", 15)
	_guide_btn.add_theme_color_override("font_color", UI.ACCENT)
	_guide_btn.pressed.connect(func() -> void: UI.open_guide(_guide_btn.get_meta("anchor", "")))
	_guide_btn.visible = OS.has_feature("web")  # it opens the site's /guide.html in a new tab
	fcol.add_child(_guide_btn)
	_feedback.mouse_filter = Control.MOUSE_FILTER_STOP
	_feedback.gui_input.connect(func(e: InputEvent) -> void:
		# Advance on a tap/click, not on a press that turns into a scroll (or a mouse wheel).
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_press_at = e.global_position
			elif e.global_position.distance_to(_press_at) < 12.0:
				next_ticket())

	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 26)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.position = Vector2(-200, 6)  # sits in the top bar's empty middle
	_toast.size = Vector2(400, 40)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0
	add_child(_toast)


func _relayout() -> void:
	if not _layout:
		return
	var vp := get_viewport_rect().size
	var portrait := vp.y > vp.x  # window shape, not this control's (padding can skew it)
	_layout.vertical = portrait
	_brand.visible = vp.x >= 640  # phones: make room in the top bar for clock, cash, rep and sound
	_top_row.add_theme_constant_override("separation", 18 if vp.x >= 640 else 10)
	_rep_bar.custom_minimum_size.x = 110.0 if vp.x >= 640 else 64.0  # keep the Sound button on screen
	_size_console()
	_toast.position.y = 58.0 if portrait else 6.0  # below the top bar in portrait, in its middle otherwise
	_compact = portrait
	_apply_monitor()
	_apply_view()
	if portrait:  # full-screen queue (see _apply_view)
		_queue_panel.custom_minimum_size = Vector2.ZERO
		_queue_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		_queue_panel.custom_minimum_size = Vector2(minf(380.0, size.x * 0.34), 0)
		_queue_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
