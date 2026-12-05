extends Node

# TokenManager - Global Autoload Singleton
# The game's clock for construction and research is NOT time but TOKENS, and the
# player never sees them: they only see construction and research progress ("x/n").
#   * Minigames report their score here.
#   * Score becomes points; every POINTS_PER_TOKEN points a token is earned.
#   * Each token advances ALL construction and ALL research by 1 step.
# (Resource generation stays on the normal real-time clock.)
# Add to Project > Project Settings > Autoload as "TokenManager".
#
# From a minigame:   TokenManager.add_score("minigame_3", 120)
#
# Construction and research never count steps themselves. They remember
# `tokens_total` when they started, and progress = tokens_total - start. Tokens earned
# while the city is not loaded (i.e. inside a minigame) are therefore never missed.
#
# Tokens are not logged anywhere: they are used up the moment they appear, and a history
# would only make the save file grow. The save keeps two numbers, which never grow.

## A token was earned. `total_tokens` is the new lifetime total.
signal token_earned(total_tokens: int, source: String)

# ---- tuning ----
## Points that make one token.
const POINTS_PER_TOKEN := 100.0
## Points gained per 1 unit of a minigame's own score (these are first guesses).
const POINTS_PER_SCORE := {
	"minigame_1": 0.1,
	"minigame_2": 0.1,
	"minigame_3": 0.05,
	"minigame_4": 0.05,
	"minigame_5": 0.1,
}
## Used for any minigame that is not listed above.
const DEFAULT_POINTS_PER_SCORE := 0.1

## Progress toward the next token.
var points: float = 0.0
## Tokens earned so far. This is the game's clock.
var tokens_total: int = 0


func _unhandled_input(event: InputEvent) -> void:
	# Debug builds only: F9 grants one token, so construction and research can be tested
	# without playing a minigame first.
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F9:
		grant_tokens(1, "debug")
		print("TokenManager: debug token granted (total %d)" % tokens_total)


# ============================================
# EARNING
# ============================================

## Minigames call this with their own score (can be called every time the score grows).
func add_score(minigame_id: String, score: float) -> void:
	if score <= 0.0:
		return
	var factor: float = float(POINTS_PER_SCORE.get(minigame_id, DEFAULT_POINTS_PER_SCORE))
	add_points(score * factor, minigame_id)


func add_points(amount: float, source: String = "") -> void:
	if amount <= 0.0:
		return
	points += amount
	var earned := 0
	while points >= POINTS_PER_TOKEN:
		points -= POINTS_PER_TOKEN
		earned += 1
		tokens_total += 1
	# Emitted after the totals are final, once per token
	for i in earned:
		token_earned.emit(tokens_total - earned + 1 + i, source)


## Gives whole tokens directly (debug, rewards).
func grant_tokens(count: int, source: String = "reward") -> void:
	add_points(POINTS_PER_TOKEN * count, source)


# ============================================
# SAVE / LOAD (stored inside the main game save by SaveManager)
# ============================================

## Just the two numbers progress depends on.
func get_save_data() -> Dictionary:
	return {"points": points, "tokens_total": tokens_total}


func load_save_data(data: Dictionary) -> void:
	points = float(data.get("points", 0.0))
	tokens_total = int(data.get("tokens_total", 0))


func reset_tokens() -> void:
	points = 0.0
	tokens_total = 0
