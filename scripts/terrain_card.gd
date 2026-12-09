extends PanelContainer

signal drag_updated(card: String, canvas_position: Vector2)
signal drag_released(card: String, canvas_position: Vector2)
signal drag_cancelled
signal card_clicked(card: String)

const BOARD = preload("res://scripts/board.gd")
const CARVED_ART = preload("res://scripts/carved_board_art.gd")

var terrain := ""
var is_spell := false
var drag_as_card := false
var measure_tile: Callable
var preview_board: Control
var lifted_card: Control
var press_position: Vector2
var card_moved := false

func _gui_input(event: InputEvent) -> void:
	if not terrain.is_empty() and not is_instance_valid(lifted_card) and event.is_action_pressed("ui_accept") and not event.is_echo():
		accept_event()
		card_clicked.emit(terrain)
		return
	if terrain.is_empty() or is_instance_valid(lifted_card) or not event is InputEventMouseButton:
		return
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	lifted_card = Control.new()
	if drag_as_card:
		lifted_card.size = size
	else:
		var cell := float(measure_tile.call())
		var footprint := Vector2i.ONE
		if not is_spell:
			for offset in BOARD.placement_cells(terrain, Vector2i.ZERO):
				footprint = footprint.max(offset + Vector2i.ONE)
		lifted_card.size = Vector2(footprint) * cell - Vector2.ONE
	lifted_card.top_level = true
	lifted_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lifted_card.z_index = 80 if drag_as_card else 20
	lifted_card.draw.connect(draw_obstacle_preview)
	add_child(lifted_card)
	self_modulate.a = 0.48
	press_position = get_global_transform() * event.position
	card_moved = false
	move_lifted_card(press_position)
	accept_event()

func draw_obstacle_preview() -> void:
	var preview_rect := Rect2(Vector2.ZERO, lifted_card.size)
	var accent: Color = Color("d5b8ff") if is_spell else BOARD.TERRAIN_COLORS[terrain]
	if drag_as_card:
		lifted_card.draw_style_box(get_theme_stylebox("panel"), preview_rect)
		BOARD.draw_terrain(lifted_card, terrain, Vector2(15, preview_rect.get_center().y), 8.0)
		lifted_card.draw_string(get_theme_default_font(), Vector2(29, preview_rect.get_center().y + 4), terrain.capitalize(), HORIZONTAL_ALIGNMENT_LEFT, preview_rect.size.x - 32, 11, Color.WHITE)
		return
	if is_spell:
		lifted_card.draw_rect(preview_rect, accent.darkened(0.75))
		lifted_card.draw_rect(preview_rect, accent, false, 2.0)
		var icon: String = {"haste":"»", "jump":"↑", "agility":"↗", "slow":"↓", "dual wielding":"⚄", "telekinesis":"⇢", "nuke":"✹", "horse":"♞", "wormhole":"◎"}[terrain]
		lifted_card.draw_string(ThemeDB.fallback_font, Vector2(8, preview_rect.size.y * 0.7), icon, HORIZONTAL_ALIGNMENT_LEFT, -1, int(preview_rect.size.y * 0.65), accent)
		return
	var cell := float(measure_tile.call())
	var carved: bool = is_instance_valid(preview_board) and preview_board.carved_style
	for offset in BOARD.placement_cells(terrain, Vector2i.ZERO):
		if carved:
			var rect := Rect2(Vector2(offset) * cell, Vector2.ONE * cell).intersection(preview_rect)
			CARVED_ART.draw_tile(lifted_card, rect, terrain, offset, Vector2i.ZERO, false, false)
		else:
			var rect := Rect2(Vector2(offset) * cell, Vector2.ONE * (cell - 1.0))
			draw_preview_tile(rect, accent)

func draw_preview_tile(rect: Rect2, accent: Color) -> void:
	lifted_card.draw_rect(rect, accent.darkened(0.7))
	lifted_card.draw_rect(rect, accent, false, 1.0)
	BOARD.draw_terrain(lifted_card, terrain, rect.get_center(), rect.size.x * 0.34)

func _input(event: InputEvent) -> void:
	if not is_instance_valid(lifted_card):
		return
	if event is InputEventMouseMotion:
		var canvas_position: Vector2 = get_canvas_transform().affine_inverse() * event.position
		card_moved = card_moved or canvas_position.distance_to(press_position) >= 6
		move_lifted_card(canvas_position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var drop_position: Vector2 = get_canvas_transform().affine_inverse() * event.position
		clear_lifted_card()
		get_viewport().set_input_as_handled()
		if not card_moved and drop_position.distance_to(press_position) < 6:
			drag_cancelled.emit()
			card_clicked.emit(terrain)
		else:
			drag_released.emit(terrain, drop_position)
	elif event.is_action_pressed("ui_cancel"):
		cancel_drag()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and is_instance_valid(lifted_card):
		cancel_drag()

func move_lifted_card(canvas_position: Vector2) -> void:
	var offset := lifted_card.size * 0.5 if drag_as_card else Vector2.ONE * (float(measure_tile.call()) - 1.0) / 2.0
	lifted_card.global_position = canvas_position - offset
	drag_updated.emit(terrain, canvas_position)
	if is_instance_valid(preview_board) and preview_board.carved_style:
		lifted_card.visible = preview_board.drag_target.x < 0

func cancel_drag() -> void:
	clear_lifted_card()
	drag_cancelled.emit()

func clear_lifted_card() -> void:
	lifted_card.hide()
	remove_child(lifted_card)
	lifted_card.queue_free()
	lifted_card = null
	self_modulate.a = 1.0
