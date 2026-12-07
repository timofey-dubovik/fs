extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var audio = game.audio_settings
	if not audio.music.playing or not audio.music.stream.loop:
		push_error("Background music does not loop")
		quit(1)
		return
	var clicks_before: int = audio.active_effects.size()
	var test_button: Button = game.button("Audio test", func(): pass, game.root)
	test_button.pressed.emit()
	if audio.active_effects.size() != clicks_before + 1:
		push_error("Button press did not play its sound")
		quit(1)
		return
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	audio._input(esc)
	if not audio.is_settings_open() or audio.exit_button.visible or audio.find_children("*", "HSlider", true, false).size() != 2:
		push_error("Main menu settings are incorrect")
		quit(1)
		return
	await process_frame
	var close_button: Button
	for candidate in audio.find_children("*", "Button", true, false):
		if candidate.text == "Close": close_button = candidate
	var click_position := close_button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = click_position
	root.push_input(motion, true)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = click_position
	press.pressed = true
	root.push_input(press, true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = click_position
	root.push_input(release, true)
	await process_frame
	if audio.is_settings_open():
		push_error("Settings Close button did not receive mouse input")
		quit(1)
		return
	audio._input(esc)
	game.start_game({}, false)
	if not audio.is_settings_open() or not audio.exit_button.visible or audio.exit_button.text != "End run":
		push_error("Settings did not retain the solo exit control")
		quit(1)
		return
	game.state.order = [0, 1, 2, 3]
	game.state.index = 0
	game.state.phase = "terrain"
	game.state.players[0].terrain = ["stone"]
	if not game.place(0, "stone", 5, 0) or game.state.get("sound_event", "") != "terrain":
		push_error("Successful terrain placement did not emit its sound")
		quit(1)
		return
	var terrain_seq: int = game.state.sound_seq
	if game.place(0, "stone", 6, 0) or game.state.sound_seq != terrain_seq:
		push_error("Invalid terrain placement emitted a sound")
		quit(1)
		return
	game.state.phase = "magic"
	game.perform(0, "roll", {"effect": ""})
	if game.state.sound_seq != terrain_seq + 1 or game.state.sound_event != "roll":
		push_error("Ordinary roll did not emit its sound")
		quit(1)
		return
	game.state.phase = "magic"
	game.state.players[0].magic = ["haste"]
	game.perform(0, "roll", {"effect": "haste"})
	if game.state.sound_seq != terrain_seq + 2 or game.state.sound_event != "spell":
		push_error("Spell cast did not emit its sound")
		quit(1)
		return
	game.perform(0, "move", {"dx": 1, "dy": 0})
	if game.state.sound_seq != terrain_seq + 3 or game.state.sound_event != "step":
		push_error("Player step did not emit its sound")
		quit(1)
		return
	var old_count: int = audio.active_effects.size()
	audio.reset_sound_cursor()
	audio.consume_game_state({"sound_seq": 1, "sound_event": "step"}, true)
	if audio.active_effects.size() != old_count:
		push_error("Reconnection replayed an old sound")
		quit(1)
		return
	audio.consume_game_state({"sound_seq": 2, "sound_event": "step"}, false)
	audio.consume_game_state({"sound_seq": 2, "sound_event": "step"}, false)
	if audio.active_effects.size() != old_count + 1:
		push_error("A sound event was missed or played twice")
		quit(1)
		return
	audio.consume_game_state({"sound_seq": 3, "sound_event": "spell"}, false)
	if audio.active_effects.size() != old_count + 3:
		push_error("Spell roll did not play both effects")
		quit(1)
		return
	audio.confirm_concession()
	if not is_instance_valid(audio.confirmation) or game.state.is_empty():
		push_error("End run did not request confirmation")
		quit(1)
		return
	audio.close_confirmation()
	if not audio.is_settings_open() or game.state.is_empty():
		push_error("Cancel did not return to settings")
		quit(1)
		return
	audio._input(esc)
	if audio.is_settings_open():
		push_error("Escape did not close settings")
		quit(1)
		return
	audio.open_settings()
	audio.confirm_concession()
	var confirm_button: Button
	for candidate in audio.confirmation.find_children("*", "Button", true, false):
		if candidate.text == "End run": confirm_button = candidate
	confirm_button.pressed.emit()
	if not game.state.is_empty() or game.notice != "Run ended. You lost.":
		push_error("Confirmed end run did not return to menu")
		quit(1)
		return
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	print("PASS: audio settings and sound events")
	quit(0)
