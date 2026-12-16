class_name Session
extends RefCounted
## One play of one song: which notes are judged, the score, the combo and which fish were caught.
## Has no nodes and no clock of its own, so the tests can drive it with exact times.

const POINTS_PERFECT := 300
const POINTS_GOOD := 120
const COMBO_STEP := 8          ## every 8 hits in a row add 1 to the multiplier
const MAX_MULTIPLIER := 4
const STRAYS_TO_SNAP := 3      ## stray presses during one fish that snap the line

var chart: Dictionary
var notes: Array[float] = []       ## all bite times, sorted
var note_fish: Array[int] = []     ## which fish each note belongs to
var graded: Array[int] = []        ## -1 = open, else Judge.Grade
var next_open := 0                 ## first note that may still be open

var score := 0
var combo := 0
var max_combo := 0
var counts := {"PERFECT": 0, "GOOD": 0, "MISS": 0, "STRAY": 0}
var fish_hits: Array[int] = []
var fish_misses: Array[int] = []
var fish_strays: Array[int] = []
var fish_result: Array[int] = []   ## 0 = still on the line, 1 = caught, 2 = got away
var events: Array[Dictionary] = []  ## log of everything that happened, newest last

func _init(chart_data: Dictionary) -> void:
	chart = chart_data
	var fi := 0
	for f in chart["fish"]:
		for t in f["notes"]:
			notes.append(float(t))
			note_fish.append(fi)
		fish_hits.append(0)
		fish_misses.append(0)
		fish_strays.append(0)
		fish_result.append(0)
		fi += 1
	graded.resize(notes.size())
	graded.fill(-1)

static func load_chart(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("cannot open chart " + path)
		return {}
	return JSON.parse_string(f.get_as_text())

func fish_count() -> int:
	return fish_result.size()

func misses_allowed(fish: int) -> int:
	## A fish of 4 or 5 bites allows 1 miss, a fish of 6 or more allows 2.
	var size: int = chart["fish"][fish]["notes"].size()
	return 1 if size < 6 else 2

func caught_count() -> int:
	return fish_result.count(1)

func lost_count() -> int:
	return fish_result.count(2)

func current_fish(t: float) -> int:
	## The fish whose bites are coming up or under way at time t, or -1 when none.
	for i in range(next_open, notes.size()):
		if graded[i] == -1:
			return note_fish[i]
	return -1

func is_finished() -> bool:
	return next_open >= notes.size()

## Call every frame with the song time. Notes that passed without a press become misses.
func advance(t: float) -> void:
	while next_open < notes.size():
		if graded[next_open] != -1:
			next_open += 1
			continue
		if t - notes[next_open] > Judge.GOOD:
			_grade(next_open, Judge.Grade.MISS, t, t - notes[next_open])
			next_open += 1
		else:
			break

## The player pressed the button at song time t. Returns the event that was logged.
func press(t: float) -> Dictionary:
	advance(t)
	var best := -1
	var best_off := INF
	for i in range(next_open, notes.size()):
		if graded[i] != -1:
			continue
		var off := t - notes[i]
		if off < -Judge.REACH:
			break
		if absf(off) < absf(best_off):
			best_off = off
			best = i
	if best == -1 or Judge.grade_offset(best_off) == Judge.Grade.STRAY:
		return _stray(t)
	return _grade(best, Judge.grade_offset(best_off), t, best_off)

func multiplier() -> int:
	return mini(1 + combo / COMBO_STEP, MAX_MULTIPLIER)

func accuracy() -> float:
	## Share of notes hit (perfect counts 1, good counts 0.6), from 0 to 1.
	if notes.is_empty():
		return 0.0
	return (counts["PERFECT"] + 0.6 * counts["GOOD"]) / float(notes.size())

func rank() -> String:
	var a := accuracy()
	var all_fish := caught_count() == fish_count()
	if a >= 0.95 and all_fish:
		return "S"
	if a >= 0.85:
		return "A"
	if a >= 0.70:
		return "B"
	if a >= 0.50:
		return "C"
	return "D"

func summary() -> Dictionary:
	return {
		"song": chart.get("id", ""),
		"notes": notes.size(),
		"perfect": counts["PERFECT"],
		"good": counts["GOOD"],
		"miss": counts["MISS"],
		"stray": counts["STRAY"],
		"fish": fish_count(),
		"caught": caught_count(),
		"lost": lost_count(),
		"score": score,
		"max_combo": max_combo,
		"accuracy": snappedf(accuracy(), 0.0001),
		"rank": rank(),
	}

func _grade(i: int, g: Judge.Grade, t: float, off: float) -> Dictionary:
	graded[i] = g
	var name := Judge.grade_name(g)
	counts[name] += 1
	var fish := note_fish[i]
	if g == Judge.Grade.MISS:
		combo = 0
		fish_misses[fish] += 1
	else:
		combo += 1
		max_combo = maxi(max_combo, combo)
		fish_hits[fish] += 1
		score += (POINTS_PERFECT if g == Judge.Grade.PERFECT else POINTS_GOOD) * multiplier()
	var ev := {"type": "note", "grade": name, "time": t, "offset": off, "note": i, "fish": fish}
	events.append(ev)
	_check_fish(fish, t)
	return ev

func _stray(t: float) -> Dictionary:
	counts["STRAY"] += 1
	combo = 0
	var fish := current_fish(t)
	var ev := {"type": "stray", "grade": "STRAY", "time": t, "fish": fish}
	if fish >= 0 and fish_result[fish] == 0:
		fish_strays[fish] += 1
		if fish_strays[fish] >= STRAYS_TO_SNAP:
			_end_fish(fish, 2, t, "line snapped")
	events.append(ev)
	return ev

func _check_fish(fish: int, t: float) -> void:
	if fish_result[fish] != 0:
		return
	if fish_misses[fish] > misses_allowed(fish):
		_end_fish(fish, 2, t, "got away")
		return
	var size: int = chart["fish"][fish]["notes"].size()
	if fish_hits[fish] + fish_misses[fish] == size:
		_end_fish(fish, 1, t, "caught")

func _end_fish(fish: int, result: int, t: float, why: String) -> void:
	fish_result[fish] = result
	events.append({"type": "fish", "fish": fish, "result": result, "why": why, "time": t})
