extends Building

# Trading Post
# Swaps one resource for another at a bad rate. The trades are listed under
# "trades" in buildings_data.json:
#   {"give": {"iron_ore": 100}, "get": {"water": 40}}
# The selection panel has a single "Trade" button. It opens the full trade menu
# (TradeMenu in GameUIController.tscn), which shows every trade as a tile.


func get_trades() -> Array:
	return definition.get("trades", [])


func get_actions() -> Array:
	if state != BuildingState.ACTIVE or get_trades().is_empty():
		return []
	return [{"text": "Trade", "enabled": true}]


func perform_action(index: int) -> void:
	if index != 0 or state != BuildingState.ACTIVE or get_trades().is_empty():
		return
	var menu := get_tree().get_first_node_in_group("trade_menu")
	if menu:
		menu.open(self)


# Called by the trade menu when a tile's button is pressed.
func execute_trade(trade_index: int) -> bool:
	if state != BuildingState.ACTIVE:
		return false
	var trades := get_trades()
	if trade_index < 0 or trade_index >= trades.size():
		return false
	var trade: Dictionary = trades[trade_index]
	if ResourceManager.spend(trade.get("give", {})):
		ResourceManager.add_multiple(trade.get("get", {}))
		return true
	return false


func get_status_text() -> String:
	if state != BuildingState.ACTIVE or get_trades().is_empty():
		return ""
	return "%d trades" % get_trades().size()
