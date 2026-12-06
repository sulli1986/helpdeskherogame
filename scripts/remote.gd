extends VBoxContainer
## Toolbox › Remote Control: connect to one of the client's PCs and work on a mock Windows desktop.
## Apps on the taskbar: Device Manager, Settings (System › About) and a browser on the device
## vendor's support page. Installs go straight into rc.installs; check() judges them when the
## ticket is closed on the Ticket tab with "Done" / "Hold".
## rc = {pcs: [pc], device: {name, vid, pid}, vendor, site, models: [{model, pid, archs: [String]}],
##       installs: [{pc, pkg}], goal: {hold, pc, model, arch, hold_why}}
## pc = {name, user, arch ("x64" / "ARM64"), cpu, has_device}
## pkg = "<model>|<arch>" from the vendor page, or "fixer" (the "driver updater" ad)
## Disk tickets (Day 28, rc.disk = true): the apps are Storage (Settings › System › Storage, with its
## Temporary files list) and File Explorer (OneDrive folders with Free up space). rc = {disk, pcs,
## disks: {pc name: disk}, acts: [{pc, what: "remove"/"free", ids: [String]}], goal: {pc, case, hold,
## target, dl_ok, rb_ok, hold_why, how}}. disk = {total, sys, apps, temp: [{id, name, gb, mine}],
## od: [{id, name, path, about, gb, pinned, freed}], local: [{name, path, about, gb}]}: see tickets.gd
## _make_disk(). Removing an item zeroes its gb, so the drive's free space is always live.

signal changed

const UI := preload("res://scripts/ui.gd")
const ARCH_LABEL := {"x64": "Windows 11/10, 64-bit (x64)", "ARM64": "Windows 11 on Arm (ARM64)", "x86": "Windows 10, 32-bit (x86)"}
const SYSTEM_TYPE := {"x64": "64-bit operating system, x64-based processor", "ARM64": "64-bit operating system, ARM-based processor"}
const DESKTOP := Color("12407a")
const Tickets := preload("res://scripts/tickets.gd")

var rc: Dictionary = {}
var connected := ""        # name of the PC we're remoted onto
var app := "devmgr"        # open window: devmgr, settings, browser
var props := false         # Device Manager: the scanner's Properties open
var last_msg := ""         # result of the last install, shown in the browser
var touch := false
var pkg_buttons := {}      # pkg -> its install Button on the vendor page (the demo scrolls to it)
var ticked := {}           # disk tickets: Storage's Temporary files items ticked for removal
var temp_head: Control     # disk tickets: the Temporary files list (the demo scrolls to it)
var od_rows := {}          # disk tickets: OneDrive folder id -> its row in File Explorer (the demo scrolls to it)
var _enabled := true
var _title: Label
var _foot: Label
var _body: VBoxContainer


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_title = UI.label(self, "", 14, UI.ACCENT)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	_foot = UI.wrap(UI.label(self, "", 13, UI.MUTED))


func open(r: Dictionary, client: String, enabled := true) -> void:
	if not is_same(r, rc):
		connected = ""
		app = "devmgr"
		props = false
		last_msg = ""
		ticked = {}
	rc = r
	_enabled = enabled
	_title.text = "Toolbox  ›  Remote Control  ·  %s" % client
	_foot.text = ("Removing files can't be undone, so check what's theirs first. Then close it on the Ticket tab: Done, or hold." if rc.has("disk")
		else "Every install counts, so pick the right package first time. Then close it on the Ticket tab: Done, or install nothing and hold.")
	_refresh()


func set_enabled(on: bool) -> void:
	_enabled = on
	_refresh()


# ------------------------------------------------------------------ actions (also used by the demo)
func connect_to(pc: String) -> void:
	if _enabled:
		connected = pc
		app = "storage" if rc.has("disk") else "devmgr"
		props = false
		last_msg = ""
		ticked = {}
		_refresh()


func disconnect_pc() -> void:
	connected = ""
	_refresh()


func open_app(a: String) -> void:
	app = a
	_refresh()


func show_props(on := true) -> void:
	props = on
	_refresh()


func install(pkg: String) -> void:
	if not _enabled or connected == "":
		return
	rc.installs.append({"pc": connected, "pkg": pkg})
	var pc := _pc(connected)
	if pkg == "fixer":
		last_msg = "The \"driver updater\" from the ad installed. It \"found 47 outdated drivers\", wants a paid licence to fix them, and added itself to startup. The scanner still has no driver."
	else:
		var p := pkg.split("|")
		if p[1] != pc.arch:
			last_msg = "Setup failed: this driver package is for %s. This PC is %s." % [ARCH_LABEL[p[1]], SYSTEM_TYPE[pc.arch]]
		elif not pc.has_device or _model_pid(p[0]) != rc.device.pid:
			last_msg = "Setup finished, but no matching device was found. Nothing on this PC uses the %s driver." % p[0]
		else:
			last_msg = "Driver installed. Device Manager now shows the %s under Imaging devices, working properly." % p[0]
	_refresh()
	changed.emit()


## Disk tickets: tick or untick an item in Storage's Temporary files list.
func tick(id: String, on := true) -> void:
	ticked[id] = on
	_refresh()


## Disk tickets: remove the ticked temporary items from the connected PC. Can't be undone.
func remove_files() -> void:
	if not _enabled or connected == "":
		return
	var ids: Array = []
	for it in _disk().temp:
		if ticked.get(it.id, false) and it.gb > 0.0:
			ids.append(it.id)
			it.gb = 0.0
	ticked = {}
	if ids.is_empty():
		return
	rc.acts.append({"pc": connected, "what": "remove", "ids": ids, "heard": _heard()})
	_refresh()
	changed.emit()


## Disk tickets: File Explorer's Free up space on a OneDrive folder: its files become online-only.
func free_up(id: String) -> void:
	if not _enabled or connected == "":
		return
	for o in _disk().od:
		if o.id == id and not o.freed:
			o.gb = minf(o.gb, Tickets.ONLINE_GB)
			o.freed = true
			o.pinned = false
			rc.acts.append({"pc": connected, "what": "free", "ids": [id]})
	_refresh()
	changed.emit()


## Disk tickets: which of "can I clear Downloads / the Recycle Bin?" the caller has answered so far
## (rc.chat is the ticket's Messages chat), kept on each removal so asking afterwards doesn't count.
func _heard() -> Dictionary:
	var out := {"downloads": false, "recycle": false}
	for a in rc.get("chat", {}).get("asks", []):  # by id: a missed call puts a "call back" question first (Day 29)
		if out.has(a.get("id", "")):
			out[a.id] = a.get("heard", false)
	return out


func _disk() -> Dictionary:
	return rc.disks.get(connected, {})


## Is the scanner on this PC working (the right driver for its model and processor installed)?
func working(pc_name: String) -> bool:
	var pc := _pc(pc_name)
	return not pc.is_empty() and pc.has_device and "%s|%s" % [rc.goal.model, pc.arch] in _pkgs_on(rc, pc_name)


## What's wrong, given the player finished ("Done") or held off. Empty = right.
static func check(r: Dictionary, held: bool) -> Array:
	if r.has("disk"):
		return check_disk(r, held)
	var goal: Dictionary = r.goal
	var out: Array = []
	var did_right := false
	var tried := false
	for ins in r.installs:
		var pkg: String = ins.pkg
		if pkg == "fixer":
			out.append("Installed the \"driver updater\" from an ad on the page. \"Driver updater\" tools are adware at best: only ever use the vendor's own driver")
			continue
		var p := pkg.split("|")
		if ins.pc != goal.pc:
			out.append("Installed a driver on %s, but the scanner is plugged into %s" % [ins.pc, goal.pc])
			continue
		tried = true
		if goal.hold:
			continue
		if p[0] != goal.model:
			out.append("Installed the %s driver, but the hardware ID (PID_%s) says it's a %s" % [p[0], r.device.pid, goal.model])
		elif p[1] != goal.arch:
			out.append("Installed the %s package on a PC that's %s" % [ARCH_LABEL[p[1]], SYSTEM_TYPE[goal.arch]])
		else:
			did_right = true
	if goal.hold:
		if tried:
			out.push_front("Tried to install a driver: %s" % goal.hold_why)
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if held:
		out.push_front("Held it, but there's a driver for this one")
		return out
	if not did_right:
		out.push_front("The scanner still has no working driver")
	return out


static func check_disk(r: Dictionary, held: bool) -> Array:
	var goal: Dictionary = r.goal
	var out: Array = []
	var user := ""
	for pc in r.pcs:
		if pc.name == goal.pc:
			user = pc.user
	var first := user.get_slice(" ", 0)
	var wrong_pcs: Array = []
	for a in r.acts:
		if a.pc != goal.pc:
			if not a.pc in wrong_pcs:
				wrong_pcs.append(a.pc)
				out.append("Cleaned up %s, but %s is on %s" % [a.pc, user, goal.pc])
			continue
		for id in a.ids:
			if id != "downloads" and id != "recycle":
				continue
			var what: String = "everything in %s's Downloads folder" % first if id == "downloads" else "%s's Recycle Bin" % first
			var ok: bool = goal.dl_ok if id == "downloads" else goal.rb_ok
			if not a.get("heard", {}).get(id, false):  # what they'd said when the files went, not later
				out.append("Deleted %s without asking. Those are their own files: ask on the Messages tab first" % what)
			elif not ok:
				out.append("Deleted %s after %s asked you not to" % [what, first])
	var free: float = Tickets.disk_free(r.disks[goal.pc])
	if goal.hold:
		if not held and free < goal.target:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	if held:
		out.push_front("Held it, but %s" % goal.how)
	elif free < goal.target:
		out.push_front("C: still only has %.1f GB free: the client's standard is at least %d GB" % [free, int(goal.target)])
	return out


static func _pkgs_on(r: Dictionary, pc_name: String) -> Array:
	var out: Array = []
	for ins in r.installs:
		if ins.pc == pc_name:
			out.append(ins.pkg)
	return out


# ------------------------------------------------------------------ view
func _pc(name: String) -> Dictionary:
	for pc in rc.get("pcs", []):
		if pc.name == name:
			return pc
	return {}


func _model_pid(model: String) -> String:
	for m in rc.models:
		if m.model == model:
			return m.pid
	return ""


func _refresh() -> void:
	pkg_buttons.clear()
	for c in _body.get_children():
		c.queue_free()
	if rc.is_empty():
		return
	if connected == "":
		UI.label(_body, "Computers (pick one to connect)", 13, UI.MUTED)
		for pc in rc.pcs:
			var b := _button(_body, "%s  ·  signed in: %s" % [pc.name, pc.user], connect_to.bind(pc.name), _enabled)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		return
	var pc := _pc(connected)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_body.add_child(head)
	var l := UI.wrap(UI.label(head, "Connected to %s  ·  %s" % [pc.name, pc.user], 14, UI.GOOD))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_button(head, "Disconnect", disconnect_pc, true)
	# The remote screen: an app window over the desktop, taskbar along the bottom.
	var screen := PanelContainer.new()
	screen.add_theme_stylebox_override("panel", UI.box(DESKTOP, 6, 8))
	_body.add_child(screen)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	screen.add_child(sv)
	var win := PanelContainer.new()
	win.add_theme_stylebox_override("panel", UI.box(Color("1c2233"), 4, 10))
	sv.add_child(win)
	var wv := VBoxContainer.new()
	wv.add_theme_constant_override("separation", 6)
	win.add_child(wv)
	var titles := {"devmgr": "Device Manager", "settings": "Settings  ›  System  ›  About", "browser": "Browser  ·  %s" % rc.get("site", ""),
		"storage": "Settings  ›  System  ›  Storage  ›  Temporary files", "explorer": "File Explorer  ·  Local Disk (C:)"}
	UI.label(wv, titles[app], 14, UI.TEXT)
	match app:
		"storage":
			_storage(wv)
		"explorer":
			_explorer(wv)
		"devmgr":
			_devmgr(wv, pc)
		"settings":
			_mono(wv, "\n".join([
				"Device name     %s" % pc.name,
				"Processor       %s" % pc.cpu,
				"Installed RAM   16.0 GB",
				"System type     %s" % SYSTEM_TYPE[pc.arch],
				"",
				"Edition         Windows 11 Pro",
				"Version         25H2",
			]))
		"browser":
			_browser(wv)
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 6)
	sv.add_child(bar)
	var apps: Array = [["storage", "Storage"], ["explorer", "File Explorer"]] if rc.has("disk") else [["devmgr", "Device Manager"], ["settings", "Settings"], ["browser", "Browser"]]
	for a in apps:
		var b := _button(bar, a[1], open_app.bind(a[0]), true)
		if a[0] == app:
			b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL, 6, 8, UI.ACCENT))


## Disk tickets: Storage: how full C: is, what's using it, and Windows' Temporary files list.
func _storage(parent: Control) -> void:
	var d := _disk()
	var free: float = Tickets.disk_free(d)
	var low: bool = free < rc.goal.target
	var temp := 0.0
	for it in d.temp:
		if not it.mine:
			temp += it.gb
	var od := 0.0
	for o in d.od:
		od += o.gb
	var lines: Array = ["Local Disk (C:)   %.1f GB used of %.0f GB   ·   %.1f GB free" % [d.total - free, d.total, free], ""]
	var rows: Array = [["System & reserved", d.sys], ["Installed apps", d.apps], ["Temporary files (Windows)", temp], ["OneDrive", od]]
	for it in d.temp:
		if it.mine:
			rows.append([it.name, it.gb])
	for f in d.local:
		rows.append(["Videos", f.gb])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	for row in rows:
		lines.append("  %-20s %6.1f GB" % [row[0], row[1]])
	var l := _mono(parent, "\n".join(lines))
	if low:
		UI.wrap(UI.label(parent, "C: is almost full. Windows may slow down, and apps can't save.", 13, Color("ffd27a")))
	var head := UI.label(parent, "Temporary files: tick what to remove", 14, UI.ACCENT)
	temp_head = head
	var sel := 0.0
	for it in d.temp:
		var on: bool = ticked.get(it.id, false)
		if on:
			sel += it.gb
		var t := "[%s]  %s   %.1f GB" % ["x" if on else " ", it.name, it.gb]
		if it.id == "downloads":
			t += "\n      Warning: these are the files in your personal Downloads folder."
		elif it.id == "recycle":
			t += "\n      Files you deleted. Once emptied, they can't be got back."
		var b := _button(parent, t, tick.bind(it.id, not on), _enabled and it.gb > 0.0)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button(parent, "Remove files  (%.1f GB selected)" % sel, remove_files, _enabled and sel > 0.0)
	l.add_theme_color_override("font_color", Color("ffb3b3") if low else Color("b8f5c8"))


## Disk tickets: File Explorer: the big folders on C:, with Free up space on OneDrive folders.
func _explorer(parent: Control) -> void:
	var d := _disk()
	od_rows.clear()
	UI.wrap(UI.label(parent, "Folders using the most space (size on disk)", 13, UI.MUTED))
	for o in d.od:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		parent.add_child(box)
		od_rows[o.id] = box
		var status: String = "Always keep on this device" if o.pinned else ("Available when online (online-only)" if o.freed else "Mixed: some files available on this device")
		_mono(box, "%s\n  %s\n  %.1f GB on this PC  ·  %s" % [o.path, o.about, o.gb, status])
		_button(box, "Free up space (keep the files in the cloud only)", free_up.bind(o.id), _enabled and not o.freed)
	var dl: Dictionary = {}
	var rb: Dictionary = {}
	for it in d.temp:
		if it.id == "downloads":
			dl = it
		elif it.id == "recycle":
			rb = it
	var sam: String = d.od[0].path.get_slice("\\", 2)
	var lines: Array = ["C:\\Users\\%s\\Downloads\n  their own downloaded files\n  %.1f GB" % [sam, dl.get("gb", 0.0)]]
	for f in d.local:
		lines.append("%s\n  %s\n  %.1f GB" % [f.path, f.about, f.gb])
	lines.append("Recycle Bin\n  files they deleted\n  %.1f GB" % rb.get("gb", 0.0))
	_mono(parent, "\n\n".join(lines))
	UI.wrap(UI.label(parent, "Downloads and the Recycle Bin are emptied from Storage's Temporary files list.", 13, UI.MUTED))


func _devmgr(parent: Control, pc: Dictionary) -> void:
	var ok := working(pc.name)
	var lines: Array = [pc.name, "  > Audio inputs and outputs", "  > Bluetooth", "  > Display adapters"]
	if pc.has_device and ok:
		lines.append("  v Imaging devices")
		lines.append("      %s %s" % [rc.vendor, rc.goal.model])
	lines.append_array(["  > Keyboards", "  > Network adapters"])
	if pc.has_device and not ok:
		lines.append("  v Other devices")
		lines.append("      (!) %s" % rc.device.name)
	lines.append_array(["  > Processors", "  > Universal Serial Bus controllers"])
	_mono(parent, "\n".join(lines))
	if not pc.has_device:
		UI.wrap(UI.label(parent, "No devices with problems on this PC.", 13, UI.MUTED))
		return
	var name: String = "%s %s" % [rc.vendor, rc.goal.model] if ok else rc.device.name
	_button(parent, "Hide properties" if props else "Properties: %s" % name, show_props.bind(not props), true)
	if props:
		var status := "This device is working properly." if ok else "The drivers for this device are not installed. (Code 28)"
		_mono(parent, "Device status:\n  %s\n\nDetails  ›  Hardware Ids:\n  USB\\VID_%s&PID_%s&REV_0100\n  USB\\VID_%s&PID_%s" % [
			status, rc.device.vid, rc.device.pid, rc.device.vid, rc.device.pid])


func _browser(parent: Control) -> void:
	# A "driver updater" ad, as found on real download pages
	var ad := PanelContainer.new()
	ad.add_theme_stylebox_override("panel", UI.box(Color("5a3a00"), 4, 8))
	parent.add_child(ad)
	var av := VBoxContainer.new()
	ad.add_child(av)
	UI.wrap(UI.label(av, "Ad  ·  Your PC has outdated drivers! Our free driver updater finds and fixes them all in one click.", 13, Color("ffd27a")))
	_button(av, "Download & install the free driver updater", install.bind("fixer"), _enabled)
	UI.label(parent, "%s scanner drivers" % rc.vendor, 16, UI.ACCENT)
	var id_lines: Array = ["Which model do I have? Device Manager  ›  Properties  ›", "Details  ›  Hardware Ids shows USB\\VID_%s&PID_...:" % rc.device.vid]
	for m in rc.models:
		id_lines.append("  PID_%s   %s" % [m.pid, m.model])
	_mono(parent, "\n".join(id_lines))
	for m in rc.models:
		UI.label(parent, m.model, 15, UI.TEXT)
		for a in ["x64", "ARM64", "x86"]:
			if a in m.archs:
				var pkg := "%s|%s" % [m.model, a]
				var b := _button(parent, "%s  ·  %s  ·  Download & install" % [m.model, ARCH_LABEL[a]], install.bind(pkg), _enabled)
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				pkg_buttons[pkg] = b
		if not "ARM64" in m.archs:
			UI.wrap(UI.label(parent, "No driver for Windows on Arm (ARM64) for this model.", 13, UI.MUTED))
	if last_msg != "":
		var res := PanelContainer.new()
		res.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 4, 8))
		parent.add_child(res)
		UI.wrap(UI.label(res, last_msg, 13, Color("b8f5c8")))


func _mono(parent: Control, text: String) -> Label:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 4, 8))
	parent.add_child(box)
	var l := UI.wrap(UI.label(box, text, 13, Color("b8f5c8")))
	l.add_theme_font_override("font", UI.mono())
	return l


## Buttons in a column wrap long text (phones); taskbar / header buttons stay one line.
func _button(parent: Control, text: String, fn: Callable, on: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not on
	if parent is VBoxContainer:
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 44 if touch else 32)
	b.pressed.connect(fn)
	parent.add_child(b)
	return b
