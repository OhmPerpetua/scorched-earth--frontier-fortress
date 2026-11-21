class_name MG5Attack
extends Node
## One thing a boss can do. Add these as children of the boss's "Attacks" node.
##
## Timeline: telegraph (wind-up, the HUD flashes the lane) -> strike (impact lands partway
## through) -> recover (the boss is open: counter-hits do bonus damage).
## Colours on the HUD: red = normal, purple = unblockable (dodge it!), orange = undodgeable (block it!).

const LEFT := 0
const CENTER := 1
const RIGHT := 2

@export var attack_name := "Swipe"
@export_enum("Left", "Center", "Right") var lane := 0      ## which side of you it comes down; lean the OTHER way (Q / O) to dodge
@export_enum("Face", "Left vine", "Right vine") var limb := 0   ## which part of the boss animates the attack
@export_enum("Head", "Core", "Arm (by lane)") var target := 0   ## body part that takes the damage if it lands
@export var damage := 14.0
@export var telegraph_time := 0.85
@export var strike_time := 0.18
@export var recover_time := 0.9
@export var hits := 1                       ## strikes in a row (each re-telegraphs briefly)
@export var hit_gap := 0.35
@export var unblockable := false            ## blocking does not help - dodge it
@export var undodgeable := false            ## leaning doesn't avoid it - guard
@export var weight := 1.0                   ## how often the boss picks it
@export_range(1, 3) var min_phase := 1      ## boss phase it unlocks in
