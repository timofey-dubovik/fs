extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func wait_until(predicate: Callable, seconds := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		await create_timer(0.05).timeout
	return false

func verify_host_rules(lobby) -> bool:
	if not await wait_until(func(): return lobby.room.chat.any(func(line): return "guest rules sent" in line)):
		return false
	if lobby.room.rules.starting.terrain != 5:
		print("FAIL: guest changed the rules")
		return false
	var invalid: Dictionary = lobby.room.rules.duplicate(true)
	invalid.starting.magic = 99
	lobby.send_action("save_rules", invalid)
	if not await wait_until(func(): return "needs" in lobby.message):
		print("FAIL: invalid deck settings were accepted")
		return false
	lobby._open_rules_editor()
	var editor = lobby.game.rules_editor
	if not is_instance_valid(editor): return false
	editor.preset_buttons.Tiny.pressed.emit()
	editor.commit_button.pressed.emit()
	if not await wait_until(func(): return lobby.room.rules.terrain.forest.copies == 3 and lobby.room.rules.magic.haste.copies == 2):
		print("FAIL: host deck preset was not saved")
		return false
	lobby._open_rules_editor()
	editor = lobby.game.rules_editor
	if not is_instance_valid(editor) or not editor.preset_buttons.Tiny.button_pressed: return false
	editor.hand_fields.terrain.value = 1
	editor.hand_fields.magic.value = 1
	for kind in ["terrain", "magic"]:
		for card in editor.card_fields[kind]:
			editor.card_fields[kind][card].toggle.button_pressed = card in ["forest", "haste"]
	editor.card_fields.terrain.forest.copies.value = 2
	editor.card_fields.magic.haste.copies.value = 2
	editor.commit_button.pressed.emit()
	if not await wait_until(func(): return lobby.room.rules.starting.terrain == 1 and lobby.room.rules.terrain.forest.copies == 2):
		print("FAIL: host rules were not saved")
		return false
	lobby.change_capacity.rpc_id(1, 3)
	if not await wait_until(func(): return lobby.room.capacity == 3): return false
	lobby.start_race.rpc_id(1)
	if not await wait_until(func(): return "needs 3" in lobby.message) or not lobby.game.state.is_empty():
		print("FAIL: race started without enough cards at the new capacity")
		return false
	lobby.change_capacity.rpc_id(1, 2)
	return await wait_until(func(): return lobby.room.capacity == 2)

func run() -> void:
	var is_host := "host" in OS.get_cmdline_user_args()
	var verify_rules := "rules" in OS.get_cmdline_user_args()
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var lobby = game.lobby
	lobby.online = true
	lobby.token = Crypto.new().generate_random_bytes(32).hex_encode()
	lobby.display_name = "Host" if is_host else "Guest"
	game.multiplayer.connected_to_server.connect(lobby._connected)
	var peer := WebSocketMultiplayerPeer.new()
	var endpoint := OS.get_environment("FUNNY_STEPS_TEST_URL")
	if endpoint.is_empty(): endpoint = "ws://127.0.0.1:23570"
	peer.create_client(endpoint)
	game.multiplayer.multiplayer_peer = peer
	if not await wait_until(func(): return lobby.connected):
		print("FAIL: connection")
		quit(1)
		return
	await create_timer(0.3).timeout
	if is_host:
		lobby.create_room.rpc_id(1, "Integration test", 4, true, "Host")
		if not await wait_until(func(): return not lobby.room.is_empty()):
			print("FAIL: creation")
			quit(1)
			return
		var code_file := FileAccess.open("user://test_lobby_" + lobby.room.id, FileAccess.WRITE)
		code_file.store_string(lobby.room.code)
		code_file.close()
		lobby.change_capacity.rpc_id(1, 2)
		if not await wait_until(func(): return lobby.room.members.size() == 2):
			print("FAIL: join")
			quit(1)
			return
		if verify_rules and not await verify_host_rules(lobby):
			print("FAIL: host rules editor")
			quit(1)
			return
		lobby.ui_chat.text = "unfinished message"
		lobby.ui_chat.text_changed.emit("unfinished message")
		lobby.chat.rpc_id(1, "hello")
		if not await wait_until(func(): return not lobby.room.chat.is_empty()):
			print("FAIL: chat")
			quit(1)
			return
		if lobby.ui_chat.text != "unfinished message":
			print("FAIL: chat draft lost on update")
			quit(1)
			return
		lobby.start_race.rpc_id(1)
	else:
		if not await wait_until(func(): return not lobby.listing.is_empty()):
			print("FAIL: listing")
			quit(1)
			return
		lobby.join_room.rpc_id(1, lobby.listing[0].id, "wrong", "Guest")
		if not await wait_until(func(): return not lobby.message.is_empty()):
			print("FAIL: private lobby accepted wrong code")
			quit(1)
			return
		var code_path: String = "user://test_lobby_" + lobby.listing[0].id
		if not await wait_until(func(): return FileAccess.file_exists(code_path)):
			print("FAIL: no test code")
			quit(1)
			return
		var code := FileAccess.get_file_as_string(code_path)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(code_path))
		lobby.join_room.rpc_id(1, lobby.listing[0].id, code, "Guest")
		if verify_rules:
			if not await wait_until(func(): return lobby.room.has("rules")):
				print("FAIL: guest didn't receive default rules")
				quit(1)
				return
			lobby._open_rules_editor()
			if game.has_rules_editor() or game.root.find_children("*", "Button", true, false).any(func(control): return control.text == "Edit run settings"):
				print("FAIL: guest can access the rules editor")
				quit(1)
				return
			var unauthorized: Dictionary = lobby.room.rules.duplicate(true)
			unauthorized.starting.terrain = 4
			lobby.send_action("save_rules", unauthorized)
			lobby.chat.rpc_id(1, "guest rules sent")
	if not await wait_until(func(): return not game.state.is_empty()):
		print("FAIL: start")
		quit(1)
		return
	if game.state.players.size() != 2:
		print("FAIL: player count")
		quit(1)
		return
	if verify_rules:
		var local_racer: Dictionary = game.state.players[int(game.get_meta("slot"))]
		if local_racer.terrain != ["forest"] or local_racer.magic != ["haste"]:
			print("FAIL: race did not deal the configured starting hand")
			quit(1)
			return
	var slot: int = game.get_meta("slot")
	var race := "gnome" if is_host else "elf"
	if game.state.phase != "character":
		print("FAIL: character selection before guessing")
		quit(1)
		return
	lobby.send_action("character", {"race":race, "specialty":"wizard"})
	if not await wait_until(func(): return game.state.phase == "guess"):
		print("FAIL: character selection synchronization")
		quit(1)
		return
	if game.state.players[slot].race != race or game.state.players[slot].mana != 4:
		print("FAIL: chosen character stats")
		quit(1)
		return
	lobby.send_action("guess", {"value":1 if is_host else 2})
	if not await wait_until(func(): return game.state.phase != "guess", 6):
		print("FAIL: action synchronization")
		quit(1)
		return
	if not await wait_until(func(): return game.state.phase == "terrain", 12):
		print("FAIL: race opening")
		quit(1)
		return
	while game.state.phase == "terrain":
		if game.current_player() == int(game.get_meta("slot")): lobby.send_action("skip", {})
		await create_timer(0.2).timeout
	if game.state.phase not in ["magic", "move"]:
		print("FAIL: terrain turns")
		quit(1)
		return
	if game.state.phase == "magic" and game.current_player() == int(game.get_meta("slot")):
		var effect := ""
		if "discard" in OS.get_cmdline_user_args() and not "audio" in OS.get_cmdline_user_args():
			var hand: Array = game.state.players[slot].magic
			var remaining := hand.size() - 1
			lobby.send_action("discard_magic", {"card":hand[0]})
			if not await wait_until(func(): return game.state.players[slot].magic.size() == remaining and game.state.players[slot].rerolls == 1) or game.state.phase != "magic":
				print("FAIL: discard must update the hand without rolling")
				quit(1)
				return
		if "audio" in OS.get_cmdline_user_args(): effect = game.state.players[slot].magic[0]
		lobby.send_action("roll", {"effect": effect, "target": 1 - slot})
	if not await wait_until(func(): return game.state.phase == "move", 5):
		print("FAIL: rolling")
		quit(1)
		return
	if "audio" in OS.get_cmdline_user_args() or "audio_plain" in OS.get_cmdline_user_args():
		var expected_sound := "spell" if "audio" in OS.get_cmdline_user_args() else "roll"
		if game.state.get("sound_event", "") != expected_sound:
			print("FAIL: roll sound was not synchronized")
			quit(1)
			return
		var spell_seq: int = game.state.sound_seq
		await create_timer(0.6).timeout
		if game.current_player() == int(game.get_meta("slot")): lobby.send_action("move", {"dx":1, "dy":0})
		if not await wait_until(func(): return int(game.state.get("sound_seq", 0)) > spell_seq, 5) or game.state.get("sound_event", "") != "step":
			print("FAIL: step sound was not synchronized")
			quit(1)
			return
	if is_host and "concede_host_reconnect" in OS.get_cmdline_user_args():
		peer.close()
		game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		lobby.connected = false
		game.state = {}
		await create_timer(0.5).timeout
		var reconnected := WebSocketMultiplayerPeer.new()
		reconnected.create_client(endpoint)
		game.multiplayer.multiplayer_peer = reconnected
		if not await wait_until(func(): return not game.state.is_empty() and lobby.room.get("owner", false)):
			print("FAIL: host ownership was not restored")
			quit(1)
			return
	var host_concedes := "concede_host" in OS.get_cmdline_user_args() or "concede_host_reconnect" in OS.get_cmdline_user_args()
	if "concede_guest" in OS.get_cmdline_user_args() or host_concedes:
		var is_conceder := is_host if host_concedes else not is_host
		if is_conceder:
			game.audio_settings.open_settings()
			game.audio_settings.confirm_concession()
			var confirm_button: Button
			var host_warning := false
			for element in game.audio_settings.confirmation.find_children("*", "", true, false):
				if element is Button and element.text == "Concede": confirm_button = element
				if element is Label and "lobby will close" in element.text: host_warning = true
			if not is_instance_valid(confirm_button) or (is_host and not host_warning):
				print("FAIL: concession confirmation missing")
				quit(1)
				return
			confirm_button.pressed.emit()
			if not await wait_until(func(): return not lobby.online and game.state.is_empty()):
				print("FAIL: conceder did not return to menu")
				quit(1)
				return
		elif host_concedes:
			if not await wait_until(func(): return not lobby.online and game.state.is_empty() and "Host conceded" in game.notice):
				print("FAIL: host concession did not close lobby")
				quit(1)
				return
		else:
			if not await wait_until(func(): return "Guest conceded" in game.notice and game.state.players.any(func(player): return player.get("conceded", false))):
				print("FAIL: guest concession was not recorded and announced")
				quit(1)
				return
		print("PASS: concession ", "host" if is_host else "guest")
		await create_timer(3.2).timeout
		game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		game.queue_free()
		await process_frame
		await create_timer(0.5).timeout
		quit(0)
		return
	if not is_host:
		var old_seat: int = game.get_meta("slot")
		peer.close()
		game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		lobby.connected = false
		game.state = {}
		await create_timer(0.5).timeout
		var replacement := WebSocketMultiplayerPeer.new()
		replacement.create_client(endpoint)
		game.multiplayer.multiplayer_peer = replacement
		if not await wait_until(func(): return not game.state.is_empty()):
			print("FAIL: reconnection")
			quit(1)
			return
		if game.get_meta("slot") != old_seat:
			print("FAIL: reconnected seat")
			quit(1)
			return
	print("PASS: ", "host" if is_host else "guest")
	await create_timer(3.0).timeout
	game.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(0)
