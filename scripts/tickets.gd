extends RefCounted
## Ticket generator. Each ticket is a Dictionary:
##   kind, priority (1 = P1 .. 4 = P4), client, user, subject, body,
##   info_title, info (evidence shown in a monospace box), question,
##   options (Array[String]), answer (index into options), explain (shown after answering)
##   hints: three "Ask a Senior" nudges, each more specific (where to look, what the evidence means,
##   what to do); every step has its own. Each one the player reveals costs part of that step's pay.
##   Optional: term + prompt (a simulated command prompt the player types into; see terminal.gd)
##   Optional: steps (Array of later steps on the same ticket, each with name, info_add, question,
##   options, answer, explain). The top-level question is step 1; info_add is appended to the evidence
##   when that step opens. Each step pays out; a wrong step escalates the ticket. A step with
##   live = true reopens the command prompt; term_fault (if set) changes what the PC sees first.
## New ticket types: add a _make_<kind>() and list it in KINDS. Keep answers technically right;
## the players are often real IT people.

const KINDS := ["phish", "lockout", "share", "printer", "network", "licence", "mfa", "driver", "bitlocker", "laptop", "leaver", "disk", "missing", "mailbox", "phone", "restore"]

const CLIENTS := [
	["Greenfield Wines", "greenfieldwines.com"],
	["Ironbridge Freight", "ironbridgefreight.com"],
	["Maple & Stone Legal", "maplestonelegal.com"],
	["Clearwater Dental", "clearwaterdental.com"],
	["Oakline Architects", "oaklinearch.com"],
	["Summit Physio", "summitphysio.com"],
	["Bluepeak Logistics", "bluepeaklogistics.com"],
	["Riverbend Realty", "riverbendrealty.com"],
]
const FIRST := ["Sarah", "Jayden", "Priya", "Tom", "Mei", "Liam", "Aisha", "Josh", "Chloe", "Raj", "Emma", "Nathan"]
const LAST := ["Nguyen", "Smith", "Patel", "Wilson", "Brown", "Taylor", "Chen", "Murphy", "Kelly", "Singh"]

var rng: RandomNumberGenerator
var demo := {}  # demo.gd only: force a ticket's case, e.g. {"share_who": "none"}
var now_mins := 12 * 60  # the shift clock (minutes after midnight) when desk.gd makes a ticket


func _init(r: RandomNumberGenerator = null) -> void:
	rng = r if r else RandomNumberGenerator.new()
	if not r:
		rng.randomize()


func make(kind := "") -> Dictionary:
	if kind == "":
		kind = KINDS[rng.randi() % KINDS.size()]
	var c: Array = _pick(CLIENTS)
	var first: String = _pick(FIRST)
	var last: String = _pick(LAST)
	var ctx := {
		"client": c[0], "domain": c[1], "first": first, "last": last,
		"user": "%s %s" % [first, last],
		"sam": (first.substr(0, 1) + last).to_lower(),
	}
	var t: Dictionary = call("_make_" + kind, ctx)
	t["kind"] = kind
	t["client"] = ctx.client
	t["user"] = ctx.user
	if not t.has("acct") and not t.has("rc") and not t.has("mail") and not t.has("net") and not t.has("bench") and not t.has("bk"):  # Toolbox tickets keep "Done" / "Hold" in that order
		_shuffle_options(t)
	for st in t.get("steps", []):
		if st.has("options") and not st.has("net"):  # console and Toolbox steps keep their order
			_shuffle_options(st)
	return t


## On hold: a ticket held for the right reason carries t.fu (what it's waiting on). Once that arrives
## (the approval, the purchase, the delivery) desk.gd brings it back with follow_up(t): the same ticket,
## now ready to finish in the same tool. Returns {} if this ticket has nothing to come back for.
func follow_up(t: Dictionary) -> Dictionary:
	var f: Dictionary = t.get("fu", {})
	if f.is_empty():
		return {}
	var out: Dictionary = call("_follow_" + f.kind, f)
	out.kind = t.kind
	out.client = t.client
	out.user = t.user
	out.follow = true
	for st in out.get("steps", []):  # later steps shuffle like make()'s do (a returning network ticket's Verify)
		if st.has("options") and not st.has("net"):
			_shuffle_options(st)
	return out


## Share access: the data's owner or deputy has now approved it in the PSA. Still ask what they need.
func _follow_share(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var dept: String = f.dept
	var own: Dictionary = wiki_page(c.client).owners[dept]
	var role: String = "owner" if rng.randf() < 0.6 else "deputy"
	var approver: String = own[role]
	var acct: Dictionary = f.acct.duplicate(true)
	acct.users = acct.orig.duplicate(true)
	acct.goal = {"hold": false, "sam": c.sam, "unlock": false, "reset": false, "must_change": false, "add": [f.right],
		"hold_why": "", "held_msg": "%s approved it, and they're the %s data's %s on the Client Wiki: grant it" % [approver, dept, role]}
	var chat: Dictionary = f.chat.duplicate(true)
	chat.log = [{"me": false, "text": "Hi again! %s has approved it now. Can I get into the %s folder?" % [approver, dept]}]
	chat.typing = false
	for a in chat.asks:
		a.erase("asked")
		a.erase("heard")
	chat.asks[0].need = true
	chat.asks[0].missing = "You never asked %s whether they need to edit the files or only view them, so the access level was a guess" % c.first
	chat.asks[1].a = "%s did. They've approved it in the ticket." % approver
	var level: String = "edit" if f.edit else "only view"
	return {
		"priority": 3,
		"subject": "Need access to the %s share (approved)" % dept,
		"body": "Back from hold: %s has approved %s's request in the PSA. It still doesn't say whether they need to view the files or edit them." % [approver, c.user],
		"chat": chat,
		"info_title": "Request",
		"info": "Share:     \\\\FS01\\%s\nNTFS:      GG_%s_Read (Read & execute), GG_%s_Modify (Modify)\nAsked for: access for %s (view or edit? ask them: Messages tab)\nApproval:  %s in the PSA: \"Approved\" (after we held it)\nPolicy:    the data's owner or deputy approves (Client Wiki)" % [dept, dept, dept, c.user, approver],
		"acct": acct,
		"wiki": true,
		"question": "Check who approved it on the Client Wiki (W), ask what they need (C), then grant it in Accounts (T)",
		"options": [
			"Done: I've granted it in Accounts",
			"Hold: change nothing, get the %s data owner's approval first" % dept,
		],
		"answer": 0,
		"hints": [
			"Check the Client Wiki: is %s the %s data's owner or deputy? Then ask %s on the Messages tab whether they need to view the files or edit them." % [approver, dept, c.first],
			"%s is the %s data's %s on the Client Wiki, so the approval counts now. Editing the files needs Modify; viewing them only needs Read & execute." % [approver, dept, role],
			"On the Messages tab (C), ask %s: they need to %s the files. Then open %s in Accounts (not their namesake), tick %s and nothing else, and press Done." % [c.first, level, c.user, f.right],
		],
		"explain": "Holding it was right, and now %s, the %s data's %s on the Client Wiki, has approved it. %s said they need to %s the files, so add %s to %s and nothing more (least privilege). They sign out and back in for the new group to apply." % [
			approver, dept, role, c.first, level, c.first, f.right],
	}


## New starter licence: the client approved buying one, and it's been bought (one spare now).
func _follow_licence(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var sku: String = f.sku
	var short: String = sku.trim_prefix("Microsoft 365 ")
	var acct: Dictionary = f.acct.duplicate(true)
	acct.users = acct.orig.duplicate(true)
	for s in acct.skus:
		if s.name == sku:
			s.total += 1  # the one we bought: exactly one spare
	acct.goal = {"hold": false, "sam": c.sam, "unlock": false, "reset": false, "must_change": true, "add": [],
		"licence": sku, "free": "", "hold_why": "",
		"held_msg": "%s approved it and the new %s licence is in the tenant: assign it" % [f.mgr, short]}
	return {
		"priority": 3,
		"subject": "New starter Monday (licence bought)",
		"body": "Back from hold: %s approved buying one more %s licence, and it's now in the tenant. %s still needs it." % [f.mgr, short, c.user],
		"info_title": "Request",
		"info": "Starter:  %s (account created, no licence yet)\nNeeds:    %s\nBought:   1 x %s, approved by %s" % [c.user, f.needs, sku, f.mgr],
		"acct": acct,
		"question": "License them on the Accounts tab (T)",
		"options": [
			"Done: I've licensed them in Accounts",
			"Hold: assign nothing, ask %s to approve buying one" % f.mgr,
		],
		"answer": 0,
		"hints": [
			"The Licences panel in Accounts now shows one spare %s: the one %s approved." % [short, f.mgr],
			f.why,
			"Open %s (not their namesake), assign %s, and press Done." % [c.user, short],
		],
		"explain": "Holding it was right: there was no spare licence and buying one needed %s's approval. Now it's bought, so assign the new %s licence to %s, not their namesake. %s" % [f.mgr, short, c.user, f.why],
	}


## Laptop: the one we ordered to the client's standard has arrived on the bench. Set it up.
func _follow_laptop(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var bench: Dictionary = f.bench.duplicate(true)
	var lap: Dictionary = wiki_page(c.client).laptops
	var used: Array = bench.laptops.map(func(x: Dictionary) -> String: return x.asset)
	var asset := ""
	while asset == "" or asset in used:
		asset = "LT-%04d" % rng.randi_range(1001, 1098)
	var m: Array = _pick(LAPTOP_MODELS)
	var how: String = _pick(["none", "notag", "shared", "staff"])
	var lt := {
		"asset": asset, "model": m[0], "cpu": m[1], "ram": f.need, "disk": _pick(["256 GB SSD", "512 GB SSD", "1 TB SSD"]),
		"edition": "Windows 11 Pro", "state": "New, in box",
		"notes": "Ordered for %s to the Client Wiki standard. Delivered today." % c.user, "fault": "",
		"battery": rng.randi_range(94, 100), "diag": false, "ap": {"registered": false, "tag": ""}, "user": "", "resets": [],
	}
	if how != "none":
		lt.ap = {"registered": true, "tag": {"notag": "", "shared": lap.shared_tag, "staff": lap.tag}[how]}
		lt.notes += " The supplier registered it in Autopilot for us."
	bench.laptops.append(lt)
	bench.goal = {"hold": false, "asset": asset, "tag": lap.tag, "user": c.user, "need_ram": f.need, "dept": f.dept,
		"hold_why": ""}
	var todo: Array = ["run its diagnostics"]
	if not lt.ap.registered:
		todo.append("register it in Autopilot with tag %s" % lap.tag)
	elif lt.ap.tag != lap.tag:
		todo.append("change its group tag from %s to %s" % [lt.ap.tag if lt.ap.tag != "" else "(none)", lap.tag])
	todo.append("assign it to %s (not %s)" % [c.user, f.namesake])
	todo.append("wipe and reset it")
	var steps: String = ", ".join(todo.slice(0, todo.size() - 1)) + ", then " + todo.back()
	return {
		"priority": 3,
		"subject": "%s (delivered)" % f.subject,
		"body": "Back from hold: the laptop we ordered for %s has been delivered to the bench as %s." % [c.user, asset],
		"info_title": "Request",
		"info": f.info + "\nArrived:  %s, ordered to the standard" % asset,
		"bench": bench,
		"wiki": true,
		"question": "Set the new laptop up on the Imaging Bench tab (T)",
		"options": [
			"Done: the laptop is set up with Autopilot and ready for %s" % c.first,
			"Hold: nothing on the bench can go out. Order one to the standard",
		],
		"answer": 0,
		"hints": [
			"The laptop we ordered, %s, is on the Imaging Bench. The others are the same ones that couldn't go out before." % asset,
			"%s %s meets it. Check its Autopilot registration and group tag against the Client Wiki." % [f.why, asset],
			"On %s: %s. Then press Done." % [asset, steps],
		],
		"explain": "Holding it was right: nothing on the bench was fit. %s The one we ordered, %s, meets it. On %s: %s. Autopilot then joins it to Entra ID and enrols it in Intune with the staff profile." % [
			f.why, asset, asset, steps],
	}


## Printer: what we held it for has arrived. Toner: the box is black (fit it, Done) or the supplier sent
## the wrong colour (send it back and hold again; the right one comes next time). Vendor visit: the new fuser
## fixed it ("clean"), or the technician left it unplugged ("cable"), or also replaced the main board, which
## put it back to factory defaults on DHCP at a new address ("ip"). The player checks and finishes on the map.
func _follow_printer(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var net: Dictionary = f.net.duplicate(true)
	net.done = []
	var old: Dictionary = net.goal
	var t: Dictionary = {}
	for m in net.mfps:
		if m.name == old.mfp:
			t = m
	var other: String = old.other
	var case := ""
	if f.fault == "toner_order":
		case = demo.get("printer_back", "delivered" if rng.randf() < 0.65 else "wrong_toner")
		if f.get("again", false) or not case in ["delivered", "wrong_toner"]:
			case = "delivered"  # the supplier's second go is right
	else:
		case = demo.get("printer_back", _pick(["clean", "cable", "ip"]))
		if not case in ["clean", "cable", "ip"]:
			case = "clean"
	var hold := case == "wrong_toner"
	var hold_why := "the supplier sent the wrong colour, so it's still out of black toner"
	var new_ip := ""
	var ago := rng.randi_range(15, 45)  # minutes since the visit (relative: the desk clock isn't known here)
	var when := "about %d min ago" % ago
	t.jobs = rng.randi_range(3, 9)  # people printed to the other one meanwhile; a few sent new jobs this morning
	t.oldest = rng.randi_range(10, 40)
	t.last_job = "yesterday 16:%02d" % rng.randi_range(0, 59)
	var colour := "black"
	var report := ""
	var subject := ""
	var body := ""
	match case:
		"delivered", "wrong_toner":
			colour = "black" if case == "delivered" else _pick(["cyan", "magenta", "yellow"])
			net.delivery = {"colour": colour, "gone": false}
			var again: bool = f.get("again", false)
			net.changes.push_front(("Today:      the supplier's replacement for the wrong cartridge, for %s, delivered to reception" if again
				else "Today:      toner for %s delivered to reception (ordered on the print contract)") % t.name)
			subject = "Printer not printing (toner delivered)"
			body = ("Back from hold: the supplier has sent a replacement for the wrong toner cartridge for %s. %s has the box." if again
				else "Back from hold: the toner we ordered for %s has been delivered. %s has the box.") % [t.name, c.first]
		_:
			t.state = "ready"
			t.black = rng.randi_range(40, 95)
			report = {
				"clean": "Fuser unit replaced. Test page printed OK from the front panel.",
				"cable": "Fuser unit replaced; unit pulled out from the wall for access and put back. Test page printed OK from the front panel.",
				"ip": "Fuser unit and main board replaced (board fault in the error log). Settings restored to factory defaults, device name re-entered. Test page printed OK from the front panel.",
			}[case]
			net.changes.push_front("Today, %s: vendor's technician visited %s. Report: \"%s\"" % [when, t.name, report])
			subject = "Printer not printing (technician visited)"
			body = "Back from hold: the print vendor's technician has been and says %s is fixed. %s wants to know it's printing before we close it." % [t.name, c.first]
			match case:
				"clean":
					t.jobs = 0
					t.last_job = "a few minutes ago"
				"cable":
					t.link = false
					t.down_since = "%d min ago" % ago
				"ip":
					t.dhcp = true
					t.mac = "02:5c:a1:%02x:%02x:%02x" % [rng.randi_range(16, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]  # new board, new MAC
					var used := {}
					for l in net.leases:
						used[l.ip] = true
					while new_ip == "" or used.has(new_ip):
						new_ip = "192.168.10.%d" % rng.randi_range(100, 199)
					t.ip = new_ip
					net.leases.insert(rng.randi_range(0, net.leases.size()), {"ip": new_ip, "host": t.name, "mac": t.mac,
						"reserved": false, "when": "leased %s" % when})
	net.goal = {"fault": case, "mfp": t.name, "other": other, "new_ip": new_ip, "hold": hold, "hold_why": hold_why,
		"need": "return", "visit": f.fault == "fuser"}
	var look: String = ("The toner we ordered for %s has arrived. Open %s on the Network Map (T) and ask %s to read the label on the box before it goes in." % [t.name, t.name, c.first]
		if f.fault == "toner_order" else
		"The technician has been: read their report under Recent changes on the Network Map (T), then check %s from PRINT01 (its queue, ping, web page, test page)." % t.name)
	var mean: String = {
		"delivered": "The box says black: it's the right cartridge. %s stays out of black toner until it's fitted." % t.name,
		"wrong_toner": "The box says %s, not black: the supplier sent the wrong cartridge, and %s is still out of black." % [colour, t.name],
		"clean": "%s's queue is Ready, it answers ping and a test page comes out: the new fuser fixed it." % t.name,
		"cable": "PRINT01 shows %s offline, and SW01 shows its port went down %s, during the visit: the technician moved it out from the wall." % [t.name, when],
		"ip": "The new main board came with factory defaults and its own MAC address, so %s is back on DHCP at a new address: find it in FW01's leases." % t.name,
	}[case]
	var todo: String = {
		"delivered": "Ask %s to fit the toner that arrived, check it prints (Print test page on PRINT01), then press Done." % c.first,
		"wrong_toner": "Send the %s cartridge back to the supplier for a black one, then press Hold. People can print to %s meanwhile. Don't order another on the contract." % [colour, other],
		"clean": "Nothing needs fixing: check it prints (Print test page on PRINT01), then press Done.",
		"cable": "Ask %s to check its network cable at both ends, then press Done." % c.first,
		"ip": "Change %s's port IP to %s, then Add reservation for its lease on FW01 so it can't move again. Then press Done." % [t.name, new_ip],
	}[case]
	var explain: String = {
		"delivered": "Holding it was right, and now the black toner we ordered has arrived. Check the label, fit it, and the queue carries on by itself: nothing on the server needs touching.",
		"wrong_toner": "The supplier sent %s toner instead of black, so %s still can't print. Cartridges are keyed by colour, so it won't fit the black slot. Report the wrong delivery so they collect it and send black (it's their mistake, not a new order), and hold again. Meanwhile people can print to %s." % [colour, t.name, other],
		"clean": "The technician's new fuser fixed it: the queue is Ready, it answers ping and the test page prints, so close it. Their own test page from the front panel only proves the printer, not the network path, which is why it's worth checking from PRINT01.",
		"cable": "The technician pulled %s out from the wall to replace the fuser and the network cable came out of the wall socket: SW01's port went down %s, during the visit. Their test page printed from the front panel, which doesn't need the network. Once the cable's back in, the queue prints." % [t.name, when],
		"ip": "Replacing the main board restored factory defaults and brought a new MAC address, so %s went back to DHCP, FW01 treated it as a new device and gave it %s, while its queue still sends to %s. Their test page printed from the front panel, which doesn't use the network. Point the port at the new IP, then add a DHCP reservation for the new MAC so it can't move again. (Setting its old static address back on the printer would also work; here we keep it on DHCP with a reservation.)" % [t.name, new_ip, t.port_ip],
	}[case]
	var out := {
		"priority": 3,
		"subject": subject,
		"body": body,
		"info_title": "Call notes",
		"info": "Caller:    %s, at the office, on the phone\nPrinter:   %s, shared from PRINT01 to all %d people here\nHeld for:  %s\nOther:     %s has been printing fine meanwhile" % [
			c.user, t.name, net.users, "black toner (out, none spare)" if f.fault == "toner_order" else "the vendor (fuser fault E-542)", other],
		"net": net,
		"question": "On the Network Map tab (T): check it, finish the job, then close it here",
		"options": [
			"Done: it's printing again",
			"Hold: it's waiting on the vendor or a part. Tell the client",
		],
		"answer": 1 if hold else 0,
		"hints": [look, mean, todo],
		"explain": explain,
	}
	if hold:  # the supplier sends the right one and it comes back again
		out.fu = {"kind": "printer", "c": c.duplicate(), "net": f.net.duplicate(true), "fault": "toner_order", "again": true,
			"waiting": "the supplier to send black toner"}
	return out


# ---------------------------------------------------------------- phishing
## Done in Toolbox > Mail Console: find the reported email in today's message trace, read its headers,
## then delete a phish from every mailbox and block what fits (the scammer's address, the attacker's
## own domain, or the link; never a whole shared or genuine domain), release a legit email that was
## quarantined, or change nothing and hold when only a phone call to the sender can settle it.
const SUPPLIERS := [["Northgate Supplies", "northgatesupplies.com"], ["Copperleaf Catering", "copperleafcatering.com"],
	["Harbourline Cleaning", "harbourlinecleaning.com"]]


func _make_phish(c: Dictionary) -> Dictionary:
	var d: String = c.domain
	var roll := rng.randf()
	var kind := "phish" if roll < 0.55 else ("legit" if roll < 0.85 else "hold")
	var sup: Array = _pick(SUPPLIERS)
	var others: Array = []  # colleagues who got the same email
	while others.size() < 3:
		var n := "%s %s" % [_pick(FIRST), _pick(LAST)]
		if n != c.user and not n in others:
			others.append(n)
	var no := {"addr": [0, ""], "domain": [0, ""], "url": [0, ""]}
	var m := {"id": 1, "reply_to": "(none)", "links": "(none)", "url_host": "", "attach": "(none)", "note": "",
		"recips": [{"name": c.user, "folder": "Inbox"}]}
	var goal := {"id": 1, "kind": kind, "release": false, "hold_why": "", "blocks": no}
	var explain := ""
	var hint2 := ""   # Ask a Senior: what the evidence means, then what to do
	var hint3 := ""
	var v := rng.randi() % 4
	if kind == "legit":
		var legit_bad := "Blocked a legitimate sender. Nothing about this email needed blocking"
		goal.blocks = {"addr": [-1, legit_bad], "domain": [-1, legit_bad], "url": [-1, legit_bad]}
		if v % 2 == 0:
			m.merge({"from_name": sup[0], "from_addr": "messaging-service@post.xero.com", "reply_to": "accounts@%s" % sup[1],
				"subject": "Invoice INV-%d from %s" % [rng.randi_range(4000, 9999), sup[0]],
				"auth": "SPF=pass  DKIM=pass (post.xero.com)  DMARC=pass", "links": "in.xero.com/…", "url_host": "in.xero.com",
				"note": "Quarantined (verdict: phish). %s is in the vendor list; the amount matches PO %d" % [sup[0], rng.randi_range(1000, 4999)]}, true)
			m.recips[0].folder = "Quarantine"
			goal.release = true
			hint2 = "Look past the quarantine verdict: SPF, DKIM and DMARC all pass for post.xero.com (an invoicing service suppliers send through), the link goes to xero.com, and the note says it matches a real PO."
			hint3 = "It's legitimate: Release from quarantine and block nothing, then press Done on the Ticket tab."
			explain = "Legit, and the filter got it wrong. SPF, DKIM and DMARC all pass for post.xero.com (Xero sends invoices for its customers), the link goes to xero.com, and it matches a real PO. Release it, block nothing, and you can report the false positive to Microsoft."
		else:
			var grp: String = "Finance" if v == 1 else "Projects"
			m.merge({"from_name": "Microsoft on behalf of %s" % c.client, "from_addr": "MSSecurity-noreply@microsoft.com",
				"subject": "Action required: review access to the %s group" % grp, "auth": "SPF=pass  DKIM=pass (microsoft.com)  DMARC=pass",
				"links": "myaccess.microsoft.com/…", "url_host": "myaccess.microsoft.com",
				"note": "Your team started this quarter's Entra access review of the %s group this morning (ticket in PSA); %s is a reviewer" % [grp, c.first]}, true)
			hint2 = "Auth passes for microsoft.com, the link goes to Microsoft's own My Access portal, and the note says your team started this review this morning."
			hint3 = "It's legitimate: don't delete, release or block anything. Press Done on the Ticket tab and tell %s it's safe." % c.first
			explain = "Legit. Entra access reviews email reviewers from MSSecurity-noreply@microsoft.com \"on behalf of\" the organisation, auth passes for microsoft.com, the link is Microsoft's own My Access portal, and it matches the review your team started this morning. Nothing to delete or block: tell %s it's safe to do the review." % c.first
	elif kind == "hold":
		m.merge({"from_name": "%s Accounts" % sup[0], "from_addr": "accounts@%s" % sup[1], "reply_to": "accounts@%s" % sup[1],
			"subject": "Change of bank details for future payments", "auth": "SPF=pass  DKIM=pass (%s)  DMARC=pass" % sup[1],
			"attach": "Bank_details_letter.pdf (scanned clean)", "note": "%s is in the vendor list; a payment run to them is due this week" % sup[0]}, true)
		goal.hold_why = "a change of bank details must be confirmed by phoning %s on a number you already have (not one in the email) before anything is paid. Passing SPF, DKIM and DMARC only proves it came from their mail system, and supplier mailboxes get hacked" % sup[0]
		hint2 = "It passes SPF, DKIM and DMARC for %s's real domain, but it changes bank details. Passing auth only proves which mail system sent it, and supplier mailboxes get hacked." % sup[0]
		hint3 = "Change nothing in the Mail Console and press Hold, so accounts phone %s on a number already on file." % sup[0]
		explain = "Can't be settled from the headers. It really came from %s's mail system, but that's exactly what a hacked supplier mailbox looks like. Don't delete, release or block anything: hold it, and have accounts phone %s on the number already on file before changing any payment details." % [sup[0], sup[0]]
	else:
		var copies: int = rng.randi_range(1, 3)
		for i in copies:
			m.recips.append({"name": others[i], "folder": "Inbox"})
		var r := rng.randf()
		if r < 0.25:
			m.recips[-1].folder = "Junk"
		elif r < 0.5:
			m.recips[-1].folder = "Quarantine"  # the filter caught one copy: leave it there
		match v:
			0:
				m.merge({"from_name": "Microsoft 365", "from_addr": "alert@rnicrosoft-secure.com",
					"subject": "Password expires today: keep current password", "auth": "SPF=pass (rnicrosoft-secure.com)  DKIM=none  DMARC=none",
					"links": "rnicrosoft-secure.com/owa/login", "url_host": "rnicrosoft-secure.com"}, true)
				goal.blocks = {"addr": [0, ""], "url": [0, ""],
					"domain": [1, "rnicrosoft-secure.com wasn't blocked: it's the attacker's own lookalike domain, so block all of it, not just one address"]}
				hint2 = "Ignore the display name and read the sender's domain letter by letter. Does it really say microsoft?"
				hint3 = "\"rnicrosoft\" is r-n, not m: the attacker owns that domain. Delete it from every mailbox and block the domain rnicrosoft-secure.com, then Done."
				explain = "Phish. \"rnicrosoft\" is r-n, not m. SPF passing only proves the lookalike domain sent it. Delete every copy and block the whole domain: the attacker owns it."
			1:
				var boss_last: String = _pick(LAST.filter(func(l: String) -> bool: return l != c.last))
				var addr := "ceo.%s@gmail.com" % boss_last.to_lower()
				m.merge({"from_name": "%s %s (CEO)" % [_pick(FIRST), boss_last], "from_addr": addr, "reply_to": addr,
					"subject": "Urgent: need gift cards for clients today", "auth": "SPF=pass  DKIM=pass (gmail.com)  DMARC=pass  [EXTERNAL]"}, true)
				goal.blocks = {"url": [0, ""],
					"addr": [1, "%s wasn't blocked: block the scammer's address" % addr],
					"domain": [-1, "Blocked all of gmail.com: that stops every customer and supplier who uses Gmail. Block the scammer's address instead"]}
				hint2 = "The display name says it's the CEO. Look at the address it really came from, and at what it asks for."
				hint3 = "A Gmail address posing as the boss: delete it from every mailbox and block that one address (%s), never all of gmail.com. Then Done." % addr
				explain = "Phish (CEO fraud). The display name is the boss, but the address is a Gmail account, and it's urgent gift cards. Classic business email compromise. Delete every copy and block that one address, never gmail.com."
			2:
				var typo := d.replace(".com", "-accounts.co")  # lookalike of their own domain
				m.merge({"from_name": "Accounts", "from_addr": "accounts@%s" % typo, "reply_to": "payments@%s" % typo,
					"subject": "Updated bank details for next payment run", "auth": "SPF=softfail  DKIM=none  DMARC=none",
					"attach": "New_Bank_Details.pdf.html"}, true)
				goal.blocks = {"addr": [0, ""], "url": [0, ""],
					"domain": [1, "%s wasn't blocked: it's a lookalike of the client's own domain that the attacker owns, so block all of it" % typo]}
				hint2 = "Compare the sender's domain with the client's own (%s), then read the attachment's full name." % d
				hint3 = "%s is a lookalike the attacker owns: delete it from every mailbox and block that domain, then Done." % typo
				explain = "Phish. A lookalike of their own domain, no DKIM or DMARC, SPF soft-fails, a bank-detail change by email, and a .pdf.html attachment (a web page posing as a PDF). Delete every copy and block the lookalike domain."
			_:
				var first: String = _pick(FIRST)
				var last: String = _pick(LAST)
				var host := "%s-docs.web.app" % sup[1].get_slice(".", 0)
				m.merge({"from_name": "%s %s" % [first, last], "from_addr": "%s.%s@%s" % [first.to_lower(), last.to_lower(), sup[1]],
					"subject": "Shared file: statement of account", "auth": "SPF=pass  DKIM=pass (%s)  DMARC=pass" % sup[1],
					"links": "%s/statement (opens a Microsoft 365 sign-in page)" % host, "url_host": host,
					"note": "%s is in the vendor list. They normally send statements as PDF attachments" % sup[0]}, true)
				goal.blocks = {"addr": [0, ""],
					"url": [1, "%s wasn't blocked: the fake sign-in page is the attack, so block the link" % host],
					"domain": [-1, "Blocked %s: they're a real supplier whose mailbox was hacked, so their genuine invoices would be blocked too. Block the link and tell them" % sup[1]]}
				hint2 = "Auth passes, so it really came from %s's mailbox. So where does the link go, and how do they normally send statements?" % sup[0]
				hint3 = "Their mailbox was hacked: delete it from every mailbox and block the link %s, not their domain. Then Done, and phone %s on a known number." % [host, sup[0]]
				explain = "Phish from a real supplier's hacked mailbox. SPF, DKIM and DMARC pass because it really came from their account. The giveaway is the link: a free web.app host showing a Microsoft 365 sign-in page. Delete every copy, block the link (not their domain), and phone %s on a known number so they can secure the mailbox." % sup[0]
	# Today's other mail to the reporter: find the one they mean
	var pool: Array = [
		{"from_name": others[0], "from_addr": "%s@%s" % [(others[0].substr(0, 1) + others[0].get_slice(" ", 1)).to_lower(), d],
			"subject": "Team lunch Friday?", "auth": "Internal (sent from your own organisation)"},
		{"from_name": "Brightline Office", "from_addr": "orders@brightlineoffice.com", "subject": "Your order #%d has shipped" % rng.randi_range(20000, 99999),
			"auth": "SPF=pass  DKIM=pass (brightlineoffice.com)  DMARC=pass", "links": "brightlineoffice.com/track/…", "url_host": "brightlineoffice.com"},
		{"from_name": "%s Payroll" % c.client, "from_addr": "payroll@%s" % d, "subject": "Timesheets due by Friday",
			"auth": "Internal (sent from your own organisation)"},
	]
	_shuffle(pool)
	var msgs: Array = [m]
	for i in rng.randi_range(2, 3):
		var x: Dictionary = pool[i]
		x.merge({"id": i + 2, "reply_to": "(none)", "links": "(none)", "url_host": "", "attach": "(none)", "note": "",
			"recips": [{"name": c.user, "folder": "Inbox"}]})
		msgs.append(x)
	var mins: Array = []
	while mins.size() < msgs.size():
		var t := rng.randi_range(7 * 60 + 30, 11 * 60 + 50)
		if not t in mins:
			mins.append(t)
	mins.sort()
	mins.reverse()  # newest first, like a message trace
	_shuffle(msgs)
	for i in msgs.size():
		@warning_ignore("integer_division")
		msgs[i].time = "%d:%02d" % [mins[i] / 60, mins[i] % 60]
	var held: bool = m.recips[0].folder == "Quarantine"
	return {
		"priority": 2,
		"subject": "Can you release this email?" if held else "Is this email legit?",
		"body": ("%s got a quarantine notice for \"%s\" from %s: \"We're expecting this one, can you release it?\"" if held
			else "%s reported \"%s\" from %s: \"Not sure about this one, can you check it before anyone clicks anything?\"") % [c.first, m.subject, m.from_name],
		"info_title": "Report",
		"info": "Reported by:  %s\nSubject:      %s\nReceived:     today %s\nLook it up:   Mail Console tab (message trace)" % [c.user, m.subject, m.time],
		"mail": {"reporter": c.user, "msgs": msgs, "done": [], "goal": goal},
		"question": "On the Mail Console tab (T): deal with the email, or hold",
		"options": [
			"Done: dealt with in the Mail Console. Tell %s the outcome" % c.first,
			"Hold: change nothing. Get it confirmed with the sender on a phone number you already have",
		],
		"answer": 1 if kind == "hold" else 0,
		"hints": ["Open the Mail Console and find the email %s means in today's message trace: match the subject and the time (%s). Then read its headers." % [c.first, m.time],
			hint2, hint3],
		"explain": explain + (" Never reply to a suspected phish; verify by a known phone number." if kind == "phish" else ""),
	}


# ---------------------------------------------------------------- missing email (Day 31)
## Done in Toolbox > Mail Console + Messages: the caller is waiting on an email from a supplier that
## hasn't turned up. Find it in the message trace (or see that it isn't there) and read where it went:
##   quar   quarantined as high-confidence spam: release it                         (Done)
##   junk   delivered to Junk Email: tell them to mark it Not junk                    (Done)
##   other  delivered to the Inbox: it's under Focused Inbox's Other tab               (Done)
##   dmarc  refused (550 5.7.509): the sender's domain fails its own DMARC policy of reject;
##          their IT has to fix SPF/DKIM before they resend                           (Hold)
##   never  not in the trace at all: the sender's bounce shows they mistyped our domain (Hold)
## Then tell the caller on the Messages tab: one "tell" is right (need), the rest are wrong.
## An allow entry or a block on the sender is always wrong.
const MISSING_CASES := ["quar", "junk", "other", "dmarc", "never"]
const MISSING_DOCS := [["the signed quote", "Quote Q-%d for %s"], ["last month's invoice", "Invoice INV-%d for %s"],
	["the delivery schedule", "Delivery schedule %d for %s"], ["the updated price list", "Price list %d for %s"]]
const MISSING_TELL := {   # what you can tell the caller: [message, how it'd be wrong, their reply if it's wrong]
	"quar": ["It was quarantined as spam. I've released it, so it's in your Inbox now.",
		"it was quarantined and you'd released it", "Still nothing new in my Inbox."],
	"junk": ["It was delivered to your Junk Email folder. Open it there and mark it Not junk.",
		"it was in their Junk Email folder", "I've looked in Junk Email. It's not there."],
	"other": ["It was delivered to your Inbox. Check the Other tab at the top (Focused Inbox), or search for it.",
		"it was in their Inbox under Other", "I've checked Other. It's not there."],
	"dmarc": ["We refused it: their domain fails its own DMARC check. Their IT needs to fix that, then resend it.",
		"it failed the sender's DMARC check", "%s says her IT checked, and her emails are getting through to everyone else."],
	"never": ["It never reached us: they mistyped our address. Ask them to resend it to %s.",
		"it never reached us because the address was mistyped", "%s's checked: she sent it to the right address."],
}


func _make_missing(c: Dictionary) -> Dictionary:
	var d: String = c.domain
	var case: String = demo.get("missing_case", _pick(MISSING_CASES))
	var hold: bool = case in ["dmarc", "never"]
	var sup: Array = _pick(SUPPLIERS)
	var sf: String = _pick(["Dana", "Grace", "Hannah", "Olivia", "Zoe", "Ruby"])  # the sender (the replies say "she")
	var sl: String = _pick(LAST)
	var sender := "%s %s" % [sf, sl]
	var s_addr := "%s.%s@%s" % [sf.to_lower(), sl.to_lower(), sup[1]]
	var doc: Array = _pick(MISSING_DOCS)
	var subject: String = doc[1] % [rng.randi_range(1000, 9999), c.client]
	var my_addr := "%s@%s" % [c.sam, d]
	var label: String = d.get_slice(".", 0)
	var cut := rng.randi_range(2, label.length() - 3)
	var typo: String = "%s@%s.%s" % [c.sam, label.left(cut) + label.substr(cut + 1), d.get_slice(".", 1)]
	var ip := "203.0.113.%d" % rng.randi_range(20, 220)  # documentation range
	var bad_allow := "Added an allow entry for %s. Allow entries are a last resort that weaken filtering for everything from that domain, and it doesn't fix why this email went astray" % sup[1]
	var bad_block := "Blocked mail from %s, the sender %s is waiting on" % [sup[0], c.first]
	var goal := {"id": 1 if case != "never" else -1, "kind": "where", "case": case, "hold": hold, "release": case == "quar",
		"blocks": {"addr": [-1, bad_block], "domain": [-1, bad_block], "url": [-1, bad_block]}, "allow": bad_allow,
		"hold_why": "nothing will arrive until %s %s and resends it" % [sf, "fixes her domain's email setup" if case == "dmarc" else "uses the right address"]}
	var m := {"id": 1, "from_name": sender, "from_addr": s_addr, "reply_to": "(none)", "subject": subject,
		"auth": "SPF=pass  DKIM=pass (%s)  DMARC=pass" % sup[1], "links": "(none)", "url_host": "",
		"attach": "%s.pdf (scanned clean)" % subject.get_slice(" ", 0), "note": "", "recips": [{"name": c.user, "folder": "Inbox"}]}
	var hint2 := ""
	var hint3 := ""
	var explain := ""
	match case:
		"quar":
			m.status = "Quarantined"
			m.detail = "Spam filter verdict: high confidence spam (SCL 9). Your anti-spam policy quarantines it"
			m.recips[0].folder = "Quarantine"
			hint2 = "It's in the trace, QUARANTINED as high confidence spam, but SPF, DKIM and DMARC all pass for %s, the supplier %s is expecting it from." % [sup[1], c.first]
			hint3 = "Release it from quarantine (no allow entry, no blocks), tell %s on the Messages tab that it's in their Inbox now, then press Done." % c.first
			explain = "The filter quarantined a genuine email: auth passes for the supplier's own domain and %s is expecting it. Release that one email and tell them. An allow entry for the whole domain is a last resort, not a fix for one false positive: report it to Microsoft as not spam instead." % c.first
		"junk":
			m.status = "Delivered"
			m.detail = "Spam filter verdict: spam (SCL 5). Delivered to the Junk Email folder"
			m.recips[0].folder = "Junk"
			hint2 = "It was delivered, but the spam filter scored it SCL 5 (spam), so it went to %s's Junk Email folder, not the Inbox." % c.first
			hint3 = "Nothing to change in the console: tell %s on the Messages tab that it's in Junk Email and to mark it Not junk, then press Done." % c.first
			explain = "Delivered to Junk Email (SCL 5 is spam). %s can open it there and mark it Not junk, which moves it to the Inbox (and can add the sender to their safe senders). No allow entry needed for one email." % c.first
		"other":
			m.status = "Delivered"
			m.detail = "Spam filter verdict: not spam (SCL 1). Delivered to the Inbox"
			hint2 = "The trace says it was delivered to the Inbox, not spam. If %s can't see it there, Focused Inbox has probably sorted it under the Other tab." % c.first
			hint3 = "Nothing to change in the console: tell %s on the Messages tab to check the Other tab or search for it, then press Done." % c.first
			explain = "It arrived: delivered to the Inbox, not spam. Outlook's Focused Inbox splits the Inbox into Focused and Other, and mail from a sender they don't often hear from often lands under Other. Point them there or at search; they can move it to Focused so the sender's next one lands there too."
		"dmarc":
			m.status = "Failed"
			m.auth = "SPF=fail (sent from %s, not in %s's SPF record)  DKIM=none  DMARC=fail (p=reject)" % [ip, sup[1]]
			m.detail = "550 5.7.509 Access denied, sending domain %s does not pass DMARC verification and has a DMARC policy of reject" % sup[1]
			m.recips[0].folder = "Not delivered"
			hint2 = "It FAILED: rejected with 550 5.7.509. It was sent from %s, which isn't in %s's SPF record, with no DKIM signature, so it fails DMARC, and their own DMARC policy says to reject mail that fails." % [ip, sup[1]]
			hint3 = "Change nothing in the console. Tell %s on the Messages tab that it failed the sender's DMARC check and their IT must fix it before they resend, then press Hold." % c.first
			explain = "Refused, and rightly: it came from a server that %s's SPF record doesn't list, with no DKIM signature, so it fails DMARC, and the sender's own published policy (p=reject) asks receivers to refuse it. Their IT needs to add whatever sent it to their SPF record or have it sign with DKIM for their own domain, then resend. Overriding their policy with an allow entry isn't the fix. Hold until it's resent." % sup[1]
		"never":
			hint2 = "Nothing from %s reached us today, so it was never delivered here. Her mail system will have sent her a bounce: ask %s to get it." % [sender, c.first]
			hint3 = "The bounce shows it went to %s, not %s (a letter missing from the domain). Tell %s on the Messages tab to have it resent to the right address, then press Hold." % [typo, my_addr, c.first]
			explain = "It never reached us, so there's nothing to find or release. The sender's bounce says it went to %s, a domain that doesn't exist, instead of %s. Have them resend it to the right address and hold until it arrives." % [typo, my_addr]
	# The chat: ask for the sender's bounce, and tell the caller what happened (one telling is right)
	var bounce := "%s says nothing bounced back." % sf
	if case == "never":
		bounce = "%s's forwarded it: \"Your message to %s couldn't be delivered. The domain %s couldn't be found.\"" % [sf, typo, typo.get_slice("@", 1)]
	elif case == "dmarc":
		bounce = "%s found one, she'd thought it was spam: \"Undeliverable... 550 5.7.509 Access denied, sending domain %s does not pass DMARC verification and has a DMARC policy of reject\"." % [sf, sup[1]]
	var tells: Array = []
	for k in MISSING_CASES:
		var tl: Array = MISSING_TELL[k]
		var q: String = tl[0] % my_addr if k == "never" else tl[0]
		var right: bool = k == case
		var reply: String
		if right:
			reply = {"quar": "Thanks, I'll keep an eye on my Inbox.", "junk": "Found it in Junk! I've marked it Not junk, thanks.",
				"other": "Oh, it was under Other the whole time. Got it, thanks!", "dmarc": "OK, I'll pass that on to %s." % sf,
				"never": "She's checked: she left a letter out. She'll resend it to the right address."}[k]
		else:
			reply = tl[2] % sf if "%s" in tl[2] else tl[2]
		var a := {"q": q, "a": reply, "need": right, "tell": k}
		if right:
			a.missing = "You never told %s what happened to the email" % c.first
		else:
			a.wrong = "Told %s %s, but it wasn't so" % [c.first, tl[1]]
		tells.append(a)
	_shuffle(tells)
	var asks: Array = [{"q": "Did %s get a bounce message back? Can you ask her to forward it?" % sf, "a": bounce, "need": case == "never",
		"missing": "You never asked for the sender's bounce, so you didn't know why it never reached us"}]
	asks.append_array(tells)
	var chat := {"with": c.user, "about": "Chat with %s about the missing email: ask, or tell them what you found." % c.user,
		"log": [{"me": false, "text": "Any luck finding %s's email? I really need %s today." % [sf, doc[0]]}], "asks": asks}
	# Today's other mail to the caller (another person at the same supplier too, sometimes)
	var pool: Array = [
		{"from_name": "%s Office" % c.client, "from_addr": "office@%s" % d, "subject": "Team lunch Friday?",
			"auth": "Internal (sent from your own organisation)"},
		{"from_name": "Brightline Office", "from_addr": "orders@brightlineoffice.com", "subject": "Your order #%d has shipped" % rng.randi_range(20000, 99999),
			"auth": "SPF=pass  DKIM=pass (brightlineoffice.com)  DMARC=pass"},
		{"from_name": "%s Payroll" % c.client, "from_addr": "payroll@%s" % d, "subject": "Timesheets due by Friday",
			"auth": "Internal (sent from your own organisation)"},
		{"from_name": "%s Accounts" % sup[0], "from_addr": "accounts@%s" % sup[1], "subject": "Payment received, thank you",
			"auth": "SPF=pass  DKIM=pass (%s)  DMARC=pass" % sup[1]},
	]
	_shuffle(pool)
	var msgs: Array = [] if case == "never" else [m]
	for i in rng.randi_range(2, 3):
		var x: Dictionary = pool[i]
		x.merge({"id": i + 2, "reply_to": "(none)", "links": "(none)", "url_host": "", "attach": "(none)", "note": "",
			"status": "Delivered", "detail": ("Internal mail (SCL -1, not spam filtered)" if x.auth.begins_with("Internal") else "Spam filter verdict: not spam (SCL 1)") + ". Delivered to the Inbox",
			"recips": [{"name": c.user, "folder": "Inbox"}]})
		msgs.append(x)
	var now: int = demo.get("now_mins", now_mins)  # everything in the trace happened before now
	var mins: Array = []
	while mins.size() < msgs.size() + 1:
		var tm := rng.randi_range(maxi(7 * 60, now - 180), now - 10)
		if not tm in mins:
			mins.append(tm)
	var sent_at: int = mins.pop_back()  # when the sender says she sent it (the never case has no message for it)
	for x in msgs:
		x.mins = sent_at if x.id == 1 else mins.pop_back()
	msgs.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.mins > y.mins)  # newest first, like a message trace
	for x in msgs:
		x.time = _clock(x.mins)
		x.erase("mins")
	var said := _clock(sent_at)
	var t := {
		"priority": 3,
		"subject": "Still waiting on an email from %s" % sup[0],
		"body": "%s is on the phone: \"%s from %s says she emailed me %s at %s, but it's not in my inbox. Can you find it?\"" % [c.user, sender, sup[0], doc[0], said],
		"info_title": "Call notes",
		"info": "Waiting on:  \"%s\"\nFrom:        %s, %s\nSent:        about %s today (so they say)\nTo:          %s\nLook it up:  Mail Console tab (message trace)\nTell them:   Messages tab" % [subject, sender, sup[0], said, my_addr],
		"mail": {"reporter": c.user, "msgs": msgs, "done": [], "goal": goal},
		"chat": chat,
		"question": "Trace it in the Mail Console (T), tell %s what happened on the Messages tab (C), then close it" % c.first,
		"options": [
			"Done: %s has the email now" % c.first,
			"Hold: waiting on the sender to fix it and resend",
		],
		"answer": 1 if hold else 0,
		"hints": ["Open the Mail Console and look for %s's email in today's message trace (about %s). If it's there, open it and read its status and detail." % [sender, said],
			hint2, hint3],
		"explain": explain,
	}
	if hold:  # Day 32: the sender fixes it and resends, and it comes back to check it arrived
		t.fu = {"kind": "missing", "c": c.duplicate(), "mail": t.mail.duplicate(true), "case": case, "sup": sup.duplicate(),
			"sf": sf, "sender": sender, "s_addr": s_addr, "doc": doc[0], "subject": subject, "my_addr": my_addr, "ip": ip, "after": now,
			"waiting": "%s to %s and resend it" % [sf, "get her IT to fix her domain's email setup" if case == "dmarc" else "use the right address"]}
	return t


## Back from hold (Day 32): the sender says she's resent it, and the caller still can't see it. Trace it
## again: the resent copy is the newest entry from her. An earlier refused copy stays in the trace (marked
## "same": acting on it counts as acting on this email, see Mail._check_where). Where the resend went:
##   inbox  delivered to the Inbox, not spam: under Focused Inbox's Other tab, or search      (Done)
##   junk   delivered, but to Junk Email                                                     (Done)
##   quar   quarantined as high confidence spam: passing DMARC proves who sent it, not that
##          it isn't spam, so release it                                                    (Done)
##   still  (after a DMARC refusal, and only once) refused again with 550 5.7.509: their fix
##          isn't done (sometimes DKIM now passes, but for their email service's domain, which
##          doesn't align with the From domain, so DMARC still fails)                       (Hold, comes back)
## After a DMARC refusal her IT fixed it one of two ways: SPF now lists the server that sent it, or
## the mail is DKIM-signed for her own domain (SPF still fails, but DMARC only needs one aligned pass).
const RESENT_CASES := ["inbox", "junk", "quar", "still"]
const RESENT_TELL := {   # [message, how it'd be wrong, their reply if it's wrong]
	"inbox": ["It's arrived: it was delivered to your Inbox at %s, not as spam. Check the Other tab at the top, or search for it.",
		"it had been delivered to their Inbox", "I've checked the Inbox, the Other tab and search. It's not there."],
	"junk": ["It arrived, but it went to your Junk Email folder. Open it there and mark it Not junk.",
		"it was in their Junk Email folder", "I've looked in Junk Email. It's not there."],
	"quar": ["It was quarantined as spam. I've released it, so it's in your Inbox now.",
		"it was quarantined and you'd released it", "Still nothing new in my Inbox."],
	"still": ["We refused it again: her domain still fails its DMARC check. Her IT needs to finish the fix, then resend it.",
		"it had been refused again", "%s says it went through without a bounce this time."],
	"notyet": ["Nothing from her has reached us yet. Ask her to check she sent it to %s.",
		"nothing had reached us", "She's sure: she sent it to %s this time, and nothing bounced."],
}
const ESP_DOMAIN := "mailout-service.example"  # the bulk email service a supplier signs with (fictional)


func _follow_missing(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var sup: Array = f.sup
	var sf: String = f.sf
	var was_dmarc: bool = f.case == "dmarc"
	var cases: Array = RESENT_CASES.duplicate() if was_dmarc and not f.get("again", false) else ["inbox", "junk", "quar"]
	var case: String = demo.get("missing_back", _pick(cases))
	if not case in cases:
		case = "inbox"
	var how: String = demo.get("missing_fix", _pick(["spf", "dkim"]))  # how her IT fixed it (DMARC only)
	if f.get("esp", false):  # last time her email service signed with its own domain: now it signs with hers
		how = "dkim"
	var unaligned: bool = case == "still" and rng.randf() < 0.5
	var mail: Dictionary = f.mail.duplicate(true)
	mail.done = []
	var next_id := 9
	for x in mail.msgs:
		next_id = maxi(next_id, int(x.id) + 1)
		if x.id == mail.goal.id:
			x.same = true  # the earlier refused copy: same email, same sender
	var now: int = demo.get("now_mins", now_mins)
	var at: int = mini(maxi(now, int(f.get("after", now)) + 20) - rng.randi_range(3, 12), 17 * 60 - 1)
	var when := _clock(at)
	var fail_auth := "SPF=fail (sent from %s, not in %s's SPF record)" % [f.ip, sup[1]]
	var m := {"id": next_id, "from_name": f.sender, "from_addr": f.s_addr, "reply_to": "(none)", "subject": f.subject,
		"auth": "SPF=pass  DKIM=pass (%s)  DMARC=pass" % sup[1], "links": "(none)", "url_host": "",
		"attach": "%s.pdf (scanned clean)" % f.subject.get_slice(" ", 0), "note": "", "time": when,
		"recips": [{"name": c.user, "folder": "Inbox"}]}
	if was_dmarc:
		if case == "still":
			m.auth = fail_auth + ("  DKIM=pass (%s)  DMARC=fail (p=reject)" % ESP_DOMAIN if unaligned else "  DKIM=none  DMARC=fail (p=reject)")
		elif how == "spf":
			m.auth = "SPF=pass  DKIM=none  DMARC=pass"
		else:
			m.auth = fail_auth + "  DKIM=pass (%s)  DMARC=pass" % sup[1]
	match case:
		"inbox":
			m.status = "Delivered"
			m.detail = "Spam filter verdict: not spam (SCL 1). Delivered to the Inbox"
		"junk":
			m.status = "Delivered"
			m.detail = "Spam filter verdict: spam (SCL 5). Delivered to the Junk Email folder"
			m.recips[0].folder = "Junk"
		"quar":
			m.status = "Quarantined"
			m.detail = "Spam filter verdict: high confidence spam (SCL 9). Your anti-spam policy quarantines it"
			m.recips[0].folder = "Quarantine"
		"still":
			m.status = "Failed"
			m.detail = "550 5.7.509 Access denied, sending domain %s does not pass DMARC verification and has a DMARC policy of reject" % sup[1]
			m.recips[0].folder = "Not delivered"
	mail.msgs.push_front(m)  # newest first: it's the latest thing in the trace
	var hold: bool = case == "still"
	mail.goal = {"id": m.id, "kind": "where", "case": case, "hold": hold, "release": case == "quar",
		"blocks": mail.goal.blocks, "allow": mail.goal.allow,
		"hold_why": "nothing will arrive until %s's IT finishes fixing her domain's email setup and she resends it" % sf}
	# Why it passes (or still doesn't) after her fix
	var auth_why := ""
	if was_dmarc:
		if case == "still":
			auth_why = ("DKIM passes now, but the signature is for %s, her email service's own domain, not %s. DMARC only counts SPF or DKIM that matches the From domain, so it still fails, and her policy still says reject." % [ESP_DOMAIN, sup[1]]
				if unaligned else "Nothing's changed: it was sent from %s again, still not in %s's SPF record, with no DKIM signature, so it fails DMARC and her policy still says reject." % [f.ip, sup[1]])
		elif how == "spf":
			auth_why = "Her IT added the server that sends it to %s's SPF record, and it sends with her own domain as the return address, so SPF passes for her domain and DMARC passes." % sup[1]
		else:
			auth_why = "SPF still fails, but it's now DKIM-signed for %s, her own domain, and DMARC only needs one of SPF or DKIM to pass for the From domain. So DMARC passes." % sup[1]
	var where_why: String = {
		"inbox": "It was delivered to the Inbox and isn't spam, so if %s can't see it, Focused Inbox has put it under Other (or search finds it)." % c.first,
		"junk": "It was delivered, but the filter scored it SCL 5 (spam), so it's in %s's Junk Email folder. They can mark it Not junk." % c.first,
		"quar": "It was quarantined as high confidence spam. Passing DMARC proves who sent it, not that it isn't spam, so this is a false positive: release that one email.",
		"still": "So it was refused again, and only %s's IT can fix that. Tell %s, and hold until it's resent." % [sf, c.first],
	}[case]
	var todo: String = {
		"inbox": "Nothing to change in the console: tell %s on the Messages tab it's in the Inbox (Other tab, or search), then press Done." % c.first,
		"junk": "Nothing to change in the console: tell %s on the Messages tab it's in Junk Email and to mark it Not junk, then press Done." % c.first,
		"quar": "Release it from quarantine (no allow entry, no blocks), tell %s on the Messages tab it's in the Inbox now, then press Done." % c.first,
		"still": "Change nothing in the console. Tell %s on the Messages tab it was refused again and her IT must finish the fix, then press Hold." % c.first,
	}[case]
	# The chat: what changed (optional context), then tell them (one telling is right)
	var changed := "She's resent it to %s, the right address this time." % f.my_addr
	if was_dmarc:
		if case == "still":
			changed = ("She says her IT turned on DKIM signing in their email service." if unaligned
				else "She says her IT are \"working on it\", but she needed to send it today.")
		else:
			changed = ("She says her IT added their email service to the domain's SPF record." if how == "spf"
				else "She says her IT set up DKIM signing for their domain.")
	var tells: Array = []
	for k in ["inbox", "junk", "quar", "still" if was_dmarc else "notyet"]:
		var tl: Array = RESENT_TELL[k]
		var q: String = tl[0]
		if k == "inbox":
			q = tl[0] % when
		elif k == "notyet":
			q = tl[0] % f.my_addr
		var right: bool = k == case
		var reply: String
		if right:
			reply = {"inbox": "Oh, it was under Other. Got it, thanks!", "junk": "Found it in Junk! I've marked it Not junk, thanks.",
				"quar": "It's there now, thanks!", "still": "Oh no. OK, I'll tell %s." % sf}[k]
		elif k == "still":
			reply = tl[2] % sf
		elif k == "notyet":
			reply = tl[2] % f.my_addr
		else:
			reply = tl[2]
		var a := {"q": q, "a": reply, "need": right, "tell": k}
		if right:
			a.missing = "You never told %s what happened to the resent email" % c.first
		else:
			a.wrong = "Told %s %s, but it wasn't so" % [c.first, tl[1]]
		tells.append(a)
	_shuffle(tells)
	var asks: Array = [{"q": "Did %s change anything before she resent it?" % sf, "a": changed, "need": false}]
	asks.append_array(tells)
	var chat := {"with": c.user, "about": "Chat with %s about the resent email: ask, or tell them what you found." % c.user,
		"log": [{"me": false, "text": "%s says she's resent it, but I still can't see it. Has it come through?" % sf}], "asks": asks}
	var before := ""
	if was_dmarc:
		before = "There are %d entries from %s now: the refused one%s from earlier, and the newest at %s. Open the newest." % [
			mail.msgs.filter(func(x: Dictionary) -> bool: return x.from_addr == f.s_addr).size(), sf, "s" if f.get("again", false) else "", when]
	else:
		before = "Her first one never reached us. Look for the new one from %s, at about %s." % [f.sender, when]
	var out := {
		"priority": 3,
		"subject": "Still waiting on an email from %s (resent)" % sup[0],
		"body": "Back from hold: %s says %s has resent %s, but %s still can't see it. Check where it went before you close this." % [c.user, f.sender, f.doc, c.first],
		"info_title": "Call notes",
		"info": "Waiting on:  \"%s\"\nFrom:        %s, %s\nResent:      about %s today\nTo:          %s\nHeld for:    %s\nLook it up:  Mail Console tab (message trace)\nTell them:   Messages tab" % [
			f.subject, f.sender, sup[0], when, f.my_addr, "her domain failing DMARC" if was_dmarc else "a mistyped address (her bounce)"],
		"mail": mail,
		"chat": chat,
		"question": "Trace the resent email in the Mail Console (T), tell %s what happened on the Messages tab (C), then close it" % c.first,
		"options": [
			"Done: %s has the email now" % c.first,
			"Hold: waiting on the sender to fix it and resend",
		],
		"answer": 1 if hold else 0,
		"hints": ["Open the Mail Console. %s" % before, (auth_why + " " + where_why).strip_edges(), todo],
		"explain": "Back from hold, and the resend is in the trace. %s %s" % [auth_why, where_why] if auth_why != ""
			else "Back from hold: this time it reached us. %s" % where_why,
	}
	if hold:  # her IT finishes the fix and she resends again (the next one gets through)
		out.fu = {"kind": "missing", "c": c.duplicate(), "mail": mail.duplicate(true), "case": "dmarc", "sup": sup.duplicate(),
			"sf": sf, "sender": f.sender, "s_addr": f.s_addr, "doc": f.doc, "subject": f.subject, "my_addr": f.my_addr, "ip": f.ip,
			"again": true, "after": at, "esp": unaligned, "waiting": "%s's IT to finish fixing her domain's email setup" % sf}
	return out


# ---------------------------------------------------------------- account lockout
## Done in Toolbox > Accounts: check the callback number against the mobile on file, then either
## unlock + reset + require a change at next sign-in, or touch nothing and refuse.
## Day 36, locked out again: some callers changed their password yesterday, know the new one, and keep
## getting locked out. Their Lockouts (DC01's event 4740) name the caller computer still sending the old
## password: RDS01 (a session left open from before the change), NPS01 (their phone joining the staff
## Wi-Fi) or their own PC (an old saved password in Credential Manager). Tell them on the Messages tab
## what to fix, unlock, and leave the password alone. Unverified callers are refused as before.
const LOCK_SOURCES := ["rds", "wifi", "saved"]
const LOCK_TELL := {   # what you can tell the caller: [message, what it fixes (for the wrong-telling line)]
	"rds": ["You're still signed in on RDS01, the remote desktop server, from before you changed your password. Once I've unlocked you, sign in there with the new one and sign out properly",
		"sign out of RDS01"],
	"wifi": ["Your phone's still joining the office Wi-Fi with your old password. Forget the network on it, then join again with the new one",
		"rejoin the Wi-Fi on their phone"],
	"saved": ["Your PC still has your old password saved for the file server. Remove it in Credential Manager, under Windows Credentials",
		"clear the saved password on their PC"],
}
const LOCK_REPLY := {  # the same whether it's the right fix or not: the caller can't tell
	"rds": "OK! I'll sign in there with my new password and sign out properly.",
	"wifi": "Done, my phone's forgotten the Wi-Fi. I'll join it again with the new password.",
	"saved": "OK, I'll clear that out of Credential Manager now.",
}


func _make_lockout(c: Dictionary) -> Dictionary:
	var genuine := rng.randf() < 0.65
	var exec := rng.randf() < 0.3
	var again := rng.randf() < 0.45
	genuine = demo.get("lockout_genuine", genuine)  # the clip can pick the case it shows
	exec = demo.get("lockout_exec", exec)
	again = demo.get("lockout_again", again)
	var title: String = "Director" if exec else _pick(["Office Manager", "Accounts", "Reception", "Project Lead"])
	var acct := _directory(c, title)
	var u: Dictionary = acct.users[acct.target]
	var on_file: String = u.mobile
	var rang := on_file
	if not genuine:
		rang = "%04d" % ((int(on_file) + rng.randi_range(11, 8000)) % 10000)
	acct.lockout = true  # Accounts shows each user's Lockouts (DC01's event 4740)
	if again:
		return _lockout_again(c, acct, u, genuine, exec, title, on_file, rang)
	var pc: String = u.device.get_slice(" ", 0)
	var at: int = maxi(7 * 60 + 30, now_mins - rng.randi_range(3, 25))
	u.locked = true
	u.pwd = "last set %d days ago" % rng.randi_range(20, 80)  # before the holidays they mention
	u.lock_info = "today %s after 5 bad passwords" % _clock(at)
	u.lockouts = ["%-8s Locked out (4740)   caller computer: %s" % [_clock(at), pc]]
	u.lock_from = "%s is %s's own PC (Devices, above): the bad passwords were typed there." % [pc, c.first]
	acct.orig = acct.users.duplicate(true)
	acct.goal = {"hold": not genuine, "sam": c.sam, "unlock": true, "reset": true, "must_change": true, "add": [],
		"hold_why": "the callback number isn't the one on file, so the caller was never verified"}
	acct.erase("target")
	return {
		"priority": 1 if exec else 2,
		"subject": "Locked out of my account",
		"body": "%s (%s) is on the phone: \"I've been locked out. I think I forgot my password over the holidays, and I've got a meeting in ten minutes!\"" % [c.user, title],
		"info_title": "Call notes",
		"info": "Caller:     says they're %s (%s)\nCallback:   we rang the mobile ending %s that the caller gave us;\n            they answered and confirmed the request\nPolicy:     only act if the callback number matches the mobile\n            on file (Accounts tab)" % [c.user, title, rang],
		"acct": acct,
		"question": "Check the caller on the Accounts tab (T) and fix it there, or refuse",
		"options": [
			"Done: I've fixed the account in Accounts",
			"Refuse: touch nothing, call back on the number on file, flag to security",
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": [
			"Verify the caller before you change anything: open %s in Accounts (watch for a colleague with the same first name) and compare their mobile on file with the number we called back." % c.user,
			("The mobile on file ends %s, the number we called back. They're verified." % on_file if genuine
				else "The mobile on file ends %s, but we called back %s, a number the caller gave us. That proves nothing." % [on_file, rang]),
			("On %s's profile: Unlock, Reset password and turn on Require change at next sign-in. Then press Done on the Ticket tab." % c.user if genuine
				else "Change nothing in Accounts. Press Refuse on the Ticket tab, then call back on the number on file and flag it to security."),
		],
		"explain": ("The callback number is the mobile on file, so the caller is verified. Unlock, reset the password and require a change at next sign-in so only they know the new one."
			if genuine else
			"The mobile on file ends %s, not %s. Calling back a number the caller gives you proves nothing: refuse, call back on the number on file and flag it to security." % [on_file, rang]),
	}


## Day 36: locked out again. They changed their password yesterday and something still sends the old one.
func _lockout_again(c: Dictionary, acct: Dictionary, u: Dictionary, genuine: bool, exec: bool, title: String, on_file: String, rang: String) -> Dictionary:
	var src: String = demo.get("lockout_src", _pick(LOCK_SOURCES))
	var pc: String = u.device.get_slice(" ", 0)
	var caller: String = {"rds": "RDS01", "wifi": "NPS01", "saved": pc}[src]
	if src == "wifi" and not "iPhone" in u.methods:  # an iPhone names itself in DHCP (Androids often don't)
		u.methods = "Authenticator app (%s)" % _pick(["iPhone 15", "iPhone 13"])
	var phone: String = u.methods.get_slice("(", 1).trim_suffix(")")
	var changed := 15 * 60 + rng.randi_range(40, 59)  # yesterday afternoon
	# The old password starts failing within minutes of the change and the account locks; the lockout
	# policy unlocks it after 30 minutes and it locks again. RDS01 keeps at it overnight; a phone or a PC
	# only while it's in the office. Today the helpdesk unlocked it, and minutes later it locked again.
	var first := changed + rng.randi_range(5, 20)       # yesterday
	var last := now_mins - rng.randi_range(3, 8)        # the lockout they're ringing about
	var unlocked := last - rng.randi_range(4, 12)       # the helpdesk's unlock, minutes before
	var mins: int = (24 * 60 - first + last) if src == "rds" else (17 * 60 + 30 - first) + maxi(0, last - (7 * 60 + 40))
	@warning_ignore("integer_division")
	var times: int = maxi(3, mins / 30)
	u.locked = true
	u.pwd = "last set yesterday %s (changed by %s)" % [_clock(changed), c.first]
	u.lock_info = "today %s after 5 bad passwords" % _clock(last)
	u.lockouts = [
		"%-8s Locked out (4740)   caller computer: %s" % [_clock(last), caller],
		"%-8s Unlocked by the helpdesk (4767)" % _clock(unlocked),
		"         Before that: locked out %d times since yesterday %s (4740), every one from %s: each lockout ends after 30 minutes, then it locks again" % [times, _clock(first), caller],
		"Yesterday %s  Password changed by %s (4723)" % [_clock(changed), c.sam],
	]
	var mac := "%02X-%02X-%02X-%02X-%02X-%02X" % [rng.randi_range(0, 63) * 4 + 2, rng.randi() % 256, rng.randi() % 256, rng.randi() % 256, rng.randi() % 256, rng.randi() % 256]
	var host := "%ss-%s" % [c.first, phone.get_slice(" ", 0)]
	u.lock_from = {
		"rds": "RDS01 sessions: %s  Disconnected, signed in yesterday %s (before the password change)." % [c.sam, _clock(changed - rng.randi_range(30, 200))],
		"wifi": "NPS01 log (event 6273): staff Wi-Fi sign-in denied for %s, wrong user name or password, every few minutes. Calling station %s: FW01's DHCP leases from yesterday morning give that address to %s." % [c.sam, mac, host],
		"saved": "%s is %s's own PC (Devices, above), and they were signed in to it with the new password before it locked." % [pc, c.first],
	}[src]
	acct.orig = acct.users.duplicate(true)
	var why: String = {"rds": "their open session on RDS01", "wifi": "their phone on the staff Wi-Fi", "saved": "an old saved password on %s" % pc}[src]
	acct.goal = {"hold": not genuine, "sam": c.sam, "unlock": true, "reset": false, "must_change": false, "add": [],
		"hold_why": "the callback number isn't the one on file, so the caller was never verified",
		"reset_wrong": "Reset a password %s already knows: %s still sends the old one and will lock the account again, and now there's another new password to learn" % [c.first, why],
		"must_wrong": "Required another password change: %s changed it yesterday, and %s is what keeps locking the account" % [c.first, why]}
	acct.erase("target")
	# The chat: optional context, then tell them what to fix (one telling is right if they're verified)
	var tells: Array = []
	for k in LOCK_SOURCES:
		var a := {"q": LOCK_TELL[k][0], "a": LOCK_REPLY[k], "need": genuine and k == src}
		if not genuine:
			a.wrong = "Talked an unverified caller through %s's account and devices: save it for the real %s, on the number on file" % [c.user, c.first]
		elif k == src:
			a.missing = "You never told %s what's still sending the old password (%s), so it'll lock them out again" % [c.first, why]
		else:
			a.wrong = "Told %s to %s, but the lockouts come from %s" % [c.first, LOCK_TELL[k][1], caller]
		tells.append(a)
	_shuffle(tells)
	var asks: Array = [
		{"q": "When did you last change your password?", "a": "Yesterday afternoon, when it asked me to. I know the new one, I've been typing it right!", "need": false},
		{"q": "What do you use your work account on?", "a": "My PC, my phone's on the office Wi-Fi, and I use the remote desktop server when I work from home.", "need": false},
	]
	asks.append_array(tells)
	var chat := {"with": c.user, "about": "Chat with %s: ask, or tell them what's still locking them out." % c.user,
		"log": [{"me": false, "text": "Can you see why it keeps happening? I'm typing the new password right, I promise!"}], "asks": asks}
	var fix: String = {"rds": "sign in to RDS01 with the new password and sign out properly", "wifi": "forget the staff Wi-Fi on their phone and join again with the new password",
		"saved": "remove the old saved password in Credential Manager (Windows Credentials)"}[src]
	var src_why: String = {"rds": "RDS01 is the remote desktop server, and their session there has been open (Disconnected) since before the password change. Whatever runs in it keeps trying the old password",
		"wifi": "NPS01 is the staff Wi-Fi's sign-in (RADIUS) server, and its log shows their phone failing to join with the old password every few minutes",
		"saved": "that's their own PC, where they signed in with the new password, so it's an old saved password on it, the usual one being a file server credential in Credential Manager"}[src]
	return {
		"priority": 1 if exec else 2,
		"subject": "Locked out AGAIN",
		"body": "%s (%s) is on the phone: \"I'm locked out again! I changed my password yesterday and I know the new one. You unlocked me a few minutes ago and it's happened again already!\"" % [c.user, title],
		"info_title": "Call notes",
		"info": "Caller:     says they're %s (%s)\nCallback:   we rang the mobile ending %s that the caller gave us;\n            they answered and confirmed the request\nEarlier:    the helpdesk unlocked this account at %s\nPolicy:     only act if the callback number matches the mobile\n            on file (Accounts tab)" % [c.user, title, rang, _clock(unlocked)],
		"acct": acct,
		"chat": chat,
		"question": "Check the caller and their Lockouts in Accounts (T), tell them what to fix (C), then close it, or refuse",
		"options": [
			"Done: I've fixed the account in Accounts",
			"Refuse: touch nothing, call back on the number on file, flag to security",
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": [
			"Verify the caller first: compare %s's mobile on file in Accounts with the number we called back. Then read their Lockouts: which computer keeps sending the bad passwords?" % c.user,
			("Verified: the mobile on file ends %s. The lockouts all come from %s: %s." % [on_file, caller, src_why] if genuine
				else "The mobile on file ends %s, but we called back %s, a number the caller gave us. That proves nothing." % [on_file, rang]),
			("Tell %s on the Messages tab to %s, then Unlock them in Accounts. No reset: they know their new password. Then press Done." % [c.first, fix] if genuine
				else "Change nothing in Accounts and don't tell them anything about the account or its devices. Press Refuse on the Ticket tab, then call back on the number on file and flag it to security."),
		],
		"explain": ("Verified: the callback number is the mobile on file. Every lockout (event 4740 on DC01) names %s as the caller computer: %s. Until that stops, each unlock lasts minutes. Tell them to %s, then unlock the account. Leave the password alone: a reset wouldn't stop %s." % [caller, src_why, fix, why]
			if genuine else
			"The mobile on file ends %s, not %s. Calling back a number the caller gives you proves nothing: refuse, call back on the number on file and flag it to security. Don't talk an unverified caller through the account's devices either." % [on_file, rang]),
	}


# ---------------------------------------------------------------- file share access
## Done in Toolbox > Accounts: tick the right group for the right user, or hold for approval.
## Done in Toolbox > Accounts after checking Toolbox > Client Wiki: only the data's owner or their
## listed deputy can approve access to a share (not a line manager, not another department's owner).
## Approved by one of them: add the one group that fits (Read or Modify) and nothing else. Otherwise hold.
const DEPTS := ["Finance", "HR", "Projects", "Marketing"]


func _make_share(c: Dictionary) -> Dictionary:
	var wiki := wiki_page(c.client)
	var guard := 0
	while c.user in wiki.people and guard < 200:  # the requester isn't on the client's wiki page
		guard += 1
		c.first = _pick(FIRST)
		c.last = _pick(LAST)
		c.user = "%s %s" % [c.first, c.last]
		c.sam = (c.first.substr(0, 1) + c.last).to_lower()
	var depts: Array = DEPTS.duplicate()
	_shuffle(depts)
	var dept: String = depts[0]
	var own: Dictionary = wiki.owners[dept]
	var edit := rng.randf() < 0.5
	var roll := rng.randf()
	var who: String = "owner" if roll < 0.3 else ("deputy" if roll < 0.5 else ("other" if roll < 0.7 else ("lead" if roll < 0.85 else "none")))
	who = demo.get("share_who", who)  # the clip can pick the case it shows
	var approver := ""
	var other_dept := ""
	if who == "owner":
		approver = own.owner
	elif who == "deputy":
		approver = own.deputy
	elif who == "other":
		other_dept = depts[1]
		approver = wiki.owners[other_dept].owner
	elif who == "lead":
		guard = 0
		while guard < 200:
			guard += 1
			approver = "%s %s" % [_pick(FIRST), _pick(LAST)]
			if not approver.begins_with(c.first + " ") and not approver in wiki.people:
				break
	var approved := who in ["owner", "deputy"]
	var right := "GG_%s_%s" % [dept, "Modify" if edit else "Read"]
	var job: String = _pick(["Office Manager", "Accounts", "Reception", "Project Lead", "Designer"])
	var acct := _directory(c, job, dept)
	acct.orig = acct.users.duplicate(true)
	var hold_why := "nobody approved it, and only the %s data's owner (%s) or deputy (%s) can" % [dept, own.owner, own.deputy]
	if who == "other":
		hold_why = "%s owns the %s data, not %s, so their approval doesn't count" % [approver, other_dept, dept]
	elif who == "lead":
		hold_why = "%s isn't the %s data's owner or deputy on the Client Wiki, so their approval doesn't count" % [approver, dept]
	acct.goal = {"hold": not approved, "sam": c.sam, "unlock": false, "reset": false, "must_change": false, "add": [right],
		"hold_why": hold_why}
	acct.erase("target")
	var approval_line := "Approval:  none. %s says \"my manager's fine with it\"" % c.first
	if who == "lead":
		approval_line = "Approval:  %s in the PSA: \"Approved, I'm %s's team leader\"" % [approver, c.first]
	elif who != "none":
		approval_line = "Approval:  %s in the PSA: \"Approved\"" % approver
	var meaning := ""
	match who:
		"owner": meaning = "%s is the %s data's owner on the Client Wiki, so the approval counts." % [approver, dept]
		"deputy": meaning = "%s is listed as the %s data's deputy on the Client Wiki, so the approval counts." % [approver, dept]
		"other": meaning = "%s is on the Client Wiki, but as the owner of the %s data, not %s. That approval doesn't count here." % [approver, other_dept, dept]
		"lead": meaning = "%s isn't the %s data's owner or deputy on the Client Wiki. A team leader can't approve access to data they don't own." % [approver, dept]
		"none": meaning = "There's no approval at all. \"My manager's fine with it\" from the requester isn't approval from the %s data's owner." % dept
	if approved:
		meaning += " Ask %s on the Messages tab what they need: editing the files needs Modify, viewing them only needs Read & execute." % c.first
	var explain := ""
	if approved:
		explain = "%s is the %s data's %s on the Client Wiki, so it's approved. %s said they need to %s the files, and the request didn't say, so asking was the only way to know. Least privilege: add %s to %s and nothing more. They sign out and back in for the new group to apply." % [
			approver, dept, who, c.first, "edit" if edit else "only view", c.first, right]
	else:
		var why := "Nobody has approved it"
		if who == "other":
			why = "%s owns the %s data, not %s" % [approver, other_dept, dept]
		elif who == "lead":
			why = "%s is a team leader, not the %s data's owner or deputy" % [approver, dept]
		explain = "%s. Only the data's owner or their deputy can approve access to it (Client Wiki), so change nothing and ask %s or %s to approve it in the PSA." % [
			why, own.owner, own.deputy]
	var said: String = _pick(["I need to update the %s spreadsheets every week now, so I'll be editing them." % dept,
		"Edit, please: I'm taking over some of the %s paperwork and need to save changes." % dept] if edit
		else ["Just to read them. I need to look up a few old %s reports, I won't change anything." % dept,
		"Only to view them: I'm checking some %s figures for a report. No changes." % dept])
	var who_said := "I asked %s, and they've approved it in the ticket." % approver
	if who == "lead":
		who_said = "%s, my team leader. They've approved it in the ticket." % approver
	elif who == "none":
		who_said = "My manager's fine with it. Does someone else need to approve it?"
	var chat := {
		"with": c.user, "about": "Chat with %s (%s), who asked for the access." % [c.user, job],
		"log": [{"me": false, "text": "Hi, can I please get access to the %s folder? Thanks!" % dept}],
		"asks": [
			{"q": "Do you need to change the files, or only open and read them?", "a": said, "need": approved,
				"missing": "You never asked %s whether they need to edit the files or only view them, so the access level was a guess" % c.first},
			{"q": "Who approved this?", "a": who_said, "need": false},
			{"q": "Which folder is it, exactly?", "a": "\\\\FS01\\%s, the %s share." % [dept, dept], "need": false},
		],
	}
	var out := {
		"priority": 3,
		"subject": "Need access to the %s share" % dept,
		"body": "%s asked in chat: \"Can I please get access to the %s folder?\" It doesn't say whether they need to view the files or edit them." % [c.user, dept],
		"chat": chat,
		"info_title": "Request",
		"info": "Share:     \\\\FS01\\%s\nNTFS:      GG_%s_Read (Read & execute), GG_%s_Modify (Modify)\nAsked for: access for %s (view or edit? ask them: Messages tab)\n%s\nPolicy:    the data's owner or deputy approves (Client Wiki)" % [dept, dept, dept, c.user, approval_line],
		"acct": acct,
		"wiki": true,
		"question": "Check the Client Wiki (W), ask what they need (C), then grant it in Accounts (T) or hold",
		"options": [
			"Done: I've granted it in Accounts",
			"Hold: change nothing, get the %s data owner's approval first" % dept,
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": [
			"Open the Client Wiki tab and find who owns the %s data and who their deputy is, then compare with who approved this request. On the Messages tab, ask %s whether they need to view the files or edit them." % [dept, c.first],
			meaning,
			("On the Messages tab (C), ask %s whether they need to change the files: they need to %s them. Then open %s in Accounts (not their namesake), tick %s and nothing else, and press Done." % [c.first, "edit" if edit else "only view", c.user, right] if approved
				else "Change nothing in Accounts and press Hold: %s or %s has to approve it in the PSA first." % [own.owner, own.deputy]),
		],
		"explain": explain,
	}
	if not approved:  # held right: the data's owner or deputy approves it later and it comes back (follow_up)
		out.fu = {"kind": "share", "c": c.duplicate(), "dept": dept, "edit": edit, "job": job, "right": right,
			"acct": acct.duplicate(true), "chat": chat.duplicate(true),
			"waiting": "the %s data's owner or deputy to approve it" % dept}
	return out


# ---------------------------------------------------------------- shared mailbox access (Day 34)
## Done in Toolbox > Accounts: a team's shared mailbox has its own entry with its permissions. The caller
## wants into it; it belongs to a department, so (like a share) only that data's owner or deputy on the
## Client Wiki can approve it. Approved: ask what they need, then give exactly that: Full Access to read
## it, plus Send As (replies come from the mailbox's address alone) or Send on Behalf ("Priya Patel on
## behalf of Accounts Team") if they send from it. Never reset or hand out the mailbox's password.
const MBX := {"Finance": ["accounts", "Accounts Team"], "HR": ["hr", "HR Team"], "Projects": ["projects", "Projects Team"],
	"Marketing": ["marketing", "Marketing Team"]}
const MBX_NEEDS := ["read", "send_as", "behalf"]
const MBX_PERMS := {"full": "Full Access", "send_as": "Send As", "behalf": "Send on Behalf"}


func _make_mailbox(c: Dictionary) -> Dictionary:
	var wiki := wiki_page(c.client)
	var guard := 0
	while c.user in wiki.people and guard < 200:  # the requester isn't on the client's wiki page
		guard += 1
		c.first = _pick(FIRST)
		c.last = _pick(LAST)
		c.user = "%s %s" % [c.first, c.last]
		c.sam = (c.first.substr(0, 1) + c.last).to_lower()
	var depts: Array = DEPTS.duplicate()
	_shuffle(depts)
	var dept: String = depts[0]
	var need: String = demo.get("mbx_need", _pick(MBX_NEEDS))
	var roll := rng.randf()
	var who: String = "owner" if roll < 0.3 else ("deputy" if roll < 0.55 else ("other" if roll < 0.7 else ("lead" if roll < 0.85 else "none")))
	who = demo.get("mbx_who", who)
	var approver := ""
	var other_dept: String = depts[1]
	if who == "owner":
		approver = wiki.owners[dept].owner
	elif who == "deputy":
		approver = wiki.owners[dept].deputy
	elif who == "other":
		approver = wiki.owners[other_dept].owner
	elif who == "lead":
		guard = 0
		while guard < 200:
			guard += 1
			approver = "%s %s" % [_pick(FIRST), _pick(LAST)]
			if not approver.begins_with(c.first + " ") and not approver in wiki.people:
				break
	var job: String = _pick(["Office Manager", "Accounts", "Reception", "Admin Officer", "Project Lead"])
	var acct := _directory(c, job)
	acct.erase("target")
	var colleagues: Array = acct.users.filter(func(x: Dictionary) -> bool: return x.sam != c.sam)
	var others: Array = colleagues.filter(func(x: Dictionary) -> bool: return not x.name.begins_with(c.first + " "))
	if others.is_empty():  # every colleague shares the caller's first name: keep the closest namesake out
		others = colleagues.slice(1) if colleagues.size() > 1 else colleagues
	# The department's mailbox, and another team's beside it, each with a few people already in it.
	var boxes: Array = []
	for d in [dept, depts[2]]:
		var holders: Array = (others if d == dept else colleagues).duplicate()  # the namesake isn't in theirs yet
		_shuffle(holders)
		var full: Array = [holders[0].sam]
		var send_as: Array = [holders[0].sam] if rng.randf() < 0.5 else []
		if holders.size() > 1 and rng.randf() < 0.5:
			full.append(holders[1].sam)
		boxes.append({
			"name": MBX[d][1], "sam": MBX[d][0], "upn": "%s@%s" % [MBX[d][0], c.domain], "title": "Shared mailbox (%s)" % d,
			"locked": false, "lock_info": "", "pwd": "never used: nobody signs in to a shared mailbox",
			"reset": false, "must_change": false, "mobile": "none", "methods": "none", "licence": "None",
			"device": "none", "groups": [], "shared": true, "blocked": true,
			"mbx": {"type": "Shared", "gb": snappedf(rng.randf_range(1.5, 24.0), 0.1), "full": full, "send_as": send_as, "behalf": []},
		})
	acct.users.append_array(boxes)
	acct.orig = acct.users.duplicate(true)
	acct.mailbox = true
	var s := {"dept": dept, "need": need, "who": who, "approver": approver, "other_dept": other_dept, "job": job,
		"pwd_ask": rng.randf() < 0.4}
	var t := _mailbox_ticket(c, wiki, acct, s)
	if not who in ["owner", "deputy"]:  # held right: the data's owner or deputy approves it later and it comes back
		t.fu = {"kind": "mailbox", "c": c.duplicate(), "acct": acct.duplicate(true), "s": s.duplicate(),
			"waiting": "the %s data's owner or deputy to approve it" % dept}
	return t


## Back from hold: the department's data owner or deputy has approved it in the PSA. Still ask what they need.
func _follow_mailbox(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var wiki := wiki_page(c.client)
	var acct: Dictionary = f.acct.duplicate(true)
	acct.users = acct.orig.duplicate(true)
	var s: Dictionary = f.s.duplicate()
	s.who = "owner" if rng.randf() < 0.6 else "deputy"
	s.approver = wiki.owners[s.dept][s.who]
	return _mailbox_ticket(c, wiki, acct, s, true)


func _mailbox_ticket(c: Dictionary, wiki: Dictionary, acct: Dictionary, s: Dictionary, back := false) -> Dictionary:
	var dept: String = s.dept
	var need: String = s.need
	var who: String = s.who
	var approver: String = s.approver
	var own: Dictionary = wiki.owners[dept]
	var addr := "%s@%s" % [MBX[dept][0], c.domain]
	var box: String = MBX[dept][1]
	var approved: bool = who in ["owner", "deputy"]
	var hold_why := "nobody approved it, and only the %s data's owner (%s) or deputy (%s) can" % [dept, own.owner, own.deputy]
	if who == "other":
		hold_why = "%s owns the %s data, not %s, so their approval doesn't count" % [approver, s.other_dept, dept]
	elif who == "lead":
		hold_why = "%s isn't the %s data's owner or deputy on the Client Wiki, so their approval doesn't count" % [approver, dept]
	var said := ""
	var how := ""
	match need:
		"read":
			said = "Only to read it. I'm keeping an eye on what comes in to %s and filing it into folders. The team answers them, I won't send anything from it." % addr
			how = "Full Access only: they read and file the mail but never send from it"
		"send_as":
			said = "I'll be reading what comes in and replying to it. The replies have to come from %s itself: people should only ever see the %s address, not my name." % [addr, box]
			how = "Full Access to read it, plus Send As so replies come from %s alone" % addr
		"behalf":
			said = "I'll read what comes in and answer some of it. %s wants people to see who actually replied, so it should show my name and the team's, like \"%s on behalf of %s\"." % [own.owner.get_slice(" ", 0), c.user, box]
			how = "Full Access to read it, plus Send on Behalf so replies show \"%s on behalf of %s\"" % [c.user, box]
	acct.goal = {"hold": not approved, "sam": c.sam, "mbx": MBX[dept][0], "need": need, "unlock": false, "reset": false,
		"must_change": false, "add": [], "hold_why": hold_why,
		"held_msg": "%s approved it, and they're the %s data's %s on the Client Wiki: give %s %s" % [approver, dept, who, c.first, how]}
	var who_said := "I asked %s, and they've approved it in the ticket." % approver
	if who == "lead":
		who_said = "%s, my team leader. They've approved it in the ticket." % approver
	elif who == "none":
		who_said = "%s said it'd be fine. Does someone have to approve it?" % ["My manager", "The team"][rng.randi() % 2]
	elif back:
		who_said = "%s did. They've approved it in the ticket." % approver
	var opening := "Hi, can I get into the %s mailbox (%s)? I'm helping the %s team out." % [box, addr, dept]
	if back:
		opening = "Hi again! %s has approved it now. Can I get into %s?" % [approver, addr]
	elif s.pwd_ask:
		opening += " Or could someone just send me its password? That's probably quicker."
	var chat := {
		"with": c.user, "about": "Chat with %s (%s), who wants into the %s mailbox." % [c.user, s.job, box],
		"log": [{"me": false, "text": opening}],
		"asks": [
			{"q": "What will you do in it: just read the mail, or send from it too? How should your emails show up?", "a": said, "need": approved,
				"missing": "You never asked %s what they need to do in the mailbox, so the access you gave was a guess" % c.first},
			{"q": "Who approved this?", "a": who_said, "need": false},
			{"q": "Can't you use your own mailbox?", "a": "Not really: the %s emails all go to %s, and the team needs them kept in one place." % [dept, addr], "need": false},
		],
	}
	var approval_line := "Approval:  none. %s says it'll be fine" % c.first
	if who == "lead":
		approval_line = "Approval:  %s in the PSA: \"Approved, I'm %s's team leader\"" % [approver, c.first]
	elif who != "none":
		approval_line = "Approval:  %s in the PSA: \"Approved\"%s" % [approver, " (after we held it)" if back else ""]
	var meaning := ""
	match who:
		"owner": meaning = "%s is the %s data's owner on the Client Wiki, and %s is the %s team's mailbox, so the approval counts." % [approver, dept, addr, dept]
		"deputy": meaning = "%s is listed as the %s data's deputy on the Client Wiki, and %s is the %s team's mailbox, so the approval counts." % [approver, dept, addr, dept]
		"other": meaning = "%s is on the Client Wiki, but as the owner of the %s data. %s is the %s team's mailbox, so that approval doesn't count." % [approver, s.other_dept, addr, dept]
		"lead": meaning = "%s isn't the %s data's owner or deputy on the Client Wiki. A team leader can't approve access to a mailbox their team doesn't own." % [approver, dept]
		"none": meaning = "There's no approval at all, and the requester saying it's fine isn't approval from the %s data's owner." % dept
	if approved:
		meaning += " Full Access lets someone open the mailbox and read it, but not send from it. Send As sends as the mailbox alone; Send on Behalf shows the sender's name too."
	var explain := ""
	if approved:
		explain = "%s is the %s data's %s on the Client Wiki, so it's approved. %s needs %s. Full Access opens the mailbox and its mail but can't send; Send As and Send on Behalf are two different ways to send from it, so give only the one that fits (with both, Exchange sends as the mailbox alone). Never hand out a shared mailbox's password: its sign-in stays blocked and people open it with their own account. Outlook on the desktop adds the mailbox by itself (it can take up to an hour); in Outlook on the web they add it by hand." % [
			approver, dept, who, c.first, how]
	else:
		var why := "Nobody has approved it"
		if who == "other":
			why = "%s owns the %s data, not %s" % [approver, s.other_dept, dept]
		elif who == "lead":
			why = "%s is a team leader, not the %s data's owner or deputy" % [approver, dept]
		explain = "%s. %s is the %s team's mailbox, and only that data's owner or their deputy can approve access to it (Client Wiki), so change nothing and ask %s or %s to approve it in the PSA." % [
			why, addr, dept, own.owner, own.deputy]
		if s.pwd_ask:
			explain += " And never send anyone a shared mailbox's password, approved or not."
	var short_need: String = {"read": "Full Access and nothing else", "send_as": "Full Access and Send As", "behalf": "Full Access and Send on Behalf"}[need]
	return {
		"priority": 3,
		"subject": "Access to the %s mailbox%s" % [box, " (approved)" if back else ""],
		"body": ("Back from hold: %s has approved %s's request in the PSA. It still doesn't say what %s needs to do in the mailbox." % [approver, c.user, c.first] if back
			else "%s asked in chat: \"Can I get into the %s mailbox?\" It doesn't say whether they only need to read it or send from it too." % [c.user, box]),
		"chat": chat,
		"info_title": "Request",
		"info": "Mailbox:   %s (%s, shared mailbox of the %s team)\nAsked for: access for %s (read it, or send from it too? ask them: Messages tab)\n%s\nPolicy:    the %s data's owner or deputy approves (Client Wiki)" % [addr, box, dept, c.user, approval_line, dept],
		"acct": acct,
		"wiki": true,
		"question": "Check the Client Wiki (W), ask what they need (C), then set the mailbox's permissions in Accounts (T) or hold",
		"options": [
			"Done: I've set the mailbox's permissions in Accounts",
			"Hold: change nothing, get the %s data owner's approval first" % dept,
		],
		"answer": 0 if approved else 1,
		"hints": [
			"Open the Client Wiki tab: who owns the %s data, and who's their deputy? Compare that with who approved it. Then ask %s on the Messages tab what they'll do in the mailbox." % [dept, c.first],
			meaning,
			("Ask %s on the Messages tab (C). Then in Accounts open %s (the shared mailbox, not the person), find %s (not their namesake) under its permissions, give %s, and press Done." % [c.first, box, c.user, short_need] if approved
				else "Change nothing in Accounts and press Hold: %s or %s has to approve it in the PSA first." % [own.owner, own.deputy]),
		],
		"explain": explain,
	}


## Toolbox > Client Wiki: each client's page, the same every time for that client (seeded from its
## name, not the shift). Who owns each department's data (and their deputy), the client's procedures.
## people = every name on the page, so tickets can pick someone who isn't on it.
const WIKI_ABOUT := {
	"Greenfield Wines": "Family winery with a tasting room and a small office", "Ironbridge Freight": "Road freight depot and dispatch office",
	"Maple & Stone Legal": "Law firm: partners, lawyers and support staff", "Clearwater Dental": "Dental practice with two treatment rooms and a front desk",
	"Oakline Architects": "Architecture studio working on big CAD and image files", "Summit Physio": "Physiotherapy clinic with a reception desk and treatment rooms",
	"Bluepeak Logistics": "Warehouse and logistics office", "Riverbend Realty": "Real estate agency: sales and property management",
}
const HEAVY_DEPTS := ["Projects", "Marketing", "Finance"]
const HEAVY_WHY := {"Projects": "they run 3D design and CAD software", "Marketing": "they edit video",
	"Finance": "they work in very large spreadsheets and reporting models"}
const OWNER_TITLES := {"Finance": ["Finance Manager", "Senior Accountant"], "HR": ["HR Manager", "HR Advisor"],
	"Projects": ["Projects Manager", "Senior Project Lead"], "Marketing": ["Marketing Manager", "Marketing Coordinator"]}


static func wiki_page(client: String) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = client.hash()
	var domain := ""
	for c in CLIENTS:
		if c[0] == client:
			domain = c[1]
	var people: Array = []
	var sams: Array = []
	while people.size() < 9:  # a director, then an owner and a deputy for each department's data
		var f: String = FIRST[r.randi() % FIRST.size()]
		var l: String = LAST[r.randi() % LAST.size()]
		var sam := (f.substr(0, 1) + l).to_lower()
		if not sam in sams:
			sams.append(sam)
			people.append("%s %s" % [f, l])
	var owners := {}
	for i in DEPTS.size():
		var d: String = DEPTS[i]
		owners[d] = {"owner": people[1 + i * 2], "owner_title": OWNER_TITLES[d][0],
			"deputy": people[2 + i * 2], "deputy_title": OWNER_TITLES[d][1]}
	var hours := "%d:%s am to 5:%s pm, Monday to Friday" % [7 + r.randi() % 2, ["00", "30"][r.randi() % 2], ["00", "30"][r.randi() % 2]]
	# Laptop standard (Imaging Bench tickets): which department needs the bigger RAM, and the Autopilot tags
	var heavy: String = HEAVY_DEPTS[r.randi() % HEAVY_DEPTS.size()]
	var prefix := domain.substr(0, 3).to_upper()
	var laptops := {"heavy": heavy, "heavy_why": HEAVY_WHY[heavy], "ram": 16, "heavy_ram": 32,
		"tag": "%s-Staff" % prefix, "shared_tag": "%s-Shared" % prefix}
	return {
		"client": client, "domain": domain, "about": WIKI_ABOUT.get(client, "Small business"),
		"hours": hours,
		"director": people[0], "owners": owners, "people": people, "laptops": laptops,
		"servers": ["DC01: domain controller and DNS", "FS01: file server (the Finance, HR, Projects and Marketing shares)",
			"PRINT01: print server", "RDS01: remote desktop server (staff sign in to it when working from home)",
			"NPS01: Wi-Fi sign-in server (RADIUS): staff join the office Wi-Fi with their own user name and password",
			"FW01: firewall and internet link"],
		"procedures": [
			"Access to a share: only that data's owner or their deputy (below) can approve it, in writing in the PSA. Nobody else can: not a line manager, a team leader, or another department's owner. Grant the least access that does the job.",
			"Shared mailboxes (accounts@, hr@, projects@, marketing@) belong to that department: the same data owner or deputy approves access, in the PSA. Full Access to read it; add Send As or Send on Behalf only for someone who sends from it. Never give out a shared mailbox's password: its sign-in stays blocked.",
			"Identity checks before you act on a caller's request (unlock or reset their password, change their MFA or devices, read out a BitLocker key): call back on the mobile on file in Accounts (if their phone is lost, their desk phone on file instead), never on a number the caller gives you. Containing a compromised account (reset the password, revoke sessions, remove the attacker's methods) doesn't wait for a callback: do it straight away.",
			"Repeat lockouts: find what's still sending the old password before you unlock again. DC01's lockout events (4740) name the caller computer: the user's own PC, RDS01 or NPS01 (the Wi-Fi). Unlock once they've fixed it; don't reset a password they know.",
			"Lost or stolen phone: verify on their desk phone first. A company phone (Corporate in Intune) gets a Wipe; the user's own phone (Personal) gets a Retire, which removes only our apps and data. Revoke their sessions and remove the Authenticator that was on it. If that was their Authenticator and they have the new phone in hand, issue a Temporary Access Pass so they can set it up straight away; never before the phone is there. Tell them to ask their carrier to block the SIM.",
			"Leavers: only the Managing Director or the HR Manager can ask us to close a staff account, in the PSA. Do it once their last day is over (straight away if they're being let go): block sign-in, sign them out everywhere, convert the mailbox to a shared mailbox, give whoever the requester names Full Access, then remove the licence. Never delete the account: the shared mailbox lives on it.",
			"Low disk space: get C: to at least 20 GB free. Windows' own temporary files are safe to remove, and so is OneDrive's Free up space (the files stay in the cloud). Downloads and the Recycle Bin are the user's own files: ask them first. Never delete someone's work to hit the number: if that isn't enough, hold and raise a bigger drive with the client.",
			"Lost or damaged files: FS01's shares are backed up at 06:00 and 18:00 every day. Anyone who can change a folder's files can ask us to restore one there; for anyone else, that data's owner or deputy (below) has to ask, in the PSA; check with them that nobody removed it on purpose before you put it back. Never replace a file without asking what's in the one there now. Staff PCs aren't backed up.",
			"Supplier bank details: never change them because of an email. The client's accounts team confirms by phoning the supplier on the number already in their accounting system.",
		],
	}


## A small user directory for Toolbox > Accounts: the ticket's user plus four colleagues (one with
## the same first name, so you have to open the right profile). `dept` keeps the target out of
## that department's groups. Returns {users, groups, target (index)}.
func _directory(c: Dictionary, title: String, dept := "") -> Dictionary:
	var prefix: String = c.domain.substr(0, 3).to_upper()
	var depts: Array = ["Finance", "HR", "Projects", "Marketing"]
	var groups: Array = ["GG_Staff"]
	for d in depts:
		groups.append_array(["GG_%s_Read" % d, "GG_%s_Modify" % d])
	groups.append("Domain Admins")
	var names: Array = [[c.first, c.last]]
	var guard := 0
	while names.size() < 5 and guard < 200:
		guard += 1
		var f: String = c.first if names.size() == 1 else _pick(FIRST)  # a namesake to tell apart
		var l: String = _pick(LAST)
		var sam := (f.substr(0, 1) + l).to_lower()
		var clash := false
		for n in names:
			if (n[0].substr(0, 1) + n[1]).to_lower() == sam:
				clash = true
		if not clash:
			names.append([f, l])
	var users: Array = []
	var pcs: Array = range(1, 30)
	for i in names.size():
		var f: String = names[i][0]
		var l: String = names[i][1]
		var sam := (f.substr(0, 1) + l).to_lower()
		var g: Array = ["GG_Staff"]
		var home: String = _pick(depts)
		if not (i == 0 and home == dept):
			g.append("GG_%s_%s" % [home, _pick(["Read", "Modify"])])
		var pc: int = pcs.pop_at(rng.randi() % pcs.size())
		users.append({
			"name": "%s %s" % [f, l], "sam": sam, "upn": "%s@%s" % [sam, c.domain],
			"title": title if i == 0 else _pick(["Office Manager", "Accounts", "Reception", "Project Lead", "Designer", "Admin Officer"]),
			"locked": false, "lock_info": "", "pwd": "last set %d days ago" % rng.randi_range(3, 80),
			"reset": false, "must_change": false, "mobile": "%04d" % rng.randi_range(0, 9999),
			"methods": "Authenticator app (%s)" % _pick(["iPhone 15", "Pixel 8", "Galaxy S23", "iPhone 13"]),
			"licence": _pick(["Microsoft 365 Business Premium", "Microsoft 365 Business Standard"]),
			"device": "%s-PC%02d (Windows 11)" % [prefix, pc],
			"groups": g,
		})
	# Shuffle so the caller isn't always first in the list.
	var target_sam: String = users[0].sam
	for i in range(users.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = users[i]
		users[i] = users[j]
		users[j] = tmp
	var target := 0
	for i in users.size():
		if users[i].sam == target_sam:
			target = i
	return {"users": users, "groups": groups, "target": target}


# ---------------------------------------------------------------- printer
## Done in Toolbox > Network Map (scripts/netmap.gd): the queues on PRINT01, the switch ports, FW01's
## DHCP leases and the caller at the printer. Find why nothing prints, then fix it: cancel the failed
## job, resume a paused queue, re-point the port at the printer's new DHCP address (and reserve it), get
## the cable plugged back in or the spare toner fitted (Done), or order toner / log a vendor call (Hold).
const PRINTERS := ["MFP-RECEPTION", "MFP-LEVEL1", "MFP-ACCOUNTS", "MFP-LEVEL2"]
const FAULTS := ["job", "paused", "ip", "cable", "toner_spare", "toner_order", "fuser"]


func _make_printer(c: Dictionary) -> Dictionary:
	var fault: String = _pick(FAULTS)
	fault = demo.get("printer_fault", fault)  # the clip can pick the case it shows
	var names: Array = PRINTERS.duplicate()
	_shuffle(names)
	var mins := rng.randi_range(20, 55)
	var jobs := rng.randi_range(12, 40)
	var users := rng.randi_range(5, 14)
	var mfps: Array = []
	for i in 2:
		var mac := "02:5c:a1:%02x:%02x:%02x" % [rng.randi_range(16, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]
		mfps.append({"name": names[i], "ip": "192.168.10.%d" % (50 + i), "port_ip": "192.168.10.%d" % (50 + i),
			"mac": mac, "dhcp": false, "link": true, "down_since": "", "sw_port": 14 + i, "state": "ready",
			"paused": false, "stuck": {}, "jobs": 0, "oldest": 0, "black": rng.randi_range(25, 90),
			"cmy": [rng.randi_range(20, 95), rng.randi_range(20, 95), rng.randi_range(20, 95)],
			"last_job": "today %d:%02d" % [rng.randi_range(8, 9), rng.randi_range(0, 59)]})
	var t: Dictionary = mfps[0]
	var other: Dictionary = mfps[1]
	t.jobs = jobs
	t.oldest = mins
	t.last_job = "yesterday 17:%02d" % rng.randi_range(0, 30)
	var new_ip := ""
	match fault:
		"job":
			t.stuck = {"doc": _pick(["Invoices_Q3.pdf", "Price_list_scan.pdf", "Plans_full_set.pdf"]), "mb": rng.randi_range(300, 900)}
		"paused":
			t.paused = true
		"ip":
			t.dhcp = true
			new_ip = "192.168.10.%d" % rng.randi_range(100, 199)
			t.ip = new_ip
		"cable":
			t.link = false
			t.down_since = "since 17:%02d yesterday" % rng.randi_range(35, 55)
		"toner_spare", "toner_order":
			t.state = "toner"
			t.black = 0
		"fuser":
			t.state = "fuser"
	var spare: bool = fault == "toner_spare" or (fault != "toner_order" and rng.randf() < 0.5)
	# FW01's DHCP leases: laptops and phones, plus the printer when it's the one that moved
	var leases: Array = []
	var used := {}
	if fault == "ip":
		used[new_ip] = true
	var hosts: Array = ["%s-LT%02d" % [c.domain.substr(0, 3).to_upper(), rng.randi_range(1, 30)], "PHONE-%s" % _pick(FIRST).to_upper(),
		"%s-LT%02d" % [c.domain.substr(0, 3).to_upper(), rng.randi_range(31, 60)], "MEETING-ROOM-TV"]
	for h in hosts:
		var ip := new_ip
		while used.has(ip) or ip == "":
			ip = "192.168.10.%d" % rng.randi_range(100, 199)
		used[ip] = true
		leases.append({"ip": ip, "host": h, "reserved": false, "when": "leased %s" % _pick(["Mon 08:41", "Tue 09:02", "yesterday 08:15", "today 08:20"]),
			"mac": "%02x:%02x:%02x:%02x:%02x:%02x" % [rng.randi_range(0, 255) & 0xfc, rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]})
	if fault == "ip":
		leases.insert(rng.randi_range(0, leases.size()), {"ip": new_ip, "host": t.name, "mac": t.mac, "reserved": false,
			"when": "leased today 07:%02d" % rng.randi_range(10, 50)})
	var changes: Array = ["Last week:  DHCP moved from DC01 to the new firewall, FW01"]
	if fault == "paused":
		changes.append("Last night: printer driver updated for %s on PRINT01 (queue paused for the update)" % t.name)
	else:
		changes.append("Last night: printer driver updated for %s on PRINT01, tested OK" % other.name)
	if rng.randf() < 0.5:
		changes.reverse()
	var hold := fault in ["toner_order", "fuser"]
	var hold_why := ("the black toner is on order and there's no spare onsite" if fault == "toner_order"
		else "the fuser has failed and needs the vendor's technician")
	var net := {"caller": c.first, "users": users, "mfps": mfps, "leases": leases, "changes": changes, "spare": spare,
		"done": [], "goal": {"fault": fault, "mfp": t.name, "other": other.name, "new_ip": new_ip, "hold": hold, "hold_why": hold_why}}
	if rng.randf() < 0.5:
		mfps.reverse()  # the broken one isn't always first on the map
	var explain: String = {
		"job": "PRINT01 could reach %s (ping replied, its web page said Ready and nothing received since yesterday), but one huge job had errored at the top of its queue and everything waited behind it. Cancel that job and the rest print. Restarting the spooler and clearing the spool folder is the last resort for a job that won't delete, and it throws away everyone's waiting jobs." % t.name,
		"paused": "The queue was paused for last night's driver update and never resumed, so Windows held every job. Resume printing on the queue. Restarting the spooler or the printer doesn't unpause a queue.",
		"ip": "DHCP moved to the new firewall last week. When %s's lease from DC01 came up for renewal and DC01 no longer answered, FW01 gave it a new address from its own range, %s, but the queue still sent to %s. Point the port at the new IP, then add a DHCP reservation so it can't move again." % [t.name, new_ip, t.port_ip],
		"cable": "%s's switch port went down at %s, when the desks were moved round it, and its panel said no cable. The cable had been knocked out of the wall socket; once it was back in, the link came up and the queue printed. Its IP never changed, so editing the port or DHCP wouldn't have helped." % [t.name, t.down_since.trim_prefix("since ")],
		"toner_spare": "%s was out of black toner, and there was a spare onsite, so %s fitted it and the queue carried on by itself. Ordering a replacement for the cupboard is fine; nothing on the server needed touching." % [t.name, c.first],
		"toner_order": "%s is out of black toner and the cupboard's empty: order it on the print contract and hold the ticket until it's fitted. The queue will carry on by itself; nothing on the server needs touching. Meanwhile people can print to %s." % [t.name, other.name],
		"fuser": "A fuser fault that comes back after a power cycle is a hardware failure for the vendor's technician, and on-site service is on the contract. Log the call and hold the ticket until they've been; meanwhile urgent jobs like the invoices can go to %s." % other.name,
	}[fault]
	var clue: String = {
		"job": "%s answers ping and its web page says Ready, but one job at the top of its queue has errored and everything is waiting behind it." % t.name,
		"paused": "The printer's fine: %s's queue on PRINT01 is paused. Recent changes says why." % t.name,
		"ip": "%s doesn't answer at %s any more. DHCP moved to FW01 last week: look for the printer in FW01's leases." % [t.name, t.port_ip],
		"cable": "%s's switch port shows no link since yesterday evening, so nothing can reach it." % t.name,
		"toner_spare": "%s's own screen and web page say it's out of black toner." % t.name,
		"toner_order": "%s's own screen and web page say it's out of black toner." % t.name,
		"fuser": "%s's panel shows E-542, a fuser fault, and it comes back after a power cycle: that's hardware." % t.name,
	}[fault]
	var fix: String = {
		"job": "Cancel job 1 on the queue, then press Done. Don't clear the spool folder: that loses everyone's jobs.",
		"paused": "Resume printing on the queue, then press Done.",
		"ip": "Change %s's port IP to %s, then Add reservation for its lease so it can't move again. Then press Done." % [t.name, new_ip],
		"cable": "Ask %s to check the printer's network cable at both ends, then press Done." % c.first,
		"toner_spare": "Ask %s to fit the spare black toner from the cupboard, then press Done." % c.first,
		"toner_order": "The cupboard's empty: order black toner on the print contract, then press Hold. People can use %s meanwhile." % other.name,
		"fuser": "Log a service call with the print vendor, then press Hold. Urgent jobs can go to %s." % other.name,
	}[fault]
	var out := {
		"priority": 3,
		"subject": "Printer not printing",
		"body": "%s: \"Nothing's coming out of %s and accounts need invoices out today.\"" % [c.first, t.name],
		"info_title": "Call notes",
		"info": "Caller:    %s, at the office, on the phone\nPrinter:   %s, shared from PRINT01 to all %d people here\nSymptom:   jobs go to the queue but nothing comes out, for everyone\nOther:     %s is printing fine" % [c.user, t.name, users, other.name],
		"net": net,
		"question": "On the Network Map tab (T): find the fault and fix it, then close it here",
		"options": [
			"Done: it's printing again",
			"Hold: it's waiting on the vendor or a part. Tell the client",
		],
		"answer": 1 if hold else 0,
		"hints": ["Work from the queue outwards on the Network Map: open PRINT01 and look at %s's queue, then ping the printer and open its web page. Is it the queue, the network or the printer itself?" % t.name,
			clue, fix],
		"explain": explain,
	}
	if hold:  # held right: the toner is delivered or the vendor's technician visits, and it comes back (follow_up)
		out.fu = {"kind": "printer", "c": c.duplicate(), "net": net.duplicate(true), "fault": fault,
			"waiting": "the black toner to be delivered" if fault == "toner_order" else "the print vendor's technician"}
	return out


# ---------------------------------------------------------------- network
## The evidence starts hidden: the office is offline, so the tech is on the phone and the player types
## the commands the user runs in a simulated command prompt on their PC (scripts/terminal.gd) to find it. "term" holds the scenario the terminal plays out.
func _make_network(c: Dictionary) -> Dictionary:
	var v := rng.randi() % 3
	if demo.has("net_fault"):
		v = maxi(0, ["dns", "wan", "dhcp"].find(demo.net_fault))
	var fault: String = ["dns", "wan", "dhcp"][v]
	var host := "PC-%s" % c.sam.to_upper()
	var ip := ("169.254.%d.%d" % [rng.randi_range(1, 254), rng.randi_range(1, 254)] if fault == "dhcp"
		else "192.168.1.%d" % rng.randi_range(50, 199))
	var term := {
		"fault": fault, "ip": ip, "gw": "192.168.1.1", "dc": "192.168.1.10",
		"dns_name": "dc01.%s" % c.domain, "domain": c.domain, "host": host,
		"isp_hop": "100.64.%d.1" % rng.randi_range(0, 63), "ms": rng.randi_range(8, 24),
		"lease_ip": "192.168.1.%d" % rng.randi_range(50, 199),  # what ipconfig /renew gets once DHCP is fixed
	}
	return {
		"priority": 1,
		"subject": "The internet is down!",
		"body": "%s: \"Nobody in the office can get on the internet. Clients are waiting!\"" % c.first,
		"info_title": "On the phone: %s types what you read out (%s)" % [c.first, host],
		"info": "%s has a command prompt open on %s and will type whatever you tell them.\nRun a command below (try ipconfig, ping, nslookup, tracert). Name the fault once a test shows it: a guess counts against you, even a lucky one.\n" % [c.first, host],
		"term": term,
		"prompt": "C:\\Users\\%s>" % c.sam,
		"question": "Test it on their PC, then: where's the fault?",
		"options": [
			"DNS: the DC can't resolve outside names",
			"WAN/ISP: the internet link is down",
			"DHCP: PCs aren't getting a lease",
			"Reboot everyone's PC and see if it comes back",
		],
		"answer": v,
		"hints": [
			"Work outwards from the PC: ipconfig for its address and gateway, ping the gateway (192.168.1.1), ping an outside IP (1.1.1.1), then nslookup google.com to test names.",
			["Outside IPs answer, but names don't resolve through DC01. Try nslookup google.com 8.8.8.8 to compare.",
				"The gateway answers, but nothing past it does: ping 1.1.1.1 times out and tracert stops after the first hop.",
				"Look at the address: 169.254.x.x with no gateway means the PC never got a lease."][v],
			"%s, then pick \"%s\"." % [["Run ping 1.1.1.1 and nslookup google.com", "Run ping 1.1.1.1", "Run ipconfig"][v],
				["DNS: the DC can't resolve outside names", "WAN/ISP: the internet link is down", "DHCP: PCs aren't getting a lease"][v]],
		],
		"proof": [["ip_ok", "name_fail"], ["ip_dead"], ["apipa"]][v],  # what a test must have shown (terminal.gd)
		"explain": ["IPs answer (ping 1.1.1.1 replies, tracert completes) but outside names don't resolve. nslookup shows the DC answering for its own domain but returning \"Server failed\" for everything else, so its forwarding is broken (nslookup google.com 8.8.8.8 works, proving it). Next: find out why it can't forward.",
			"The gateway replies but nothing past it does: ping 1.1.1.1 times out and tracert dies after hop 1. Names fail too, only because the DNS server can't reach the internet either. It's the WAN link. Next: find out why.",
			"ipconfig shows a 169.254 address with no gateway, and renewing the lease can't reach a DHCP server: the PC has no lease. Next: find out why the DHCP server isn't answering."][v],
		"step_name": "Diagnose",
		"steps": [_network_fix(fault, term, c), _network_verify(fault, c.first)],
	}


## Step 2 of a network ticket: done in Toolbox > Network Map (netmap_office.gd). The diagnosis says
## what broke; the map shows why (ISP status, modem lights, FW01's links, rules and log, DC01's forwarders,
## DHCP console, services and event log) and has the fixes, plus traps. Closed Fixed / Hold (ISP outage).
func _network_fix(fault: String, term: Dictionary, c: Dictionary) -> Dictionary:
	var sub: int = demo.get("net_sub", rng.randi() % 2)
	var first: String = c.first
	var net := {
		"mode": "office", "caller": first, "domain": c.domain, "isp_eta": "%d:%02d" % [rng.randi_range(12, 15), [0, 15, 30, 45][rng.randi() % 4]],
		"ref": "F%d" % rng.randi_range(100000, 999999), "public_ip": "198.51.100.%d" % rng.randi_range(2, 250),
		"backup": demo.get("net_backup", rng.randf() < 0.5), "modem_power": true, "modem_read": false, "on_wan2": false, "reset": false,
		"rules": [
			{"name": "Guest Wi-Fi: block LAN", "note": "BLOCK  Guest Wi-Fi: block LAN   192.168.50.0/24 -> 192.168.1.0/24 any", "on": true, "culprit": false},
			{"name": "Default: allow out", "note": "ALLOW  Default: allow out      192.168.1.0/24 -> any  any", "on": true, "culprit": false},
		],
		"allow_dns": false, "fwd": ["1.1.1.1", "8.8.8.8"], "fwd_ok": true,
		"dhcp_running": true, "recovery": "Take No Action", "authorized": true, "scope_dns": "192.168.1.10",
		"changes": [], "log": [], "events": [], "done": [],
		"goal": {"fault": fault, "sub": sub, "hold": fault == "wan" and sub == 0},
	}
	var changes: Array = [_pick(["Last week: a new Wi-Fi access point was fitted in the meeting room",
		"Monday:    two new laptops joined the domain", "Last week: FW01's firmware was updated, tested OK"])]
	var fw_log: Array = []
	if fault == "dns":
		fw_log.append("%s -> 1.1.1.1 icmp ALLOW (%s)" % [term.ip, term.host])
	elif fault == "dhcp":
		fw_log.append_array(["192.168.1.10 -> 1.1.1.1 udp/53 ALLOW", "192.168.1.10 -> 13.107.4.50 tcp/443 ALLOW"])
	var events: Array = ["Information  Service Control Manager 7036: The Windows Update service entered the stopped state."]
	var explain := ""
	match fault:
		"dns":
			if sub == 0:
				net.fwd = ["203.0.113.53"]
				net.fwd_ok = false
				changes.append("Last month: the client moved to a new ISP")
				fw_log.append_array(["192.168.1.10 -> 203.0.113.53 udp/53 ALLOW (no reply)", "192.168.1.10 -> 203.0.113.53 udp/53 ALLOW (no reply)"])
				explain = "DC01's only forwarder was the old ISP's resolver, 203.0.113.53. The firewall let the queries out, but that ISP no longer answers them, and root hints are off, so DC01 had nowhere to send outside lookups. Replacing the forwarders fixes it (clearing the server cache is a harmless extra). Pointing PCs at 8.8.8.8 would break Active Directory, which needs the DC for DNS."
			else:
				net.rules.insert(0, {"name": "Servers: HTTPS out only", "note": "BLOCK  Servers: HTTPS out only  192.168.1.10-19 -> any  all except TCP 443   (added yesterday)", "on": true, "culprit": true})
				changes.append("Yesterday: rule \"Servers: HTTPS out only\" added on FW01 (security review)")
				fw_log.append_array(["192.168.1.10 -> 1.1.1.1 udp/53 DENY (rule \"Servers: HTTPS out only\")",
					"192.168.1.10 -> 8.8.8.8 udp/53 DENY (rule \"Servers: HTTPS out only\")",
					"%s -> 8.8.8.8 udp/53 ALLOW (%s)" % [term.ip, term.host]])
				explain = "The forwarders were fine, but yesterday's rule only lets the servers out on HTTPS, so DC01's DNS queries were dropped (PCs could still reach 8.8.8.8, which is why that nslookup worked). A narrow rule above it allowing DNS out from DC01 fixes it and keeps the lockdown. Rolling back the whole rule undoes the security review; pointing PCs at 8.8.8.8 would break Active Directory."
		"wan":
			if sub == 0:
				fw_log.append_array(["WAN1: DHCP request to the ISP: no reply", "WAN1: DHCP request to the ISP: no reply"])
				explain = "The modem had power and line, FW01's link was up but the ISP gave it no address, and the ISP's status page showed an outage. Log the fault so you're on their list and have a reference, fail over to the 4G/5G backup if the site has one, and hold the ticket with the ETA. A factory reset only loses the router's config."
				if net.backup:
					explain = explain.replace("if the site has one", "(this site has one)")
			else:
				net.modem_power = false
				changes.append("Last night: the cleaners were in the network cabinet")
				fw_log.append_array(["WAN1: link down (no carrier)", "WAN1: link down (no carrier)"])
				explain = "WAN1 had no carrier and the modem was dark, while the ISP reported no issues and FW01, on the UPS, was fine. The modem's own power strip had been switched off. Getting someone onsite to check the power fixes it at no cost; logging an ISP fault first wastes time and can mean a charge for a technician visit."
		_:  # dhcp
			if sub == 0:
				net.dhcp_running = false
				changes.append("Last night: Windows updates installed on DC01; it restarted at 02:10")
				events.push_front("Error        Service Control Manager 7034 (02:16): The DHCP Server service terminated unexpectedly. It has done this 1 time(s).")
				explain = "The DHCP Server service crashed a few minutes after last night's post-update restart, and its recovery was set to take no action, so nothing restarted it. Start it and set recovery to restart the service; PCs pick up leases on their next retry or an ipconfig /renew. Changing DNS or the firewall wouldn't help."
			else:
				net.authorized = false
				changes.append("Last night: DHCP migrated to DC01 from the old server")
				events.push_front("Error        DHCP-Server 1046: The DHCP/BINL service on the local machine, belonging to the Windows Administrative domain %s, has determined that it is not authorized to service clients on this network." % c.domain)
				explain = "The service was running, but in an Active Directory domain a Windows DHCP server won't hand out leases until it's authorised in AD, and last night's migration missed that step. Authorise it in the DHCP console. Restarting the router won't help: DC01 is the DHCP server here, not FW01."
	var key := "%s%d" % [fault, sub]
	var hints: Array = [
		"Start with Recent changes on the Network Map, then open %s." % {
			"dns": "DC01 (its DNS forwarders) and FW01 (its rules and log)",
			"wan": "the ISP's status page, then ask %s to read out the modem's lights, then FW01's links" % first,
			"dhcp": "DC01: its DHCP console, its services and its event log"}[fault],
		{"dns0": "DC01's only DNS forwarder is the old ISP's resolver, 203.0.113.53, and it doesn't answer any more.",
			"dns1": "FW01's log shows DC01's DNS queries denied by yesterday's new rule, \"Servers: HTTPS out only\".",
			"wan0": "The ISP's status page shows an outage in the client's area, with an ETA. Nothing at the office is broken.",
			"wan1": "The ISP reports no issues, but WAN1 has no carrier. Something's wrong at the modem itself.",
			"dhcp0": "DC01's event log shows the DHCP Server service crashed after last night's restart, and its Services entry shows recovery set to Take No Action.",
			"dhcp1": "DC01's event log has event 1046: the DHCP server isn't authorised in Active Directory, so it won't hand out leases."}[key],
		{"dns0": "On DC01, replace the forwarders with 1.1.1.1 and 8.8.8.8, then press Fixed. Don't point the PCs at 8.8.8.8.",
			"dns1": "On FW01, add the rule allowing DC01 out on DNS (port 53), and leave the security rule on. Then press Fixed.",
			"wan0": "Log a fault with the ISP%s, then press Hold and give the client the ETA. Don't factory-reset anything." % (", fail FW01 over to its 4G/5G backup (WAN2)" if net.backup else ""),
			"wan1": "Ask %s to check the modem's power and cable, then press Fixed. No need to log an ISP fault." % first,
			"dhcp0": "On DC01, start the DHCP Server service and set its recovery to Restart the Service. Then press Fixed.",
			"dhcp1": "Authorize the server in DC01's DHCP console, then press Fixed. The router isn't the DHCP server here."}[key],
	]
	if rng.randf() < 0.5:
		changes.reverse()
	net.changes = changes
	net.log = fw_log
	net.events = events
	var out := {
		"name": "Fix",
		"info_add": "\n--- Diagnosis done. Now find out why it broke, and fix it, on the Network Map tab ---\n",
		"question": "On the Network Map tab (T): find out why and fix it, then close this step here",
		"options": ["Fixed: test it from %s's PC" % first, "Hold: it's waiting on the ISP. Give the client the ETA"],
		"answer": 1 if net.goal.hold else 0,
		"hints": hints,
		"explain": explain,
		"net": net,
	}
	if net.goal.hold:  # the ISP outage: it comes back when the ISP says it's fixed (_follow_network)
		out.fu = {"kind": "network", "c": c.duplicate(), "net": net.duplicate(true), "term": term.duplicate(true),
			"waiting": "the ISP to restore the link"}
	return out


## Back from hold: the ISP has closed its outage fault as fixed, so the ticket returns to check the link
## on the Network Map (we failed over to the 4G/5G backup when we held it, if the site has one), then
## prove it from the caller's PC. "restored": WAN1 is back (fail back from the backup); "modem": the modem
## kept its dead session from the outage and needs the power cycle the ISP's status page asks for;
## "still": still down after that, so tell the ISP on the same fault and hold again (their next go works).
func _follow_network(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var first: String = c.first
	var net: Dictionary = f.net.duplicate(true)
	var again: bool = f.get("again", false)
	var case: String = demo.get("net_back", _pick(["restored", "modem", "still"]))
	if not case in ["restored", "modem", "still"]:
		case = "restored"
	if again and case == "still":
		case = _pick(["restored", "modem"])  # the ISP's engineers have fixed this site's connection now
	net.done = []
	net.on_wan2 = net.backup  # held right means we failed over to the backup, if the site has one
	net.modem_read = false
	net.back = case
	net.stuck = case != "restored"
	net.cycled = false
	net.reported = false
	net.goal.hold = case == "still"
	net.changes.push_front(("Today:      the ISP closed fault %s again: \"Reset this site's port on our network, service restored\"" if again
		else "Today:      the ISP closed fault %s: \"Fibre repaired, area services restored\"") % net.ref)
	if case == "restored":
		net.log = ["WAN1: DHCP request to the ISP: no reply", "WAN1: DHCP lease from the ISP: %s" % net.public_ip]
	else:
		net.log = ["WAN1: DHCP request to the ISP: no reply", "WAN1: DHCP request to the ISP: no reply"]
	var backup: bool = net.backup
	var fb := ", then fail FW01 back to WAN1" if backup else ""
	var look := "Read the ISP's status page, ask %s to read out the modem's lights, and check WAN1 on FW01." % first
	var mean: String = {
		"restored": "The modem's internet light is on and FW01's WAN1 has its public IP again: the ISP's fix reached this site.%s" % (
			" But FW01's failover is manual, so the office is still on the metered 4G/5G backup." if backup else ""),
		"modem": "The ISP's area is fixed, but the modem's internet light is still off and WAN1 has no public IP: the modem is still on the dead connection from the outage. The ISP's status page says what to do.",
		"still": "The ISP's area is fixed, but the modem's internet light is still off and WAN1 has no public IP. If it's still off after the power cycle the ISP asks for, their fix didn't reach this site.",
	}[case]
	var todo: String = {
		"restored": "Nothing to fix%s. Then press Fixed and prove it from %s's PC." % [": fail FW01 back to WAN1" if backup else "", first],
		"modem": "Ask %s to power-cycle the modem (off for 30 seconds, then on)%s. Then press Fixed." % [first, fb],
		"still": "Ask %s to power-cycle the modem; when the internet light stays off, tell the ISP it's still down on fault %s. %sThen press Hold." % [
			first, net.ref, "Stay on the 4G/5G backup. " if backup else ""],
	}[case]
	var explain: String = {
		"restored": "The ISP fixed the fault and WAN1 got its public IP back.%s Then prove it from the PC." % (
			" FW01's failover is manual, so fail back to WAN1: the 4G/5G backup is metered and slower than the main link." if backup else ""),
		"modem": "The ISP's fix was done, but the modem was still holding the dead connection from the outage, so its internet light stayed off. That's why the ISP's status page asks for a power cycle: off for 30 seconds and back on, and it connects again.%s" % (
			" Then fail back from the metered 4G/5G backup, which is manual on FW01." if backup else ""),
		"still": "The ISP closed the fault, but the internet light stayed off even after the power cycle, so their fix didn't reach this site. Tell them on the same fault reference so they reopen it rather than log a new one, and hold again.%s Factory-resetting anything won't help: the problem is on the ISP's side." % (
			" The office stays on the 4G/5G backup meanwhile." if backup else ""),
	}[case]
	var out := {
		"priority": 2 if backup else 1,
		"subject": "The internet is down! (ISP says fixed)",
		"body": "Back from hold: the ISP has closed fault %s as fixed. %s" % [net.ref,
			"%s says the office is still on the backup link and wants to know it's sorted." % first if backup
			else "%s wants to know it's really back before we close it." % first],
		"info_title": "On the phone: %s, at the office (%s)" % [first, f.term.host],
		"info": "Caller:    %s, at the office, on the phone\nISP fault: %s, logged when we held it, now closed by the ISP\nWhen held: %s\n" % [
			c.user, net.ref, "on FW01's 4G/5G backup (WAN2), which we failed over to" if backup else "offline (no backup link on this site)"],
		"term": f.term.duplicate(true),
		"term_live": false,
		"prompt": "C:\\Users\\%s>" % c.sam,
		"net": net,
		"step_name": "Check the link",
		"question": "On the Network Map tab (T): check the link is really back, finish the job, then close this step here",
		"options": ["Fixed: test it from %s's PC" % first, "Hold: it's still waiting on the ISP. Tell them it's still down"],
		"answer": 1 if case == "still" else 0,
		"hints": [look, mean, todo],
		"explain": explain,
		"steps": [_network_verify("wan", first)],
	}
	if case == "still":  # the ISP's engineers fix this site's connection, and it comes back again
		out.fu = {"kind": "network", "c": c.duplicate(), "net": f.net.duplicate(true), "term": f.term.duplicate(true), "again": true,
			"waiting": "the ISP's engineers to fix this site's connection"}
	return out


## Step 3 of a network ticket: back on the PC's command prompt (now healed), prove the fix worked.
## Day 26: no options to pick from: the player runs the test that failed before, then presses Done.
## "proof" lists what that test must have shown since the fix (terminal.gd net.seen); else it escalates.
func _network_verify(fault: String, first: String) -> Dictionary:
	var explain: String = {
		"dns": "The test that failed before has to pass now: DC01 resolving an outside name. Pinging 1.1.1.1, asking 8.8.8.8 and pinging DC01 all worked while it was broken, so on their own they prove nothing. A ping by name that replies shows it too, but nslookup is the clean test: it asks DC01 directly, so the PC's own DNS cache can't mislead you.",
		"wan": "The link was the fault, so prove traffic gets past the router again: an outside address answering from the PC. The router, DC01 and the PC's own address all answered during the outage too, so they prove nothing.",
		"dhcp": "The PC keeps its 169.254 address until it asks again (Windows only retries every few minutes by itself), so ipconfig /renew comes first. A real lease with a gateway, then a reply from outside, proves clients get addresses. The DHCP service showing Running doesn't prove clients get addresses, and pinging 127.0.0.1 answers even with no network.",
	}[fault]
	var why: String = {
		"dns": "Before the fix, DC01 couldn't resolve outside names. Repeat that exact test: nslookup google.com, answered by DC01.",
		"wan": "Before the fix, nothing past the router answered. Repeat that: ping 1.1.1.1 (or tracert it past the first hop).",
		"dhcp": "The PC keeps its old 169.254 address until it asks again: run ipconfig /renew first, then test the internet.",
	}[fault]
	var todo: String = {
		"dns": "Run nslookup google.com and check DC01 answers it, then press Done.",
		"wan": "Run ping 1.1.1.1 and check it replies, then press Done.",
		"dhcp": "Run ipconfig /renew, then ping 1.1.1.1 and check it replies, then press Done.",
	}[fault]
	return {
		"name": "Verify",
		"info_add": "\n--- %s Back on the phone with %s: prove it from their PC before you close it ---\n" % [
			"The internet link is back up." if fault == "wan" else "Fix applied.", first],
		"question": "Prove it's fixed: run the test that failed before on %s's PC, then press Done" % first,
		"options": ["Done: it's proven fixed"],
		"answer": 0,
		"proof": {"dns": ["names"], "wan": ["outside"], "dhcp": ["lease", "outside"]}[fault],
		"hints": ["Prove it with the test that failed before the fix, run on %s's PC. Anything that worked while it was broken proves nothing." % first,
			why, todo],
		"explain": explain,
		"live": true,
		"term_fault": "renew" if fault == "dhcp" else "ok",
	}


# ---------------------------------------------------------------- M365 licence
## Done in Toolbox > Accounts: give the new starter the cheapest licence that covers their needs.
## Sometimes that licence has none spare: free one from a leaver whose mailbox is already a shared
## mailbox, or (no leaver) hold until the client approves buying one.
const SKUS := ["Microsoft 365 Business Basic", "Microsoft 365 Business Standard", "Microsoft 365 Business Premium"]


func _make_licence(c: Dictionary) -> Dictionary:
	var tier := rng.randi_range(0, 2)
	var sku: String = SKUS[tier]
	var stock: String = _pick(["spare", "spare", "leaver", "buy"])
	var acct := _directory(c, "New starter")
	var users: Array = acct.users
	var mgr := ""
	var guard := 0
	while mgr == "" and guard < 200:  # someone whose surname isn't in the directory, to avoid mix-ups
		guard += 1
		var l: String = _pick(LAST)
		mgr = "%s %s" % [_pick(FIRST), l]
		for x in users:
			if x.name.ends_with(" " + l):
				mgr = ""
	if mgr == "":
		mgr = "the client's manager"
	var u: Dictionary = users[acct.target]
	u.licence = "None"
	u.pwd = "temporary, set by onboarding (starts Monday)"
	u.must_change = true
	u.methods = "None yet (registers on day one)"
	u.groups = ["GG_Staff"]
	if tier == 0:
		u.device = "None (no PC, works from their phone)"
	var free := ""
	if stock == "leaver":
		var pool: Array = users.filter(func(x: Dictionary) -> bool: return not x.name.begins_with(c.first + " "))
		var l: Dictionary = pool[rng.randi() % pool.size()]  # not the namesake: that stays a trap
		l.licence = sku
		l.left = "left %d weeks ago. Mailbox converted to a shared mailbox (under 50 GB, no hold, no archive); OneDrive files handed to their manager" % rng.randi_range(2, 6)
		l.title = "Former staff"
		l.methods = "Removed at offboarding"
		l.device = "Returned"
		l.groups = []
		free = l.sam
	var skus: Array = []
	for k in SKUS:
		var in_dir := 0
		for x in users:
			if x.licence == k:
				in_dir += 1
		var spare_n: int = rng.randi_range(1, 3)
		if SKUS.find(k) >= tier and stock != "spare":
			spare_n = 0  # nothing spare at or above the tier they need, so there's only one right path
		var others: int = rng.randi_range(3, 18) if k != SKUS[0] else rng.randi_range(0, 6)
		skus.append({"name": k, "total": others + in_dir + spare_n, "others": others})
	acct.skus = skus
	acct.orig = users.duplicate(true)
	var short: String = sku.trim_prefix("Microsoft 365 ")
	acct.goal = {"hold": stock == "buy", "sam": c.sam, "unlock": false, "reset": false, "must_change": true, "add": [],
		"licence": sku, "free": free,
		"hold_why": "there's no spare %s, and buying one needs %s's approval" % [short, mgr]}
	acct.erase("target")
	var needs: String = [
		"email and Teams on their phone, Word and Excel in the browser.\n          No PC",
		"email, Teams, desktop Word, Excel and Outlook on a laptop.\n          The client doesn't use Intune or Defender for Business",
		"email, Teams, desktop Word, Excel and Outlook. The new laptop\n          must be Intune-managed with Defender for Business",
	][tier]
	var why: String = [
		"Business Basic has email, Teams and the web and mobile Office apps: all they need. Standard and Premium would pay for desktop apps they won't use.",
		"Desktop Office apps need Business Standard or Premium. Premium adds Intune and Defender for Business, which this client doesn't use, so Standard is the cheapest fit.",
		"Desktop apps plus Intune and Defender for Business means Business Premium. Standard has the desktop apps but neither of those.",
	][tier]
	var leaver_name := ""
	for x in users:
		if x.sam == free:
			leaver_name = x.name
	var how: String = {
		"spare": "There was a spare one: assign it to %s, not their namesake." % c.first,
		"leaver": "None spare, but %s has left and their mailbox is already a shared mailbox under 50 GB with no hold or archive, and their OneDrive files were handed over, so it needs no licence: remove theirs, then assign it to %s." % [leaver_name, c.first],
		"buy": "None spare and no leaver to free one from, so hold and ask %s to approve buying one. A cheaper licence that doesn't cover the needs isn't a fix, and never take one from someone who still works there." % mgr,
	}[stock]
	var out := {
		"priority": 3,
		"subject": "New starter Monday",
		"body": "%s (Office Manager): \"%s starts Monday. Their account's set up, can you get them licensed?\"" % [mgr, c.user],
		"info_title": "Request",
		"info": "Starter:  %s (account created, no licence yet)\nNeeds:    %s\nPolicy:   the cheapest licence that covers it. Buying more\n          needs %s's approval" % [c.user, needs, mgr],
		"acct": acct,
		"question": "License them on the Accounts tab (T), or hold",
		"options": [
			"Done: I've licensed them in Accounts",
			"Hold: assign nothing, ask %s to approve buying one" % mgr,
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": [
			"Read what %s needs in the request and find the cheapest licence that covers it. Then check the Licences panel in Accounts for a spare one." % c.first,
			why,
			{"spare": "There's a spare %s: open %s (not their namesake) and assign it, then press Done." % [short, c.user],
				"leaver": "No %s spare, but %s has left and their mailbox is already a shared mailbox: remove their licence, then assign it to %s. Then press Done." % [short, leaver_name, c.user],
				"buy": "No %s spare and no leaver to free one from: assign nothing and press Hold, asking %s to approve buying one." % [short, mgr]}[stock],
		],
		"explain": "%s %s" % [why, how],
	}
	if stock == "buy":  # held right: the client approves buying one, it's bought and the ticket comes back (follow_up)
		out.fu = {"kind": "licence", "c": c.duplicate(), "mgr": mgr, "sku": sku, "tier": tier, "acct": acct.duplicate(true),
			"needs": needs, "why": why, "waiting": "%s to approve buying a %s licence" % [mgr, short]}
	return out


# ---------------------------------------------------------------- leaver (offboarding)
## Done in Toolbox > Accounts (acct.leaver) after checking the Client Wiki and asking on Messages: only
## the Managing Director or the HR Manager can ask us to close an account. Once the leaver's last day is
## over (or straight away if they're being let go): block sign-in, revoke sessions, convert the mailbox
## to shared while it's still licensed, give the person the requester names Full Access, add an automatic
## reply only if they want one, then remove the licence. Never delete the account. Not authorised, or
## their last day is still to come: change nothing and hold (an unauthorised one comes back confirmed).
const LEAVER_JOBS := ["Accounts", "Reception", "Project Lead", "Designer", "Admin Officer", "Sales"]


func _make_leaver(c: Dictionary) -> Dictionary:
	var wiki := wiki_page(c.client)
	var guard := 0
	while c.user in wiki.people and guard < 200:  # the leaver isn't on the client's wiki page
		guard += 1
		c.first = _pick(FIRST)
		c.last = _pick(LAST)
		c.user = "%s %s" % [c.first, c.last]
		c.sam = (c.first.substr(0, 1) + c.last).to_lower()
	var job: String = _pick(LEAVER_JOBS)
	var acct := _directory(c, job)
	for u in acct.users:
		u.blocked = false
		u.revoked = false
		u.deleted = false
		u.mbx = {"type": "User", "gb": snappedf(rng.randf_range(2.0, 38.0), 0.1), "delegates": [], "reply": "", "reply_to": ""}
		var pc: String = u.device.get_slice(" ", 0)
		u.sessions = ["Outlook on %s, since today 08:%02d" % [pc, rng.randi_range(2, 40)],
			"Teams on %s, since yesterday 16:%02d" % [_pick(PHONES), rng.randi_range(0, 59)]]
	var target: Dictionary = acct.users[acct.target]
	target.sessions[0] = "Outlook on the web, from a home internet connection, since today 07:%02d" % rng.randi_range(5, 50)
	var pool: Array = acct.users.filter(func(x: Dictionary) -> bool: return not x.name.begins_with(c.first + " ") and not x.name in wiki.people)
	if pool.is_empty():
		pool = acct.users.filter(func(x: Dictionary) -> bool: return not x.name.begins_with(c.first + " "))
	var delegate: Dictionary = pool[rng.randi() % pool.size()]  # never the namesake (that stays a trap) or the requester
	var roll := rng.randf()
	var who: String = "md" if roll < 0.35 else ("hr" if roll < 0.75 else ("lead" if roll < 0.9 else "other"))
	who = demo.get("leaver_who", who)
	var when: String
	if who in ["md", "hr"]:
		roll = rng.randf()
		when = "left" if roll < 0.55 else ("now" if roll < 0.8 else "future")
	else:
		when = "left" if rng.randf() < 0.6 else "now"
	when = demo.get("leaver_when", when)
	var reply: bool = demo.get("leaver_reply", rng.randf() < 0.5)
	var req := ""
	var req_title := ""
	match who:
		"md":
			req = wiki.director
			req_title = "Managing Director"
		"hr":
			req = wiki.owners.HR.owner
			req_title = wiki.owners.HR.owner_title
		"other":
			req = wiki.owners.Finance.owner
			req_title = wiki.owners.Finance.owner_title
		_:
			guard = 0
			while guard < 200:
				guard += 1
				req = "%s %s" % [_pick(FIRST), _pick(LAST)]
				var clash: bool = req in wiki.people
				for x in acct.users:
					if x.name == req or x.name.get_slice(" ", 0) == req.get_slice(" ", 0):
						clash = true
				if not clash:
					break
			req_title = "Team Leader"
	acct.orig = acct.users.duplicate(true)
	acct.leaver = true
	acct.erase("target")
	var t := _leaver_ticket(c, wiki, acct, target, delegate, job, req, req_title, who, when, reply)
	if who in ["lead", "other"]:  # held right: the HR Manager confirms it in the PSA and it comes back
		t.fu = {"kind": "leaver", "c": c.duplicate(), "acct": acct.duplicate(true), "delegate": delegate.sam, "job": job,
			"when": when, "reply": reply,
			"waiting": "the HR Manager (%s) to confirm %s is leaving" % [wiki.owners.HR.owner, c.first]}
	return t


## Back from hold: the HR Manager has confirmed it in the PSA, so it's good to go.
func _follow_leaver(f: Dictionary) -> Dictionary:
	var c: Dictionary = f.c
	var wiki := wiki_page(c.client)
	var acct: Dictionary = f.acct.duplicate(true)
	acct.users = acct.orig.duplicate(true)
	var target := {}
	var delegate := {}
	for u in acct.users:
		if u.sam == c.sam:
			target = u
		if u.sam == f.delegate:
			delegate = u
	var t := _leaver_ticket(c, wiki, acct, target, delegate, f.job, wiki.owners.HR.owner, wiki.owners.HR.owner_title, "hr", f.when, f.reply, true)
	return t


func _leaver_ticket(c: Dictionary, wiki: Dictionary, acct: Dictionary, target: Dictionary, delegate: Dictionary, job: String,
		req: String, req_title: String, who: String, when: String, reply: bool, back := false) -> Dictionary:
	var hr: String = wiki.owners.HR.owner
	var ok: bool = who in ["md", "hr"]
	var hold: bool = not ok or when == "future"
	var d_first: String = delegate.name.get_slice(" ", 0)
	var hold_why := ""
	if who == "lead":
		hold_why = "%s isn't the Managing Director or the HR Manager on the Client Wiki, so they can't ask us to close anyone's account" % req
	elif who == "other":
		hold_why = "%s owns the Finance data, but only the Managing Director (%s) or the HR Manager (%s) can ask us to close an account" % [req, wiki.director, hr]
	elif when == "future":
		hold_why = "%s's last day is next Friday and they still work here: blocking them now would cut off someone who's still working" % c.first
	var held_msg := "Held it, but %s can ask for this and %s %s: offboard them now" % [req, c.first,
		"is being let go right now, so every minute they keep access is a risk" if when == "now" else "has left"]
	acct.goal = {"hold": hold, "sam": c.sam, "unlock": false, "reset": false, "must_change": false, "add": [],
		"hold_why": hold_why, "held_msg": held_msg, "delegate": delegate.sam, "reply": reply, "requester": req}
	var last: String = {"left": "yesterday: they've handed back their laptop and gone",
		"now": "today: they're being let go and are in with HR right now",
		"future": "next Friday: they still work here until then"}[when]
	var asked: String = {
		"left": "\"%s (%s) finished up yesterday. Please close their account, keep their email for the team and stop paying for their licence.\"" % [c.user, job],
		"now": "\"We're letting %s (%s) go. They're in with HR right now: cut their access straight away, before they're back at their desk. Keep their email for the team and stop paying for their licence.\"" % [c.user, job],
		"future": "\"%s (%s) is leaving us: their last day is next Friday. Please close their account, keep their email for the team and stop paying for their licence.\"" % [c.user, job],
	}[when]
	var body := "%s (%s) logged it in the PSA%s: %s" % [req, req_title, " as urgent" if when == "now" else "", asked]
	if back:
		body = "Back from hold: %s, the HR Manager, has confirmed it in the PSA. %s" % [hr, asked]
	var chat := {
		"with": req if not back else hr,
		"about": "Chat with %s (%s), who asked us to close %s's account." % [req, req_title, c.user],
		"log": [{"me": false, "text": ("I've confirmed it in the PSA. " if back else "") + "Can you close %s's account %s, please?" % [c.first, "now" if when == "now" else "for us"]}],
		"asks": [
			{"q": "Who should get access to %s's mailbox?" % c.first,
				"a": "Please give %s access: they're taking over %s's work." % [delegate.name, c.first], "need": not hold,
				"missing": "You never asked who should get %s's mailbox, so who got Full Access was a guess" % c.first},
			{"q": "Do you want an automatic reply on %s's mailbox?" % c.first,
				"a": ("Yes please, so anyone who emails %s knows to email %s instead." % [c.first, d_first]) if reply
					else ("No thanks: %s will answer anything that comes in." % d_first),
				"need": not hold,
				"missing": "You never asked whether %s wanted an automatic reply on %s's mailbox" % [req.get_slice(" ", 0) if not back else hr.get_slice(" ", 0), c.first]},
			{"q": "When is %s's last day?" % c.first,
				"a": {"left": "It was yesterday. They've handed everything back.", "now": "Today. Right now, really: HR is with them.",
					"future": "Next Friday. They're working until then."}[when], "need": false},
		],
	}
	var info := "Leaver:    %s (%s), %s\nRequested: %s (%s), in the PSA%s\nLast day:  %s\nMail:      keep it for the team (who gets it? ask them: Messages tab)\nOneDrive:  nothing to keep: their work files are on the team's SharePoint site\nPolicy:    only the Managing Director or the HR Manager can ask\n           us to close an account (Client Wiki)" % [
		c.user, job, target.upn, req, req_title, ", confirmed after we held it" if back else "", last]
	var role := ""
	match who:
		"md": role = "%s is the Managing Director on the Client Wiki, so the request counts." % req
		"hr": role = "%s is the HR Manager on the Client Wiki, so the request counts." % req
		"lead": role = "%s isn't the Managing Director (%s) or the HR Manager (%s) on the Client Wiki. A team leader can't ask us to cut someone off." % [req, wiki.director, hr]
		"other": role = "%s is on the Client Wiki, but as the Finance data's owner. Only the Managing Director (%s) or the HR Manager (%s) can ask us to close an account." % [req, wiki.director, hr]
	if ok:
		role += {"left": " %s left yesterday, so do it now." % c.first, "now": " %s is being let go right now, so do it straight away." % c.first,
			"future": " But %s's last day is next Friday: they still work here, so nothing changes yet." % c.first}[when]
	var steps := "Block sign-in, Revoke all sessions, Convert to shared mailbox, give %s Full Access, %s, then Remove licence. Don't delete the account" % [
		delegate.name, "turn on the automatic reply" if reply else "leave automatic replies off"]
	var explain := ""
	if hold:
		explain = "%s. Change nothing and hold: %s" % [hold_why[0].to_upper() + hold_why.substr(1),
			"ask %s or %s to confirm it in the PSA. Closing an account cuts someone off, so a request from anyone else could be a mistake, or someone trying to lock a colleague out." % [hr, wiki.director] if not ok
			else "do it once they've finished on Friday."]
	else:
		explain = "%s Block sign-in and revoke their sessions: blocking alone leaves apps that are already signed in working until their tokens expire. Convert the mailbox to a shared mailbox while it still has its licence (an unlicensed user mailbox is deleted after 30 days), give %s Full Access as %s asked, %s, then remove the licence: a shared mailbox under 50 GB with no hold or archive needs none. Never delete the account: the shared mailbox lives on it." % [
			role, delegate.name, req.get_slice(" ", 0), "add the automatic reply they wanted" if reply else "and no automatic reply (they didn't want one)"]
	return {
		"priority": 1 if when == "now" else (3 if when == "future" else 2),
		"subject": ("URGENT: cut %s's access now%s" % [c.first, " (confirmed)" if back else ""]) if when == "now" else ("Leaver: please close %s's account%s" % [c.first, " (confirmed)" if back else ""]),
		"body": body,
		"chat": chat,
		"info_title": "Request",
		"info": info,
		"acct": acct,
		"wiki": true,
		"question": "Check who can ask on the Client Wiki (W), ask what they want (C), then offboard them in Accounts (T) or hold",
		"options": [
			"Done: I've offboarded them in Accounts",
			"Hold: change nothing for now",
		],
		"answer": 1 if hold else 0,
		"hints": [
			"Read the Leavers procedure on the Client Wiki: who can ask us to close an account, and when? Compare that with who asked and %s's last day. On the Messages tab, ask who gets the mailbox and whether they want an automatic reply." % c.first,
			role,
			("Ask on the Messages tab first. Then open %s in Accounts (not their namesake): %s. Then press Done." % [c.user, steps]) if not hold
				else "Change nothing in Accounts and press Hold: %s" % ("%s or %s has to confirm it in the PSA." % [hr, wiki.director] if not ok else "do it after they finish on Friday."),
		],
		"explain": explain,
	}


# ---------------------------------------------------------------- MFA fatigue
## Done in Toolbox > Accounts (acct.security): read the caller's sign-in log, sessions, MFA methods and
## inbox rules, then contain it. Always reset the password with a change at next sign-in (each push
## followed a correct password). If a push was approved: revoke their sessions, and remove whatever the
## attacker set up (their own Authenticator, a hidden inbox rule, both or neither). Never touch the
## user's own methods or rules, turn MFA off, or trust the attacker's IP; don't leave sign-in blocked.
const PHONES := ["iPhone 15", "Pixel 8", "Galaxy S23", "iPhone 13"]
const OWN_RULES := [
	["Newsletters", "mail from news@ addresses moves to Newsletters"],
	["Receipts", "mail with \"receipt\" in the subject moves to Receipts"],
	["Team", "mail sent to the all-staff list moves to Team"],
]


func _make_mfa(c: Dictionary) -> Dictionary:
	var got_in := rng.randf() < 0.6
	var foothold: String = _pick(["both", "both", "method", "rule", "none"]) if got_in else "none"
	var start_min := rng.randi_range(5, 20)
	var tries := rng.randi_range(9, 24)
	var approved := start_min + 18
	var ip := "203.0.113.%d" % rng.randi_range(2, 250)
	var office := "198.51.100.%d" % rng.randi_range(2, 250)
	var keyword: String = _pick(["invoice", "payment", "bank"])
	var acct := _directory(c, _pick(["Office Manager", "Accounts", "Project Lead", "Director"]))
	for u in acct.users:  # everyone gets a normal-looking security page, so the log is what tells them apart
		var phone: String = _pick(PHONES)
		var own_rule: Array = _pick(OWN_RULES)
		u.methods = "Enforced (number matching)"
		u.auth = [{"id": "app", "text": "Authenticator app on %s (added last year)" % phone}]
		if rng.randf() < 0.4:
			u.auth.append({"id": "sms", "text": "Phone (SMS) to the mobile ending %s (added last year)" % u.mobile})
		u.rules = [{"id": "own", "text": "\"%s\" (created last year): %s" % own_rule}] if rng.randf() < 0.6 else []
		u.signins = ["Yesterday 16:%02d  %s (office)  Outlook  Success" % [rng.randi_range(10, 59), office],
			"Yesterday 08:%02d  %s (office)  Windows sign-in  Success" % [rng.randi_range(30, 59), office]]
		u.sessions = ["%s, office, since yesterday" % u.device.get_slice(" ", 0), "Outlook and Teams on their %s, since last week" % phone]
		u.blocked = false
		u.revoked = false
		u.mfa_off = false
		u.trusted = ""
		u.phone = phone
	var u: Dictionary = acct.users[acct.target]
	var own: String = u.phone
	var rogue_phone: String = _pick(PHONES.filter(func(p: String) -> bool: return p != own))
	if u.rules.is_empty():  # the caller always has a rule of their own to leave alone
		u.rules = [{"id": "own", "text": "\"%s\" (created last year): %s" % _pick(OWN_RULES)}]
	var attempts := "Today 02:%02d-02:%02d  %s (hosting provider, never seen before)  %d sign-ins: password correct, MFA push denied" % [
		start_min, approved - 1 if got_in else approved, ip, tries - 1 if got_in else tries]
	if got_in:
		u.signins.push_front(attempts)
		u.signins.push_front("Today 02:%02d  %s (hosting provider, never seen before)  password correct, MFA push APPROVED (number matched)  Success" % [approved, ip])
		u.sessions.push_front("Browser on Linux, %s (hosting provider), since today 02:%02d" % [ip, approved])
	else:
		u.signins.push_front(attempts)
	if foothold in ["both", "method"]:
		u.auth.append({"id": "rogue", "text": "Authenticator app on %s (added today 02:%02d)" % [rogue_phone, approved + 3]})
	if foothold in ["both", "rule"]:
		u.rules.append({"id": "rogue", "text": "\".\" (created today 02:%02d): mail containing \"%s\" moves to RSS Feeds, marked as read" % [approved + 8, keyword]})
	u.foreign_ip = ip
	acct.security = true
	acct.orig = acct.users.duplicate(true)
	acct.goal = {"hold": false, "sam": c.sam, "unlock": false, "reset": true, "must_change": true, "add": [],
		"revoke": got_in, "remove": ["rogue"] if foothold in ["both", "method"] else [],
		"drop": ["rogue"] if foothold in ["both", "rule"] else [], "hold_why": "",
		"held_msg": "Held it, but a stranger has the password%s: contain it now, don't wait for %s" % [" and got in" if got_in else "", c.first]}
	acct.erase("target")
	var reach := rng.randf()
	var says := ""
	if reach < 0.35:
		says = "emailed this at 07:%02d, then went into a client meeting\n            until lunch: they can't be reached" % rng.randi_range(5, 40)
	elif got_in:
		says = "a man rang at 02:%02d saying he was from IT and read out a\n            number to type into the app \"to stop the prompts\", so they did" % (approved - 1)
	elif rng.randf() < 0.5:
		says = "a man rang saying he was from IT and tried to read them a\n            number to type into the app; they hung up"
	else:
		says = "they denied every prompt and nobody else contacted them"
	var what: String = {
		"both": "The attacker then registered their own Authenticator on another phone (%s) and made a hidden inbox rule: remove both, but leave %s's own Authenticator and their own rule alone." % [rogue_phone, c.first],
		"method": "The attacker then registered their own Authenticator on another phone (%s) so they can pass MFA again: remove it, but leave %s's own Authenticator alone. No new inbox rule." % [rogue_phone, c.first],
		"rule": "The attacker then made a hidden inbox rule (\".\" moving \"%s\" mail to RSS Feeds) to hide replies: delete it, but leave %s's own rule. No new MFA method." % [keyword, c.first],
		"none": "Nothing new on the account yet (no new MFA method or inbox rule), so there's nothing of theirs to remove: throwing them out is the fix.",
	}[foothold]
	var found: String = {
		"both": " Today they also added their own Authenticator (on a %s) and a hidden inbox rule named \".\"." % rogue_phone,
		"method": " Today they also added their own Authenticator, on a %s. No new inbox rule." % rogue_phone,
		"rule": " Today they also made a hidden inbox rule named \".\". No new MFA method.",
		"none": " Nothing new was added to the account.",
	}[foothold]
	var todo := "Reset password and turn on Require change at next sign-in"
	if got_in:
		todo += ", then Revoke all sessions"
		if foothold in ["both", "method"]:
			todo += ", remove the Authenticator on the %s" % rogue_phone
		if foothold in ["both", "rule"]:
			todo += ", delete the \".\" rule"
	todo += ". Leave %s's own phone and rules alone, don't turn MFA off or trust that IP, then press Done." % c.first
	var hints: Array = [
		"Open %s in Accounts and read their sign-in log: was any push APPROVED? Then check their sessions, MFA methods and inbox rules for anything added today." % c.user,
		("At 02:%02d a push was approved from %s: the attacker got in.%s" % [approved, ip, found] if got_in
			else "Every push was denied and nothing was added, but each one followed a correct password: the attacker knows it."),
		todo,
	]
	var explain := ""
	if got_in:
		explain = "The 02:%02d sign-in was approved, so the attacker got in. Reset the password with a change at next sign-in, then revoke all sessions: a reset doesn't reliably sign out sessions that are already open, and tokens already issued keep working until they expire. %s Then check what was sent from the mailbox." % [approved, what]
	else:
		explain = "Every push was denied and nothing changed on the account, but each one came after a correct password: the attacker knows it. Reset it with a change at next sign-in. Revoking sessions is extra caution, not required. Phishing-resistant MFA or Conditional Access would stop these prompts."
	explain += " Blocking sign-in while you work is fine, but unblock it before you close the ticket. Never turn MFA off or trust the attacker's IP."
	return {
		"priority": 1,
		"subject": "Authenticator prompts I didn't start",
		"body": "%s (%s): \"My phone kept buzzing with sign-in requests from about 2am. I wasn't logging in. What's going on?\"" % [c.user, u.title],
		"info_title": "Call notes",
		"info": "Caller:     %s\nSays:       %s\nPolicy:     a correct password from a stranger means it's leaked.\n            Check their sign-in log in Accounts (T) and contain it there" % [c.user, says],
		"acct": acct,
		"question": "Contain it on the Accounts tab (T), then close it",
		"options": [
			"Done: I've secured the account in Accounts",
			"Hold: change nothing until %s can confirm what they did" % c.first,
		],
		"answer": 0,
		"hints": hints,
		"explain": explain,
	}


# ---------------------------------------------------------------- BitLocker recovery
## Done in Toolbox > Accounts: check the callback number against the mobile on file, then open the
## caller's devices and read out only the recovery key whose ID matches the one on their screen.
## Hold (read out nothing) when the caller isn't verified, or when Entra has no key with that ID:
## no other key can unlock that drive.
func _make_bitlocker(c: Dictionary) -> Dictionary:
	var genuine := rng.randf() < 0.8
	var has_key := rng.randf() < 0.8
	var exec := rng.randf() < 0.25
	var title: String = "Director" if exec else _pick(["Office Manager", "Accounts", "Project Lead", "Designer"])
	var acct := _directory(c, title)
	var prefix: String = c.domain.substr(0, 3).to_upper()
	var used: Array = []
	for u in acct.users:  # everyone has a laptop with its key backed up, so the right person matters
		u.devices = [{"name": u.device.get_slice(" ", 0), "about": "Windows 11 laptop  ·  Entra joined  ·  in use",
			"keys": [_bl_key("Operating system drive", "%d days ago" % rng.randi_range(40, 400), used)]}]
		u.read = []
	var u: Dictionary = acct.users[acct.target]
	var lap: Dictionary = u.devices[0]
	var screen := ""
	var key_id := ""
	var extra := ""        # the explanation's note on keys that look right but aren't
	var stale := false
	if has_key:
		var k := _bl_key("Operating system drive", "%d days ago" % rng.randi_range(20, 200), used)
		lap.keys = [k]
		key_id = k.id
		screen = k.id.substr(0, 8)
		if rng.randf() < 0.4:  # an older key for the same drive, since rotated
			lap.keys.append(_bl_key("Operating system drive", "%d days ago" % rng.randi_range(300, 600), used))
			extra = "The older key for the same drive has since been replaced, with a different ID: it no longer unlocks it. "
	else:
		screen = _hex(8)
		while screen.substr(0, 4) in used:
			screen = _hex(8)
		used.append(screen.substr(0, 4))
		stale = rng.randf() < 0.5
		lap.keys = [_bl_key("Operating system drive", "%d days ago" % rng.randi_range(300, 600), used)] if stale else []
	if rng.randf() < 0.5:  # a second internal drive has its own key
		lap.keys.append(_bl_key("Fixed data drive", "%d days ago" % rng.randi_range(20, 400), used))
		extra += "The data drive's key is for the second drive, not the one Windows boots from. "
	if rng.randf() < 0.6:  # their last laptop is still in the list
		var old := _bl_key("Operating system drive", "%d days ago" % rng.randi_range(500, 900), used)
		if rng.randf() < 0.5:  # same first four characters: read the whole eight
			old.id = screen.substr(0, 4) + old.id.substr(4)
			while old.id.begins_with(screen):
				old.id = screen.substr(0, 4) + _hex(4) + old.id.substr(8)
		u.devices.append({"name": "%s-PC%02d" % [prefix, rng.randi_range(30, 49)], "about": "Windows 11 laptop  ·  Entra joined  ·  replaced, last sign-in months ago", "keys": [old]})
		extra += "%s is their old laptop. " % u.devices[1].name
	var on_file: String = u.mobile
	var rang := on_file
	if not genuine:
		rang = "%04d" % ((int(on_file) + rng.randi_range(11, 8000)) % 10000)
	acct.bitlocker = true
	acct.screen = screen
	acct.orig = acct.users.duplicate(true)
	var why_nokey := "no key in Entra has the ID on their screen (%s), so no key you have can unlock that drive" % screen
	acct.goal = {"hold": not (genuine and has_key), "sam": c.sam, "unlock": false, "reset": false, "must_change": false, "add": [],
		"key": key_id,
		"hold_why": ("the callback number isn't the one on file, so the caller was never verified. A recovery key unlocks the whole drive for whoever has the laptop"
			if not genuine else why_nokey),
		"held_msg": "Held it, but the caller is verified and the key with ID %s is in Entra: read it out so they can work" % screen}
	acct.erase("target")
	var explain := ""
	if not genuine:
		explain = "The mobile on file ends %s, not %s. Calling back a number the caller gives you proves nothing, and a recovery key unlocks the whole drive for whoever is holding the laptop: read out nothing, call back on the number on file and flag it to security." % [on_file, rang]
	elif has_key:
		explain = "The callback number is the mobile on file, so the caller is verified. Their screen's key ID starts %s: only the key on %s with that ID unlocks the drive. %sReading out a key that doesn't match exposes it for nothing. The key read over the phone should be rotated once they're in (Intune can do this automatically after a key is used)." % [screen, lap.name, extra]
	else:
		explain = "The caller is verified, but %s has %s. Without the key whose ID matches %s, no key can unlock that drive: read out nothing and hold. First try undoing what triggered it (unplug the new dock, put back any changed BIOS setting) in case the TPM unlocks it again, and check anywhere else the key may have been saved; if none of that works, the laptop has to be wiped and rebuilt, and anything not synced to OneDrive is lost." % [
			lap.name, "only an old key that has since been replaced, with a different ID" if stale else "no BitLocker key backed up to Entra at all", screen]
	var hints: Array = [
		"Verify the caller first: compare %s's mobile on file in Accounts with the number we called back. Then ask them on the Messages tab for the key ID on their screen, and look in their devices for a key whose ID starts with it." % c.user,
		("The mobile on file ends %s, but we called back %s, a number the caller gave us. They aren't verified." % [on_file, rang] if not genuine
			else ("They're verified. Only one key, on %s, has an ID starting %s: check all eight characters, not just the first four." % [lap.name, screen] if has_key
			else "They're verified, but none of the keys in Entra has an ID starting %s." % screen)),
		("Read out nothing: press Hold, call back on the number on file and flag it to security." if not genuine
			else ("Ask them on the Messages tab (C) to read you the key ID, then show the key on %s with ID %s, read it out to the caller, and press Done." % [lap.name, key_id.substr(0, 8)] if has_key
			else "Ask them on the Messages tab (C) to read you the key ID, then read out nothing and press Hold: no key in Entra can unlock that drive.")),
	]
	var causes := ["after an update last night", "after a BIOS update last night", "since I plugged it into the new docking station"]
	var ci: int = rng.randi() % causes.size()
	var cause: String = causes[ci]
	var chat := {
		"with": c.user, "about": "On the phone with %s (what's said on the call is logged here)." % c.user,
		"log": [{"me": false, "text": "It's a blue screen that says BitLocker recovery and wants a 48-digit key. I can't get into Windows at all!"}],
		"asks": [
			{"q": "Can you read me the recovery key ID on that screen?", "a": "OK... it says \"Recovery key ID\", then %s." % screen,
				"need": genuine,
				"missing": "You never asked %s for the key ID on their screen, so you couldn't know which key (if any) unlocks it" % c.first},
			{"q": "What happened just before it started asking for the key?", "a": [
				"Windows installed an update last night and restarted. This morning it went straight to this screen.",
				"A BIOS update ran when I shut down last night. Now it's this screen every time I turn it on.",
				"I plugged it into the new docking station this morning and it restarted onto this screen."][ci], "need": false},
			{"q": "Is the laptop plugged into anything right now?", "a": "Yes, the new docking station." if ci == 2 else "Only the charger.", "need": false},
		],
	}
	return {
		"priority": 1 if exec else 2,
		"subject": "Laptop asking for a BitLocker recovery key",
		"body": "%s (%s) is on the phone: \"My laptop's on a blue screen asking for a BitLocker recovery key %s. I can't get into Windows at all!\"" % [c.user, title, cause],
		"info_title": "Call notes",
		"info": "Caller:     says they're %s (%s)\nCallback:   we rang the mobile ending %s that the caller gave us;\n            they answered and confirmed the request\nScreen:     BitLocker recovery (ask for the key ID: Messages tab)\nPolicy:     only read out a recovery key once the caller is verified\n            (callback number = the mobile on file, Accounts tab)" % [c.user, title, rang],
		"acct": acct,
		"chat": chat,
		"question": "Ask for the key ID on their screen (C), find the key in Accounts (T) and read it out, or hold",
		"options": [
			"Done: I read them the key that matches their screen",
			"Hold: read out nothing. Not verified, or no key matches",
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": hints,
		"explain": explain,
	}


## A BitLocker recovery key as Entra shows it: a key ID (a GUID) and a 48-digit recovery password in
## eight blocks of six digits, each block a multiple of 11 (as real recovery passwords are).
func _bl_key(drive: String, when: String, used: Array) -> Dictionary:
	var id := ""
	while id == "" or id.substr(0, 4) in used:
		id = "%s-%s-%s-%s-%s" % [_hex(8), _hex(4), _hex(4), _hex(4), _hex(12)]
	used.append(id.substr(0, 4))
	var blocks: Array = []
	for i in 8:
		blocks.append("%06d" % (11 * rng.randi_range(0, 65535)))
	return {"id": id, "drive": drive, "when": "backed up %s" % when, "pwd": "-".join(blocks)}


func _hex(n: int) -> String:
	var s := ""
	for i in n:
		s += "0123456789ABCDEF"[rng.randi() % 16]
	return s


# ---------------------------------------------------------------- lost phone (Day 37)
## Done in Toolbox > Accounts: the caller's phone is lost or stolen, so the mobile on file can't verify
## them: check the desk extension we called back against the one in Accounts. Then ask which phone it
## was, find it in their Intune devices and Wipe it (company phone) or Retire it (their own phone: only
## the company's apps and data come off), revoke their sessions, remove the Authenticator registered on
## it, and issue a Temporary Access Pass only if they have the replacement phone in hand to set up.
## Hold (change nothing) when the callback wasn't to the desk extension on file: "I've lost my phone,
## can you reset my MFA?" is how attackers talk a helpdesk into handing over an account.
const PHONE_MODELS := {"iOS": ["iPhone 15", "iPhone 14", "iPhone 13", "iPhone 16"], "Android": ["Pixel 8", "Galaxy S23", "Galaxy A54", "Pixel 7a"]}
const PHONE_LOST := [  # how it went missing: [where, what they've tried]
	["in a taxi last night, about 7", "The taxi company hasn't got it, and it's offline on the map."],
	["on the train home last night", "Lost property haven't got it, and it's offline on the map."],
	["at a cafe after work yesterday: someone took it off the table", "It went offline on the map a few minutes later."],
	["somewhere at the airport last night", "Nobody's handed it in, and it's offline on the map."],
]


func _make_phone(c: Dictionary) -> Dictionary:
	var genuine: bool = demo.get("phone_genuine", rng.randf() < 0.8)
	var exec := rng.randf() < 0.25
	var title: String = "Director" if exec else _pick(["Office Manager", "Accounts", "Project Lead", "Designer", "Sales"])
	var acct := _directory(c, title)
	var exts: Array = range(200, 260)
	for u in acct.users:  # everyone has a laptop, a phone and the usual methods, so the right profile matters
		u.ext = str(exts.pop_at(rng.randi() % exts.size()))
		var os: String = _pick(["iOS", "Android"])
		var model: String = _pick(PHONE_MODELS[os])
		var corp := rng.randf() < 0.5
		u.mdm = [
			{"id": "pc", "name": u.device.get_slice(" ", 0), "os": "Windows", "kind": "laptop", "owner": "Corporate",
				"seen": "today %02d:%02d" % [rng.randi_range(7, 8), rng.randi_range(0, 59)], "act": ""},
			{"id": "ph1", "name": model, "os": os, "kind": "phone", "owner": "Corporate" if corp else "Personal",
				"seen": "today %02d:%02d" % [rng.randi_range(7, 8), rng.randi_range(0, 59)], "act": ""},
		]
		u.auth = [
			{"id": "whfb", "text": "Windows Hello for Business on %s (added last year)" % u.mdm[0].name},
			{"id": "app1", "text": "Authenticator app on %s (added last year)" % model},
		]
		u.sessions = ["%s, office, since today" % u.mdm[0].name, "Outlook and Teams on their %s, since last week" % model]
		u.methods = "Windows Hello, Authenticator app (%s)" % model
		u.blocked = false
		u.revoked = false
		u.tap = false
	var u: Dictionary = acct.users[acct.target]
	# The lost phone: their only phone (work or their own), or one of two (a work phone and their own).
	var two: bool = demo.get("phone_two", rng.randf() < 0.4)
	var corp: bool = demo.get("phone_corp", rng.randf() < 0.5)
	var lost_os: String = _pick(["iOS", "Android"])
	var lost_model: String = _pick(PHONE_MODELS[lost_os])
	var seen_at: String = "yesterday %02d:%02d" % [rng.randi_range(17, 19), rng.randi_range(0, 59)]
	u.mdm[1] = {"id": "lost", "name": lost_model, "os": lost_os, "kind": "phone", "owner": "Corporate" if corp else "Personal",
		"seen": seen_at, "act": ""}
	var other := {}
	if two:
		var o_os: String = _pick(["iOS", "Android"])
		var o_model: String = _pick(PHONE_MODELS[o_os].filter(func(m: String) -> bool: return m != lost_model))
		other = {"id": "kept", "name": o_model, "os": o_os, "kind": "phone", "owner": "Personal" if corp else "Corporate",
			"seen": "today %02d:%02d" % [rng.randi_range(7, 8), rng.randi_range(0, 59)], "act": ""}
		u.mdm.insert(1 + rng.randi() % 2, other)
	# Where's their Authenticator? On the lost phone if it was their only one, else on the one they kept.
	var app_on_lost: bool = not two  # with two phones, Authenticator lives on the one they still have
	var app_phone: String = lost_model if app_on_lost else str(other.name)
	u.auth = [
		{"id": "whfb", "text": "Windows Hello for Business on %s (added last year)" % u.mdm[0].name},
		{"id": "app_lost" if app_on_lost else "app_kept", "text": "Authenticator app on %s (added last year)" % app_phone},
	]
	u.methods = "Windows Hello, Authenticator app (%s)" % app_phone
	u.sessions = ["%s, office, since today" % u.mdm[0].name, "Outlook and Teams on the %s, since last month" % lost_model]
	if two:
		u.sessions.append("Outlook and Teams on the %s, since last year" % other.name)
	var has_new: bool = demo.get("phone_new", rng.randf() < 0.5)
	var tap: bool = genuine and app_on_lost and has_new
	var ext: String = u.ext
	var rang := ext
	if not genuine:
		while rang == ext or acct.users.any(func(x: Dictionary) -> bool: return x.ext == rang):
			rang = str(rng.randi_range(200, 299))
	var lost: Array = _pick(PHONE_LOST)
	var whose: String = "work phone" if corp else "own phone"
	acct.phone = true
	acct.orig = acct.users.duplicate(true)
	var act: String = "wipe" if corp else "retire"
	var hold_why := "the callback went to ext %s, a number the caller gave us, not %s's desk phone on file (ext %s). \"I've lost my phone, can you reset my MFA?\" is exactly how attackers talk their way into an account" % [rang, c.first, ext]
	acct.goal = {"hold": not genuine, "sam": c.sam, "unlock": false, "reset": false, "must_change": false, "add": [],
		"lost": "lost", "act": act, "revoke": true, "remove": ["app_lost"] if app_on_lost else [], "tap": tap,
		"app_kept": not app_on_lost, "has_new": has_new, "hold_why": hold_why,
		"held_msg": "Held it, but the callback went to %s's desk phone on file (ext %s): they're verified, so secure the lost phone now" % [c.first, ext]}
	acct.erase("target")
	var new_line: String = ("Yes: the office gave me a spare this morning. It's right here." if has_new and rng.randf() < 0.5
		else "Yes, I bought a new one on the way in. It's in my hand." if has_new
		else "Not till tomorrow: the new one's being delivered. I'm on my laptop today.")
	var chat := {
		"with": c.user, "about": "On the phone with %s, calling from a desk phone (what's said on the call is logged here)." % c.user,
		"log": [{"me": false, "text": "I've lost my phone and it's got all my work stuff on it. What do I do?"}],
		"asks": [
			{"q": "Which phone is it, and when did you last have it?",
				"a": "My %s, the %s. I lost it %s. %s" % [whose, lost_model, lost[0], lost[1]],
				"need": genuine,
				"missing": "You never asked %s which phone it was, so whatever you did to their devices was a guess" % c.first},
			{"q": "Have you got your replacement phone with you yet?", "a": new_line,
				"need": genuine and app_on_lost,
				"missing": "You never asked %s whether they have the new phone yet, so you couldn't know if they need a Temporary Access Pass today" % c.first},
			{"q": "Was it locked with a PIN or Face ID?", "a": "Yes, a six-digit PIN and %s. It asks every time." % ("Face ID" if lost_os == "iOS" else "my fingerprint"), "need": false},
		],
	}
	var device_fix: String = ("Wipe the %s (a company phone, so a full factory reset)" % lost_model if corp
		else "Retire the %s, don't wipe it (it's their own phone: only the company's apps and data come off)" % lost_model)
	var app_fix: String = ("remove the Authenticator on the %s, " % lost_model if app_on_lost
		else "leave their Authenticator alone (it's on the %s they still have), " % app_phone)
	var tap_fix: String = ("and issue a Temporary Access Pass (client procedure) so they can set up Authenticator on the new phone" if tap
		else "and no Temporary Access Pass: they still have Authenticator on the %s" % app_phone if not app_on_lost
		else "and no Temporary Access Pass yet: they don't have the new phone, so issue it when they do")
	var hints: Array = [
		"Verify the caller first: their mobile is the lost phone, so we rang a desk extension. Compare it with %s's desk phone in Accounts. Then ask them on the Messages tab which phone it was." % c.user,
		("We rang ext %s, but %s's desk phone on file is ext %s: the caller isn't verified." % [rang, c.first, ext] if not genuine
			else "Ext %s is %s's desk phone on file, so they're verified. The lost phone is the %s that last checked in %s, and Intune lists it as %s.%s" % [
				ext, c.first, lost_model, seen_at, "Corporate" if corp else "Personal",
				"" if app_on_lost else " Their Authenticator is on the other phone, the %s." % app_phone]),
		("Change nothing and press Hold: call back on the desk phone on file, and flag it to security." if not genuine
			else "%s. Revoke all sessions, %s%s. Then press Done." % [device_fix, app_fix, tap_fix]),
	]
	var explain := ""
	if not genuine:
		explain = "The caller says the number to ring is ext %s, but %s's desk phone in Accounts is ext %s. With the phone gone, the desk phone on file is the way to verify them, and a number the caller gives you proves nothing. Change nothing: no wipe, no sign-out, and above all no new MFA method or Temporary Access Pass, which would hand the account to whoever is on the line. Revoking sessions isn't needed either: nothing shows the account is compromised, and the call itself may be the attack. Call back on ext %s and flag it to security." % [rang, c.first, ext, ext]
	else:
		explain = "Ext %s is %s's desk phone on file, so they're verified. " % [ext, c.first]
		explain += ("The %s is a company phone (Corporate in Intune): Wipe resets it to factory settings, so nothing of the company's is left on it. " % lost_model if corp
			else "The %s is their own phone (Personal in Intune): Retire removes only the company's apps, mail and data and leaves their photos alone. A full wipe of a personal phone isn't ours to do; they can erase it themselves through their phone maker's find-my-phone service. " % lost_model)
		explain += "Either way the command waits until the phone next comes online, so revoke their sessions too: the phone's apps can't get new tokens, and the access they already hold runs out within about an hour (straight away in apps that support continuous access evaluation, such as Outlook and Teams). "
		if app_on_lost:
			explain += "Remove the Authenticator registered on the lost phone (keep Windows Hello: that's their laptop). "
			explain += ("They have the new phone in hand, so the client's procedure is to issue a Temporary Access Pass: a one-time pass, valid for an hour, that lets them sign in on the new phone and set up Authenticator straight away." if has_new
				else "They won't have the new phone until tomorrow, and Windows Hello still signs them in on their laptop, so don't issue a Temporary Access Pass today: it's a live way into the account, so issue it when they're ready to use it.")
		else:
			explain += "Their Authenticator is on the %s they still have, so leave it, and they don't need a Temporary Access Pass." % app_phone
		explain += " No password reset is needed: the phone was locked, and they never typed it anywhere new. Don't block sign-in: they still need to work. Tell them to ask their carrier to block the SIM too, since texts to their number go to it."
	return {
		"priority": 1 if exec else 2,
		"subject": "Lost my phone",
		"body": "Someone saying they're %s (%s) rang: \"I've lost my phone and it's got my email and Teams%s on it. Can you sort it out?\"" % [c.user, title, ", and the Authenticator" if app_on_lost else ""],
		"info_title": "Call notes",
		"info": "Caller:     says they're %s (%s)\nCallback:   their mobile is the lost phone, so we rang ext %s, the desk\n            number the caller gave us; they answered\nPolicy:     verify before you touch their devices or sign-in methods.\n            Phone lost? Call back on their desk phone on file (Accounts)" % [c.user, title, rang],
		"acct": acct,
		"chat": chat,
		"question": "Verify them, ask which phone (C), secure it in Accounts (T), then close it",
		"options": [
			"Done: I've secured the lost phone in Accounts",
			"Hold: change nothing. The caller isn't verified",
		],
		"answer": 1 if acct.goal.hold else 0,
		"hints": hints,
		"explain": explain,
	}


# ---------------------------------------------------------------- scanner driver
## Done in Toolbox > Remote Control: connect to the caller's PC (not their namesake's), read the
## hardware ID in Device Manager and the processor in Settings > About, then install the vendor
## driver for that model and architecture. Hold when the PC is ARM-based and the model has no
## ARM64 driver (x64 drivers can't load on Windows on Arm).
func _make_driver(c: Dictionary) -> Dictionary:
	var prefix: String = c.domain.substr(0, 3).to_upper()
	var models: Array = [
		{"model": "DS-410", "pid": "0410", "archs": ["x64", "x86"]},
		{"model": "DS-410W", "pid": "0411", "archs": ["x64"]},
		{"model": "DS-620", "pid": "0620", "archs": ["x64", "x86"]},
	]
	for m in models:
		if rng.randf() < 0.5:
			m.archs.insert(1, "ARM64")
	var m: Dictionary = _pick(models)
	var arch := "ARM64" if rng.randf() < 0.4 else "x64"
	var hold: bool = arch == "ARM64" and not "ARM64" in m.archs
	# The caller's PC, a colleague with the same first name, and two others
	var people: Array = [c.user, "%s %s" % [c.first, _pick(LAST.filter(func(l: String) -> bool: return l != c.last))]]
	while people.size() < 4:
		var n := "%s %s" % [_pick(FIRST), _pick(LAST)]
		if not n in people and not n.begins_with(c.first + " "):
			people.append(n)
	var nums: Array = range(1, 30)
	var pcs: Array = []
	for i in people.size():
		var a: String = arch if i == 0 else ("ARM64" if rng.randf() < 0.3 else "x64")
		pcs.append({
			"name": "%s-PC%02d" % [prefix, nums.pop_at(rng.randi() % nums.size())], "user": people[i], "arch": a,
			"cpu": "Snapdragon(R) X Plus - X1P42100 - Qualcomm(R) Oryon(TM) CPU   3.24 GHz" if a == "ARM64"
				else _pick(["13th Gen Intel(R) Core(TM) i5-1345U   1.60 GHz", "AMD Ryzen 5 7530U with Radeon Graphics   2.00 GHz", "12th Gen Intel(R) Core(TM) i7-12700   2.10 GHz"]),
			"has_device": i == 0,
		})
	var target: String = pcs[0].name
	_shuffle(pcs)  # the caller isn't always first in the list
	var said: String = "DS-620" if m.model == "DS-620" else "DS-410"  # users drop the W off the box
	var rc := {
		"pcs": pcs, "vendor": "Kestrel", "site": "support.kestrelscan.com",
		"device": {"name": "Kestrel Scanner", "vid": "2F7A", "pid": m.pid},
		"models": models, "installs": [],
		"goal": {"hold": hold, "pc": target, "model": m.model, "arch": arch,
			"hold_why": "the PC is ARM-based and Kestrel has no ARM64 driver for the %s. x64 drivers can't load on Windows on Arm" % m.model},
	}
	var hints: Array = [
		"On Remote Control, connect to %s's own PC (not their namesake's). In Device Manager, open the scanner's properties for its hardware ID, then check the processor in Settings." % c.user,
		"Hardware ID PID_%s is the %s%s, and Settings says %s processor." % [m.pid, m.model, " (not the %s the caller said)" % said if said != m.model else "",
			"an ARM-based" if arch == "ARM64" else "an x64-based"],
		("Kestrel has no ARM64 driver for the %s, and x64 drivers can't load on Arm. Install nothing and press Hold." % m.model if hold
			else "On the vendor's page, install the %s %s package (never the driver updater ad), then press Done." % [m.model, arch]),
	]
	return {
		"priority": 3,
		"subject": "New scanner isn't working",
		"body": "%s: \"I plugged in our new Kestrel %s scanner but my PC won't find it. The scan app just says no scanner found.\"" % [c.user, said],
		"info_title": "Call notes",
		"info": "Caller:    %s, signed in on their PC now\nDevice:    Kestrel %s (so they say), USB, plugged in today\nSymptom:   scan app: \"No scanner found\"\nDrivers:   %s (vendor site)\nAccess:    they're happy for us to remote on" % [c.user, said, rc.site],
		"rc": rc,
		"hints": hints,
		"question": "On the Remote Control tab (T): install the right driver, or hold",
		"options": [
			"Done: the right driver is installed and the scanner works",
			"Hold: install nothing; no driver exists for this PC. Tell the client and raise it with the vendor",
		],
		"answer": 1 if hold else 0,
		"explain": ("Device Manager shows Code 28 (no driver) with hardware ID PID_%s, which the vendor page says is the %s, and Settings shows an ARM-based processor. There's no ARM64 driver for it, and x64 drivers (kernel or user-mode) can't load on Windows on Arm, which needs ARM64 drivers: tell the client, ask Kestrel about an Arm driver, or swap the scanner for one that supports Arm." % [m.pid, m.model]
			if hold else
			"Device Manager shows Code 28 (no driver) with hardware ID PID_%s: that's the %s%s. Settings › About says %s, so the %s package. Always get drivers from the vendor's own site, never a \"driver updater\" ad." % [
				m.pid, m.model, ", whatever the caller calls it" if said != m.model else "",
				"ARM-based processor" if arch == "ARM64" else "x64-based processor", "ARM64" if arch == "ARM64" else "x64"]),
	}


# ---------------------------------------------------------------- disk (Remote Control)
## Done in Toolbox > Remote Control on the caller's PC: C: is nearly full. Storage shows what's using
## it; File Explorer shows the folders. Free at least DISK_TARGET GB (the client's standard, Client
## Wiki) without deleting anything that's the user's own: Windows' temporary files are safe, OneDrive's
## "Free up space" is safe (the files stay in the cloud), but Downloads and the Recycle Bin are theirs,
## so ask first (Messages). If even that can't free enough, the space is their work: hold.
const DISK_TOTAL := 237.0   # a "256 GB" SSD as Windows shows it
const DISK_TARGET := 20.0
const DISK_CASES := ["temp", "onedrive", "downloads", "hold"]


func _make_disk(c: Dictionary) -> Dictionary:
	var prefix: String = c.domain.substr(0, 3).to_upper()
	var case: String = demo.get("disk_case", _pick(DISK_CASES))
	var people: Array = [c.user, "%s %s" % [c.first, _pick(LAST.filter(func(l: String) -> bool: return l != c.last))]]
	while people.size() < 4:
		var n := "%s %s" % [_pick(FIRST), _pick(LAST)]
		if not n in people and not n.begins_with(c.first + " "):
			people.append(n)
	var nums: Array = range(1, 30)
	var pcs: Array = []
	var disks := {}
	var goal := {}
	for i in people.size():
		var pname := "%s-PC%02d" % [prefix, nums.pop_at(rng.randi() % nums.size())]
		var who: String = people[i]
		var sam: String = (who.get_slice(" ", 0).substr(0, 1) + who.get_slice(" ", 1)).to_lower()
		pcs.append({"name": pname, "user": who, "arch": "x64", "cpu": "", "has_device": false})
		if i == 0:
			var d := {}
			var guard := 0
			while guard < 500:  # roll sizes until they tell this case's story
				guard += 1
				d = _disk_for(c, sam, case)
				if _disk_fits(d, case):
					break
			if not _disk_fits(d, case):
				push_error("disk ticket: no sizes fit the %s case" % case)
			disks[pname] = d
			goal = {"pc": pname, "case": case, "hold": case == "hold", "target": DISK_TARGET,
				"dl_ok": d.dl_ok, "rb_ok": d.rb_ok}
		else:
			disks[pname] = _disk_for({"client": c.client, "first": who.get_slice(" ", 0)}, sam, "fine")
	var target: String = pcs[0].name
	_shuffle(pcs)
	var d: Dictionary = disks[target]
	var temp_gb := 0.0
	var big_temp: Array = []
	for it in d.temp:
		if not it.mine:
			temp_gb += it.gb
			if it.gb >= 3.0:
				big_temp.append(it.name)
	var lib: Dictionary = d.od[1] if d.od.size() > 1 else {}
	var dl: Dictionary = _disk_item(d, "downloads")
	var rb: Dictionary = _disk_item(d, "recycle")
	var footage: Dictionary = d.local[0] if not d.local.is_empty() else {}
	var free0: float = disk_free(d)
	goal.hold_why = "even after every safe clean-up, C: would have under %d GB free. The rest is %s's own work: the %.0f GB of footage they're editing, and their Downloads (they want to keep them)" % [
		int(DISK_TARGET), c.first, footage.get("gb", 0.0)]
	goal.how = {
		"temp": "Windows' own temporary files alone would have got C: past %d GB free" % int(DISK_TARGET),
		"onedrive": "Free up space on the %s library would have got C: past %d GB free, and the files stay in SharePoint" % [lib.get("name", ""), int(DISK_TARGET)],
		"downloads": "%s's Downloads held %.1f GB, and they're happy for it to go (ask them on the Messages tab)" % [c.first, dl.gb],
		"hold": "",
	}[case]
	var chat := {
		"with": c.user,
		"about": "Chat with %s, whose PC (%s) is out of disk space." % [c.user, target],
		"log": [{"me": false, "text": "Hi! It's slowed right down and keeps saying it's low on disk space. Feel free to jump on."}],
		"asks": [
			{"id": "downloads", "q": "Is it OK if I clear out your Downloads folder?", "need": false,
				"a": "Yes, go for it. It's just installers and copies of attachments, nothing I need." if d.dl_ok
					else "Please don't! I keep the clips I'm still working on in there."},
			{"id": "recycle", "q": "Can I empty your Recycle Bin?", "need": false,
				"a": "Sure, anything in there can go." if d.rb_ok
					else "Not yet, sorry: I binned a folder this morning and I'm not sure I meant to."},
			{"q": "Did anything change just before it filled up?", "need": false, "a": {
				"temp": "The accounts export crashed on me over and over yesterday. I must have run it twenty times.",
				"onedrive": "Yesterday I synced the %s library from SharePoint so I could work on it, and ticked the box to keep it all on my PC." % lib.get("name", ""),
				"downloads": "Not really. I download everything and never tidy up, sorry!",
				"hold": "I've been editing the site walk-through videos for the website. The footage is enormous.",
			}[case]},
		],
	}
	var hint2: String = {
		"temp": "Storage shows Windows' temporary files at %.1f GB: an app that kept crashing left its temp files behind. Windows' own temporary files are safe to remove." % temp_gb,
		"onedrive": "File Explorer shows the %s library set to Always keep on this device: %.1f GB of SharePoint files copied onto the PC." % [lib.get("name", ""), lib.get("gb", 0.0)],
		"downloads": "Windows' own temporary files won't free %d GB. Downloads holds %.1f GB, but that folder is %s's: ask on the Messages tab before removing it." % [int(DISK_TARGET), dl.gb, c.first],
		"hold": "Even every safe clean-up leaves C: under %d GB free. The big folder is %s's work: the footage they're editing. And ask before you touch Downloads." % [int(DISK_TARGET), c.first],
	}[case]
	var hint3: String = {
		"temp": "In Storage, tick the Windows items (%s), never Downloads or the Recycle Bin without asking, press Remove files, then Done." % ", ".join(big_temp if not big_temp.is_empty() else ["Temporary files"]),
		"onedrive": "In File Explorer, press Free up space on the %s library (the files stay in SharePoint and download when opened). Then Done." % lib.get("name", ""),
		"downloads": "%s said yes to clearing Downloads: tick Downloads in Storage (plus the Windows items if you like), press Remove files, then Done." % c.first,
		"hold": "Free what's safe if you like, but don't delete %s's footage or Downloads. Press Hold: the client needs a bigger drive." % c.first,
	}[case]
	var explain: String = {
		"temp": "C: had %.1f GB free. Temporary files held %.1f GB: an app that crashed again and again left its temp files behind. Windows' temporary files (and Windows Update's leftovers) are safe to remove, and that alone gets C: past %d GB free. Downloads and the Recycle Bin are the user's own files: only with their say-so." % [free0, temp_gb, int(DISK_TARGET)],
		"onedrive": "C: had %.1f GB free. The %s library was synced with Always keep on this device, so %.1f GB of SharePoint files sat on the PC. Free up space makes them online-only: they stay in SharePoint, still show in File Explorer, and download again when opened. Nothing is deleted." % [free0, lib.get("name", ""), lib.get("gb", 0.0)],
		"downloads": "C: had %.1f GB free, and Windows' temporary files can't free %d GB on their own. Downloads held %.1f GB, and %s said it can all go, so clearing it is fine. Without asking, it would have been deleting someone's files to hit a number." % [free0, int(DISK_TARGET), dl.gb, c.first],
		"hold": "C: had %.1f GB free. Windows' temporary files, OneDrive's Free up space and whatever %s agreed to can't get it to %d GB: %.0f GB is footage they're editing, and they said no to Downloads. Don't delete someone's work to hit a number: hold and raise it with the client (a bigger SSD, or moving finished footage to SharePoint)." % [free0, c.first, int(DISK_TARGET), footage.get("gb", 0.0)],
	}[case]
	var rc := {"disk": true, "pcs": pcs, "disks": disks, "acts": [], "goal": goal, "chat": chat}  # the same chat as the ticket's
	return {
		"priority": 3,
		"subject": "PC keeps saying it's out of space",
		"body": "%s: \"My PC keeps telling me it's low on disk space, and now everything's crawling. Can you sort it out?\"" % c.user,
		"info_title": "Call notes",
		"info": "Caller:    %s, signed in on their PC now\nSymptom:   \"Low disk space\" warnings, PC very slow\nStandard:  at least %d GB free on C: (Client Wiki)\nAccess:    they're happy for us to remote on" % [c.user, int(DISK_TARGET)],
		"rc": rc,
		"chat": chat,
		"wiki": true,
		"hints": [
			"On Remote Control, connect to %s's own PC (not the other %s's) and open Storage: how full is C:, and what's using it? File Explorer shows the folders. The Client Wiki's Low disk space procedure says what's safe to clear." % [c.user, c.first],
			hint2, hint3,
		],
		"question": "On the Remote Control tab (T): free up space on C:, or hold",
		"options": [
			"Done: C: has at least %d GB free, and nothing of theirs was deleted without asking" % int(DISK_TARGET),
			"Hold: the space is their own work. Raise a bigger drive with the client",
		],
		"answer": 1 if case == "hold" else 0,
		"explain": explain,
	}


func _r1(x: float) -> float:
	return roundf(x * 10.0) / 10.0


## One PC's C: drive: base use, Windows' temporary files (plus Downloads and the Recycle Bin, which
## Storage lists alongside them but are the user's own), OneDrive folders and local folders.
func _disk_for(c: Dictionary, sam: String, case: String) -> Dictionary:
	var od_name: String = "OneDrive - %s" % c.client
	var temp: Array = [
		{"id": "wu", "name": "Windows Update Cleanup", "gb": _r1(rng.randf_range(0.4, 2.5)), "mine": false},
		{"id": "do", "name": "Delivery Optimization Files", "gb": _r1(rng.randf_range(0.1, 1.5)), "mine": false},
		{"id": "tmp", "name": "Temporary files", "gb": _r1(rng.randf_range(0.3, 2.0)), "mine": false},
		{"id": "thumb", "name": "Thumbnails", "gb": _r1(rng.randf_range(0.1, 0.6)), "mine": false},
		{"id": "def", "name": "Microsoft Defender Antivirus", "gb": _r1(rng.randf_range(0.1, 0.3)), "mine": false},
		{"id": "dx", "name": "DirectX Shader Cache", "gb": _r1(rng.randf_range(0.1, 0.5)), "mine": false},
		{"id": "recycle", "name": "Recycle Bin", "gb": _r1(rng.randf_range(0.2, 2.5)), "mine": true},
		{"id": "downloads", "name": "Downloads", "gb": _r1(rng.randf_range(1.0, 6.0)), "mine": true},
	]
	var od: Array = [{"id": "od", "name": od_name, "path": "C:\\Users\\%s\\%s" % [sam, od_name],
		"about": "Desktop, Documents and Pictures (backed up)", "gb": _r1(rng.randf_range(3.0, 9.0)), "pinned": false, "freed": false}]
	var local: Array = []
	var dl_ok := rng.randf() < 0.5
	var rb_ok := rng.randf() < 0.5
	var total: float = _pick([118.0, 237.0])  # a "128 GB" or a "256 GB" SSD, as Windows shows them
	var free: float = rng.randf_range(0.4, 2.8) if case != "fine" else total * rng.randf_range(0.25, 0.55)
	var d := {"total": total, "sys": _r1(rng.randf_range(20.0, 28.0)), "apps": 0.0,
		"temp": temp, "od": od, "local": local, "dl_ok": dl_ok, "rb_ok": rb_ok}
	# The case's culprit takes whatever space is left, so the drive adds up.
	var story: Dictionary = {}
	match case:
		"temp":
			temp[0].gb = _r1(rng.randf_range(3.0, 6.0))
			story = temp[2]
		"onedrive":
			var lib: String = _pick(["Projects - Archive", "Marketing - Photo Library", "Finance - Records"])
			od.append({"id": "lib", "name": lib, "path": "C:\\Users\\%s\\%s\\%s" % [sam, c.client, lib],
				"about": "SharePoint library, synced yesterday", "gb": 0.0, "pinned": true, "freed": false})
			story = od[1]
		"downloads":
			d.dl_ok = true
			story = temp[7]
		"hold":
			d.dl_ok = false
			temp[7].gb = _r1(rng.randf_range(6.0, 14.0))
			od[0].gb = _r1(rng.randf_range(1.5, 4.0))
			local.append({"name": "Site footage (editing)", "path": "C:\\Users\\%s\\Videos\\Site footage" % sam,
				"about": "%s's raw video for the website: not in OneDrive" % c.first, "gb": 0.0})
			story = local[0]
	if not story.is_empty():  # the culprit's size, picked so either drive size can tell any story
		var rng_gb: Array = {"temp": [12.0, 36.0], "downloads": [20.0, 90.0], "onedrive": [30.0, 140.0], "hold": [40.0, 160.0]}[case]
		story.gb = _r1(rng.randf_range(rng_gb[0], minf(rng_gb[1], total - free - d.sys - 25.0 - _disk_used_rest(d))))
	d.apps = _r1(total - free - d.sys - _disk_used_rest(d))  # installed apps take the rest, so the drive adds up
	return d


static func _disk_used_rest(d: Dictionary) -> float:
	var n := 0.0
	for it in d.temp:
		n += it.gb
	for f in d.od:
		n += f.gb
	for f in d.local:
		n += f.gb
	return n


## Free space on this drive now.
static func disk_free(d: Dictionary) -> float:
	return d.total - d.sys - d.apps - _disk_used_rest(d)


## The most it could have free without deleting anything the user didn't agree to: every Windows
## temporary item, every OneDrive folder made online-only (ONLINE_GB left each), Downloads and the
## Recycle Bin only if they said yes.
const ONLINE_GB := 0.2
static func disk_max_free(d: Dictionary) -> float:
	var f: float = disk_free(d)
	for it in d.temp:
		if not it.mine or (it.id == "downloads" and d.dl_ok) or (it.id == "recycle" and d.rb_ok):
			f += it.gb
	for o in d.od:
		f += maxf(0.0, o.gb - ONLINE_GB)
	return f


static func _disk_item(d: Dictionary, id: String) -> Dictionary:
	for it in d.temp:
		if it.id == id:
			return it
	return {}


## Do these sizes tell this case's story? Apps sensible, and the fix the case is about is the one
## that matters (without it the target can't be reached; in a hold, nothing allowed reaches it).
func _disk_fits(d: Dictionary, case: String) -> bool:
	var story_gb: float = {"temp": _disk_item(d, "tmp").get("gb", 0.0), "downloads": _disk_item(d, "downloads").get("gb", 0.0),
		"onedrive": d.od[-1].gb, "hold": d.local[0].gb if not d.local.is_empty() else 0.0}.get(case, 99.0)
	var lo: float = {"temp": 12.0, "downloads": 20.0, "onedrive": 30.0, "hold": 40.0}.get(case, 0.0)
	var hi: float = {"temp": 36.0, "downloads": 90.0, "onedrive": 140.0, "hold": 160.0}.get(case, 999.0)
	if story_gb < lo or story_gb > hi or d.apps < 25.0 or d.apps > 175.0:
		return false
	var mx: float = disk_max_free(d)
	match case:
		"hold":
			return mx < DISK_TARGET - 2.0
		"temp":
			var safe := disk_free(d)
			for it in d.temp:
				if not it.mine:
					safe += it.gb
			return safe >= DISK_TARGET + 2.0
		"onedrive":
			return mx - (d.od[1].gb - ONLINE_GB) < DISK_TARGET - 2.0 and mx >= DISK_TARGET + 2.0
		"downloads":
			return mx - _disk_item(d, "downloads").gb < DISK_TARGET - 2.0 and mx >= DISK_TARGET + 2.0
	return true


# ---------------------------------------------------------------- laptop (Imaging Bench)
## Done in Toolbox > Imaging Bench after checking Toolbox > Client Wiki (the laptop standard): pick the
## one laptop fit to go out (Windows 11 Pro, enough RAM for the user's department, not reserved for
## someone else, not on HR's keep-unwiped list, passes its battery test), run diagnostics, register
## it in Autopilot with the staff group tag, assign it to the user (not their namesake), then reset it.
## If nothing on the bench is fit to go out: reset nothing and hold (order one).
const LAPTOP_MODELS := [["Tessera 14 G5", "Intel(R) Core(TM) Ultra 5 125U"], ["Tessera 16 G5", "Intel(R) Core(TM) Ultra 7 155H"],
	["Lumen 13 Air", "AMD Ryzen(TM) 5 PRO 7540U"], ["Lumen 15 Pro", "AMD Ryzen(TM) 7 PRO 7840U"]]
const LAPTOP_FAULTS := ["home", "ram", "reserved", "hrhold", "battery"]
const WEEKDAYS := ["Monday", "Tuesday", "Wednesday", "Thursday"]


func _make_laptop(c: Dictionary) -> Dictionary:
	var wiki := wiki_page(c.client)
	var guard := 0
	while c.user in wiki.people and guard < 200:  # the user isn't already on the client's wiki page
		guard += 1
		c.last = _pick(LAST)
		c.user = "%s %s" % [c.first, c.last]
		c.sam = (c.first.substr(0, 1) + c.last).to_lower()
	var lap: Dictionary = wiki.laptops
	var dept: String = _pick(DEPTS)
	var need: int = lap.heavy_ram if dept == lap.heavy else lap.ram
	var hold := rng.randf() < 0.2
	var starter := rng.randf() < 0.6  # a new starter, or a replacement for a broken laptop
	# The people the bench can assign to: the user, a namesake, two others. Leavers and the other starter aren't staff yet / any more.
	var namesake := "%s %s" % [c.first, _pick(LAST.filter(func(l: String) -> bool: return l != c.last and not "%s %s" % [c.first, l] in wiki.people))]
	var people: Array = [c.user, namesake]
	while people.size() < 4:
		var n := "%s %s" % [_pick(FIRST), _pick(LAST)]
		if not n in people and not n.begins_with(c.first + " ") and not n in wiki.people:
			people.append(n)
	var outsiders: Array = []  # leavers and another starter: nobody on the list above or the wiki
	while outsiders.size() < 3:
		var n := "%s %s" % [_pick(FIRST), _pick(LAST)]
		if not n in people and not n in outsiders and not n.begins_with(c.first + " ") and not n in wiki.people:
			outsiders.append(n)
	var faults: Array = LAPTOP_FAULTS.duplicate()
	_shuffle(faults)
	faults = faults.slice(0, 4 if hold else 3)
	if not hold:
		faults.append("")
	_shuffle(faults)
	var nums: Array = range(1001, 1099)
	var laptops: Array = []
	var good := ""
	var bad_battery := ""
	for f in faults:
		var m: Array = _pick(LAPTOP_MODELS)
		var lt := {
			"asset": "LT-%04d" % nums.pop_at(rng.randi() % nums.size()), "model": m[0], "cpu": m[1],
			"ram": need if rng.randf() < 0.7 else 32, "disk": _pick(["256 GB SSD", "512 GB SSD", "512 GB SSD", "1 TB SSD"]),
			"edition": "Windows 11 Pro", "state": "New, in box", "notes": "", "fault": f,
			"battery": rng.randi_range(91, 100), "diag": false, "ap": {"registered": false, "tag": ""}, "user": "", "resets": [],
		}
		var returned := rng.randf() < 0.4
		match f:
			"home":
				lt.edition = "Windows 11 Home"
				lt.notes = "Bought from a retail store when the usual supplier was out of stock. No Pro upgrade licence for it."
				returned = false
			"ram":
				lt.ram = 16 if need == 32 else 8
			"reserved":
				lt.for_who = namesake if rng.randf() < 0.5 else outsiders[2]
				lt.notes = "Reserved for %s, who starts %s. Don't give it to anyone else." % [lt.for_who, _pick(WEEKDAYS)]
				returned = false
			"hrhold":
				returned = true
			"battery":
				lt.battery = rng.randi_range(38, 58)
				bad_battery = lt.asset
		if returned:
			var leaver: String = outsiders[0] if f == "hrhold" else outsiders[1]
			lt.state = "Returned by %s (left)" % leaver
			lt.ap = {"registered": true, "tag": lap.tag}
			lt.user = leaver
			lt.battery = mini(lt.battery, rng.randi_range(84, 93)) if f != "battery" else lt.battery
			if f == "hrhold":
				lt.notes = "HR: keep this laptop exactly as it is. Don't wipe or reuse it until HR says so."
			elif lt.notes == "":
				lt.notes = "Their files were handed over. OK to reuse."
		elif f == "" or f == "ram" or f == "battery":  # new ones: did the supplier register it, and how?
			var how: String = _pick(["none", "notag", "shared"]) if f == "" else _pick(["none", "notag"])
			if how != "none":
				lt.ap = {"registered": true, "tag": lap.shared_tag if how == "shared" else ""}
				lt.notes = "The supplier registered it in Autopilot for us."
		if f == "":
			good = lt.asset
		laptops.append(lt)
	var bench := {
		"laptops": laptops, "tags": [lap.tag, lap.shared_tag], "people": people,
		"goal": {"hold": hold, "asset": good, "tag": lap.tag, "user": c.user, "need_ram": need, "dept": dept,
			"hold_why": "nothing on the bench is fit to go out, so order one to the standard and hold"},
	}
	var g: Dictionary = {}
	for lt in laptops:
		if lt.asset == good:
			g = lt
	var bad: Array = []  # why each of the others can't go out
	for lt in laptops:
		if lt.fault != "":
			bad.append("%s %s" % [lt.asset, _laptop_why(lt, dept, need)])
	var steps := ""
	if not hold:
		var todo: Array = ["run its diagnostics"]
		if not g.ap.registered:
			todo.append("register it in Autopilot with tag %s" % lap.tag)
		elif g.ap.tag != lap.tag:
			todo.append("change its group tag from %s to %s" % [g.ap.tag if g.ap.tag != "" else "(none)", lap.tag])
		todo.append("assign it to %s (not %s)" % [c.user, namesake])
		todo.append("wipe and reset it")
		steps = ", ".join(todo.slice(0, todo.size() - 1)) + ", then " + todo.back()
	var why: String = "The Client Wiki's laptop standard: Windows 11 Pro, %d GB of RAM for %s staff%s." % [need, dept,
		" (%s)" % lap.heavy_why if need == lap.heavy_ram else ""]
	var subject := "Laptop for a new starter" if starter else "Replacement laptop"
	var body: String = ("%s (Managing Director): \"%s starts in %s next week. Can you get a laptop ready for them?\"" % [wiki.director, c.user, dept]
		if starter else
		"%s: \"I dropped my laptop and the screen's shattered. The repair shop has it for two weeks. Can I get a replacement?\"" % c.user)
	var info: String = ("Starter:  %s, %s. Account and licence are ready\nNeeds:    a laptop to %s's standard (Client Wiki)\nBench:    on the Imaging Bench tab (T)" % [c.user, dept, c.client]
		if starter else
		"Caller:   %s, %s. Their own laptop is away for repair\nNeeds:    a replacement to %s's standard (Client Wiki)\nBench:    on the Imaging Bench tab (T)" % [c.user, dept, c.client])
	var out := {
		"priority": 3,
		"subject": subject,
		"body": body,
		"info_title": "Request",
		"info": info,
		"bench": bench,
		"wiki": true,
		"question": "Set a laptop up on the Imaging Bench tab (T), or hold",
		"options": [
			"Done: the laptop is set up with Autopilot and ready for %s" % c.first,
			"Hold: nothing on the bench can go out. Order one to the standard",
		],
		"answer": 1 if hold else 0,
		"hints": [
			"Open the Client Wiki's laptop standard: how much RAM %s staff need, and the staff group tag. Then check every laptop on the Imaging Bench: its specs, state and bench note, and run diagnostics." % dept,
			("%s None of them can go out: %s." % [why, "; ".join(bad)] if hold
				else "%s %s is the one: %s." % [why, good, "; ".join(bad)]),
			("Reset nothing and press Hold, so a laptop to the standard gets ordered." if hold
				else "On %s: %s. Then press Done." % [good, steps]),
		],
		"explain": ("%s Nothing on the bench meets it: %s. Order a laptop to the standard and hold. Never reset a laptop that isn't fit to go out: a wipe can't be undone." % [why, "; ".join(bad)]
			if hold else
			"%s %s is the only fit: %s. On %s: %s. Autopilot then joins it to Entra ID and enrols it in Intune with the staff profile.%s" % [
				why, good, "; ".join(bad), good, steps,
				" Diagnostics catch a worn battery the specs don't show." if bad_battery != "" else ""]),
	}
	if hold:  # held right: a laptop to the standard is ordered, arrives and the ticket comes back (follow_up)
		out.fu = {"kind": "laptop", "c": c.duplicate(), "bench": bench.duplicate(true), "dept": dept, "need": need,
			"namesake": namesake, "subject": subject, "info": info, "why": why,
			"waiting": "the laptop we ordered to arrive"}
	return out


func _laptop_why(lt: Dictionary, dept: String, need: int) -> String:
	match lt.fault:
		"home":
			return "runs Windows 11 Home"
		"ram":
			return "has %d GB, and %s staff need %d" % [lt.ram, dept, need]
		"reserved":
			return "is reserved for %s" % lt.for_who
		"hrhold":
			return "is one HR asked us to keep unwiped"
		"battery":
			return "fails its battery test (%d%%)" % lt.battery
	return ""


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp


# ---------------------------------------------------------------- restore a file (Backups, Day 40)
## Done in Toolbox > Backups (backup.gd): a file on an FS01 share was deleted, emptied, or saved over.
## Backups copy whatever is there, so the newest ones can hold the bad file too: restore the newest good
## version (some backups failed, so it may be a day older). Ask the caller what to do with the file
## there now: replace it, or keep it and restore a copy beside it. Hold (restore nothing) when no backup
## ever caught the file, or when the caller can't change that folder: the data's owner or deputy asks.
const RESTORE_CASES := ["deleted", "wiped", "saved_over", "never", "denied"]
const RESTORE_FILES := {
	"Finance": {"folder": "Budgets", "name": "Q3 budget.xlsx", "link": "the monthly report pulls its numbers from it",
		"new": "Q4 budget", "others": ["Q2 budget.xlsx", "Q3 budget notes.docx", "Cash flow forecast.xlsx"]},
	"HR": {"folder": "Planning", "name": "Leave planner.xlsx", "link": "the staffing sheet pulls its dates from it",
		"new": "training planner", "others": ["Leave planner template.xlsx", "Leave policy.docx", "Training plan.xlsx"]},
	"Projects": {"folder": "Tenders", "name": "Tender pricing.xlsx", "link": "the tender summary pulls its totals from it",
		"new": "pricing for the next tender", "others": ["Tender checklist.docx", "Tender pricing example.xlsx", "Supplier rates.xlsx"]},
	"Marketing": {"folder": "Campaigns", "name": "Campaign plan.xlsx", "link": "the results sheet pulls its dates from it",
		"new": "plan for the next campaign", "others": ["Campaign plan notes.docx", "Mailing list.xlsx", "Event budget.xlsx"]},
}
const BACKUP_FAILS := ["Failed: the snapshot of FS01's disk (VSS) timed out", "Failed: FS01 was restarting for updates and couldn't be reached"]


## Minutes from midnight this morning: day 1 is yesterday.
static func _ago(day: int, mins: int) -> int:
	return mins - day * 1440


## The way a caller says a time: "yesterday, about 3:10pm".
static func _said(at: int) -> String:
	var day := -floori(at / 1440.0)
	var mins := roundi((at + day * 1440) / 5.0) * 5
	return "%s, about %s" % ["this morning" if day == 0 else ("yesterday" if day == 1 else "%d days ago" % day), _clock(mins)]


func _make_restore(c: Dictionary) -> Dictionary:
	var Bk := preload("res://scripts/backup.gd")
	var wiki := wiki_page(c.client)
	var guard := 0
	while c.user in wiki.people and guard < 200:  # the caller isn't one of the data owners or deputies
		guard += 1
		c.first = _pick(FIRST)
		c.last = _pick(LAST)
		c.user = "%s %s" % [c.first, c.last]
		c.sam = (c.first.substr(0, 1) + c.last).to_lower()
	var roll := rng.randf()
	var case: String = "deleted" if roll < 0.2 else ("wiped" if roll < 0.45 else ("saved_over" if roll < 0.7 else ("never" if roll < 0.85 else "denied")))
	case = demo.get("restore_case", case)
	var dept: String = demo.get("restore_dept", _pick(DEPTS))
	var about: Dictionary = RESTORE_FILES[dept]
	var own: Dictionary = wiki.owners[dept]
	var name: String = about.name
	var folder := "\\\\FS01\\%s\\%s" % [dept, about.folder]
	var mate: String = _pick(FIRST.filter(func(f: String) -> bool: return f != c.first))

	var points: Array = []
	for at in [_ago(0, 360), _ago(1, 1080), _ago(1, 360), _ago(2, 1080), _ago(2, 360), _ago(3, 1080), _ago(3, 360)]:
		points.append({"at": at, "ok": true, "note": ""})

	# When it went wrong: first thing today, yesterday or two days ago (all before the shift starts).
	var day: int = demo.get("restore_day", rng.randi_range(0, 2))
	var bad_at: int = _ago(0, rng.randi_range(425, 445)) if day == 0 else _ago(day, rng.randi_range(660, 990))
	var kb := rng.randi_range(180, 620)
	var versions: Array = []
	var only_read := false     # denied: in the folder's Read group, not from another team
	var now_bad := {}
	var mode := "replace"
	var missed := false        # never: the backups that would have caught it failed
	if case == "never":
		missed = demo.get("restore_missed", rng.randf() < 0.4)
		if missed:  # made two days ago, gone yesterday morning: both backups in between failed
			versions = [{"at": _ago(2, rng.randi_range(540, 660)), "kb": kb}, {"at": _ago(1, rng.randi_range(540, 660)), "kb": -1}]
			for p in points:
				if p.at in [_ago(2, 1080), _ago(1, 360)]:
					p.ok = false
		else:  # made and lost between two backups
			var d := rng.randi_range(0, 1)
			var made: int = _ago(0, rng.randi_range(390, 410)) if d == 0 else _ago(1, rng.randi_range(510, 600))
			var gone: int = _ago(0, rng.randi_range(440, 460)) if d == 0 else _ago(1, rng.randi_range(780, 990))
			versions = [{"at": made, "kb": kb}, {"at": gone, "kb": -1}]
	else:
		versions = [
			{"at": _ago(rng.randi_range(9, 20), rng.randi_range(540, 1020)), "kb": kb - rng.randi_range(8, 40)},
			{"at": _ago(day + rng.randi_range(2, 4), rng.randi_range(540, 1020)), "kb": kb},
			{"at": _ago(day + 1, rng.randi_range(840, 1050)), "kb": kb + rng.randi_range(5, 16)},
		]
		if day > 0 and rng.randf() < 0.4:  # they'd worked on it that day too: no backup caught that
			versions.append({"at": _ago(day, rng.randi_range(520, 600)), "kb": versions[-1].kb + rng.randi_range(2, 8)})
		# The newest one or two backups from before it went wrong may have failed.
		var fails := 0
		var f_roll := rng.randf()
		fails = demo.get("restore_fails", 0 if f_roll < 0.4 else (1 if f_roll < 0.7 else 2))
		for p in points:
			if fails > 0 and p.at < bad_at:
				p.ok = false
				fails -= 1
		match case:
			"deleted", "denied":
				versions.append({"at": bad_at, "kb": -1})
			"wiped":
				mode = demo.get("restore_mode", _pick(["replace", "beside"]))
				versions.append({"at": bad_at, "kb": rng.randi_range(9, 12)})
				if mode == "beside":  # a colleague has started filling in the empty one since
					versions.append({"at": bad_at + (rng.randi_range(8, 18) if day == 0 else rng.randi_range(35, 70)), "kb": versions[-1].kb + rng.randi_range(3, 7)})
			"saved_over":
				mode = demo.get("restore_mode", _pick(["replace", "beside"]))
				versions.append({"at": bad_at, "kb": versions[-1].kb + _pick([-1, 1]) * rng.randi_range(9, 24)})
		now_bad = versions[-1]
	for p in points:
		if not p.ok:
			p.note = _pick(BACKUP_FAILS)

	# The newest good version in a backup that worked, and the newest backup it's in.
	var good: Array = versions.filter(func(v: Dictionary) -> bool: return v.kb >= 0 and v.at < bad_at) if case != "never" else []
	var best := {}
	var best_point := 0
	for p in points:
		if best.is_empty() and p.ok and p.at < bad_at and not good.is_empty():
			best = Bk.version_at({"versions": good}, p.at)
			best_point = p.at
	var last_good: Dictionary = good[-1] if not good.is_empty() else {}

	var files: Array = [{"name": name, "versions": versions, "now": versions[-1].duplicate(), "put": 0}]
	for o in about.others:
		var v := {"at": _ago(rng.randi_range(5, 25), rng.randi_range(540, 1020)), "kb": rng.randi_range(30, 400)}
		files.append({"name": o, "versions": [v], "now": v.duplicate(), "put": 0})
	files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)

	var team: String = dept
	if case == "denied":
		only_read = demo.get("restore_read", rng.randf() < 0.5)
		if not only_read:
			team = _pick(DEPTS.filter(func(d: String) -> bool: return d != dept))
	var groups := "GG_Staff, GG_%s_%s" % [team, "Read" if only_read else "Modify"]
	var hold: bool = case in ["never", "denied"]
	var hold_why := ""
	if case == "denied":
		hold_why = ("%s can open the files in %s but not change them" % [c.first, folder] if only_read else "%s has no access to %s at all" % [c.first, folder]) + ", so %s or %s has to ask for it (Client Wiki)" % [own.owner, own.deputy]
	elif case == "never":
		hold_why = "no backup that worked was taken while %s existed, so there's no copy to restore" % name
	var bk := {"folder": folder, "points": points, "files": files, "copies": [], "goal": {
		"hold": hold, "file": name, "first": c.first, "mode": mode, "case": case, "at": best.get("at", 0), "point": best_point,
		"hold_why": hold_why, "held_msg": "Held it, but %s can change that folder and %s has a good copy: restore it" % [c.first, Bk.point_name(best_point)],
		"not_beside": "Restored a copy beside it, but %s wanted it back in place: %s, so it still opens the bad one" % [c.first, about.link],
		"not_replace": ("Replaced the one on FS01: that took %s's new figures out of the folder%s, and you were asked to keep it" % [mate, ", and no backup has them" if day == 0 else ""] if case == "wiped"
			else "Replaced the one on FS01: that was %s's new %s, and you were asked to keep it" % [c.first, about.new])}}
	if case in ["deleted", "denied"]:
		bk.goal.not_beside = "Nothing was put back under its own name, %s" % name

	# ---- what the caller says
	var asks: Array = []
	var q_when := "When was it last right?"
	var body := ""
	match case:
		"deleted":
			body = "%s has gone from the %s folder. Can you get it back, please?" % [name, about.folder]
			asks.append({"q": q_when, "a": "I saved it %s, and it was there then. Now it's gone, and I didn't delete it." % _said(last_good.at), "need": false})
			asks.append({"q": "Could it have been moved, or be in your Recycle Bin?", "a": "I searched the whole share and I can't find it. It's not in my Recycle Bin either.", "need": false})
		"denied":
			body = "%s has gone from the %s team's %s folder. Can you put it back, please?" % [name, dept, about.folder]
			asks.append({"q": q_when, "a": "I'm not sure. It was there the other day." if only_read else "I don't know, I can't open that folder myself.", "need": false})
		"never":
			body = "%s has gone from the %s folder. Can you get it back, please?" % [name, about.folder]
			asks.append({"q": q_when, "a": "I only made it %s. It had gone when I looked %s." % [_said(versions[0].at), _said(versions[1].at)], "need": false})
			asks.append({"q": "Could it have been moved, or be in your Recycle Bin?", "a": "I searched the whole share and I can't find it. It's not in my Recycle Bin either.", "need": false})
		"wiped":
			body = "%s on the %s share is empty! It opens, but everything in it has gone. Can you get it back, please?" % [name, dept]
			asks.append({"q": q_when, "a": "I saved it %s, and everything was in it then." % _said(last_good.at), "need": false})
		"saved_over":
			body = "I've saved over %s on the %s share by mistake. Can you get the old one back, please?" % [name, dept]
			asks.append({"q": "When did you save over it?", "a": "It was %s. I opened it to start the %s from, and hit Save instead of Save As." % [_said(bad_at), about.new], "need": true,
				"missing": "You never asked %s when they saved over it. The bad file is about the same size as the good one, so picking a backup was a guess" % c.first})
	if case in ["wiped", "saved_over"]:
		var keep := ""
		if mode == "replace":
			keep = ("Replace it, there's nothing in it worth keeping. It has to have the same name in the same place: %s." if case == "wiped"
				else "Replace it: I've saved the new one somewhere else since. It has to have the same name in the same place: %s.") % about.link
		else:
			keep = ("Keep it, please: %s has started typing new figures into it. Put the old one next to it and I'll join them up." % mate if case == "wiped"
				else "Keep it, please: it's the new %s now, and I need that too. Put the old one next to it and I'll rename them." % about.new)
		asks.append({"id": "keep", "q": "What should happen to the one that's there now?", "a": keep, "need": true,
			"missing": "You never asked %s what to do with the file that's there now, so whether to replace it or keep it was a guess" % c.first})
	asks.append({"q": "Is it your file?", "a": ("I only look things up in it. I can't change anything in that folder." if only_read
		else "No, I'm in %s. Someone in %s said it had gone, so I said I'd ring." % [team, dept] if case == "denied"
		else "Yes, I keep it up to date for the %s team." % dept), "need": false})
	var chat := {"with": c.user, "about": "Chat with %s about the file." % c.user,
		"log": [{"me": false, "text": body}], "asks": asks}

	# ---- what the evidence shows, for the hints and the result
	var failed: Array = points.filter(func(p: Dictionary) -> bool: return not p.ok).map(func(p: Dictionary) -> String: return Bk.when(p.at))
	var with_bad: Array = []
	if case in ["wiped", "saved_over"]:
		with_bad = points.filter(func(p: Dictionary) -> bool: return p.at > bad_at).map(func(p: Dictionary) -> String: return Bk.when(p.at))
	var fail_line := "" if failed.is_empty() else "Failed backup%s: %s. " % ["" if failed.size() == 1 else "s", " and ".join(failed)]
	var bad_line := ""
	if not with_bad.is_empty():
		bad_line = "The bad file was saved %s, and the backup%s since then (%s) copied it too: a backup copies whatever is there. " % [
			Bk.when(bad_at), "" if with_bad.size() == 1 else "s", _list(with_bad)]
	elif case == "deleted" and bad_at < points[0].at:
		bad_line = "It was deleted %s, so it isn't in the backups since then. " % Bk.when(bad_at)
	var evidence := ""
	var explain := ""
	var do_it := ""
	if case == "denied":
		evidence = "%s is in %s. Changing files in this folder takes GG_%s_Modify, and the client only lets us restore for someone who has it, or for the data's owner or deputy." % [c.first, groups, dept]
		do_it = "Restore nothing and press Hold: %s or %s has to ask for it in the PSA." % [own.owner, own.deputy]
		explain = "%s is in %s, so %s. The client's rule (Client Wiki): we restore for anyone who can change the folder's files; for anyone else, the data's owner (%s) or deputy (%s) asks. The file may have been removed on purpose, and it isn't %s's to bring back. It's safe in the backups while you check with them." % [
			c.first, groups, "they can open these files but not change or delete them" if only_read else "they have no access to the %s folder" % dept, own.owner, own.deputy, c.first]
	elif case == "never":
		evidence = ("%s was made %s and was gone by %s. " % [name, Bk.when(versions[0].at), Bk.when(versions[1].at)]) + (
			"The only two backups in between, %s, both failed." % " and ".join(failed) if missed else "No backup ran in between (they run at 06:00 and 18:00), so none of them has it.")
		do_it = "Restore nothing and press Hold: no backup has it. Don't hand over a file with a similar name instead."
		explain = evidence + " There's nothing to restore, so say so honestly and don't hand over a different file. Ask %s where else a copy might be (emailed to someone, saved on their own PC), and hold while they look. Files deleted from a network share don't go to your own Recycle Bin, so that's no help here." % c.first
		if missed:
			explain += " Two failed backups in a row also needs its own ticket: nobody should find out from a lost file."
	else:
		evidence = "%s%sThe newest good one is in %s: %d KB, modified %s." % [bad_line, fail_line, Bk.point_name(best_point), best.kb, Bk.when(best.at)]
		var how := ("put it back where it was" if case == "deleted" else "replace the one on FS01 with it" if mode == "replace" else "restore a copy beside the one there now")
		do_it = "Open %s, pick %s and %s. Then press Done." % [Bk.point_name(best_point), name, how]
		explain = evidence + " "
		if case == "deleted":
			explain += "Putting it back where it was keeps its name, so links to it work again. Files deleted from a network share don't go to your own Recycle Bin, which is why backups matter here. "
		elif mode == "replace":
			explain += "%s said to replace it: %s, so a copy under another name wouldn't fix that. " % [c.first, about.link]
		elif case == "wiped":
			explain += "%s has been typing into the one there now, so replacing it would lose that: a copy beside it keeps both. " % mate
		else:
			explain += "The one there now is %s's new %s, so replacing it would lose that: a copy beside it keeps both. " % [c.first, about.new]
		if best.at != last_good.at:
			var lost: Array = good.filter(func(v: Dictionary) -> bool: return v.at > best.at).map(func(v: Dictionary) -> String: return Bk.when(v.at))
			explain += "It's not quite the last good one: the changes saved %s aren't in any backup that worked, so tell %s they'll need redoing." % [_list(lost), c.first]
		else:
			explain += "That's the last good save, so nothing is lost."
		if not failed.is_empty():
			explain += " Log the failed backup%s too, so someone fixes the cause." % ("" if failed.size() == 1 else "s")
	var ask_first := "On the Messages tab, ask %s when it was last right" % c.first
	if case == "saved_over":
		ask_first = "On the Messages tab, ask %s when they saved over it" % c.first
	if case in ["wiped", "saved_over"]:
		ask_first += " and what to do with the one that's there now"
	var out := {
		"priority": 2 if rng.randf() < 0.3 else 3,
		"subject": {"wiped": "My spreadsheet is empty", "saved_over": "Saved over a file by mistake"}.get(case, "File missing from the %s share" % dept),
		"body": "%s: \"%s\"" % [c.user, body],
		"info_title": "Call notes",
		"info": "File:      %s\nFolder:    %s\nAccess:    GG_%s_Read: open files\n           GG_%s_Modify: change and delete too\nCaller:    %s\nGroups:    %s\nPolicy:    restore for anyone who can change the\n           folder's files. Anyone else: the data's\n           owner or deputy asks (Client Wiki)" % [
			name, folder, dept, dept, c.user, groups],
		"bk": bk,
		"chat": chat,
		"question": "Ask what happened (C), find the right version in Backups (T), then close it",
		"options": [
			"Done: I've restored it in Backups",
			"Hold: restore nothing. There's no copy, or it isn't theirs to ask for",
		],
		"answer": 1 if hold else 0,
		"hints": [
			"First compare the caller's groups with who can change that folder. %s. Then open Backups and compare the folder on FS01 now with each backup: the size and the modified time." % ask_first,
			evidence,
			do_it,
		],
		"explain": explain,
	}
	if case == "denied":  # held right: someone asks for it in the PSA and it comes back (Day 41)
		out.fu = {"kind": "restore", "c": c.duplicate(), "dept": dept, "bk": bk.duplicate(true), "again": false,
			"waiting": "the %s data's owner or deputy to ask for it" % dept}
	return out


## Back from hold (Day 41): a file the caller couldn't ask for. Now someone has asked for it in the PSA.
## The data's owner or deputy (Client Wiki): ask whether anyone removed it on purpose, then put it back from
## the newest backup that has it. Anyone else (another department's owner or deputy, who can't change that
## folder either): restore nothing and hold again; then the owner or deputy asks (never a third time).
func _follow_restore(f: Dictionary) -> Dictionary:
	var Bk := preload("res://scripts/backup.gd")
	var c: Dictionary = f.c
	var dept: String = f.dept
	var wiki := wiki_page(c.client)
	var own: Dictionary = wiki.owners[dept]
	var about: Dictionary = RESTORE_FILES[dept]
	var bk: Dictionary = f.bk.duplicate(true)
	var goal: Dictionary = bk.goal
	var name: String = goal.file
	var folder: String = bk.folder
	var file := Bk.file_in(bk, name)
	var gone_at: int = file.versions[-1].at
	var good: Array = file.versions.filter(func(v: Dictionary) -> bool: return v.kb >= 0 and v.at < gone_at)
	var last_good: Dictionary = good[-1]
	var wrong: bool = not f.again and demo.get("restore_wrong", rng.randf() < 0.3)
	var their: String = _pick(DEPTS.filter(func(d: String) -> bool: return d != dept)) if wrong else dept
	var role: String = _pick(["owner", "deputy"]) if wrong else ("owner" if rng.randf() < 0.6 else "deputy")
	var who: String = wiki.owners[their][role]
	var title: String = wiki.owners[their][role + "_title"]
	var who_first: String = who.get_slice(" ", 0)
	var groups := "GG_Staff, GG_%s_Modify" % their

	var asks: Array = []
	var body := ""
	var evidence := ""
	var explain := ""
	var do_it := ""
	if wrong:
		goal.hold = true
		goal.case = "denied"
		goal.hold_why = "%s is the %s data's %s, not the %s data's, and can't change %s either: only %s or %s can ask for it (Client Wiki)" % [
			who, their, role, dept, folder, own.owner, own.deputy]
		body = "Can you put %s back in the %s folder, please? %s told me it had gone." % [name, about.folder, c.first]
		asks.append({"q": "Is it your team's file?", "a": "No, it's the %s team's. %s sits near me, so I said I'd chase it." % [dept, c.first], "need": false})
		asks.append({"q": "Did anyone move or archive it on purpose?", "a": "I've no idea, it isn't my team's folder. You'd have to ask the %s team." % dept, "need": false})
		evidence = "%s is the %s on the Client Wiki: the %s data's %s. The %s data's owner is %s and the deputy is %s. %s is in %s, so can't change %s either." % [
			who, title, their, role, dept, own.owner, own.deputy, who_first, groups, folder]
		do_it = "Restore nothing and press Hold again: %s or %s has to ask for it in the PSA." % [own.owner, own.deputy]
		explain = evidence + " Being another team's data owner or deputy doesn't make it theirs to ask for: the client's rule names that data's own owner or deputy only. Hold again and wait for one of them; the file is safe in the backups meanwhile."
	else:
		goal.hold = false
		goal.case = "deleted"
		goal.mode = "replace"
		goal.held_msg = "Held it again, but %s is the %s data's %s on the Client Wiki and asked for it, and %s has a good copy: restore it" % [
			who, dept, role, Bk.point_name(goal.point)]
		body = "%s here. Please put %s back in %s for %s." % [who, name, folder, c.first]
		asks.append({"id": "purpose", "q": "Did anyone in your team move or archive it on purpose?", "a": "No, I've checked with the team: nobody did, and %s. Put it back where it was, please, under the same name." % about.link, "need": true,
			"missing": "You never asked %s whether anyone had removed it on purpose. Files are sometimes moved or archived for a reason, so check with the owner before bringing one back" % who_first})
		asks.append({"q": "When was it last right?", "a": "It was last saved %s, and it was fine then." % _said(last_good.at), "need": false})
		var points: Array = bk.points
		var failed: Array = points.filter(func(p: Dictionary) -> bool: return not p.ok).map(func(p: Dictionary) -> String: return Bk.when(p.at))
		var fail_line := "" if failed.is_empty() else "Failed backup%s: %s. " % ["" if failed.size() == 1 else "s", " and ".join(failed)]
		var bad_line := "It was deleted %s, so it isn't in the backups since then. " % Bk.when(gone_at) if gone_at < points[0].at else ""
		var best := Bk.version_at(file, goal.point)
		evidence = "%s%sThe newest good one is in %s: %d KB, modified %s." % [bad_line, fail_line, Bk.point_name(goal.point), best.kb, Bk.when(best.at)]
		do_it = "On the Messages tab (C), ask %s whether anyone removed it on purpose. Then open %s, pick %s and put it back where it was. Then press Done." % [who_first, Bk.point_name(goal.point), name]
		explain = "Holding it was right: %s couldn't ask for it. %s is the %s data's %s on the Client Wiki, so this request counts, and nobody in the team removed it on purpose. %s Putting it back where it was keeps its name, so links to it work again. " % [
			c.first, who, dept, role, evidence]
		if best.at != last_good.at:
			var lost: Array = good.filter(func(v: Dictionary) -> bool: return v.at > best.at).map(func(v: Dictionary) -> String: return Bk.when(v.at))
			explain += "It's not quite the last save: the changes saved %s aren't in any backup that worked, so tell %s they'll need redoing." % [_list(lost), who_first]
		else:
			explain += "That's the last save, so nothing is lost."
		if not failed.is_empty():
			explain += " Log the failed backup%s too, so someone fixes the cause." % ("" if failed.size() == 1 else "s")
	var chat := {"with": who, "about": "Chat with %s about the file." % who, "log": [{"me": false, "text": body}], "asks": asks, "typing": false}
	var out := {
		"priority": 3,
		"subject": "Put %s back (asked in the PSA)" % name,
		"body": "Back from hold: %s, the %s, has asked in the PSA for %s to be put back in %s. %s rang about it first." % [who, title, name, folder, c.user],
		"info_title": "Request",
		"info": "File:      %s\nFolder:    %s\nAccess:    GG_%s_Read: open files\n           GG_%s_Modify: change and delete too\nRang:      %s (held: couldn't ask for it)\nAsked by:  %s, %s, in the PSA\nGroups:    %s\nPolicy:    restore for anyone who can change the\n           folder's files. Anyone else: the data's\n           owner or deputy asks (Client Wiki)" % [
			name, folder, dept, dept, c.user, who, title, groups],
		"bk": bk,
		"chat": chat,
		"wiki": true,
		"question": "Check who asked on the Client Wiki (W), ask them about it (C), then restore it in Backups (T) or hold",
		"options": [
			"Done: I've restored it in Backups",
			"Hold: restore nothing. There's no copy, or it isn't theirs to ask for",
		],
		"answer": 1 if wrong else 0,
		"hints": [
			"Open the Client Wiki tab: is %s the %s data's owner or deputy? Compare their groups with who can change %s." % [who, dept, folder],
			evidence,
			do_it,
		],
		"explain": explain,
	}
	if wrong:
		out.fu = {"kind": "restore", "c": c.duplicate(), "dept": dept, "bk": f.bk.duplicate(true), "again": true,
			"waiting": "the %s data's owner or deputy to ask for it" % dept}
	return out


## ["a", "b", "c"] -> "a, b and c"
static func _list(a: Array) -> String:
	return str(a[0]) if a.size() == 1 else "%s and %s" % [", ".join(a.slice(0, -1)), a[-1]]


# ---------------------------------------------------------------- helpers
## Minutes after midnight as the shift clock shows them: 9:05am, 12:40pm.
static func _clock(mins: int) -> String:
	@warning_ignore("integer_division")
	var h: int = mins / 60
	return "%d:%02d%s" % [(h - 1) % 12 + 1, mins % 60, "am" if h < 12 else "pm"]


func _pick(a: Array):
	return a[rng.randi() % a.size()]


## Shuffle options so the right answer isn't always in the same slot.
func _shuffle_options(t: Dictionary) -> void:
	var opts: Array = t.options
	var right: String = opts[t.answer]
	for i in range(opts.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = opts[i]
		opts[i] = opts[j]
		opts[j] = tmp
	t.answer = opts.find(right)


# ---------------------------------------------------------------- Day 30: one outage, many callers
## While an office internet outage (a network ticket, `p`) is open, colleagues at the same client
## ring about it too. One fault gets one ticket: a caller in the office is linked to the open
## incident (desk.gd closes the linked tickets when it's fixed). A caller working from home is on
## their own internet, which the office outage can't explain. Where they are is on Messages.
## `pid` is the open incident's ticket number. Not in KINDS: desk.gd rings these only during an outage.
func me_too(p: Dictionary, pid: int) -> Dictionary:
	var first: String = _pick(FIRST)
	var last: String = _pick(LAST)
	while "%s %s" % [first, last] == p.user or first == p.user.get_slice(" ", 0):
		first = _pick(FIRST)
		last = _pick(LAST)
	var user := "%s %s" % [first, last]
	var home: bool = demo.get("metoo_home", rng.randf() < 0.3)
	var where: String = ("At home today, on my own Wi-Fi. My phone's on the same Wi-Fi and that won't load anything either." if home
		else _pick(["In the office, at my desk. Everyone around me has lost it too.", "In the office, at reception. Nobody here can get online."]))
	var chat := {
		"with": user, "about": "Chat with %s, who rang about the internet." % user, "log": [],
		"asks": [
			{"id": "where", "q": "Are you in the office today, or working from somewhere else?", "a": where, "need": true,
				"missing": "You never asked %s where they were, so whether it's the office outage was a guess" % first},
			{"q": "When did it stop working?", "a": _pick(["A few minutes ago.", "About ten minutes ago, I think.", "Just now, halfway through an email."]), "need": false},
			{"q": "Have you tried restarting your computer?", "a": "Yes, just now. Still nothing.", "need": false},
		],
	}
	var link := "Link it to #%d, the office outage: it's the same fault" % pid
	var router := "Not the office outage: talk them through restarting their home router"
	var options := [link, router, "Log it as a second P1 outage and diagnose it from scratch"]
	var t := {
		"kind": "metoo",
		"client": p.client,
		"user": user,
		"parent": pid,
		"home": home,
		"priority": 3,
		"subject": _pick(["Is the internet down?", "No internet for me either", "Can't get on anything"]),
		"body": "%s: \"Is the internet down? Nothing will load for me, websites or email.\"" % first,
		"chat": chat,
		"info_title": "Open incident at %s" % p.client,
		"info": "#%d  P%d  %s\nLogged by %s: %s\n\nOne fault, one ticket: link callers hit by the same outage to it, and they close when it's fixed.\nOnly people on the office's network are part of it." % [
			pid, p.priority, p.subject, p.user, p.body.substr(p.body.find("\"")) if "\"" in p.body else p.body],
		"question": "Ask where they are (Messages tab), then: is this the office outage?",
		"options": options,
		"answer": 1 if home else 0,
		"hints": [
			"Ask %s on the Messages tab where they're working today: the office outage only reaches people on the office's network." % first,
			("%s is at home, and their phone on the same Wi-Fi can't load anything either: that's their own internet, not the office's." % first) if home
				else ("%s is in the office, where nobody can get online: it's the same fault as #%d." % [first, pid]),
			"Ask where they are (C), then pick \"%s\"." % (router if home else link),
		],
		"explain": ("%s is working from home, and their phone on the same Wi-Fi can't load anything either, so it's their home connection: the office outage has nothing to do with it. Restarting the home router (off for 30 seconds, then on) is the first step; if that doesn't bring it back, their internet provider is next. Linking it to #%d would leave them waiting on a fix that never reaches them." % [first, pid]) if home
			else ("%s is in the office, where nobody can get online: it's the same outage as #%d. Link it, so the fault has one ticket (one fix, one set of updates) and this one closes when that's fixed. Diagnosing it again would just find the same fault twice." % [first, pid]),
	}
	t.link = link  # desk.gd: picking this (rightly) links the ticket rather than closing it
	_shuffle_options(t)
	return t
