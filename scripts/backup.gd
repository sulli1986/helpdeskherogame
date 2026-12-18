extends VBoxContainer
## Toolbox › Backups: the client's file server (FS01), backed up at 06:00 and 18:00 every day. Compare the
## folder as it is now with the folder in each backup (size and modified time), pick a file, then put
## it back where it was, replace the one there now, or restore a copy beside it. check() judges the
## folder as it ends up when the ticket is closed on the Ticket tab with "Done" / "Hold".
## Times are minutes from midnight this morning (yesterday 18:00 = -360); when() writes them out.
## bk = {folder, points: [{at, ok, note}] (newest first), files: [file], copies: [{name, of, at, kb, point}],
##       goal: {hold, file, at (the version to restore), point (the newest backup that has it), mode
##       ("replace" / "beside"), hold_why, held_msg, first, not_replace, not_beside}}
## file = {name, versions: [{at, kb}] (oldest first; kb -1 = deleted then), now: {at, kb}, put: int (times restored over)}

signal changed

const UI := preload("res://scripts/ui.gd")
const LIVE := -1

var bk: Dictionary = {}
var view := LIVE           # index into bk.points, or LIVE: the folder on FS01 now
var picked := ""           # the file picked in the backup on show
var last_msg := ""
var touch := false
var files_head: Control    # the folder listing (the demo scrolls to it)
var actions: Control       # the picked file's restore buttons (the demo scrolls to it)
var _enabled := true
var _title: Label
var _body: VBoxContainer


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_title = UI.label(self, "", 14, UI.ACCENT)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	UI.wrap(UI.label(self, "Replacing a file overwrites the one there now. When the folder is how it should be, close it on the Ticket tab: Done, or restore nothing and hold.", 13, UI.MUTED))


func open(b: Dictionary, client: String, enabled := true) -> void:
	if not is_same(b, bk):
		view = LIVE
		picked = ""
		last_msg = ""
	bk = b
	_enabled = enabled
	_title.text = "Toolbox  ›  Backups  ·  %s" % client
	_refresh()


func set_enabled(on: bool) -> void:
	_enabled = on
	_refresh()


# ------------------------------------------------------------------ times and versions
## -360 -> "yesterday 18:00"
static func when(at: int) -> String:
	var day := floori(at / 1440.0)
	var mins := at - day * 1440
	@warning_ignore("integer_division")
	var clock := "%02d:%02d" % [mins / 60, mins % 60]
	return "%s %s" % ["today" if day == 0 else ("yesterday" if day == -1 else "%d days ago" % -day), clock]


## -360 -> "yesterday's 18:00 backup"; "the 18:00 backup from 2 days ago"
static func point_name(at: int) -> String:
	var w := when(at)
	if w.contains(" ago "):
		return "the %s backup from %s" % [w.right(5), w.left(-6)]
	return "%s's %s backup" % [w.left(-6), w.right(5)]


## The file as it was at a moment, or {} if it didn't exist then.
static func version_at(f: Dictionary, at: int) -> Dictionary:
	var out := {}
	for v in f.versions:
		if v.at <= at:
			out = v
	return {} if out.is_empty() or out.kb < 0 else out


static func file_in(b: Dictionary, file_name: String) -> Dictionary:
	for f in b.files:
		if f.name == file_name:
			return f
	return {}


## "Q3 budget.xlsx" restored beside itself from yesterday 06:00 -> "Q3 budget (restored, yesterday 06-00).xlsx"
static func copy_name(file_name: String, at: int) -> String:
	return "%s (restored, %s).%s" % [file_name.get_basename(), when(at).replace(":", "-"), file_name.get_extension()]


# ------------------------------------------------------------------ actions (also used by the demo)
func show_point(i: int) -> void:
	view = i
	picked = ""
	last_msg = ""
	_refresh()


func pick(file_name: String) -> void:
	picked = file_name
	last_msg = ""
	_refresh()


## Restore the picked file from the backup on show (see put_back).
func restore(mode: String) -> void:
	if not _enabled or bk.is_empty() or view == LIVE or picked == "":
		return
	var said := put_back(bk, view, picked, mode)
	if said == "":
		return
	last_msg = said
	_refresh()
	changed.emit()


## Restore a file from backup i: "replace" (back where it was, over anything there now) or "beside" (a
## copy next to it, under a new name). Returns what happened, or "" if that backup hasn't got it.
static func put_back(b: Dictionary, i: int, file_name: String, mode: String) -> String:
	var p: Dictionary = b.points[i]
	var f := file_in(b, file_name)
	var v := version_at(f, p.at) if p.ok else {}
	if v.is_empty():
		return ""
	if mode == "replace":
		var was: bool = f.now.kb >= 0
		f.now = v.duplicate()
		f.put += 1
		return "%s %s: it's now the one from %s (%d KB, modified %s)." % ["Replaced" if was else "Put back", f.name, point_name(p.at), v.kb, when(v.at)]
	var n := copy_name(f.name, p.at)
	if b.copies.any(func(c: Dictionary) -> bool: return c.name == n):
		return "That copy is already in the folder."
	b.copies.append({"name": n, "of": f.name, "at": v.at, "kb": v.kb, "point": p.at})
	return "Restored a copy beside it: %s. The file there now wasn't touched." % n


func delete_copy(file_name: String) -> void:
	if not _enabled:
		return
	bk.copies = bk.copies.filter(func(c: Dictionary) -> bool: return c.name != file_name)
	last_msg = "Deleted the restored copy."
	_refresh()
	changed.emit()


# ------------------------------------------------------------------ judging
## What's wrong with the folder now, given the player finished ("Done") or held off. Empty = right.
static func check(b: Dictionary, held: bool) -> Array:
	var goal: Dictionary = b.goal
	var out: Array = []
	var touched := false
	for f in b.files:
		if f.name == goal.file:
			touched = f.put > 0
		elif f.put > 0:
			out.append("Restored %s as well: nobody asked for that" % f.name)
	var copies: Array = b.copies.filter(func(c: Dictionary) -> bool: return c.of == goal.file)
	touched = touched or not copies.is_empty()
	for c in b.copies:
		if c.of != goal.file:
			out.append("Left a restored copy of %s in the folder: nobody asked for that" % c.of)
	if goal.hold:
		if touched:
			out.push_front("Restored %s: %s" % [goal.file, goal.hold_why])
		elif not held:
			out.push_front("Nothing to mark done: %s" % goal.hold_why)
		return out
	var t := file_in(b, goal.file)
	if held:
		out.push_front(("You'd already restored it, so this wasn't waiting on anything: close it as Done" if touched else goal.held_msg))
		return out
	if b.get("early", false):
		out.append("Put it back before asking whether anyone had removed it on purpose. Ask first: once it's back, someone may already be using it")
	if goal.mode == "replace" and b.get("blind", false):
		out.append("Replaced the file before %s told you whether to keep the one there now. Ask first: afterwards is too late" % goal.first)
	if not touched:
		out.push_front("Nothing was restored: %s still hasn't got the good %s back" % [goal.first, goal.file])
		return out
	if goal.mode == "replace":
		if t.put == 0:
			out.append(goal.not_beside)
		else:
			out.append_array(_judge(b, t.now))
		if t.put > 0 and not copies.is_empty():
			out.append("Left an extra restored copy in the folder: two files with nearly the same name is how the wrong one gets edited. Delete the copy")
	else:
		if t.now != t.versions[-1]:  # replaced by mistake, then put back from a newer backup, is fine
			out.append(goal.not_replace)
		if copies.is_empty():
			out.append("There's no restored copy beside it, which is what %s asked for" % goal.first)
		for c in copies:
			out.append_array(_judge(b, c))
		if copies.size() > 1 and out.is_empty():
			out.append("Left %d restored copies in the folder: one is enough. Delete the rest" % copies.size())
	return out


## Called after every restore: was the file replaced before the caller had said what to do with it?
static func note_ask(b: Dictionary, chat: Dictionary) -> void:
	var f := file_in(b, b.goal.file)
	if f.now == f.versions[-1]:  # nothing lost, or put back from a newer backup
		b.erase("blind")
	elif f.put > 0 and not b.has("blind"):
		b.blind = chat.asks.any(func(a: Dictionary) -> bool: return a.get("id", "") == "keep" and not a.get("heard", false))
	# Day 41: put back before the data's owner said nobody had removed it on purpose
	if (f.put > 0 or b.copies.any(func(c: Dictionary) -> bool: return c.of == f.name)) and not b.has("early"):
		b.early = chat.asks.any(func(a: Dictionary) -> bool: return a.get("id", "") == "purpose" and not a.get("heard", false))


## Is this restored version the right one?
static func _judge(b: Dictionary, v: Dictionary) -> Array:
	var goal: Dictionary = b.goal
	if v.at > goal.at:
		return ["The one you restored (%d KB, modified %s) was saved when it went wrong or after: the backup had copied the bad file" % [v.kb, when(v.at)]]
	if v.at < goal.at:
		return ["The one you restored (modified %s) is older than it had to be: %s has a good one modified %s, so work was lost for nothing" % [when(v.at), point_name(goal.point), when(goal.at)]]
	return []


# ------------------------------------------------------------------ view
func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	files_head = null
	actions = null
	if bk.is_empty():
		return
	UI.wrap(UI.label(_body, "FS01's shares, backed up every day at 06:00 and 18:00. Open a backup to see the folder as it was then.", 13, UI.MUTED))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	_body.add_child(flow)
	_point_button(flow, "On FS01 now", LIVE, true)
	for i in bk.points.size():
		var p: Dictionary = bk.points[i]
		var w := when(p.at)
		_point_button(flow, "%s%s" % [w.left(1).to_upper() + w.substr(1), "" if p.ok else "  FAILED"], i, p.ok)
	var live := view == LIVE
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(UI.ROW, 6, 12))
	_body.add_child(panel)
	files_head = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	UI.wrap(UI.label(col, "%s  ·  %s" % [bk.folder, "on FS01 now" if live else "in %s" % point_name(bk.points[view].at)], 14, UI.ACCENT))
	if not live and not bk.points[view].ok:
		UI.wrap(UI.label(col, "%s. There's nothing in this backup to restore." % bk.points[view].note, 14, Color(1, 0.75, 0.3)))
		return
	var rows := 0
	for f in bk.files:
		var v: Dictionary = f.now if live else version_at(f, bk.points[view].at)
		if v.is_empty() or v.kb < 0:
			continue
		rows += 1
		var text := "%s\n%d KB  ·  modified %s" % [f.name, v.kb, when(v.at)]
		if live:
			_file_row(col, text)
		else:
			var b := _button(col, text, pick.bind(f.name), true)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_font_size_override("font_size", 14)
			b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL if f.name == picked else UI.CONSOLE, 6, 8, UI.ACCENT if f.name == picked else Color(0, 0, 0, 0)))
	if live:
		for c in bk.copies:
			_file_row(col, "%s\n%d KB  ·  modified %s" % [c.name, c.kb, when(c.at)])
			var del := HFlowContainer.new()
			col.add_child(del)
			_button(del, "Delete this restored copy", delete_copy.bind(c.name), _enabled, true)
	if rows == 0:
		UI.label(col, "No files", 14, UI.MUTED)
	if not live and picked != "":
		_build_restore(col, file_in(bk, picked))
	if last_msg != "":
		UI.wrap(UI.label(col, last_msg, 14, UI.GOOD))


## The picked file: what's on FS01 now against what's in this backup, and the ways to restore it.
func _build_restore(col: Control, f: Dictionary) -> void:
	var v := version_at(f, bk.points[view].at)
	if v.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	col.add_child(box)
	actions = box
	var there: bool = f.now.kb >= 0
	UI.wrap(UI.label(box, "On FS01 now:  %s\nIn this backup:  %d KB, modified %s" % [
		"%d KB, modified %s" % [f.now.kb, when(f.now.at)] if there else "not there", v.kb, when(v.at)], 14, UI.TEXT))
	if there:
		_button(box, "Replace the one on FS01 with this", restore.bind("replace"), _enabled, true)
		_button(box, "Restore a copy beside it (keeps the one there now)", restore.bind("beside"), _enabled, true)
	else:
		_button(box, "Put it back where it was", restore.bind("replace"), _enabled, true)


func _point_button(parent: Control, text: String, i: int, ok: bool) -> void:
	var b := _button(parent, text, show_point.bind(i), true)
	if i == view:
		b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL, 6, 8, UI.ACCENT))
	if not ok:
		b.add_theme_color_override("font_color", Color(1, 0.75, 0.3))


func _file_row(parent: Control, text: String) -> void:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.box(UI.CONSOLE, 6, 8))
	parent.add_child(box)
	UI.wrap(UI.label(box, text, 14, UI.TEXT))


## Buttons in a column wrap long text (phones); buttons in a row stay one line.
func _button(parent: Control, text: String, fn: Callable, on: bool, main := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = not on
	if parent is VBoxContainer:
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 44 if touch else 32)
	if main:
		b.add_theme_stylebox_override("normal", UI.box(UI.ROW_SEL, 6, 8))
	b.pressed.connect(fn)
	parent.add_child(b)
	return b
