extends Node

const BASE_URL := "https://bladelores.duckdns.org/funny-steps-updates/"
const MAX_PACKAGE_SIZE := 128 * 1024 * 1024
const HELPER_RESOURCE := "res://scripts/update_helper.ps1"

var available := {}
var dismissed := false
var busy := false
var layer: CanvasLayer
var status_label: Label
var progress: ProgressBar
var package_path := ""
var staged_path := ""
var update_request: HTTPRequest

@onready var game = get_parent()

func _ready() -> void:
	set_process(false)
	# Only installed Windows builds with a separate adjacent package can update.
	if OS.get_name() != "Windows" or "--server" in OS.get_cmdline_user_args(): return
	package_path = OS.get_executable_path().get_basename() + ".pck"
	if not FileAccess.file_exists(package_path) or FileAccess.file_exists(package_path + ".local"): return
	staged_path = package_path + ".download-" + str(OS.get_process_id())
	var request := HTTPRequest.new()
	request.timeout = 10.0
	request.max_redirects = 0
	request.body_size_limit = 16384
	add_child(request)
	request.request_completed.connect(_manifest_received.bind(request))
	if request.request(BASE_URL + "manifest.json", ["Cache-Control: no-cache"]) != OK: request.queue_free()

func _manifest_received(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray, request: HTTPRequest) -> void:
	request.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or status != 200: return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not parsed is Dictionary: return
	var version: Variant = parsed.get("version")
	if not version is String or not is_newer_release(version, ProjectSettings.get_setting("application/config/version", "")): return
	var hash_value := str(parsed.get("sha256", "")).to_lower()
	var size_value := int(parsed.get("size", 0))
	if hash_value.length() != 64 or not hash_value.is_valid_hex_number(false) or size_value <= 0 or size_value > MAX_PACKAGE_SIZE: return
	if FileAccess.get_sha256(package_path).to_lower() == hash_value: return
	available = {"sha256":hash_value, "size":size_value, "version":version}
	maybe_offer()

func is_newer_release(candidate: String, installed: String) -> bool:
	var format := RegEx.create_from_string("\\A[0-9]{1,9}(\\.[0-9]{1,9}){2}\\z")
	if format.search(candidate) == null or format.search(installed) == null: return false
	var candidate_parts := candidate.split(".")
	var installed_parts := installed.split(".")
	for i in range(3):
		var offered := int(candidate_parts[i])
		var current := int(installed_parts[i])
		if offered != current: return offered > current
	return false

func maybe_offer() -> void:
	if available.is_empty() or dismissed or busy or not game.state.is_empty() or game.has_rules_editor(): return
	if is_instance_valid(game.lobby) and game.lobby.online: return
	if is_instance_valid(game.audio_settings) and game.audio_settings.is_settings_open(): return
	_show_dialog("Update available", "The game will restart after the update is installed.", true)

func _show_dialog(title: String, detail: String, offer: bool) -> void:
	_close_dialog()
	layer = CanvasLayer.new()
	layer.layer = 200
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.10, 0.86)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box: VBoxContainer = game.panel_box(center, Color("213c46"))
	box.get_parent().custom_minimum_size.x = 460
	box.add_theme_constant_override("separation", 12)
	game.text_label(box, title, 25, Color("ffcf74"))
	if available.has("version"):
		var current := str(ProjectSettings.get_setting("application/config/version", ""))
		game.text_label(box, "Installed %s  →  Available %s" % [current, available.version], 17, Color("bed0e4"))
	status_label = game.text_label(box, detail, 16, Color("e6eef8"), true)
	if busy:
		progress = ProgressBar.new()
		progress.max_value = float(available.size)
		progress.custom_minimum_size.y = 20
		box.add_child(progress)
	elif not available.is_empty():
		var row := HBoxContainer.new()
		box.add_child(row)
		var later: Button = game.button("Later", func(): dismissed = true; _close_dialog(), row)
		later.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var update: Button = game.primary_button("Update & restart" if offer else "Retry", _start_download, row)
		update.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		later.grab_focus()
	else:
		game.button("Close", func(): dismissed = true; _close_dialog(), box)

func _close_dialog() -> void:
	set_process(false)
	if is_instance_valid(layer): layer.queue_free()
	layer = null
	status_label = null
	progress = null

func _start_download() -> void:
	if busy or available.is_empty(): return
	busy = true
	_show_dialog("Downloading update", "Downloading and checking the new game data…", false)
	# The file name is derived only from a validated digest, never a server-supplied path.
	update_request = HTTPRequest.new()
	update_request.timeout = 120.0
	update_request.max_redirects = 0
	update_request.body_size_limit = MAX_PACKAGE_SIZE
	update_request.download_file = staged_path
	add_child(update_request)
	update_request.request_completed.connect(_download_finished)
	var error := update_request.request(BASE_URL + str(available.sha256) + ".pck")
	if error != OK:
		update_request.queue_free()
		_download_failed("Could not start the download.")
	else:
		set_process(true)

func _process(_delta: float) -> void:
	if is_instance_valid(progress) and is_instance_valid(update_request):
		progress.value = update_request.get_downloaded_bytes()

func _download_finished(result: int, status: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	update_request.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or status != 200:
		_download_failed("The download failed. Your current game is unchanged.")
		return
	var staged := FileAccess.open(staged_path, FileAccess.READ)
	if staged == null:
		_download_failed("Could not read the downloaded file.")
		return
	var size := staged.get_length()
	staged.close()
	if size != int(available.size) or FileAccess.get_sha256(staged_path).to_lower() != available.sha256:
		_download_failed("The update did not pass its integrity check. Your current game is unchanged.")
		return
	if not launch_helper(OS.get_executable_path(), OS.get_process_id()):
		_download_failed("Could not launch the update helper.")
		return
	get_tree().quit()

func launch_helper(executable: String, game_pid: int) -> bool:
	var helper_path := ProjectSettings.globalize_path("user://update-helper-%d.ps1" % OS.get_process_id())
	var helper_source := FileAccess.get_file_as_string(HELPER_RESOURCE)
	if helper_source.is_empty():
		return false
	var helper := FileAccess.open(helper_path, FileAccess.WRITE)
	if helper == null:
		return false
	helper.store_string(helper_source)
	helper.close()
	var powershell := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
	var args := PackedStringArray(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", helper_path, "-GamePid", str(game_pid), "-Executable", executable, "-Package", package_path, "-Staged", staged_path, "-ExpectedHash", str(available.sha256)])
	if OS.create_process(powershell, args) < 0:
		DirAccess.remove_absolute(helper_path)
		return false
	return true

func _download_failed(reason: String) -> void:
	busy = false
	if FileAccess.file_exists(staged_path): DirAccess.remove_absolute(staged_path)
	_show_dialog("Update unavailable", reason, false)
