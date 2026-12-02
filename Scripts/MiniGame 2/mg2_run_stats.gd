class_name MG2RunStats
extends RefCounted
## Everything that feeds the final score. Kill points come from the player (shotgun 10,
## knife 25); surviving adds a little on top.

const POINTS_PER_SECOND := 1

var time := 0.0
var shotgun_kills := 0
var knife_kills := 0
var shotgun_points := 0
var knife_points := 0


func reset() -> void:
	time = 0.0
	shotgun_kills = 0
	knife_kills = 0
	shotgun_points = 0
	knife_points = 0


func add_kill(weapon: String, points: int) -> void:
	if weapon == "knife":
		knife_kills += 1
		knife_points += points
	else:
		shotgun_kills += 1
		shotgun_points += points


func kills() -> int:
	return shotgun_kills + knife_kills


func kill_points() -> int:
	return shotgun_points + knife_points


func time_points() -> int:
	return int(time) * POINTS_PER_SECOND


func total_points() -> int:
	return kill_points() + time_points()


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
