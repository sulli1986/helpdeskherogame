extends VBoxContainer
## Toolbox › Accounts: the client's user directory. Pick a user to see their profile, then unlock,
## reset the password, require a change at next sign-in, or tick their groups. Changes go straight
## into the ticket's acct.users; check() compares them with acct.goal when the ticket is answered.
## acct = {users: [user], orig: [user] (untouched copy), groups: [String], goal: {...}}
## user = {name, sam, upn, title, locked, lock_info, pwd, reset, must_change, mobile, licence,
##         device, methods, groups: [String], left (optional: why they're disabled)}
## goal = {hold: bool, sam, unlock: bool, reset: bool, must_change: bool, add: [String], hold_why,
##         licence (optional: the licence the user must end up with), free (optional: the leaver whose
##         licence may be removed)}
## acct.skus (licence tickets only) = [{name, total, others}]: others = in use by staff not listed here.
## acct.security (MFA tickets): each user also has signins: [String] (newest first), sessions: [String],
##   auth: [{id, text}] (MFA methods), rules: [{id, text}] (inbox rules), blocked, revoked, mfa_off,
##   trusted (an IP made a trusted location), foreign_ip (optional: the attacker's IP in their log).
##   goal.revoke: sessions must be revoked; goal.remove / goal.drop: the auth / rule ids that are the
##   attacker's. Removing any other method or rule is wrong, and sign-in must not be left blocked.
## acct.bitlocker (BitLocker tickets): each user also has devices: [{name, about, keys: [{id, drive, when,
##   pwd}]}] and read: [key id] (keys read out to the caller). acct.screen = the first 8 characters of
##   the key ID on the caller's recovery screen; goal.key = the only key that may be read out.
## acct.leaver (leaver tickets): each user also has blocked, revoked, sessions: [String], deleted, and
##   mbx = {type: "User"/"Shared", gb, delegates: [sam] (Full Access), reply: "" or the automatic reply,
##   reply_to: the sam it sends people to}. goal.delegate = who gets Full Access, goal.reply = whether the
##   requester wants an automatic reply. check_leaver() judges these tickets.
## acct.mailbox (shared mailbox tickets, Day 34): the list also holds shared mailboxes (shared: true,
##   blocked: true, licence "None") whose mbx = {type: "Shared", gb, full, send_as, behalf: [sam]}.
##   goal.mbx = the mailbox the caller (goal.sam) wants, goal.need = "read" / "send_as" / "behalf".
##   check_mailbox() judges these tickets.
## acct.lockout (lockout tickets, Day 36): the locked user also has lockouts: [String] (DC01's event 4740,
##   newest first) and lock_from (what the caller computer is). goal.reset_wrong / goal.must_wrong replace
##   the usual line when a reset or a forced change is wrong (locked out again by an old password somewhere).
## acct.phone (lost phone tickets, Day 37): each user also has ext (desk phone), mdm: [{id, name, os, kind,
##   owner ("Corporate"/"Personal"), seen, act ("" / "wipe" / "retire")}] (Intune devices), auth, sessions,
##   blocked, revoked and tap (a Temporary Access Pass issued). goal.lost = the lost device's id, goal.act =
##   "wipe" or "retire", goal.remove = the lost phone's Authenticator, goal.tap = whether a pass is due.
##   check_phone() judges these tickets.

signal changed

const UI := preload("res://scripts/ui.gd")
const PERMS := ["full", "send_as", "behalf"]
const PERM_NAMES := {"full": "Full Access", "send_as": "Send As", "behalf": "Send on Behalf"}

var acct: Dictionary = {}
var selected := ""        # sam of the open profile
var touch := false
var _enabled := true
var _list: VBoxContainer
var _profile: Label
var _actions: HFlowContainer
var _groups: VBoxContainer
var _groups_head: Label
var _title: Label
var _lic_head: Label
var _lic: VBoxContainer
var _sec: VBoxContainer   # MFA tickets: sign-in log, sessions, MFA methods, inbox rules
var sec_log: Control      # the sign-in log box (the demo scrolls to it)
var dev_head: Control     # BitLocker tickets: the Devices heading (the demo scrolls to it)
var off_head: Control     # leaver tickets: the Offboarding heading (the demo scrolls to it)
var mbx_head: Control     # leaver tickets: the Mailbox heading (the demo scrolls to it)
var lock_head: Control    # lockout tickets: the Lockouts heading (the demo scrolls to it)
var mdm_head: Control     # lost phone tickets: the Devices (Intune) heading (the demo scrolls to it)
var auth_head: Control    # lost phone tickets: the Sign-in methods heading (the demo scrolls to it)
var perm_rows := {}       # shared mailbox tickets: sam -> that person's permissions row (the demo scrolls to it)
var _client := ""
var _arm_delete := ""     # leaver tickets: the user whose Delete button is waiting for a second press
var shown := {}           # BitLocker key ids whose recovery password is on screen


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_title = UI.label(self, "", 14, UI.ACCENT)
	UI.label(self, "Users", 13, UI.MUTED)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	add_child(_list)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 10))
	add_child(box)
	_profile = UI.wrap(UI.label(box, "", 13, Color("b8f5c8")))
	_profile.add_theme_font_override("font", UI.mono())
	_actions = HFlowContainer.new()
	_actions.add_theme_constant_override("h_separation", 6)
	_actions.add_theme_constant_override("v_separation", 6)
	add_child(_actions)
	_sec = VBoxContainer.new()
	_sec.add_theme_constant_override("separation", 6)
	add_child(_sec)
	_lic_head = UI.label(self, "Licences (whole company)", 13, UI.MUTED)
	_lic = VBoxContainer.new()
	_lic.add_theme_constant_override("separation", 4)
	add_child(_lic)
	_groups_head = UI.label(self, "Groups (ticked = member)", 13, UI.MUTED)
	_groups = VBoxContainer.new()
	_groups.add_theme_constant_override("separation", 4)
	add_child(_groups)
	UI.wrap(UI.label(self, "Changes apply straight away. Then close it on the Ticket tab: Done, or change nothing and refuse / hold.", 13, UI.MUTED))


func open(a: Dictionary, client: String, enabled := true) -> void:
	if not is_same(a, acct):
		shown = {}
		_arm_delete = ""
	acct = a
	_client = client
	_enabled = enabled
	_title.text = "Toolbox  ›  Accounts  ·  %s" % client
	if selected == "" or _user(selected).is_empty():
		selected = ""
	_refresh()


func set_enabled(on: bool) -> void:
	_enabled = on
	_refresh()


# ------------------------------------------------------------------ actions (also used by the demo)
func select(sam: String) -> void:
	selected = sam
	_arm_delete = ""
	_refresh()


func unlock() -> void:
	var u := _user(selected)
	if _enabled and _live(u) and u.locked:
		u.locked = false
		u.lock_info = ""
		_changed()


func reset_password() -> void:
	var u := _user(selected)
	if _enabled and _live(u):
		u.reset = true
		u.pwd = "temporary password set just now (read it to them)"
		_changed()


func set_must_change(on: bool) -> void:
	var u := _user(selected)
	if _enabled and _live(u):
		u.must_change = on
		_changed()


func set_group(g: String, on: bool) -> void:
	var u := _user(selected)
	if not _enabled or not _live(u) or (g in u.groups) == on:
		return
	if on:
		u.groups.append(g)
	else:
		u.groups.erase(g)
	_changed()


## Give the open user this licence (it replaces the one they have). Needs one spare.
func assign_licence(sku: String) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and u.licence != sku and spare(acct, sku) > 0:
		u.licence = sku
		_changed()


func remove_licence() -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and u.licence != "None":
		u.licence = "None"
		_changed()


func block_signin(on: bool) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and u.get("blocked", false) != on:
		u.blocked = on
		_changed()


## Sign them out everywhere: every refresh token and session is revoked.
func revoke_sessions() -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and not u.get("revoked", false):
		u.revoked = true
		u.sessions = []
		_changed()


func remove_method(id: String) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty():
		u.auth = u.auth.filter(func(m: Dictionary) -> bool: return m.id != id)
		_changed()


func delete_rule(id: String) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty():
		u.rules = u.rules.filter(func(r: Dictionary) -> bool: return r.id != id)
		_changed()


func set_mfa_off(on: bool) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and u.get("mfa_off", false) != on:
		u.mfa_off = on
		_changed()


## Named locations are organisation-wide in Entra; the button sits on the user whose log shows the IP.
func trust_ip(on := true) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and u.get("foreign_ip", "") != "":
		u.trusted = u.foreign_ip if on else ""
		_changed()


## Lost phone tickets: send Intune's Wipe (factory reset) or Retire (company apps and data only) to a
## device. Either one is final: it waits for the device to come online and can't be taken back here.
func device_action(id: String, what: String) -> void:
	var u := _user(selected)
	if not _enabled or u.is_empty():
		return
	for d in u.get("mdm", []):
		if d.id == id and d.act == "":
			d.act = what
			_changed()


## Lost phone tickets: a Temporary Access Pass (one use, valid an hour) to set up a new sign-in method.
func issue_tap() -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and not u.get("tap", false):
		u.tap = true
		_changed()


## BitLocker: reveal a key's recovery password (Entra logs who looked, but nothing is disclosed yet).
func show_key(id: String) -> void:
	shown[id] = true
	_refresh()


## Read a shown recovery password out to the caller. It counts once said, right or wrong.
func read_key(id: String) -> void:
	var u := _user(selected)
	if _enabled and not u.is_empty() and shown.has(id) and not id in u.read:
		u.read.append(id)
		_changed()


## Leavers: turn the user mailbox into a shared mailbox. Exchange only converts a licensed mailbox.
func convert_shared() -> void:
	var u := _user(selected)
	if _enabled and _live(u) and u.mbx.type == "User" and u.licence != "None":
		u.mbx.type = "Shared"
		_changed()


## Leavers: put back the licence that was removed before the mailbox was converted.
func restore_licence() -> void:
	var u := _user(selected)
	var o := _user_in(acct.get("orig", []), selected)
	if _enabled and _live(u) and u.licence == "None" and not o.is_empty() and o.licence != "None":
		u.licence = o.licence
		_changed()


## Leavers: Full Access to the open user's mailbox for someone else (sam), or take it away.
func set_access(sam: String, on: bool) -> void:
	var u := _user(selected)
	if not _enabled or not _live(u) or sam == u.sam or (sam in u.mbx.delegates) == on:
		return
	if on:
		u.mbx.delegates.append(sam)
	else:
		u.mbx.delegates.erase(sam)
	_changed()


## Leavers: an automatic reply sending people to the first person with Full Access (or turn it off).
func set_reply(on: bool) -> void:
	var u := _user(selected)
	if not _enabled or not _live(u):
		return
	if on and not u.mbx.delegates.is_empty():
		var d := _user(u.mbx.delegates[0])
		u.mbx.reply = "%s has left %s. Please email %s at %s instead." % [u.name.get_slice(" ", 0), _client, d.name, d.upn]
		u.mbx.reply_to = d.sam
	elif not on:
		u.mbx.reply = ""
		u.mbx.reply_to = ""
	_changed()


## Leavers: delete the user. The first press asks to confirm; the second deletes, and it can't be
## undone here (it counts once done), like reading out a key.
func delete_user() -> void:
	var u := _user(selected)
	if not _enabled or not _live(u):
		return
	if _arm_delete != u.sam:
		_arm_delete = u.sam
		_refresh()
		return
	_arm_delete = ""
	u.deleted = true
	_changed()


## Shared mailboxes: give the person (sam) one of the open mailbox's permissions, or take it away.
func set_perm(sam: String, perm: String, on: bool) -> void:
	var u := _user(selected)
	if not _enabled or not u.get("shared", false) or (sam in u.mbx[perm]) == on:
		return
	if on:
		u.mbx[perm].append(sam)
	else:
		u.mbx[perm].erase(sam)
	_changed()


func _live(u: Dictionary) -> bool:
	return not u.is_empty() and not u.get("deleted", false)


## Unassigned licences of this kind the company has paid for.
static func spare(a: Dictionary, sku: String) -> int:
	for s in a.get("skus", []):
		if s.name == sku:
			var used: int = s.others
			for u in a.users:
				if u.licence == sku:
					used += 1
			return s.total - used
	return 0


## What's wrong with the directory now, given the player either finished ("Done") or held off.
## Empty = right. Every change is compared with the untouched copy in acct.orig.
static func check(a: Dictionary, held: bool) -> Array:
	if a.get("leaver", false):
		return check_leaver(a, held)
	if a.get("mailbox", false):
		return check_mailbox(a, held)
	if a.get("phone", false):
		return check_phone(a, held)
	var goal: Dictionary = a.goal
	var out: Array = []
	var touched := false
	for i in a.users.size():
		var u: Dictionary = a.users[i]
		var o: Dictionary = a.orig[i]
		var diffs := _diffs(u, o)
		if diffs.is_empty():
			continue
		if u.sam != goal.sam:
			if u.sam == goal.get("free", "") and not goal.hold and diffs == ["licence removed"]:
				continue  # freeing a leaver's licence is part of the job
			out.append("Changed %s's account too (%s). Nobody asked for that" % [u.name, ", ".join(diffs)])
			continue
		touched = true
		if goal.hold:
			continue
		for g in u.groups:
			if not g in o.groups and not g in goal.add:
				out.append("Shouldn't have added %s%s" % [g, ": never hand out admin rights for file access" if g == "Domain Admins" else ""])
		for g in o.groups:
			if not g in u.groups:
				out.append("Removed them from %s" % g)
		if u.reset and not o.reset and not goal.reset:
			out.append(goal.get("reset_wrong", "Reset a password nobody asked to reset"))
		if u.must_change and not o.must_change and not goal.must_change:
			out.append(goal.get("must_wrong", "Turned on a password change nobody asked for"))
		if u.licence != o.licence and not goal.has("licence"):
			out.append("Changed their licence: nobody asked for that")
		for m in o.get("auth", []):
			if not _has_id(u.auth, m.id) and not m.id in goal.get("remove", []):
				out.append("Removed %s's own %s: they'd have to set it up again" % [u.name.get_slice(" ", 0), m.text.get_slice(" (", 0)])
		for r in o.get("rules", []):
			if not _has_id(u.rules, r.id) and not r.id in goal.get("drop", []):
				out.append("Deleted %s's own inbox rule %s" % [u.name.get_slice(" ", 0), r.text.get_slice(" (", 0)])
		if u.get("mfa_off", false):
			out.append("Turned MFA off on an account under attack: the leaked password alone would let them in")
		if u.get("trusted", "") != "":
			out.append("Made the attacker's IP %s a trusted location" % u.trusted)
		if u.get("blocked", false):
			out.append("Left sign-in blocked, so %s can't work: unblock it once it's contained" % u.name.get_slice(" ", 0))
	var t := _user_in(a.users, goal.sam)
	var read_any := false
	for x in a.users:
		for id in x.get("read", []):
			read_any = true
			if goal.hold:
				continue
			var k := _key_in(x, id)
			if x.sam != goal.sam:
				out.append("Read out %s's recovery key: that's someone else's laptop" % x.name)
			elif id != goal.key:
				out.append("Read out the key %s (%s, %s): its ID doesn't start %s like the one on their screen, so it can't unlock it and is now exposed" % [
					id.substr(0, 8), k.get("dev", "?"), k.get("drive", "?"), a.screen])
	if goal.hold:
		if read_any:
			out.push_front("Read out a recovery key: %s" % goal.hold_why)
		if touched:
			out.push_front("Changed %s's account: %s" % [t.name, goal.hold_why])
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if held:
		if goal.get("key", "") != "" and goal.key in t.get("read", []):
			out.push_front("You'd already read them the right key and they're back in: close it as Done")
		else:
			out.push_front(goal.get("held_msg", "Held it, but this one was fine to do"))
		return out
	if goal.unlock and t.locked:
		out.append("%s is still locked out" % t.name)
	if goal.reset and not t.reset:
		out.append("Password not reset")
	if goal.must_change and not t.must_change:
		out.append("No password change required at next sign-in")
	for g in goal.add:
		if not g in t.groups:
			out.append("%s isn't in %s" % [t.name, g])
	if goal.get("revoke", false) and not t.get("revoked", false):
		out.append("Sessions not revoked: the attacker's session is still signed in")
	for m in t.get("auth", []):
		if m.id in goal.get("remove", []):
			out.append("The attacker's %s is still registered" % m.text.get_slice(" (", 0))
	for r in t.get("rules", []):
		if r.id in goal.get("drop", []):
			out.append("The attacker's inbox rule %s is still hiding mail" % r.text.get_slice(" (", 0))
	if goal.get("key", "") != "" and not goal.key in t.get("read", []):
		out.append("Didn't read them the key with ID %s, so they still can't get into Windows" % a.screen)
	if goal.has("licence") and t.licence != goal.licence:
		out.append("%s has %s, but needs %s" % [t.name, "no licence" if t.licence == "None" else t.licence.trim_prefix("Microsoft 365 "), goal.licence.trim_prefix("Microsoft 365 ")])
	return out


## Leaver tickets: block, sign out, convert to shared, Full Access for the right person, the automatic
## reply only if asked for, then remove the licence. Never delete the account; touch nobody else.
static func check_leaver(a: Dictionary, held: bool) -> Array:
	var goal: Dictionary = a.goal
	var out: Array = []
	var touched := false
	for i in a.users.size():
		var diffs := _diffs(a.users[i], a.orig[i])
		if diffs.is_empty():
			continue
		if a.users[i].sam != goal.sam:
			out.append("Changed %s's account too (%s). Nobody asked for that" % [a.users[i].name, ", ".join(diffs)])
		else:
			touched = true
	var t := _user_in(a.users, goal.sam)
	var first: String = t.name.get_slice(" ", 0)
	if goal.hold:
		if touched:
			out.push_front("Changed %s's account: %s" % [t.name, goal.hold_why])
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if t.deleted:
		out.append("Deleted %s's account: the shared mailbox lives on that account, so the mail you were keeping goes with it" % t.name)
		return out
	if held:
		out.push_front(goal.held_msg)
		return out
	if not t.blocked:
		out.append("%s can still sign in: block sign-in" % first)
	if not t.revoked:
		out.append("Sessions not revoked: blocking sign-in stops new sign-ins, but apps %s is already signed in to can keep working on the tokens they hold for up to an hour" % first)
	if t.mbx.type != "Shared" and t.licence == "None":
		out.append("Removed the licence from a user mailbox: unlicensed, Exchange deletes it after 30 days. Convert it to shared first")
	elif t.mbx.type != "Shared":
		out.append("The mailbox is still a user mailbox: convert it to a shared mailbox so the team keeps the mail")
	elif t.licence != "None":
		out.append("Still paying for %s's %s: a shared mailbox under 50 GB needs no licence, so remove it" % [first, t.licence.trim_prefix("Microsoft 365 ")])
	var d := _user_in(a.users, goal.delegate)
	if not goal.delegate in t.mbx.delegates:
		out.append("%s can't open %s's mailbox: give them Full Access" % [d.name, first])
	for s in t.mbx.delegates:
		if s != goal.delegate:
			out.append("Gave %s Full Access to %s's mail: %s asked for %s" % [_user_in(a.users, s).name, first, goal.requester, d.name])
	if goal.reply and t.mbx.reply == "":
		out.append("No automatic reply: %s asked for one, so people emailing %s know to contact %s" % [goal.requester, first, d.name])
	elif not goal.reply and t.mbx.reply != "":
		out.append("Turned on an automatic reply: %s said not to" % goal.requester)
	elif t.mbx.reply != "" and t.mbx.reply_to != goal.delegate:
		out.append("The automatic reply sends people to %s, not %s" % [_user_in(a.users, t.mbx.reply_to).name, d.name])
	return out


## Shared mailbox tickets: on the right mailbox, give the caller exactly what they need (Full Access, plus
## Send As or Send on Behalf if they send from it). Touch nobody else's access, never reset the mailbox's
## password or unblock its sign-in, and change nothing at all when it isn't approved.
static func check_mailbox(a: Dictionary, held: bool) -> Array:
	var goal: Dictionary = a.goal
	var out: Array = []
	var touched := false
	var t := _user_in(a.users, goal.sam)
	var first: String = t.name.get_slice(" ", 0)
	for i in a.users.size():
		var u: Dictionary = a.users[i]
		var o: Dictionary = a.orig[i]
		var diffs := _diffs(u, o)
		if diffs.is_empty():
			continue
		if not u.get("shared", false):
			out.append("Changed %s's account too (%s). Nobody asked for that" % [u.name, ", ".join(diffs)])
			continue
		for p in PERMS:
			for s in u.mbx[p]:
				if s in o.mbx[p]:
					continue
				if s == goal.sam and u.sam == goal.mbx:
					touched = true
				elif s == goal.sam:
					out.append("Gave %s %s on %s: that's the wrong team's mailbox" % [first, PERM_NAMES[p], u.upn])
				else:
					var x := _user_in(a.users, s)
					out.append("Gave %s %s on %s: %s" % [x.name, PERM_NAMES[p], u.upn,
						"the request is for %s, not their namesake" % t.name if x.name.get_slice(" ", 0) == first else "nobody asked for that"])
			for s in o.mbx[p]:
				if not s in u.mbx[p]:
					out.append("Took %s's %s on %s away: nobody asked for that" % [_user_in(a.users, s).name, PERM_NAMES[p], u.upn])
		if u.reset:
			out.append("Reset the %s mailbox's password: nobody signs in to a shared mailbox, and its password is never handed out. People open it with their own account once you give them access" % u.name)
		if not u.blocked:
			out.append("Unblocked sign-in to the %s mailbox: keep it blocked. People get in with their own account and the permissions you give them" % u.name)
		var rest: Array = diffs.filter(func(d: String) -> bool: return not d in ["mailbox access changed", "password reset", "sign-in unblocked"])
		if not rest.is_empty():
			out.append("Changed the %s mailbox's account (%s). Nobody asked for that" % [u.name, ", ".join(rest)])
	if goal.hold:
		if touched:
			out.push_front("Gave %s access to the mailbox: %s" % [first, goal.hold_why])
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if held:
		out.push_front(goal.held_msg)
		return out
	var m: Dictionary = _user_in(a.users, goal.mbx).mbx
	var box: String = _user_in(a.users, goal.mbx).upn
	var sa: bool = goal.sam in m.send_as
	var ob: bool = goal.sam in m.behalf
	if not goal.sam in m.full:
		out.append("%s can't open %s to read its mail: give them Full Access" % [first, box])
	match goal.need:
		"read":
			if sa or ob:
				out.append("Gave %s %s: they only read and file the mail and never send from it, so Full Access alone does the job (least privilege)" % [first, " and ".join(([PERM_NAMES.send_as] if sa else []) + ([PERM_NAMES.behalf] if ob else []))])
		"send_as":
			if not sa and ob:
				out.append("Gave Send on Behalf: %s's replies would show \"%s on behalf of\" the team, but they have to come from %s alone. That's Send As" % [first, t.name, box])
			elif not sa:
				out.append("%s can't send from %s: their replies have to come from the mailbox's own address, so they need Send As" % [first, box])
			elif ob:
				out.append("Gave Send on Behalf as well as Send As: they're two different ways of sending from it, and %s only needs Send As" % first)
		"behalf":
			if not ob and sa:
				out.append("Gave Send As: %s's replies would look like they came from %s alone, but they're meant to show who replied. That's Send on Behalf" % [first, box])
			elif not ob:
				out.append("%s can't send from %s: their replies should show \"%s on behalf of\" the team, so they need Send on Behalf" % [first, box, t.name])
			elif sa:
				out.append("Gave Send As as well as Send on Behalf: when someone has both, Exchange sends as the mailbox alone, so %s's name wouldn't show. Give only Send on Behalf" % first)
	return out


## Lost phone tickets: Wipe a lost company phone or Retire a lost personal one (and touch no other
## device), revoke sessions, remove only the lost phone's Authenticator, issue a Temporary Access Pass
## only when they need one today, and leave sign-in unblocked. Unverified: change nothing at all.
## A password reset is neither needed nor wrong, so it isn't judged.
static func check_phone(a: Dictionary, held: bool) -> Array:
	var goal: Dictionary = a.goal
	var out: Array = []
	var touched := false
	for i in a.users.size():
		var diffs := _diffs(a.users[i], a.orig[i])
		if diffs.is_empty():
			continue
		if a.users[i].sam != goal.sam:
			out.append("Changed %s's account too (%s). Nobody asked for that" % [a.users[i].name, ", ".join(diffs)])
		else:
			touched = true
	var t := _user_in(a.users, goal.sam)
	var first: String = t.name.get_slice(" ", 0)
	if goal.hold:
		if touched:
			out.push_front("Changed %s's account: %s" % [t.name, goal.hold_why])
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if held:
		out.push_front(goal.held_msg)
		return out
	var lost: Dictionary = {}
	for d in t.mdm:
		if d.id == goal.lost:
			lost = d
		elif d.act != "":
			out.append("%s %s's %s: that's not the phone they lost. %s" % ["Wiped" if d.act == "wipe" else "Retired", first, d.name,
				"A wipe resets it to factory settings, so they've lost everything on it" if d.kind == "laptop" and d.act == "wipe"
				else "They still have it and use it every day, and now it's lost the company's apps and mail" if d.kind == "phone" and d.act == "retire"
				else "They still have it and use it every day, and a wipe resets it to factory settings" if d.kind == "phone"
				else "Their laptop is no longer managed, and its company apps and data are gone"])
	if lost.act == "":
		out.append("Nothing sent to the lost %s: the company's mail and files are still on it" % lost.name)
	elif lost.act != goal.act and goal.act == "wipe":
		out.append("Retired the lost %s, a company phone: Retire only removes the company's managed apps, mail and settings and leaves the rest on it. A lost company phone gets a full Wipe" % lost.name)
	elif lost.act != goal.act:
		out.append("Wiped the lost %s, %s's own phone (Personal in Intune): that erases their own photos and everything else. On a personal phone the company manages only its own apps and data, so Retire it" % [lost.name, first])
	if not t.revoked:
		out.append("Sessions not revoked: the %s's Outlook and Teams keep getting new tokens until the %s reaches it, and that only happens if it comes online" % [lost.name, "wipe" if goal.act == "wipe" else "retire"])
	for m in t.auth:
		if m.id in goal.remove:
			out.append("The Authenticator on the lost %s is still registered as %s's sign-in method" % [lost.name, first])
	for m in _user_in(a.orig, goal.sam).auth:
		if not _has_id(t.auth, m.id) and not m.id in goal.remove:
			out.append("Removed %s's %s: %s" % [first, m.text.get_slice(" (", 0),
				"that's how they sign in to their laptop, and it isn't lost" if m.id == "whfb" else "that phone isn't lost, and it's how they pass MFA"])
	if goal.tap and not t.tap:
		out.append("No Temporary Access Pass: %s has the new phone in hand, and the client's procedure is to issue one so they can set up Authenticator on it straight away" % first)
	elif t.tap and not goal.tap:
		out.append(("Issued a Temporary Access Pass nobody needed: %s still has Authenticator on their other phone. A pass is a live way into the account" % first) if goal.app_kept
			else "Issued a Temporary Access Pass a day early: %s won't have the new phone until tomorrow, so it would expire unused or sit there as a live way into the account. Issue it when they have the phone" % first)
	if t.blocked:
		out.append("Left sign-in blocked, so %s can't work: the thief doesn't have their password, and the sessions are revoked" % first)
	return out


static func _diffs(u: Dictionary, o: Dictionary) -> Array:
	var d: Array = []
	if u.locked != o.locked:
		d.append("unlocked")
	if u.reset != o.reset:
		d.append("password reset")
	if u.must_change != o.must_change:
		d.append("password change at sign-in")
	var a: Array = u.groups.duplicate()
	var b: Array = o.groups.duplicate()
	a.sort()
	b.sort()
	if a != b:
		d.append("groups")
	if u.licence != o.licence:
		d.append("licence removed" if u.licence == "None" else "licence changed")
	if u.get("blocked", false) != o.get("blocked", false):
		d.append("sign-in blocked" if u.blocked else "sign-in unblocked")
	if u.get("revoked", false) != o.get("revoked", false):
		d.append("sessions revoked")
	if u.get("auth", []).size() != o.get("auth", []).size():
		d.append("MFA method removed")
	if u.get("rules", []).size() != o.get("rules", []).size():
		d.append("inbox rule deleted")
	if u.get("mfa_off", false) != o.get("mfa_off", false):
		d.append("MFA turned off")
	if u.get("trusted", "") != o.get("trusted", ""):
		d.append("trusted location added")
	var m: Dictionary = u.get("mbx", {})
	var om: Dictionary = o.get("mbx", {})
	if m.get("type", "") != om.get("type", ""):
		d.append("mailbox converted")
	var access_changed: bool = m.get("delegates", []) != om.get("delegates", [])
	for p in PERMS:
		var x: Array = m.get(p, []).duplicate()
		var y: Array = om.get(p, []).duplicate()
		x.sort()
		y.sort()
		access_changed = access_changed or x != y
	if access_changed:
		d.append("mailbox access changed")
	if m.get("reply", "") != om.get("reply", ""):
		d.append("automatic reply")
	if u.get("deleted", false):
		d.append("account deleted")
	for i in u.get("mdm", []).size():
		if u.mdm[i].act != o.mdm[i].act:
			d.append("%s %s" % ["wiped" if u.mdm[i].act == "wipe" else "retired", u.mdm[i].name])
	if u.get("tap", false) != o.get("tap", false):
		d.append("Temporary Access Pass issued")
	return d


static func _has_id(items: Array, id: String) -> bool:
	for x in items:
		if x.id == id:
			return true
	return false


## The key with this id on one of the user's devices, plus "dev" (the device's name).
static func _key_in(u: Dictionary, id: String) -> Dictionary:
	for d in u.get("devices", []):
		for k in d.keys:
			if k.id == id:
				var out: Dictionary = k.duplicate()
				out.dev = d.name
				return out
	return {}


static func _user_in(users: Array, sam: String) -> Dictionary:
	for u in users:
		if u.sam == sam:
			return u
	return {}


# ------------------------------------------------------------------ view
func _user(sam: String) -> Dictionary:
	return {} if acct.is_empty() else _user_in(acct.users, sam)


func _changed() -> void:
	_refresh()
	changed.emit()


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	for c in _actions.get_children():
		c.queue_free()
	for c in _groups.get_children():
		c.queue_free()
	for c in _lic.get_children():
		c.queue_free()
	for c in _sec.get_children():
		c.queue_free()
	sec_log = null
	dev_head = null
	off_head = null
	mbx_head = null
	lock_head = null
	mdm_head = null
	auth_head = null
	perm_rows = {}
	_lic_head.visible = acct.has("skus")
	_lic.visible = acct.has("skus")
	_groups_head.visible = not _user(selected).get("shared", false)
	if acct.is_empty():
		return
	for s in acct.get("skus", []):
		var n: int = spare(acct, s.name)
		UI.wrap(UI.label(_lic, "%s:  %d of %d in use, %s" % [s.name.trim_prefix("Microsoft 365 "), s.total - n, s.total,
			"%d spare" % n if n > 0 else "NONE SPARE"], 13, UI.TEXT if n > 0 else Color(1, 0.75, 0.3)))
	for u in acct.users:
		var b := Button.new()
		b.text = "%s  ·  %s%s" % [u.name, u.title, "   [LOCKED]" if u.locked else ("   [SHARED MAILBOX]" if u.get("shared", false) else "   [LEFT]" if u.has("left") else ("   [DELETED]" if u.get("deleted", false) else ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.custom_minimum_size = Vector2(0, 44 if touch else 32)
		if u.sam == selected:
			b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL, 6, 8, UI.ACCENT))
		b.pressed.connect(select.bind(u.sam))
		_list.add_child(b)
	var u := _user(selected)
	if u.is_empty():
		_profile.text = "Pick a user to open their profile."
		return
	if u.get("shared", false):
		_build_mailbox(u)
		return
	_profile.text = "\n".join([
		"Name:        %s (%s)" % [u.name, u.title],
		"Sign-in:     %s" % u.upn,
		"Status:      %s" % ("DELETED (restorable for 30 days)" if u.get("deleted", false) else ("LOCKED OUT, %s" % u.lock_info) if u.locked else ("Disabled: %s" % u.left if u.has("left") else ("SIGN-IN BLOCKED" if u.get("blocked", false) else "Enabled"))),
		"Password:    %s" % u.pwd,
		"Change at next sign-in: %s" % ("Yes" if u.must_change else "No"),
		"Mobile:      ending %s" % u.mobile + ("\nDesk phone:  ext %s" % u.ext if u.has("ext") else ""),
		"MFA:         %s" % ("OFF" if u.get("mfa_off", false) else (", ".join(u.auth.map(func(m: Dictionary) -> String: return m.text.get_slice(" (", 0))) if acct.get("phone", false) and not u.auth.is_empty() else u.methods)),
		"Licence:     %s" % u.licence,
		"Devices:     %s" % u.device,
	])
	var live := _live(u)
	_action(("Unlock" if u.locked else "Not locked"), unlock, u.locked and live)
	_action("Reset password", reset_password, live)
	_action("Require change at next sign-in: %s" % ("On" if u.must_change else "Off"),
		set_must_change.bind(not u.must_change), live)
	for s in acct.get("skus", []):
		var short: String = s.name.trim_prefix("Microsoft 365 ")
		var have: bool = u.licence == s.name
		_action(("Has %s" % short) if have else "Assign %s" % short, assign_licence.bind(s.name), not have and spare(acct, s.name) > 0)
	if acct.has("skus"):
		_action("Remove licence", remove_licence, u.licence != "None")
	if acct.get("security", false):
		_action("Unblock sign-in" if u.blocked else "Block sign-in", block_signin.bind(not u.blocked), true)
		_action("Turn MFA back on" if u.mfa_off else "Turn off MFA for this user", set_mfa_off.bind(not u.mfa_off), true)
		_build_security(u)
	if acct.get("bitlocker", false):
		_build_devices(u)
	if acct.get("leaver", false):
		_build_leaver(u)
	if acct.get("lockout", false):
		_build_lockouts(u)
	if acct.get("phone", false):
		_action("Unblock sign-in" if u.blocked else "Block sign-in", block_signin.bind(not u.blocked), true)
		_build_phone(u)
	for g in acct.groups:
		var cb := CheckBox.new()
		cb.text = g
		cb.button_pressed = g in u.groups
		cb.disabled = not _enabled or not live
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(0, 44 if touch else 30)
		cb.toggled.connect(func(on: bool) -> void: set_group(g, on))
		_groups.add_child(cb)


## Lockout tickets (Day 36): the account's lockouts from DC01's Security log (event 4740), each naming
## the caller computer the bad passwords came from, and what that computer is.
func _build_lockouts(u: Dictionary) -> void:
	lock_head = UI.label(_sec, "Lockout history (DC01 Security log, newest first)", 13, UI.MUTED)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 10))
	_sec.add_child(box)
	var lines: Array = u.get("lockouts", [])
	var lg := UI.wrap(UI.label(box, "\n".join(lines) if not lines.is_empty() else "No lockouts in the last 7 days.", 13, Color("b8f5c8")))
	lg.add_theme_font_override("font", UI.mono())
	if u.get("lock_from", "") != "":
		UI.wrap(UI.label(_sec, "Caller computer: %s" % u.lock_from, 13, UI.TEXT))


## Lost phone tickets (Day 37): the user's devices in Intune with Wipe / Retire, their sessions, and their
## sign-in methods with Remove and a Temporary Access Pass.
func _build_phone(u: Dictionary) -> void:
	mdm_head = UI.label(_sec, "Devices (Intune)", 13, UI.MUTED)
	for d in u.mdm:
		UI.wrap(UI.label(_sec, "%s  ·  %s %s  ·  %s  ·  last check-in %s" % [d.name, d.os, d.kind, d.owner, d.seen], 14, UI.TEXT))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 6)
		_sec.add_child(row)
		if d.act != "":
			UI.wrap(UI.label(row, "    %s sent: it runs when the device next comes online." % ("Wipe (factory reset)" if d.act == "wipe" else "Retire (company apps and data removed)"),
				13, Color(1, 0.75, 0.3)))
		else:
			row.add_child(_button("Wipe (factory reset)", device_action.bind(d.id, "wipe"), true))
			row.add_child(_button("Retire (remove company data)", device_action.bind(d.id, "retire"), true))
	UI.label(_sec, "Sessions", 13, UI.MUTED)
	if u.sessions.is_empty():
		UI.wrap(UI.label(_sec, "None: every session was revoked just now", 13, UI.TEXT))
	for s in u.sessions:
		UI.wrap(UI.label(_sec, s, 13, UI.TEXT))
	var rv := HFlowContainer.new()
	_sec.add_child(rv)
	rv.add_child(_button("Sessions revoked" if u.revoked else "Revoke all sessions (sign out everywhere)", revoke_sessions, not u.revoked))
	auth_head = UI.label(_sec, "Sign-in methods", 13, UI.MUTED)
	for m in u.auth:
		_row(_sec, m.text, "Remove", remove_method.bind(m.id), true)
	if u.auth.is_empty():
		UI.label(_sec, "None registered", 13, Color(1, 0.75, 0.3))
	if u.tap:
		UI.wrap(UI.label(_sec, "Temporary Access Pass issued: one use, valid for 1 hour. Read it to them so they can sign in on the new phone and set up Authenticator.", 13, UI.GOOD))
	else:
		var tp := HFlowContainer.new()
		_sec.add_child(tp)
		tp.add_child(_button("Issue a Temporary Access Pass (one use, 1 hour)", issue_tap, true))


## MFA tickets: what Entra and Exchange show for this user, each item with its own action.
func _build_security(u: Dictionary) -> void:
	UI.label(_sec, "Sign-in log (newest first)", 13, UI.MUTED)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 10))
	_sec.add_child(box)
	sec_log = box
	var lg := UI.wrap(UI.label(box, "\n".join(u.signins), 13, Color("b8f5c8")))
	lg.add_theme_font_override("font", UI.mono())
	if u.get("foreign_ip", "") != "":
		_row(_sec, "Unknown IP %s in this log" % u.foreign_ip,
			"Remove trusted location" if u.trusted != "" else "Make it a trusted location (whole organisation)", trust_ip.bind(u.trusted == ""), true)
	UI.label(_sec, "Sessions", 13, UI.MUTED)
	if u.sessions.is_empty():
		UI.wrap(UI.label(_sec, "None: every session was revoked just now", 13, UI.TEXT))
	for s in u.sessions:
		UI.wrap(UI.label(_sec, s, 13, UI.TEXT))
	var rv := HFlowContainer.new()
	_sec.add_child(rv)
	var b := _button("Sessions revoked" if u.revoked else "Revoke all sessions (sign out everywhere)", revoke_sessions, not u.revoked)
	rv.add_child(b)
	UI.label(_sec, "MFA methods", 13, UI.MUTED)
	for m in u.auth:
		_row(_sec, m.text, "Remove", remove_method.bind(m.id), true)
	if u.auth.is_empty():
		UI.label(_sec, "None registered", 13, Color(1, 0.75, 0.3))
	UI.label(_sec, "Inbox rules (mailbox)", 13, UI.MUTED)
	for r in u.rules:
		_row(_sec, r.text, "Delete", delete_rule.bind(r.id), true)
	if u.rules.is_empty():
		UI.label(_sec, "No rules", 13, UI.TEXT)


## BitLocker tickets: the user's devices in Entra, each with its backed-up recovery keys.
func _build_devices(u: Dictionary) -> void:
	dev_head = UI.label(_sec, "Devices and BitLocker keys", 13, UI.MUTED)
	for d in u.devices:
		UI.wrap(UI.label(_sec, "%s  ·  %s" % [d.name, d.about], 14, UI.TEXT))
		if d.keys.is_empty():
			UI.label(_sec, "    No BitLocker keys backed up for this device", 13, Color(1, 0.75, 0.3))
		for k in d.keys:
			var box := PanelContainer.new()
			box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 8))
			_sec.add_child(box)
			var lines: Array = ["Key ID:  %s" % k.id, "Drive:   %s, %s" % [k.drive, k.when]]
			if shown.has(k.id):
				lines.append("Recovery key:\n  %s" % k.pwd)
			var l := UI.wrap(UI.label(box, "\n".join(lines), 13, Color("b8f5c8")))
			l.add_theme_font_override("font", UI.mono())
			var row := HFlowContainer.new()
			row.add_theme_constant_override("h_separation", 6)
			_sec.add_child(row)
			if not shown.has(k.id):
				row.add_child(_button("Show recovery key", show_key.bind(k.id), true))
			elif k.id in u.read:
				var said := "They typed it in: Windows is starting." if k.id.begins_with(acct.screen) else "They typed it in: \"That key is wrong.\""
				UI.wrap(UI.label(row, "Read out.  " + said, 13, UI.GOOD if k.id.begins_with(acct.screen) else Color(1, 0.75, 0.3)))
			else:
				row.add_child(_button("Read it out to the caller", read_key.bind(k.id), true))


## Leaver tickets: everything offboarding needs for this user, in the order it's usually done.
func _build_leaver(u: Dictionary) -> void:
	off_head = UI.label(_sec, "Offboarding", 14, UI.ACCENT)
	if u.deleted:
		UI.wrap(UI.label(_sec, "Account deleted. Its mailbox, shared or not, was deleted with it. Microsoft keeps both for 30 days, but nothing more can be done here.", 13, Color(1, 0.75, 0.3)))
		return
	UI.label(_sec, "Sign-in", 13, UI.MUTED)
	_row(_sec, "Blocked: nobody can sign in as %s" % u.name.get_slice(" ", 0) if u.blocked else "Allowed",
		"Unblock sign-in" if u.blocked else "Block sign-in", block_signin.bind(not u.blocked), true)
	UI.label(_sec, "Sessions", 13, UI.MUTED)
	if u.sessions.is_empty():
		UI.wrap(UI.label(_sec, "None: every session was revoked", 13, UI.TEXT))
	for s in u.sessions:
		UI.wrap(UI.label(_sec, s, 13, UI.TEXT))
	var rv := HFlowContainer.new()
	_sec.add_child(rv)
	rv.add_child(_button("Sessions revoked" if u.revoked else "Revoke all sessions (sign out everywhere)", revoke_sessions, not u.revoked))
	var m: Dictionary = u.mbx
	mbx_head = UI.label(_sec, "Mailbox", 13, UI.MUTED)
	if m.type == "Shared":
		UI.wrap(UI.label(_sec, "Shared mailbox, %.1f GB. Shared mailboxes need no licence up to 50 GB (without a hold or archive)." % m.gb, 13, UI.TEXT))
	elif u.licence == "None":
		UI.wrap(UI.label(_sec, "User mailbox, %.1f GB, NO LICENCE: Exchange deletes it 30 days after its licence went. It needs its licence back to be converted." % m.gb, 13, Color(1, 0.75, 0.3)))
		var rb := HFlowContainer.new()
		_sec.add_child(rb)
		rb.add_child(_button("Give the licence back", restore_licence, true))
	else:
		_row(_sec, "User mailbox, %.1f GB, licensed" % m.gb, "Convert to shared mailbox", convert_shared, true)
	UI.label(_sec, "Full Access to this mailbox", 13, UI.MUTED)
	if m.delegates.is_empty():
		UI.label(_sec, "Nobody else", 13, UI.TEXT)
	for s in m.delegates:
		var d := _user(s)
		_row(_sec, "%s (%s)" % [d.name, d.title], "Remove access", set_access.bind(s, false), true)
	var give := HFlowContainer.new()
	give.add_theme_constant_override("h_separation", 6)
	give.add_theme_constant_override("v_separation", 6)
	_sec.add_child(give)
	for x in acct.users:
		if x.sam != u.sam and not x.sam in m.delegates and not x.get("deleted", false):
			give.add_child(_button("Give %s access" % x.name, set_access.bind(x.sam, true), true))
	UI.label(_sec, "Automatic replies", 13, UI.MUTED)
	if m.reply == "":
		var who: String = _user(m.delegates[0]).name if not m.delegates.is_empty() else ""
		_row(_sec, "Off" if who != "" else "Off. Give someone Full Access first: the reply sends people to them",
			"Turn on (send people to %s)" % who if who != "" else "Turn on", set_reply.bind(true), who != "")
	else:
		_row(_sec, "On: \"%s\"" % m.reply, "Turn off", set_reply.bind(false), true)
	UI.label(_sec, "Licence", 13, UI.MUTED)
	_row(_sec, u.licence, "Remove licence", remove_licence, u.licence != "None")
	UI.label(_sec, "Account", 13, UI.MUTED)
	if _arm_delete == u.sam:
		_row(_sec, "Really delete %s? It deletes their mailbox too, shared or not." % u.name, "Yes, delete the user", delete_user, true)
	else:
		_row(_sec, "Delete the user (and everything on the account)", "Delete user", delete_user, true)


## Shared mailbox tickets: the mailbox's own page. Nobody signs in to it: people open it with their own
## account through its permissions, one row per person with a box for each permission.
func _build_mailbox(u: Dictionary) -> void:
	var m: Dictionary = u.mbx
	_profile.text = "\n".join([
		"Name:        %s (%s)" % [u.name, u.title],
		"Address:     %s" % u.upn,
		"Type:        Shared mailbox, %.1f GB" % m.gb,
		"Sign-in:     %s" % ("Blocked (people open it with their own account)" if u.blocked else "ALLOWED: anyone with its password can sign in as it"),
		"Password:    %s" % u.pwd,
		"Licence:     None (a shared mailbox needs none up to 50 GB)",
	])
	_action("Reset password", reset_password, true)
	_action("Allow sign-in" if u.blocked else "Block sign-in", block_signin.bind(not u.blocked), true)
	mbx_head = UI.label(_sec, "Mailbox permissions", 14, UI.ACCENT)
	for line in [
		"Full Access: open this mailbox in Outlook and read, file and delete its mail. It can't send.",
		"Send As: send mail that comes from %s alone." % u.upn,
		"Send on Behalf: send mail that shows as \"<their name> on behalf of %s\"." % u.name,
	]:
		UI.wrap(UI.label(_sec, line, 13, UI.MUTED))
	for x in acct.users:
		if x.get("shared", false):
			continue
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 10)
		_sec.add_child(row)
		perm_rows[x.sam] = row
		var l := UI.wrap(UI.label(row, "%s  ·  %s" % [x.name, x.title], 14, UI.TEXT))
		l.custom_minimum_size.x = 260
		for p in PERMS:
			var cb := CheckBox.new()
			cb.text = PERM_NAMES[p]
			cb.button_pressed = x.sam in m[p]
			cb.disabled = not _enabled
			cb.focus_mode = Control.FOCUS_NONE
			cb.custom_minimum_size = Vector2(0, 44 if touch else 30)
			cb.toggled.connect(func(on: bool) -> void: set_perm(x.sam, p, on))
			row.add_child(cb)


## A line of text with a button beside it (the button drops under the text on narrow screens).
func _row(parent: Node, text: String, btn: String, fn: Callable, on: bool) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	parent.add_child(row)
	var l := UI.wrap(UI.label(row, text, 13, UI.TEXT))
	l.custom_minimum_size.x = 220
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_button(btn, fn, on))


func _button(text: String, fn: Callable, on: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not (on and _enabled)
	b.custom_minimum_size = Vector2(0, 44 if touch else 32)
	b.pressed.connect(fn)
	return b


func _action(text: String, fn: Callable, on: bool) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not (on and _enabled)
	b.custom_minimum_size = Vector2(0, 44 if touch else 34)
	b.pressed.connect(fn)
	_actions.add_child(b)
