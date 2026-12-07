extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game({}, false)
	game.state.players[0].x = 0
	game.state.players[0].y = 0
	game.state.points = 6
	game.state.effect = ""
	game.state.jumped = false
	var range_tiles: Dictionary = game.reachable_moves(0)
	if not range_tiles.has(Vector2i(6, 0)) or range_tiles.has(Vector2i(7, 0)):
		push_error("Movement range must show the farthest tile within the roll.")
		quit(1)
		return
	game.state.terrain = {"1,0":"quicksand", "0,1":"stone"}
	range_tiles = game.reachable_moves(0)
	if not range_tiles.has(Vector2i(1, 0)) or range_tiles.has(Vector2i(2, 0)):
		push_error("Movement range must stop at quicksand.")
		quit(1)
		return
	game.state.terrain = {"1,0":"pit", "0,1":"stone"}
	game.state.effect = "jump"
	range_tiles = game.reachable_moves(0)
	if not range_tiles.has(Vector2i(2, 0)) or range_tiles.has(Vector2i(1, 0)):
		push_error("Movement range must include a legal jump over a pit.")
		quit(1)
		return
	game.start_game({}, false)
	# A Slow penalty can reduce Jump's roll to zero; the player must see it.
	game.state.order = [0, 1, 2, 3]
	game.state.index = 0
	game.state.phase = "magic"
	game.state.players[0].magic = ["jump"]
	game.state.players[0].slow = 20
	game.perform(0, "roll", {"effect":"jump"})
	if game.state.phase != "move" or game.state.index != 0 or game.state.points != 0 or not "Slow" in game.state.message:
		push_error("A zero-point Jump roll must remain visible to the player.")
		quit(1)
		return
	game.perform(0, "end", {})
	if game.state.index != 1:
		push_error("Ending a zero-point turn must advance to the next player.")
		quit(1)
		return
	game.start_game()
	var slot: int = game.peers.find(1)
	game.perform(slot, "character", {"race":"gnome", "specialty":"brawler"})
	game.perform(slot, "guess", {"value": 50})
	var steps := 0
	while game.state.phase != "won" and steps < 5000:
		if game.state.phase == "guess":
			if not game.state.guesses.has(str(slot)) and slot in game.state.guess_group:
				game.perform(slot, "guess", {"value": randi_range(1, 100)})
			else: game.resolve_guesses()
		elif game.state.phase == "reveal":
			game.advance_guess_reveal()
		elif game.state.phase == "standings":
			game.state.phase = "terrain"
			game.state.index = 0
		elif game.current_player() == slot:
			if game.state.phase == "terrain": game.perform(slot, "skip", {})
			elif game.state.phase == "magic": game.perform(slot, "roll", {"effect":""})
			elif game.state.phase == "encounter":
				game.perform(slot, "continue_encounter" if game.state.encounter.has("result") else game.state.encounter.step, {})
			elif game.state.phase == "move":
				var player = game.state.players[slot]
				var path = game.bot_path(player.x, player.y)
				if path.is_empty(): game.perform(slot, "end", {})
				else:
					var d = path[0] - Vector2i(player.x, player.y)
					var before := Vector2i(player.x, player.y)
					game.perform(slot, "move", {"dx":d.x, "dy":d.y})
					if game.state.phase == "move" and Vector2i(player.x, player.y) == before: game.perform(slot, "end", {})
		else: game.bot_step()
		steps += 1
	print("SMOKE RESULT: ", game.state.phase, " after ", steps, " actions")
	var result := 0 if game.state.phase == "won" else 1
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(result)
