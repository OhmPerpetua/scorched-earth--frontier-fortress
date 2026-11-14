class_name MG3UpgradeCard
extends Button
## One of the three choices on the level-up screen (UpgradeCard.tscn).


func show_option(opt: Dictionary, index: int) -> void:
	%TagLabel.text = str(opt["tag"])
	%NameLabel.text = str(opt["name"])
	%DescLabel.text = str(opt["desc"])
	%HintLabel.text = "[%d]" % (index + 1)
	visible = true
