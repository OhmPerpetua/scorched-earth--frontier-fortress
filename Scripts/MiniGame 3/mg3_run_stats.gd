class_name MG3RunStats
extends RefCounted
## Everything that feeds the final score. Tune the point values here.

const POINTS_PER_SECOND := 2
const POINTS_PER_UPGRADE := 150
const POINTS_PER_MAX_HP := 100
const POINTS_PER_BOSS := 1000

var time := 0.0
var kills := 0             # regular enemies
var kill_points := 0       # sum of each killed enemy's own "points"
var bosses_killed := 0
var upgrades := 0
var max_hp := 3


func reset(start_max_hp: int) -> void:
	time = 0.0
	kills = 0
	kill_points = 0
	bosses_killed = 0
	upgrades = 0
	max_hp = start_max_hp


func add_kill(data: Dictionary) -> void:
	if data.get("boss", false):
		bosses_killed += 1
	else:
		kills += 1
		kill_points += int(data.get("points", 0))


func time_points() -> int:
	return int(time) * POINTS_PER_SECOND


func upgrade_points() -> int:
	return upgrades * POINTS_PER_UPGRADE


func max_hp_points() -> int:
	return max_hp * POINTS_PER_MAX_HP


func boss_points() -> int:
	return bosses_killed * POINTS_PER_BOSS


func total_points() -> int:
	return kill_points + time_points() + upgrade_points() + max_hp_points() + boss_points()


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