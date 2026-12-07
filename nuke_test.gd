extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game({}, false)
	game.peers = [1, 0, 0, 0]
	game.set_meta("slot", 0)
	game.state.order = [0, 1, 2, 3]
	game.state.phase = "magic"
	game.state.players[0].x = 0
	game.state.players[0].y = 0
	game.state.players[0].terrain = ["forest", "marsh", "bridge"]
	game.state.players[0].magic = ["nuke"]
	game.state.players[0].mana = 3
	game.state.terrain = {"1,1":"stone", "2,1":"pit", "3,1":"quicksand", "4,1":"cracked_ice", "7,0":"meadow"}

	check(game.RUN_RULES.defaults().magic.nuke.copies == 1, "Nuke should have one copy in the default deck")
	check(not game.RUN_RULES.defaults().terrain.has("wasteland"), "Wasteland must not be a terrain card")
	game.state.players[0].terrain.append("wasteland")
	check(not game.place(0, "wasteland", 8, 0), "Wasteland must only be created with Nuke")
	game.state.players[0].terrain.erase("wasteland")
	check(game.place(0, "forest", 1, 2), "Expected a forest to cover four tiles")
	check(not game.place(0, "marsh", 1, 1), "Terrain cards must respect replacement exceptions")
	check(game.place(0, "marsh", 7, 0), "A terrain card should replace another terrain")
	check(game.place(0, "bridge", 2, 1), "Bridges must still cover a pit")

	game.choose_magic("nuke", 0)
	check(game.board_view.spell_tiles.has(Vector2i(1, 2)), "Nuke should highlight a forest tile")
	check(game.board_view.spell_tiles.has(Vector2i(1, 0)), "Nuke should highlight open ground")
	check(game.board_view.spell_tiles.size() == game.BOARD.COLUMNS * game.BOARD.LANES, "Nuke should highlight every tile")
	for tile in [Vector2i(-1, 0), Vector2i(50, 0), Vector2i(1, 4)]:
		game.perform(0, "roll", {"effect":"nuke", "x":tile.x, "y":tile.y})
		check(game.state.phase == "magic" and "nuke" in game.state.players[0].magic, "An invalid Nuke must leave the card in hand")
	game.perform(0, "roll", {"effect":"nuke", "x":"invalid", "y":0})
	check(game.state.phase == "magic" and "nuke" in game.state.players[0].magic, "Malformed coordinates must not select the start")

	game.board_view.tile_clicked.emit(1, 2)
	check(game.state.phase == "move" and game.state.terrain.get("1,2") == "wasteland", "Clicking a valid Nuke target must create Wasteland and roll")
	check(game.state.magic_discard.count("nuke") == 1, "A successful Nuke must consume exactly one card")
	check(game.state.terrain.get("2,2") == "forest", "Nuke must affect a single tile of a forest")
	check(game.push_terrain(Vector2i(2, 2)), "Telekinesis should still move a partial forest")
	check(game.state.terrain.get("3,2") == "forest" and not game.state.terrain.has("2,2"), "Telekinesis must translate the remaining tiles")
	check(game.BOARD.push_source(game.state, Vector2i(3, 2)).size() == 3, "The translated forest must retain its three-tile footprint")

	game.state.players[0].x = 0
	game.state.players[0].y = 2
	game.state.points = 1
	check(game.movement_option(0, 1, 0).is_empty(), "One point should be insufficient to enter Wasteland")
	check(not game.reachable_moves(0).has(Vector2i(1, 2)), "Reachability must respect the Wasteland cost")
	game.state.points = 3
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.players[0].x == 1 and game.state.points == 1, "Entering Wasteland must spend two points")

	game.state.terrain["2,1"] = "pit"
	game.state.boss.hp = 0
	for tile in [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1), Vector2i(0, 1), Vector2i(49, 0)]:
		game.state.phase = "magic"
		game.state.players[0].magic = ["nuke"]
		game.state.players[0].mana = 3
		game.perform(0, "roll", {"effect":"nuke", "x":tile.x, "y":tile.y})
		check(game.state.phase == "move" and game.state.terrain.get(game.key(tile.x, tile.y)) == "wasteland", "Nuke should replace the terrain at %s" % tile)
		var direction := Vector2i.LEFT if tile.x == 0 else Vector2i.RIGHT
		var step: Dictionary = game.track_step(tile - direction, direction, false)
		check(step.get("cost") == 2, "The nuked tile should be passable for two points")
	check(game.state.players[1].x == 0 and game.state.players[1].y == 1, "Nuke must leave the racer on an occupied target in place")

	if failures == 0: print("PASS: Nuke targeting, replacement, and movement")
	game.queue_free()
	await process_frame
	await create_timer(0.7).timeout
	quit(1 if failures > 0 else 0)
