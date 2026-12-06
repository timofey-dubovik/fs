extends Control

const BOARD = preload("res://scripts/board.gd")
const MARGIN := 5.0
var game_state: Dictionary
var player_colors: Array
var scroller: ScrollContainer
var board

func _ready() -> void:
	custom_minimum_size.y = 34
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if board.large_tiles else CURSOR_ARROW
	tooltip_text = "Click the overview to jump to that part of the track." if board.large_tiles else "Full track overview."
	scroller.get_h_scroll_bar().value_changed.connect(func(_value): queue_redraw())
	resized.connect(queue_redraw)

func _draw() -> void:
	var cell := (size.x - MARGIN * 2) / BOARD.COLUMNS
	draw_rect(Rect2(0, 0, size.x, size.y), Color("132931"))
	for y in range(BOARD.LANES):
		draw_rect(Rect2(MARGIN, 4 + y * 7, BOARD.COLUMNS * cell, 6), Color("395652"))
	for key in game_state.terrain:
		var tile := String(key).split(",")
		var tint: Color = BOARD.TERRAIN_COLORS[game_state.terrain[key]]
		draw_rect(Rect2(MARGIN + int(tile[0]) * cell, 4 + int(tile[1]) * 7, maxf(2, cell - 1), 6), tint.darkened(0.2))
	for i in range(game_state.players.size()):
		var player: Dictionary = game_state.players[i]
		if player.x < 0: continue
		draw_circle(Vector2(MARGIN + (player.x + 0.5) * cell, 7 + player.y * 7), 3.5, player_colors[i], true, -1, true)
	if board.large_tiles:
		var position := clampf((scroller.scroll_horizontal - BOARD.TRACK_ORIGIN.x) / board.tile_size(), 0, BOARD.COLUMNS)
		var end := clampf((scroller.scroll_horizontal + scroller.size.x - BOARD.TRACK_ORIGIN.x) / board.tile_size(), 0, BOARD.COLUMNS)
		draw_rect(Rect2(MARGIN + position * cell, 1, (end - position) * cell, size.y - 2), Color(1, 0.82, 0.49, 0.85), false, 1.5)

func pan_to_column(column: int) -> void:
	if board.large_tiles:
		var tile: Rect2 = board.tile_rect(Vector2i(column, 0))
		scroller.scroll_horizontal = roundi(tile.get_center().x - scroller.size.x / 2)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var column := clampi(floori((event.position.x - MARGIN) * BOARD.COLUMNS / (size.x - MARGIN * 2)), 0, BOARD.COLUMNS - 1)
		pan_to_column(column)
		accept_event()
