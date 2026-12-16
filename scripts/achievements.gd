extends RefCounted
## Achievements (Day 27): goals that last across shifts. Each one is a bit in career.ach (an int
## bitmask, so the server can OR old and new copies together and an older day build's save can't
## wipe them). career.kinds is a bitmask of the ticket kinds (Tickets.KINDS order) closed right,
## for "All-rounder". NEVER reorder LIST or KINDS: the bit positions are saved. Add new ones at the end.

const Tickets := preload("res://scripts/tickets.gd")
const Career := preload("res://scripts/career.gd")
const Kit := preload("res://scripts/kit.gd")

const BUSY := 10          # tickets right in one shift
const CLEAN_MIN := 8      # tickets in a "clean sheet" / "on your own" shift
const BIG := 3000         # $ in one shift
const CLOSE_CALL := 25    # reputation under this at 5pm
const QUICK := 0.75       # share of the SLA still to go
const CENTURY := 100
const REGULAR := 10
const PHONES := 5         # calls in one shift, every one answered

const LIST := [
	{"id": "first", "name": "First fix", "about": "Close your first ticket right."},
	{"id": "p1", "name": "Firefighter", "about": "Close a P1 (urgent) ticket right."},
	{"id": "quick", "name": "Quick draw", "about": "Close a ticket right with three quarters of its SLA still to go."},
	{"id": "proved", "name": "Proved it", "about": "Fix an internet outage and prove it from the caller's PC."},
	{"id": "round", "name": "Round trip", "about": "Finish a ticket that came back from hold."},
	{"id": "busy", "name": "Busy day", "about": "Close %d tickets right in one shift." % BUSY},
	{"id": "clean", "name": "Clean sheet", "about": "Work %d or more tickets in a shift, every one right, with no SLA breaches." % CLEAN_MIN},
	{"id": "solo", "name": "On your own", "about": "Work %d or more tickets in a shift without asking a senior." % CLEAN_MIN},
	{"id": "big", "name": "Big earner", "about": "Earn $3,000 in one shift."},
	{"id": "close", "name": "Close call", "about": "Make it to 5pm with your reputation under %d." % CLOSE_CALL},
	{"id": "all", "name": "All-rounder", "about": "Close every kind of ticket right at least once."},
	{"id": "century", "name": "Century", "about": "Work %d tickets over your career." % CENTURY},
	{"id": "promoted", "name": "Moving up", "about": "Win your first promotion."},
	{"id": "top", "name": "Top of the ladder", "about": "Reach %s." % Career.RANKS[-1].title},
	{"id": "regular", "name": "Regular", "about": "Work %d shifts." % REGULAR},
	{"id": "phones", "name": "On the phones", "about": "Answer every call in a shift, with at least %d calls." % PHONES},
	{"id": "kitted", "name": "Fully equipped", "about": "Buy every piece of kit and every course."},
]


static func bit(id: String) -> int:
	var i := _index(id)
	if i < 0:
		push_error("unknown achievement " + id)
		return 0
	return 1 << i


static func has(career: Dictionary, id: String) -> bool:
	return (int(career.get("ach", 0)) & bit(id)) != 0


static func count(career: Dictionary) -> int:
	var n := 0
	for i in LIST.size():
		n += int((int(career.get("ach", 0)) & (1 << i)) != 0)
	return n


static func kinds_done(career: Dictionary) -> int:
	var n := 0
	for i in Tickets.KINDS.size():
		n += int((int(career.get("kinds", 0)) & (1 << i)) != 0)
	return n


## Unlock the ids not yet earned. Returns the newly earned entries (for the banner).
static func _grant(career: Dictionary, ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if not has(career, id):
			career["ach"] = int(career.get("ach", 0)) | bit(id)
			out.append(LIST[_index(id)])
	return out


static func _index(id: String) -> int:
	for i in LIST.size():
		if LIST[i].id == id:
			return i
	return -1


## The career-wide ones: ticket count, shifts, rank (also run on login, for saves from before Day 27).
static func _career_ids(career: Dictionary) -> Array:
	var ids: Array = []
	if int(career.get("solved", 0)) >= CENTURY:
		ids.append("century")
	if int(career.get("shifts", 0)) >= REGULAR:
		ids.append("regular")
	if int(career.get("rank", 0)) >= 1:
		ids.append("promoted")
	if int(career.get("rank", 0)) >= Career.RANKS.size() - 1:
		ids.append("top")
	if kinds_done(career) >= Tickets.KINDS.size():
		ids.append("all")
	if Kit.count(int(career.get("kit", 0))) >= Kit.LIST.size():
		ids.append("kitted")
	return ids


static func on_login(career: Dictionary) -> Array:
	return _grant(career, _career_ids(career))


## A ticket was closed (every step done, or held). info: kind, ok, priority, left (share of the SLA
## still to go), follow (it came back from hold), verified (a network ticket's Verify step).
static func on_ticket(career: Dictionary, info: Dictionary) -> Array:
	if not info.ok:
		return _grant(career, _career_ids(career))
	var k: int = Tickets.KINDS.find(info.kind)
	if k >= 0:
		career["kinds"] = int(career.get("kinds", 0)) | (1 << k)
	var ids: Array = ["first"]
	if int(info.priority) == 1:
		ids.append("p1")
	if float(info.left) >= QUICK and not info.get("held", false):  # a quick hold isn't a quick fix
		ids.append("quick")
	if info.get("verified", false):
		ids.append("proved")
	if info.get("follow", false):
		ids.append("round")
	return _grant(career, ids + _career_ids(career))


## The shift is over (stats from desk.gd _end; career already updated with the shift and review).
static func on_shift(career: Dictionary, stats: Dictionary) -> Array:
	var ids: Array = []
	var worked := int(stats.solved)
	if int(stats.correct) >= BUSY:
		ids.append("busy")
	if worked >= CLEAN_MIN and int(stats.correct) == worked and int(stats.breaches) == 0:
		ids.append("clean")
	if worked >= CLEAN_MIN and int(stats.get("hints", 0)) == 0:
		ids.append("solo")
	if int(stats.cash) >= BIG:
		ids.append("big")
	if stats.get("at_five", false) and int(stats.rep) < CLOSE_CALL:
		ids.append("close")
	if int(stats.get("calls", 0)) >= PHONES and int(stats.get("missed", 0)) == 0:
		ids.append("phones")
	return _grant(career, ids + _career_ids(career))


## For the Achievements panel: one line per achievement, with progress on the counted ones.
static func lines(career: Dictionary) -> Array:
	var out: Array = []
	for e in LIST:
		var got := has(career, e.id)
		var prog := ""
		if not got:
			match e.id:
				"all": prog = "  (%d/%d kinds)" % [kinds_done(career), Tickets.KINDS.size()]
				"century": prog = "  (%d/%d)" % [mini(int(career.get("solved", 0)), CENTURY), CENTURY]
				"kitted": prog = "  (%d/%d)" % [Kit.count(int(career.get("kit", 0))), Kit.LIST.size()]
				"regular": prog = "  (%d/%d)" % [mini(int(career.get("shifts", 0)), REGULAR), REGULAR]
		out.append({"got": got, "text": "%s %s: %s%s" % ["★" if got else "☆", e.name, e.about, prog]})
	return out
