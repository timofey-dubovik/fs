extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func prepare_move(terrain: String, points: int) -> void:
	game.state.phase = "move"
	game.state.index = 0
	game.state.points = points
	game.state.steps = 0
	game.state.terrain = {"5,1":terrain}
	game.state.monsters = {"5,1":terrain}
	game.state.monster_health.clear()
	game.state.players[0].x = 4
	game.state.players[0].y = 1
	game.state.players[0].terrain = ["stone"]
	game.state.players[0].magic = ["haste"]
	game.state.magic_deck = ["jump", "slow"]

func has_button(caption: String) -> bool:
	var modal = game.get_node_or_null("EncounterDialog")
	return modal != null and modal.find_children("*", "Button", true, false).any(func(button): return button.text == caption)

func check_combat_roll(action: String) -> void:
	var modal = game.get_node("EncounterDialog")
	var rolling: Array = modal.find_children("*", "Label", true, false).filter(func(label): return label.text == "Rolling…")
	var buttons: Array = modal.find_children("*", "Button", true, false)
	check(rolling.size() == 1 and buttons.all(func(button): return button.disabled), action + " must show an animated die and lock the choices until it lands")
	game.show_game()
	check(game.get_node("EncounterDialog") == modal, "An unchanged state update must preserve the roll animation")

func run_test() -> void:
	seed(2824)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game()
	game.peers = [1, 0, 0, 0]
	game.set_meta("slot", 0)
	game.state.order = [0, 1, 2, 3]

	prepare_move("forest", 2)
	var reachable: Dictionary = game.reachable_moves(0)
	check(reachable.has(Vector2i(5, 1)) and not reachable.has(Vector2i(6, 1)), "Movement preview should stop at a monster")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.phase == "encounter" and game.state.points == 1, "Moving onto a monster must pause movement")
	game.show_game()
	check(has_button("Avoid") and has_button("Fight"), "Initial encounter must offer both choices")
	var initial_modal = game.get_node("EncounterDialog")
	check(initial_modal.find_child("CombatDie", true, false) == null, "The first choice must hide the combat panel")
	check(initial_modal.find_child("MonsterHearts", true, false).remaining == 2, "A 4+ monster should show two hearts before fighting")
	check(initial_modal.find_children("*", "Label", true, false).any(func(label): return "Avoid succeeds on 4+" in label.text), "The initial Avoid target must be visible in the hint")
	var monster_center: Vector2 = game.board_view.tile_rect(Vector2i(5, 1)).get_center()
	check("Briar Wolf" in game.board_view._get_tooltip(monster_center) and "2/2 HP" in game.board_view._get_tooltip(monster_center), "Monster tile should show its name and health before entering")
	await process_frame
	game.perform(1, "fight", {})
	game.perform(0, "end", {})
	check(game.state.encounter.rolls.is_empty(), "Only the active racer may respond, and End Turn must wait")
	check(not game.state_for_seat(1).has("encounter"), "Other racers must not receive the encounter's private position")
	game.resolve_encounter(0, "fight", 3)
	game.show_game()
	check_combat_roll("Fight")
	var racer_hearts = game.get_node("EncounterDialog").find_child("RacerHearts", true, false)
	check(racer_hearts.remaining == 3, "A miss must remove a heart only after the die lands")
	await create_timer(0.95).timeout
	check(racer_hearts.remaining == 2, "A missed roll removes one racer heart")
	check(has_button("Avoid") and has_button("Fight"), "Both choices must still be available after a first miss")
	check(game.get_node("EncounterDialog").find_children("*", "Label", true, false).any(func(label): return "Avoid succeeds on 5+" in label.text), "A first miss should increase the visible avoidance target")
	game.resolve_encounter(0, "avoid", 4)
	game.show_game()
	check_combat_roll("Avoid")
	await create_timer(0.95).timeout
	check(has_button("Continue") and game.state.encounter.avoid_roll == 4, "The modal must retain the Avoid roll and outcome")
	check(not game.state_for_seat(1).has("encounter"), "Other racers must not see the destroyed card")
	var forest_notice: Dictionary = game.state_for_seat(1).encounter_notice
	check(not forest_notice.has("tile") and forest_notice.text == "Fred failed to avoid the monster", "Spectators should see the outcome without the hidden forest location")
	var modal = game.get_node("EncounterDialog")
	var labels: Array = modal.find_children("*", "Label", true, false).map(func(label): return label.text)
	check("Avoid roll 2 · 5+" in labels and "4 · Caught" in labels and not "3 · Miss" in labels, "The modal must show the latest roll and its sequence number")
	check(modal.find_children("CombatDie", "Control", true, false).size() == 1, "The modal must show exactly one die")
	check(modal.find_child("RacerHearts", true, false).remaining == 1, "A failed Avoid must remove one racer heart")
	var continue_button: Button = modal.find_children("*", "Button", true, false)[0]
	check(continue_button.get_theme_stylebox("focus") is StyleBoxEmpty and continue_button.has_focus(), "Continue must keep keyboard focus without the default outline")
	continue_button.pressed.emit()
	check(not game.has_node("EncounterDialog"), "Continue must close the modal and restore the race controls")
	var remaining: Array = game.state.players[0].terrain + game.state.players[0].magic
	check(remaining.size() == 1, "A failed Avoid must destroy exactly one card across both hands")
	check(game.state.phase == "move" and game.state.players[0].x == 5 and game.state.monsters.has("5,1"), "Avoid must keep the racer and monster on the tile")

	for misses in range(3):
		prepare_move("wasteland", 3)
		game.perform(0, "move", {"dx":1, "dy":0})
		for attempt in range(misses):
			game.resolve_encounter(0, "fight", 4)
		if misses == 2:
			game.show_game()
			check(not has_button("Avoid") and has_button("Fight"), "The third roll must be mandatory")
			game.perform(0, "avoid", {})
			check(game.state.encounter.rolls.size() == 2, "The authority must reject an Avoid after two misses")
		game.resolve_encounter(0, "fight", 5)
		check(game.state.phase == "encounter" and game.state.encounter.rolls.size() == misses + 1, "Winning must retain the complete fight history until Continue")
		if misses == 2:
			game.show_game()
			check_combat_roll("Winning strike")
			await create_timer(1.2).timeout
			check(has_button("Continue"), "The winning strike must reveal the result after the die lands")
		game.perform(0, "continue_encounter", {})
		check(game.state.phase == "move" and not game.state.monsters.has("5,1"), "Any successful fight roll must defeat the monster")
		check(game.state.players[0].magic == ["haste", "slow", "jump"], "Ash Golem must grant two magic cards")

	prepare_move("forest", 4)
	game.state.terrain["4,1"] = "cracked_ice"
	game.perform(0, "move", {"dx":1, "dy":0})
	for attempt in range(3):
		game.resolve_encounter(0, "fight", 1)
	game.perform(0, "continue_encounter", {})
	check(game.state.players[0].x == 3 and game.state.players[0].y == 1, "A blocked left tile should fall back to the closest valid tile toward the start")
	check(game.state.encounter_notice.text == "Fred was pushed back", "The retreat should publish a public outcome")
	check(game.state.phase == "move" and game.state.points == 3 and game.state.monsters.has("5,1"), "Retreat must preserve remaining movement and leave the monster")
	game.perform(0, "move", {"dx":-1, "dy":0})
	check(game.state.players[0].x == 2, "The racer must be able to spend the remaining movement after retreat")
	for entry in [Vector2i.DOWN, Vector2i.LEFT]:
		prepare_move("forest", 4)
		game.state.players[0].x = 5 - entry.x
		game.state.players[0].y = 1 - entry.y
		game.perform(0, "move", {"dx":entry.x, "dy":entry.y})
		for attempt in range(3):
			game.resolve_encounter(0, "fight", 1)
		game.perform(0, "continue_encounter", {})
		check(game.state.players[0].x == 4 and game.state.players[0].y == 1, "Retreat must go left even after entering from a different direction")
	game.state.terrain = {"0,0":"stone", "0,1":"stone", "0,2":"stone", "0,3":"stone"}
	check(game.retreat_tile(Vector2i(1, 1)).x == -1, "Retreat must not move sideways or forward when there are no valid tiles to the left")

	prepare_move("quicksand", 1)
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.phase == "encounter" and game.state.points == 0, "A monster encounter must happen even when movement runs out")
	game.resolve_encounter(0, "fight", 4)
	check(game.state.encounter.health == 1 and not game.state.encounter.has("result"), "A 4+ monster must survive its first hit")
	game.resolve_encounter(0, "fight", 4)
	check(game.current_player() == 0 and game.state.encounter.has("result"), "A zero-point racer must still see the final result before the turn ends")
	game.perform(0, "continue_encounter", {})
	check(game.current_player() == 1 and "bridge" in game.state.players[0].terrain, "A zero-point fight must grant its reward before advancing the turn")
	game.set_meta("slot", 1)
	game.show_game()
	var board = game.board_view
	check(board.combat_notice.get("tile") == Vector2i(5, 1) and board.combat_notice.get("text") == "Fred won the fight", "Spectators should see wins above the original encounter tile")
	var notice_start: float = board.combat_notice_started
	await process_frame
	game.show_game()
	check(board.combat_notice_started == notice_start, "Duplicate state updates should not restart an outcome popup")
	board.elapsed = notice_start + board.COMBAT_NOTICE_DURATION + 0.1
	board.overlay.queue_redraw()
	await process_frame
	await process_frame
	check(board.combat_notice.is_empty(), "The outcome popup should expire")
	game.set_meta("slot", 0)

	prepare_move("swamp", 5)
	game.perform(0, "move", {"dx":1, "dy":0})
	game.show_game()
	game.resolve_encounter(0, "avoid", 6)
	game.show_game()
	check_combat_roll("Direct Avoid")
	check(game.get_node("EncounterDialog").find_child("RacerHearts", true, false) == null, "Direct Avoid must use a compact result without the fight panel")
	await create_timer(0.95).timeout
	check(game.state.encounter_notice.text == "Fred avoided the monster", "Successful Avoid should publish a public outcome")
	game.perform(0, "continue_encounter", {})

	prepare_move("meadow", 4)
	game.state.terrain_deck = ["marsh"]
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.encounter.health == 2, "A 3+ monster should start with two hit points")
	game.show_game()
	game.resolve_encounter(0, "fight", 3)
	check(game.state.encounter.health == 1 and not game.state.encounter.has("result"), "The first successful roll should wound an easy monster")
	game.show_game()
	var monster_hearts = game.get_node("EncounterDialog").find_child("MonsterHearts", true, false)
	check(monster_hearts.total == 2 and monster_hearts.remaining == 2, "The modal should show two monster hearts until the die lands")
	await create_timer(1.0).timeout
	check(monster_hearts.remaining == 1, "A hit must remove one monster heart")
	check(game.state.players[0].terrain == ["stone"], "A wound must not grant the defeat reward")
	game.perform(0, "avoid", {})
	check(not game.state.encounter.has("avoid_roll"), "Avoid after the first roll is allowed only after a miss")
	game.resolve_encounter(0, "fight", 3)
	check(not game.state.monsters.has("5,1") and game.state.players[0].terrain == ["stone", "marsh"], "The second hit must defeat an easy monster and award the reward once")
	game.perform(0, "continue_encounter", {})

	prepare_move("marsh", 7)
	game.perform(0, "move", {"dx":1, "dy":0})
	for roll in [3, 2, 1]:
		game.resolve_encounter(0, "fight", roll)
	game.perform(0, "continue_encounter", {})
	check(game.state.players[0].x == 4 and game.state.monster_health.get("5,1") == 1, "An unfinished fight must retreat and leave the monster wounded")
	check(game.push_terrain(Vector2i(5, 1)) and game.state.monster_health.get("6,1") == 1, "Moving an occupied monster tile must preserve its damage")
	game.perform(0, "move", {"dx":1, "dy":0})
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.encounter.health == 1, "Damage must persist into the next encounter")
	game.resolve_encounter(0, "fight", 3)
	check(not game.state.monsters.has("6,1") and not game.state.monster_health.has("6,1"), "The last hit must remove the monster and its damage record")
	game.perform(0, "continue_encounter", {})

	prepare_move("wasteland", 3)
	game.state.monsters.clear()
	game.state.terrain = {"5,0":"wasteland", "5,1":"wasteland", "5,2":"wasteland", "5,3":"wasteland", "35,1":"wasteland"}
	for attempt in range(100):
		game.spawn_monster(0)
	check(game.state.monsters.size() == 4 and not game.state.monsters.has("35,1"), "Spawns must stay near the racer who ended the turn")
	game.state.players[0].x = 34
	for attempt in range(100):
		game.spawn_monster(0)
	check(game.state.monsters.size() == 5 and game.state.monsters.has("35,1"), "Monsters near the start must not prevent a spawn near a racer farther ahead")
	check(game.monster_spawn_chance("wasteland", 35) == 58 and game.monster_spawn_chance("wasteland", 33) == 38, "Tiles ahead of a nearby racer must get a 20 percentage point spawn bonus")
	var original_monsters: Dictionary = game.state.monsters.duplicate()
	game.state.round += 12
	for player in game.state.players:
		player.x = 34
	for attempt in range(100):
		game.spawn_monster(0)
	check(game.state.monsters == original_monsters, "Monsters must survive elapsed rounds and racers leaving the area")

	if failures == 0: print("PASS: Monster spawns, fight rolls, Avoid, and retreat")
	game.queue_free()
	await process_frame
	await create_timer(0.7).timeout
	quit(1 if failures > 0 else 0)
