extends Node2D
## One-Button Fishing: the whole game in one node. Everything on screen is drawn with code in _draw().
##
## Command line options (after "--"):
##   --song=N            start song N (0, 1 or 2) at once, skipping the menu
##   --autoplay          a bot presses the button
##   --jitter=S          the bot presses up to S seconds early or late (uniform), default 0.02
##   --seed=N            random seed for the bot
##   --sim-clock         use frame time instead of the music position (always on when headless)
##   --speed=X           with --sim-clock, run the song X times faster
##   --quit-on-results   print one line "RESULT {json}" when the song ends, then quit
##   --shots=DIR         save PNG screenshots into DIR at --shot-times and on the results screen
##   --shot-times=a,b,c  song seconds at which to save screenshots

const SONG_IDS := ["still_water", "lantern_dock", "storm_reel"]
const W := 1280.0
const H := 800.0
const HORIZON := 330.0
const BOBBER := Vector2(780, 520)
const ROD_TIP := Vector2(355, 420)
const LOOK_AHEAD := 1.4        ## seconds a bite ring is visible before its note
const HOLD_TO_START := 0.45    ## seconds the button is held in the menu to cast
const SPECIES := [
	["Dusk Perch", Color(0.95, 0.62, 0.30)], ["Moon Minnow", Color(0.80, 0.85, 1.0)],
	["Reed Gar", Color(0.45, 0.75, 0.45)], ["Ember Trout", Color(0.95, 0.40, 0.35)],
	["Glass Eel", Color(0.70, 0.95, 0.95)], ["Pebble Carp", Color(0.65, 0.60, 0.55)],
	["Lantern Pike", Color(1.0, 0.85, 0.35)], ["Velvet Bream", Color(0.75, 0.50, 0.85)],
]

enum State { MENU, PLAYING, RESULTS }

var state := State.MENU
var charts: Array[Dictionary] = []
var song_index := 0
var session: Session
var player: AudioStreamPlayer
var font: Font

# clock
var sim_clock := false
var speed := 1.0
var song_time := -1.0
var start_ticks := 0
var playing_audio := false

# input
var held := false
var hold_time := 0.0

# bot
var autoplay := false
var jitter := 0.02
var rng := RandomNumberGenerator.new()
var bot_plan: Array[float] = []
var bot_next := 0

# options
var quit_on_results := false
var shots_dir := ""
var shot_times: Array[float] = []
var shot_next := 0
var shot_saved_results := false
var opts := {}

# effects
var flashes: Array[Dictionary] = []   ## text pop-ups and splashes
var jumping: Array[Dictionary] = []   ## caught fish jumping out of the water
var stars: Array[Vector2] = []
var wall_time := 0.0
var best_scores := {}

func _ready() -> void:
	font = ThemeDB.fallback_font
	for id in SONG_IDS:
		charts.append(Session.load_chart("res://charts/%s.json" % id))
	player = AudioStreamPlayer.new()
	add_child(player)
	var srng := RandomNumberGenerator.new()
	srng.seed = 7
	for i in 90:
		stars.append(Vector2(srng.randf_range(0, W), srng.randf_range(0, HORIZON - 40)))
	_parse_args()
	_load_best()
	if opts.has("song"):
		song_index = clampi(int(opts["song"]), 0, charts.size() - 1)
		_start_song()

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = a.trim_prefix("--")
		var kv := s.split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	autoplay = opts.has("autoplay")
	jitter = float(opts.get("jitter", "0.02"))
	rng.seed = int(opts.get("seed", "1"))
	sim_clock = opts.has("sim-clock") or DisplayServer.get_name() == "headless"
	speed = float(opts.get("speed", "1"))
	quit_on_results = opts.has("quit-on-results")
	shots_dir = opts.get("shots", "")
	if opts.has("shot-times"):
		for t in String(opts["shot-times"]).split(","):
			shot_times.append(float(t))

# ---------------------------------------------------------------- game flow

func _start_song() -> void:
	session = Session.new(charts[song_index])
	events_shown = 0
	flashes.clear()
	jumping.clear()
	state = State.PLAYING
	song_time = -0.3
	start_ticks = Time.get_ticks_usec()
	bot_plan.clear()
	bot_next = 0
	shot_next = 0
	if autoplay:
		for t in session.notes:
			bot_plan.append(t + rng.randf_range(-jitter, jitter))
	var stream: AudioStream = load(charts[song_index]["audio"])
	player.stream = stream
	player.play()
	playing_audio = true

func _finish_song() -> void:
	state = State.RESULTS
	player.stop()
	playing_audio = false
	var sm := session.summary()
	var id: String = sm["song"]
	if not autoplay and sm["score"] > int(best_scores.get(id, 0)):
		best_scores[id] = sm["score"]
		_save_best()
	if quit_on_results:
		print("RESULT ", JSON.stringify(sm))
	if shots_dir == "" and quit_on_results:
		_quit()

func _quit() -> void:
	player.stop()
	player.stream = null
	get_tree().quit.call_deferred()

func _clock() -> float:
	if sim_clock:
		return song_time + get_process_delta_time() * speed
	# The audio position is the master clock when the player reports one; otherwise
	# (for example in some browsers) fall back to the system timer since play() was called.
	var pos := player.get_playback_position()
	if player.playing and pos > 0.05:
		return pos + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return (Time.get_ticks_usec() - start_ticks) / 1000000.0 - 0.3

func _process(delta: float) -> void:
	wall_time += delta
	if state == State.MENU:
		if shots_dir != "" and not opts.has("song") and wall_time > 1.0 and not shot_saved_results:
			shot_saved_results = true
			await RenderingServer.frame_post_draw
			_save_shot("menu")
			_quit()
		if held:
			hold_time += delta
			if hold_time >= HOLD_TO_START:
				held = false
				hold_time = 0.0
				_start_song()
	elif state == State.PLAYING:
		song_time = _clock()
		while autoplay and bot_next < bot_plan.size() and bot_plan[bot_next] <= song_time:
			session.press(bot_plan[bot_next])
			bot_next += 1
		session.advance(song_time)
		_flush_events()
		_take_shots()
		if song_time >= float(session.chart["length"]):
			_finish_song()
	elif state == State.RESULTS:
		if shots_dir != "" and not shot_saved_results and wall_time > 0:
			shot_saved_results = true
			await RenderingServer.frame_post_draw
			_save_shot("results")
			if quit_on_results:
				_quit()
	for f in flashes:
		f["age"] += delta
	flashes = flashes.filter(func(f): return f["age"] < f["life"])
	for j in jumping:
		j["age"] += delta
	jumping = jumping.filter(func(j): return j["age"] < 1.6)
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	var pressed := event.is_action_pressed("reel", false)
	var released := event.is_action_released("reel")
	if not pressed and not released:
		return
	get_viewport().set_input_as_handled()
	if state == State.MENU:
		if pressed:
			held = true
			hold_time = 0.0
		elif released and held:
			held = false
			if hold_time < HOLD_TO_START:
				song_index = (song_index + 1) % charts.size()
	elif state == State.PLAYING and pressed and not autoplay:
		session.press(_clock())
		_flush_events()
	elif state == State.RESULTS and pressed:
		state = State.MENU

var events_shown := 0

func _flush_events() -> void:
	while events_shown < session.events.size():
		_on_event(session.events[events_shown])
		events_shown += 1

func _on_event(ev: Dictionary) -> void:
	match ev["type"]:
		"note":
			var g: String = ev["grade"]
			var col := Color(1, 0.9, 0.4) if g == "PERFECT" else (Color(0.6, 0.95, 1) if g == "GOOD" else Color(1, 0.45, 0.45))
			flashes.append({"kind": "text", "text": g, "color": col, "age": 0.0, "life": 0.6, "pos": BOBBER + Vector2(0, -70)})
			if g != "MISS":
				flashes.append({"kind": "splash", "age": 0.0, "life": 0.45, "pos": BOBBER, "big": g == "PERFECT"})
		"stray":
			flashes.append({"kind": "text", "text": "TOO SOON", "color": Color(1, 0.6, 0.3), "age": 0.0, "life": 0.5, "pos": BOBBER + Vector2(60, -40)})
		"fish":
			var sp: Array = SPECIES[int(ev["fish"]) % SPECIES.size()]
			if int(ev["result"]) == 1:
				jumping.append({"age": 0.0, "color": sp[1], "name": sp[0]})
				flashes.append({"kind": "text", "text": "Caught: " + sp[0], "color": sp[1], "age": 0.0, "life": 1.6, "pos": Vector2(W / 2, 260)})
			else:
				flashes.append({"kind": "text", "text": "The fish " + String(ev["why"]), "color": Color(0.8, 0.8, 0.85), "age": 0.0, "life": 1.4, "pos": Vector2(W / 2, 260)})

# ---------------------------------------------------------------- screenshots

func _take_shots() -> void:
	if shots_dir == "":
		return
	while shot_next < shot_times.size() and song_time >= shot_times[shot_next]:
		var name := "play_%02d" % shot_next
		shot_next += 1
		await RenderingServer.frame_post_draw
		_save_shot(name)

func _save_shot(name: String) -> void:
	DirAccess.make_dir_recursive_absolute(shots_dir)
	var img := get_viewport().get_texture().get_image()
	var path := shots_dir.path_join(name + ".png")
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())

# ---------------------------------------------------------------- saving

func _load_best() -> void:
	var f := FileAccess.open("user://best.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			best_scores = d

func _save_best() -> void:
	var f := FileAccess.open("user://best.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(best_scores))

# ---------------------------------------------------------------- drawing

func _beat_phase() -> float:
	if state != State.PLAYING:
		return fmod(wall_time * 1.2, 1.0)
	var spb := 60.0 / float(session.chart["bpm"])
	return fposmod(song_time / spb, 1.0)

func _draw() -> void:
	_draw_sky()
	_draw_water()
	_draw_boat()
	match state:
		State.MENU:
			_draw_menu()
		State.PLAYING:
			_draw_play()
		State.RESULTS:
			_draw_results()

func _draw_sky() -> void:
	var top := Color(0.13, 0.10, 0.25)
	var bottom := Color(0.93, 0.52, 0.36)
	var steps := 24
	for i in steps:
		var y0 := HORIZON * i / steps
		draw_rect(Rect2(0, y0, W, HORIZON / steps + 1), top.lerp(bottom, pow(float(i) / steps, 1.6)))
	for s in stars:
		var tw := 0.5 + 0.5 * sin(wall_time * 1.7 + s.x * 0.03)
		draw_circle(s, 1.2, Color(1, 1, 1, 0.25 + 0.5 * tw * (1.0 - s.y / HORIZON)))
	draw_circle(Vector2(1040, 120), 46, Color(1, 0.96, 0.85, 0.95))
	draw_circle(Vector2(1060, 108), 44, top.lerp(bottom, 0.12))  # crescent cut
	# far hills
	var hills := PackedVector2Array([Vector2(0, HORIZON)])
	for i in 33:
		var x := i * 40.0
		hills.append(Vector2(x, HORIZON - 42 - 18 * sin(x * 0.006 + 1.3) - 10 * sin(x * 0.017)))
	hills.append(Vector2(W, HORIZON))
	draw_colored_polygon(hills, Color(0.20, 0.13, 0.27))

func _draw_water() -> void:
	var near := Color(0.04, 0.12, 0.20)
	var far := Color(0.30, 0.25, 0.38)
	var steps := 20
	for i in steps:
		var y0 := HORIZON + (H - HORIZON) * i / steps
		draw_rect(Rect2(0, y0, W, (H - HORIZON) / steps + 1), far.lerp(near, float(i) / steps))
	# moon reflection and ripples
	for i in 26:
		var y := HORIZON + 8 + i * 17.0
		var w := 50.0 + 6.0 * i + 20.0 * sin(wall_time * 2.0 + i)
		draw_line(Vector2(1040 - w / 2 + 10 * sin(wall_time + i), y), Vector2(1040 + w / 2, y), Color(1, 0.92, 0.8, 0.18 - i * 0.005), 2)
	for i in 14:
		var y := HORIZON + 30 + i * 32.0
		var x := fposmod(i * 211.0 + wall_time * (14 + i), W + 200) - 100
		draw_line(Vector2(x, y), Vector2(x + 70 + i * 3, y), Color(0.7, 0.8, 1, 0.07), 2)

func _draw_boat() -> void:
	var bob := 4.0 * sin(wall_time * 1.6)
	var o := Vector2(0, bob)
	var hull := PackedVector2Array([Vector2(150, 470), Vector2(420, 470), Vector2(385, 515), Vector2(185, 515)])
	for i in hull.size():
		hull[i] += o
	draw_colored_polygon(hull, Color(0.36, 0.20, 0.14))
	draw_line(Vector2(150, 470) + o, Vector2(420, 470) + o, Color(0.55, 0.33, 0.22), 5)
	# angler: hat, head, body
	var body := PackedVector2Array([Vector2(240, 470), Vector2(300, 470), Vector2(292, 405), Vector2(248, 405)])
	for i in body.size():
		body[i] += o
	draw_colored_polygon(body, Color(0.16, 0.25, 0.33))
	draw_circle(Vector2(270, 388) + o, 18, Color(0.93, 0.76, 0.60))
	draw_colored_polygon(PackedVector2Array([Vector2(240, 380) + o, Vector2(300, 380) + o, Vector2(270, 352) + o]), Color(0.85, 0.65, 0.25))
	# rod and line
	var tip := ROD_TIP + o
	draw_line(Vector2(290, 440) + o, tip, Color(0.75, 0.6, 0.4), 4)
	var bob_pos := _bobber_pos()
	var mid := (tip + bob_pos) / 2 + Vector2(0, 40)
	var pts := PackedVector2Array()
	for i in 21:
		var t := i / 20.0
		pts.append(tip.lerp(mid, t).lerp(mid.lerp(bob_pos, t), t))
	draw_polyline(pts, Color(0.9, 0.9, 0.95, 0.6), 1.5)

func _bobber_pos() -> Vector2:
	var p := _beat_phase()
	var dip := 6.0 * exp(-p * 6.0)
	return BOBBER + Vector2(0, dip + 2.0 * sin(wall_time * 2.3))

func _draw_bobber() -> void:
	var b := _bobber_pos()
	draw_circle(b + Vector2(0, 4), 16, Color(0, 0, 0, 0.25))
	draw_circle(b, 13, Color(0.92, 0.18, 0.20))
	draw_rect(Rect2(b.x - 13, b.y, 26, 6), Color(0.97, 0.97, 0.95))
	draw_line(b + Vector2(0, -13), b + Vector2(0, -24), Color(0.97, 0.97, 0.95), 3)

func _text(pos: Vector2, s: String, size: int, col: Color, center := true) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos - Vector2(w / 2 if center else 0.0, 0)
	draw_string(font, p + Vector2(2, 2), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.45))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _draw_menu() -> void:
	_draw_bobber()
	_text(Vector2(W / 2, 150), "ONE-BUTTON FISHING", 64, Color(1, 0.95, 0.85))
	_text(Vector2(W / 2, 195), "Press in time with the music when a ring reaches the float.", 22, Color(0.95, 0.9, 1, 0.9))
	for i in charts.size():
		var c := charts[i]
		var x := W / 2 - 330 + i * 330
		var r := Rect2(x - 140, 590, 280, 150)
		var sel := i == song_index
		draw_rect(r, Color(0.08, 0.10, 0.18, 0.85 if sel else 0.55))
		draw_rect(r, Color(1, 0.85, 0.45) if sel else Color(1, 1, 1, 0.2), false, 3 if sel else 1)
		_text(Vector2(x, 630), String(c["title"]), 28, Color(1, 1, 1))
		_text(Vector2(x, 665), "%s  |  %d BPM  |  %d fish" % [c["difficulty"], int(c["bpm"]), c["fish"].size()], 18, Color(0.85, 0.9, 1))
		var best := int(best_scores.get(String(c["id"]), 0))
		_text(Vector2(x, 700), "Best: %d" % best if best > 0 else "Best: none yet", 18, Color(0.8, 0.8, 0.9))
	var hint := "Tap: next song      Hold: cast the line"
	_text(Vector2(W / 2, 775), hint, 22, Color(1, 1, 1, 0.85))
	if held:
		var k := clampf(hold_time / HOLD_TO_START, 0, 1)
		draw_arc(_bobber_pos(), 34, -PI / 2, -PI / 2 + TAU * k, 40, Color(1, 0.9, 0.5), 5)

func _draw_play() -> void:
	var t := song_time
	# fish shadow of the fish on the line
	var fish := session.current_fish(t)
	if fish >= 0:
		var first: float = session.chart["fish"][fish]["notes"][0]
		var near := clampf(1.0 - (first - t) / 3.0, 0, 1)
		var ang := wall_time * 0.9
		var c := BOBBER + Vector2(0, 30) + Vector2(cos(ang) * 150, sin(ang) * 35) * (1.2 - near)
		_draw_fish(c, Vector2(1, 0).rotated(ang + PI / 2) * (1 if cos(ang) < 0 else -1), 0.9, Color(0, 0, 0, 0.30))
	# bite rings
	for i in range(session.next_open, session.notes.size()):
		var dt := session.notes[i] - t
		if dt > LOOK_AHEAD:
			break
		if session.graded[i] != -1:
			continue
		var r := 22.0 + maxf(dt, 0.0) * 210.0
		var a := clampf(1.0 - dt / LOOK_AHEAD, 0.15, 1.0)
		draw_arc(BOBBER, r, 0, TAU, 64, Color(1, 0.95, 0.7, a), 3.0)
	draw_arc(BOBBER, 22, 0, TAU, 48, Color(1, 1, 1, 0.5), 2.0)
	_draw_bobber()
	# effects
	for f in flashes:
		var k: float = f["age"] / f["life"]
		if f["kind"] == "text":
			var c: Color = f["color"]
			c.a = 1.0 - k
			_text(f["pos"] + Vector2(0, -30 * k), f["text"], 30, c)
		else:
			var rad := 18.0 + 60.0 * k * (1.4 if f["big"] else 1.0)
			draw_arc(f["pos"], rad, PI, TAU, 24, Color(0.8, 0.95, 1, 1.0 - k), 3)
			for s in 6:
				var d := Vector2(cos(PI + s * PI / 5), sin(PI + s * PI / 5))
				draw_circle(f["pos"] + d * rad * 0.9 + Vector2(0, -20 * sin(PI * k)), 3, Color(0.85, 0.95, 1, 1 - k))
	for j in jumping:
		var k: float = j["age"] / 1.6
		var p := BOBBER + Vector2(120 * k, -260 * sin(PI * k))
		_draw_fish(p, Vector2(cos(-1.2 + 2.4 * k), sin(-1.2 + 2.4 * k)), 1.3, j["color"])
	# HUD
	var c := session.chart
	draw_rect(Rect2(0, 0, W, 56), Color(0, 0, 0, 0.35))
	_text(Vector2(24, 38), "%s  (%s)" % [c["title"], c["difficulty"]], 26, Color(1, 1, 1), false)
	_text(Vector2(W - 24 - 260, 38), "Score %d" % session.score, 26, Color(1, 0.93, 0.6), false)
	_text(Vector2(W / 2, 38), "Combo %d   x%d" % [session.combo, session.multiplier()], 24, Color(0.8, 0.95, 1))
	var prog := clampf(t / float(c["length"]), 0, 1)
	draw_rect(Rect2(0, 56, W * prog, 4), Color(1, 0.85, 0.45))
	# fish tally
	for i in session.fish_count():
		var x := 30.0 + i * 34.0
		var res := session.fish_result[i]
		var col := Color(1, 1, 1, 0.25)
		if res == 1:
			col = SPECIES[i % SPECIES.size()][1]
		elif res == 2:
			col = Color(0.4, 0.3, 0.35)
		_draw_fish(Vector2(x, 90), Vector2(1, 0), 0.45, col)
	_text(Vector2(W / 2, 775), "Press on the beat when a ring meets the float", 20, Color(1, 1, 1, 0.55))
	if autoplay:
		_text(Vector2(W - 120, 775), "BOT PLAYING", 18, Color(1, 0.8, 0.5, 0.8))

func _draw_fish(c: Vector2, dir: Vector2, s: float, col: Color) -> void:
	var n := dir.normalized()
	var side := Vector2(-n.y, n.x)
	var body := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16
		body.append(c + n * cos(a) * 30 * s + side * sin(a) * 12 * s)
	draw_colored_polygon(body, col)
	var tail := PackedVector2Array([c - n * 26 * s, c - n * 46 * s + side * 14 * s, c - n * 46 * s - side * 14 * s])
	draw_colored_polygon(tail, col)
	if col.a > 0.5:
		draw_circle(c + n * 18 * s + side * 3 * s, 2.5 * s, Color(0.05, 0.05, 0.1))

func _draw_results() -> void:
	_draw_bobber()
	var sm := session.summary()
	draw_rect(Rect2(W / 2 - 360, 110, 720, 520), Color(0.06, 0.08, 0.15, 0.88))
	draw_rect(Rect2(W / 2 - 360, 110, 720, 520), Color(1, 0.85, 0.45), false, 2)
	_text(Vector2(W / 2, 175), "%s - results" % session.chart["title"], 38, Color(1, 1, 1))
	_text(Vector2(W / 2, 290), sm["rank"], 110, Color(1, 0.85, 0.4))
	var lines := [
		"Fish caught: %d of %d" % [sm["caught"], sm["fish"]],
		"Score: %d    Best combo: %d" % [sm["score"], sm["max_combo"]],
		"Perfect %d   Good %d   Miss %d   Too soon %d" % [sm["perfect"], sm["good"], sm["miss"], sm["stray"]],
		"Accuracy: %.1f %%" % (100.0 * sm["accuracy"]),
	]
	for i in lines.size():
		_text(Vector2(W / 2, 380 + i * 48), lines[i], 28, Color(0.9, 0.93, 1))
	for i in session.fish_count():
		if session.fish_result[i] == 1:
			_draw_fish(Vector2(W / 2 - 290 + (i % 12) * 52, 572 + 30 * (i / 12)), Vector2(1, 0), 0.6, SPECIES[i % SPECIES.size()][1])
	_text(Vector2(W / 2, 775), "Press to go back", 22, Color(1, 1, 1, 0.8))
