extends SceneTree
## Kit and training test (Day 39). Run: godot --headless -s tools/test_kit.gd (exit code 1 on failure)
## The money adds up, every ticket kind has exactly one course, and each thing bought does what the shop
## says on an ordinary shift, while today's shift stays on a standard desk.

var fails := 0


func _initialize() -> void:
	var Kit = load("res://scripts/kit.gd")
	var Tickets = load("res://scripts/tickets.gd")
	var UI = load("res://scripts/ui.gd")
	var Shop = load("res://scripts/shop.gd")
	for k in Tickets.KINDS + ["metoo"]:
		var n := 0
		for e in Kit.LIST:
			n += int(k in e.get("kinds", []))
		_is("courses for " + k, n, 1)
		_is("a name for " + k, UI.GUIDE_TOPICS.has(k), true)

	# Money: the career total never drops, and nothing is bought twice or on credit.
	var career := {"coins": 4000, "kit": 0}
	_is("too dear", Kit.buy(career, "manager"), false)
	_is("buy", Kit.buy(career, "monitor"), true)
	_is("twice", Kit.buy(career, "monitor"), false)
	_is("balance", Kit.balance(career), 2500)
	_is("buy the last of it", Kit.buy(career, "headset"), true)
	_is("nothing left", Kit.balance(career), 0)
	_is("career total", career.coins, 4000)
	_is("no more", Kit.any_affordable(career), false)
	_is("overspent (two copies joined)", Kit.balance({"coins": 100, "kit": 127}), 0)

	# The shop: one press asks, the second buys.
	var shop = Shop.new()
	root.add_child(shop)
	await process_frame
	var got: Array = []
	shop.bought.connect(func(id): got.append(id))
	career = {"coins": 2000, "kit": 0}
	shop.open(career)
	shop.press("monitor")
	_is("one press", [got, career.kit], [[], 0])
	shop.press("mail")  # changed their mind: that's a first press on another
	_is("other press", career.kit, 0)
	shop.press("mail")
	_is("second press", [got, Kit.has(career.kit, "mail")], [["mail"], true])
	shop.press("identity")
	shop.press("identity")
	_is("can't afford", got.size(), 1)

	var desk = load("res://scripts/desk.gd").new()
	root.add_child(desk)
	await process_frame
	var all: int = (1 << Kit.LIST.size()) - 1
	var plain := _shift(desk, 0, -1)
	var kitted := _shift(desk, all, -1)
	var daily := _shift(desk, all, 5)
	var daily_plain := _shift(desk, 0, 5)
	_is("rings", [plain.ring, kitted.ring, daily.ring], [12.0, 20.0, 12.0])
	_is("SLA gone on a missed call", [plain.vm_age, kitted.vm_age], [12.0, 20.0])
	_is("wrong call", [plain.wrong, kitted.wrong, daily.wrong], [8.0, 6.0, 8.0])
	_is("breach", [plain.breach, kitted.breach, daily.breach], [12.0, 9.0, 12.0])
	# A P1 at full speed, two hints asked: 300 x 1.5 = 450, half off, or a quarter off and 15% more.
	_is("pay", [plain.pay, kitted.pay], [230, 390])
	_is("board score", [plain.base, kitted.base, daily.base], [230, 340, daily_plain.base])
	_is("course pay on today's shift", daily.pay, 260)
	_is("the course must match the ticket", _shift(desk, 1 << Kit.find("mail"), -1).pay, 230)
	_is("linked pay", [plain.link, kitted.link, daily.link], [60, 70, 70])
	_is("linked score", [plain.link_base, kitted.link_base, daily.link_base], [60, 60, 60])

	# The second monitor: the ticket shares the screen with the tool.
	for owned in [0, 1 << Kit.find("monitor")]:
		desk.kit = owned
		desk.daily = -1
		for size in [Vector2i(1280, 720), Vector2i(853, 480), Vector2i(480, 854)]:
			root.size = size
			root.content_scale_size = size  # what main.gd _fit_ui_scale gives a phone
			desk.start(3)
			desk._relayout()
			desk.show_tab("accounts")
			var upright: bool = size.y > size.x
			_is("%s kit %d: ticket beside the tool" % [size, owned], desk._dscroll.visible, owned > 0 and not upright)
			_is("%s kit %d: notes above the tool" % [size, owned], desk._pin.visible, owned > 0 and upright)
			_is("%s kit %d: queue" % [size, owned], desk._queue_panel.visible, not upright and (owned == 0 or size.x >= 1200))
			_is("%s kit %d: tool" % [size, owned], desk._tool_scroll.visible, true)
			desk.show_tab("ticket")
			_is("%s kit %d: back on the ticket" % [size, owned], [desk._dscroll.visible, desk._pin.visible, desk._tool_scroll.visible, desk._queue_panel.visible],
				[true, false, false, not upright])
	print("kit: %d things, %d failure(s)" % [Kit.LIST.size(), fails])
	quit(1 if fails > 0 else 0)


## One of everything on a fresh shift with this kit: what it cost and paid.
func _shift(desk, kit: int, daily: int) -> Dictionary:
	var out := {}
	desk.kit = kit
	desk.daily = daily
	desk.first_kind = "lockout"
	desk.start(11)
	var t: Dictionary = desk.current
	t.priority = 1
	t.age = 0.0
	t.erase("steps")
	desk.ask_senior()
	desk.ask_senior()
	desk._resolve(true, 0)
	out.pay = desk.cash
	out.base = desk.base_cash
	for what in ["wrong", "breach"]:
		desk.rep = 100.0
		desk._queue(desk.gen.make("lockout"))
		var q: Dictionary = desk.queue[-1]
		q.id = 5000
		desk._show_ticket(q)
		if what == "wrong":
			desk._resolve(false, 0)
		else:
			desk._breach(q)
		out[what] = 100.0 - desk.rep
	var call: Dictionary = desk.gen.make("lockout")
	call.id = 5001
	desk.ring(call)
	out.ring = desk.ringing.left
	desk._miss_call()
	out.vm_age = call.age
	var p: Dictionary = desk.gen.make("network")
	p.id = 5002
	desk._queue(p)
	var m: Dictionary = desk.gen.me_too(p, p.id)
	m.id = 5003
	desk._queue(m)
	desk._show_ticket(m)
	desk._link(0)
	out.link = p.linked[0].pay
	out.link_base = p.linked[0].base
	return out


func _is(what: String, got: Variant, want: Variant) -> void:
	if str(got) != str(want):
		fails += 1
		print("FAIL %s: got %s, want %s" % [what, got, want])
