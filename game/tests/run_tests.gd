extends SceneTree
## Headless tests. Run: godot --headless --path game --script res://tests/run_tests.gd
## Prints one line per test and exits with code 0 only when every test passes.

const IDS := ["still_water", "lantern_dock", "storm_reel"]

var passed := 0
var failed := 0

func _initialize() -> void:
	for m in get_method_list():
		var n: String = m["name"]
		if n.begins_with("test_"):
			var ok: bool = call(n)
			if ok:
				passed += 1
				print("PASS ", n)
			else:
				failed += 1
				print("FAIL ", n)
	print("%d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)

func _check(cond: bool, msg: String) -> bool:
	if not cond:
		print("   expected: ", msg)
	return cond

func _tiny_chart() -> Dictionary:
	return {"id": "tiny", "bpm": 120, "length": 6.0, "fish": [
		{"notes": [1.0, 1.5, 2.0, 2.5]},
		{"notes": [3.0, 3.5, 4.0, 4.5]},
	]}

func test_grade_windows() -> bool:
	var ok := true
	ok = _check(Judge.grade_offset(0.0) == Judge.Grade.PERFECT, "0 ms is perfect") and ok
	ok = _check(Judge.grade_offset(-0.050) == Judge.Grade.PERFECT, "-50 ms is perfect") and ok
	ok = _check(Judge.grade_offset(0.051) == Judge.Grade.GOOD, "51 ms is good") and ok
	ok = _check(Judge.grade_offset(0.110) == Judge.Grade.GOOD, "110 ms is good") and ok
	ok = _check(Judge.grade_offset(-0.15) == Judge.Grade.MISS, "150 ms early is a miss") and ok
	ok = _check(Judge.grade_offset(0.25) == Judge.Grade.STRAY, "250 ms is a stray press") and ok
	return ok

func test_perfect_run_catches_every_fish() -> bool:
	var s := Session.new(_tiny_chart())
	for t in s.notes:
		s.press(t)
	s.advance(6.0)
	return _check(s.caught_count() == 2, "2 fish caught") \
		and _check(s.counts["PERFECT"] == 8, "8 perfect") \
		and _check(s.max_combo == 8, "combo 8") \
		and _check(s.rank() == "S", "rank S")

func test_unpressed_notes_become_misses() -> bool:
	var s := Session.new(_tiny_chart())
	s.advance(10.0)
	return _check(s.counts["MISS"] == 8, "8 misses") \
		and _check(s.lost_count() == 2, "both fish got away") \
		and _check(s.score == 0, "score 0") \
		and _check(s.is_finished(), "session finished")

func test_one_miss_is_allowed_per_small_fish() -> bool:
	var s := Session.new(_tiny_chart())
	s.press(1.0)
	s.press(1.5)
	s.advance(2.3)          # 2.0 passes unpressed
	s.press(2.5)
	return _check(s.fish_result[0] == 1, "fish 0 caught with 1 miss")


func test_two_misses_lose_a_small_fish() -> bool:
	var s := Session.new(_tiny_chart())
	s.press(1.0)
	s.advance(2.3)          # 1.5 and 2.0 missed
	return _check(s.fish_result[0] == 2, "fish 0 got away") and _check(s.combo == 0, "combo reset")

func test_stray_presses_snap_the_line() -> bool:
	var s := Session.new(_tiny_chart())
	s.press(0.3)
	s.press(0.5)
	var ev := s.press(0.6)
	return _check(ev["type"] == "stray", "press far from a note is stray") \
		and _check(s.counts["STRAY"] == 3, "3 strays") \
		and _check(s.fish_result[0] == 2, "line snapped on fish 0")

func test_press_takes_nearest_open_note() -> bool:
	var s := Session.new(_tiny_chart())
	var ev := s.press(1.27)   # between 1.0 and 1.5: 1.0 is 270 ms away (closed by advance), 1.5 is 230 ms away
	var ev2 := s.press(1.46)
	return _check(ev["type"] == "stray", "1.27 too far from both") \
		and _check(ev2["note"] == 1 and ev2["grade"] == "PERFECT", "1.46 hits note 1 perfect")

func test_multiplier_grows_every_8_hits() -> bool:
	var chart := {"id": "m", "bpm": 120, "length": 20.0, "fish": []}
	var ts := []
	for i in 20:
		ts.append(1.0 + i * 0.5)
	chart["fish"].append({"notes": ts})
	var s := Session.new(chart)
	for i in 8:
		s.press(s.notes[i])
	var m8 := s.multiplier()
	for i in range(8, 20):
		s.press(s.notes[i])
	# 7 hits at x1, hits 8..15 at x2, hits 16..20 at x3 (the multiplier counts the hit just made)
	var expected := 300 * (7 * 1 + 8 * 2 + 5 * 3)
	return _check(m8 == 2, "x2 after 8 hits") and _check(s.score == expected, "score %d got %d" % [expected, s.score])

func test_charts_are_valid() -> bool:
	var ok := true
	for id in IDS:
		var c := Session.load_chart("res://charts/%s.json" % id)
		var s := Session.new(c)
		ok = _check(s.notes.size() == int(c["note_count"]), id + " note count") and ok
		var min_gap := INF
		for i in range(1, s.notes.size()):
			min_gap = minf(min_gap, s.notes[i] - s.notes[i - 1])
		ok = _check(min_gap >= 0.24, "%s smallest gap %.3f s is at least 0.24 s" % [id, min_gap]) and ok
		ok = _check(s.notes[-1] < float(c["length"]), id + " last note before the end") and ok
		ok = _check(ResourceLoader.exists(c["audio"]), id + " audio file exists") and ok
	return ok

func test_bot_with_small_jitter_catches_all_fish() -> bool:
	var ok := true
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for id in IDS:
		var s := Session.new(Session.load_chart("res://charts/%s.json" % id))
		for t in s.notes:
			s.press(t + rng.randf_range(-0.03, 0.03))
		s.advance(999)
		ok = _check(s.caught_count() == s.fish_count(), "%s all fish caught" % id) and ok
		ok = _check(s.counts["PERFECT"] == s.notes.size(), "%s all perfect" % id) and ok
	return ok
