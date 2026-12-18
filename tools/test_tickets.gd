extends SceneTree
## Ticket sanity test. Run: godot --headless -s tools/test_tickets.gd   (exit code 1 on failure)
## Generates thousands of tickets of every kind and checks the structure is sound, so a broken
## ticket type can never ship. It can't judge technical accuracy; that's the daily fact-check.

const PER_KIND := 500
const REQUIRED := ["kind", "priority", "client", "user", "subject", "body", "info_title", "info", "question", "options", "answer", "explain"]
# Country/city-specific terms that shouldn't appear (the game is global and generic).
const BANNED := ["perth", "nbn", "g'day", ".com.au", "fremantle", "freo", "telstra", "optus"]

# Commands run against every simulated terminal (tickets with "term"); each must print something.
const COMMANDS := ["ipconfig", "ipconfig /all", "ipconfig/all", "ipconfig /renew", "ipconfig /release",
	"ipconfig /bogus", "ping 192.168.1.1", "ping 1.1.1.1", "ping -n 2 1.1.1.1", "ping google.com",
	"ping dc01", "ping 192.168.1.77", "nslookup google.com", "nslookup google.com 8.8.8.8",
	"nslookup 192.168.1.10", "nslookup 1.1.1.1", "nslookup dc01", "tracert 1.1.1.1", "tracert dc01",
	"tracert google.com", "ping 10.0.0.1", "tracert 172.16.5.1", "foo", "help"]

var fails := 0
var follow_ups := 0


func _init() -> void:
	var T = load("res://scripts/tickets.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var g = T.new(rng)
	for kind in T.KINDS:
		var answers := {}
		for i in PER_KIND:
			var t: Dictionary = g.make(kind)
			_check(kind, t)
			_follow_chain(g, kind, t, answers)
			for st in t.get("steps", []):  # a later step held right comes back too (an ISP outage)
				if st.has("fu"):
					var sh: Dictionary = st.duplicate()
					sh.merge({"kind": t.kind, "client": t.client, "user": t.user})
					_follow_chain(g, kind, sh, answers)
			if t.has("options") and t.has("answer") and t.answer >= 0 and t.answer < t.options.size():
				answers[t.options[t.answer]] = true
			if t.has("bk"):
				answers["bk:%s %s" % [t.bk.goal.case, t.bk.goal.mode]] = true
			if t.has("acct"):  # Toolbox work: what has to be done in the tool must vary too
				var gl: Dictionary = t.acct.goal.duplicate()
				gl.erase("sam")
				gl.erase("hold_why")
				answers["acct:" + str(gl)] = true
			for si in t.get("steps", []).size():  # later steps must vary too
				var st: Dictionary = t.steps[si]
				if st.get("options", []) is Array and st.get("answer", -1) is int and st.answer >= 0 and st.answer < st.options.size():
					answers["step%d:%s" % [si, st.options[st.answer]]] = true
		# A ticket type whose right answer never varies is a memory test, not a puzzle.
		if answers.size() < 2:
			_fail(kind, "right answer never changes across %d tickets" % PER_KIND)
	_test_me_too(g)
	if follow_ups == 0:
		_fail("all", "no ticket ever comes back from hold")
	print("tickets: %d kinds x %d (+%d back from hold), %d failure(s)" % [T.KINDS.size(), PER_KIND, follow_ups, fails])
	quit(1 if fails > 0 else 0)


## On hold: only a rightly held ticket comes back, and the follow-up must be doable.
func _follow_chain(g, kind: String, t: Dictionary, answers: Dictionary) -> void:
	var held: Dictionary = t
	for depth in 3:
		if not held.has("fu"):
			break
		if held.answer != held.options.size() - 1:
			_fail(kind, "a ticket that shouldn't be held has a follow-up")
		var fu: Dictionary = g.follow_up(held)
		if fu.is_empty():
			_fail(kind, "follow-up is empty")
			break
		follow_ups += 1
		_check(kind, fu)
		if fu.answer != 0 and not fu.has("fu"):
			_fail(kind, "a follow-up held again must come back again")
		if fu.has("fu") and depth > 0:
			_fail(kind, "follow-ups keep coming back")
		var gl: Dictionary = fu.get("net", {}).get("goal", {})
		answers["fu:" + str(fu.net.get("back", gl.fault) if fu.has("net") else fu.answer)] = true
		held = fu


func _check(kind: String, t: Dictionary) -> void:
	for k in REQUIRED:
		if not t.has(k):
			_fail(kind, "missing field '%s'" % k)
			return
	if t.kind != kind:
		_fail(kind, "kind is '%s'" % t.kind)
	if not (t.priority is int) or t.priority < 1 or t.priority > 4:
		_fail(kind, "priority %s not 1-4" % str(t.priority))
	var opts: Array = t.options
	_check_options(kind, opts, t.answer)
	for k in ["subject", "body", "info", "question", "explain", "client", "user"]:
		if str(t[k]).strip_edges() == "":
			_fail(kind, "empty '%s'" % k)
	var text := " ".join([t.subject, t.body, t.info, t.question, t.explain, t.client, " ".join(opts)]).to_lower()
	text += " " + _check_hints(kind, t, "step 1")
	if t.has("steps"):
		if not t.has("step_name"):
			_fail(kind, "multi-step ticket has no step_name for step 1")
		if not (t.steps is Array) or t.steps.is_empty():
			_fail(kind, "steps is empty")
		else:
			for st in t.steps:
				var keys := ["name", "info_add", "question", "explain"]
				keys.append_array(["options", "answer"])
				for k in keys:
					if not st.has(k):
						_fail(kind, "step missing field '%s'" % k)
						return
				_check_options(kind, st.options, st.answer, st.has("proof"))
				text += " " + " ".join(st.options).to_lower()
				if st.has("net"):
					_check_office(kind, st)
					text += " " + " ".join(st.net.changes + st.net.log + st.net.events).to_lower()
				for k in ["name", "info_add", "question", "explain"]:
					if str(st[k]).strip_edges() == "":
						_fail(kind, "empty step '%s'" % k)
				text += " " + " ".join([st.info_add, st.question, st.explain]).to_lower()
				text += " " + _check_hints(kind, st, st.name)
	if t.has("acct"):
		_check_acct(kind, t)
		for u in t.acct.users:
			text += " " + " ".join([u.name, u.title, u.upn, u.device, u.licence, " ".join(u.groups)]).to_lower()
			for d in u.get("devices", []):
				text += " " + " ".join([d.name, d.about] + d.keys.map(func(k): return k.drive + " " + k.when)).to_lower()
			if t.acct.get("security", false):
				text += " " + " ".join(u.signins + u.sessions + u.auth.map(func(m): return m.text) + u.rules.map(func(r): return r.text)).to_lower()
	if t.has("chat"):  # Toolbox > Messages: every question has an answer; needed ones say what's missing
		var ch: Dictionary = t.chat
		if str(ch.get("with", "")).strip_edges() == "" or not (ch.get("log") is Array) or ch.get("asks", []).is_empty():
			_fail(kind, "chat has no caller, log or questions")
		else:
			for a in ch.asks:
				if str(a.get("q", "")).strip_edges() == "" or str(a.get("a", "")).strip_edges() == "":
					_fail(kind, "chat question or reply is empty")
				if a.get("need", false) and str(a.get("missing", "")).strip_edges() == "":
					_fail(kind, "needed chat question has no 'missing' text")
				text += " " + " ".join([a.q, a.a, a.get("missing", "")]).to_lower()
				if "%s" in a.a or "%d" in a.a:
					_fail(kind, "unfilled placeholder in chat reply")
			for m in ch.log:
				text += " " + str(m.text).to_lower()
	if t.has("rc"):
		_check_rc(kind, t)
		for pc in t.rc.pcs:
			text += " " + " ".join([pc.name, pc.user, pc.cpu]).to_lower()
		for d in t.rc.get("disks", {}).values():
			for o in d.od + d.local:
				text += " " + " ".join([o.name, o.path, o.about]).to_lower()
	if t.has("mail"):
		if t.mail.goal.kind == "where":
			_check_missing(kind, t)
		else:
			_check_mail(kind, t)
		for x in t.mail.msgs:
			text += " " + " ".join([x.from_name, x.from_addr, x.reply_to, x.subject, x.auth, x.links, x.attach, x.note, x.get("status", ""), x.get("detail", "")]).to_lower()
	if t.has("bk"):
		_check_restore(kind, t)
		for f in t.bk.files:
			text += " " + f.name.to_lower()
	if t.has("bench"):
		_check_bench(kind, t)
		for lt in t.bench.laptops:
			text += " " + " ".join([lt.asset, lt.model, lt.cpu, lt.state, lt.notes, lt.user]).to_lower()
	if t.has("net") and t.net.get("mode", "") == "office":  # back from hold: an ISP outage the ISP says is fixed
		_check_back(kind, t)
		text += " " + " ".join(t.net.changes + t.net.log).to_lower()
	elif t.has("net"):
		_check_net(kind, t)
		text += " " + " ".join(t.net.changes).to_lower()
	if t.has("term"):
		var Terminal = load("res://scripts/terminal.gd")
		if not t.has("prompt"):
			_fail(kind, "terminal ticket has no prompt")
		for cmd in COMMANDS:
			var out: String = Terminal.run(cmd, t.term)
			if out.strip_edges() == "":
				_fail(kind, "terminal printed nothing for '%s'" % cmd)
			if "%s" in out or "%d" in out:
				_fail(kind, "unfilled placeholder in terminal output for '%s'" % cmd)
			text += " " + out.to_lower()
		for st in t.get("steps", []):  # a verify step heals the network: the proving tests must pass
			if st.has("term_fault"):
				var net: Dictionary = t.term.duplicate()
				net.fault = st.term_fault
				for cmd in COMMANDS:
					if Terminal.run(cmd, net.duplicate()).strip_edges() == "":
						_fail(kind, "healed terminal printed nothing for '%s'" % cmd)
				Terminal.run("ipconfig /renew", net)
				var proof: String = Terminal.run("nslookup google.com", net) + Terminal.run("ping 1.1.1.1", net) + Terminal.run("tracert 1.1.1.1", net)
				if net.fault != "ok" or "169.254" in Terminal.run("ipconfig", net) or "failed" in proof or "timed out" in proof.to_lower():
					_fail(kind, "network still broken after the fix (%s)" % st.term_fault)
	if t.has("term"):
		_check_proof(kind, t)
	for b in BANNED:
		if b in text:
			_fail(kind, "region-specific term '%s'" % b)
	if "%" in text.replace("%%", "") and ("%s" in text or "%d" in text):
		_fail(kind, "unfilled format placeholder")


## Ask a Senior: every ticket and every later step has three non-empty hints, and a hint that names
## an answer to pick must name one of that step's options. Returns the hints' text (lower case).
func _check_hints(kind: String, t: Dictionary, where: String) -> String:
	var h = t.get("hints", null)
	if not (h is Array) or h.size() != 3:
		_fail(kind, "%s: needs exactly 3 Ask a Senior hints" % where)
		return ""
	for x in h:
		if not (x is String) or x.strip_edges() == "":
			_fail(kind, "%s: empty hint" % where)
			return ""
	var last: String = h[2]
	if last.begins_with("Pick \""):
		var said := last.trim_prefix("Pick \"").trim_suffix("\".")
		if not said in t.options:
			_fail(kind, "%s: hint names an option that isn't there: %s" % [where, said])
		elif t.options.find(said) != t.answer:
			_fail(kind, "%s: hint points at a wrong answer: %s" % [where, said])
	return " ".join(h).to_lower()


## Toolbox > Network Map tickets: Done / Hold; doing what the fault needs must pass (and the other
## close must not), the untouched network must fail both ways, and every harmful action must be caught.
func _check_net(kind: String, t: Dictionary) -> void:
	var N = load("res://scripts/netmap.gd")
	var n: Dictionary = t.net
	var goal: Dictionary = n.goal
	if t.options.size() != 2 or t.answer != (1 if goal.hold else 0):
		_fail(kind, "net options must be Done / Hold, answer matching goal.hold")
	var tm: Dictionary = N.mfp_in(n, goal.mfp)
	var other: Dictionary = N.mfp_in(n, goal.other)
	var clean: bool = goal.fault == "clean"  # back from the vendor's visit and already fixed: check, then Done
	if tm.is_empty() or other.is_empty() or not N.printing(other) or N.printing(tm) != clean:
		_fail(kind, "net: the target must be broken and the other printer working")
		return
	if not goal.mfp in t.body:
		_fail(kind, "net: body doesn't name the broken printer")
	if (N.check(n, false).is_empty() and not clean) or N.check(n, true).is_empty():
		_fail(kind, "net: untouched network judged right")
	var fix: Array = {"job": [["cancel"]], "paused": [["resume"]], "ip": [["port", goal.new_ip], ["reserve"]],
		"cable": [["cable"]], "toner_spare": [["spare"]], "toner_order": [["order"]], "fuser": [["service"]],
		"delivered": [["fit"]], "wrong_toner": [["return"]], "clean": []}[goal.fault]
	if n.has("delivery") != (goal.fault in ["delivered", "wrong_toner"]) or (goal.fault == "wrong_toner" and n.delivery.colour == "black"):
		_fail(kind, "net: the delivered toner doesn't match the case")
	if goal.fault == "toner_spare" and not n.spare or goal.fault == "toner_order" and n.spare:
		_fail(kind, "net: spare toner doesn't match the case")
	var ok: Dictionary = n.duplicate(true)
	for f in fix:
		N.apply(ok, f[0], goal.mfp, f[1] if f.size() > 1 else null)
	if not N.check(ok, goal.hold).is_empty() or N.check(ok, not goal.hold).is_empty():
		_fail(kind, "net: the right fix doesn't pass (%s): %s" % [goal.fault, str(N.check(ok, goal.hold))])
		return
	if not goal.hold and not N.printing(N.mfp_in(ok, goal.mfp)):
		_fail(kind, "net: not printing after the fix")
	if goal.fault == "ip":  # the port alone isn't enough
		var half: Dictionary = n.duplicate(true)
		N.apply(half, "port", goal.mfp, goal.new_ip)
		if N.check(half, false).is_empty():
			_fail(kind, "net: missing DHCP reservation wasn't caught")
	var bad: Array = [["spooler", "PRINT01"], ["port", goal.mfp, "192.168.10.%d" % (60 if goal.fault != "ip" else 51)],
		["port", goal.other, "192.168.10.99"], ["order", goal.other], ["service", goal.other]]
	if not goal.fault.begins_with("toner") and goal.fault != "delivered":  # once fitted, a spare for the cupboard is fine
		bad.append(["order", goal.mfp])
	if goal.fault != "fuser":
		bad.append(["service", goal.mfp])
	if n.has("delivery") and goal.fault != "wrong_toner":
		bad.append(["return", goal.mfp])
	for b in bad:  # each harmful action on top of the right fix must fail
		var w: Dictionary = n.duplicate(true)
		for f in fix:
			N.apply(w, f[0], goal.mfp, f[1] if f.size() > 1 else null)
		N.apply(w, b[0], b[1], b[2] if b.size() > 2 else null)
		if N.check(w, goal.hold).is_empty():
			_fail(kind, "net: harmful %s wasn't caught (%s)" % [str(b), goal.fault])
	if goal.fault == "delivered":  # ordering more instead of fitting the delivery is wrong; a spare once it's fitted is fine
		var o: Dictionary = n.duplicate(true)
		N.apply(o, "order", goal.mfp)
		if N.check(o, false).is_empty() or N.check(o, true).is_empty():
			_fail(kind, "net: ordering instead of fitting the delivery wasn't caught")
		N.apply(o, "fit", goal.mfp)
		var p: Dictionary = n.duplicate(true)
		N.apply(p, "fit", goal.mfp)
		N.apply(p, "order", goal.mfp)
		if not N.check(p, false).is_empty():
			_fail(kind, "net: a spare ordered after fitting the delivery was judged wrong")
	if goal.fault == "wrong_toner":  # trying to fit the wrong colour changes nothing
		var x: Dictionary = n.duplicate(true)
		N.apply(x, "fit", goal.mfp)
		if N.printing(N.mfp_in(x, goal.mfp)):
			_fail(kind, "net: the wrong toner fitted")
	for a in ["bounce", "cable", "spare", "fit"]:  # harmless checks on the other printer change nothing
		var h: Dictionary = n.duplicate(true)
		for f in fix:
			N.apply(h, f[0], goal.mfp, f[1] if f.size() > 1 else null)
		N.apply(h, a, goal.other)
		if not N.check(h, goal.hold).is_empty():
			_fail(kind, "net: harmless %s was judged wrong" % a)


## Network Map, office mode (the fix step of an "internet is down" ticket): Fixed / Hold; the right fix
## must pass (and the other close must not), the untouched network and half-fixes must fail, every
## harmful action on top of the fix must be caught and harmless checks must not count against you.
func _check_office(kind: String, st: Dictionary) -> void:
	var O = load("res://scripts/netmap_office.gd")
	var n: Dictionary = st.net
	var goal: Dictionary = n.goal
	var key: String = "%s%d" % [goal.fault, goal.sub]
	if st.options.size() != 2 or st.answer != (1 if goal.hold else 0):
		_fail(kind, "office: options must be Fixed / Hold, answer matching goal.hold")
	if O.why_not(n) == "" and not goal.hold:
		_fail(kind, "office: the network starts out working (%s)" % key)
	if O.check(n, false).is_empty() or O.check(n, true).is_empty():
		_fail(kind, "office: untouched network judged right (%s)" % key)
	var fix: Array = {"dns0": ["set_fwd"], "dns1": ["allow_dns"], "wan0": ["isp_fault"], "wan1": ["modem_check"],
		"dhcp0": ["start_dhcp", "recovery"], "dhcp1": ["authorize"]}[key]
	if key == "wan0" and n.backup:
		fix.append("failover")
	var ok: Dictionary = n.duplicate(true)
	for f in fix:
		O.apply(ok, f, "")
	if not O.check(ok, goal.hold).is_empty() or O.check(ok, not goal.hold).is_empty():
		_fail(kind, "office: the right fix doesn't pass (%s): %s" % [key, str(O.check(ok, goal.hold))])
		return
	if not goal.hold and O.why_not(ok) != "":
		_fail(kind, "office: still broken after the fix (%s)" % key)
	if fix.size() > 1:  # every part of a multi-part fix is needed
		for skip in fix:
			var half: Dictionary = n.duplicate(true)
			for f in fix:
				if f != skip:
					O.apply(half, f, "")
			if O.check(half, goal.hold).is_empty():
				_fail(kind, "office: skipping %s wasn't caught (%s)" % [skip, key])
	var bad: Array = [["factory", ""], ["scope_dns", ""]]
	for r in n.rules:
		bad.append(["rule_off", r.name])
	if key != "wan0":
		bad.append(["isp_fault", ""])
	if goal.fault != "wan":
		bad.append(["failover", ""])
	for b in bad:
		var w: Dictionary = n.duplicate(true)
		for f in fix:
			O.apply(w, f, "")
		O.apply(w, b[0], b[1])
		if O.check(w, goal.hold).is_empty():
			_fail(kind, "office: harmful %s wasn't caught (%s)" % [str(b), key])
	var harmless: Array = ["restart_fw", "clear_cache", "modem_check", "authorize"]
	if not goal.hold and goal.fault != "dns":
		harmless.append("set_fwd")
	for a in harmless:
		var h: Dictionary = n.duplicate(true)
		for f in fix:
			O.apply(h, f, "")
		O.apply(h, a, "")
		if not O.check(h, goal.hold).is_empty():
			_fail(kind, "office: harmless %s was judged wrong (%s): %s" % [a, key, str(O.check(h, goal.hold))])
	if key == "wan1" and n.backup:  # running on the backup with the modem still dark isn't fixed
		var bk: Dictionary = n.duplicate(true)
		O.apply(bk, "failover", "")
		if O.check(bk, false).is_empty():
			_fail(kind, "office: failover alone accepted for a powerless modem")
	var cheat: Dictionary = n.duplicate(true)  # disabling the culprit rule works, but isn't the fix
	if key == "dns1":
		O.apply(cheat, "rule_off", "Servers: HTTPS out only")
		if O.check(cheat, false).is_empty():
			_fail(kind, "office: disabling the lockdown rule was accepted")


## Back from hold, an ISP outage (Tickets._follow_network): the right finish passes (and the other close
## doesn't), the untouched network fails unless there's nothing to do, skipping any part is caught, the
## harmful moves are caught and harmless checks aren't.
func _check_back(kind: String, t: Dictionary) -> void:
	var O = load("res://scripts/netmap_office.gd")
	var n: Dictionary = t.net
	var hold: bool = n.goal.hold
	var key: String = n.back
	if t.options.size() != 2 or t.answer != (1 if hold else 0) or hold != (key == "still"):
		_fail(kind, "back: options must be Fixed / Hold, answer matching the case (%s)" % key)
	if not n.backup and n.on_wan2:
		_fail(kind, "back: on a backup link the site doesn't have")
	var fix: Array = {"restored": [], "modem": ["modem_cycle"], "still": ["modem_cycle", "isp_still"]}[key]
	if n.backup and key != "still":
		fix.append("failback")
	if O.check(n, not hold).is_empty():
		_fail(kind, "back: untouched network closed the wrong way judged right (%s)" % key)
	if not fix.is_empty() and O.check(n, hold).is_empty():
		_fail(kind, "back: untouched network judged right (%s)" % key)
	var ok: Dictionary = n.duplicate(true)
	for f in fix:
		O.apply(ok, f, "")
	if not O.check(ok, hold).is_empty() or O.check(ok, not hold).is_empty():
		_fail(kind, "back: the right finish doesn't pass (%s): %s" % [key, str(O.check(ok, hold))])
		return
	if not hold and O.why_not(ok) != "":
		_fail(kind, "back: still broken after the fix (%s)" % key)
	if key == "still" and O.wan1_up(ok):
		_fail(kind, "back: WAN1 came up when the ISP's fix didn't reach the site")
	for skip in fix:  # every part is needed
		var half: Dictionary = n.duplicate(true)
		for f in fix:
			if f != skip:
				O.apply(half, f, "")
		if O.check(half, hold).is_empty():
			_fail(kind, "back: skipping %s wasn't caught (%s)" % [skip, key])
	if key == "still":  # telling the ISP before the power cycle they ask for doesn't count
		var early: Dictionary = n.duplicate(true)
		O.apply(early, "isp_still", "")
		O.apply(early, "modem_cycle", "")
		if O.check(early, true).is_empty():
			_fail(kind, "back: reporting before the power cycle was accepted")
	var bad: Array = [["factory", ""], ["scope_dns", ""]]
	for r in n.rules:
		bad.append(["rule_off", r.name])
	if key != "still":
		bad.append(["isp_still", ""])
	elif n.backup:
		bad.append(["failback", ""])
	for b in bad:
		var w: Dictionary = n.duplicate(true)
		for f in fix:
			O.apply(w, f, "")
		O.apply(w, b[0], b[1])
		if O.check(w, hold).is_empty():
			_fail(kind, "back: harmful %s wasn't caught (%s)" % [str(b), key])
	for a in ["restart_fw", "clear_cache", "modem_check", "modem_cycle"]:
		var h: Dictionary = n.duplicate(true)
		for f in fix:
			O.apply(h, f, "")
		O.apply(h, a, "")
		if not O.check(h, hold).is_empty():
			_fail(kind, "back: harmless %s was judged wrong (%s): %s" % [a, key, str(O.check(h, hold))])


## Toolbox > Accounts tickets: options are Done / Hold; the goal must be reachable in the tool and
## the solved directory must pass Accounts.check (and the untouched one must not, unless it's a hold).
func _check_acct(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var a: Dictionary = t.acct
	for k in ["users", "orig", "groups", "goal"]:
		if not a.has(k):
			_fail(kind, "acct missing '%s'" % k)
			return
	if t.options.size() != 2 or t.answer != (1 if a.goal.hold else 0):
		_fail(kind, "acct options must be Done / Hold, answer matching goal.hold")
	var sams := {}
	for u in a.users:
		if sams.has(u.sam):
			_fail(kind, "duplicate username %s" % u.sam)
		sams[u.sam] = true
		for g in u.groups:
			if not g in a.groups:
				_fail(kind, "user in unknown group %s" % g)
	if not sams.has(a.goal.sam):
		_fail(kind, "target user not in the directory")
	for g in a.goal.add:
		if not g in a.groups:
			_fail(kind, "goal group %s not offered" % g)
	# Untouched: Hold is right only when the goal is to hold, Done never is.
	if A.check(a, true).is_empty() != a.goal.hold or A.check(a, false).is_empty():
		_fail(kind, "untouched directory judged wrongly")
	var b: Dictionary = a.duplicate(true)
	if a.get("leaver", false):
		_check_leaver(kind, t)
	elif a.get("mailbox", false):
		_check_mailbox(kind, t)
	elif a.get("phone", false):
		_check_phone(kind, t)
	elif not a.goal.hold:  # do exactly what the goal asks, then Done must pass and Hold must not
		for u in b.users:
			if u.sam == a.goal.sam:
				if a.goal.unlock:
					u.locked = false
				u.reset = a.goal.reset
				u.must_change = a.goal.must_change
				for g in a.goal.add:
					u.groups.append(g)
				if a.goal.get("revoke", false):
					u.revoked = true
					u.sessions = []
				u.auth = u.get("auth", []).filter(func(m): return not m.id in a.goal.get("remove", []))
				u.rules = u.get("rules", []).filter(func(r): return not r.id in a.goal.get("drop", []))
				if a.goal.get("key", "") != "":
					u.read = [a.goal.key]
		for u in b.users:  # licence tickets: free the leaver's first, then assign
			if u.sam == a.goal.get("free", ""):
				u.licence = "None"
		for u in b.users:
			if u.sam == a.goal.sam and a.goal.has("licence"):
				if A.spare(b, a.goal.licence) < 1:
					_fail(kind, "no spare %s even after freeing the leaver's" % a.goal.licence)
				u.licence = a.goal.licence
		if not A.check(b, false).is_empty() or A.check(b, true).is_empty():
			_fail(kind, "solved directory doesn't pass: %s" % str(A.check(b, false)))
	if a.get("lockout", false):
		_check_lockout(kind, t)
	if a.get("security", false):
		_check_security(kind, a)
	if a.get("bitlocker", false):
		_check_bitlocker(kind, t)
	if a.goal.has("licence"):
		_check_licence(kind, a)
	# Touching a colleague is always wrong.
	var c: Dictionary = a.duplicate(true)
	for u in c.users:
		if u.sam != a.goal.sam:
			u.must_change = true
			break
	if A.check(c, a.goal.hold).is_empty():
		_fail(kind, "changing another user wasn't caught")


## BitLocker tickets: exactly one key (the caller's) may start with the ID on their screen, it must exist
## only when the ticket is doable, and reading out any other key (or any key on a hold) must be caught.
func _check_bitlocker(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var a: Dictionary = t.acct
	var goal: Dictionary = a.goal
	var said := false  # Day 19: the caller reads the key ID out on the Messages tab, and asking for it is needed
	for q in t.get("chat", {}).get("asks", []):
		if a.screen in q.a and (q.need or goal.hold):
			said = true
	if a.screen.length() != 8 or not said:
		_fail(kind, "bitlocker: the caller can't tell you the screen's key ID on the Messages tab")
	var matches: Array = []
	for u in a.users:
		for d in u.devices:
			for k in d.keys:
				if k.id.begins_with(a.screen):
					matches.append(k.id)
				if k.pwd.split("-").size() != 8:
					_fail(kind, "bitlocker: recovery password isn't 8 blocks")
				for b in k.pwd.split("-"):
					if b.length() != 6 or int(b) % 11 != 0:
						_fail(kind, "bitlocker: block %s isn't a valid recovery block" % b)
	if goal.key == "":
		if not goal.hold:
			_fail(kind, "bitlocker: no key to read but not a hold")
		if not matches.is_empty():
			_fail(kind, "bitlocker: a key matches the screen on a no-key ticket")
	elif matches != [goal.key]:
		_fail(kind, "bitlocker: %d keys match the screen (want just the caller's)" % matches.size())
	for u in a.users:
		for d in u.devices:
			for k in d.keys:
				if k.id == goal.key and goal.hold == false:
					continue
				var w: Dictionary = a.duplicate(true)
				for x in w.users:
					if x.sam == goal.sam and goal.key != "" and not goal.hold:
						x.read = [goal.key]
				for x in w.users:
					if x.sam == u.sam:
						x.read.append(k.id)
				if A.check(w, goal.hold).is_empty():
					_fail(kind, "bitlocker: reading out key %s wasn't caught" % k.id.substr(0, 8))


## Licence tickets: the stock must match the case (spare / leaver / buy), and every other licence for
## the starter, or taking one from someone still working there, must be caught.
func _check_licence(kind: String, a: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var goal: Dictionary = a.goal
	var spare: int = A.spare(a, goal.licence)
	if (spare > 0) == (goal.hold or goal.free != ""):
		_fail(kind, "licence stock doesn't match the case")
	var tier: int = -1
	for i in a.skus.size():
		if a.skus[i].name == goal.licence:
			tier = i
	for i in a.skus.size():
		var s: Dictionary = a.skus[i]
		if A.spare(a, s.name) < 0:
			_fail(kind, "more %s in use than owned" % s.name)
		if i > tier and spare == 0 and A.spare(a, s.name) > 0:
			_fail(kind, "a higher licence is spare when the needed one isn't (two right answers)")
	if not goal.hold:  # switching off the onboarding password change must be caught
		var w: Dictionary = a.duplicate(true)
		for u in w.users:
			if u.sam == goal.free:
				u.licence = "None"
			if u.sam == goal.sam:
				u.licence = goal.licence
				u.must_change = false
		if A.check(w, false).is_empty():
			_fail(kind, "turning off the starter's password change wasn't caught")
	for u in a.users:
		if u.sam == goal.free and (u.licence != goal.licence or not u.has("left")):
			_fail(kind, "leaver doesn't hold the needed licence")
		if u.sam != goal.free and u.has("left"):
			_fail(kind, "unexpected leaver")
	for s in a.skus:  # the starter on any other licence is wrong
		if s.name == goal.licence:
			continue
		var w: Dictionary = a.duplicate(true)
		for u in w.users:
			if u.sam == goal.sam:
				u.licence = s.name
		if A.check(w, false).is_empty() or A.check(w, true).is_empty():
			_fail(kind, "wrong licence %s wasn't caught" % s.name)
	for u in a.users:  # taking it from someone who still works there is wrong
		if u.sam != goal.sam and u.sam != goal.free and u.licence == goal.licence:
			var w: Dictionary = a.duplicate(true)
			for x in w.users:
				if x.sam == u.sam:
					x.licence = "None"
				if x.sam == goal.sam:
					x.licence = goal.licence
			if A.check(w, false).is_empty():
				_fail(kind, "taking a colleague's licence wasn't caught")


## Toolbox > Imaging Bench tickets: Done / Hold; exactly one laptop is fit to go out (none when it's a
## hold), and the faults are really there. The right set-up must pass, and resetting any unfit laptop,
## the wrong tag or user, skipping diagnostics, or never resetting must each be caught.
func _check_bench(kind: String, t: Dictionary) -> void:
	var B = load("res://scripts/bench.gd")
	var T = load("res://scripts/tickets.gd")
	var b: Dictionary = t.bench
	var goal: Dictionary = b.goal
	var lap: Dictionary = T.wiki_page(t.client).laptops
	if t.options.size() != 2 or t.answer != (1 if goal.hold else 0):
		_fail(kind, "bench options must be Done / Hold, answer matching goal.hold")
	if goal.need_ram != (lap.heavy_ram if goal.dept == lap.heavy else lap.ram) or goal.tag != lap.tag or b.tags[0] != lap.tag or b.tags[1] != lap.shared_tag:
		_fail(kind, "bench: RAM need or tags don't match the Client Wiki")
	if not t.user in b.people or goal.user != t.user:
		_fail(kind, "bench: the user isn't on the assign list")
	var fit: Array = []
	for lt in b.laptops:
		var bad := []
		if lt.edition != "Windows 11 Pro":
			bad.append("home")
		if lt.ram < goal.need_ram:
			bad.append("ram")
		if "Reserved for" in lt.notes:
			bad.append("reserved")
			if lt.for_who == t.user:
				_fail(kind, "bench: laptop reserved for the user themselves")
		if "HR" in lt.notes:
			bad.append("hrhold")
		if lt.battery < 80:
			bad.append("battery")
		if lt.fault == "" and not bad.is_empty() or lt.fault != "" and bad != [lt.fault]:
			_fail(kind, "bench: %s's fault '%s' doesn't match its specs %s" % [lt.asset, lt.fault, str(bad)])
		if lt.fault == "":
			fit.append(lt.asset)
	if goal.hold != fit.is_empty() or (not goal.hold and (fit.size() != 1 or fit[0] != goal.asset)):
		_fail(kind, "bench: need exactly one fit laptop (the goal) unless it's a hold")
	if B.check(b, true).is_empty() != goal.hold or B.check(b, false).is_empty():
		_fail(kind, "bench: untouched bench judged wrongly")
	var namesake: String = b.people[1]
	var right := {"registered": true, "tag": goal.tag, "user": goal.user}
	for lt_i in b.laptops.size():  # resetting any unfit laptop must be caught
		if b.laptops[lt_i].asset == goal.asset:
			continue
		var c: Dictionary = b.duplicate(true)
		c.laptops[lt_i].diag = true
		c.laptops[lt_i].resets.append(right.duplicate())
		if B.check(c, goal.hold).is_empty() or B.check(c, not goal.hold).is_empty():
			_fail(kind, "bench: resetting unfit %s wasn't caught" % c.laptops[lt_i].asset)
	if goal.hold:
		return
	var gi := -1
	for i in b.laptops.size():
		if b.laptops[i].asset == goal.asset:
			gi = i
	var ok: Dictionary = b.duplicate(true)
	ok.laptops[gi].diag = true
	ok.laptops[gi].resets.append(right.duplicate())
	if not B.check(ok, false).is_empty() or B.check(ok, true).is_empty():
		_fail(kind, "bench: the right set-up doesn't pass: %s" % str(B.check(ok, false)))
	for wrong in [{"registered": false, "tag": "", "user": ""}, {"registered": true, "tag": "", "user": goal.user},
			{"registered": true, "tag": lap.shared_tag, "user": goal.user}, {"registered": true, "tag": goal.tag, "user": namesake},
			{"registered": true, "tag": goal.tag, "user": ""}]:
		var c: Dictionary = b.duplicate(true)
		c.laptops[gi].diag = true
		c.laptops[gi].resets.append(wrong)
		if B.check(c, false).is_empty():
			_fail(kind, "bench: wrong reset %s wasn't caught" % str(wrong))
	var nodiag: Dictionary = b.duplicate(true)
	nodiag.laptops[gi].resets.append(right.duplicate())
	if B.check(nodiag, false).is_empty():
		_fail(kind, "bench: skipping diagnostics wasn't caught")


## Toolbox > Remote Control tickets: Done / Hold; the right install must pass, nothing must fail,
## and installing on the wrong PC, the wrong model or arch, or the ad must each be caught.
func _check_rc(kind: String, t: Dictionary) -> void:
	if t.rc.has("disk"):
		_check_disk(kind, t)
		return
	var R = load("res://scripts/remote.gd")
	var r: Dictionary = t.rc
	var goal: Dictionary = r.goal
	if t.options.size() != 2 or t.answer != (1 if goal.hold else 0):
		_fail(kind, "rc options must be Done / Hold, answer matching goal.hold")
	var with_dev: Array = r.pcs.filter(func(pc: Dictionary) -> bool: return pc.has_device)
	if with_dev.size() != 1 or with_dev[0].name != goal.pc or with_dev[0].user != t.user or with_dev[0].arch != goal.arch:
		_fail(kind, "rc: the scanner must be on the caller's PC only, matching goal")
	var m: Dictionary = {}
	for x in r.models:
		if x.model == goal.model:
			m = x
	if m.is_empty() or m.pid != r.device.pid:
		_fail(kind, "rc: device PID doesn't match the goal model")
		return
	if goal.hold != (not goal.arch in m.archs):
		_fail(kind, "rc: hold must mean no driver for this arch")
	if R.check(r, true).is_empty() != goal.hold or R.check(r, false).is_empty():
		_fail(kind, "rc: untouched PC judged wrongly")
	var right := "%s|%s" % [goal.model, goal.arch]
	var bad: Array = [{"pc": goal.pc, "pkg": "fixer"}]
	for pc in r.pcs:
		if pc.name != goal.pc:
			bad.append({"pc": pc.name, "pkg": "%s|%s" % [goal.model, pc.arch]})
	for x in r.models:
		for a in x.archs:
			if "%s|%s" % [x.model, a] != right:
				bad.append({"pc": goal.pc, "pkg": "%s|%s" % [x.model, a]})
	for b in bad:  # each wrong install alone (plus the right one when there is one) must fail
		var c: Dictionary = r.duplicate(true)
		c.installs = [b] if goal.hold else [b, {"pc": goal.pc, "pkg": right}]
		if R.check(c, goal.hold).is_empty():
			_fail(kind, "rc: wrong install %s wasn't caught" % str(b))
	if not goal.hold:
		var ok: Dictionary = r.duplicate(true)
		ok.installs = [{"pc": goal.pc, "pkg": right}]
		if not R.check(ok, false).is_empty() or R.check(ok, true).is_empty():
			_fail(kind, "rc: right install doesn't pass: %s" % str(R.check(ok, false)))


## Toolbox > Mail Console tickets: Done / Hold; doing exactly what the goal needs must pass, and every
## action the goal forbids, skipping a must-do, or acting on another email must each be caught.
func _check_mail(kind: String, t: Dictionary) -> void:
	var M = load("res://scripts/mail.gd")
	var m: Dictionary = t.mail
	var goal: Dictionary = m.goal
	var hold: bool = goal.kind == "hold"
	if t.options.size() != 2 or t.answer != (1 if hold else 0):
		_fail(kind, "mail options must be Done / Hold, answer matching the goal")
	var target: Dictionary = M._msg_in(m.msgs, goal.id)
	if target.is_empty() or target.recips[0].name != t.user or not target.subject in t.body:
		_fail(kind, "mail: reported message missing or not the caller's")
		return
	var subjects := {}
	for x in m.msgs:
		if subjects.has(x.subject):
			_fail(kind, "mail: two messages share a subject")
		subjects[x.subject] = true
	var quar: bool = target.recips.any(func(r: Dictionary) -> bool: return r.folder == "Quarantine")
	if goal.release and (not quar or goal.kind != "legit"):
		_fail(kind, "mail: release goal without a quarantined legit copy")
	var musts: Array = ["purge"] if goal.kind == "phish" else []
	if goal.release:
		musts.append("release")
	var oks: Array = []
	var bads: Array = []
	for k in goal.blocks:
		var need: int = goal.blocks[k][0]
		if need == 1:
			musts.append(k)
		elif need == -1:
			bads.append(k)
		elif k != "url" or target.url_host != "":
			oks.append(k)
		if need != 0 and str(goal.blocks[k][1]).strip_edges() == "":
			_fail(kind, "mail: block rule %s has no reason" % k)
		if need == 1 and k == "url" and target.url_host == "":
			_fail(kind, "mail: must block a link that isn't there")
	if goal.kind == "legit":
		bads.append("purge")
	if goal.kind == "phish" and quar:
		bads.append("release")
	if hold:
		musts.clear()
		oks.clear()
		bads = ["purge", "addr", "domain"] + (["url"] if target.url_host != "" else []) + (["release"] if quar else [])
	var run := func(acts: Array, held: bool, on_id := -1) -> Array:
		var c: Dictionary = m.duplicate(true)
		var node = M.new()
		node.mail = c
		node.selected = goal.id if on_id < 0 else on_id
		for a in acts:
			node.act(a)
		node.free()
		return M.check(c, held)
	# Untouched: right only when nothing needs doing
	if run.call([], hold).is_empty() != musts.is_empty():
		_fail(kind, "mail: untouched console judged wrongly")
	if not hold and run.call([], true).is_empty():
		_fail(kind, "mail: holding a clear-cut email wasn't caught")
	if hold and run.call([], false).is_empty():
		_fail(kind, "mail: marking a hold done wasn't caught")
	var right: Array = run.call(musts, hold)
	if not right.is_empty():
		_fail(kind, "mail: doing it right doesn't pass: %s" % str(right))
	if not run.call(musts + oks, hold).is_empty():
		_fail(kind, "mail: optional blocks were judged wrong")
	for k in musts:
		var less: Array = musts.filter(func(x: String) -> bool: return x != k)
		if run.call(less, hold).is_empty():
			_fail(kind, "mail: skipping %s wasn't caught" % k)
	for k in bads:
		if run.call(musts + [k], hold).is_empty():
			_fail(kind, "mail: doing %s wasn't caught" % k)
	for x in m.msgs:  # acting on another email is always wrong
		if x.id != goal.id:
			var c: Dictionary = m.duplicate(true)
			var node = M.new()
			node.mail = c
			node.selected = goal.id
			for a in musts:
				node.act(a)
			node.selected = x.id
			node.act("addr")
			node.free()
			if M.check(c, hold).is_empty():
				_fail(kind, "mail: acting on another email wasn't caught")


## Day 31: a missing email (Mail Console + Messages). Doing exactly the right thing passes (release
## if quarantined, hear the needed chat lines, Done or Hold to match); each wrong move is caught: the
## wrong close, an allow entry, a block, deleting it, skipping the release or a needed line, and every
## wrong thing told to the caller.
func _check_missing(kind: String, t: Dictionary) -> void:
	var M = load("res://scripts/mail.gd")
	var Msg = load("res://scripts/messages.gd")
	var m: Dictionary = t.mail
	var goal: Dictionary = m.goal
	if t.options.size() != 2 or t.answer != (1 if goal.hold else 0) or goal.hold != (goal.case in ["dmarc", "never", "still"]):
		_fail(kind, "missing: options must be Done / Hold, answer matching the case")
	var target: Dictionary = M._msg_in(m.msgs, goal.id)
	if (goal.case == "never") != target.is_empty():
		_fail(kind, "missing: the email must be in the trace unless it never reached us")
		return
	if not target.is_empty() and (target.recips[0].name != t.user or not target.subject in t.info or not target.has("status")):
		_fail(kind, "missing: traced email isn't the caller's, or has no status")
	if goal.case == "never" and goal.id != -1:
		_fail(kind, "missing: never-arrived goal points at a message")
	var subjects := {}
	for x in m.msgs:
		if (subjects.has(x.subject) and not x.get("same", false) and not subjects[x.subject]) or not x.has("status") or not x.has("detail"):
			_fail(kind, "missing: duplicate subject or no trace status")
		subjects[x.subject] = subjects.get(x.subject, false) or x.get("same", false)  # Day 32: a resent email shares its subject with the refused copy
	if goal.release != (goal.case == "quar"):
		_fail(kind, "missing: release goal doesn't match the case")
	var tells := 0
	for a in t.chat.asks:
		if a.has("tell"):
			if a.need != (a.tell == goal.case) or a.has("wrong") == a.need:
				_fail(kind, "missing: tell '%s' judged wrongly" % a.tell)
			if a.need:
				tells += 1
	if tells != 1:
		_fail(kind, "missing: exactly one right thing to tell them (%d)" % tells)
	var musts: Array = ["release"] if goal.release else []
	var run := func(acts: Array, held: bool, hear: Array, on_id := -2) -> Array:
		var c: Dictionary = m.duplicate(true)
		var node = M.new()
		node.mail = c
		node.selected = goal.id if on_id == -2 else on_id
		for a in acts:
			node.act(a)
		node.free()
		var ch: Dictionary = t.chat.duplicate(true)
		for i in hear:
			ch.asks[i].asked = true
			ch.asks[i].heard = true
		return M.check(c, held) + Msg.check(ch)
	var need: Array = []
	var wrong: Array = []
	for i in t.chat.asks.size():
		if t.chat.asks[i].need:
			need.append(i)
		elif t.chat.asks[i].has("wrong"):
			wrong.append(i)
	var right: Array = run.call(musts, goal.hold, need)
	if not right.is_empty():
		_fail(kind, "missing: doing it right doesn't pass: %s" % str(right))
	if run.call(musts, not goal.hold, need).is_empty():
		_fail(kind, "missing: the wrong close (Done / Hold) wasn't caught")
	for i in need:
		if run.call(musts, goal.hold, need.filter(func(x: int) -> bool: return x != i)).is_empty():
			_fail(kind, "missing: skipping a needed chat line wasn't caught")
	for i in wrong:
		if run.call(musts, goal.hold, need + [i]).is_empty():
			_fail(kind, "missing: telling them something wrong wasn't caught")
	if goal.release and run.call([], goal.hold, need).is_empty():
		_fail(kind, "missing: leaving it in quarantine wasn't caught")
	if not target.is_empty():
		for k in ["allow", "addr", "domain"] + (["purge"] if goal.case in ["junk", "other", "inbox"] else []):
			if run.call(musts + [k], goal.hold, need).is_empty():
				_fail(kind, "missing: doing %s wasn't caught" % k)
	for x in m.msgs:  # acting on another email is always wrong (after doing the right thing)
		if x.id != goal.id:
			var c: Dictionary = m.duplicate(true)
			var node = M.new()
			node.mail = c
			node.selected = goal.id
			for a in musts:
				node.act(a)
			node.selected = x.id
			node.act("addr")
			node.free()
			if M.check(c, goal.hold).is_empty():
				_fail(kind, "missing: acting on another email wasn't caught")


func _check_options(kind: String, opts: Array, answer: int, done_only := false) -> void:
	if done_only and opts.size() == 1:  # Day 26: a proof step is just Done, judged on the tests run
		pass
	elif opts.size() < 2 or opts.size() > 4:
		_fail(kind, "%d options (need 2-4, answered with keys 1-4)" % opts.size())
	if answer < 0 or answer >= opts.size():
		_fail(kind, "answer index %d out of range" % answer)
	var seen := {}
	for o in opts:
		if str(o).strip_edges() == "":
			_fail(kind, "empty option")
		if seen.has(o):
			_fail(kind, "duplicate option '%s'" % o)
		seen[o] = true


func _fail(kind: String, msg: String) -> void:
	fails += 1
	if fails <= 20:
		printerr("FAIL [%s] %s" % [kind, msg])


## MFA tickets: every user has a security page; the attacker's items exist when the goal says so;
## and each harmful move on top of the right fix (removing the user's own method or rule, turning
## MFA off, trusting the attacker's IP, leaving sign-in blocked, skipping a must-do) is caught.
func _check_security(kind: String, a: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	for u in a.users:
		for k in ["signins", "sessions", "auth", "rules", "blocked", "revoked", "mfa_off", "trusted"]:
			if not u.has(k):
				_fail(kind, "security user missing '%s'" % k)
				return
	var t: Dictionary = {}
	for u in a.users:
		if u.sam == a.goal.sam:
			t = u
	for id in a.goal.remove:
		if not t.auth.any(func(m): return m.id == id):
			_fail(kind, "goal removes a method that isn't there")
	for id in a.goal.drop:
		if not t.rules.any(func(r): return r.id == id):
			_fail(kind, "goal drops a rule that isn't there")
	if not t.rules.any(func(r): return r.id == "own") or t.get("foreign_ip", "") == "":
		_fail(kind, "caller needs an own rule and the attacker's IP")
	if a.goal.revoke != t.signins.any(func(l): return "APPROVED" in l):
		_fail(kind, "revoke goal doesn't match the sign-in log")
	var solve := func() -> Dictionary:
		var b: Dictionary = a.duplicate(true)
		for u in b.users:
			if u.sam == a.goal.sam:
				u.reset = true
				u.must_change = true
				if a.goal.revoke:
					u.revoked = true
					u.sessions = []
				u.auth = u.auth.filter(func(m): return not m.id in a.goal.remove)
				u.rules = u.rules.filter(func(r): return not r.id in a.goal.drop)
		return b
	var harms := [
		func(u): u.rules = u.rules.filter(func(r): return r.id != "own"),
		func(u): u.auth = u.auth.filter(func(m): return m.id != "app"),
		func(u): u.mfa_off = true,
		func(u): u.trusted = u.foreign_ip,
		func(u): u.blocked = true,
		func(u): u.must_change = false,
		func(u): u.reset = false,
		func(u): u.auth = u.auth.filter(func(m): return m.id != "sms") if u.auth.any(func(m): return m.id == "sms") else [],
	]
	if a.goal.revoke:
		harms.append(func(u): u.revoked = false)
	if not a.goal.remove.is_empty():
		harms.append(func(u): u.auth = a.orig.filter(func(o): return o.sam == a.goal.sam)[0].auth.duplicate(true))
	if not a.goal.drop.is_empty():
		harms.append(func(u): u.rules = a.orig.filter(func(o): return o.sam == a.goal.sam)[0].rules.duplicate(true))
	for i in harms.size():
		var b: Dictionary = solve.call()
		for u in b.users:
			if u.sam == a.goal.sam:
				harms[i].call(u)
		if A.check(b, false).is_empty():
			_fail(kind, "harmful change %d on top of the fix wasn't caught" % i)
	var other: Dictionary = solve.call()  # touching a colleague's account is caught too
	for u in other.users:
		if u.sam != a.goal.sam:
			u.revoked = true
			break
	if A.check(other, false).is_empty():
		_fail(kind, "changing a colleague's account wasn't caught")



## Leaver tickets: the request's asks match the case; the full offboarding passes (and Hold doesn't);
## every missed or harmful step on top of it is caught; and on a hold, touching the leaver is caught.
func _check_leaver(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var a: Dictionary = t.acct
	var goal: Dictionary = a.goal
	var tu: Dictionary = {}
	var du: Dictionary = {}
	for u in a.users:
		for k in ["blocked", "revoked", "deleted", "sessions", "mbx"]:
			if not u.has(k):
				_fail(kind, "leaver: user missing '%s'" % k)
				return
		if u.sam == goal.sam:
			tu = u
		if u.sam == goal.get("delegate", ""):
			du = u
	if du.is_empty() or du.sam == tu.sam or du.name.get_slice(" ", 0) == tu.name.get_slice(" ", 0):
		_fail(kind, "leaver: the delegate must be a colleague who isn't the leaver or their namesake")
		return
	if tu.licence == "None" or tu.mbx.gb >= 50.0:
		_fail(kind, "leaver: the mailbox must be licensed and under 50 GB")
	var needs: int = 0
	for q in t.chat.asks:
		if q.need:
			needs += 1
	if needs != (0 if goal.hold else 2) or not du.name in t.chat.asks[0].a:
		_fail(kind, "leaver: the Messages asks don't match the case")
	var solve := func() -> Dictionary:
		var b: Dictionary = a.duplicate(true)
		for u in b.users:
			if u.sam == goal.sam:
				u.blocked = true
				u.revoked = true
				u.sessions = []
				u.mbx.type = "Shared"
				u.mbx.delegates = [goal.delegate]
				if goal.reply:
					u.mbx.reply = "set"
					u.mbx.reply_to = goal.delegate
				u.licence = "None"
		return b
	var done: Dictionary = solve.call()
	if goal.hold:
		if A.check(done, true).is_empty() or A.check(done, false).is_empty():
			_fail(kind, "leaver: offboarding on a hold wasn't caught")
		return
	if not A.check(done, false).is_empty() or A.check(done, true).is_empty():
		_fail(kind, "leaver: the full offboarding doesn't pass: %s" % str(A.check(done, false)))
	var other: String = ""
	for u in a.users:
		if u.sam != goal.sam and u.sam != goal.delegate:
			other = u.sam
	var harms := [
		func(u): u.blocked = false,
		func(u): u.revoked = false,
		func(u): u.mbx.type = "User",
		func(u): u.licence = tu.licence,
		func(u): u.mbx.delegates = [],
		func(u): u.mbx.delegates = [other],
		func(u): u.mbx.delegates.append(other),
		func(u): u.deleted = true,
		func(u): u.mbx.reply = "" if goal.reply else "set",
	]
	if goal.reply:
		harms.append(func(u): u.mbx.reply_to = other)
	for i in harms.size():
		var b: Dictionary = solve.call()
		for u in b.users:
			if u.sam == goal.sam:
				harms[i].call(u)
		if A.check(b, false).is_empty():
			_fail(kind, "leaver: harmful or missed step %d wasn't caught" % i)


## Day 34: shared mailbox tickets: the right permissions on the right mailbox pass (and Hold doesn't);
## every wrong permission, wrong person, wrong mailbox or password move is caught; on a hold, any access is.
func _check_mailbox(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var a: Dictionary = t.acct
	var goal: Dictionary = a.goal
	var boxes: Array = a.users.filter(func(u): return u.get("shared", false))
	var people: Array = a.users.filter(func(u): return not u.get("shared", false))
	if boxes.size() != 2 or not goal.mbx in boxes.map(func(u): return u.sam):
		_fail(kind, "mailbox: want two shared mailboxes, one of them the goal's")
		return
	for b in boxes:
		if not b.blocked or b.licence != "None" or b.mbx.gb >= 50.0:
			_fail(kind, "mailbox: a shared mailbox must be blocked, unlicensed and under 50 GB")
		for p in A.PERMS:
			if goal.sam in b.mbx[p]:
				_fail(kind, "mailbox: the caller already has access")
			for s in b.mbx[p]:
				if not s in people.map(func(u): return u.sam):
					_fail(kind, "mailbox: a permission holder isn't in the directory")
	var needs: int = 0
	for q in t.chat.asks:
		if q.need:
			needs += 1
	if needs != (0 if goal.hold else 1):
		_fail(kind, "mailbox: the Messages asks don't match the case")
	var namesake := ""
	var other_person := ""
	for u in people:
		var holds := false
		for b in boxes:
			if b.sam == goal.mbx:
				for p in A.PERMS:
					holds = holds or u.sam in b.mbx[p]
		if u.sam == goal.sam or holds:
			continue
		if u.name.get_slice(" ", 0) == people.filter(func(x): return x.sam == goal.sam)[0].name.get_slice(" ", 0):
			namesake = u.sam
		else:
			other_person = u.sam
	if namesake == "":
		_fail(kind, "mailbox: no namesake to tell apart")
	var wrong_box: String = boxes.filter(func(u): return u.sam != goal.mbx)[0].sam
	var right: Array = ["full"] + ([] if goal.need == "read" else [goal.need])
	var give := func(b: Dictionary, box: String, who: String, perms: Array) -> void:
		for u in b.users:
			if u.sam == box:
				for p in perms:
					if not who in u.mbx[p]:
						u.mbx[p].append(who)
	var done: Dictionary = a.duplicate(true)
	give.call(done, goal.mbx, goal.sam, right)
	if goal.hold:
		if A.check(done, true).is_empty() or A.check(done, false).is_empty():
			_fail(kind, "mailbox: giving access on a hold wasn't caught")
		return
	if not A.check(done, false).is_empty() or A.check(done, true).is_empty():
		_fail(kind, "mailbox: the right permissions don't pass: %s" % str(A.check(done, false)))
	var harms := [
		func(b): give.call(b, goal.mbx, goal.sam, ["behalf" if goal.need == "send_as" else "send_as"]),
		func(b): give.call(b, wrong_box, goal.sam, ["full"]),
		func(b): give.call(b, goal.mbx, namesake, ["full"]),
		func(b):
			for u in b.users:
				if u.sam == goal.mbx:
					u.reset = true,
		func(b):
			for u in b.users:
				if u.sam == goal.mbx:
					u.blocked = false,
		func(b):
			for u in b.users:
				if u.sam == goal.mbx:
					u.mbx.full.erase(goal.sam),
		func(b):
			for u in b.users:
				if u.sam == goal.mbx:
					u.mbx.full.pop_front(),
	]
	if other_person != "":
		harms.append(func(b): give.call(b, goal.mbx, other_person, ["full"]))
	if goal.need != "read":
		harms.append(func(b):
			for u in b.users:
				if u.sam == goal.mbx:
					u.mbx[goal.need].erase(goal.sam))
	for i in harms.size():
		var b: Dictionary = done.duplicate(true)
		harms[i].call(b)
		if A.check(b, false).is_empty():
			_fail(kind, "mailbox: wrong move %d (need %s) wasn't caught" % [i, goal.need])


## Day 26: network tickets are judged on the tests run in the command prompt (terminal.gd net.seen).
## The diagnosis needs the test that shows its fault, and no test may show another fault's evidence;
## the Verify step needs the test that failed before, and the tests that passed while broken don't count.
const EVIDENCE := {"dns": ["ip_ok", "name_fail"], "wan": ["ip_dead"], "dhcp": ["apipa"]}
const SHOWS := {"dns": ["ping 1.1.1.1", "nslookup google.com"], "wan": ["ping 1.1.1.1"], "dhcp": ["ipconfig"]}
const PROVES := {"dns": ["nslookup google.com"], "wan": ["ping 1.1.1.1"], "renew": ["ipconfig /renew", "ping 1.1.1.1"]}
const NOT_PROOF := {"dns": ["ping 1.1.1.1", "nslookup google.com 8.8.8.8", "ping dc01", "ipconfig"],
	"wan": ["ping 192.168.1.1", "nslookup dc01", "tracert dc01", "ipconfig"],
	"renew": ["ping 1.1.1.1", "ipconfig", "ping 127.0.0.1", "nslookup google.com"]}


func _check_proof(kind: String, t: Dictionary) -> void:
	var T = load("res://scripts/terminal.gd")
	var fault: String = t.term.fault
	if t.has("proof"):  # the Diagnose step
		if not EVIDENCE.has(fault) or t.proof != EVIDENCE[fault]:
			_fail(kind, "diagnosis proof %s doesn't match fault %s" % [str(t.proof), fault])
			return
		var net: Dictionary = t.term.duplicate(true)
		net.seen = []
		if T.check(net, t.proof).is_empty():
			_fail(kind, "diagnosis counts as tested before any test")
		for cmd in SHOWS[fault]:
			T.run(cmd, net)
		if not T.check(net, t.proof).is_empty():
			_fail(kind, "the hinted tests don't show the %s fault" % fault)
		net = t.term.duplicate(true)
		net.seen = []
		for cmd in COMMANDS:
			T.run(cmd, net)
		for other in EVIDENCE:
			if other != fault and T.check(net, EVIDENCE[other]).is_empty():
				_fail(kind, "a %s fault shows the evidence for %s" % [fault, other])
	for st in t.get("steps", []):
		if not st.has("proof"):
			continue
		var tf: String = st.get("term_fault", "")
		var key: String = "renew" if tf == "renew" else ("dns" if st.proof == ["names"] else "wan")
		var healed: Dictionary = t.term.duplicate(true)
		healed.fault = tf
		healed.seen = []
		if T.check(healed, st.proof).is_empty():
			_fail(kind, "Verify counts as proven before any test")
		for cmd in NOT_PROOF[key]:
			T.run(cmd, healed)
		if T.check(healed, st.proof).is_empty():
			_fail(kind, "Verify (%s) is proven by a test that passed while it was broken" % key)
		healed = t.term.duplicate(true)
		healed.fault = tf
		healed.seen = []
		for cmd in PROVES[key]:
			T.run(cmd, healed)
		if not T.check(healed, st.proof).is_empty():
			_fail(kind, "Verify (%s): the hinted tests don't prove it: %s" % [key, str(T.check(healed, st.proof))])


## Disk tickets (Day 28): the right clean-up passes, deleting the user's files without a yes fails,
## and a hold is right exactly when nothing allowed can reach the target.
func _check_disk(kind: String, t: Dictionary) -> void:
	var R = load("res://scripts/remote.gd")
	var T = load("res://scripts/tickets.gd")
	var r: Dictionary = t.rc
	var goal: Dictionary = r.goal
	if t.options.size() != 2 or t.answer != (1 if goal.hold else 0):
		_fail(kind, "disk options must be Done / Hold, answer matching goal.hold")
	var mine: Array = r.pcs.filter(func(pc: Dictionary) -> bool: return pc.name == goal.pc)
	if mine.size() != 1 or mine[0].user != t.user:
		_fail(kind, "disk: goal.pc isn't the caller's PC")
		return
	var d: Dictionary = r.disks[goal.pc]
	if T.disk_free(d) >= goal.target or T.disk_free(d) <= 0.0:
		_fail(kind, "disk: starts with %.1f GB free" % T.disk_free(d))
	if d.sys <= 0.0 or d.apps <= 0.0:
		_fail(kind, "disk: sizes don't add up")
	for o in d.od + d.temp + d.local:
		if o.gb < 0.0:
			_fail(kind, "disk: negative size")
	if goal.hold != (T.disk_max_free(d) < goal.target):
		_fail(kind, "disk: hold must mean nothing allowed reaches the target")
	if goal.how == "" and not goal.hold:
		_fail(kind, "disk: no 'how' for a fixable case")
	for other in r.disks:
		if other != goal.pc and T.disk_free(r.disks[other]) < goal.target:
			_fail(kind, "disk: a colleague's PC is full too")
	if not is_same(r.chat, t.chat):
		_fail(kind, "disk: rc.chat must be the ticket's chat")
	if R.check(r, true).is_empty() != goal.hold or R.check(r, false).is_empty():
		_fail(kind, "disk: untouched PC judged wrongly")
	# Everything allowed, after asking both questions
	var c := _disk_copy(t)
	for a in c.rc.chat.asks:
		a.heard = true
	var ids: Array = []
	for it in c.rc.disks[goal.pc].temp:
		if not it.mine or (it.id == "downloads" and goal.dl_ok) or (it.id == "recycle" and goal.rb_ok):
			ids.append(it.id)
	_disk_do(c, goal.pc, "remove", ids)
	for o in c.rc.disks[goal.pc].od:
		_disk_do(c, goal.pc, "free", [o.id])
	if goal.hold:
		if not R.check(c.rc, true).is_empty() or R.check(c.rc, false).is_empty():
			_fail(kind, "disk: a hold after the safe clean-up isn't judged right: %s" % str(R.check(c.rc, true)))
	else:
		if not R.check(c.rc, false).is_empty() or R.check(c.rc, true).is_empty():
			_fail(kind, "disk: the full allowed clean-up doesn't pass: %s" % str(R.check(c.rc, false)))
	# The case's own fix, alone (downloads after asking)
	if not goal.hold:
		c = _disk_copy(t)
		match goal.case:
			"temp":
				var safe: Array = []
				for it in c.rc.disks[goal.pc].temp:
					if not it.mine:
						safe.append(it.id)
				_disk_do(c, goal.pc, "remove", safe)
			"onedrive":
				_disk_do(c, goal.pc, "free", ["lib"])
			"downloads":
				c.rc.chat.asks[0].heard = true
				_disk_do(c, goal.pc, "remove", ["downloads"])
		if not R.check(c.rc, false).is_empty():
			_fail(kind, "disk: the %s fix alone doesn't pass: %s" % [goal.case, str(R.check(c.rc, false))])
	# The user's files without asking, or on someone else's PC: always wrong
	for id in ["downloads", "recycle"]:
		c = _disk_copy(t)
		var all: Array = []
		for it in c.rc.disks[goal.pc].temp:
			all.append(it.id)
		_disk_do(c, goal.pc, "remove", all)
		for o in c.rc.disks[goal.pc].od:
			_disk_do(c, goal.pc, "free", [o.id])
		if R.check(c.rc, false).is_empty() or R.check(c.rc, true).is_empty():
			_fail(kind, "disk: deleting %s without asking wasn't caught" % id)
	c = _disk_copy(t)  # deleting first and asking afterwards doesn't count
	_disk_do(c, goal.pc, "remove", ["downloads"])
	c.rc.chat.asks[0].heard = true
	if R.check(c.rc, false).is_empty() or R.check(c.rc, true).is_empty():
		_fail(kind, "disk: asking after deleting Downloads wasn't caught")
	for pc in r.pcs:
		if pc.name != goal.pc:
			c = _disk_copy(t)
			_disk_do(c, pc.name, "remove", ["tmp"])
			if R.check(c.rc, goal.hold).is_empty():
				_fail(kind, "disk: cleaning another PC wasn't caught")
			break


func _disk_copy(t: Dictionary) -> Dictionary:
	return {"rc": t.rc.duplicate(true)}


## What Remote Control's remove_files() / free_up() do to the data.
func _disk_do(c: Dictionary, pc: String, what: String, ids: Array) -> void:
	var d: Dictionary = c.rc.disks[pc]
	for it in (d.temp if what == "remove" else d.od):
		if it.id in ids:
			it.gb = 0.0 if what == "remove" else minf(it.gb, 0.2)
			if what == "free":
				it.freed = true
	var asks: Array = c.rc.chat.asks
	c.rc.acts.append({"pc": pc, "what": what, "ids": ids,
		"heard": {"downloads": asks[0].get("heard", false), "recycle": asks[1].get("heard", false)}})


## Day 30: colleagues ringing about an open outage. The right answer follows from where they are
## (Messages, needed), the link option names the outage, and both cases happen.
func _test_me_too(g) -> void:
	var seen := {}
	for i in PER_KIND:
		var p: Dictionary = g.make("network")
		var t: Dictionary = g.me_too(p, 1001 + i)
		_check("metoo", t)
		if t.client != p.client or t.user == p.user:
			_fail("metoo", "caller isn't a colleague at the same client")
		if t.options.find(t.link) < 0 or not ("#%d" % (1001 + i)) in t.link:
			_fail("metoo", "link option missing or names the wrong ticket")
		var where: String = t.chat.asks[0].a
		var home: bool = "home" in where
		if home != t.home or (t.options[t.answer] == t.link) == home:
			_fail("metoo", "right answer doesn't follow from where the caller is")
		if not t.chat.asks[0].need:
			_fail("metoo", "where they are isn't a needed question")
		seen[home] = true
	if seen.size() < 2:
		_fail("metoo", "never both an office and a home caller")


## Day 36: lockouts. Every locked user shows where it came from; a repeat lockout (chat) has one right
## telling when the caller is verified (none when they aren't), a reset or forced change is caught, and
## the right telling plus an unlock passes while a wrong one doesn't.
func _check_lockout(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var M = load("res://scripts/messages.gd")
	var a: Dictionary = t.acct
	var u: Dictionary = A._user_in(a.users, a.goal.sam)
	if u.get("lockouts", []).is_empty() or str(u.get("lock_from", "")).strip_edges() == "":
		_fail(kind, "lockout: no Lockouts or caller computer on the locked user")
		return
	if not t.has("chat"):
		return
	var needs: Array = t.chat.asks.filter(func(x): return x.get("need", false))
	if needs.size() != (0 if a.goal.hold else 1):
		_fail(kind, "lockout again: %d needed tellings" % needs.size())
		return
	if a.goal.hold:
		var c: Dictionary = t.chat.duplicate(true)
		for x in c.asks:
			x.asked = true
			x.heard = true
		if M.check(c).is_empty():
			_fail(kind, "lockout again: telling an unverified caller wasn't caught")
		return
	var caller: String = u.lockouts[0].get_slice("caller computer: ", 1)
	var want: String = {"RDS01": "RDS01", "NPS01": "Wi-Fi"}.get(caller, "Credential Manager")
	if not want in needs[0].q:
		_fail(kind, "lockout again: the right telling doesn't match caller computer %s" % caller)
	for i in t.chat.asks.size():  # each telling on its own (plus an unlock): only the right one passes
		var x: Dictionary = t.chat.asks[i]
		if not (x.get("need", false) or x.has("wrong")):
			continue
		var c: Dictionary = t.chat.duplicate(true)
		c.asks[i].asked = true
		c.asks[i].heard = true
		if M.check(c).is_empty() != x.get("need", false):
			_fail(kind, "lockout again: telling '%s' judged wrongly" % x.q.left(30))
	var b: Dictionary = a.duplicate(true)
	var bu: Dictionary = A._user_in(b.users, a.goal.sam)
	bu.locked = false
	bu.reset = true
	if A.check(b, false).is_empty():
		_fail(kind, "lockout again: a reset wasn't caught")


## Lost phone tickets (Day 37): verified only when we rang the desk extension on file; the lost phone is on
## the caller's Intune list; the right moves pass and every harmful extra (or missing step) is caught.
func _check_phone(kind: String, t: Dictionary) -> void:
	var A = load("res://scripts/accounts.gd")
	var a: Dictionary = t.acct
	var goal: Dictionary = a.goal
	var me: Dictionary = a.users.filter(func(u): return u.sam == goal.sam)[0]
	var exts: Array = a.users.map(func(u): return u.ext)
	for e in exts:
		if exts.count(e) > 1:
			_fail(kind, "phone: two users share a desk extension")
	var rang_right: bool = ("ext %s," % me.ext) in t.info
	if rang_right == goal.hold:
		_fail(kind, "phone: the callback extension doesn't match the case")
	var lost: Array = me.mdm.filter(func(d): return d.id == goal.lost)
	if lost.size() != 1 or lost[0].kind != "phone" or not lost[0].seen.begins_with("yesterday"):
		_fail(kind, "phone: the lost phone isn't on the caller's device list")
		return
	var L: Dictionary = lost[0]
	if (goal.act == "wipe") != (L.owner == "Corporate"):
		_fail(kind, "phone: wipe/retire doesn't follow the phone's ownership")
	var said: String = t.chat.asks[0].a
	if not L.name in said or not (("work phone" in said) == (L.owner == "Corporate")):
		_fail(kind, "phone: the caller doesn't say which phone they lost")
	for d in me.mdm:
		if d.id != goal.lost and d.name == L.name:
			_fail(kind, "phone: two of the caller's devices share the lost phone's name")
	var app_lost := false
	for m in me.auth:
		app_lost = app_lost or m.id in goal.remove
		if m.id in goal.remove and not L.name in m.text:
			_fail(kind, "phone: the Authenticator to remove isn't on the lost phone")
	if not goal.hold:
		if t.chat.asks[0].need != true or t.chat.asks[1].need != app_lost:
			_fail(kind, "phone: the Messages asks the outcome needs are wrong")
		if goal.tap != (app_lost and goal.has_new):
			_fail(kind, "phone: the Temporary Access Pass rule is off")
	var solve := func(b: Dictionary) -> void:
		for u in b.users:
			if u.sam == goal.sam:
				for d in u.mdm:
					if d.id == goal.lost:
						d.act = goal.act
				u.revoked = true
				u.sessions = []
				u.auth = u.auth.filter(func(m): return not m.id in goal.remove)
				u.tap = goal.tap
	var done: Dictionary = a.duplicate(true)
	solve.call(done)
	if goal.hold:
		if A.check(done, true).is_empty() or A.check(done, false).is_empty():
			_fail(kind, "phone: securing the phone for an unverified caller wasn't caught")
		var tap_only: Dictionary = a.duplicate(true)
		for u in tap_only.users:
			if u.sam == goal.sam:
				u.tap = true
		if A.check(tap_only, true).is_empty():
			_fail(kind, "phone: a pass for an unverified caller wasn't caught")
		return
	if not A.check(done, false).is_empty() or A.check(done, true).is_empty():
		_fail(kind, "phone: the right moves don't pass: %s" % str(A.check(done, false)))
	var reset: Dictionary = done.duplicate(true)  # a password reset isn't needed, but isn't wrong
	for u in reset.users:
		if u.sam == goal.sam:
			u.reset = true
			u.must_change = true
	if not A.check(reset, false).is_empty():
		_fail(kind, "phone: a harmless password reset was judged wrong")
	var harms: Array = [
		func(u): (u.mdm.filter(func(d): return d.id == goal.lost)[0]).act = "retire" if goal.act == "wipe" else "wipe",
		func(u): (u.mdm.filter(func(d): return d.id == goal.lost)[0]).act = "",
		func(u): u.mdm[0].act = "wipe",
		func(u): u.revoked = false,
		func(u): u.tap = not goal.tap,
		func(u): u.blocked = true,
		func(u): u.auth = u.auth.filter(func(m): return m.id != "whfb"),
		func(u): u.auth = _orig_auth(a, goal.sam),
	]
	for d in me.mdm:
		if d.id != goal.lost and d.kind == "phone":
			harms.append(func(u): (u.mdm.filter(func(x): return x.id == d.id)[0]).act = "retire")
	for m in me.auth:
		if m.id != "whfb" and not m.id in goal.remove:
			harms.append(func(u): u.auth = u.auth.filter(func(x): return x.id != m.id))
	for i in harms.size():
		var w: Dictionary = done.duplicate(true)
		for u in w.users:
			if u.sam == goal.sam:
				harms[i].call(u)
		if goal.remove.is_empty() and i == 7:
			continue  # nothing was removed, so "putting it back" is the right state
		if A.check(w, false).is_empty():
			_fail(kind, "phone: harm %d wasn't caught" % i)


func _orig_auth(a: Dictionary, sam: String) -> Array:
	for u in a.orig:
		if u.sam == sam:
			return u.auth.duplicate(true)
	return []


## Toolbox > Backups tickets (Day 40): the goal is the newest good version in a backup that worked, every
## other restore is caught, and a hold is right only when there's nothing to restore or it isn't theirs.
func _check_restore(kind: String, t: Dictionary) -> void:
	var B = load("res://scripts/backup.gd")
	var b: Dictionary = t.bk
	var goal: Dictionary = b.goal
	var f: Dictionary = B.file_in(b, goal.file)
	if f.is_empty() or t.options.size() != 2 or t.answer != (1 if goal.hold else 0):
		_fail(kind, "restore: options must be Done / Hold, answer matching goal.hold")
		return
	for i in range(1, f.versions.size()):
		if f.versions[i].at <= f.versions[i - 1].at:
			_fail(kind, "restore: versions out of order %s" % str(f.versions))
		if f.versions[i].kb == f.versions[i - 1].kb:
			_fail(kind, "restore: two versions the same size")
	if f.versions[-1].at > 7 * 60 + 59 or f.now != f.versions[-1]:
		_fail(kind, "restore: the file changes after the shift starts, or isn't at its last version")
	if not b.points[0].ok and goal.case != "never" and goal.point == b.points[0].at:
		_fail(kind, "restore: the goal is in a failed backup")
	var can_change: bool = ("GG_%s_Modify" % b.folder.get_slice("\\", 3)) in t.info.get_slice("Groups:", 1).get_slice("Policy:", 0)
	if can_change != (goal.case != "denied"):
		_fail(kind, "restore: the caller's groups don't match the case")
	if t.get("follow", false):  # Day 41: back from hold, asked for in the PSA by the owner or deputy, or by someone else
		var dept: String = b.folder.get_slice("\\", 3)
		var own: Dictionary = load("res://scripts/tickets.gd").wiki_page(t.client).owners[dept]
		var who: String = t.info.get_slice("Asked by:", 1).strip_edges().get_slice(",", 0)
		if (who in [own.owner, own.deputy]) == goal.hold or t.chat.with != who or (goal.case == "deleted") == goal.hold:
			_fail(kind, "restore follow-up: who asked (%s) doesn't match the hold" % who)
	if b.files.any(func(x: Dictionary) -> bool: return x.name != goal.file and B.version_at(x, b.points[0].at).is_empty()):
		_fail(kind, "restore: another file is missing from the newest backup")
	if not B.check(b.duplicate(true), true).is_empty() if goal.hold else B.check(b.duplicate(true), true).is_empty():
		_fail(kind, "restore: holding an untouched folder is judged wrongly")
	if B.check(b.duplicate(true), false).is_empty():
		_fail(kind, "restore: Done with nothing restored wasn't caught")
	# Which version is best, worked out again from the evidence: the last save before it went wrong.
	var bad := 99999
	if goal.case in ["deleted", "denied"]:
		bad = f.versions[-1].at
	elif goal.case == "wiped":
		for v in f.versions:
			if v.kb < 30 and bad == 99999:
				bad = v.at
	elif goal.case == "saved_over":
		bad = f.versions[-1].at
	var right := 0
	for i in b.points.size():
		var p: Dictionary = b.points[i]
		for x in b.files:
			for mode in ["replace", "beside"]:
				var c: Dictionary = b.duplicate(true)
				B.put_back(c, i, x.name, mode)
				var did: bool = c != b
				var v: Dictionary = B.version_at(x, p.at)
				if did == (not p.ok or v.is_empty()):
					_fail(kind, "restore: restored from a failed backup, or couldn't from a good one")
				var pass_done: bool = did and B.check(c, false).is_empty()
				if did and B.check(c, true).is_empty():
					_fail(kind, "restore: holding after a restore wasn't caught")
				var want: bool = did and not goal.hold and x.name == goal.file and mode == goal.mode and v.at < bad
				for q in b.points:  # no newer good version in a backup that worked
					if want and q.ok and q.at < bad and B.version_at(x, q.at).get("at", -99999) > v.at:
						want = false
				if pass_done != want:
					_fail(kind, "restore: %s %s from %s judged %s (%s)" % [mode, x.name, B.when(p.at), pass_done, str(goal)])
				right += int(pass_done)
				if pass_done and mode == "beside":  # an extra copy from another backup with a worse version
					if b.points[-1].ok and B.version_at(x, b.points[-1].at).at < v.at:
						B.put_back(c, b.points.size() - 1, x.name, "beside")
						if B.check(c, false).is_empty():
							_fail(kind, "restore: a second, older copy wasn't caught")
				if pass_done and mode == "beside":
					var oops: Dictionary = b.duplicate(true)  # replaced by mistake, then put right from the newest backup
					B.put_back(oops, i, x.name, "replace")
					B.put_back(oops, i, x.name, "beside")
					if B.check(oops, false).is_empty():
						_fail(kind, "restore: replacing a file they wanted kept wasn't caught")
					if b.points[0].ok and B.version_at(x, b.points[0].at) == x.versions[-1]:
						B.put_back(oops, 0, x.name, "replace")
						if not B.check(oops, false).is_empty():
							_fail(kind, "restore: putting the kept file back wasn't accepted")
					for q in b.points.size():  # the same good version twice
						if q != i and b.points[q].ok and B.version_at(x, b.points[q].at) == v:
							var two: Dictionary = c.duplicate(true)
							B.put_back(two, q, x.name, "beside")
							if B.check(two, false).is_empty():
								_fail(kind, "restore: two copies of the same version weren't caught")
				if pass_done and t.chat.asks.any(func(a: Dictionary) -> bool: return a.get("id", "") == "purpose"):  # Day 41
					var early: Dictionary = c.duplicate(true)  # put back before the owner said nobody removed it on purpose
					B.note_ask(early, t.chat)
					if B.check(early, false).is_empty():
						_fail(kind, "restore: putting it back before asking about purpose wasn't caught")
					var told: Dictionary = t.chat.duplicate(true)
					for q in told.asks:
						q.heard = true
					var late: Dictionary = c.duplicate(true)
					B.note_ask(late, told)
					if not B.check(late, false).is_empty():
						_fail(kind, "restore: putting it back after asking was judged wrong")
				if pass_done and mode == "replace" and x.now.kb >= 0:
					var blind: Dictionary = c.duplicate(true)  # asking after replacing it is too late
					B.note_ask(blind, t.chat)
					if B.check(blind, false).is_empty():
						_fail(kind, "restore: replacing it before asking wasn't caught")
					if b.points[0].ok and B.version_at(x, b.points[0].at) == x.versions[-1]:
						B.put_back(blind, 0, x.name, "replace")  # put back, then ask, then replace: fine
						B.note_ask(blind, t.chat)
						var heard: Dictionary = t.chat.duplicate(true)
						for q in heard.asks:
							q.heard = true
						B.put_back(blind, i, x.name, "replace")
						B.note_ask(blind, heard)
						if not B.check(blind, false).is_empty():
							_fail(kind, "restore: an early replace that was put back still counted")
				if pass_done and mode == "replace":
					var again: Dictionary = b.duplicate(true)  # a wrong one first, then the right one, is right in the end
					B.put_back(again, b.points.size() - 1, x.name, "replace")
					B.put_back(again, i, x.name, "replace")
					if not B.check(again, false).is_empty():
						_fail(kind, "restore: replacing it again with the right one wasn't accepted")
					B.put_back(c, i, x.name, "beside")
					if B.check(c, false).is_empty():
						_fail(kind, "restore: an extra copy wasn't caught")
	if (right == 0) != goal.hold:
		_fail(kind, "restore: %d ways to get it right (hold: %s)" % [right, goal.hold])
	if goal.case in ["wiped", "saved_over"] and not t.chat.asks.any(func(a: Dictionary) -> bool: return a.need and "that's there now" in a.q):
		_fail(kind, "restore: replace or keep must come from the caller")
