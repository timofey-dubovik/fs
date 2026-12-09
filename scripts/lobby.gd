extends Node

const SERVER_URL := "wss://bladelores.duckdns.org/funny-steps"
const PORT := 23570
const RUN_RULES = preload("res://scripts/run_rules.gd")
var online := false
var server_mode := false
var rooms := {}
var identities := {}
var room_id := ""
var room := {}
var listing := []
var message := ""
var token := ""
var display_name := "Player"
var connected := false
var retry_pending := false
var reconnecting := false
var creating_room := false
var concession_pending := false
var ui_name: LineEdit
var ui_code: LineEdit
var ui_chat: LineEdit
var ui_room_name: LineEdit
var ui_private: CheckBox
var draft_name := ""
var draft_room_name := ""
var draft_code := ""
var draft_chat := ""
var draft_private := false
var selected_private_id := ""

@onready var game = get_parent()

func start_server() -> void:
	server_mode = true
	var peer := WebSocketMultiplayerPeer.new()
	var bind_address := OS.get_environment("FUNNY_STEPS_BIND")
	if bind_address.is_empty(): bind_address = "127.0.0.1"
	var error := peer.create_server(PORT, bind_address)
	if error != OK:
		push_error("Cannot start lobby server: %s" % error)
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_disconnected)
	print("Lobby server listening on ", PORT)

func connect_online() -> void:
	online = true
	reconnecting = false
	var settings := ConfigFile.new()
	settings.load("user://lobby.cfg")
	token = str(settings.get_value("identity", "token", ""))
	display_name = str(settings.get_value("identity", "name", "Player"))
	draft_name = display_name
	if token.is_empty():
		token = Crypto.new().generate_random_bytes(32).hex_encode()
		settings.set_value("identity", "token", token)
		settings.save("user://lobby.cfg")
	if not multiplayer.connected_to_server.is_connected(_connected): multiplayer.connected_to_server.connect(_connected)
	_open_connection()

func _open_connection() -> void:
	if not online: return
	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_client(SERVER_URL)
	if error != OK:
		connection_lost()
		return
	multiplayer.multiplayer_peer = peer
	message = "Connecting to lobby server…"
	render()

func _connected() -> void:
	if not online: return
	connected = true
	reconnecting = false
	message = ""
	identify.rpc_id(1, token, display_name)

func connection_lost() -> void:
	if not online: return
	if concession_pending:
		concession_pending = false
		game.return_to_lobby("You conceded, but the server could not confirm it.")
		return
	connected = false
	reconnecting = true
	message = "Connection lost. Reconnecting…"
	if not game.state.is_empty(): game.state = {}
	if is_instance_valid(game.audio_settings): game.audio_settings.update_race_controls()
	render()
	if retry_pending: return
	retry_pending = true
	await get_tree().create_timer(3.0).timeout
	retry_pending = false
	if online and not connected: _open_connection()

func leave() -> void:
	if connected: leave_room.rpc_id(1)
	# A deliberate exit must not reclaim the old seat on the next connection.
	token = Crypto.new().generate_random_bytes(32).hex_encode()
	var settings := ConfigFile.new()
	settings.load("user://lobby.cfg")
	settings.set_value("identity", "token", token)
	settings.save("user://lobby.cfg")
	online = false
	connected = false
	reconnecting = false
	creating_room = false
	room = {}
	room_id = ""

func _clean_name(value: String) -> String:
	return value.strip_edges().replace("\n", " ").replace("\r", " ").left(24)

@rpc("any_peer", "call_remote", "reliable")
func identify(id: String, name_value: String) -> void:
	if not server_mode or id.length() != 64 or not id.is_valid_hex_number(false): return
	var sender := multiplayer.get_remote_sender_id()
	for existing in identities:
		if identities[existing].token == id:
			multiplayer.multiplayer_peer.disconnect_peer(existing)
	identities[sender] = {"token":id, "name":_clean_name(name_value)}
	if identities[sender].name.is_empty(): identities[sender].name = "Player"
	for key in rooms:
		var r: Dictionary = rooms[key]
		if not r.started: continue
		for member in r.members:
			if member.token == id:
				r.empty_since = 0
				if r.get("owner_token", "") == id: r.owner = sender
				member.peer = sender
				r.engine.peers[member.seat] = sender
				room_update.rpc_id(sender, _room_view(key, r, sender))
				game_update.rpc_id(sender, r.engine.state_for_seat(member.seat), member.seat)
				_broadcast_room(key)
				return
	_send_list(sender)

func _find_room(peer_id: int) -> String:
	for key in rooms:
		for member in rooms[key].members:
			if member.peer == peer_id: return key
	return ""

func _send_list(peer_id: int) -> void:
	var items := []
	for key in rooms:
		var r: Dictionary = rooms[key]
		if not r.started: items.append({"id":key, "name":r.name, "count":r.members.size(), "capacity":r.capacity, "private":not r.code.is_empty()})
	lobby_list.rpc_id(peer_id, items)

func _broadcast_list() -> void:
	for peer_id in identities:
		if _find_room(peer_id).is_empty(): _send_list(peer_id)

func _room_view(id: String, r: Dictionary, peer_id: int) -> Dictionary:
	var members := []
	for member in r.members: members.append(member.name)
	return {"id":id, "name":r.name, "capacity":r.capacity, "members":members, "owner":r.owner == peer_id, "code":r.code, "chat":r.chat, "started":r.started, "rules":r.rules}

func _broadcast_room(id: String) -> void:
	if not rooms.has(id): return
	var r: Dictionary = rooms[id]
	for member in r.members:
		if member.peer != 0: room_update.rpc_id(member.peer, _room_view(id, r, member.peer))
	_broadcast_list()

@rpc("any_peer", "call_remote", "reliable")
func create_room(title: String, capacity: int, private: bool, name_value: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not server_mode or not identities.has(sender) or not _find_room(sender).is_empty() or rooms.size() >= 100: return
	var clean := _clean_name(title)
	if clean.is_empty(): clean = "Funny Steps"
	identities[sender].name = _clean_name(name_value)
	if identities[sender].name.is_empty(): identities[sender].name = "Player"
	var id := Crypto.new().generate_random_bytes(8).hex_encode()
	var code := Crypto.new().generate_random_bytes(4).hex_encode().to_upper() if private else ""
	rooms[id] = {"name":clean, "owner":sender, "owner_token":identities[sender].token, "capacity":clampi(capacity, 2, 4), "code":code, "started":false, "chat":[], "rules":RUN_RULES.defaults(), "members":[{"peer":sender, "token":identities[sender].token, "name":identities[sender].name}], "engine":null}
	_broadcast_room(id)

@rpc("any_peer", "call_remote", "reliable")
func join_room(id: String, code: String, name_value: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not server_mode or not identities.has(sender) or not _find_room(sender).is_empty(): return
	if not rooms.has(id):
		client_error.rpc_id(sender, "This lobby no longer exists.")
		_send_list(sender)
		return
	var r: Dictionary = rooms[id]
	if r.started or r.members.size() >= r.capacity or (not r.code.is_empty() and r.code != code.strip_edges().to_upper()):
		client_error.rpc_id(sender, "Lobby full, started, or invite code incorrect.")
		return
	identities[sender].name = _clean_name(name_value)
	if identities[sender].name.is_empty(): identities[sender].name = "Player"
	r.members.append({"peer":sender, "token":identities[sender].token, "name":identities[sender].name})
	_broadcast_room(id)

@rpc("any_peer", "call_remote", "reliable")
func change_capacity(capacity: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var id := _find_room(sender)
	if not server_mode or id.is_empty(): return
	var r: Dictionary = rooms[id]
	if r.owner != sender or r.started: return
	r.capacity = maxi(r.members.size(), clampi(capacity, 2, 4))
	_broadcast_room(id)

@rpc("any_peer", "call_remote", "reliable")
func chat(text_value: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var id := _find_room(sender)
	if not server_mode or id.is_empty(): return
	var text := text_value.strip_edges().replace("\n", " ").replace("\r", " ").left(240)
	if text.is_empty(): return
	var r: Dictionary = rooms[id]
	r.chat.append("%s: %s" % [identities[sender].name, text])
	if r.chat.size() > 40: r.chat.pop_front()
	_broadcast_room(id)

@rpc("any_peer", "call_remote", "reliable")
func start_race() -> void:
	var sender := multiplayer.get_remote_sender_id()
	var id := _find_room(sender)
	if not server_mode or id.is_empty(): return
	var r: Dictionary = rooms[id]
	if r.owner != sender or r.started: return
	var problem := RUN_RULES.problem(r.rules, r.capacity)
	if not problem.is_empty():
		client_error.rpc_id(sender, problem)
		return
	var engine = load("res://main.tscn").instantiate()
	engine.name = "Race_" + id
	engine.set_meta("lobby_engine", true)
	engine.set_meta("lobby_hub", self)
	engine.set_meta("room_id", id)
	game.add_child(engine)
	engine.peers = []
	for member in r.members: engine.peers.append(member.peer)
	while engine.peers.size() < r.capacity: engine.peers.append(0)
	r.started = true
	r.engine = engine
	engine.start_game(r.rules)
	for member in r.members: member.seat = engine.peers.find(member.peer)
	_broadcast_room(id)

func publish_game(engine) -> void:
	for seat in range(engine.peers.size()):
		var peer_id: int = engine.peers[seat]
		if peer_id != 0: game_update.rpc_id(peer_id, engine.state_for_seat(seat), seat)

@rpc("any_peer", "call_remote", "reliable")
func action(action_name: String, data: Dictionary) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var id := _find_room(sender)
	if not server_mode or id.is_empty(): return
	var r: Dictionary = rooms[id]
	if action_name == "save_rules":
		if r.started or r.owner != sender: return
		var problem := RUN_RULES.problem(data, r.capacity)
		if not problem.is_empty():
			client_error.rpc_id(sender, problem)
			return
		r.rules = data
		_broadcast_room(id)
		return
	if not r.started: return
	var engine = r.engine
	var seat: int = engine.peers.find(sender)
	if seat < 0: return
	if action_name == "concede":
		_concede_player(id, sender, seat)
		return
	engine.perform(seat, action_name, data)
	engine.publish()

func send_action(action_name: String, data: Dictionary) -> void:
	if connected: action.rpc_id(1, action_name, data)

func concede() -> void:
	if concession_pending: return
	if not connected:
		game.return_to_lobby("You conceded and lost.")
		return
	# Wait for the server's acknowledgement before closing the reliable connection.
	concession_pending = true
	action.rpc_id(1, "concede", {})
	await get_tree().create_timer(3.0).timeout
	if concession_pending:
		concession_pending = false
		game.return_to_lobby("You conceded, but the server could not confirm it.")

func _concede_player(id: String, sender: int, seat: int) -> void:
	var r: Dictionary = rooms[id]
	var engine = r.engine
	if engine.state.is_empty() or engine.state.phase == "won": return
	var player_name: String = identities[sender].name
	var is_owner: bool = identities[sender].token == r.owner_token
	var reason := "%s conceded." % player_name
	if is_owner:
		reason += " The host closed the lobby."
		for member in r.members:
			if member.peer != 0 and member.peer != sender: room_closed.rpc_id(member.peer, reason)
		room_closed.rpc_id(sender, "You conceded and lost.")
		rooms.erase(id)
		engine.queue_free()
		_broadcast_list()
		return
	engine.state.players[seat].conceded = true
	for member in r.members:
		if member.peer != 0 and member.peer != sender: client_error.rpc_id(member.peer, reason)
	room_closed.rpc_id(sender, "You conceded and lost.")
	_remove_peer(sender, false)

@rpc("any_peer", "call_remote", "reliable")
func leave_room() -> void:
	if server_mode: _remove_peer(multiplayer.get_remote_sender_id(), false)

func _disconnected(peer_id: int) -> void:
	identities.erase(peer_id)
	_remove_peer(peer_id, true)

func _remove_peer(peer_id: int, reconnectable: bool) -> void:
	var id := _find_room(peer_id)
	if id.is_empty(): return
	var r: Dictionary = rooms[id]
	if not r.started and r.owner == peer_id:
		for member in r.members:
			if member.peer != peer_id: room_closed.rpc_id(member.peer, "The lobby owner left.")
		rooms.erase(id)
		_broadcast_list()
		return
	for member in r.members.duplicate():
		if member.peer != peer_id: continue
		if r.started:
			r.engine.peers[member.seat] = 0
			member.peer = 0
			if not reconnectable: member.token = ""
			if r.engine.state.phase == "guess" and member.seat in r.engine.state.guess_group and not r.engine.state.guesses.has(str(member.seat)):
				r.engine.state.guesses[str(member.seat)] = randi_range(1, 100)
				r.engine.resolve_guesses()
			r.engine.publish()
		else: r.members.erase(member)
	if r.started and r.members.all(func(member): return member.peer == 0):
		# Keep a disconnected race briefly for reconnection, then release memory.
		r.empty_since = Time.get_ticks_msec()
		_expire_room(id, r, r.empty_since)
	_broadcast_room(id)

func _expire_room(id: String, expected: Dictionary, empty_since: int) -> void:
	await get_tree().create_timer(600.0).timeout
	if rooms.has(id) and is_same(rooms[id], expected) and expected.get("empty_since", 0) == empty_since and expected.members.all(func(member): return member.peer == 0):
		expected.engine.queue_free()
		rooms.erase(id)

@rpc("authority", "call_remote", "reliable")
func lobby_list(items: Array) -> void:
	listing = items
	room = {}
	room_id = ""
	if online: render()

@rpc("authority", "call_remote", "reliable")
func room_update(value: Dictionary) -> void:
	if room_id != value.id:
		message = ""
		draft_chat = ""
	room = value
	creating_room = false
	room_id = value.id
	if online and game.state.is_empty(): render()

@rpc("authority", "call_remote", "reliable")
func game_update(snapshot: Dictionary, seat: int) -> void:
	if online: game.receive_state(snapshot, seat)

@rpc("authority", "call_remote", "reliable")
func room_closed(reason: String) -> void:
	concession_pending = false
	if not game.state.is_empty():
		game.return_to_lobby(reason)
		return
	room = {}
	room_id = ""
	message = reason
	if online: render()

@rpc("authority", "call_remote", "reliable")
func client_error(reason: String) -> void:
	if not game.state.is_empty():
		game.notice = reason
		game.show_game()
		return
	message = reason
	if online: render()

func _save_name() -> void:
	display_name = _clean_name(draft_name)
	if display_name.is_empty(): display_name = "Player"
	var settings := ConfigFile.new()
	settings.load("user://lobby.cfg")
	settings.set_value("identity", "name", display_name)
	settings.save("user://lobby.cfg")

func _entry(parent: Node, value: String, hint: String, limit: int) -> LineEdit:
	var entry := LineEdit.new()
	entry.text = value
	entry.placeholder_text = hint
	entry.max_length = limit
	entry.custom_minimum_size.y = 38
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(entry)
	return entry

func _join(id: String, code: String) -> void:
	_save_name()
	message = ""
	join_room.rpc_id(1, id, code, display_name)

func _send_chat() -> void:
	var text := draft_chat.strip_edges()
	if text.is_empty(): return
	chat.rpc_id(1, text)
	draft_chat = ""
	if is_instance_valid(ui_chat): ui_chat.clear()

func render() -> void:
	if not online or server_mode: return
	if game.has_rules_editor():
		if connected and room.get("owner", false) and not room.get("started", true) and room.has("rules"):
			game.rules_editor.set_racer_count(room.capacity)
			return
		game.close_rules_editor()
	var focused := ""
	var caret := 0
	var old_focus := get_viewport().gui_get_focus_owner()
	for pair in [["name", ui_name], ["room", ui_room_name], ["code", ui_code], ["chat", ui_chat]]:
		if is_instance_valid(pair[1]) and old_focus == pair[1]:
			focused = pair[0]
			caret = pair[1].caret_column
	game.clear_ui()
	ui_name = null
	ui_room_name = null
	ui_code = null
	ui_chat = null
	var header = game.panel_box(game.root, Color("213c46"))
	var title_row := HBoxContainer.new()
	header.add_child(title_row)
	var title := "Multiplayer" if room.is_empty() else str(room.name)
	game.compact_label(title_row, title, 30, Color("ffcf74"))
	game.button("Settings", game.audio_settings.open_settings, title_row).tooltip_text = "Esc"
	if not connected:
		var center := CenterContainer.new()
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		game.root.add_child(center)
		var connection: VBoxContainer = game.panel_box(center, Color("213c46"))
		connection.get_parent().custom_minimum_size.x = 360
		connection.add_theme_constant_override("separation", 10)
		game.text_label(connection, "Reconnecting" if reconnecting else "Connecting to multiplayer", 23)
		game.text_label(connection, "Connection lost. Retrying automatically…" if reconnecting else "Contacting the lobby server…", 15, Color("bed0e4"), true)
		game.button("Back to main menu", func(): game.return_to_lobby(), connection)
		return
	if not message.is_empty(): game.text_label(header, message, 15, Color("ffcf74"), true)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 12)
	game.root.add_child(columns)
	if room.is_empty():
		if creating_room: _render_create_room(columns)
		else: _render_browser(columns)
	else:
		_render_waiting_room(columns)
	var footer := HBoxContainer.new()
	game.root.add_child(footer)
	if not creating_room:
		game.button("Leave lobby" if not room.is_empty() else "Back to main menu", func(): game.return_to_lobby(), footer)
	var focus_targets := {"name":ui_name, "room":ui_room_name, "code":ui_code, "chat":ui_chat}
	var target = focus_targets.get(focused)
	if is_instance_valid(target):
		target.call_deferred("grab_focus")
		target.caret_column = mini(caret, target.text.length())

func _render_browser(columns: HBoxContainer) -> void:
	var browse = game.panel_box(columns)
	browse.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browse.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 10)
	browse.add_child(toolbar)
	game.compact_label(toolbar, "Available lobbies", 21, Color("ffcf74"))
	game.text_label(toolbar, "Display name", 14, Color("bed0e4"))
	ui_name = _entry(toolbar, draft_name, "Display name", 24)
	ui_name.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ui_name.custom_minimum_size.x = 150
	ui_name.text_changed.connect(func(value): draft_name = value)
	game.primary_button("Create lobby", func():
		creating_room = true
		message = ""
		render()
		if is_instance_valid(ui_room_name): ui_room_name.grab_focus(), toolbar)
	var list_scroll := ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size.y = 180
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browse.add_child(list_scroll)
	var list_box := VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(list_box)
	if listing.is_empty(): game.text_label(list_box, "No lobbies yet. Create one to get started.", 14, Color("bed0e4"), true)
	for item in listing:
		var item_box: VBoxContainer = game.panel_box(list_box, Color("172735"))
		var row := HBoxContainer.new()
		item_box.add_child(row)
		game.compact_label(row, str(item.name), 17, Color("e6eef8"))
		var open_seats: int = maxi(0, item.capacity - item.count)
		var seats := "Full" if open_seats == 0 else ("%d seat open" % open_seats if open_seats == 1 else "%d seats open" % open_seats)
		game.text_label(row, "%s · %s" % [seats, "Private" if item.private else "Public"], 14, Color("bed0e4"))
		var join_label: String = "Full" if item.count >= item.capacity else ("Enter code" if item.private else "Join")
		var join_button: Button = game.button(join_label, func():
			if item.private:
				selected_private_id = item.id
				draft_code = ""
				render()
				if is_instance_valid(ui_code): ui_code.grab_focus()
			else: _join(item.id, ""), row, item.count >= item.capacity)
		join_button.custom_minimum_size = Vector2(112, 36)
		if item.private and item.id == selected_private_id:
			var code_row := HBoxContainer.new()
			item_box.add_child(code_row)
			ui_code = _entry(code_row, draft_code, "Invite code", 32)
			ui_code.text_changed.connect(func(value): draft_code = value)
			ui_code.text_submitted.connect(func(_value): _join(item.id, draft_code))
			game.button("Join with code", func(): _join(item.id, draft_code), code_row)
func _render_create_room(columns: HBoxContainer) -> void:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(center)
	var create: VBoxContainer = game.panel_box(center, Color("213c46"))
	create.get_parent().custom_minimum_size.x = 420
	create.add_theme_constant_override("separation", 8)
	game.text_label(create, "Create a lobby", 21, Color("ffcf74"))
	game.text_label(create, "Lobby name", 14, Color("bed0e4"))
	ui_room_name = _entry(create, draft_room_name, "Funny Steps", 24)
	ui_room_name.text_changed.connect(func(value): draft_room_name = value)
	ui_private = CheckBox.new()
	ui_private.text = "Private lobby"
	ui_private.button_pressed = draft_private
	ui_private.toggled.connect(func(value): draft_private = value)
	create.add_child(ui_private)
	game.text_label(create, "Private lobbies appear in the list but need an invite code to join.", 14, Color("bed0e4"), true)
	game.text_label(create, "Choose the number of racers in the waiting room.", 14, Color("bed0e4"), true)
	var actions := HBoxContainer.new()
	create.add_child(actions)
	var back: Button = game.button("Back to lobbies", func(): creating_room = false; message = ""; render(), actions)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var submit := func(): _save_name(); create_room.rpc_id(1, draft_room_name, 4, draft_private, display_name)
	ui_room_name.text_submitted.connect(func(_value): submit.call())
	var create_button: Button = game.primary_button("Create lobby", submit, actions)
	create_button.custom_minimum_size.y = 42
	create_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _open_rules_editor() -> void:
	if not connected or not room.get("owner", false) or room.get("started", true) or not room.has("rules"): return
	game.open_rules_editor(room.rules, room.capacity, true, func(rules, _racer_count):
		message = ""
		send_action("save_rules", rules)
		render())

func _render_waiting_room(columns: HBoxContainer) -> void:
	var details = game.panel_box(columns)
	details.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.get_parent().size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	details.add_theme_constant_override("separation", 8)
	game.text_label(details, "Racers", 22, Color("ffcf74"))
	game.text_label(details, "%s lobby · %d of %d seats filled" % ["Private" if not room.code.is_empty() else "Public", room.members.size(), room.capacity], 15, Color("bed0e4"))
	for index in range(room.capacity):
		var seat: VBoxContainer = game.panel_box(details, Color("172735"))
		var seat_line := HBoxContainer.new()
		seat.add_child(seat_line)
		var occupied: bool = index < room.members.size()
		game.compact_label(seat_line, str(room.members[index]) if occupied else "Open seat", 16, Color("e6eef8") if occupied else Color("bed0e4"))
		var seat_status := "Bot at start"
		if occupied: seat_status = "Host" if index == 0 else "Joined"
		game.text_label(seat_line, seat_status, 14, Color("8adbbb") if occupied else Color("bed0e4"))
	details.add_child(HSeparator.new())
	if not room.code.is_empty():
		var invite := HBoxContainer.new()
		details.add_child(invite)
		var code_label: Label = game.text_label(invite, "Invite code  %s" % room.code, 16, Color("ffcf74"))
		code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var copy: Button = game.button("Copy", func(): DisplayServer.clipboard_set(str(room.code)), invite)
		copy.pressed.connect(func(): copy.text = "Copied")
	var rules_problem := ""
	if room.has("rules"):
		game.text_label(details, "Starting hand  ·  %d terrain / %d magic" % [room.rules.starting.terrain, room.rules.starting.magic], 14, Color("bed0e4"), true)
		rules_problem = RUN_RULES.problem(room.rules, room.capacity)
	if room.owner and not room.started:
		game.text_label(details, "TOTAL RACERS", 15, Color("ffcf74"))
		var row := HBoxContainer.new()
		details.add_child(row)
		game.button("−", func(): change_capacity.rpc_id(1, room.capacity - 1), row, room.capacity <= maxi(2, room.members.size()))
		game.text_label(row, "   %d   " % room.capacity, 19)
		game.button("+", func(): change_capacity.rpc_id(1, room.capacity + 1), row, room.capacity >= 4)
		if not rules_problem.is_empty(): game.text_label(details, rules_problem, 14, Color("ffb39b"), true)
		var actions := HBoxContainer.new()
		details.add_child(actions)
		if room.has("rules"):
			game.button("Edit run settings", _open_rules_editor, actions).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var start: Button = game.primary_button("Start race", func(): start_race.rpc_id(1), actions, not rules_problem.is_empty())
		start.custom_minimum_size.y = 42
		start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		game.text_label(details, "Waiting for the host to start the race.", 15, Color("bed0e4"), true)
	var chat_box = game.panel_box(columns)
	chat_box.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_box.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	game.text_label(chat_box, "LOBBY CHAT", 21, Color("ffcf74"))
	var chat_view := RichTextLabel.new()
	chat_view.custom_minimum_size.y = 160
	chat_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_view.scroll_following = true
	chat_view.text = "\n".join(room.chat) if not room.chat.is_empty() else "No messages yet. Say hello!"
	chat_box.add_child(chat_view)
	var chat_row := HBoxContainer.new()
	chat_box.add_child(chat_row)
	ui_chat = _entry(chat_row, draft_chat, "Write a message…", 240)
	ui_chat.text_changed.connect(func(value): draft_chat = value)
	ui_chat.text_submitted.connect(func(_value): _send_chat())
	game.button("Send", _send_chat, chat_row)
