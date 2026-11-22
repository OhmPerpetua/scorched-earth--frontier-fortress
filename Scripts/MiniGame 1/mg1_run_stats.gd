class_name MG1RunStats
extends RefCounted
## Everything that feeds the final score. Tune the point values here.

const POINTS_PER_SECOND := 1
const ACCURACY_BONUS := 500        # x accuracy (0..1); needs at least MIN_SHOTS shots
const MIN_SHOTS := 10
const MULTI_KILL_BONUS := 5        # a blast that kills n monsters earns 5 * n * (n - 1) extra

var time := 0.0
var kills := 0
var kill_points := 0
var multi_points := 0
var best_multi := 0
var shots := 0
var shots_hit := 0                 # shots whose blast damaged at least one monster
var escaped := 0


func reset() -> void:
	time = 0.0
	kills = 0
	kill_points = 0
	multi_points = 0
	best_multi = 0
	shots = 0
	shots_hit = 0
	escaped = 0


## Called once per blast. kills_in_blast = monsters killed, gained = their points.
func add_blast(kills_in_blast: int, gained: int, damaged_any: bool) -> int:
	shots_hit += 1 if damaged_any else 0
	kills += kills_in_blast
	kill_points += gained
	var bonus := 0
	if kills_in_blast >= 2:
		bonus = MULTI_KILL_BONUS * kills_in_blast * (kills_in_blast - 1)
	multi_points += bonus
	best_multi = maxi(best_multi, kills_in_blast)
	return bonus


func accuracy() -> float:
	return float(shots_hit) / float(shots) if shots > 0 else 0.0


func accuracy_points() -> int:
	return int(accuracy() * ACCURACY_BONUS) if shots >= MIN_SHOTS else 0


func time_points() -> int:
	return int(time) * POINTS_PER_SECOND


## Drives difficulty and the live HUD score (time / accuracy bonuses only count at the end).
func combat_score() -> int:
	return kill_points + multi_points


func total_points() -> int:
	return combat_score() + accuracy_points() + time_points()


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
