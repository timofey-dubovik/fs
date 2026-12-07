extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game({}, false)
	game.state.order = [0, 1, 2, 3]
	game.state.index = 0
	game.state.phase = "move"
	game.state.effect = ""
	game.state.jumped = false
	game.state.steps = 0
	game.state.points = 1
	game.state.players[0].x = 0
	game.state.players[0].y = 0
	game.state.terrain = {"1,0":"meadow", "2,0":"meadow"}
	var reachable: Dictionary = game.reachable_moves(0)
	if not reachable.has(Vector2i(3, 0)) or reachable.has(Vector2i(4, 0)):
		push_error("Reachability must account for movement points gained from each meadow")
		quit(1)
		return
	game.perform(0, "move", {"dx":1, "dy":0})
	if game.state.players[0].x != 1 or game.state.points != 1 or game.state.phase != "move" or not game.state.last_move_meadow:
		push_error("Entering a meadow with the last point must grant a point and keep the turn active")
		quit(1)
		return
	game.perform(0, "move", {"dx":1, "dy":0})
	game.perform(0, "move", {"dx":-1, "dy":0})
	if game.state.players[0].x != 1 or game.state.points != 1 or not game.state.last_move_meadow:
		push_error("Entering a meadow again must grant its point")
		quit(1)
		return
	game.state.points = 3
	game.perform(0, "move", {"dx":-1, "dy":0})
	if game.state.points != 2 or game.state.last_move_meadow:
		push_error("Leaving a meadow for normal ground must spend one point")
		quit(1)
		return
	game.perform(0, "move", {"dx":1, "dy":0})
	if game.state.points != 2 or not game.state.last_move_meadow:
		push_error("Re-entering the same meadow must refund its entry cost")
		quit(1)
		return
	game.show_game()
	var feedback_found := false
	for item in game.root.find_children("*", "Label", true, false):
		if "✿  +1" in item.text and "Meadow: −1 step +1 bonus" in item.tooltip_text: feedback_found = true
	if not feedback_found:
		push_error("The movement display must explain the meadow refund")
		quit(1)
		return
	game.perform(0, "move", {"dx":-1, "dy":0})
	game.perform(0, "move", {"dx":1, "dy":0})
	if game.state.points != 1 or not game.state.last_move_meadow:
		push_error("Further visits to the same meadow must also refund the entry cost")
		quit(1)
		return
	game.state.players[0].x = 0
	game.state.points = 1
	game.state.effect = "jump"
	game.state.jumped = false
	game.state.terrain = {"1,0":"pit", "2,0":"meadow"}
	reachable = game.reachable_moves(0)
	if not reachable.has(Vector2i(3, 0)):
		push_error("Reachability must include the meadow bonus after a jump")
		quit(1)
		return
	game.perform(0, "move", {"dx":1, "dy":0, "jump":true})
	if game.state.players[0].x != 2 or game.state.points != 1 or not game.state.jumped:
		push_error("Jumping onto a meadow must grant its point")
		quit(1)
		return
	game.state.points = 0
	game.state.terrain["3,0"] = "meadow"
	if not game.movement_option(0, 1, 0).is_empty():
		push_error("A meadow does not allow movement without a point to spend")
		quit(1)
		return
	game.start_game({}, false)
	game.peers = [1, 0, 0, 0]
	game.state.order = [1, 0, 2, 3]
	game.state.index = 0
	game.state.phase = "move"
	game.state.effect = ""
	game.state.jumped = false
	game.state.steps = 0
	game.state.points = 1
	game.state.players[0].terrain = ["meadow"]
	game.state.players[1].x = 0
	game.state.players[1].y = 1
	game.state.terrain = {"1,1":"meadow"}
	game.bot_step()
	if game.state.players[1].x != 1 or game.state.points != 1 or game.state.phase != "move":
		push_error("A bot must continue moving after gaining a meadow point")
		quit(1)
		return
	game.state.players[1].x = 6
	game.state.points = 2
	game.state.terrain = {"7,1":"meadow", "9,1":"swamp", "7,0":"pit", "8,0":"stone", "8,2":"stone"}
	for step in range(3):
		game.bot_step()
	if game.state.players[1].x != 8 or game.state.phase == "move":
		push_error("A bot must hold its ground when an affordable step would take a longer route")
		quit(1)
		return
	print("PASS: meadow movement and preview")
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(0)
