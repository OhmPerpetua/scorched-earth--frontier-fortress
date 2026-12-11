extends Building

# Trading Post
# Swaps one resource for another at a bad rate. The trades are listed under
# "trades" in buildings_data.json:
#   {"give": {"iron_ore": 100}, "get": {"water": 40}}
# Two buttons in the selection panel: do the current trade / show the next one.

var _trade_index: int = 0


func _get_trades() -> Array:
	return definition.get("trades", [])


func _current_trade() -> Dictionary:
	var trades := _get_trades()
	if trades.is_empty():
		return {}
	return trades[clampi(_trade_index, 0, trades.size() - 1)]


func get_actions() -> Array:
	if state != BuildingState.ACTIVE:
		return []
	var trade := _current_trade()
	if trade.is_empty():
		return []
	var give: Dictionary = trade.get("give", {})
	var received: Dictionary = trade.get("get", {})
	return [
		{
			"text": "Trade: %s -> %s" % [BuildingEffects.format_cost(give), BuildingEffects.format_cost(received)],
			"enabled": ResourceManager.can_afford(give)
		},
		{"text": "Next trade", "enabled": _get_trades().size() > 1}
	]


func perform_action(index: int) -> void:
	if state != BuildingState.ACTIVE:
		return
	var trades := _get_trades()
	if trades.is_empty():
		return
	if index == 1:
		_trade_index = (_trade_index + 1) % trades.size()
		return
	var trade := _current_trade()
	if ResourceManager.spend(trade.get("give", {})):
		ResourceManager.add_multiple(trade.get("get", {}))


func get_status_text() -> String:
	if state != BuildingState.ACTIVE or _get_trades().is_empty():
		return ""
	return "Trade %d/%d" % [_trade_index + 1, _get_trades().size()]
