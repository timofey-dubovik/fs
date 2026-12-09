extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func reset_race(race: String, specialty: String) -> void:
	game.start_game({}, false)
	game.peers = [1, 0, 0, 0]
	game.set_meta("slot", 0)
	game.state.order = [0, 1, 2, 3]
	game.set_character(0, race, specialty)
	game.start_magic_turn()

func run_test() -> void:
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	check_spells()
	check_spell_costs()
	check_terrain()
	check_characters()
	check_patrol_and_event()
	check_end_of_round_spawns()
	check_drag_preview()
	await check_card_actions()
	await check_board_layout()
	if failures == 0: print("PASS: mana, cards, fog, terrain, abilities, patrols, and catch-up events")
	game.queue_free()
	await process_frame
	await create_timer(0.7).timeout
	quit(int(failures > 0))

func check_spells() -> void:
	reset_race("human", "wizard")
	var player: Dictionary = game.state.players[0]
	player.magic = ["jump", "horse", "wormhole"]
	game.perform(0, "discard_magic", {"card":"jump"})
	check(player.rerolls == 1 and player.mana == 4, "Discarding a spell should add a token without using mana")
	game.perform(0, "roll", {"effect":"horse"})
	check(player.mana == 3 and player.rerolls == 1 and game.state.rolls[0].is_empty() and game.state.points == 0, "Horse must skip the roll, cost one mana, and keep rerolls")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(player.x == 0, "Horse must reject an ordinary step")
	game.state.terrain = {"1,0":"stone", "1,1":"pit"}
	game.perform(0, "move", {"dx":2, "dy":1})
	check(player.x == 2 and player.y == 1 and game.state.index == 1, "Horse must leap over obstacles and end after one move")

	reset_race("human", "wizard")
	player = game.state.players[0]
	player.x = 10
	player.magic = ["wormhole", "agility"]
	game.perform(0, "discard_magic", {"card":"agility"})
	game.perform(0, "roll", {"effect":"wormhole", "x":11, "y":0})
	var exit: Vector2i = game.state.portal_exits["11,0"]
	var snapshot: Dictionary = game.state_for_seat(0)
	check(player.mana == 1 and snapshot.portals.size() == 1 and not snapshot.has("portal_exits"), "Wormhole costs three mana and hides its exit from every seat")
	check(exit != Vector2i(11, 0) and exit.x >= 8 and exit.x <= 16 and exit.y in range(4), "The exit must be three columns back to five ahead, in any lane")
	game.perform(0, "reroll_movement", {"die":0})
	game.perform(0, "reroll_movement", {"die":0})
	check(player.rerolls == 0 and game.state.movement_rerolled == [0], "A movement die can be replaced before moving")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(Vector2i(player.x, player.y) == exit and game.state_for_seat(0).portals.size() == 2, "Entering the portal should reveal and teleport to the exit")
	check(game.RACE_BOARD.portal_arrival(game.state, exit) == Vector2i(11, 0), "Once revealed, both ends must work")

func check_spell_costs() -> void:
	reset_race("human", "wizard")
	var player: Dictionary = game.state.players[0]
	player.mana = 1
	player.magic = ["jump", "telekinesis"]
	game.state.terrain = {"1,0":"stone"}
	game.show_game()
	check(game.root.find_children("*", "Label", true, false).any(func(item): return "Low Mana" in item.text), "An unaffordable spell card must show its blocker")
	game.state.terrain["0,0"] = "cursed ground"
	game.show_game()
	check(game.root.find_children("*", "Label", true, false).any(func(item): return "Cursed Ground" in item.text), "A spell card must say when Cursed Ground blocks casting")
	game.state.terrain.erase("0,0")
	game.perform(0, "roll", {"effect":"jump"})
	game.perform(0, "roll", {"effect":"bonus"})
	check(game.state.phase == "magic" and player.mana == 1 and "jump" in player.magic, "Both modes of Jump must cost two mana")
	game.perform(0, "roll", {"effect":"telekinesis", "x":1, "y":0})
	check(game.state.phase == "move" and player.mana == 0 and game.state.terrain.get("2,0") == "stone", "One mana must let the racer cast Telekinesis")

func check_terrain() -> void:
	reset_race("human", "wizard")
	var player: Dictionary = game.state.players[0]
	player.terrain = ["graveyard", "cursed ground"]
	check(game.place(0, "graveyard", 4, 1), "Graveyard should place as a card")
	check(game.BOARD.push_source(game.state, Vector2i(5, 2)).size() == 4, "Graveyard should cover a two-by-two area")
	player.x = 5
	player.y = 2
	player.mana = 1
	game.start_magic_turn()
	check(player.mana == 1, "Graveyard should block start-of-turn mana regeneration")
	player.x = 10
	player.y = 0
	game.start_magic_turn()
	check(player.mana == 2, "Ordinary ground should regenerate exactly one mana")

	check(game.place(0, "cursed ground", 12, 1), "Cursed Ground should place as a card")
	player.x = 20
	for turn in range(10):
		var prior: int = game.state.curses.size()
		var growth: Dictionary = game.RACE_BOARD.curse_growth(game.state)
		check(growth.size() <= 1 and (prior != 1 or growth.size() == 1), "A patch should spread by one tile per turn when it can")
		for tile_key in growth:
			var patch: int = growth[tile_key]
			var cells: Array[Vector2i] = [game.RACE_BOARD.coordinates(tile_key)]
			var empty: Array[Vector2i] = []
			game.change_terrain("cursed ground", cells, empty, true)
			game.state.curses[tile_key] = patch
	check(game.state.curses.size() == 9, "An unobstructed curse should fill and stop at a three-by-three patch")
	player.x = 12
	player.y = 1
	player.magic = ["jump"]
	game.perform(0, "roll", {"effect":"jump"})
	check("jump" in player.magic and game.state.phase == "magic" and player.mana == 2, "Cursed Ground must block casting and preserve the card and mana")

	game.state.terrain = {"12,1":"snow", "15,1":"forest", "15,2":"marsh", "16,1":"stone"}
	game.state.players[1].x = 16
	game.state.players[1].y = 1
	game.state.monsters["16,1"] = "marsh"
	var snapshot: Dictionary = game.state_for_seat(0)
	check(snapshot.fog and snapshot.terrain.has("15,1") and not snapshot.terrain.has("15,2"), "Snow fog should reveal only tiles within three orthogonal steps")
	check(snapshot.players[1].x == -1 and snapshot.monsters.is_empty() and "16,1" in game.state.terrain, "Snow fog must redact distant racers, monsters and terrain from the snapshot only")
	game.show_game()
	check(game.board_view._get_tooltip(game.board_view.tile_rect(Vector2i(16, 1)).get_center()) == "Hidden by snow fog", "Fogged tiles must not expose their terrain tooltip")

	reset_race("human", "brawler")
	player = game.state.players[0]
	player.x = 3
	player.terrain.assign(["bridge"])
	game.state.terrain = {"4,0":"ice", "10,0":"snow"}
	game.state.phase = "move"
	game.state.points = 5
	game.state.steps = 0
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.terrain.get("4,0") == "cracked_ice" and game.state.frozen_pits.is_empty(), "Occupied ice must crack before it becomes a pit")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.state.terrain.get("4,0") == "pit" and game.state.frozen_pits.has("4,0"), "Leaving cracked ice must leave a frozen pit with normal pit rules")
	check(game.movement_option(0, -1, 0).is_empty(), "Frozen pits must block ordinary movement")
	game.perform(0, "move", {"dx":1, "dy":0})
	check(game.push_terrain(Vector2i(4, 0)) and game.state.frozen_pits.has("5,0") and not game.state.frozen_pits.has("4,0"), "Telekinesis must move the frozen pit artwork with the pit")
	player.x = 10
	snapshot = game.state_for_seat(0)
	check(not snapshot.frozen_pits.has("5,0"), "Snow fog must hide frozen pit artwork metadata")
	player.x = 6
	check(game.place(0, "bridge", 5, 0) and game.state.frozen_pits.is_empty() and game.state.bridge_base.get("5,0") == "pit", "A bridge must cover a frozen pit and clear its artwork")

func check_characters() -> void:
	reset_race("orc", "wizard")
	var player: Dictionary = game.state.players[0]
	check(player.mana == 3 and game.terrain_cost("marsh", "orc") == 1 and game.terrain_cost("swamp", "orc") == 1, "Orcs should have one less max mana and cross marsh and swamp for one point")
	game.state.terrain["1,0"] = "stone"
	game.perform(0, "smash", {"x":1, "y":0})
	check(not game.state.terrain.has("1,0") and game.state.index == 1 and player.x == 0, "Smashing an adjacent stone must end the Orc's turn without moving")

	reset_race("human", "rogue")
	player = game.state.players[0]
	player.terrain = ["stone", "pit", "forest"]
	player.magic = []
	game.perform(0, "trade", {"cards":["stone","stone","forest"]})
	check(player.terrain.size() == 3 and player.magic.is_empty(), "Human trade must reject duplicated cards the player lacks")
	game.perform(0, "trade", {"cards":["stone","pit","forest"]})
	check(player.terrain.size() + player.magic.size() == 1, "Humans should receive one random card for three terrain cards")
	game.state.players[1].terrain = ["bridge"]
	game.state.players[1].magic = []
	game.perform(0, "steal", {"target":1})
	check("bridge" in player.terrain and game.state.players[1].terrain.is_empty(), "A Rogue should be able to steal even after using their race ability")
	game.perform(0, "roll", {"effect":""})
	check(game.state.points == 1, "Stealing should cap the turn's movement at one point")

	reset_race("elf", "brawler")
	player = game.state.players[0]
	game.state.terrain = {"1,0":"forest", "2,0":"forest"}
	game.state.phase = "move"
	game.state.steps = 0
	game.state.points = 1
	game.perform(0, "move", {"dx":1,"dy":0,"forest_stride":true})
	check(player.x == 2 and game.state.index == 1, "An Elf should traverse two forest tiles with one movement point")

	reset_race("elf", "brawler")
	player = game.state.players[0]
	player.x = 1
	game.state.terrain = {"1,0":"forest", "2,0":"forest", "1,1":"forest", "2,1":"forest"}
	game.state.phase = "move"
	game.state.steps = 0
	game.state.points = 1
	check(game.reachable_moves(0).has(Vector2i(2, 1)), "A Forest corner two steps away must be reachable for one point")
	game.state.points = 2
	game.last_drawn_phase = "move"
	game.show_game()
	click_move_tile(Vector2i(2, 0))
	check(player.x == 2 and player.y == 0 and game.state.points == 1, "The first Forest click must cost one point")
	var second := Vector2i(2, 1)
	var board = game.board_view
	check("Free second tile" in board._get_tooltip(board.tile_rect(second).get_center()), "The board must identify the free forest tile")
	click_move_tile(second)
	check(player.x == 2 and player.y == 1 and game.state.points == 1, "The second Forest click must be free even when turning")
	click_move_tile(Vector2i(1, 1))
	check(player.x == 1 and player.y == 1 and game.state.points == 0 and game.state.index == 0, "The last point must start another Forest pair")
	check(game.board_view.reachable_tiles.has(Vector2i(1, 0)), "The final Forest tile must be reachable at zero points")
	check(not game.board_view.move_options.has(Vector2i(0, 1)), "The free step must stay in Forest")
	check(game.state_for_seat(0).get("forest_followup") == true and not game.state_for_seat(1).has("forest_followup"), "Only the moving Elf should receive the free step in the online state")
	click_move_tile(Vector2i(1, 0))
	check(player.x == 1 and player.y == 0 and game.state.index == 1, "An Elf must be able to circle all four tiles for two points")

func click_move_tile(tile: Vector2i) -> void:
	var board = game.board_view
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = board.tile_rect(tile).get_center()
	click.pressed = true
	board._gui_input(click)
	click.pressed = false
	board._gui_input(click)

func check_patrol_and_event() -> void:
	reset_race("human", "brawler")
	game.state.monsters = {"10,1":"forest"}
	game.state.monster_homes = {"10,1":Vector2i(10, 1)}
	game.state.monster_health = {"10,1":5}
	game.state.monster_stats = {"10,1":{"max_hp":10, "damage":2}}
	game.RACE_BOARD.patrol(game.state, game.remove_monster)
	var moved: String = game.state.monsters.keys()[0]
	check(game.RACE_BOARD.coordinates(moved) in game.RACE_BOARD.neighbors(Vector2i(10, 1)) and game.state.monster_health[moved] == 5, "Patrol must take one adjacent step with the same wounds")
	var away_snapshot: Dictionary = game.state_for_seat(0)
	check(away_snapshot.patrolling_monsters.has(moved) and not away_snapshot.has("monster_homes"), "Patrol details must not expose the home tile")
	game.state.terrain["0,0"] = "snow"
	check(game.state_for_seat(0).patrolling_monsters.is_empty(), "Fog must hide patrol details outside the visible area")
	game.state.terrain.erase("0,0")
	game.RACE_BOARD.patrol(game.state, game.remove_monster)
	check(game.state.monsters.has("10,1") and game.state.monster_health["10,1"] == 5, "The next patrol step should return the monster to its spawn tile")
	check(game.state_for_seat(0).patrolling_monsters.is_empty(), "A returned monster should stop reporting patrol status")

	game.state.players[0].x = 20
	game.state.players[1].x = 2
	game.state.players[2].x = 3
	game.state.players[3].x = 4
	game.state.round = 4
	game.state.index = 3
	game.perform(3, "roll", {"effect":""})
	game.perform(3, "end", {})
	check(not game.state.has("global_event") and game.state.round == 5, "Entering round five should not fire the catch-up event yet")
	game.state.index = 3
	game.start_magic_turn()
	game.perform(3, "roll", {"effect":""})
	game.perform(3, "end", {})
	var event: Dictionary = game.state.get("global_event", {})
	check(event.get("round") == 5 and game.state.round == 6, "The catch-up event should follow five completed rounds")
	check("Ivan gains" in event.get("text", "") and "Fred loses" in event.get("text", ""), "The event should announce what the last-place racer gained and leader lost")

func check_end_of_round_spawns() -> void:
	reset_race("human", "brawler")
	seed(42)
	game.state.terrain = {"1,0":"wasteland"}
	game.state.steps = 0
	for p in range(4): game.state.players[p].hp = p
	for p in range(4):
		game.state.phase = "move"
		game.perform(p, "end", {})
		if p < 3:
			check(game.state.monsters.is_empty(), "Monsters must not spawn while racers still have turns in the round")
			check(game.state.players.all(func(player): return player.hp < player.max_hp), "Turns within a round must not heal anyone")
	check(game.state.round == 2 and game.state.monsters.has("1,0"), "The end of the round should attempt spawns using all racers' positions")
	check(game.state.phase == "terrain" and game.state.players.all(func(player): return player.hp == player.max_hp), "All active racers must heal as the new round opens")

func check_drag_preview() -> void:
	for terrain in ["stone", "forest", "swamp", "graveyard"]:
		var face = game.TERRAIN_CARD.new()
		face.terrain = terrain
		face.measure_tile = func(): return 48.0
		root.add_child(face)
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		face._gui_input(press)
		var expected := 47.0 if terrain == "stone" else 95.0
		check(face.lifted_card.size == Vector2.ONE * expected, "%s must drag at its full footprint before hovering a valid tile" % terrain)
		face.cancel_drag()
		face.queue_free()

func check_card_actions() -> void:
	reset_race("human", "wizard")
	var player: Dictionary = game.state.players[0]
	player.terrain = ["stone", "stone", "pit", "forest"]
	player.magic = ["nuke", "nuke"]
	player.mana = 0
	game.show_game()
	for frame in range(4): await process_frame
	var spell = game.root.find_child("NukeCard", true, false)
	var destination: Vector2 = game.discard_drop_button.get_global_rect().get_center()
	spell.drag_updated.emit("nuke", destination)
	check(game.discard_drop_button.text == "Release to discard", "Dragging a blocked spell onto Discard must highlight the drop")
	spell.drag_released.emit("nuke", destination)
	check(player.magic == ["nuke"] and player.rerolls == 1 and player.mana == 0, "Dropping a blocked spell must discard exactly one copy and earn a reroll")
	game.choose_trade(0)
	var trade_dialog: Node = game.get_node("TradeTerrain")
	for frame in range(4): await process_frame
	var choices := trade_dialog.find_children("*", "Button", true, false)
	var submit: Button = choices.filter(func(choice): return choice.text == "Trade 3 cards").front()
	var trade_hand: Node = trade_dialog.find_child("TradeHand", true, false)
	var drop: Control = trade_dialog.find_child("TradeDropZone", true, false)
	check(submit.disabled, "Trade must start with no cards selected")
	check(game.root.process_mode == Node.PROCESS_MODE_DISABLED, "Only the trade overlay can be used while it is open")
	trade_hand.find_child("StoneCard", true, false).drag_released.emit("stone", drop.get_global_rect().get_center())
	trade_hand.find_child("StoneCard", true, false).card_clicked.emit("stone")
	check(trade_hand.find_child("StoneCard", true, false) == null and submit.disabled, "Trading two duplicate cards must use both copies and require one more card")
	trade_dialog.find_child("TradeSlot1", true, false).pressed.emit()
	check(trade_hand.find_child("StoneCard", true, false) != null, "Removing a selected card must return a copy to the hand")
	trade_hand.find_child("StoneCard", true, false).card_clicked.emit("stone")
	trade_hand.find_child("PitCard", true, false).card_clicked.emit("pit")
	check(not submit.disabled, "Three selected copies must enable the trade")
	submit.pressed.emit()
	check(game.state.terrain_discard.count("stone") == 2 and "pit" in game.state.terrain_discard, "The trade must spend the three selected copies")

	# A reduction larger than the die makes the failed roll deterministic.
	player.slow = 6
	game.perform(0, "roll", {"effect":""})
	game.show_game()
	var overlay: Node = game.get_node("RollOverlay")
	check(overlay.find_children("*", "Button", true, false).is_empty(), "Movement roll actions must wait for the die")
	await create_timer(1.0).timeout
	check(overlay.find_children("*", "Label", true, false).any(func(item): return "Slow −6" in item.text), "The roll must show the movement deduction")
	var dismiss := InputEventMouseButton.new()
	dismiss.button_index = MOUSE_BUTTON_LEFT
	dismiss.pressed = true
	overlay.gui_input.emit(dismiss)
	await process_frame
	check(not game.has_node("RollOverlay") and game.root.find_children("*", "Button", true, false).any(func(item): return item.text.begins_with("Reroll") and item.theme_type_variation == &"PrimaryButton"), "Clicking away from a zero-point roll must return to the highlighted reroll")
	var actions := HBoxContainer.new()
	root.add_child(actions)
	game.show_encounter_actions(actions, {"pending":{"value":3, "action":"fight", "rerolled":false}}, 4, 1)
	check(actions.get_child_count() == 2 and actions.get_child(1).theme_type_variation == &"PrimaryButton", "A failed combat roll must highlight its reroll")
	actions.queue_free()
	var success := HBoxContainer.new()
	root.add_child(success)
	game.show_encounter_actions(success, {"pending":{"value":4, "action":"fight", "rerolled":false}}, 4, 1)
	check(success.get_child_count() == 0, "A successful combat roll must not require confirmation")
	success.queue_free()

func check_board_layout() -> void:
	reset_race("human", "rogue")
	game.state.phase = "terrain"
	game.show_game()
	for frame in range(4): await process_frame
	var track_bounds: Rect2 = game.track_scroll.get_global_rect()
	assert_hand_emphasis("TerrainHand", "SpellHand")
	game.start_magic_turn()
	await assert_board_layout(track_bounds, "first spell phase")
	assert_hand_emphasis("SpellHand", "TerrainHand")
	for p in range(4):
		game.state.players[p].last_activity = ["Placed Snow", "Rolled 4 · Dual Wielding", "Moved 4 steps"]
		game.state.rolls[p] = [2, 2]
	game.state.players[0].magic = ["telekinesis"]
	game.magic_choice = "telekinesis"
	game.state.global_event = {"round":5, "text":"A catch-up event applies."}
	game.state.round = 6
	await assert_board_layout(track_bounds, "spell targeting, catch-up message, and the first dice")

	game.state.players[1].x = 1
	game.state.terrain["1,1"] = "forest"
	await assert_board_layout(track_bounds, "forest concealment")
	check(game.player_panels[1].find_children("*", "Label", true, false).any(func(item): return item.tooltip_text == "Hidden in forest"), "The stable progress row must still indicate forest concealment")

	game.state.players[1].x = 9
	game.state.terrain["0,0"] = "snow"
	await assert_board_layout(track_bounds, "fog concealment")
	check(game.player_panels[1].find_children("*", "Label", true, false).any(func(item): return item.tooltip_text == "Hidden by fog"), "The stable progress row must still indicate fog concealment")

	game.state.players[0].terrain = []
	game.state.players[0].magic = []
	await assert_board_layout(track_bounds, "empty hand")
	game.state.players[0].terrain = ["stone", "stone", "stone", "pit"]
	await assert_board_layout(track_bounds, "a three-card stack next to a single card")
	var stone_stack: Node = game.root.find_child("StoneCard", true, false).get_parent()
	var pit_stack: Node = game.root.find_child("PitCard", true, false).get_parent()
	check(stone_stack.find_children("CardBack*", "Panel", false, false).size() == 2, "Three copies must show a face and two offset backs")
	check(pit_stack.find_children("CardBack*", "Panel", false, false).is_empty(), "A single card must show its face alone")
	game.state.players[0].terrain = []
	game.state.players[0].terrain.resize(40)
	game.state.players[0].terrain.fill("stone")
	await assert_board_layout(track_bounds, "hand with 40 copies of one card")
	var tray: Control = game.root.find_child("TerrainHand", true, false)
	check(tray.find_children("*Card", "PanelContainer", true, false).size() == 1, "Identical cards must share one hand slot")
	check(tray.find_children("*", "Label", true, false).any(func(item): return item.text == "×40"), "The card stack must show the number of copies")
	check(not tray.find_child("HandPages", true, false).visible, "A single stack must fit without paging")

	game.state.players[0].terrain.append_array(game.TERRAIN)
	await assert_board_layout(track_bounds, "hand with every terrain type")
	tray = game.root.find_child("TerrainHand", true, false)
	var stacks := tray.find_children("*Card", "PanelContainer", true, false)
	var first_page := stacks.filter(func(card): return card.is_visible_in_tree())
	check(stacks.size() == game.TERRAIN.size(), "A full hand must show one stack per card type")
	var next: Button = tray.find_child("NextPage", true, false)
	check(next.is_visible_in_tree() and not next.disabled, "The next page must be available when the distinct terrain types overflow")
	next.pressed.emit()
	var second_page := stacks.filter(func(card): return card.is_visible_in_tree())
	check(not second_page.is_empty() and second_page.all(func(card): return card not in first_page), "Paging must expose different cards")
	for card in second_page:
		check(tray.get_global_rect().encloses(card.get_global_rect()), "Every card on the second page must stay inside its tray")
	await assert_board_layout(track_bounds, "a paged hand after redraw")
	tray = game.root.find_child("TerrainHand", true, false)
	var back: Button = tray.find_child("PreviousPage", true, false)
	check(not back.disabled, "The hand must remember its page when the HUD is redrawn")
	back.pressed.emit()
	check(back.disabled, "Returning to the first page must disable the previous button")
	check(tray.find_children("*", "ScrollContainer", true, false).is_empty(), "The hand must not contain a scrollbar")
	game.state.phase = "terrain"
	await assert_board_layout(track_bounds, "a playable terrain hand")
	check(game.track_panel.get_child_count() == 1, "The map must have no separate toolbar")
	var stone: Control = game.root.find_child("StoneCard", true, false)
	check(stone.focus_mode == Control.FOCUS_ALL, "Playable cards must accept keyboard focus")
	var enter := InputEventAction.new()
	enter.action = "ui_accept"
	enter.pressed = true
	stone._gui_input(enter)
	check(game.selected == "stone" and game.board_view.placing, "Keyboard selection must activate terrain placement")
	check(game.board_view.selected_terrain == "stone", "The board must receive the selected terrain for its hover preview")

	game.state.players[0].rerolls = 2
	game.start_magic_turn()
	game.state.terrain.erase("0,0")
	game.state.terrain.erase("1,0")
	game.perform(0, "roll", {"effect":""})
	await assert_board_layout(track_bounds, "movement and reroll choices")
	var roll: Node = game.get_node_or_null("RollOverlay")
	check(roll != null, "Rolling must show the movement roll dialog")
	await create_timer(2.2).timeout
	check(not is_instance_valid(roll) and not game.board_view.hide_move_highlights, "A positive movement roll must close on its own and restore movement highlights")
	check(not game.board_view.move_options.is_empty(), "Continuing after a movement roll must expose playable tiles")
	if not game.board_view.move_options.is_empty():
		var destination: Vector2i = game.board_view.move_options.keys().front()
		game.board_view.set_hover_tile(destination)
		check(game.board_view.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "A legal move must respond to pointer hover")
	game.state.phase = "magic"
	game.state.index = 1
	game.state.players[2].conceded = true
	await assert_board_layout(track_bounds, "waiting for an opponent and a conceded racer")
	game.notice = "Room update.\nAnother line of status."
	game.state.monsters["9,1"] = "forest"
	game.begin_encounter(1, Vector2i(9, 1))
	await assert_board_layout(track_bounds, "spectating a fight with a room notice")
	game.state.phase = "won"
	game.state.message = "Ivan wins the race!"
	await assert_board_layout(track_bounds, "race result")
	game.notice = ""

func assert_hand_emphasis(active_name: String, inactive_name: String) -> void:
	var active: PanelContainer = game.root.find_child(active_name, true, false).get_parent()
	var inactive: PanelContainer = game.root.find_child(inactive_name, true, false).get_parent()
	var style: StyleBoxFlat = active.get_theme_stylebox("panel")
	check(style.get_border_width(SIDE_LEFT) == 4 and active.modulate == Color.WHITE, "The active hand tray must be clearly highlighted")
	check(inactive.modulate != Color.WHITE, "The inactive hand tray must be dimmed")

func assert_board_layout(expected: Rect2, context: String) -> void:
	game.show_game()
	for frame in range(4): await process_frame
	var actual: Rect2 = game.track_scroll.get_global_rect()
	check(actual == expected, "%s changed the board bounds from %s to %s" % [context, expected, actual])
	var fourth_lane: Rect2 = game.board_view.tile_rect(Vector2i(0, 3))
	check(game.board_view.global_position.y + fourth_lane.end.y <= actual.end.y, "%s must keep all four lanes in view" % context)
