extends RefCounted
## Career ladder (Day 21): ranks from Trainee to Service Delivery Manager. A rank needs enough
## tickets worked over the career AND a good shift at the end-of-shift promotion review. Each rank
## adds PAY_STEP to every ticket's pay. Ranks never go down. Persisted as career.rank (an index).

const RANKS := [
	{"title": "Trainee", "short": "Trainee", "tickets": 0},
	{"title": "Service Desk Analyst I", "short": "Analyst I", "tickets": 15},
	{"title": "Service Desk Analyst II", "short": "Analyst II", "tickets": 40},
	{"title": "Service Desk Engineer", "short": "Engineer", "tickets": 80},
	{"title": "Senior Engineer", "short": "Senior Eng.", "tickets": 140},
	{"title": "Team Lead", "short": "Team Lead", "tickets": 220},
	{"title": "Service Delivery Manager", "short": "Manager", "tickets": 350},
]
const PAY_STEP := 0.05          # +5% pay per rank above Trainee
const REVIEW_ACCURACY := 75     # the shift must be at least this % right...
const REVIEW_MAX_BREACHES := 2  # ...with no more SLA breaches than this...
const REVIEW_MIN_TICKETS := 5   # ...over at least this many tickets


static func clamp_rank(r: int) -> int:
	return clampi(r, 0, RANKS.size() - 1)


static func title(r: int) -> String:
	return RANKS[clamp_rank(r)].title


static func short(r: int) -> String:
	return RANKS[clamp_rank(r)].short


static func pay_mult(r: int) -> float:
	return 1.0 + PAY_STEP * clamp_rank(r)


static func bonus_text(r: int) -> String:
	return "+%d%% pay" % roundi(PAY_STEP * 100.0 * clamp_rank(r))


## Saves from before Day 21 have no rank: start them at the rank their tickets already cover.
static func from_tickets(solved: int) -> int:
	var r := 0
	for i in RANKS.size():
		if solved >= int(RANKS[i].tickets):
			r = i
	return r


## Title-screen line: where you are and what the next rank needs.
static func progress_line(r: int, solved: int) -> String:
	r = clamp_rank(r)
	var line := "Rank: %s%s" % [title(r), "  (%s)" % bonus_text(r) if r > 0 else ""]
	if r == RANKS.size() - 1:
		return line + "\nTop of the ladder."
	var nxt: Dictionary = RANKS[r + 1]
	if solved < int(nxt.tickets):
		return line + "\nNext: %s at %d tickets (%d so far)" % [nxt.title, nxt.tickets, solved]
	return line + "\nUp for %s: have a good shift (%d%%+ right, %d or fewer SLA breaches)" % [
		nxt.title, REVIEW_ACCURACY, REVIEW_MAX_BREACHES]


## The end-of-shift promotion review. `solved` is the career ticket count after this shift.
## Returns {"promoted": bool, "rank": new rank, "text": line for the shift report}.
static func review(r: int, solved: int, stats: Dictionary) -> Dictionary:
	r = clamp_rank(r)
	var out := {"promoted": false, "rank": r, "text": ""}
	if r == RANKS.size() - 1:
		out.text = "You're the %s: the top of the ladder." % title(r)
		return out
	var nxt: Dictionary = RANKS[r + 1]
	if solved < int(nxt.tickets):
		out.text = "Next promotion: %s at %d tickets worked (you're on %d)." % [nxt.title, nxt.tickets, solved]
		return out
	var worked := int(stats.get("solved", 0))
	var acc := 0 if worked == 0 else roundi(100.0 * int(stats.get("correct", 0)) / worked)
	var breaches := int(stats.get("breaches", 0))
	if worked >= REVIEW_MIN_TICKETS and acc >= REVIEW_ACCURACY and breaches <= REVIEW_MAX_BREACHES:
		out.promoted = true
		out.rank = r + 1
		out.text = "PROMOTED: %s!\nEvery ticket now pays about %d%% more." % [nxt.title, roundi(PAY_STEP * 100.0 * (r + 1))]
		return out
	out.text = "Up for %s, but the review wants a better shift: %d+ tickets, %d%%+ right and %d or fewer SLA breaches. This one: %d tickets, %d%% right, %d breach%s." % [
		nxt.title, REVIEW_MIN_TICKETS, REVIEW_ACCURACY, REVIEW_MAX_BREACHES, worked, acc, breaches,
		"" if breaches == 1 else "es"]
	return out
