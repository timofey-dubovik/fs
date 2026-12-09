extends Control

const LENGTH := 50
const TELEKINESIS_RANGE := 3
const RACE_BOARD = preload("res://scripts/race_board.gd")
const RUN_RULES = preload("res://scripts/run_rules.gd")
const RULES_EDITOR = preload("res://scripts/rules_editor.gd")
const TERRAIN = RUN_RULES.TERRAIN
const MAGIC = RUN_RULES.MAGIC
const HEALTH_ICON := "♥"
const MANA_ICON := "✦"
const ATTACK_ICON := "⚔"
const BLOCK_ICON := "⬟"
const REROLL_ICON := "↻"
const RACE_ICONS := {"human":"♟", "elf":"❧", "gnome":"♦", "orc":"♜"}
const SPECIALTY_ICONS := {"wizard":"✧", "brawler":"✹", "drunkard":"♨", "rogue":"◒"}
const CARD_DESCRIPTIONS := {
	"stone": "Blocks movement.",
	"marsh": "Costs 2 movement points to enter.",
	"pit": "Blocks movement. Jump can clear it.",
	"swamp": "Covers 2×2 tiles. Each costs 2 points to enter.",
	"ice": "Cross once. It becomes a pit when you leave.",
	"quicksand": "Entering it ends your movement for this turn.",
	"meadow": "Costs 1 point to enter, then grants 1 point.",
	"bridge": "Covers a pit or quicksand tile. Cross it for 1 point.",
	"wasteland": "Costs 2 movement points to enter.",
	"forest": "Covers 2×2 tiles. Other players cannot see your position while you are inside.",
	"cursed ground": "Blocks spell casting while you stand on it. Spreads by one tile each turn within a 3×3 area.",
	"graveyard": "Covers 2×2 tiles. No mana regeneration while standing here.",
	"snow": "While standing here, fog covers tiles more than three steps away.",
	"horse": "Skip the roll and make one chess knight move.",
	"wormhole": "Place a portal. Its hidden exit is up to three columns back or five ahead, in any lane.",
	"haste": "Gain 2 movement points.",
	"jump": "Jump one pit this turn, or gain 1 movement point.",
	"agility": "Move diagonally this turn.",
	"slow": "Choose an opponent. They lose 2 points from their next roll.",
	"dual wielding": "Rare. Roll an extra die and add both results.",
	"telekinesis": "Target an obstacle up to 3 tiles ahead or behind you in your lane. Push it one tile toward the finish, then roll.",
	"nuke": "Rare. Turn any tile into Wasteland, including Stone, Pit, or Quicksand, then roll. Wasteland costs 2 points to enter.",
}
const COLORS := [Color("ff6b76"), Color("69b8ff"), Color("70dfa6"), Color("ffc66d")]
const BOARD = preload("res://scripts/board.gd")
const TERRAIN_CARD = preload("res://scripts/terrain_card.gd")
const HAND_CARD_SIZE := Vector2(110, 47)
const HAND_CARD_GAP := 5
const HAND_PAGE_WIDTH := 96
const CARD_BACK_OFFSET := 3.0
const DIE = preload("res://scripts/die.gd")
const ENCOUNTERS = preload("res://scripts/encounters.gd")

var state := {}
var shown_encounter_notice := 0
var last_drawn_phase := ""
var last_drawn_roll_seq := -1
var discard_drop_button: Button
var fit_track := false
var hand_pages: Dictionary = {}
var track_scroll: ScrollContainer
var track_panel: VBoxContainer
var board_view
var player_panels: Array[PanelContainer] = []
var player_panel_styles: Array[StyleBox] = []
var spell_panel_target := -1
var track_scroll_offset := 0
var track_scroll_ready := false
var peers := [1, 0, 0, 0]
var selected := ""
var notice := ""
var root: VBoxContainer
var guess: SpinBox
var bot_scheduled := false
var magic_choice := ""
var last_followed_player := -1
var last_followed_x := -1
var lobby
var audio_settings
var updater
var guess_entry: LineEdit
var rules_editor
var solo_rules := RUN_RULES.defaults()
var solo_racers := RUN_RULES.MAX_RACERS
var selected_race := "human"
var selected_specialty := "brawler"

func _ready() -> void:
	randomize()
	if has_meta("lobby_engine"): return
	lobby = preload("res://scripts/lobby.gd").new()
	lobby.name = "Lobby"
	add_child(lobby)
	if "--server" in OS.get_cmdline_user_args():
		lobby.start_server()
		return
	theme = create_ui_theme()
	audio_settings = load("res://scripts/audio_settings.gd").new()
	audio_settings.name = "AudioSettings"
	add_child(audio_settings)
	updater = load("res://scripts/updater.gd").new()
	updater.name = "Updater"
	add_child(updater)
	multiplayer.connection_failed.connect(_network_lost)
	multiplayer.server_disconnected.connect(_network_lost)
	show_lobby()

func _network_lost() -> void:
	if is_instance_valid(lobby) and lobby.online: lobby.connection_lost()
	else: return_to_lobby("Connection lost.")

func clear_ui() -> void:
	track_panel = null
	track_scroll = null
	for child in get_children():
		if child == lobby or child == audio_settings or child == updater: continue
		child.queue_free()
	var background := ColorRect.new()
	background.color = Color("101a24")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	root = VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 18
	root.offset_right = -18
	root.offset_top = 12
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 6)
	add_child(root)

func label(text: String, parent: Node = root) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)

func button(text: String, callback: Callable, parent: Node = root, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func create_ui_theme() -> Theme:
	var ui := Theme.new()
	ui.set_type_variation(&"PrimaryButton", &"Button")
	for variant in [&"Button", &"PrimaryButton", &"OptionButton"]:
		var primary: bool = variant == &"PrimaryButton"
		var colors := {
			"normal": Color("ffcf74") if primary else Color("253a4c"),
			"hover": Color("ffe1a4") if primary else Color("355469"),
			"pressed": Color("e7ad51") if primary else Color("172837"),
			"disabled": Color("1b2937")
		}
		for state_name in colors:
			var surface := StyleBoxFlat.new()
			surface.bg_color = colors[state_name]
			surface.border_color = surface.bg_color.lightened(0.2)
			surface.set_border_width_all(1)
			surface.set_corner_radius_all(7)
			surface.content_margin_left = 10
			surface.content_margin_right = 10
			surface.content_margin_top = 4
			surface.content_margin_bottom = 4
			ui.set_stylebox(state_name, variant, surface)
		var focus := StyleBoxFlat.new()
		focus.draw_center = false
		focus.border_color = Color("fff0b8")
		focus.set_border_width_all(2)
		focus.set_corner_radius_all(7)
		ui.set_stylebox(&"focus", variant, focus)
		var ink := Color("182434") if primary else Color("e6eef8")
		for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			ui.set_color(color_name, variant, ink)
		ui.set_color(&"font_disabled_color", variant, Color("90a5b7"))
	return ui

func primary_button(text: String, callback: Callable, parent: Node, disabled := false) -> Button:
	var choice := button(text, callback, parent, disabled)
	choice.theme_type_variation = &"PrimaryButton"
	return choice

func show_lobby() -> void:
	if is_instance_valid(lobby) and lobby.online:
		lobby.render()
		return
	track_scroll = null
	track_panel = null
	clear_ui()
	var top := HBoxContainer.new()
	root.add_child(top)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	button("Settings", audio_settings.open_settings, top).tooltip_text = "Esc"
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	var menu := panel_box(center, Color("203744"))
	menu.get_parent().custom_minimum_size.x = 570
	menu.add_theme_constant_override("separation", 14)
	text_label(menu, "Funny Steps", 56, Color("ffcf74")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var preview := Control.new()
	preview.custom_minimum_size.y = 102
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(preview)
	preview.draw.connect(draw_menu_track.bind(preview))
	text_label(menu, "Race to the finish. Change the track as you go.", 18, Color("d4e5ef")).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if notice != "": text_label(menu, notice, 15, Color("ffcf74"), true)
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 12)
	menu.add_child(modes)
	var solo := panel_box(modes, Color("29443f"))
	var multiplayer_menu := panel_box(modes, Color("243b4a"))
	for mode: VBoxContainer in [solo, multiplayer_menu]:
		mode.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mode.add_theme_constant_override("separation", 8)
	text_label(solo, "Solo", 22)
	text_label(solo, "Race against bots", 15, Color("bed0e4"))
	primary_button("Play solo", open_solo_rules, solo).custom_minimum_size.y = 44
	text_label(multiplayer_menu, "Multiplayer", 22)
	text_label(multiplayer_menu, "Join or create a lobby", 15, Color("bed0e4"))
	button("Browse lobbies", lobby.connect_online, multiplayer_menu).custom_minimum_size.y = 44
	var version_label := Label.new()
	version_label.text = "v" + str(ProjectSettings.get_setting("application/config/version"))
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	version_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version_label.offset_left = -160
	version_label.offset_top = -32
	version_label.offset_right = -18
	version_label.offset_bottom = -12
	version_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(version_label)
	if is_instance_valid(updater): updater.maybe_offer()

func draw_menu_track(preview: Control) -> void:
	const COLUMNS := 11
	const PITCH := 44.0
	var origin := Vector2((preview.size.x - COLUMNS * PITCH) * 0.5, 7)
	for lane in range(2):
		for column in range(COLUMNS):
			var tile := Rect2(origin + Vector2(column, lane) * PITCH, Vector2.ONE * (PITCH - 1))
			var tint := Color("2e514c") if (lane + column) % 2 == 0 else Color("284641")
			if column == COLUMNS - 1:
				for row in range(4):
					for cell in range(4):
						var checker := Rect2(tile.position + Vector2(cell, row) * 11.0, Vector2.ONE * 11.0)
						preview.draw_rect(checker, Color("dfc17d") if (cell + row) % 2 == 0 else Color("36505b"))
			else:
				preview.draw_rect(tile, tint)
	var terrain := {Vector2(2, 0):"stone", Vector2(4, 1):"marsh", Vector2(6, 0):"forest", Vector2(8, 1):"snow"}
	for cell in terrain:
		BOARD.draw_terrain(preview, terrain[cell], origin + (cell + Vector2(0.5, 0.5)) * PITCH, 15)
	var racers := [Vector2(1, 0), Vector2(3, 1), Vector2(5, 0), Vector2(7, 1)]
	for p in range(racers.size()):
		var center: Vector2 = origin + (racers[p] + Vector2(0.5, 0.5)) * PITCH
		preview.draw_circle(center, 15, COLORS[p].darkened(0.55), true, -1.0, true)
		preview.draw_circle(center, 15, COLORS[p], false, 2.0, true)
		preview.draw_string(ThemeDB.fallback_font, center + Vector2(-13, 6), BOARD.PLAYER_ICONS[p], HORIZONTAL_ALIGNMENT_CENTER, 26, 18, COLORS[p])

func open_solo_rules() -> void:
	open_rules_editor(solo_rules, solo_racers, false, func(rules, racers):
		solo_rules = rules
		solo_racers = racers
		peers = [1]
		while peers.size() < solo_racers: peers.append(0)
		start_game())

func open_rules_editor(rules: Dictionary, racers: int, online: bool, save: Callable) -> void:
	if has_rules_editor(): return
	root.hide()
	rules_editor = RULES_EDITOR.new()
	rules_editor.name = "RunRulesEditor"
	rules_editor.draft = rules.duplicate(true)
	rules_editor.racers = racers
	rules_editor.online = online
	rules_editor.descriptions = CARD_DESCRIPTIONS
	rules_editor.submitted.connect(func(updated, racer_count):
		close_rules_editor()
		save.call(updated, racer_count))
	rules_editor.cancelled.connect(func():
		close_rules_editor()
		show_lobby())
	add_child(rules_editor)

func has_rules_editor() -> bool:
	return is_instance_valid(rules_editor)

func close_rules_editor() -> void:
	if not has_rules_editor(): return
	rules_editor.hide()
	rules_editor.queue_free()
	rules_editor = null
	if is_instance_valid(root): root.show()

func return_to_lobby(message := "") -> void:
	close_rules_editor()
	if is_instance_valid(lobby) and lobby.online:
		lobby.leave()
	var peer := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if peer is WebSocketMultiplayerPeer: peer.close()
	peers = [1, 0, 0, 0]
	state = {}
	if is_instance_valid(audio_settings): audio_settings.update_race_controls()
	selected = ""
	notice = message
	show_lobby()

func concede_race() -> void:
	if state.is_empty() or state.phase == "won": return
	if is_instance_valid(lobby) and lobby.online:
		lobby.concede()
	else:
		return_to_lobby("Run ended. You lost.")

func draw_card(kind: String) -> String:
	var deck: Array = state[kind + "_deck"]
	var discard: Array = state[kind + "_discard"]
	if deck.is_empty() and not discard.is_empty():
		deck.assign(discard)
		discard.clear()
		deck.shuffle()
	return "" if deck.is_empty() else deck.pop_back()

func start_game(rules: Dictionary = {}, choose_characters := true) -> void:
	if not multiplayer.is_server(): return
	if rules.is_empty(): rules = solo_rules
	if not RUN_RULES.problem(rules, peers.size()).is_empty(): return
	if is_instance_valid(audio_settings): audio_settings.reset_sound_cursor()
	notice = ""
	peers.shuffle()
	last_drawn_phase = ""
	last_drawn_roll_seq = -1
	last_followed_player = -1
	last_followed_x = -1
	magic_choice = ""
	hand_pages.clear()
	track_scroll_offset = 0
	track_scroll_ready = false
	track_panel = null
	state = {"phase":"guess", "players":[], "terrain":{}, "terrain_anchors":{}, "bridge_base":{}, "placed_this_turn":{}, "monsters":{}, "monster_health":{}, "monster_stats":{}, "monster_homes":{}, "curses":{}, "next_curse_id":0, "portals":{}, "portal_exits":{}, "boss":ENCOUNTERS.stats("boss"), "encounter":{}, "terrain_deck":RUN_RULES.shuffled_deck(rules, "terrain"), "magic_deck":RUN_RULES.shuffled_deck(rules, "magic"), "terrain_discard":[], "magic_discard":[], "guesses":{}, "order":[], "index":0, "round":1, "points":0, "effect":"", "jumped":false, "message":"Choose a number from 1 to 100.", "log":[], "rolls":[[], [], [], []]}
	state.frozen_pits = {}
	shown_encounter_notice = 0
	for i in range(peers.size()):
		var player := {"x":0, "y":i, "terrain":[], "magic":[], "placement":"", "slow":0, "activity": ["Waiting to place terrain"], "last_activity": []}
		for kind in RUN_RULES.CARDS:
			for j in range(rules.starting[kind]):
				player[kind].append(draw_card(kind))
		state.players.append(player)
		if peers[i] == 0 and choose_characters:
			set_character(i, RUN_RULES.RACES.keys().pick_random(), RUN_RULES.SPECIALTIES.keys().pick_random())
		elif not choose_characters:
			set_character(i, "human", "brawler")
	if choose_characters:
		state.phase = "character"
	else:
		start_guess(range(peers.size()))
	publish()

func set_character(p: int, race: String, specialty: String) -> void:
	var player: Dictionary = state.players[p]
	var stats: Dictionary = RUN_RULES.SPECIALTIES[specialty]
	var mana: int = stats.mana - int(race == "orc")
	player.merge({"race":race, "specialty":specialty, "hp":stats.hp, "max_hp":stats.hp,
		"mana":mana, "max_mana":mana, "damage":stats.damage, "rerolls":0, "movement_delta":0}, true)

func finish_character_selection() -> void:
	for player in state.players:
		if not player.has("race"): return
	state.phase = "guess"
	start_guess(range(peers.size()))

func start_guess(group: Array) -> void:
	state.guess_group = group
	state.guesses = {}
	state.target = randi_range(1, 100)
	for p in group:
		if peers[p] == 0:
			state.guesses[str(p)] = randi_range(1, 100)

func resolve_guesses() -> void:
	if state.guesses.size() < state.guess_group.size(): return
	var group: Array = state.guess_group.duplicate()
	group.sort_custom(func(a, b): return absi(int(state.guesses[str(a)]) - int(state.target)) < absi(int(state.guesses[str(b)]) - int(state.target)))
	var distances := {}
	for p in group:
		var d := str(absi(int(state.guesses[str(p)]) - int(state.target)))
		if not distances.has(d): distances[d] = []
		distances[d].append(p)
	# Ties are resolved by a new guess round, preserving the tied positions.
	var result := []
	for p in group:
		var d := str(absi(int(state.guesses[str(p)]) - int(state.target)))
		if not result.has(distances[d]): result.append(distances[d])
	if not state.has("ranking_groups"): state.ranking_groups = []
	if state.ranking_groups.is_empty():
		state.ranking_groups = result
	else:
		state.ranking_groups.remove_at(state.tie_index)
		for i in range(result.size() - 1, -1, -1): state.ranking_groups.insert(state.tie_index, result[i])
	var guesses := PackedStringArray()
	for p in state.guess_group:
		guesses.append("%s %d" % [BOARD.PLAYER_NAMES[p], state.guesses[str(p)]])
	state.message = "Target: %d  •  %s" % [state.target, "  /  ".join(guesses)]
	state.reveal_target = state.target
	state.reveal_winners = result[0].duplicate()
	state.phase = "reveal"
	get_tree().create_timer(2.5).timeout.connect(advance_guess_reveal)

func advance_guess_reveal() -> void:
	if state.is_empty() or state.phase != "reveal" or not multiplayer.is_server(): return
	for i in range(state.ranking_groups.size()):
		if state.ranking_groups[i].size() > 1:
			state.tie_index = i
			state.phase = "guess"
			state.message = "A tie! Guess again to settle the order."
			start_guess(state.ranking_groups[i])
			publish()
			return
	state.order = []
	for group in state.ranking_groups: state.order.append(group[0])
	state.phase = "standings"
	publish()
	get_tree().create_timer(3.0).timeout.connect(func():
		if state.is_empty() or state.phase != "standings" or not multiplayer.is_server(): return
		state.phase = "terrain"
		state.index = 0
		state.message = "The race begins!"
		publish())

func current_player() -> int:
	return int(state.order[state.index])

func log_turn(p: int, won := false) -> void:
	var player: Dictionary = state.players[p]
	var summary := PackedStringArray()
	if player.placement != "": summary.append(player.placement.capitalize())
	var roll := "+".join(state.rolls[p].map(func(n): return str(n)))
	var magic_label: String = {"horse":" Horse", "wormhole":" Wormhole", "":"", "haste":"+2 Haste", "bonus":"+1 Jump", "jump":" Jumped" if state.jumped else " Jump", "agility":" Agility", "slow":" Slow: " + str(state.get("slow_target_name", "")), "dual wielding":" Dual", "telekinesis":" Telekinesis", "nuke":" Nuke"}[state.effect]
	var penalty: int = state.get("roll_penalty", 0)
	summary.append("Knight move" if state.effect == "horse" else ("No roll" if roll.is_empty() else "Rolled " + roll + magic_label + (" −%d" % penalty if penalty > 0 else "")))
	if state.get("in_quicksand", false): summary.append("Quicksand")
	if player_in_forest(player):
		summary.append("Hidden in forest")
	else:
		summary.append("→ %d / L%d" % [player.x + 1, player.y + 1] if state.steps > 0 else "Stayed")
	if won: summary.append("Won!")
	state.log.append({"player":p, "text":" · ".join(summary)})
	player.placement = ""
	if state.log.size() > 80: state.log.pop_front()

func key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]

func player_in_forest(player: Dictionary) -> bool:
	return state.terrain.get(key(player.x, player.y), "") == "forest"

func route_exists(x: int, y: int, terrain: Dictionary) -> bool:
	var queue := [Vector2i(x, y)]
	var seen := {key(x, y): true}
	while not queue.is_empty():
		var pos: Vector2i = queue.pop_front()
		if pos.x == LENGTH - 1: return true
		for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = pos + dir
			if n.x < 0 or n.x >= LENGTH or n.y < 0 or n.y >= 4: continue
			var k := key(n.x, n.y)
			if seen.has(k) or terrain.get(k, "") in ["stone", "pit", "ice", "cracked_ice"]: continue
			seen[k] = true
			queue.append(n)
	return false

func place(p: int, card: String, x: int, y: int) -> bool:
	if card not in TERRAIN or card not in state.players[p].terrain: return false
	var cells := BOARD.placement_cells(card, Vector2i(x, y))
	for cell in cells:
		if not RACE_BOARD.can_see(state, state.players[p], cell): return false
	if not change_terrain(card, cells, [], true): return false
	for cell in cells:
		state.placed_this_turn[key(cell.x, cell.y)] = p
	state.players[p].terrain.erase(card)
	state.players[p].placement = card
	state.players[p].activity = ["Placed " + card.capitalize()]
	record_sound("terrain")
	return true

func record_sound(kind: String) -> void:
	state.sound_seq = int(state.get("sound_seq", 0)) + 1
	state.sound_event = kind

func terrain_after_change(board_state: Dictionary, card: String, destination: Array[Vector2i], source: Array[Vector2i], replace := false) -> Dictionary:
	if not BOARD.terrain_fits(board_state, card, destination, source, replace): return {}
	if BOARD.terrain_occupied(board_state, source): return {}
	var terrain: Dictionary = board_state.terrain.duplicate()
	for cell in source:
		terrain.erase(key(cell.x, cell.y))
	for cell in destination:
		terrain[key(cell.x, cell.y)] = card
	if replace and card == "wasteland": return terrain
	for player in board_state.players:
		if player.x >= 0 and not route_exists(player.x, player.y, terrain): return {}
	return terrain

func change_terrain(card: String, destination: Array[Vector2i], source: Array[Vector2i], replace := false) -> bool:
	var terrain := terrain_after_change(state, card, destination, source, replace)
	if terrain.is_empty(): return false
	if replace:
		for cell in destination:
			if state.terrain_anchors.get(key(cell.x, cell.y)) != cell: continue
			var remaining := BOARD.push_source(state, cell)
			for replaced in destination:
				remaining.erase(replaced)
			for survivor in remaining:
				state.terrain_anchors[key(survivor.x, survivor.y)] = remaining[0]
	if card == "bridge":
		var cell_key := key(destination[0].x, destination[0].y)
		state.bridge_base[cell_key] = state.terrain[cell_key]
	var owners := {}
	var moving_frozen_pit: bool = card == "pit" and not source.is_empty() and state.frozen_pits.has(key(source[0].x, source[0].y))
	var curse_patch: int = state.curses.get(key(source[0].x, source[0].y), 0) if not source.is_empty() else 0
	var moved_monsters := {}
	for cell in source:
		var cell_key := key(cell.x, cell.y)
		state.frozen_pits.erase(cell_key)
		if state.monsters.has(cell_key):
			moved_monsters[cell + Vector2i.RIGHT] = {"terrain":state.monsters[cell_key], "health":state.monster_health.get(cell_key),
				"stats":state.monster_stats.get(cell_key), "home":state.monster_homes.get(cell_key, cell) + Vector2i.RIGHT}
			remove_monster(cell_key)
		if state.placed_this_turn.has(cell_key):
			owners[cell + Vector2i.RIGHT] = state.placed_this_turn[cell_key]
			state.placed_this_turn.erase(cell_key)
		state.terrain_anchors.erase(cell_key)
		state.curses.erase(cell_key)
	if card == "cursed ground" and curse_patch == 0:
		state.next_curse_id += 1
		curse_patch = state.next_curse_id
	for cell in destination:
		var cell_key := key(cell.x, cell.y)
		state.frozen_pits.erase(cell_key)
		if state.terrain.get(cell_key) != card: remove_monster(cell_key)
		if moved_monsters.has(cell):
			var monster: Dictionary = moved_monsters[cell]
			state.monsters[cell_key] = monster.terrain
			if monster.health != null: state.monster_health[cell_key] = monster.health
			if monster.stats != null:
				state.monster_stats[cell_key] = monster.stats
				state.monster_homes[cell_key] = monster.home
		state.terrain_anchors.erase(cell_key)
		state.placed_this_turn.erase(cell_key)
		if card != "bridge": state.bridge_base.erase(cell_key)
		if card in ["swamp", "forest", "graveyard"]: state.terrain_anchors[cell_key] = destination[0]
		if card != "cursed ground": state.curses.erase(cell_key)
		elif not state.curses.has(cell_key): state.curses[cell_key] = curse_patch
		if owners.has(cell): state.placed_this_turn[cell_key] = owners[cell]
	if moving_frozen_pit: state.frozen_pits[key(destination[0].x, destination[0].y)] = true
	state.terrain = terrain
	return true

func push_terrain(tile: Vector2i) -> bool:
	var source := BOARD.push_source(state, tile)
	if source.is_empty(): return false
	var card: String = state.terrain[key(tile.x, tile.y)]
	return change_terrain(card, BOARD.push_destination(source), source)

func next_terrain() -> void:
	state.index += 1
	if state.index == state.players.size():
		state.index = 0
		start_magic_turn()

func next_move() -> void:
	var p := current_player()
	state.encounter.clear()
	if not state.players[p].get("conceded", false):
		RACE_BOARD.patrol(state, remove_monster)
		var growth := RACE_BOARD.curse_growth(state)
		for tile_key in growth:
			var tile := RACE_BOARD.coordinates(tile_key)
			var patch: int = growth[tile_key]
			if change_terrain("cursed ground", [tile], [], true): state.curses[tile_key] = patch
	state.last_move_meadow = false
	state.forest_followup = false
	log_turn(p)
	var finish_text := "Stayed in place" if state.steps == 0 else "Moved %d step%s" % [state.steps, "" if state.steps == 1 else "s"]
	if state.get("in_quicksand", false): finish_text += " · Quicksand"
	if state.players[p].activity.size() > 2: state.players[p].activity[2] = finish_text
	else: state.players[p].activity.append(finish_text)
	state.players[p].last_activity = state.players[p].activity.duplicate()
	state.players[p].completed_round = state.round
	for cell in state.placed_this_turn.keys():
		if state.placed_this_turn[cell] == p: state.placed_this_turn.erase(cell)
	if state.players[p].terrain.size() < 99:
		var card := draw_card("terrain")
		if card != "": state.players[p].terrain.append(card)
	if state.players[p].magic.is_empty() and not state.players[p].get("conceded", false):
		var card := draw_card("magic")
		if card != "": state.players[p].magic.append(card)
	state.effect = ""
	state.points = 0
	state.index += 1
	if state.index == state.players.size():
		state.index = 0
		# Preserve one spawn attempt per active racer, using their end-of-round positions.
		for racer in state.order: spawn_monster(racer)
		if state.round % 5 == 0: trigger_global_event()
		state.round += 1
		for player in state.players:
			player.activity = ["Waiting to place terrain"]
			if not player.get("conceded", false): player.hp = player.max_hp
		state.phase = "terrain"
	else:
		start_magic_turn()

func start_magic_turn() -> void:
	state.phase = "magic"
	state.ability_used = false
	state.steal_cap = false
	state.movement_rerolled = []
	var player: Dictionary = state.players[current_player()]
	if not player.get("conceded", false) and state.terrain.get(key(player.x, player.y)) != "graveyard":
		player.mana = mini(player.max_mana, player.mana + 1)

func trigger_global_event() -> void:
	var contenders := []
	for p in range(state.players.size()):
		if not state.players[p].get("conceded", false): contenders.append(p)
	if contenders.size() < 2: return
	contenders.shuffle()
	contenders.sort_custom(func(a, b): return state.players[a].x > state.players[b].x)
	var leader: int = contenders.front()
	var trailing: int = contenders.back()
	var front: Dictionary = state.players[leader]
	var back: Dictionary = state.players[trailing]
	var effects := ["movement"]
	if back.mana < back.max_mana and front.mana > 0: effects.append("mana")
	if (back.terrain.size() < 99 or back.magic.size() < 99) and not (front.terrain.is_empty() and front.magic.is_empty()):
		if not available_draws(back).is_empty(): effects.append("card")
	var message := ""
	match effects.pick_random():
		"movement":
			front.movement_delta -= 1
			back.movement_delta += 1
			message = "%s gains one point on their next movement roll and %s loses one."
		"mana":
			front.mana -= 1
			back.mana += 1
			message = "%s gains one mana and %s loses one."
		"card":
			give_random_card(back)
			destroy_random_card(leader)
			message = "%s gains a card and %s loses one."
	state.global_event = {"round":state.round, "text":message % [BOARD.PLAYER_NAMES[trailing], BOARD.PLAYER_NAMES[leader]]}

func available_draws(player: Dictionary) -> Array:
	var kinds := []
	for kind in RUN_RULES.CARDS:
		if player[kind].size() < 99 and (not state[kind + "_deck"].is_empty() or not state[kind + "_discard"].is_empty()):
			kinds.append(kind)
	return kinds

func give_random_card(player: Dictionary) -> String:
	var kinds := available_draws(player)
	if kinds.is_empty(): return ""
	var kind: String = kinds.pick_random()
	var card := draw_card(kind)
	player[kind].append(card)
	return card

func remove_monster(tile_key: String) -> void:
	state.monsters.erase(tile_key)
	state.monster_health.erase(tile_key)
	state.monster_stats.erase(tile_key)
	state.monster_homes.erase(tile_key)

func monster_spawn_columns(x: int) -> Array:
	return range(maxi(1, x - ENCOUNTERS.SPAWN_DISTANCE), mini(RACE_BOARD.BOSS_COLUMN, x + ENCOUNTERS.SPAWN_DISTANCE + 1))

func monster_spawn_chance(terrain: String, column: int) -> int:
	var base: int = ENCOUNTERS.BY_TERRAIN[terrain].chance
	for player in state.players:
		if player.get("conceded", false): continue
		var ahead: int = column - player.x
		if ahead > 0 and ahead <= ENCOUNTERS.SPAWN_DISTANCE:
			return mini(100, base + ENCOUNTERS.FORWARD_SPAWN_BONUS)
	return base

func spawn_monster(p: int) -> void:
	var racer: Dictionary = state.players[p]
	if racer.get("conceded", false): return
	var candidates: Array[Vector2i] = []
	for x in monster_spawn_columns(racer.x):
		for y in range(BOARD.LANES):
			var tile := Vector2i(x, y)
			var tile_key := key(x, y)
			var terrain: String = state.terrain.get(tile_key, "")
			if terrain in ENCOUNTERS.BY_TERRAIN and terrain != "boss" and not state.monsters.has(tile_key) and tile not in state.monster_homes.values() and not BOARD.terrain_occupied(state, [tile]):
				candidates.append(tile)
	if candidates.is_empty(): return
	var tile: Vector2i = candidates.pick_random()
	var tile_key := key(tile.x, tile.y)
	var terrain: String = state.terrain[tile_key]
	if randi_range(1, 100) <= monster_spawn_chance(terrain, tile.x):
		state.monsters[tile_key] = terrain
		var stats := ENCOUNTERS.stats(terrain)
		state.monster_stats[tile_key] = stats
		state.monster_health[tile_key] = stats.hp
		state.monster_homes[tile_key] = tile

func relocate_racer(p: int, destination: Vector2i) -> void:
	var player: Dictionary = state.players[p]
	var source := key(player.x, player.y)
	if state.terrain.get(source, "") == "cracked_ice":
		state.terrain[source] = "pit"
		state.frozen_pits[source] = true
		remove_monster(source)
	var landing := key(destination.x, destination.y)
	if state.terrain.get(landing, "") == "ice": state.terrain[landing] = "cracked_ice"
	player.x = destination.x
	player.y = destination.y

func retreat_tile(contact: Vector2i, distance := 1, allow_occupied := false) -> Vector2i:
	var preferred := contact + Vector2i.LEFT * distance
	var best := Vector2i(-1, -1)
	var best_score := LENGTH * BOARD.LANES
	for x in range(preferred.x + 1):
		for y in range(BOARD.LANES):
			var tile := Vector2i(x, y)
			var score := 2 * (absi(x - preferred.x) + absi(y - preferred.y)) + int(y != preferred.y)
			if score >= best_score or not RACE_BOARD.walkable(state, tile): continue
			if not allow_occupied and BOARD.terrain_occupied(state, [tile]): continue
			best = tile
			best_score = score
	return best

func destroy_random_card(p: int) -> String:
	var player: Dictionary = state.players[p]
	var size: int = player.terrain.size() + player.magic.size()
	if size == 0: return ""
	var index := randi_range(0, size - 1)
	var hand: Array = player.terrain if index < player.terrain.size() else player.magic
	if index >= player.terrain.size(): index -= player.terrain.size()
	var card: String = hand[index]
	hand.remove_at(index)
	return card

func grant_monster_reward(p: int, reward: Array) -> String:
	var cards := PackedStringArray()
	for kind in reward:
		var hand: Array = state.players[p]["terrain" if kind == "bridge" else kind]
		if hand.size() >= 99: continue
		var card := "bridge" if kind == "bridge" else draw_card(kind)
		if card == "": continue
		hand.append(card)
		cards.append(card.capitalize())
	return ", ".join(cards)

func resolve_encounter(p: int, action: String, roll: int) -> void:
	var encounter: Dictionary = state.encounter
	if encounter.has("result"): return
	var monster: Dictionary = ENCOUNTERS.BY_TERRAIN[encounter.monster]
	var player: Dictionary = state.players[p]
	var contact := Vector2i(player.x, player.y)
	var result := ""
	var public_result := ""
	var success := false
	if action == "avoid":
		if not ENCOUNTERS.can_avoid(encounter): return
		encounter.avoid_roll = roll
		success = roll >= ENCOUNTERS.avoid_target(encounter)
		var lost := "" if success else destroy_random_card(p)
		result = "You avoided the %s." % monster.name if success else ("You stayed on the tile and had no cards to lose." if lost.is_empty() else "The %s destroyed your %s card." % [monster.name, lost.capitalize()])
		public_result = "avoided the monster" if success else "failed to avoid the monster"
	else:
		var entry := {"action":action, "value":roll, "damage":0}
		encounter.rolls.append(entry)
		if action == "fight":
			if roll >= monster.target:
				var terrain: String = state.terrain.get(encounter.tile, "")
				var bonus: bool = (player.race == "elf" and terrain in ["forest", "meadow"]) or (player.race == "gnome" and encounter.health > player.hp)
				entry.damage = mini(encounter.health, player.damage + int(bonus))
				encounter.health -= entry.damage
				if encounter.monster == "boss": state.boss.hp = encounter.health
				else: state.monster_health[encounter.tile] = encounter.health
			if encounter.health > 0:
				encounter.step = "block"
				return
			remove_monster(encounter.tile)
			var cards := grant_monster_reward(p, monster.reward)
			result = "You defeated the %s." % monster.name
			if cards != "": result += " Gained " + cards + "."
			public_result = "won the fight"
			success = true
		else:
			if roll < ENCOUNTERS.BLOCK_TARGET:
				entry.damage = clampi(encounter.damage - int(player.race == "gnome"), 0, player.hp)
				player.hp -= entry.damage
			if player.hp > 0:
				encounter.step = "fight"
				return
			var is_boss: bool = encounter.monster == "boss"
			var destination := retreat_tile(contact, 2 if is_boss else 1)
			if is_boss and destination.x < 0:
				destination = retreat_tile(contact, 2, true)
			if destination.x >= 0:
				relocate_racer(p, destination)
				state.last_move_meadow = false
			state.points = 0
			encounter.defeated = true
			public_result = "was pushed back" if destination.x >= 0 else "lost the fight"
			result = "You lost to the %s. %s Your turn ends here." % [monster.name, "You were pushed back." if destination.x >= 0 else "There was no valid retreat tile."]
	encounter.result = result
	var notice_id: int = state.get("encounter_notice", {}).get("id", 0) + 1
	state.encounter_notice = {"id":notice_id, "racer":p, "tile":contact, "text":"%s %s" % [BOARD.PLAYER_NAMES[p], public_result], "success":success}
	if player_in_forest(player) or encounter.monster == "forest": state.encounter_notice.erase("tile")

func encounter_action(p: int, action: String) -> void:
	var encounter: Dictionary = state.encounter
	if encounter.has("result"):
		if action == "continue_encounter": finish_encounter(p)
		return
	if encounter.has("pending"):
		var pending: Dictionary = encounter.pending
		if action == "reroll" and not pending.rerolled and state.players[p].rerolls > 0:
			state.players[p].rerolls -= 1
			pending.value = randi_range(1, 6)
			pending.rerolled = true
			record_sound("roll")
		elif action == "keep_roll":
			encounter.erase("pending")
			resolve_encounter(p, pending.action, pending.value)
		return
	if action != encounter.step and (action != "avoid" or not ENCOUNTERS.can_avoid(encounter)): return
	var roll := randi_range(1, 6)
	record_sound("roll")
	if state.players[p].rerolls > 0:
		encounter.pending = {"action":action, "value":roll, "rerolled":false}
	else:
		resolve_encounter(p, action, roll)

func begin_encounter(p: int, tile: Vector2i) -> bool:
	var tile_key := key(tile.x, tile.y)
	var kind: String = "boss" if tile.x == RACE_BOARD.BOSS_COLUMN and state.boss.hp > 0 else state.monsters.get(tile_key, "")
	if kind.is_empty() or (kind != "boss" and state.players[p].specialty == "drunkard"): return false
	var stats: Dictionary = state.boss if kind == "boss" else state.monster_stats.get(tile_key, {})
	var maximum: int = stats.get("max_hp", ENCOUNTERS.hit_points(ENCOUNTERS.BY_TERRAIN[kind]))
	var health: int = state.boss.hp if kind == "boss" else state.monster_health.get(tile_key, maximum)
	state.encounter = {"tile":tile_key, "monster":kind, "health":health, "max_health":maximum, "damage":stats.get("damage", ENCOUNTERS.POWER[ENCOUNTERS.BY_TERRAIN[kind].power].damage.x), "rolls":[], "step":"fight"}
	state.phase = "encounter"
	state.message = "%s encountered the %s." % [BOARD.PLAYER_NAMES[p], ENCOUNTERS.BY_TERRAIN[kind].name]
	return true

func finish_encounter(p: int) -> void:
	state.encounter.clear()
	state.phase = "move"
	state.message = "%s finished a monster encounter." % BOARD.PLAYER_NAMES[p]
	if state.points == 0: next_move()

func track_step(start: Vector2i, direction: Vector2i, jump: bool, player: Dictionary = {}, forest_stride := false, stop_at_boss := true, forest_followup := false) -> Dictionary:
	var position := start + direction
	var first: String = state.terrain.get(key(position.x, position.y), "")
	if jump:
		if first != "pit": return {}
		position += direction
	if forest_stride:
		if first != "forest": return {}
		position += direction
		if state.terrain.get(key(position.x, position.y)) != "forest": return {}
		if state.monsters.has(key(position.x - direction.x, position.y - direction.y)) and player.get("specialty") != "drunkard": return {}
		if state.portals.has(key(position.x - direction.x, position.y - direction.y)): return {}
	if stop_at_boss and RACE_BOARD.boss_blocks(state, start, position): position.x = RACE_BOARD.BOSS_COLUMN
	if not RACE_BOARD.walkable(state, position): return {}
	var tile: String = state.terrain.get(key(position.x, position.y), "")
	var elf_forest_step: bool = player.get("race") == "elf" and tile == "forest" and not jump and position != start and direction.length_squared() <= 2
	var free_step := elf_forest_step and forest_followup and not forest_stride
	var next_followup := elf_forest_step and (forest_followup if forest_stride else not forest_followup)
	var cost := 0 if free_step else terrain_cost(tile, player.get("race", ""))
	return {"position":position, "cost":cost, "tile":tile, "dx":direction.x, "dy":direction.y, "jump":jump, "forest_stride":forest_stride, "forest_followup":free_step, "next_forest_followup":next_followup}

func terrain_cost(tile: String, race := "") -> int:
	return 2 if tile == "wasteland" or (tile in ["marsh", "swamp"] and race != "orc") else 1

func movement_option(p: int, dx: int, dy: int, jump := false, forest_stride := false) -> Dictionary:
	var player: Dictionary = state.players[p]
	var direction := Vector2i(dx, dy)
	if state.effect == "horse":
		if state.steps > 0 or jump or forest_stride or absi(dx) * absi(dy) != 2 or abs(dx) + abs(dy) != 3: return {}
		var option := track_step(Vector2i(player.x, player.y), direction, false, player)
		if not option.is_empty(): option.cost = 0
		return option
	if absi(dx) > 1 or absi(dy) > 1 or direction == Vector2i.ZERO: return {}
	if dx != 0 and dy != 0 and state.effect != "agility": return {}
	if jump and (state.effect != "jump" or state.jumped or dx != 1 or dy != 0 or forest_stride): return {}
	if forest_stride and (player.get("race") != "elf" or absi(dx) + absi(dy) != 1): return {}
	var option := track_step(Vector2i(player.x, player.y), direction, jump, player, forest_stride, true, state.get("forest_followup", false))
	return option if not option.is_empty() and state.points >= option.cost else {}

func available_moves(p: int) -> Dictionary:
	var choices := {}
	var limit := 2 if state.effect == "horse" else 1
	var racer: Dictionary = state.players[p]
	for dy in range(-limit, limit + 1):
		for dx in range(-limit, limit + 1):
			var option := movement_option(p, dx, dy)
			if not option.is_empty() and RACE_BOARD.can_see(state, racer, option.position): choices[option.position] = option
	for direction: Vector2i in RACE_BOARD.DIRECTIONS:
		var stride := movement_option(p, direction.x, direction.y, false, true)
		if not stride.is_empty() and RACE_BOARD.can_see(state, racer, stride.position): choices[stride.position] = stride
	var jump := movement_option(p, 1, 0, true)
	if not jump.is_empty() and RACE_BOARD.can_see(state, racer, jump.position): choices[jump.position] = jump
	return choices

func reachable_moves(p: int) -> Dictionary:
	if state.effect == "horse": return available_moves(p)
	var player: Dictionary = state.players[p]
	var start := Vector2i(player.x, player.y)
	var queue := [{"pos":start, "points":int(state.points), "jumped":bool(state.jumped), "ice":{}, "forest_followup":state.get("forest_followup", false)}]
	var best := {}
	var reachable := {}
	var cursor := 0
	var directions := RACE_BOARD.DIRECTIONS.duplicate()
	if state.effect == "agility": directions.append_array([Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)])
	while cursor < queue.size():
		var step: Dictionary = queue[cursor]
		cursor += 1
		if step.points <= 0 and not step.forest_followup: continue
		var options: Array[Dictionary] = []
		for direction: Vector2i in directions:
			options.append(track_step(step.pos, direction, false, player, false, true, step.forest_followup))
			if direction == Vector2i.RIGHT and state.effect == "jump" and not step.jumped:
				options.append(track_step(step.pos, direction, true, player))
			if player.get("race") == "elf" and direction in RACE_BOARD.DIRECTIONS:
				options.append(track_step(step.pos, direction, false, player, true, true, step.forest_followup))
		for option in options:
			if option.is_empty(): continue
			var dest: Vector2i = option.position
			if not RACE_BOARD.can_see(state, player, dest): continue
			var tile_key := key(dest.x, dest.y)
			if step.ice.has(tile_key): continue
			var remaining: int = step.points - option.cost
			if remaining < 0: continue
			if option.tile == "meadow" and not state.get("steal_cap", false): remaining += 1
			reachable[dest] = true
			var boss_contact: bool = dest.x == RACE_BOARD.BOSS_COLUMN and state.boss.hp > 0
			var encounter: bool = state.monsters.has(tile_key) and player.get("specialty") != "drunkard"
			if option.tile == "quicksand" or dest.x == LENGTH - 1 or boss_contact or encounter or state.portals.has(tile_key): continue
			var ice: Dictionary = step.ice.duplicate()
			if option.tile == "ice": ice[tile_key] = true
			var jumped: bool = step.jumped or option.jump
			var ice_keys: Array = ice.keys()
			ice_keys.sort()
			var signature := "%s:%s:%s:%s" % [tile_key, jumped, str(ice_keys), option.next_forest_followup]
			if best.get(signature, -1) >= remaining: continue
			best[signature] = remaining
			queue.append({"pos":dest, "points":remaining, "jumped":jumped, "ice":ice, "forest_followup":option.next_forest_followup})
	reachable.erase(start)
	return reachable

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(audio_settings) and audio_settings.is_settings_open(): return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if state.is_empty() or has_node("EncounterDialog") or has_node("RollOverlay"): return
	var slot: int = get_meta("slot", 0)
	if event.keycode == KEY_HOME and is_instance_valid(track_scroll):
		follow_track(state.players[slot].x)
		get_viewport().set_input_as_handled()
		return
	if state.phase != "move" or has_node("SpellChoiceModal"): return
	if current_player() != slot: return
	var direction: Vector2i = {KEY_W:Vector2i.UP, KEY_A:Vector2i.LEFT, KEY_S:Vector2i.DOWN, KEY_D:Vector2i.RIGHT}.get(event.physical_keycode, Vector2i.ZERO)
	if direction != Vector2i.ZERO and not movement_option(slot, direction.x, direction.y).is_empty():
		act("move", {"dx":direction.x, "dy":direction.y})
		get_viewport().set_input_as_handled()

func perform(p: int, action: String, data: Dictionary) -> void:
	if state.is_empty() or p < 0 or p >= state.players.size() or state.players[p].get("conceded", false): return
	if state.phase == "character":
		var race := str(data.get("race", ""))
		var specialty := str(data.get("specialty", ""))
		if action != "character" or state.players[p].has("race") or race not in RUN_RULES.RACES or specialty not in RUN_RULES.SPECIALTIES: return
		set_character(p, race, specialty)
		finish_character_selection()
	elif state.phase == "guess":
		if action != "guess" or not p in state.guess_group or state.guesses.has(str(p)): return
		var value := int(data.get("value", 0))
		if value < 1 or value > 100: return
		state.guesses[str(p)] = value
		resolve_guesses()
	elif state.phase == "terrain":
		if p != current_player(): return
		if action == "skip":
			state.message = "%s skipped terrain." % BOARD.PLAYER_NAMES[p]
			state.players[p].activity = ["Skipped terrain"]
			next_terrain()
		elif action == "place":
			if place(p, str(data.get("card", "")), int(data.get("x", -1)), int(data.get("y", -1))):
				state.message = "%s placed %s." % [BOARD.PLAYER_NAMES[p], data.card]
				next_terrain()
			else: state.message = "Illegal placement. Bridges need a pit or quicksand. Leave every racer a route." if data.get("card") == "bridge" else "Illegal placement. Choose unoccupied tiles that can be replaced and leave every racer a route."
	elif state.phase == "magic":
		if p != current_player(): return
		match action:
			"discard_magic":
				var discarded := str(data.get("card", ""))
				if discarded not in state.players[p].magic: return
				discard_magic_card(p, discarded)
				state.players[p].rerolls += 1
				state.message = "%s discarded a spell and gained a reroll." % BOARD.PLAYER_NAMES[p]
			"trade", "smash", "steal": use_ability(p, action, data)
			"roll": start_movement(p, data)
	elif state.phase == "encounter":
		if p == current_player(): encounter_action(p, action)
	elif state.phase == "move":
		if p != current_player(): return
		match action:
			"end": next_move()
			"move": move_racer(p, data)
			"reroll_movement": reroll_movement(p, data.get("die"))

func use_ability(p: int, action: String, data: Dictionary) -> void:
	var player: Dictionary = state.players[p]
	if action == "steal" and state.get("ability_used", false): return
	match action:
		"trade":
			var cards: Variant = data.get("cards")
			if player.race != "human" or not cards is Array or cards.size() != 3: return
			var remaining: Array = player.terrain.duplicate()
			for card in cards:
				if not card is String or card not in remaining: return
				remaining.erase(card)
			player.terrain = remaining
			state.terrain_discard.append_array(cards)
			var reward := give_random_card(player)
			state.message = "%s traded three terrain cards for %s." % [BOARD.PLAYER_NAMES[p], reward.capitalize()]
		"smash":
			var tile := Vector2i(int(data.get("x", -1)), int(data.get("y", -1)))
			var tile_key := key(tile.x, tile.y)
			if player.race != "orc" or tile not in RACE_BOARD.neighbors(Vector2i(player.x, player.y)) or state.terrain.get(tile_key) != "stone": return
			state.terrain.erase(tile_key)
			state.terrain_anchors.erase(tile_key)
			state.placed_this_turn.erase(tile_key)
			remove_monster(tile_key)
			state.rolls[p] = []
			state.steps = 0
			state.roll_penalty = 0
			state.in_quicksand = false
			player.activity.append("Broke a stone")
			state.message = "%s broke a stone and ended their turn." % BOARD.PLAYER_NAMES[p]
			next_move()
			return
		"steal":
			var target: Variant = data.get("target")
			if player.specialty != "rogue" or not target is int or not valid_opponent(p, target): return
			var victim: Dictionary = state.players[target]
			var options := []
			for kind in RUN_RULES.CARDS:
				if player[kind].size() < 99:
					for card in victim[kind]: options.append([kind, card])
			if options.is_empty():
				state.message = "There is no card you can steal from that racer."
				return
			var stolen: Array = options.pick_random()
			victim[stolen[0]].erase(stolen[1])
			player[stolen[0]].append(stolen[1])
			state.steal_cap = true
			state.message = "%s stole a card from %s." % [BOARD.PLAYER_NAMES[p], BOARD.PLAYER_NAMES[target]]
			state.ability_used = true

func valid_opponent(p: int, target: int) -> bool:
	return target >= 0 and target < state.players.size() and target != p and not state.players[target].get("conceded", false)

func spell_block_reason(player: Dictionary, card: String, check_movement_limit := true) -> String:
	if state.terrain.get(key(player.x, player.y), "") == "cursed ground": return "Cursed Ground"
	if player.mana < RUN_RULES.SPELL_COST[card]: return "Low Mana"
	if check_movement_limit and card == "horse" and state.get("steal_cap", false): return "Movement Capped"
	return ""

func can_cast(player: Dictionary, card: String) -> bool:
	return spell_block_reason(player, card).is_empty()

func start_movement(p: int, data: Dictionary) -> void:
	var player: Dictionary = state.players[p]
	var effect := str(data.get("effect", ""))
	var card := "jump" if effect == "bonus" else effect
	var target := int(data.get("target", -1))
	if effect == "slow" and not valid_opponent(p, target): return
	if card != "":
		if card not in MAGIC or card not in player.magic: return
		if not can_cast(player, card):
			state.message = "You cannot cast this spell here or with your current mana or movement limit."
			return
		if effect in BOARD.TILE_SPELLS:
			var x: Variant = data.get("x")
			var y: Variant = data.get("y")
			if not x is int or not y is int or not BOARD.is_track_tile(x, y): return
			var tile := Vector2i(x, y)
			if not RACE_BOARD.can_see(state, player, tile): return
			match effect:
				"telekinesis":
					var can_push := true
					var source := BOARD.push_source(state, tile)
					for cell in source + BOARD.push_destination(source):
						if not RACE_BOARD.can_see(state, player, cell): can_push = false
					if not can_push or tile not in telekinesis_range(player) or not push_terrain(tile):
						state.message = "Choose a movable obstacle within three tiles in your lane."
						return
				"nuke":
					if not change_terrain("wasteland", [tile], [], true): return
				"wormhole":
					if not RACE_BOARD.place_portal(state, tile):
						state.message = "Choose a traversable tile with room for another portal nearby."
						return
		player.mana -= RUN_RULES.SPELL_COST[card]
		discard_magic_card(p, card)
		record_sound("spell")
	else:
		record_sound("roll")
	state.slow_target_name = ""
	if effect == "slow":
		state.players[target].slow += 2
		state.slow_target_name = BOARD.PLAYER_NAMES[target]
	state.effect = effect
	state.jumped = false
	state.steps = 0
	state.forest_followup = false
	state.last_move_meadow = false
	state.in_quicksand = false
	state.movement_rerolled = []
	state.phase = "move"
	if effect == "horse":
		state.rolls[p] = []
		state.points = 0
		state.roll_penalty = 0
		state.message = "%s can make one knight move." % BOARD.PLAYER_NAMES[p]
		player.activity.append("Knight move · Horse")
		return
	var dice := [randi_range(1, 6)]
	if effect == "dual wielding": dice.append(randi_range(1, 6))
	state.rolls[p] = dice
	state.roll_penalty = player.slow
	player.slow = 0
	state.roll_delta = player.movement_delta
	player.movement_delta = 0
	player.activity.append("")
	update_movement_roll(p)

func update_movement_roll(p: int) -> void:
	var dice: Array = state.rolls[p]
	var effect: String = state.effect
	var bonus := 2 if effect == "haste" else (1 if effect == "bonus" else 0)
	state.points = maxi(0, dice[0] + (dice[1] if dice.size() > 1 else 0) + bonus + state.roll_delta - state.roll_penalty)
	if state.get("steal_cap", false): state.points = mini(1, state.points)
	var spell_text := "no magic" if effect.is_empty() else ("Jump +1" if effect == "bonus" else effect.capitalize())
	if effect == "slow": spell_text += " → " + state.slow_target_name
	var player: Dictionary = state.players[p]
	player.activity[1] = "Rolled %s · %s" % ["+".join(dice.map(func(n): return str(n))), spell_text]
	state.message = "%s rolled %d movement points." % [BOARD.PLAYER_NAMES[p], state.points]
	if state.roll_penalty > 0: state.message += " Slow reduced the roll by %d." % state.roll_penalty

func reroll_movement(p: int, die: Variant) -> void:
	var player: Dictionary = state.players[p]
	if not die is int or die < 0 or die >= state.rolls[p].size() or state.steps > 0: return
	if player.rerolls <= 0 or die in state.movement_rerolled: return
	player.rerolls -= 1
	state.movement_rerolled.append(die)
	state.rolls[p][die] = randi_range(1, 6)
	record_sound("roll")
	update_movement_roll(p)

func move_racer(p: int, data: Dictionary) -> void:
	var option := movement_option(p, int(data.get("dx", 0)), int(data.get("dy", 0)), bool(data.get("jump", false)), bool(data.get("forest_stride", false)))
	if option.is_empty(): return
	var player: Dictionary = state.players[p]
	var landing: Vector2i = option.position
	if not RACE_BOARD.can_see(state, player, landing): return
	relocate_racer(p, landing)
	var arrived := RACE_BOARD.portal_arrival(state, landing)
	if arrived != landing: relocate_racer(p, arrived)
	var tile: String = state.terrain.get(key(arrived.x, arrived.y), "")
	record_sound("step")
	if tile == "forest": state.message = "%s is hidden in forest." % BOARD.PLAYER_NAMES[p]
	else: state.message = "%s %s to tile %d, lane %d." % [BOARD.PLAYER_NAMES[p], "took a wormhole" if arrived != landing else "moved", arrived.x + 1, arrived.y + 1]
	var move_text := "Moving · %d step%s" % [state.steps + 1, "" if state.steps == 0 else "s"]
	if player.activity.size() > 2: player.activity[2] = move_text
	else: player.activity.append(move_text)
	state.points -= option.cost
	state.forest_followup = false
	state.last_move_meadow = tile == "meadow"
	if tile == "meadow" and state.effect != "horse" and not state.get("steal_cap", false):
		state.points += 1
		state.message += " Meadow grants 1 point."
	if tile == "quicksand":
		state.points = 0
		state.in_quicksand = true
		state.message += " Quicksand ends movement."
	state.steps += 1
	if option.jump: state.jumped = true
	if begin_encounter(p, arrived): return
	state.forest_followup = option.next_forest_followup and not state.portals.has(key(landing.x, landing.y))
	if state.points == 0 and state.forest_followup and available_moves(p).is_empty():
		state.forest_followup = false
	if arrived.x == LENGTH - 1:
		state.phase = "won"
		state.message = "%s wins!" % BOARD.PLAYER_NAMES[p]
		log_turn(p, true)
		player.activity[2] = "Won the race!"
		player.last_activity = player.activity.duplicate()
		player.completed_round = state.round
		state.placed_this_turn.clear()
	elif state.points == 0 and not state.forest_followup: next_move()

func discard_magic_card(p: int, card: String) -> void:
	state.players[p].magic.erase(card)
	state.magic_discard.append(card)

func act(action: String, data := {}) -> void:
	if is_instance_valid(lobby) and lobby.online:
		lobby.send_action(action, data)
		return
	if multiplayer.is_server():
		perform(peers.find(1), action, data)
		publish()

@rpc("authority", "call_remote", "reliable")
func receive_state(s: Dictionary, assigned: int) -> void:
	close_rules_editor()
	if is_instance_valid(audio_settings): audio_settings.consume_game_state(s, state.is_empty())
	if state.is_empty():
		notice = ""
		shown_encounter_notice = s.get("encounter_notice", {}).get("id", 0)
	if not state.is_empty() and state.phase == "won" and s.phase == "guess":
		shown_encounter_notice = 0
		last_drawn_phase = ""
		track_scroll_ready = false
		track_scroll_offset = 0
		track_panel = null
	state = s
	if is_instance_valid(audio_settings): audio_settings.update_race_controls()
	set_meta("slot", assigned)
	show_game()

func state_for_seat(seat: int) -> Dictionary:
	var snapshot := state.duplicate(true)
	if state.phase != "move" or seat != current_player(): snapshot.erase("forest_followup")
	if state.phase == "guess":
		snapshot.guess_ready = state.guesses.keys()
		for racer in snapshot.guesses.keys():
			if racer != str(seat): snapshot.guesses.erase(racer)
	snapshot.patrolling_monsters = {}
	for tile_key in snapshot.monsters:
		if state.monster_homes.has(tile_key) and state.monster_homes[tile_key] != RACE_BOARD.coordinates(tile_key):
			snapshot.patrolling_monsters[tile_key] = true
	for private_key in ["target", "terrain_deck", "magic_deck", "terrain_discard", "magic_discard", "ranking_groups", "tie_index", "portal_exits", "monster_homes", "next_curse_id"]:
		snapshot.erase(private_key)
	var viewer: Dictionary = state.players[seat]
	snapshot.fog = state.terrain.get(key(viewer.x, viewer.y), "") == "snow"
	if snapshot.fog:
		snapshot.fog_origin = Vector2i(viewer.x, viewer.y)
		if absi(viewer.x - RACE_BOARD.BOSS_COLUMN) > 3: snapshot.boss = {"hp":0}
		snapshot.log = []
		if " to tile " in snapshot.message or " moved to tile " in snapshot.message:
			snapshot.message = "A racer moved."
		for field in ["terrain", "terrain_anchors", "bridge_base", "frozen_pits", "monsters", "monster_health", "monster_stats", "patrolling_monsters", "placed_this_turn", "portals", "curses"]:
			var tiles: Dictionary = snapshot.get(field, {})
			for tile_key in tiles.keys():
				if not RACE_BOARD.can_see(state, viewer, RACE_BOARD.coordinates(tile_key)): tiles.erase(tile_key)
		for tile_key in snapshot.terrain_anchors.keys():
			if not RACE_BOARD.can_see(state, viewer, snapshot.terrain_anchors[tile_key]): snapshot.terrain_anchors.erase(tile_key)
		var notice_tile: Vector2i = snapshot.get("encounter_notice", {}).get("tile", Vector2i(-1, -1))
		if not RACE_BOARD.can_see(state, viewer, notice_tile): snapshot.get("encounter_notice", {}).erase("tile")
		for tile_key in snapshot.portals:
			var link: Variant = snapshot.portals[tile_key]
			if link is String and not snapshot.portals.has(link): snapshot.portals[tile_key] = true
	for p in range(snapshot.players.size()):
		if p != seat:
			snapshot.players[p].terrain = []
			snapshot.players[p].magic = []
			if player_in_forest(state.players[p]) or not RACE_BOARD.can_see(state, viewer, Vector2i(state.players[p].x, state.players[p].y)):
				snapshot.players[p].hidden_by_fog = snapshot.fog
				snapshot.players[p].x = -1
				snapshot.players[p].y = -1
	if state.phase == "encounter" and seat != current_player(): snapshot.erase("encounter")
	return snapshot

func publish() -> void:
	if has_meta("lobby_engine"):
		get_meta("lobby_hub").publish_game(self)
	else:
		if is_instance_valid(audio_settings): audio_settings.consume_game_state(state, false)
		if is_instance_valid(audio_settings): audio_settings.update_race_controls()
		set_meta("slot", peers.find(1))
		show_game()
	var waiting_for_bot := false
	if state.phase == "character":
		for p in range(peers.size()):
			if peers[p] == 0 and not state.players[p].has("race"): waiting_for_bot = true
	if not bot_scheduled and (waiting_for_bot or state.phase in ["guess", "terrain", "magic", "move", "encounter"]):
		bot_scheduled = true
		var bot_fighting: bool = state.phase == "encounter" and peers[current_player()] == 0
		get_tree().create_timer(0.12 if bot_fighting else 0.65).timeout.connect(bot_step)

func bot_step() -> void:
	bot_scheduled = false
	if not multiplayer.is_server() or state.is_empty(): return
	if state.phase not in ["character", "guess", "terrain", "magic", "move", "encounter"]: return
	if state.phase == "character":
		for p in range(peers.size()):
			if peers[p] == 0 and not state.players[p].has("race"):
				set_character(p, RUN_RULES.RACES.keys().pick_random(), RUN_RULES.SPECIALTIES.keys().pick_random())
		finish_character_selection()
	elif state.phase == "guess":
		if state.guesses.size() < state.guess_group.size(): return
		resolve_guesses()
	elif peers[current_player()] == 0:
		var p := current_player()
		if state.players[p].get("conceded", false):
			if state.phase == "terrain": next_terrain()
			else:
				if state.phase == "magic":
					state.rolls[p] = []
					state.effect = ""
					state.steps = 0
					state.roll_penalty = 0
					state.in_quicksand = false
				next_move()
			publish()
			return
		if state.phase == "terrain":
			var placed := false
			for attempt in range(20):
				if state.players[p].terrain.is_empty(): break
				var target: Dictionary = state.players[state.order[(state.index + 1) % state.order.size()]]
				if player_in_forest(target): target = state.players[p]
				var x := mini(LENGTH - 2, target.x + randi_range(2, 8))
				var terrain_card: String = state.players[p].terrain.pick_random()
				if place(p, terrain_card, x, target.y):
					placed = true
					break
			state.message = "%s %s." % [BOARD.PLAYER_NAMES[p], "placed " + state.players[p].placement.capitalize() if placed else "skipped terrain"]
			if not placed: state.players[p].activity = ["Skipped terrain"]
			next_terrain()
		elif state.phase == "magic":
			var player: Dictionary = state.players[p]
			var effect := ""
			if "jump" in player.magic and bot_has_jump_ahead(player):
				effect = "jump"
			elif "dual wielding" in player.magic: effect = "dual wielding"
			elif "haste" in player.magic: effect = "haste"
			elif "slow" in player.magic: effect = "slow"
			elif "jump" in player.magic: effect = "bonus"
			elif "agility" in player.magic: effect = "agility"
			elif "horse" in player.magic:
				for direction in [Vector2i(2, -1), Vector2i(2, 1)]:
					var horse_step := track_step(Vector2i(player.x, player.y), direction, false, player)
					if not horse_step.is_empty():
						effect = "horse"
						break
			if effect == "" and "telekinesis" in player.magic:
				var ahead := Vector2i(player.x + 1, player.y)
				if state.terrain.get(key(ahead.x, ahead.y), "") in ["stone", "pit", "marsh", "swamp", "quicksand"]:
					perform(p, "roll", {"effect":"telekinesis", "x":ahead.x, "y":ahead.y})
					if state.phase != "magic" or current_player() != p:
						publish()
						return
			var target := -1
			for opponent in range(state.players.size()):
				if opponent == p: continue
				var racer: Dictionary = state.players[opponent]
				if player_in_forest(racer): continue
				if target < 0 or racer.x > state.players[target].x: target = opponent
			if effect == "slow" and target < 0: target = (p + 1) % state.players.size()
			var roll_data := {"effect":effect, "target":target}
			if effect == "" and target >= 0 and "nuke" in player.magic:
				var rival: Dictionary = state.players[target]
				var tile := Vector2i(rival.x + 1, rival.y)
				var ground: String = state.terrain.get(key(tile.x, tile.y), "")
				if (tile.y != player.y or rival.x > player.x) and ground in ["", "meadow", "bridge"] and BOARD.terrain_fits(state, "wasteland", [tile], [], true):
					roll_data = {"effect":"nuke", "x":tile.x, "y":tile.y}
			var card := "jump" if roll_data.effect == "bonus" else String(roll_data.effect)
			if card != "" and not can_cast(player, card): roll_data = {"effect":""}
			perform(p, "roll", roll_data)
			if state.phase == "magic": perform(p, "roll", {"effect":""})
		elif state.phase == "encounter":
			resolve_bot_encounter(p)
		elif state.phase == "move":
			if state.players[p].rerolls > 0 and state.steps == 0 and not state.rolls[p].is_empty() and state.rolls[p][0] <= 2 and 0 not in state.movement_rerolled:
				perform(p, "reroll_movement", {"die":0})
			var option := bot_move_option(p)
			if option.is_empty():
				perform(p, "end", {})
			else:
				perform(p, "move", option)
	else: return
	publish()

func resolve_bot_encounter(p: int) -> void:
	# Bot combat has no die animation or input between rolls. Batch it without
	# monopolizing a frame if a long fight needs more rolls.
	for step in range(24):
		if state.encounter.has("result"):
			perform(p, "continue_encounter", {})
			return
		if state.encounter.has("pending"):
			perform(p, "keep_roll", {})
			continue
		var monster: Dictionary = ENCOUNTERS.BY_TERRAIN[state.encounter.monster]
		var can_avoid := ENCOUNTERS.can_avoid(state.encounter)
		var choice: String = "avoid" if can_avoid and monster.target == 5 else state.encounter.step
		perform(p, choice, {})

func bot_move_option(p: int) -> Dictionary:
	if state.effect == "horse":
		var best := {}
		for option in available_moves(p).values():
			if best.is_empty() or option.position.x > best.position.x: best = option
		return best
	if state.points <= 0:
		for option in available_moves(p).values():
			return option
		return {}
	var player: Dictionary = state.players[p]
	var position := Vector2i(player.x, player.y)
	var can_jump: bool = state.effect == "jump" and not state.jumped
	var path := bot_path(position.x, position.y, can_jump, -1, player)
	if path.is_empty(): return {}
	var offset: Vector2i = path[0] - position
	var option := movement_option(p, signi(offset.x), offset.y, offset.x == 2)
	if not option.is_empty(): return option

	# Save the racer's position if spending the last points would send them on a longer route.
	var affordable_path := bot_path(position.x, position.y, can_jump, state.points, player)
	if affordable_path.size() != path.size(): return {}
	offset = affordable_path[0] - position
	return movement_option(p, signi(offset.x), offset.y, offset.x == 2)

func bot_has_jump_ahead(player: Dictionary) -> bool:
	var previous := Vector2i(player.x, player.y)
	var path := bot_path(player.x, player.y, true)
	for tile in path.slice(0, 2):
		if tile.x - previous.x == 2: return true
		previous = tile
	return false

func bot_path(x: int, y: int, can_jump := false, first_step_budget := -1, player: Dictionary = {}) -> Array:
	# The third coordinate records whether the route has used its one jump.
	var start := Vector3i(x, y, 0 if can_jump else 1)
	var queue: Array[Vector3i] = [start]
	var previous := {start: start}
	var cursor := 0
	while cursor < queue.size():
		var node := queue[cursor]
		cursor += 1
		if node.x == LENGTH - 1:
			var path := []
			while node != start:
				path.push_front(Vector2i(node.x, node.y))
				node = previous[node]
			return path
		var position := Vector2i(node.x, node.y)
		for direction in [Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i(2, 0)]:
			var jump: bool = direction.x == 2
			if jump and node.z == 1: continue
			var option := track_step(position, Vector2i.RIGHT if jump else direction, jump, player, false, false)
			if option.is_empty(): continue
			if node == start and first_step_budget >= 0 and option.cost > first_step_budget: continue
			var next := Vector3i(option.position.x, option.position.y, 1 if jump else node.z)
			if previous.has(next): continue
			previous[next] = node
			queue.append(next)
	return []

func show_game_old() -> void:
	clear_ui()
	var slot: int = get_meta("slot", 0)
	label("FUNNY STEPS   |   You: Player %d   |   Round %d   |   Phase: %s" % [slot + 1, state.round, state.phase])
	label(state.message)
	if state.phase == "guess":
		label("Visible guesses: %s" % str(state.guesses))
		if slot in state.guess_group and not state.guesses.has(str(slot)):
			guess = SpinBox.new()
			guess.min_value = 1
			guess.max_value = 100
			guess.value = 50
			root.add_child(guess)
			button("Submit guess", func(): act("guess", {"value":int(guess.value)}))
		return
	if state.phase != "won":
		label("Order: %s   |   Acting: Player %d   |   Points: %d   |   Effect: %s" % [str(state.order.map(func(p): return p + 1)), current_player() + 1, state.points, state.effect])
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 240)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = LENGTH
	scroll.add_child(grid)
	for y in range(4):
		for x in range(LENGTH):
			var b := Button.new()
			b.custom_minimum_size = Vector2(42, 44)
			var terrain: String = state.terrain.get(key(x, y), "")
			var content := "." if terrain == "" else terrain.left(1).to_upper()
			for i in range(4):
				if state.players[i].x == x and state.players[i].y == y: content += str(i + 1)
			b.text = content
			b.tooltip_text = "Column %d, lane %d: %s" % [x + 1, y + 1, terrain if terrain != "" else "empty"]
			if terrain == "stone": b.modulate = Color.LIGHT_SLATE_GRAY
			elif terrain == "pit": b.modulate = Color.SANDY_BROWN
			elif terrain == "marsh": b.modulate = Color.LIGHT_GREEN
			b.disabled = state.phase != "terrain" or current_player() != slot or selected == ""
			b.pressed.connect(func(): act("place", {"card":selected, "x":x, "y":y}))
			grid.add_child(b)
	label("Tiles: S = stone, P = pit, M = marsh; numbers show players. Scroll horizontally to see the track.")
	label("Your terrain: %s   |   Your magic: %s" % [str(state.players[slot].terrain), str(state.players[slot].magic)])
	if state.phase == "won": return
	if current_player() != slot:
		label("Waiting for Player %d." % (current_player() + 1))
		return
	var controls := HBoxContainer.new()
	root.add_child(controls)
	if state.phase == "terrain":
		label("Select terrain, then click a tile. Selected: " + selected)
		for card in TERRAIN:
			button(card.capitalize(), func(): selected = card; show_game(), controls, not card in state.players[slot].terrain)
		button("Skip terrain", func(): selected = ""; act("skip"), controls)
	elif state.phase == "magic":
		button("Roll without magic", func(): act("roll", {"effect":""}), controls)
		button("Haste + roll", func(): act("roll", {"effect":"haste"}), controls, not "haste" in state.players[slot].magic)
		button("Jump over pit + roll", func(): act("roll", {"effect":"jump"}), controls, not "jump" in state.players[slot].magic)
		button("Jump: +1 point + roll", func(): act("roll", {"effect":"bonus"}), controls, not "jump" in state.players[slot].magic)
		button("Agility + roll", func(): act("roll", {"effect":"agility"}), controls, not "agility" in state.players[slot].magic)
	elif state.phase == "move":
		for direction in [["Forward", 1, 0], ["Back", -1, 0], ["Up", 0, -1], ["Down", 0, 1]]:
			button(direction[0], func(): act("move", {"dx":direction[1], "dy":direction[2]}), controls)
		button("Jump forward", func(): act("move", {"dx":1, "dy":0, "jump":true}), controls, state.effect != "jump" or state.jumped)
		button("End turn", func(): act("end"), controls)
		if state.effect == "agility":
			var diagonals := HBoxContainer.new()
			root.add_child(diagonals)
			for direction in [["Forward up", 1, -1], ["Forward down", 1, 1], ["Back up", -1, -1], ["Back down", -1, 1]]:
				button(direction[0], func(): act("move", {"dx":direction[1], "dy":direction[2]}), diagonals)

func panel_box(parent: Node, color := Color("1c2c3e")) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = color.lightened(0.16)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	return box

func text_label(parent: Node, text: String, font_size := 14, color := Color("e6eef8"), wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l

func compact_label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var item := text_label(parent, text, font_size, color)
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.clip_text = true
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.tooltip_text = text
	return item

func stat_marker(parent: Node, text: String, tip: String, color: Color, font_size := 14) -> Label:
	var item := text_label(parent, text, font_size, color)
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.tooltip_text = tip
	return item

func select_terrain(card: String) -> void:
	selected = "" if selected == card else card
	show_game()

func follow_track(column: int) -> void:
	await get_tree().process_frame
	if is_instance_valid(track_scroll) and is_instance_valid(board_view):
		track_scroll.scroll_horizontal = maxi(0, int(BOARD.TRACK_ORIGIN.x + (column + 0.5) * board_view.tile_size() - track_scroll.size.x / 2.0))

func show_opening() -> void:
	var continuing_guess: bool = state.phase == "guess" and is_instance_valid(guess_entry) and guess_entry.is_inside_tree()
	var draft := guess_entry.text if continuing_guess else ""
	var caret := guess_entry.caret_column if continuing_guess else 0
	guess_entry = null
	track_panel = null
	track_scroll = null
	clear_ui()
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	var box := panel_box(center, Color("213c46"))
	box.get_parent().custom_minimum_size = Vector2(380, 220)
	if not notice.is_empty(): text_label(box, notice, 15, Color("ffcf74"), true)
	var slot: int = get_meta("slot", 0)
	if state.phase != "standings":
		text_label(box, "YOU ARE  %s  %s" % [BOARD.PLAYER_ICONS[slot], BOARD.PLAYER_NAMES[slot]], 18, COLORS[slot])
	if state.phase == "guess":
		box.get_parent().custom_minimum_size.x = 460
		text_label(box, "GUESS THE NUMBER", 24, Color("ffcf74"))
		text_label(box, "Choose a number from 1 to 100. Closest goes first.", 15, Color("bed0e4"), true)
		var ready: Array = state.get("guess_ready", state.guesses.keys())
		if slot in state.guess_group and not state.guesses.has(str(slot)):
			var entry := LineEdit.new()
			entry.name = "GuessEntry"
			guess_entry = entry
			entry.placeholder_text = "Your guess (1–100)"
			entry.text = draft
			entry.caret_column = caret
			var guess_row := HBoxContainer.new()
			box.add_child(guess_row)
			entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			entry.custom_minimum_size.y = 36
			guess_row.add_child(entry)
			var error := text_label(box, "", 14, Color("ffb39b"), true)
			entry.text_changed.connect(func(_value): error.text = "")
			var random_button := button("Random", func(): entry.text = str(randi_range(1, 100)); error.text = "", guess_row)
			random_button.tooltip_text = "Choose a random number"
			var submit := func():
				if entry.text.is_valid_int() and int(entry.text) >= 1 and int(entry.text) <= 100:
					act("guess", {"value":int(entry.text)})
				else:
					error.text = "Enter a whole number from 1 to 100."
					entry.grab_focus()
					entry.select_all()
			entry.text_submitted.connect(func(_value): submit.call())
			primary_button("Submit guess", submit, box).custom_minimum_size.y = 36
			entry.call_deferred("grab_focus")
		else:
			text_label(box, "Guess submitted" if state.guesses.has(str(slot)) else "Waiting for the tied racers…", 17)
		var status := HBoxContainer.new()
		status.add_theme_constant_override("separation", 8)
		box.add_child(status)
		for p: int in state.guess_group:
			var racer := panel_box(status, Color("192d37"))
			racer.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
			text_label(racer, "%s %s" % [BOARD.PLAYER_ICONS[p], BOARD.PLAYER_NAMES[p]], 14, COLORS[p])
			text_label(racer, "Ready" if str(p) in ready else "Guessing…", 13, Color("8adbbb") if str(p) in ready else Color("bed0e4"))
	elif state.phase == "reveal":
		text_label(box, "THE 100-SIDED DIE", 20, Color("ffcf74"))
		var number := text_label(box, "?", 52, Color.WHITE)
		var tween := box.create_tween()
		tween.tween_method(func(value): number.text = str(value), 1, int(state.reveal_target), 1.3)
		var names := PackedStringArray()
		for p in state.reveal_winners: names.append(BOARD.PLAYER_NAMES[p])
		var winner := text_label(box, "", 19)
		tween.tween_callback(func(): winner.text = "%s %s closest!" % [" & ".join(names), "is" if names.size() == 1 else "are"])
	else:
		box.get_parent().custom_minimum_size.x = 520
		text_label(box, "STARTING ORDER", 24, Color("ffcf74"))
		var lineup := HBoxContainer.new()
		lineup.add_theme_constant_override("separation", 8)
		box.add_child(lineup)
		for i in range(state.order.size()):
			var p: int = state.order[i]
			var racer := panel_box(lineup, COLORS[p].darkened(0.76))
			racer.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
			text_label(racer, "%d  %s" % [i + 1, BOARD.PLAYER_ICONS[p]], 24, COLORS[p])
			text_label(racer, BOARD.PLAYER_NAMES[p] + (" · You" if p == slot else ""), 15)
		text_label(box, "The race is about to begin…", 14, Color("bed0e4"))

func action_card(parent: Node, title: String, subtitle: String, callback: Callable) -> void:
	var card := Button.new()
	card.text = title + "\n" + subtitle
	card.custom_minimum_size = Vector2(125, 72)
	card.add_theme_font_size_override("font_size", 14)
	for style_name in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("365169") if style_name == "hover" else Color("263c50")
		style.border_color = Color("ffcf74")
		style.set_border_width_all(2)
		style.set_corner_radius_all(8)
		card.add_theme_stylebox_override(style_name, style)
	card.pressed.connect(callback)
	parent.add_child(card)

func show_turn_status(slot: int, message: String) -> void:
	var status := HBoxContainer.new()
	status.custom_minimum_size.y = maxf(24, status.get_theme_font("font", "Label").get_height(16))
	status.add_theme_constant_override("separation", 18)
	root.add_child(status)
	var phase_title: String = {"terrain":"PLACE TERRAIN", "magic":"ROLL & MAGIC", "move":"MOVE", "encounter":"ENCOUNTER", "won":"RACE COMPLETE"}[state.phase]
	var tint := Color("ffcf74")
	if state.phase != "won":
		var player := current_player()
		tint = COLORS[player]
		var turn_owner: String = "Your turn" if player == slot else BOARD.PLAYER_NAMES[player] + "’s turn"
		phase_title = "%s  •  %s" % [phase_title, turn_owner]
	text_label(status, phase_title, 15, tint)
	var event: Dictionary = state.get("global_event", {})
	if not event.is_empty() and event.round == state.round - 1:
		compact_label(status, "⇄  " + String(event.text), 14, Color("ffcf74"))
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		status.add_child(spacer)
	if state.phase in ["move", "encounter"]:
		if state.effect == "horse" and state.phase == "move":
			compact_label(status, "♞  Choose a highlighted tile", 16, tint).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			return
		var points := "➜  %d" % state.points
		var hint := "%d movement points" % state.points
		if state.get("last_move_meadow", false):
			points = "✿  +1     " + points
			hint += " · Meadow: −1 step +1 bonus"
		if state.points == 0 and state.phase == "move" and not message.is_empty():
			if state.get("forest_followup", false):
				message = "Forest stride · One free step"
			var no_moves := compact_label(status, message, 14, tint)
			no_moves.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		else:
			stat_marker(status, points, hint, tint, 16)
	elif not message.is_empty():
		var caption := compact_label(status, message, 14, Color("bed0e4"))
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func show_racer_progress(card: Node, position: int, player: int) -> void:
	var progress := ProgressBar.new()
	progress.show_percentage = false
	progress.custom_minimum_size.y = 6
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	progress.max_value = LENGTH - 1
	progress.value = position
	var background := StyleBoxFlat.new()
	background.bg_color = Color("102033")
	background.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = COLORS[player]
	fill.set_corner_radius_all(3)
	progress.add_theme_stylebox_override("background", background)
	progress.add_theme_stylebox_override("fill", fill)
	card.add_child(progress)

func show_hand(parent: Node, player: Dictionary, board, can_place_terrain: bool, trade_zone: Control = null, offer := Callable()) -> void:
	var kinds := ["terrain"] if trade_zone else ["terrain", "magic"]
	var active_kind := ""
	if trade_zone or can_place_terrain:
		active_kind = "terrain"
	elif state.phase == "magic" and current_player() == int(get_meta("slot", 0)):
		active_kind = "magic"
	for kind in kinds:
		var page_key: String = "trade" if trade_zone else kind
		var cards: Array = player[kind]
		var stacks := {}
		for card in cards:
			stacks[card] = stacks.get(card, 0) + 1
		var tray := panel_box(parent, Color("15262f") if kind == "terrain" else Color("242538"))
		tray.name = "TerrainHand" if kind == "terrain" else "SpellHand"
		var inset: StyleBoxFlat = tray.get_parent().get_theme_stylebox("panel").duplicate()
		var accent := Color("a9e0bf") if kind == "terrain" else Color("d5b8ff")
		if kind == active_kind:
			inset.bg_color = inset.bg_color.lerp(accent, 0.13)
			inset.border_color = accent.darkened(0.27)
			inset.set_border_width(SIDE_LEFT, 4)
		elif not active_kind.is_empty():
			tray.get_parent().modulate = Color("b9becb")
		inset.content_margin_top = 4
		inset.content_margin_bottom = 4
		tray.get_parent().add_theme_stylebox_override("panel", inset)
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = HAND_CARD_SIZE.y
		tray.add_child(row)
		var title := text_label(row, "%s\n%d cards" % ["Terrain" if kind == "terrain" else "Spells", cards.size()], 13, accent.lightened(0.3) if kind == active_kind else accent)
		title.custom_minimum_size.x = 64
		var space := Control.new()
		space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(space)
		if cards.is_empty():
			var empty := text_label(space, "No cards", 13, Color("a6bacb"))
			empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			hand_pages[page_key] = 0
			continue
		var faces: Array[Control] = []
		for card in stacks:
			faces.append(add_hand_card(space, player, board, can_place_terrain, card, stacks[card], trade_zone, offer))
		var nav := HBoxContainer.new()
		nav.name = "HandPages"
		nav.add_theme_constant_override("separation", 3)
		nav.alignment = BoxContainer.ALIGNMENT_CENTER
		var back := Button.new()
		back.name = "PreviousPage"
		back.text = "‹"
		nav.add_child(back)
		var page_label := text_label(nav, "", 12, Color("bed0e4"))
		page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var next := Button.new()
		next.name = "NextPage"
		next.text = "›"
		nav.add_child(next)
		back.tooltip_text = "Previous %s cards" % kind
		next.tooltip_text = "Next %s cards" % kind
		for arrow in [back, next]:
			arrow.custom_minimum_size = Vector2(27, 30)
			arrow.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		space.add_child(nav)
		nav.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		nav.offset_left = -HAND_PAGE_WIDTH
		var layout := func(change: int):
			if space.size.x < 1.0: return
			var spacing := float(HAND_CARD_GAP)
			var fit_width := floorf((space.size.x + spacing) / faces.size()) - spacing
			var paged := fit_width < 100.0
			var width := HAND_CARD_SIZE.x if paged else minf(HAND_CARD_SIZE.x, fit_width)
			var pitch := width + spacing
			var available_width := space.size.x - (HAND_PAGE_WIDTH if paged else 0)
			var capacity := maxi(1, floori((available_width + spacing) / pitch))
			var last_page := ceili(float(faces.size()) / capacity) - 1
			var page := clampi(int(hand_pages.get(page_key, 0)) + change, 0, last_page)
			hand_pages[page_key] = page
			nav.visible = paged
			back.disabled = page == 0
			next.disabled = page == last_page
			page_label.text = "%d/%d" % [page + 1, last_page + 1]
			var first := page * capacity
			for i in range(faces.size()):
				faces[i].visible = i >= first and i < first + capacity
				if faces[i].visible:
					faces[i].size.x = width
					faces[i].position.x = (i - first) * pitch
		back.pressed.connect(func(): layout.call(-1))
		next.pressed.connect(func(): layout.call(1))
		space.resized.connect(func(): layout.call(0))
		layout.call_deferred(0)

func add_hand_card(parent: Control, player: Dictionary, board, can_place_terrain: bool, card: String, copies: int, trade_zone: Control = null, offer := Callable()) -> Control:
	var symbols := {"horse":"♞", "wormhole":"◎", "telekinesis":"⇢", "haste":"»", "jump":"↑", "agility":"↗", "slow":"↓", "dual wielding":"⚄", "nuke":"✹"}
	var effects := {"cursed ground":"Spreads", "graveyard":"2 × 2", "snow":"Fog", "marsh":"2 points", "swamp":"2 × 2", "ice":"Once", "quicksand":"Ends move", "meadow":"+1 point", "bridge":"Covers hazard", "forest":"2 × 2", "telekinesis":"Range ±3", "haste":"+2 points", "slow":"−2 next roll", "dual wielding":"+1 die", "nuke":"Rare"}
	var cast_turn: bool = state.phase == "magic" and current_player() == int(get_meta("slot", 0))
	var accent: Color = BOARD.TERRAIN_COLORS.get(card, Color("d5b8ff"))
	if RUN_RULES.SPELL_COST.get(card, 0) == 3: accent = Color("f7d283")
	var blocked := spell_block_reason(player, card, cast_turn) if card in MAGIC else ""
	var face = TERRAIN_CARD.new()
	face.tooltip_text = spell_description(card) if card in MAGIC else CARD_DESCRIPTIONS[card]
	if not blocked.is_empty():
		var reason := "Requires %d mana. You have %d." % [RUN_RULES.SPELL_COST[card], player.mana] if blocked == "Low Mana" else blocked
		face.tooltip_text += "\nCannot cast · " + reason
	if trade_zone:
		face.terrain = card
		face.drag_as_card = true
		face.mouse_default_cursor_shape = Control.CURSOR_DRAG
		face.card_clicked.connect(offer)
		var mark_drop := func(highlight: bool):
			trade_zone.self_modulate = Color("a9ffd4") if highlight else Color.WHITE
		face.drag_updated.connect(func(_card, position): mark_drop.call(trade_zone.get_global_rect().has_point(position)))
		face.drag_cancelled.connect(mark_drop.bind(false))
		face.drag_released.connect(func(item, position):
			mark_drop.call(false)
			if trade_zone.get_global_rect().has_point(position): offer.call(item))
	elif can_place_terrain and card in TERRAIN:
		face.terrain = card
		face.measure_tile = board.tile_size
		face.preview_board = board
		face.mouse_default_cursor_shape = Control.CURSOR_DRAG
		face.drag_updated.connect(board.update_card_target)
		face.drag_released.connect(board.drop_card)
		face.drag_cancelled.connect(board.clear_card_target)
		face.card_clicked.connect(select_terrain)
	elif cast_turn and card in MAGIC:
		var can_cast_card := blocked.is_empty()
		face.terrain = card
		face.is_spell = true
		face.measure_tile = board.tile_size
		face.mouse_default_cursor_shape = Control.CURSOR_DRAG
		face.drag_updated.connect(func(spell, position):
			var over_discard := is_spell_discard_target(position)
			if can_cast_card and not over_discard:
				update_spell_drag(spell, position, board)
			else:
				clear_spell_drag(board)
			mark_spell_discard_target(over_discard))
		face.drag_cancelled.connect(func(): clear_spell_drag(board))
		face.drag_released.connect(func(spell, position):
			if is_spell_discard_target(position):
				clear_spell_drag(board)
				act("discard_magic", {"card":spell})
				return
			if not can_cast_card:
				clear_spell_drag(board)
				return
			update_spell_drag(spell, position, board)
			var target: int = spell_panel_target if spell_panel_target >= 0 else board.spell_target
			var target_tile: Vector2i = board.spell_board_tile
			clear_spell_drag(board)
			if target < 0: return
			if spell in BOARD.TILE_SPELLS: act("roll", {"effect":spell, "x":target_tile.x, "y":target_tile.y})
			elif spell == "slow": act("roll", {"effect":"slow", "target":target})
			elif spell == "jump": choose_magic(spell, int(get_meta("slot", 0)))
			else: act("roll", {"effect":spell}))
		if can_cast_card:
			face.card_clicked.connect(func(spell): choose_magic(spell, int(get_meta("slot", 0))))
	face.name = card.capitalize().replace(" ", "") + "Card"
	face.tooltip_text = "%s\n%d in hand" % [face.tooltip_text, copies]
	if trade_zone:
		face.focus_mode = Control.FOCUS_ALL
		face.tooltip_text += "\nClick or drag into the trade area."
	elif can_place_terrain and card in TERRAIN or cast_turn and card in MAGIC and blocked.is_empty():
		face.focus_mode = Control.FOCUS_ALL
		face.tooltip_text += "\nClick or press Enter to select. You can also drag it."
	if cast_turn and card in MAGIC:
		face.tooltip_text += "\nDrop on Discard for reroll to discard one copy."
	var highlighted := card == selected or card == magic_choice
	var style := StyleBoxFlat.new()
	style.bg_color = Color("382f4a") if card in MAGIC else Color("263c37")
	style.border_color = accent.darkened(0.45)
	style.set_border_width_all(1)
	if highlighted:
		style.bg_color = style.bg_color.lightened(0.16)
		style.border_color = accent.lightened(0.2)
		style.set_border_width_all(2)
	elif not blocked.is_empty():
		style.bg_color = Color("2c2938")
		style.border_color = Color("695369")
	style.set_corner_radius_all(7)
	style.content_margin_left = 5
	style.content_margin_right = 5
	face.add_theme_stylebox_override("panel", style)
	var stack := Control.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.size = HAND_CARD_SIZE
	stack.hide()
	parent.add_child(stack)
	var back_count := mini(copies - 1, 3)
	var back_style: StyleBoxFlat = style.duplicate()
	back_style.bg_color = style.bg_color.darkened(0.4)
	back_style.border_color = style.border_color.lightened(0.28)
	back_style.set_border_width_all(1)
	for layer in range(back_count, 0, -1):
		var back := Panel.new()
		back.name = "CardBack%d" % layer
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_theme_stylebox_override("panel", back_style)
		stack.add_child(back)
		back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		back.offset_left = layer * CARD_BACK_OFFSET
		back.offset_right = (layer - back_count) * CARD_BACK_OFFSET
		back.offset_top = layer * 2
		back.offset_bottom = -layer * 2
	stack.add_child(face)
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.offset_right = -back_count * CARD_BACK_OFFSET
	if not face.terrain.is_empty():
		var hover: StyleBoxFlat = style.duplicate()
		hover.bg_color = style.bg_color.lightened(0.09)
		hover.border_color = accent.lightened(0.32)
		var refresh := func():
			face.add_theme_stylebox_override("panel", hover if face.get_rect().has_point(stack.get_local_mouse_position()) or face.has_focus() else style)
		face.mouse_entered.connect(refresh)
		face.mouse_exited.connect(refresh)
		face.focus_entered.connect(refresh)
		face.focus_exited.connect(refresh)
	var content := HBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 3)
	face.add_child(content)
	var icon_column := VBoxContainer.new()
	icon_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_column.alignment = BoxContainer.ALIGNMENT_CENTER
	icon_column.add_theme_constant_override("separation", 0)
	content.add_child(icon_column)
	if card in TERRAIN:
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(22, 20)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_column.add_child(icon)
		icon.draw.connect(func(): BOARD.draw_terrain(icon, card, icon.size * 0.5, 9.0))
	else:
		var symbol := text_label(icon_column, symbols[card], 16, accent)
		symbol.custom_minimum_size.x = 22
		symbol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		symbol.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		symbol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if copies > 1:
		var count := text_label(icon_column, "×%d" % copies, 9, Color("e6eef8"))
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var details := VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.alignment = BoxContainer.ALIGNMENT_CENTER
	details.add_theme_constant_override("separation", 0)
	content.add_child(details)
	var caption := text_label(details, card.capitalize(), 10 if card in ["cursed ground", "dual wielding"] else 11)
	caption.clip_text = true
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hint_text: String = "%d mana" % RUN_RULES.SPELL_COST[card] if card in MAGIC else effects.get(card, "")
	if not blocked.is_empty(): hint_text = blocked
	if not hint_text.is_empty():
		var hint := text_label(details, hint_text, 10, Color("ffb9bf") if not blocked.is_empty() else accent.lightened(0.25))
		hint.clip_text = true
		hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return stack

func update_spell_drag(card: String, position: Vector2, board) -> void:
	var slot: int = get_meta("slot", 0)
	if card in BOARD.TILE_SPELLS and board.tile_spell != card:
		update_tile_spell_targets(board, board.game_state, slot, card)
	board.update_spell_target(card, position)
	spell_panel_target = -1
	for p in range(player_panels.size()):
		var panel := player_panels[p]
		if not is_instance_valid(panel): continue
		panel.add_theme_stylebox_override("panel", player_panel_styles[p])
		if card == "slow" and p != slot and panel.get_global_rect().has_point(position):
			spell_panel_target = p
			var highlight: StyleBoxFlat = player_panel_styles[p].duplicate()
			highlight.border_color = Color("e9bdff")
			highlight.set_border_width_all(3)
			highlight.bg_color = highlight.bg_color.lerp(Color("8a5cb0"), 0.35)
			panel.add_theme_stylebox_override("panel", highlight)

func clear_spell_drag(board) -> void:
	mark_spell_discard_target(false)
	board.clear_spell_target()
	if board.tile_spell != magic_choice:
		update_tile_spell_targets(board, board.game_state, int(get_meta("slot", 0)), magic_choice)
	spell_panel_target = -1
	for p in range(player_panels.size()):
		if is_instance_valid(player_panels[p]):
			player_panels[p].add_theme_stylebox_override("panel", player_panel_styles[p])

func is_spell_discard_target(position: Vector2) -> bool:
	return is_instance_valid(discard_drop_button) and not discard_drop_button.disabled and discard_drop_button.get_global_rect().has_point(position)

func mark_spell_discard_target(highlight: bool) -> void:
	if not is_instance_valid(discard_drop_button): return
	var variation := &"PrimaryButton" if highlight else &"Button"
	if discard_drop_button.theme_type_variation == variation: return
	discard_drop_button.theme_type_variation = variation
	discard_drop_button.text = "Release to discard" if highlight else "Discard for reroll"

func spell_description(card: String) -> String:
	return "%d mana · %s" % [RUN_RULES.SPELL_COST[card], CARD_DESCRIPTIONS[card]]

func choose_magic(card: String, slot: int) -> void:
	if card in BOARD.TILE_SPELLS:
		magic_choice = "" if magic_choice == card else card
		show_game()
		return
	if magic_choice != "":
		magic_choice = ""
		show_game()
	var dialog := magic_dialog("SpellChoiceModal", card.to_upper(), spell_description(card), 400 if card != "slow" else 480)
	var modal: ColorRect = dialog.modal
	var content: VBoxContainer = dialog.content
	var choices := HBoxContainer.new()
	choices.alignment = BoxContainer.ALIGNMENT_CENTER
	choices.add_theme_constant_override("separation", 12)
	content.add_child(choices)
	if card == "jump":
		action_card(choices, "↑  JUMP", "Clear one pit", func(): modal.queue_free(); act("roll", {"effect":"jump"}))
		action_card(choices, "+1  MOVE", "Extra movement", func(): modal.queue_free(); act("roll", {"effect":"bonus"}))
	elif card == "slow":
		for opponent in range(state.players.size()):
			if opponent != slot:
				action_card(choices, "SLOW", BOARD.PLAYER_NAMES[opponent], func(): modal.queue_free(); act("roll", {"effect":"slow", "target":opponent}))
	else:
		action_card(choices, "PLAY", "Make a knight move" if card == "horse" else "Roll with " + card.capitalize(), func(): modal.queue_free(); act("roll", {"effect":card}))
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(footer)
	button("Cancel", modal.queue_free, footer)

func choose_magic_discard(slot: int) -> void:
	if state.is_empty() or state.phase != "magic" or current_player() != slot: return
	var hand: Array = state.players[slot].magic
	if hand.is_empty() or has_node("DiscardMagicModal"): return
	var dialog := magic_dialog("DiscardMagicModal", "DISCARD MAGIC", "Discard one spell to gain a reroll. You can still cast another spell or roll.", 400)
	var modal: ColorRect = dialog.modal
	var content: VBoxContainer = dialog.content
	for card in MAGIC:
		var copies := hand.count(card)
		if copies == 0: continue
		var caption: String = card.capitalize()
		if copies > 1: caption += " ×%d" % copies
		var choice := button(caption, func():
			modal.queue_free()
			act("discard_magic", {"card":card}), content)
		choice.custom_minimum_size.y = 36
		choice.tooltip_text = CARD_DESCRIPTIONS[card]
	var cancel := button("Cancel", modal.queue_free, content)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_END
	cancel.grab_focus.call_deferred()

func magic_dialog(dialog_name: String, title: String, description: String, width: int) -> Dictionary:
	var modal := ColorRect.new()
	modal.name = dialog_name
	modal.color = Color(0.02, 0.05, 0.10, 0.72)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.z_index = 50
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := panel_box(center, Color("1c2c3e"))
	content.get_parent().custom_minimum_size.x = width
	content.add_theme_constant_override("separation", 14)
	if title != "": text_label(content, title, 21, Color("ffcf74"))
	if description != "": text_label(content, description, 15, Color("e6eef8"), true)
	return {"modal": modal, "content": content}

func add_movement_rerolls(parent: BoxContainer, slot: int) -> Button:
	if state.points > 0 or state.steps != 0 or state.players[slot].rerolls <= 0: return null
	var first: Button
	var rerolled: Array = state.get("movement_rerolled", [])
	var dice: Array = state.rolls[slot]
	for i in range(dice.size()):
		if i in rerolled: continue
		var caption := "Reroll %d" % dice[i] if dice.size() == 1 else "Reroll die %d (%d)" % [i + 1, dice[i]]
		var reroll := primary_button(caption, func(): act("reroll_movement", {"die":i}), parent)
		reroll.custom_minimum_size.y = 36
		reroll.tooltip_text = "Spend one reroll to replace this die."
		if first == null: first = reroll
	return first

func show_roll_overlay(slot: int, rerolled_die: int) -> void:
	var values: Array = state.rolls[slot].duplicate()
	if values.is_empty() or has_node("RollOverlay"): return
	var dialog := magic_dialog("RollOverlay", "Movement roll", "", 440)
	var modal: ColorRect = dialog.modal
	var content: VBoxContainer = dialog.content
	modal.z_index = 60
	modal.focus_mode = Control.FOCUS_ALL
	modal.grab_focus()
	board_view.hide_move_highlights = true
	board_view.overlay.queue_redraw()
	var previous_board: WeakRef = weakref(board_view)
	modal.tree_exiting.connect(func():
		var board = previous_board.get_ref()
		if not is_instance_valid(board): return
		board.hide_move_highlights = false
		if is_instance_valid(board.overlay): board.overlay.queue_redraw())
	var dice_row := HBoxContainer.new()
	dice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dice_row.add_theme_constant_override("separation", 12)
	content.add_child(dice_row)
	var animated := []
	var animated_values := []
	for i in range(values.size()):
		var die := add_encounter_die(dice_row, int(values[i]))
		if rerolled_die < 0 or i == rerolled_die:
			animated.append(die)
			animated_values.append(values[i])
	var result := text_label(content, "Rolling…", 26, Color("ffcf74"))
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var details := text_label(content, "", 14, Color("bed0e4"), true)
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hint := text_label(content, "Click anywhere to continue", 13, Color("9eafc4"))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for control in modal.find_children("*", "Control", true, false):
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.gui_input.connect(func(event: InputEvent):
		if event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
			modal.accept_event()
			modal.queue_free())
	var points: int = state.points
	var parts := PackedStringArray(["Dice " + " + ".join(values.map(func(value): return str(value)))])
	if state.effect == "haste": parts.append("Haste +2")
	elif state.effect == "bonus": parts.append("Jump +1")
	var delta: int = state.get("roll_delta", 0)
	if delta != 0: parts.append("Ability %+d" % delta)
	var penalty: int = state.get("roll_penalty", 0)
	if penalty > 0: parts.append("Slow −%d" % penalty)
	if state.get("steal_cap", false): parts.append("Steal: max 1 point")
	var animation := animate_dice(modal, animated, animated_values)
	animation.tween_callback(func():
		result.text = "%d movement point%s" % [points, "" if points == 1 else "s"]
		details.text = "   ·   ".join(parts)
		if points == 0: result.add_theme_color_override("font_color", Color("ffb39b")))
	if points > 0:
		animation.tween_interval(1.19)
		animation.tween_callback(modal.queue_free)

func animate_dice(owner_node: Control, dice_nodes: Array, values: Array) -> Tween:
	var animation := owner_node.create_tween()
	var cosmetic_rng := RandomNumberGenerator.new()
	var roll_faces := func():
		for die in dice_nodes:
			die.value = cosmetic_rng.randi_range(1, 6)
			die.queue_redraw()
	roll_faces.call()
	for tick in range(9):
		animation.tween_callback(roll_faces)
		animation.tween_interval(0.09)
	animation.tween_callback(func():
		for i in range(dice_nodes.size()):
			dice_nodes[i].value = values[i]
			dice_nodes[i].queue_redraw())
	return animation

func telekinesis_range(player: Dictionary) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for x in range(maxi(0, player.x - TELEKINESIS_RANGE), mini(LENGTH, player.x + TELEKINESIS_RANGE + 1)):
		if x != player.x: tiles.append(Vector2i(x, player.y))
	return tiles

func update_tile_spell_targets(board, visible_state: Dictionary, slot: int, spell: String) -> void:
	board.tile_spell = spell
	board.push_range.clear()
	board.spell_tiles.clear()
	if spell in ["nuke", "wormhole"]:
		for x in range(LENGTH):
			for y in range(BOARD.LANES):
				var tile := Vector2i(x, y)
				if not RACE_BOARD.can_see(visible_state, visible_state.players[slot], tile): continue
				if spell == "wormhole" and not RACE_BOARD.can_place_portal(visible_state, tile): continue
				board.spell_tiles[tile] = true
		return
	if spell != "telekinesis": return
	var tiles := telekinesis_range(visible_state.players[slot])
	board.push_range = tiles
	for tile in tiles:
		var source := BOARD.push_source(visible_state, tile)
		if source.is_empty(): continue
		var card: String = visible_state.terrain[key(tile.x, tile.y)]
		var destination := BOARD.push_destination(source)
		if not terrain_after_change(visible_state, card, destination, source, false).is_empty():
			board.spell_tiles[tile] = true

func restore_track_position(scroller_id: int) -> void:
	await get_tree().process_frame
	if is_instance_valid(track_scroll) and track_scroll.get_instance_id() == scroller_id:
		track_scroll.scroll_horizontal = track_scroll_offset
		track_scroll_ready = true

func create_track() -> void:
	track_panel = panel_box(root, Color("162532"))
	track_panel.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var viewport := Control.new()
	viewport.custom_minimum_size.y = 140
	viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	track_panel.add_child(viewport)
	track_scroll = ScrollContainer.new()
	track_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	track_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	viewport.add_child(track_scroll)
	track_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	board_view = BOARD.new()
	board_view.carved_style = audio_settings.use_carved_board
	board_view.large_tiles = not fit_track
	board_view.visible_area = track_scroll
	board_view.terrain_descriptions = CARD_DESCRIPTIONS
	board_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_view.tile_clicked.connect(func(x, y):
		if magic_choice == "smash":
			act("smash", {"x":x, "y":y})
		elif magic_choice in BOARD.TILE_SPELLS:
			act("roll", {"effect":magic_choice, "x":x, "y":y})
		else:
			act("place", {"card":selected, "x":x, "y":y}))
	board_view.terrain_dropped.connect(func(card, x, y): act("place", {"card":card, "x":x, "y":y}))
	board_view.move_clicked.connect(func(option): act("move", option))
	track_scroll.add_child(board_view)
	if not fit_track: restore_track_position.call_deferred(track_scroll.get_instance_id())

func show_character_selection() -> void:
	clear_ui()
	var slot: int = get_meta("slot", 0)
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	var menu := panel_box(center, Color("203744"))
	menu.get_parent().custom_minimum_size.x = 620
	menu.add_theme_constant_override("separation", 12)
	text_label(menu, "CHOOSE YOUR RACER", 30, Color("ffcf74"))
	if state.players[slot].has("race"):
		text_label(menu, "Waiting for the other racers…", 18)
		return
	var choice_row := HBoxContainer.new()
	choice_row.add_theme_constant_override("separation", 10)
	menu.add_child(choice_row)
	var race_panel := panel_box(choice_row, Color("192b39"))
	race_panel.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var specialty_panel := panel_box(choice_row, Color("192b39"))
	specialty_panel.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label(race_panel, "Race", 19)
	var race_picker := OptionButton.new()
	race_picker.custom_minimum_size.y = 38
	race_panel.add_child(race_picker)
	var race_note := text_label(race_panel, "", 15, Color("bed0e4"), true)
	text_label(specialty_panel, "Specialty", 19)
	var specialty_picker := OptionButton.new()
	specialty_picker.custom_minimum_size.y = 38
	specialty_panel.add_child(specialty_picker)
	var stats_label := text_label(specialty_panel, "", 15, Color("bed0e4"), true)
	var races := RUN_RULES.RACES.keys()
	var specialties := RUN_RULES.SPECIALTIES.keys()
	for race in races: race_picker.add_item("%s  %s" % [RACE_ICONS[race], race.capitalize()])
	for specialty in specialties: specialty_picker.add_item("%s  %s" % [SPECIALTY_ICONS[specialty], specialty.capitalize()])
	race_picker.select(races.find(selected_race))
	specialty_picker.select(specialties.find(selected_specialty))
	var update := func():
		selected_race = races[race_picker.selected]
		selected_specialty = specialties[specialty_picker.selected]
		var stats: Dictionary = RUN_RULES.SPECIALTIES[selected_specialty]
		race_note.text = RUN_RULES.RACES[selected_race]
		stats_label.text = "%d HP   ·   %d max mana   ·   %d damage" % [stats.hp, stats.mana - int(selected_race == "orc"), stats.damage]
		if not stats.ability.is_empty(): stats_label.text += "\n" + stats.ability
	race_picker.item_selected.connect(func(_index): update.call())
	specialty_picker.item_selected.connect(func(_index): update.call())
	update.call()
	primary_button("Confirm character", func(): act("character", {"race":selected_race, "specialty":selected_specialty}), menu).custom_minimum_size.y = 42

func adjacent_stones(board_state: Dictionary, slot: int) -> Array[Vector2i]:
	var stones: Array[Vector2i] = []
	var player: Dictionary = board_state.players[slot]
	for tile in RACE_BOARD.neighbors(Vector2i(player.x, player.y)):
		if board_state.terrain.get(key(tile.x, tile.y)) == "stone": stones.append(tile)
	return stones

func show_ability_controls(controls: Node, slot: int, visible_state: Dictionary) -> void:
	var player: Dictionary = state.players[slot]
	if player.race == "human":
		button("Trade terrain", func(): choose_trade(slot), controls, player.terrain.size() < 3)
	if player.race == "orc" and not adjacent_stones(visible_state, slot).is_empty():
		var caption := "Cancel stone break" if magic_choice == "smash" else "Break a stone"
		button(caption, func():
			magic_choice = "" if magic_choice == "smash" else "smash"
			show_game(), controls)
	if player.specialty == "rogue" and not state.get("ability_used", false):
		button("Steal a card", func(): choose_steal(slot), controls)

func choose_trade(slot: int) -> void:
	if has_node("TradeTerrain"): return
	var hand: Array = state.players[slot].terrain
	if hand.size() < 3: return
	var original_tray: Control = root.find_child("TerrainHand", true, false).get_parent()
	var hand_rect := original_tray.get_global_rect()
	var dialog := magic_dialog("TradeTerrain", "Trade terrain", "Drag or click 3 terrain cards to trade for 1 random card.", 490)
	var modal: ColorRect = dialog.modal
	var content: VBoxContainer = dialog.content
	var background: Control = root
	var previous_mode := background.process_mode
	background.process_mode = Node.PROCESS_MODE_DISABLED
	modal.tree_exiting.connect(func():
		if is_instance_valid(background): background.process_mode = previous_mode)
	hand_pages["trade"] = hand_pages.get("terrain", 0)

	var tray := VBoxContainer.new()
	tray.name = "TradeHand"
	modal.add_child(tray)
	tray.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	var viewport_size := get_viewport_rect().size
	tray.offset_left = hand_rect.position.x
	tray.offset_right = hand_rect.end.x - viewport_size.x
	tray.offset_top = hand_rect.position.y - viewport_size.y
	tray.offset_bottom = tray.offset_top + HAND_CARD_SIZE.y + 8

	var drop := panel_box(content, Color("223f3c"))
	var drop_zone: PanelContainer = drop.get_parent()
	drop_zone.name = "TradeDropZone"
	var slots_row := HBoxContainer.new()
	drop.add_child(slots_row)
	var offered: Array[String] = []
	var slots: Array[Button] = []
	for i in range(3):
		var card_slot := Button.new()
		card_slot.name = "TradeSlot%d" % i
		card_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_slot.custom_minimum_size.y = 52
		card_slot.tooltip_text = "Click to return this card to your hand."
		slots_row.add_child(card_slot)
		slots.append(card_slot)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(footer)
	var cancel := button("Cancel", modal.queue_free, footer)
	var trade := primary_button("Trade 3 cards", func():
		if offered.size() != 3: return
		modal.queue_free()
		act("trade", {"cards":offered}), footer, true)
	var refresh := func(focus_card: String):
		var remaining := hand.duplicate()
		for card in offered: remaining.erase(card)
		for child in tray.get_children():
			tray.remove_child(child)
			child.queue_free()
		trade.disabled = offered.size() != 3
		for i in range(slots.size()):
			slots[i].disabled = i >= offered.size()
			slots[i].text = "Drop card here" if slots[i].disabled else offered[i].capitalize() + "  ×"
		show_hand(tray, {"terrain":remaining}, board_view, false, drop_zone, modal.get_meta("offer_card"))
		var restore_focus := func():
			if not is_instance_valid(tray) or not tray.is_inside_tree(): return
			var face := tray.find_child(focus_card.capitalize().replace(" ", "") + "Card", true, false)
			if is_instance_valid(face) and face.is_visible_in_tree(): face.grab_focus()
			else: cancel.grab_focus()
		if not trade.disabled: trade.grab_focus()
		else: restore_focus.call_deferred()
	var offer := func(card: String):
		if offered.size() >= 3 or offered.count(card) >= hand.count(card): return
		offered.append(card)
		refresh.call(card)
	modal.set_meta("offer_card", offer)
	for i in range(slots.size()):
		slots[i].pressed.connect(func():
			var card := offered[i]
			offered.remove_at(i)
			refresh.call(card))
	refresh.call("")

func choose_steal(slot: int) -> void:
	var dialog := magic_dialog("StealCard", "STEAL A CARD", "Choose a racer. Your movement this turn is capped at one point.", 440)
	for opponent in range(state.players.size()):
		if valid_opponent(slot, opponent):
			button(BOARD.PLAYER_NAMES[opponent], func():
				dialog.modal.queue_free()
				act("steal", {"target":opponent}), dialog.content)
	button("Cancel", dialog.modal.queue_free, dialog.content)

func show_game() -> void:
	var trade := get_node_or_null("TradeTerrain")
	if trade != null:
		remove_child(trade)
		trade.queue_free()
	if state.phase == "character":
		show_character_selection()
		return
	if state.phase in ["guess", "reveal", "standings"]:
		show_opening()
		return
	var slot: int = get_meta("slot", 0)
	var existing_roll := get_node_or_null("RollOverlay")
	if existing_roll != null and (state.phase != "move" or current_player() != slot):
		remove_child(existing_roll)
		existing_roll.queue_free()
	var existing_encounter := get_node_or_null("EncounterDialog")
	if existing_encounter != null and state.phase == "encounter" and current_player() == slot:
		refresh_encounter(slot)
		existing_encounter = get_node_or_null("EncounterDialog")
		if existing_encounter != null and existing_encounter.get_meta("rolling", false): return
	discard_drop_button = null
	var keep_track: bool = is_instance_valid(track_panel) and board_view.large_tiles == not fit_track
	if keep_track:
		var track_container := track_panel.get_parent()
		for child in root.get_children():
			if child != track_container:
				root.remove_child(child)
				child.queue_free()
	else:
		if track_scroll_ready and is_instance_valid(track_scroll) and track_scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			track_scroll_offset = track_scroll.scroll_horizontal
		track_scroll_ready = false
		clear_ui()
	var roll_seq: int = state.get("sound_seq", -1)
	var new_movement_roll: bool = state.phase == "move" and last_drawn_phase not in ["move", "encounter"]
	var rerolled_die := -1
	if state.phase == "move" and not new_movement_roll and roll_seq != last_drawn_roll_seq and state.get("sound_event") == "roll":
		var rerolled: Array = state.get("movement_rerolled", [])
		if not rerolled.is_empty(): rerolled_die = int(rerolled.back())
	last_drawn_roll_seq = roll_seq
	var visible_state := state_for_seat(slot) if multiplayer.is_server() else state
	var header := HBoxContainer.new()
	root.add_child(header)
	compact_label(header, "FUNNY STEPS", 25, Color("ffcf74"))
	if not notice.is_empty(): compact_label(header, notice.replace("\n", " "), 15, Color("ffcf74"))
	var round_label := text_label(header, "Round %d" % state.round, 14, Color("bed0e4"))
	round_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	button("Settings", audio_settings.open_settings, header).tooltip_text = "Esc"
	show_turn_status(slot, visible_state.message)
	var players_row := HBoxContainer.new()
	players_row.add_theme_constant_override("separation", 8)
	root.add_child(players_row)
	player_panels.clear()
	player_panel_styles.clear()
	for p in range(state.players.size()):
		var card := panel_box(players_row, Color("203449") if state.phase != "guess" and state.phase != "won" and current_player() == p else Color("1b2b3d"))
		card.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if p == slot or (state.phase != "won" and current_player() == p):
			var outline: StyleBoxFlat = card.get_parent().get_theme_stylebox("panel").duplicate()
			outline.border_color = COLORS[p]
			outline.set_border_width(SIDE_TOP, 3)
			card.get_parent().add_theme_stylebox_override("panel", outline)
		player_panels.append(card.get_parent())
		player_panel_styles.append(card.get_parent().get_theme_stylebox("panel"))
		var pl: Dictionary = visible_state.players[p]
		var identity := HBoxContainer.new()
		card.add_child(identity)
		var identity_label := compact_label(identity, "%s  %s%s" % [BOARD.PLAYER_ICONS[p], BOARD.PLAYER_NAMES[p], "  ·  YOU" if p == slot else ""], 16, COLORS[p])
		if pl.get("conceded", false):
			text_label(card, "CONCEDED", 14, Color("ffcf74"))
			if pl.x >= 0: show_racer_progress(card, pl.x, p)
			continue
		var race: String = pl.race
		var specialty: String = pl.specialty
		identity_label.tooltip_text = "%s · %s · %s" % [BOARD.PLAYER_NAMES[p], race.capitalize(), specialty.capitalize()]
		stat_marker(identity, RACE_ICONS[race], race.capitalize() + " · " + RUN_RULES.RACES[race], Color("a9e0bf"))
		var specialty_tip: String = RUN_RULES.SPECIALTIES[specialty].ability
		stat_marker(identity, SPECIALTY_ICONS[specialty], specialty.capitalize() if specialty_tip.is_empty() else specialty.capitalize() + " · " + specialty_tip, Color("d5b8ff"))
		var stats := HBoxContainer.new()
		stats.add_theme_constant_override("separation", 10)
		card.add_child(stats)
		stat_marker(stats, "%s %d/%d" % [HEALTH_ICON, pl.hp, pl.max_hp], "%d of %d hit points" % [pl.hp, pl.max_hp], Color("ff9fa7"), 13)
		stat_marker(stats, "%s %d/%d" % [MANA_ICON, pl.mana, pl.max_mana], "%d of %d mana" % [pl.mana, pl.max_mana], Color("d5b8ff"), 13)
		stat_marker(stats, "%s %d" % [ATTACK_ICON, pl.damage], "%d base attack damage" % pl.damage, Color("ffda96"), 13)
		if p == slot and pl.rerolls > 0:
			stat_marker(stats, "%s %d" % [REROLL_ICON, pl.rerolls], "%d rerolls available" % pl.rerolls, Color("d5b8ff"), 13)
		var acting: bool = current_player() == p
		var live: bool = acting and state.phase == "move"
		var phase_note := ""
		if acting:
			phase_note = {"terrain":"Choosing terrain", "magic":"Choosing a spell or roll", "move":"Moving", "encounter":"Facing a monster", "won":"Winner"}.get(state.phase, "")
		var terrain: String = pl.activity[0]
		var activity := compact_label(card, phase_note if acting else terrain, 12, Color("a9e0bf"))
		if acting and phase_note != terrain:
			activity.tooltip_text = "%s · %s" % [phase_note, terrain]
		var progress_row := MarginContainer.new()
		card.add_child(progress_row)
		var hidden := compact_label(progress_row, "◌  Hidden", 12, Color("a9e0bf"))
		if pl.x < 0:
			hidden.tooltip_text = "Hidden by fog" if pl.get("hidden_by_fog", false) else "Hidden in forest"
		else:
			hidden.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hidden.modulate.a = 0.0
			show_racer_progress(progress_row, pl.x, p)
		var history: Array = pl.activity if live else pl.last_activity
		var dice_row := HBoxContainer.new()
		dice_row.custom_minimum_size.y = 30
		card.add_child(dice_row)
		if history.size() < 2:
			compact_label(dice_row, "Waiting to roll" if pl.slow == 0 else "↓ −%d next roll" % pl.slow, 13, Color("bed0e4"))
			continue
		var turn_round: int = state.round if live else pl.get("completed_round", state.round)
		var spell := String(history[1]).get_slice(" · ", 1)
		var outcome: String = history[2] if history.size() > 2 else "Ready to move"
		if live: outcome = "♞  Knight move" if state.effect == "horse" else "➜  %d left" % state.points
		var result_label := compact_label(dice_row, outcome, 13, Color("ffdc8e") if live else Color("e6eef8"))
		result_label.tooltip_text = "Round %d · %s · %s" % [turn_round, outcome, "No spell" if spell in ["", "no magic"] else spell]
		var dice: Array = state.rolls[p]
		for i in range(dice.size()):
			var die = DIE.new()
			die.value = dice[i]
			dice_row.add_child(die)
			if live and (new_movement_roll or i == rerolled_die):
				die.pivot_offset = Vector2(14, 14)
				die.scale = Vector2.ONE * 0.76
				die.rotation = -0.2 if i % 2 == 0 else 0.2
				var settle := die.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				settle.tween_property(die, "scale", Vector2.ONE, 0.32)
				settle.tween_property(die, "rotation", 0.0, 0.32)
	var can_place_terrain: bool = state.phase == "terrain" and current_player() == slot
	if not can_place_terrain or selected not in state.players[slot].terrain: selected = ""
	var can_play_magic: bool = state.phase == "magic" and current_player() == slot
	if not can_play_magic or (magic_choice != "smash" and magic_choice not in state.players[slot].magic): magic_choice = ""
	if keep_track:
		root.move_child(track_panel.get_parent(), 3)
	else:
		create_track()
	var board = board_view
	last_drawn_phase = state.phase
	board.spell_actor = slot
	board.accepts_terrain = can_place_terrain
	board.placing = can_place_terrain and selected != ""
	board.selected_terrain = selected if board.placing else ""
	var can_move: bool = state.phase == "move" and current_player() == slot
	board.move_options = available_moves(slot) if can_move else {}
	board.reachable_tiles = reachable_moves(slot) if can_move else {}
	update_tile_spell_targets(board, visible_state, slot, magic_choice)
	if magic_choice == "smash":
		for tile in adjacent_stones(visible_state, slot): board.spell_tiles[tile] = true
	board.clear_card_target()
	board.update_state(visible_state, current_player() if state.phase not in ["guess", "won"] else -1)
	var follow_player: int = slot
	var follow_x: int = state.players[follow_player].x
	if follow_player != last_followed_player or follow_x != last_followed_x:
		last_followed_player = follow_player
		last_followed_x = follow_x
		follow_track.call_deferred(follow_x)
	var body := HBoxContainer.new()
	root.add_child(body)
	var is_my_turn: bool = state.phase in ["terrain", "magic", "move", "encounter"] and current_player() == slot
	var action := panel_box(body, Color("273c48") if is_my_turn else Color("1c2c3e"))
	action.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_my_turn:
		var action_style: StyleBoxFlat = action.get_parent().get_theme_stylebox("panel").duplicate()
		action_style.border_color = COLORS[slot]
		action_style.set_border_width_all(3)
		action.get_parent().add_theme_stylebox_override("panel", action_style)
	var action_row := HBoxContainer.new()
	action_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action.add_child(action_row)
	action_row.add_theme_constant_override("separation", 10)
	var hand := VBoxContainer.new()
	hand.alignment = BoxContainer.ALIGNMENT_CENTER
	hand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(hand)
	show_hand(hand, state.players[slot], board, can_place_terrain)
	var controls := VBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	# Reserve room for Roll, Discard, and both character abilities in every phase.
	controls.add_theme_constant_override("separation", 4)
	var button_font := controls.get_theme_font("font", "Button")
	var button_font_size := controls.get_theme_font_size("font_size", "Button")
	var button_padding := controls.get_theme_stylebox("normal", "Button").get_minimum_size().y
	var button_height := ceilf(button_font.get_height(button_font_size)) + button_padding
	var controls_height := 2 * button_height + maxf(38, button_height) + maxf(32, button_height) + 3 * controls.get_theme_constant("separation")
	controls.custom_minimum_size = Vector2(170, controls_height)
	controls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_row.add_child(controls)
	if state.phase == "won":
		compact_label(controls, state.message, 16, Color("ffcf74"))
		if multiplayer.is_server(): primary_button("Race again", start_game, controls)
		button("Back to lobby", func(): return_to_lobby(), controls)
	elif current_player() != slot:
		text_label(controls, "Waiting for\n" + BOARD.PLAYER_NAMES[current_player()], 14, COLORS[current_player()])
	elif state.phase == "terrain":
		var turn_button := button("Skip terrain", func(): selected = ""; act("skip"), controls)
		turn_button.custom_minimum_size.y = 38
		if state.players[slot].terrain.is_empty(): turn_button.theme_type_variation = &"PrimaryButton"
	elif state.phase == "magic":
		var turn_button: Button
		if magic_choice in BOARD.TILE_SPELLS:
			turn_button = button("Cancel " + magic_choice.capitalize(), func(): choose_magic(magic_choice, slot), controls)
			if board.spell_tiles.is_empty(): turn_button.tooltip_text = "No targets in range."
		else:
			turn_button = primary_button("⚄  Roll dice", func(): act("roll", {"effect":""}), controls)
			turn_button.tooltip_text = "Roll without casting a spell."
		turn_button.custom_minimum_size.y = 38
		discard_drop_button = button("Discard for reroll", func(): choose_magic_discard(slot), controls, state.players[slot].magic.is_empty())
		discard_drop_button.tooltip_text = "Drop a spell here or click to choose one. Each discard earns one reroll."
		discard_drop_button.custom_minimum_size.y = 32
		show_ability_controls(controls, slot, visible_state)
	elif state.phase == "move":
		var reroll := add_movement_rerolls(controls, slot)
		var turn_button := button("End turn", func(): act("end"), controls)
		turn_button.custom_minimum_size.y = 38
		if board.move_options.is_empty() and reroll == null: turn_button.theme_type_variation = &"PrimaryButton"
		if new_movement_roll or rerolled_die >= 0: show_roll_overlay(slot, rerolled_die)
	refresh_encounter(slot)
	var encounter_notice: Dictionary = visible_state.get("encounter_notice", {})
	var notice_id: int = encounter_notice.get("id", 0)
	if notice_id != shown_encounter_notice:
		shown_encounter_notice = notice_id
		if notice_id > 0 and encounter_notice.racer != slot: board.show_combat_notice(encounter_notice)

func refresh_encounter(slot: int) -> void:
	var previous := get_node_or_null("EncounterDialog")
	var encounter: Dictionary = state.encounter if state.phase == "encounter" and current_player() == slot else {}
	var old: Dictionary = {} if previous == null else previous.get_meta("encounter_state", {})
	var racer_hp: int = state.players[slot].hp
	if previous != null:
		if old == encounter and not previous.is_queued_for_deletion(): return
		racer_hp = previous.get_meta("racer_hp", racer_hp)
		remove_child(previous)
		previous.queue_free()
	if encounter.is_empty(): return
	var animate := false
	if not old.is_empty():
		if encounter.has("pending"): animate = old.get("pending", {}) != encounter.pending
		elif not old.has("pending"): animate = encounter.rolls.size() > old.rolls.size() or (encounter.has("avoid_roll") and not old.has("avoid_roll"))
	show_encounter(slot, animate, racer_hp, old.get("health", encounter.health))

func combatant_meter(parent: Node, title: String, icon: String, health: int, maximum: int, damage: int, tint: Color) -> Dictionary:
	var card := panel_box(parent, Color("162334"))
	card.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var identity := HBoxContainer.new()
	card.add_child(identity)
	if icon.is_empty():
		var glyph := Control.new()
		glyph.custom_minimum_size = Vector2(21, 21)
		identity.add_child(glyph)
		glyph.draw.connect(func(): ENCOUNTERS.draw_goblin_glyph(glyph, glyph.size * 0.5, 9.5))
	compact_label(identity, title if icon.is_empty() else "%s  %s" % [icon, title], 21, tint)
	stat_marker(identity, "%s %d" % [ATTACK_ICON, damage], "%d base attack damage" % damage, Color("ffda96"), 14)
	var hp := ProgressBar.new()
	hp.max_value = maximum
	hp.value = health
	hp.show_percentage = false
	hp.custom_minimum_size.y = 13
	hp.add_theme_stylebox_override("background", health_bar_style(Color("0e1722")))
	hp.add_theme_stylebox_override("fill", health_bar_style(tint))
	card.add_child(hp)
	var display := stat_marker(card, "", "", Color("e6eef8"), 17)
	set_combat_health_text(display, health, maximum)
	return {"bar":hp, "display":display}

func set_combat_health_text(display: Label, health: int, maximum: int) -> void:
	display.text = "%s  %d / %d" % [HEALTH_ICON, health, maximum]
	display.tooltip_text = "%d of %d hit points" % [health, maximum]

func reveal_combat_health(meter: Dictionary, health: int) -> void:
	var bar: ProgressBar = meter.bar
	var display: Label = meter.display
	if int(bar.value) == health: return
	var animation := bar.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	animation.tween_method(func(value: float):
		bar.value = value
		set_combat_health_text(display, roundi(value), int(bar.max_value)),
		bar.value, float(health), 0.25)
	display.modulate = Color("ffaba6")
	animation.parallel().tween_property(display, "modulate", Color.WHITE, 0.42)

func health_bar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	return style

func show_encounter(slot: int, rolling: bool, initial_racer_hp: int, initial_monster_hp: int) -> void:
	var encounter: Dictionary = state.encounter
	var monster: Dictionary = ENCOUNTERS.BY_TERRAIN[encounter.monster]
	var player: Dictionary = state.players[slot]
	var dialog := magic_dialog("EncounterDialog", "Monster encounter", "", 628)
	var modal: ColorRect = dialog.modal
	modal.set_meta("encounter_state", encounter.duplicate(true))
	var racer_hp: int = 0 if encounter.get("defeated", false) else player.hp
	modal.set_meta("racer_hp", racer_hp)
	modal.set_meta("rolling", rolling)
	var content: VBoxContainer = dialog.content
	var arena := HBoxContainer.new()
	arena.add_theme_constant_override("separation", 10)
	content.add_child(arena)
	var racer_meter := combatant_meter(arena, BOARD.PLAYER_NAMES[slot] + " · You", BOARD.PLAYER_ICONS[slot], initial_racer_hp, player.max_hp, player.damage, COLORS[slot])
	var monster_meter := combatant_meter(arena, monster.name, ENCOUNTERS.MONSTER_GLYPHS[encounter.monster], initial_monster_hp, encounter.max_health, encounter.damage, Color("ffb077"))

	var pending: bool = encounter.has("pending")
	var last: Dictionary = encounter.pending if pending else (encounter.rolls.back() if not encounter.rolls.is_empty() else {})
	if encounter.has("avoid_roll"): last = {"action":"avoid", "value":encounter.avoid_roll}
	var resolved: bool = encounter.has("result")
	var rolled_avoid: bool = encounter.has("avoid_roll")

	var readout := panel_box(content, Color("121e2e"))
	var dice_row := HBoxContainer.new()
	dice_row.add_theme_constant_override("separation", 14)
	readout.add_child(dice_row)
	var die: Control = add_encounter_die(dice_row, int(last.get("value", 0)))
	die.visible = not last.is_empty()
	if last.is_empty():
		var mark := stat_marker(die.get_parent(), ATTACK_ICON, "Attack", Color("ffda96"), 32)
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var result_column := VBoxContainer.new()
	result_column.alignment = BoxContainer.ALIGNMENT_CENTER
	result_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dice_row.add_child(result_column)
	var verb: String = str(last.get("action", encounter.step))
	var target := combat_target(encounter, verb, int(monster.target))
	var roll_name: String = {"fight":"Attack", "block":"Block", "avoid":"Avoid"}[verb]
	var result := combat_roll_result(last, target, pending)
	if last.is_empty(): result = "Roll to attack"
	var roll_label := text_label(result_column, "Rolling…" if rolling else result, 22, Color("f0f6fb"))
	var detail := "%d or higher to hit" % target if last.is_empty() else "%s  ·  %d rolled  ·  %d+ target" % [roll_name, last.value, target]
	var detail_label := text_label(result_column, "%s die" % roll_name if rolling else detail, 14, Color("a8bfd5"))

	var actions := HBoxContainer.new()
	actions.custom_minimum_size.y = 44
	content.add_child(actions)
	var settle := func():
		roll_label.text = result
		detail_label.text = detail
		if not last.is_empty():
			var tint := Color("b9e8ca") if last.value >= target else Color("ffb3a0")
			roll_label.add_theme_color_override("font_color", tint)
		if resolved:
			var tint := Color("b9e8ca") if not encounter.get("defeated", false) and not rolled_avoid else Color("bed0e4")
			var outcome := text_label(content, encounter.result, 14, tint, true)
			content.move_child(outcome, actions.get_index())
		reveal_combat_health(racer_meter, racer_hp)
		reveal_combat_health(monster_meter, encounter.health)
		modal.set_meta("rolling", false)
		if pending and not encounter_can_reroll(encounter, int(monster.target), int(player.rerolls)):
			var confirmed: Dictionary = encounter.pending.duplicate()
			var confirm := func():
				if not is_instance_valid(modal) or get_node_or_null("EncounterDialog") != modal: return
				if state.phase == "encounter" and current_player() == slot and state.encounter.get("pending") == confirmed:
					act("keep_roll")
			confirm.call_deferred()
		else:
			show_encounter_actions(actions, encounter, int(monster.target), int(player.rerolls))
	if rolling:
		var animation := animate_dice(modal, [die], [last.value])
		animation.tween_callback(func():
			settle.call()
			show_game())
	else:
		settle.call()

func show_encounter_actions(actions: HBoxContainer, encounter: Dictionary, attack_target: int, rerolls: int) -> void:
	var submit := func(choice: String):
		for child in actions.get_children(): child.disabled = true
		act(choice)
	var primary: Button
	if encounter.has("result"):
		primary = button("Continue", submit.bind("continue_encounter"), actions)
	elif encounter.has("pending"):
		if not encounter_can_reroll(encounter, attack_target, rerolls): return
		primary = button("✓  Keep roll", submit.bind("keep_roll"), actions)
		primary = button("%s  Reroll (%d)" % [REROLL_ICON, rerolls], submit.bind("reroll"), actions)
	else:
		var next_target := combat_target(encounter, encounter.step, attack_target)
		var caption := "%s  Attack" % ATTACK_ICON if encounter.step == "fight" else "%s  Block" % BLOCK_ICON
		primary = button("%s  %d+" % [caption, next_target], submit.bind(encounter.step), actions)
		if ENCOUNTERS.can_avoid(encounter):
			var avoid := button("↪  Avoid  %d+" % ENCOUNTERS.avoid_target(encounter), submit.bind("avoid"), actions)
			avoid.tooltip_text = "If you fail to avoid the monster, you lose one random card."
	for child in actions.get_children():
		child.custom_minimum_size.y = 44
		child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	primary.theme_type_variation = &"PrimaryButton"
	primary.grab_focus()

func encounter_can_reroll(encounter: Dictionary, attack_target: int, rerolls: int) -> bool:
	var pending: Dictionary = encounter.pending
	return rerolls > 0 and not pending.rerolled and pending.value < combat_target(encounter, pending.action, attack_target)

func combat_target(encounter: Dictionary, verb: String, attack_target: int) -> int:
	match verb:
		"fight": return attack_target
		"block": return ENCOUNTERS.BLOCK_TARGET
		_: return ENCOUNTERS.avoid_target(encounter)

func combat_roll_result(roll: Dictionary, target: int, pending: bool) -> String:
	if roll.is_empty(): return ""
	var succeeded: bool = roll.value >= target
	var damage: int = roll.get("damage", 0)
	var caption := ""
	match roll.action:
		"fight": caption = "Hit" if succeeded else "Miss"
		"block": caption = "Blocked" if succeeded else "Block failed"
		"avoid": caption = "Escaped" if succeeded else "Caught"
	if pending: return caption + " if kept"
	if damage > 0: return "%s  ·  −%d %s" % [caption, damage, HEALTH_ICON]
	return caption

func add_encounter_die(parent: Control, value: int) -> Control:
	var wrapper := Control.new()
	wrapper.custom_minimum_size = Vector2(56, 56)
	wrapper.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(wrapper)
	var die = DIE.new()
	die.name = "CombatDie"
	die.value = value
	die.scale = Vector2(2, 2)
	wrapper.add_child(die)
	return die
