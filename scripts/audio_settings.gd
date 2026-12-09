extends Control

const SETTINGS_FILE := "user://audio_settings.cfg"
const EFFECT_PATHS := {
	"click": "res://media/btn_click.wav",
	"spell": "res://media/spell_cast.wav",
	"roll": "res://media/roll.wav",
	"step": "res://media/step.wav",
	"terrain": "res://media/terrain_place.wav",
}

var music_volume := 0.7
var fx_volume := 0.8
var use_carved_board := false
var music: AudioStreamPlayer
var effect_streams := {}
var active_effects: Array[AudioStreamPlayer] = []
var overlay: Control
var overlay_layer: CanvasLayer
var confirmation: Control
var exit_button: Button
var exit_section: VBoxContainer
var sound_cursor := -1

@onready var game = get_parent()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	var settings := ConfigFile.new()
	if settings.load(SETTINGS_FILE) == OK:
		music_volume = clampf(float(settings.get_value("audio", "music", music_volume)), 0.0, 1.0)
		fx_volume = clampf(float(settings.get_value("audio", "fx", fx_volume)), 0.0, 1.0)
		use_carved_board = settings.get_value("display", "board_style", "original") == "carved"
	for kind in EFFECT_PATHS:
		effect_streams[kind] = load(EFFECT_PATHS[kind])
	music = AudioStreamPlayer.new()
	music.name = "BackgroundMusic"
	var stream: AudioStreamMP3 = load("res://media/bg_music.mp3")
	stream.loop = true
	music.stream = stream
	add_child(music)
	_apply_volumes()
	music.play()
	get_tree().node_added.connect(_on_node_added)

func _exit_tree() -> void:
	if is_instance_valid(music): music.stop()
	for player in active_effects:
		if is_instance_valid(player): player.stop()
	if get_tree() and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if node is BaseButton and not node.pressed.is_connected(_button_clicked):
		node.pressed.connect(_button_clicked)

func _button_clicked() -> void:
	play_effect("click")

func play_effect(kind: String) -> void:
	var stream: AudioStream = effect_streams.get(kind)
	if not is_instance_valid(stream): return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = _volume_db(fx_volume)
	add_child(player)
	active_effects.append(player)
	player.finished.connect(func(): active_effects.erase(player); player.queue_free())
	player.play()

func reset_sound_cursor() -> void:
	sound_cursor = -1

func consume_game_state(snapshot: Dictionary, is_new_session: bool) -> void:
	var seq := int(snapshot.get("sound_seq", 0))
	if is_new_session or sound_cursor < 0 or seq < sound_cursor:
		sound_cursor = seq
		return
	if seq > sound_cursor:
		sound_cursor = seq
		var kind := str(snapshot.get("sound_event", ""))
		play_effect(kind)
		if kind == "spell": play_effect("roll")

func _volume_db(value: float) -> float:
	return -80.0 if value <= 0.0 else linear_to_db(value)

func _apply_volumes() -> void:
	if is_instance_valid(music): music.volume_db = _volume_db(music_volume)
	for player in active_effects:
		if is_instance_valid(player): player.volume_db = _volume_db(fx_volume)

func _save_preferences() -> void:
	var settings := ConfigFile.new()
	settings.set_value("audio", "music", music_volume)
	settings.set_value("audio", "fx", fx_volume)
	settings.set_value("display", "board_style", "carved" if use_carved_board else "original")
	settings.save(SETTINGS_FILE)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if is_instance_valid(confirmation): close_confirmation()
		elif is_settings_open(): close_settings()
		elif game.has_node("TradeTerrain"): game.get_node("TradeTerrain").queue_free()
		else: open_settings()
		get_viewport().set_input_as_handled()

func is_settings_open() -> bool:
	return is_instance_valid(overlay) and not overlay.is_queued_for_deletion()

func close_settings() -> void:
	if is_instance_valid(overlay_layer): overlay_layer.queue_free()
	overlay = null
	overlay_layer = null
	confirmation = null
	exit_button = null
	exit_section = null
	if is_instance_valid(game.updater): game.updater.maybe_offer.call_deferred()

func update_race_controls() -> void:
	if not is_instance_valid(exit_button): return
	exit_section.visible = not game.state.is_empty() and game.state.phase != "won"
	exit_button.visible = exit_section.visible
	exit_button.text = "Concede" if is_instance_valid(game.lobby) and game.lobby.online else "End run"
	if not exit_section.visible: close_confirmation()

func close_confirmation() -> void:
	if is_instance_valid(confirmation):
		confirmation.queue_free()
		if is_instance_valid(exit_button) and exit_section.visible: exit_button.grab_focus()
	confirmation = null

func confirm_concession() -> void:
	if is_instance_valid(confirmation) or not is_settings_open(): return
	var online: bool = is_instance_valid(game.lobby) and game.lobby.online
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.10, 0.54)
	shade.theme = game.theme
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	confirmation = shade
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box: VBoxContainer = game.panel_box(center, Color("213c46"))
	box.get_parent().custom_minimum_size.x = 440
	box.add_theme_constant_override("separation", 12)
	game.text_label(box, "Concede this race?" if online else "End this run?", 25, Color("ffcf74"))
	var description := "You will leave this race and return to the main menu."
	if online and game.lobby.room.get("owner", false):
		description = "You will lose this race and the lobby will close for everyone."
	game.text_label(box, description, 16, Color("e6eef8"), true)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	var cancel: Button = game.primary_button("Keep racing", close_confirmation, actions)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var confirm: Button = game.button("Concede" if online else "End run", func(): close_settings(); game.concede_race(), actions)
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.add_theme_color_override("font_color", Color("ffb2a2"))
	cancel.grab_focus()

func open_settings() -> void:
	if is_settings_open(): return
	overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 100
	add_child(overlay_layer)
	var shade := ColorRect.new()
	shade.name = "SettingsOverlay"
	shade.theme = game.theme
	shade.color = Color(0.02, 0.05, 0.10, 0.86)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay = shade
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box: VBoxContainer = game.panel_box(center, Color("213c46"))
	box.get_parent().custom_minimum_size = Vector2(460, 0)
	box.add_theme_constant_override("separation", 12)
	game.text_label(box, "Settings", 27, Color("ffcf74"))
	var display := HBoxContainer.new()
	box.add_child(display)
	var style_label: Label = game.text_label(display, "Board style", 16)
	style_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var styles := OptionButton.new()
	styles.name = "BoardStyle"
	styles.add_item("Original")
	styles.add_item("Carved & Painted")
	styles.select(int(use_carved_board))
	styles.custom_minimum_size = Vector2(170, 34)
	display.add_child(styles)
	styles.item_selected.connect(func(index: int):
		use_carved_board = index == 1
		if is_instance_valid(game.board_view): game.board_view.carved_style = use_carved_board
		_save_preferences())
	box.add_child(HSeparator.new())
	_add_volume_slider(box, "Music volume", music_volume, true)
	_add_volume_slider(box, "Sound effects", fx_volume, false)
	var done: Button = game.primary_button("Resume" if not game.state.is_empty() else "Close", close_settings, box)
	done.custom_minimum_size.y = 40
	exit_section = VBoxContainer.new()
	exit_section.add_theme_constant_override("separation", 9)
	box.add_child(exit_section)
	exit_section.add_child(HSeparator.new())
	exit_button = game.button("", confirm_concession, exit_section)
	exit_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	exit_button.add_theme_color_override("font_color", Color("ffb2a2"))
	update_race_controls()
	done.grab_focus()

func _add_volume_slider(parent: Node, title: String, value: float, is_music: bool) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label: Label = game.text_label(row, title, 16)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var percent: Label = game.text_label(row, "%d%%" % roundi(value * 100), 15, Color("bed0e4"))
	percent.custom_minimum_size.x = 45
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 1
	slider.step = 0.01
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = title
	parent.add_child(slider)
	slider.value_changed.connect(func(next: float):
		if is_music: music_volume = next
		else: fx_volume = next
		percent.text = "%d%%" % roundi(next * 100)
		_apply_volumes()
		_save_preferences())
