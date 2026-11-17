class_name MG4RunStats
extends RefCounted
## Everything that feeds the final score. Tune the point values here.

const POINTS_PER_SECOND := 1
const POINTS_PER_STAGE := 1000
const POINTS_PER_BOSS := 2500

var time := 0.0
var kills := 0
var kill_points := 0
var bosses_killed := 0
var stages_cleared := 0


func reset() -> void:
	time = 0.0
	kills = 0
	kill_points = 0
	bosses_killed = 0
	stages_cleared = 0


func add_kill(points: int) -> void:
	kills += 1
	kill_points += points


func time_points() -> int:
	return int(time) * POINTS_PER_SECOND


func stage_points() -> int:
	return stages_cleared * POINTS_PER_STAGE


func boss_points() -> int:
	return bosses_killed * POINTS_PER_BOSS


func total_points() -> int:
	return kill_points + time_points() + stage_points() + boss_points()


static func format_time(t: float) -> String:
	var secs := int(t)
	return "%02d:%02d" % [floori(secs / 60.0), secs % 60]


static func format_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return "-" + out if n < 0 else out
