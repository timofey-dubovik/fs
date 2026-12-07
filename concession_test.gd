extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game({}, false)
	game.concede_race()
	if not game.state.is_empty() or game.notice != "Run ended. You lost.":
		push_error("Solo end run did not return to the menu as a loss")
		quit(1)
		return
	game.peers = [1, 0]
	game.start_game({}, false)
	game.peers = [1, 0]
	game.state.order = [0, 1]
	game.state.players[1].conceded = true
	game.state.phase = "terrain"
	game.state.index = 1
	var position: int = game.state.players[1].x
	game.bot_step()
	if game.state.phase != "magic" or game.state.index != 0:
		push_error("Conceded player did not skip terrain turn")
		quit(1)
		return
	game.state.phase = "magic"
	game.state.index = 1
	game.bot_step()
	if game.state.players[1].x != position or game.state.phase != "terrain":
		push_error("Conceded player was allowed to race")
		quit(1)
		return
	print("PASS: solo exit and conceded turns")
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(0)
