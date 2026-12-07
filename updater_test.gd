extends SceneTree

func _initialize() -> void:
	call_deferred("run_test")

func write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func run_test() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var updater = game.updater
	var test_dir := ProjectSettings.globalize_path("user://update helper test")
	DirAccess.make_dir_recursive_absolute(test_dir)
	updater.package_path = test_dir.path_join("Funny Steps.pck")
	updater.staged_path = test_dir.path_join("Funny Steps.download.pck")
	write_text(updater.package_path, "old package")
	write_text(updater.staged_path, "new package")
	var new_hash := FileAccess.get_sha256(updater.staged_path)
	if "helper" in OS.get_cmdline_user_args():
		updater.available = {"sha256":new_hash}
		var harmless_exe := OS.get_environment("SystemRoot").path_join("System32/where.exe")
		if not updater.launch_helper(harmless_exe, OS.get_process_id()):
			push_error("Could not launch helper")
			quit(1)
			return
		print("HELPER TEST DIR: ", test_dir)
		game.queue_free()
		await process_frame
		await create_timer(0.5).timeout
		quit(0)
		return
	game.state = {"phase":"move"}
	for version in ["0.0.2", "0.0.3", "0.0.4.invalid", null]:
		var stale_request := HTTPRequest.new()
		updater.add_child(stale_request)
		var stale_manifest := JSON.stringify({"sha256":new_hash, "size":11, "version":version}).to_utf8_buffer()
		updater._manifest_received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), stale_manifest, stale_request)
		if not updater.available.is_empty():
			push_error("Older, same-version, and invalid packages must not be offered")
			quit(1)
			return
	var request := HTTPRequest.new()
	updater.add_child(request)
	var manifest := JSON.stringify({"sha256":new_hash, "size":11, "version":"0.0.10"}).to_utf8_buffer()
	updater._manifest_received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), manifest, request)
	if updater.available.get("sha256", "") != new_hash or is_instance_valid(updater.layer):
		push_error("Update check must defer its offer during a race")
		quit(1)
		return
	game.state = {}
	updater.maybe_offer()
	if not is_instance_valid(updater.layer):
		push_error("Update offer did not appear at the menu")
		quit(1)
		return
	var later: Button
	for node in updater.layer.find_children("*", "Button", true, false):
		if node.text == "Later": later = node
	later.pressed.emit()
	if not updater.dismissed or is_instance_valid(updater.layer):
		push_error("Declining an update must leave the game running")
		quit(1)
		return
	updater.busy = true
	updater.available = {"sha256":"a".repeat(64), "size":11}
	updater.update_request = HTTPRequest.new()
	updater.add_child(updater.update_request)
	updater._download_finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	if updater.busy or FileAccess.get_file_as_string(updater.package_path) != "old package" or FileAccess.file_exists(updater.staged_path):
		push_error("Corrupt downloads must be discarded without changing the installed package")
		quit(1)
		return
	DirAccess.remove_absolute(updater.package_path)
	game.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	print("PASS: update offer and integrity checks")
	quit(0)
