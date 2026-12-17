extends SceneTree
## Practice and shift review test (Day 38). Run: godot --headless -s tools/test_practice.gd (exit code 1 on failure)
## Drives a real desk through every ticket kind: wrong, the same one again, right (or held, then back
## from hold). Practice must never pay, cost reputation, count a ticket or tell the career about it.

const ROUNDS := 12

var fails := 0
var counted := 0   # signals the career listens to
var left := 0


func _initialize() -> void:
	var Tickets = load("res://scripts/tickets.gd")
	var UI = load("res://scripts/ui.gd")
	var Practice = load("res://scripts/practice.gd")
	for k in Tickets.KINDS:
		if not Practice.WHERE.has(k) or not UI.GUIDE_TOPICS.has(k):
			_fail("%s is missing from practice.gd WHERE or ui.gd GUIDE_TOPICS" % k)
	for k in Practice.WHERE:
		if not k in Tickets.KINDS:
			_fail("practice.gd WHERE has an unknown kind: " + k)
	var desk = load("res://scripts/desk.gd").new()
	root.add_child(desk)
	await process_frame
	desk.cash_earned.connect(func(_a, _b): counted += 1)
	desk.ticket_closed.connect(func(_i): counted += 1)
	desk.shift_ended.connect(func(_s): counted += 1)
	desk.practice_left.connect(func(): left += 1)
	var held := 0
	for kind in Tickets.KINDS + ["any"]:
		desk.practice = kind
		desk.start(hash(kind))
		for i in ROUNDS:
			var t: Dictionary = desk.current
			if kind != "any" and t.kind != kind:
				_fail("%s: dealt a %s" % [kind, t.kind])
			var was := _face(t)
			var id: int = t.id
			desk._process(1000.0)  # no clock: nothing breaches
			desk.ask_senior()
			desk._resolve(false, 0)
			desk.next_ticket()
			if is_same(desk.current, t) or _face(desk.current) != was:
				_fail("%s: trying again gave a different ticket" % kind)
			if desk.queue.size() != 1:
				_fail("%s: %d tickets open" % [kind, desk.queue.size()])
			for step in 8:  # through its steps and returns from hold, to the next new ticket
				var c: Dictionary = desk.current
				if step > 0 and c.id != id and not c.get("follow", false) and c.get("step_no", 1) == 1:
					break
				id = c.id
				if c.has("fu") and c.answer == c.options.size() - 1:
					desk._put_on_hold(c)
					c.parked = true
					held += 1
				desk._resolve(true, c.answer)
				var back: bool = c.get("parked", false)
				desk.next_ticket()
				if back:
					if not desk.current.get("follow", false) or desk.current.id != c.id or not desk.waiting.is_empty():
						_fail("%s: a held ticket didn't come straight back" % kind)
					var fu := _face(desk.current)
					desk._resolve(false, 0)
					desk.next_ticket()
					if _face(desk.current) != fu:
						_fail("%s: trying a returned ticket again gave a different one" % kind)
			if not desk.running or desk.current.is_empty():
				_fail("%s: practice stopped" % kind)
				break
		if desk.cash != 0 or desk.rep != 100.0 or desk.solved != 0 or desk.correct != 0 or desk.breaches != 0 or not desk.history.is_empty():
			_fail("%s: practice counted for something" % kind)
		desk.leave_practice()
	if counted > 0:
		_fail("practice told the career about %d things" % counted)
	if left != Tickets.KINDS.size() + 1:
		_fail("Finish didn't end practice each time")
	if held == 0:
		_fail("no practice ticket was ever held")
	# An ordinary shift afterwards: the clock, pay and history are back.
	desk.practice = ""
	desk.start(7)
	desk.current.steps = []
	desk.current.paid = 0
	desk._resolve(true, desk.current.answer)
	desk._spawn({}, false)
	desk._breach(desk.queue[-1])
	if desk.history.size() != 2 or not desk.history[0].ok or desk.history[0].pay <= 0 or desk.history[1].ok or desk.history[0].why == "":
		_fail("the shift's history is wrong: %s" % str(desk.history))
	if desk.cash <= 0 or desk.solved != 1 or counted == 0:
		_fail("an ordinary shift after practice doesn't pay")
	# A linked caller shows what it paid once the outage closes.
	desk._log({"id": 900, "kind": "metoo", "subject": "", "client": "", "explain": ""}, true, "Linked")
	desk._close_linked({"id": 899, "linked": [{"id": 900, "user": "", "pay": 60, "base": 60}]}, true)
	if desk.history[-1].pay != 60:
		_fail("a linked ticket's pay is missing from the review")
	var ShiftLog = load("res://scripts/shift_log.gd")
	var sl = ShiftLog.new()
	root.add_child(sl)
	await process_frame
	sl.open(desk.history)
	print("practice: %d kinds x %d, %d held, %d failure(s)" % [Tickets.KINDS.size() + 1, ROUNDS, held, fails])
	quit(1 if fails > 0 else 0)


## What the player sees of a fresh ticket, and everything its tools judge.
func _face(t: Dictionary) -> String:
	var d := {}
	for k in ["id", "kind", "priority", "client", "user", "subject", "body", "info", "question", "options", "answer", "explain",
			"acct", "rc", "mail", "net", "bench", "bk", "chat", "term"]:
		if k == "id":
			continue
		if t.has(k):
			d[k] = t[k]
	return str(d)


func _fail(msg: String) -> void:
	fails += 1
	if fails <= 20:
		print("FAIL ", msg)
