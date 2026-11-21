class_name MG5RunStats
extends RefCounted
## Everything that feeds the final score. Tune the point values here.

const POINTS_PER_BOSS := 2000
const POINTS_PER_COMBO := 50          # per hit of your best combo
const POINTS_PER_DODGE := 40
const POINTS_PER_PERFECT := 160
const POINTS_FOR_CONDITION := 1000    # x average mech condition (0..1)

var time := 0.0
var bosses_defeated := 0
var damage_dealt := 0.0
var best_combo := 0
var dodges := 0
var perfects := 0
var blocks := 0
var condition := 0.0                  # 0..1, filled in when the results are shown


func reset() -> void:
	time = 0.0
	bosses_defeated = 0
	damage_dealt = 0.0
	best_combo = 0
	dodges = 0
	perfects = 0
	blocks = 0
	condition = 0.0


func boss_points() -> int:
	return bosses_defeated * POINTS_PER_BOSS


func damage_points() -> int:
	return int(damage_dealt)


func combo_points() -> int:
	return best_combo * POINTS_PER_COMBO


func dodge_points() -> int:
	return dodges * POINTS_PER_DODGE + perfects * POINTS_PER_PERFECT


func condition_points() -> int:
	return int(condition * POINTS_FOR_CONDITION)


func total_points() -> int:
	return boss_points() + damage_points() + combo_points() + dodge_points() + condition_points()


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
