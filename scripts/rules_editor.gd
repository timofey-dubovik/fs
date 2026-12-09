extends ColorRect

signal submitted(rules: Dictionary, racer_count: int)
signal cancelled

const RULES = preload("res://scripts/run_rules.gd")
const BOARD = preload("res://scripts/board.gd")
const GOLD := Color("ffcf74")
const MUTED := Color("a9bfd4")
const TERRAIN_TINT := Color("8adbbb")
const MAGIC_TINT := Color("d5b8ff")

var draft: Dictionary
var racers: int
var online: bool
var descriptions: Dictionary
var hand_fields := {}
var deck_summaries := {}
var card_fields := {}
var hand_note: Label
var racer_buttons := {}
var bot_note: Label
var preset_buttons := {}
var preset_decks := {}
var preset_status: Label
var status: Label
var commit_button: Button

func _ready() -> void:
	color = Color("101b2a")
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 22)
	var screen := VBoxContainer.new()
	screen.add_theme_constant_override("separation", 12)
	margin.add_child(screen)

	var header: VBoxContainer = get_parent().panel_box(screen, Color("213c46"))
	_text(header, "Run settings" if online else "Set up a solo race", 30, GOLD)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	screen.add_child(body)
	var hand: VBoxContainer = get_parent().panel_box(body)
	hand.get_parent().custom_minimum_size.x = 238
	hand.get_parent().size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	hand.add_theme_constant_override("separation", 10)
	if not online:
		_text(hand, "Total racers", 18)
		var racer_row := HBoxContainer.new()
		racer_row.add_theme_constant_override("separation", 6)
		hand.add_child(racer_row)
		for count in range(RULES.MIN_RACERS, RULES.MAX_RACERS + 1):
			var button := _choice_button(racer_row, str(count))
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.tooltip_text = "%d total racers" % count
			button.pressed.connect(func(): set_racer_count(count))
			racer_buttons[count] = button
		bot_note = _text(hand, "", 14, MUTED)
		hand.add_child(HSeparator.new())
	_text(hand, "Starting hand", 21)
	hand_note = _text(hand, "", 14, MUTED)
	hand_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for kind in RULES.CARDS:
		var row := HBoxContainer.new()
		hand.add_child(row)
		var caption := _text(row, kind.capitalize(), 16, _tint(kind))
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var field := _number(row, 0, RULES.MAX_STARTING_CARDS, draft.starting[kind])
		field.tooltip_text = "Starting %s cards per racer" % kind
		field.value_changed.connect(func(value):
			draft.starting[kind] = int(value)
			_refresh())
		hand_fields[kind] = field
	hand.add_child(HSeparator.new())
	_text(hand, "Deck totals", 18)
	for kind in RULES.CARDS:
		var summary := VBoxContainer.new()
		summary.add_theme_constant_override("separation", 2)
		hand.add_child(summary)
		_text(summary, kind.capitalize(), 14, _tint(kind))
		deck_summaries[kind] = _text(summary, "", 14, MUTED)

	var deck_panel: VBoxContainer = get_parent().panel_box(body)
	deck_panel.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_panel.get_parent().size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	deck_panel.add_theme_constant_override("separation", 10)
	var deck_controls := HBoxContainer.new()
	deck_panel.add_child(deck_controls)
	var deck_title := _text(deck_controls, "Deck", 21)
	deck_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var customize := Button.new()
	customize.text = "Customize deck"
	customize.toggle_mode = true
	customize.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	deck_controls.add_child(customize)
	_build_presets(deck_panel)
	var decks := TabContainer.new()
	decks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	decks.size_flags_vertical = Control.SIZE_EXPAND_FILL
	decks.add_theme_font_size_override("font_size", 16)
	decks.add_theme_stylebox_override("panel", _surface(Color("18283a"), 8, 10))
	decks.add_theme_stylebox_override("tab_selected", _surface(Color("314b61"), 5, 10))
	decks.add_theme_stylebox_override("tab_unselected", _surface(Color("1c2c3e"), 5, 10))
	decks.add_theme_stylebox_override("tab_hovered", _surface(Color("2c4257"), 5, 10))
	deck_panel.add_child(decks)
	decks.hide()
	var deck_help := _text(deck_panel, "Choose a preset or adjust individual card counts.", 14, MUTED)
	customize.toggled.connect(func(expanded: bool):
		decks.visible = expanded
		deck_panel.get_parent().size_flags_vertical = Control.SIZE_FILL if expanded else Control.SIZE_SHRINK_BEGIN
		deck_help.visible = not expanded
		customize.text = "Hide deck details" if expanded else "Customize deck")
	for kind in RULES.CARDS:
		var deck_view := _deck_view(kind)
		decks.add_child(deck_view)
		decks.set_tab_title(decks.get_tab_count() - 1, kind.capitalize() + " deck")

	var footer: VBoxContainer = get_parent().panel_box(screen)
	status = _text(footer, "", 14, MUTED)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	footer.add_child(actions)
	var back: Button = get_parent().button("Cancel" if online else "Back", func(): cancelled.emit(), actions)
	get_parent().button("Restore defaults", _restore_defaults, actions)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	commit_button = get_parent().primary_button("Save rules" if online else "Choose character", _submit, actions)
	commit_button.custom_minimum_size = Vector2(154, 38)
	_refresh()
	back.grab_focus.call_deferred()

func _build_presets(parent: VBoxContainer) -> void:
	preset_status = _text(parent, "Deck presets", 14, MUTED)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 6)
	parent.add_child(choices)
	for name in RULES.DECK_PRESETS:
		var decks := RULES.deck_preset(name)
		preset_decks[name] = decks
		var totals := "%d terrain · %d magic" % [RULES.total(decks, "terrain"), RULES.total(decks, "magic")]
		var button := _choice_button(choices, name + "\n" + totals)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(126, 44)
		button.tooltip_text = "Apply the %s preset to both decks. Restores all card types and keeps the starting hand." % name
		button.pressed.connect(func(): _apply_preset(name))
		preset_buttons[name] = button

func _choice_button(parent: Node, title: String) -> Button:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.custom_minimum_size.y = 34
	button.add_theme_stylebox_override("normal", _surface(Color("192c3a"), 5, 8))
	button.add_theme_stylebox_override("hover", _surface(Color("314b61"), 5, 8))
	button.add_theme_stylebox_override("pressed", _surface(Color("375e65"), 5, 8))
	button.add_theme_stylebox_override("hover_pressed", _surface(Color("406e74"), 5, 8))
	button.add_theme_color_override("font_pressed_color", Color("f0fff7"))
	parent.add_child(button)
	return button

func _deck_view(kind: String) -> Control:
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	var headings := HBoxContainer.new()
	content.add_child(headings)
	var card_heading := _text(headings, "Card", 14, MUTED)
	card_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column_heading(headings, "Copies", 88)
	_column_heading(headings, "Enabled", 94)

	var scroller := ScrollContainer.new()
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroller.follow_focus = true
	content.add_child(scroller)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 3)
	scroller.add_child(rows)
	card_fields[kind] = {}

	for card in RULES.CARDS[kind]:
		var entry: Dictionary = draft[kind][card]
		var tint := TERRAIN_TINT if kind == "terrain" else MAGIC_TINT
		if kind == "terrain": tint = BOARD.TERRAIN_COLORS[card]
		var panel := PanelContainer.new()
		rows.add_child(panel)
		var style := _surface(Color("22364a"), 5, 8)
		style.content_margin_top = 1
		style.content_margin_bottom = 1
		panel.add_theme_stylebox_override("panel", style)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_constant_override("separation", 0)
		row.add_child(text)
		var title := _text(text, card.capitalize(), 16, tint)
		var description := _text(text, descriptions[card], 13, MUTED)
		description.clip_text = true
		description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		description.tooltip_text = descriptions[card]
		var copies := _number(row, 1, RULES.MAX_COPIES, entry.copies)
		copies.tooltip_text = "%s copies in the deck" % card.capitalize()
		var toggle := CheckButton.new()
		toggle.custom_minimum_size.x = 80
		toggle.add_theme_font_size_override("font_size", 14)
		toggle.tooltip_text = "Include %s in the deck" % card.capitalize()
		row.add_child(toggle)
		card_fields[kind][card] = {"toggle": toggle, "copies": copies, "title": title, "description": description}
		copies.value_changed.connect(func(value):
			draft[kind][card].copies = int(value)
			_refresh())
		toggle.toggled.connect(func(enabled):
			draft[kind][card].enabled = enabled
			_update_card(kind, card)
			_refresh())
		_update_card(kind, card)
	return content

func set_racer_count(count: int) -> void:
	racers = count
	_refresh()

func _update_card(kind: String, card: String) -> void:
	var entry: Dictionary = draft[kind][card]
	var fields: Dictionary = card_fields[kind][card]
	fields.toggle.set_pressed_no_signal(entry.enabled)
	fields.toggle.text = "On" if entry.enabled else "Off"
	fields.toggle.add_theme_color_override("font_color", TERRAIN_TINT if entry.enabled else MUTED)
	fields.copies.set_value_no_signal(entry.copies)
	fields.copies.editable = entry.enabled
	fields.title.modulate.a = 1.0 if entry.enabled else 0.55
	fields.description.modulate.a = 1.0 if entry.enabled else 0.55

func _apply_preset(name: String) -> void:
	var decks: Dictionary = preset_decks[name].duplicate(true)
	for kind in RULES.CARDS:
		draft[kind] = decks[kind]
		for card in RULES.CARDS[kind]:
			_update_card(kind, card)
	_refresh()

func _restore_defaults() -> void:
	draft = RULES.defaults()
	if not online: racers = RULES.MAX_RACERS
	for kind in RULES.CARDS:
		hand_fields[kind].set_value_no_signal(draft.starting[kind])
		for card in RULES.CARDS[kind]:
			_update_card(kind, card)
	_refresh()

func _submit() -> void:
	if RULES.problem(draft, racers).is_empty():
		submitted.emit(draft.duplicate(true), racers)

func _refresh() -> void:
	if not online:
		bot_note.text = "You + %d %s" % [racers - 1, "bot" if racers == 2 else "bots"]
		for count in racer_buttons:
			racer_buttons[count].set_pressed_no_signal(count == racers)
	hand_note.text = "Cards dealt to each of %d racers." % racers
	for kind in RULES.CARDS:
		var count := RULES.total(draft, kind)
		var dealt: int = draft.starting[kind] * racers
		deck_summaries[kind].text = "%d in deck  ·  %d dealt" % [count, dealt]
		deck_summaries[kind].add_theme_color_override("font_color", Color("ffb39b") if dealt > count else MUTED)
	var matches_preset := false
	for name in preset_buttons:
		var preset: Dictionary = preset_decks[name]
		var selected: bool = draft.terrain == preset.terrain and draft.magic == preset.magic
		preset_buttons[name].set_pressed_no_signal(selected)
		matches_preset = matches_preset or selected
	preset_status.text = "Deck presets" if matches_preset else "Deck presets  ·  Custom deck"
	var problem := RULES.problem(draft, racers)
	status.text = problem
	status.visible = not problem.is_empty()
	status.add_theme_color_override("font_color", Color("ffb39b"))
	commit_button.disabled = status.visible

func _surface(tint: Color, radius: int, inset: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(radius)
	style.content_margin_left = inset
	style.content_margin_right = inset
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style

func _tint(kind: String) -> Color:
	return TERRAIN_TINT if kind == "terrain" else MAGIC_TINT

func _column_heading(parent: Node, title: String, width: int) -> void:
	var caption := _text(parent, title, 14, MUTED)
	caption.custom_minimum_size.x = width
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _number(parent: Node, minimum: int, maximum: int, value: int) -> SpinBox:
	var field := SpinBox.new()
	field.custom_minimum_size = Vector2(84, 36)
	field.min_value = minimum
	field.max_value = maximum
	field.step = 1
	field.value = value
	field.get_line_edit().alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(field)
	return field

func _text(parent: Node, value: String, points: int, tint := Color("e6eef8")) -> Label:
	var caption := Label.new()
	caption.text = value
	caption.add_theme_font_size_override("font_size", points)
	caption.add_theme_color_override("font_color", tint)
	parent.add_child(caption)
	return caption
