extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func prepare_move(terrain: String, x := 4, points := 2) -> void:
	game.state.phase = "move"
	game.state.index = 0
	game.state.points = points
	game.state.steps = 0
	game.state.effect = ""
	game.state.players[0].x = x
	game.state.players[0].y = 1
	game.state.terrain = {}
	game.state.monsters = {}
	game.state.monster_health.clear()
	game.state.monster_stats.clear()
	game.state.monster_homes.clear()
	if terrain.is_empty(): return
	var tile: String = game.key(x + 1, 1)
	game.state.terrain[tile] = terrain
	game.state.monsters[tile] = terrain
	game.state.monster_health[tile] = 9
	game.state.monster_stats[tile] = {"max_hp":9, "damage":3}

func run_test() -> void:
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.start_game({}, false)
	game.peers = [1, 0, 0, 0]
	game.set_meta("slot", 0)
	game.state.order = [0, 1, 2, 3]
	game.set_character(0, "elf", "brawler")
	prepare_move("forest")
	var reachable: Dictionary = game.reachable_moves(0)
	check(reachable.has(Vector2i(5, 1)) and not reachable.has(Vector2i(6, 1)), "Movement preview should stop at a monster")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.phase == "encounter" and game.state.points == 1, "Contact must pause movement")
	game.show_game()
	var modal: Node = game.get_node("EncounterDialog")
	var monster_center: Vector2 = game.board_view.tile_rect(Vector2i(5, 1)).get_center()
	check("9/9 HP" in game.board_view._get_tooltip(monster_center), "The board tooltip must show the monster's actual HP")
	check(modal.find_children("*", "Button", true, false).any(func(control): return "Avoid" in control.text and control.tooltip_text.contains("one random card")), "Ordinary encounters must offer Avoid")

	game.perform(1, "fight", {})
	game.perform(0, "end", {})
	check(game.state.encounter.rolls.is_empty() and not game.state_for_seat(1).has("encounter"), "Only the active racer may act on or receive the encounter")
	game.resolve_encounter(0, "fight", 4)
	check(game.state.encounter.health == 4 and game.state.encounter.step == "block", "Elf damage in forest should subtract five HP on a successful attack")
	game.show_game()
	modal = game.get_node("EncounterDialog")
	await process_frame
	var rolling_rect: Rect2 = modal.get_child(0).get_child(0).get_rect()
	var meters := modal.find_children("*", "ProgressBar", true, false)
	check(meters.size() == 2 and meters[1].value == 9, "The health bar should hold its previous value while the attack die rolls")
	await create_timer(1.25).timeout
	check(meters[1].value == 4 and game.state.encounter.rolls[0].damage == 5, "The bar and battle history should show the applied damage after the roll")
	game.resolve_encounter(0, "block", 3)
	check(game.state.players[0].hp == 9 and game.state.encounter.step == "fight", "A failed block should apply the monster's damage")
	game.show_game()
	await create_timer(1.25).timeout
	game.state.players[0].magic = []
	game.state.magic_deck = ["jump"]
	game.resolve_encounter(0, "fight", 6)
	check(game.state.players[0].magic == ["jump"], "Defeating a wolf should grant its reward immediately")
	check(game.state.players[0].hp == 9, "Winning must carry wounds into the rest of the round")
	check(game.state.encounter.has("result") and not game.state.monsters.has("5,1"), "A killing blow must remove the monster before a block")
	game.show_game()
	await process_frame
	modal = game.get_node("EncounterDialog")
	check(modal.get_child(0).get_child(0).get_rect() == rolling_rect, "Winning and non-winning rolls must use the same dialog bounds while the die is moving")
	check(modal.find_children("*", "Button", true, false).is_empty(), "A decisive roll must conceal Continue until the die settles")
	check(game.board_view.game_state.monsters.has("5,1"), "The board must keep showing the monster while the die is moving")
	await create_timer(1.25).timeout
	check(modal.find_children("*", "Button", true, false).any(func(control): return control.text == "Continue"), "Continue should appear after the die settles")
	check(not game.board_view.game_state.monsters.has("5,1"), "The board should reveal the defeated monster after the die settles")
	game.perform(0, "continue_encounter", {})
	check(game.state.phase == "move" and game.state.points == 1, "Finishing combat must restore remaining movement")

	game.set_character(0, "gnome", "wizard")
	prepare_move("forest")
	game.state.players[0].hp = 3
	game.perform(0, "move", {"dx":1, "dy":0})
	game.resolve_encounter(0, "fight", 4)
	check(game.state.encounter.health == 6, "Gnomes should hit for extra damage against a monster with higher current HP")
	game.resolve_encounter(0, "block", 1)
	check(game.state.players[0].hp == 1, "Gnomes should reduce incoming damage by one")
	game.resolve_encounter(0, "fight", 1)
	game.resolve_encounter(0, "block", 1)
	check(game.state.players[0].x == 4 and game.state.players[0].hp == 0, "Regular defeat should retreat one column and leave the racer at zero HP")
	check(game.state.monster_health.get("5,1") == 6, "A surviving monster must retain its wounds")
	game.perform(0, "continue_encounter", {})
	check(game.current_player() == 1 and game.state.players[0].hp == 0, "Continuing after defeat must pass the turn without healing")
	check(game.push_terrain(Vector2i(5, 1)) and game.state.monster_health.get("6,1") == 6, "Pushing terrain with a monster must keep its wounds")

	prepare_move("forest")
	game.state.players[0].hp = 8
	game.state.players[0].rerolls = 2
	game.perform(0, "move", {"dx":1, "dy":0})
	game.show_game()
	game.perform(0, "fight", {})
	game.show_game()
	var pending: Dictionary = game.state.encounter.pending
	check(game.state.encounter.health == 9 and pending.action == "fight", "A roll with a reroll available must wait for confirmation")
	modal = game.get_node("EncounterDialog")
	check(modal.find_children("*", "Label", true, false).any(func(control): return control.text == "Rolling…"), "Rolling a combat die should animate the displayed result")
	game.show_game()
	check(game.get_node("EncounterDialog") == modal, "An identical update must leave the roll animation running")
	game.perform(0, "reroll", {})
	game.perform(0, "reroll", {})
	check(game.state.players[0].rerolls == 1 and pending.rerolled, "Only one token can be spent on the same die")
	game.perform(0, "keep_roll", {})
	check(not game.state.encounter.has("pending") and game.state.encounter.step == "block", "Keeping an attack roll must advance to the block")
	game.perform(0, "block", {})
	check(game.state.encounter.pending.action == "block", "Block dice must support rerolls too")

	game.set_character(0, "human", "brawler")
	prepare_move("forest")
	game.state.players[0].terrain = ["stone"]
	game.state.players[0].magic = ["jump"]
	game.perform(0, "move", {"dx":1, "dy":0})
	game.resolve_encounter(0, "fight", 1)
	check(not game.ENCOUNTERS.can_avoid(game.state.encounter), "A missed attack must still be followed by a block")
	game.resolve_encounter(0, "block", 6)
	check(game.ENCOUNTERS.can_avoid(game.state.encounter) and game.ENCOUNTERS.avoid_target(game.state.encounter) == 5, "A first miss and block leaves a harder option to avoid")
	game.resolve_encounter(0, "avoid", 4)
	check(game.state.players[0].terrain.size() + game.state.players[0].magic.size() == 1, "Failed avoidance should remove exactly one card")
	check(not game.state.encounter_notice.has("tile"), "A forest encounter's public result must hide its location")

	game.set_character(0, "human", "drunkard")
	prepare_move("forest")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.phase == "move", "A drunkard should pass ordinary monsters without an encounter")

	prepare_move("", 47)
	game.state.boss = {"hp":23, "max_hp":23, "damage":6}
	game.state.players[0].hp = 5
	game.state.effect = "horse"
	game.state.points = 0
	game.perform(0, "move", {"dx":2, "dy":1})
	check(game.state.phase == "encounter" and game.state.encounter.monster == "boss", "A knight move and a drunkard must still face the finish boss")
	check(not game.ENCOUNTERS.can_avoid(game.state.encounter), "The final boss must be fought")
	game.resolve_encounter(0, "fight", 6)
	game.resolve_encounter(0, "block", 1)
	check(game.state.boss.hp == 22 and game.state.players[0].x == 46 and game.state.players[0].hp == 0, "The boss retains shared HP and pushes a defeated racer back two columns without healing")

	game.set_character(1, "human", "brawler")
	prepare_move("forest")
	game.state.index = 1
	game.state.players[1].x = 5
	game.state.players[1].y = 1
	game.begin_encounter(1, Vector2i(5, 1))
	game.state.encounter.pending = {"action":"avoid", "value":6, "rerolled":false}
	game.bot_step()
	check(game.state.phase == "move" and game.state.encounter.is_empty(), "One bot tick must confirm a roll and continue out of a finished encounter")

	if failures == 0: print("PASS: combat, healing, bot fights, rerolls, race modifiers, and final boss")
	game.queue_free()
	await process_frame
	await create_timer(0.7).timeout
	quit(int(failures > 0))
