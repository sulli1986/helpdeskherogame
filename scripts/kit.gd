extends RefCounted
## Kit and training (Day 39): things to spend career pay on. career.kit is a bitmask of what's been
## bought (like achievements), so the server can OR copies together and an older day build can't
## wipe it. Nothing is taken off career.coins (the leaderboard ranks on it): what's left to spend is
## coins minus the prices of everything owned. So NEVER reorder LIST (the bit positions are saved)
## and don't raise a price; add new things at the end.
## desk.gd applies the effects. Today's shift is played on a standard desk so its board stays fair:
## there, only the second monitor and the courses' extra career pay still apply.

const RING_SECONDS := 20.0     # the headset: how long calls ring before voicemail (12 without it)
const COURSE_PAY := 0.15       # a course: this much more pay on its tickets
const REP_SHARE := 0.75        # the account manager: wrong calls and breaches cost this share of the reputation

const LIST := [
	{"id": "monitor", "name": "Second monitor", "price": 1500,
		"about": "Keep the ticket on screen while you work in any tool, so you can read the notes and the evidence without flipping tabs."},
	{"id": "headset", "name": "Wireless headset", "price": 2500,
		"about": "Pick up from anywhere in the office: calls ring for 20 seconds before they go to voicemail, not 12."},
	{"id": "identity", "name": "Identity course", "price": 4000,
		"kinds": ["lockout", "share", "mailbox", "licence", "leaver", "mfa", "bitlocker", "phone"]},
	{"id": "networks", "name": "Networks course", "price": 2500, "kinds": ["network", "metoo", "printer", "restore"]},
	{"id": "devices", "name": "Devices course", "price": 2500, "kinds": ["driver", "disk", "laptop"]},
	{"id": "mail", "name": "Mail course", "price": 2000, "kinds": ["phish", "missing"]},
	{"id": "manager", "name": "Account manager", "price": 8000,
		"about": "Someone to smooth things over with the client: wrong calls and SLA breaches cost you a quarter less reputation."},
]


static func find(id: String) -> int:
	for i in LIST.size():
		if LIST[i].id == id:
			return i
	push_error("unknown kit " + id)
	return -1


static func has(kit: int, id: String) -> bool:
	return (kit & (1 << find(id))) != 0


static func count(kit: int) -> int:
	var n := 0
	for i in LIST.size():
		n += int((kit & (1 << i)) != 0)
	return n


## What's left to spend: career pay minus the price of everything owned.
static func balance(career: Dictionary) -> int:
	var left := int(career.get("coins", 0))
	for i in LIST.size():
		if int(career.get("kit", 0)) & (1 << i):
			left -= int(LIST[i].price)
	return maxi(left, 0)


static func can_buy(career: Dictionary, id: String) -> bool:
	return not has(int(career.get("kit", 0)), id) and balance(career) >= int(LIST[find(id)].price)


## Anything left that the player can pay for now (the shift report's button lights up).
static func any_affordable(career: Dictionary) -> bool:
	return LIST.any(func(e: Dictionary) -> bool: return can_buy(career, e.id))


static func buy(career: Dictionary, id: String) -> bool:
	if not can_buy(career, id):
		return false
	career["kit"] = int(career.get("kit", 0)) | (1 << find(id))
	return true


## The course owned that covers this kind of ticket, or {}.
static func course(kit: int, kind: String) -> Dictionary:
	for i in LIST.size():
		if (kit & (1 << i)) and kind in LIST[i].get("kinds", []):
			return LIST[i]
	return {}
