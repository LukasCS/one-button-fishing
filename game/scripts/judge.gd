class_name Judge
extends RefCounted
## Timing rules for one press against one note.
## All times are in seconds of song time.

const PERFECT := 0.050   ## |press - note| at or under this is a perfect hit
const GOOD := 0.110      ## at or under this is a good hit
const REACH := 0.180     ## a press farther than this from every open note is a stray press

enum Grade { PERFECT, GOOD, MISS, STRAY }

static func grade_offset(offset: float) -> Grade:
	var a := absf(offset)
	if a <= PERFECT:
		return Grade.PERFECT
	if a <= GOOD:
		return Grade.GOOD
	if a <= REACH:
		return Grade.MISS
	return Grade.STRAY

static func grade_name(g: Grade) -> String:
	match g:
		Grade.PERFECT:
			return "PERFECT"
		Grade.GOOD:
			return "GOOD"
		Grade.MISS:
			return "MISS"
	return "STRAY"
