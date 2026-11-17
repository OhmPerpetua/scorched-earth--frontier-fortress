class_name MG4Stage
extends Node2D
## A stage = a timeline of Waves (its children) followed by a boss.
## Build one by duplicating a Stage scene: add/move MG4Wave children and set their
## start_time. When `duration` seconds pass, waves stop and the boss is called in.

signal finished

@export var stage_name := "Stage"
@export var duration := 180.0              ## seconds of normal flying before the boss
@export var boss_scene: PackedScene
@export var scroll_speed := 150.0          ## how fast the grass scrolls

var elapsed := 0.0

var _waves: Array[MG4Wave] = []
var _next := 0
var _done := false
var _game


func _ready() -> void:
	var guide := get_node_or_null("PlayfieldGuide")
	if guide != null:
		guide.visible = false              # editor-only helper rectangle
	for c in get_children():
		var w := c as MG4Wave
		if w != null:
			_waves.append(w)
	_waves.sort_custom(func(a, b): return a.start_time < b.start_time)
	set_process(false)


func begin(p_game) -> void:
	_game = p_game
	elapsed = 0.0
	_next = 0
	_done = false
	set_process(true)


func _process(delta: float) -> void:
	elapsed += delta
	while _next < _waves.size() and elapsed >= _waves[_next].start_time:
		_waves[_next].begin(_game)
		_next += 1
	if elapsed >= duration and not _done:
		_done = true
		for w in _waves:
			w.cancel()
		finished.emit()
		set_process(false)
