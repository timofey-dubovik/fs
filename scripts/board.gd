extends Control

signal tile_clicked(x: int, y: int)
signal terrain_dropped(card: String, x: int, y: int)
signal move_clicked(option: Dictionary)

const ENCOUNTERS = preload("res://scripts/encounters.gd")
const CARVED_ART = preload("res://scripts/carved_board_art.gd")
const TERRAIN_COLORS := {
	"stone": Color("bac9dc"), "pit": Color("f2aa82"), "frozen_pit": Color("8bcadf"), "marsh": Color("8adbbb"),
	"swamp": Color("c0cf78"), "ice": Color("a4e8ff"), "cracked_ice": Color("75b3cf"),
	"quicksand": Color("ecc265"), "meadow": Color("b9ef70"), "bridge": Color("e8b479"), "forest": Color("6dd990"),
	"wasteland": Color("92989a"), "cursed ground":Color("b48ae9"), "graveyard":Color("9aa7b5"), "snow":Color("d6f3ff"),
}
const REPLACEMENT_EXCEPTIONS := ["stone", "pit", "quicksand", "cracked_ice"]
const TILE_SPELLS := ["telekinesis", "nuke", "wormhole"]
const TRACK_ORIGIN := Vector2(4, 4)
const COLUMNS := 50
const LANES := 4
const LARGE_TILE_PITCH := 54.0
const PLAYER_NAMES := ["Fred", "Ivan", "Ahmed", "Lucia"]
const PLAYER_ICONS := ["♛", "ϟ", "◆", "✿"]

var game_state: Dictionary = {}
var carved_style := false:
	set(value):
		if value == carved_style: return
		carved_style = value
		queue_redraw()
		if is_instance_valid(overlay): overlay.queue_redraw()
var large_tiles := true
var visible_area: Control
var terrain_descriptions: Dictionary
var move_options: Dictionary
var reachable_tiles: Dictionary
var hide_move_highlights := false
var push_range: Array[Vector2i] = []
var spell_tiles: Dictionary
var tile_spell := ""
var placing := false
var accepts_terrain := false
var selected_terrain := ""
var hover_tile := Vector2i(-1, -1)
var drag_target := Vector2i(-1, -1)
var drag_terrain := ""
var spell_target := -1
var spell_board_tile := Vector2i(-1, -1)
var spell_actor := -1
var spell_drag := ""
var active_player := -1
var pan_pressed := false
var pan_dragging := false
var pan_start := Vector2.ZERO
var pan_scroll_start := 0
var pan_click_tile := Vector2i(-1, -1)
const MOVE_DURATION := 0.23
const FOREST_FADE_DURATION := 0.28
const FOREST_TOKEN_OPACITY := 0.52
const TERRAIN_FLASH_DURATION := 0.32
const COMBAT_NOTICE_DURATION := 2.5
var overlay: Control
var terrain_snapshot := {}
var terrain_flashes: Dictionary
var positions: Array[Vector2i] = []
var rendered_centers: Dictionary
var move_origins: Dictionary
var move_started: Dictionary
var forest_fades: Dictionary
var elapsed := 0.0
var terrain_flash_started := 0.0
var combat_notice := {}
var combat_notice_started := 0.0
var colors := [Color("ff6b76"), Color("69b8ff"), Color("70dfa6"), Color("ffc66d")]

func _ready() -> void:
	if large_tiles:
		if is_instance_valid(visible_area): visible_area.resized.connect(resize_track)
		resize_track()
	else:
		custom_minimum_size = Vector2(600, 130)
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(draw_overlay)
	resized.connect(overlay.queue_redraw)
	mouse_exited.connect(func(): set_hover_tile(Vector2i(-1, -1)))

func resize_track() -> void:
	if not large_tiles: return
	var pitch := LARGE_TILE_PITCH
	if is_instance_valid(visible_area) and visible_area.size.y > 10:
		pitch = maxf(1.0, floorf((visible_area.size.y - TRACK_ORIGIN.y - 4) / LANES))
	# The viewport determines row height. A vertical minimum here feeds the old
	# pitch back into the ScrollContainer and prevents it from shrinking.
	custom_minimum_size = Vector2(TRACK_ORIGIN.x + COLUMNS * pitch + 4, 0)
	queue_redraw()
	if is_instance_valid(overlay): overlay.queue_redraw()

func _process(delta: float) -> void:
	elapsed += delta
	if active_player >= 0 or not move_started.is_empty() or not forest_fades.is_empty() or not terrain_flashes.is_empty() or not combat_notice.is_empty():
		overlay.queue_redraw()

func show_combat_notice(notice: Dictionary) -> void:
	combat_notice = notice
	combat_notice_started = elapsed
	overlay.queue_redraw()

func update_state(next_state: Dictionary, next_active_player: int) -> void:
	var monsters_changed: bool = game_state.get("monsters", {}) != next_state.get("monsters", {})
	var board_changed: bool = (
		game_state.get("boss") != next_state.get("boss")
		or game_state.get("portals") != next_state.get("portals")
		or game_state.get("fog_origin") != next_state.get("fog_origin")
		or game_state.get("terrain_anchors") != next_state.get("terrain_anchors")
		or game_state.get("frozen_pits") != next_state.get("frozen_pits")
	)
	game_state = next_state
	active_player = next_active_player
	for p in range(game_state.players.size()):
		var player: Dictionary = game_state.players[p]
		var destination := Vector2i(player.x, player.y)
		if p >= positions.size():
			positions.append(destination)
			continue
		var previous := positions[p]
		var previous_opacity := token_opacity(previous, terrain_snapshot)
		var next_opacity := token_opacity(destination, game_state.terrain)
		if previous_opacity != next_opacity:
			var opacity := fade_opacity(p, previous_opacity) if previous.x >= 0 else 0.0
			forest_fades[p] = Vector3(opacity, next_opacity, elapsed)
		if previous == destination: continue
		if previous.x >= 0 and destination.x >= 0 and not is_fogged(game_state, previous):
			move_origins[p] = rendered_centers.get(p, tile_rect(previous).get_center())
			move_started[p] = elapsed
		else:
			move_origins.erase(p)
			move_started.erase(p)
			if destination.x < 0:
				# Keep fading at the last public position while the server hides the destination.
				rendered_centers[p] = rendered_centers.get(p, tile_rect(previous).get_center())
			else:
				rendered_centers.erase(p)
		positions[p] = destination
	if terrain_snapshot != game_state.terrain:
		terrain_flashes.clear()
		for key in game_state.terrain:
			if terrain_snapshot.get(key) != game_state.terrain[key]:
				var coordinates := String(key).split(",")
				var tile: String = game_state.terrain[key]
				if tile == "pit" and game_state.get("frozen_pits", {}).has(key): tile = "frozen_pit"
				terrain_flashes[Vector2i(int(coordinates[0]), int(coordinates[1]))] = tile
		terrain_flash_started = elapsed
		terrain_snapshot = game_state.terrain.duplicate()
		queue_redraw()
	elif monsters_changed or board_changed:
		queue_redraw()
	var pointer := get_global_mouse_position()
	if not is_instance_valid(visible_area) or visible_area.get_global_rect().has_point(pointer):
		set_hover_tile(tile_at(get_local_mouse_position()))
	overlay.queue_redraw()

func _draw() -> void:
	var cell := tile_size()
	var monsters: Dictionary = game_state.get("monsters", {})
	var terrain: Dictionary = game_state.get("terrain", {})
	var anchors: Dictionary = game_state.get("terrain_anchors", {})
	var frozen_pits: Dictionary = game_state.get("frozen_pits", {})
	var track := Rect2(TRACK_ORIGIN - Vector2(3, 3), Vector2(cell * COLUMNS + 5, cell * LANES + 5))
	if carved_style:
		CARVED_ART.draw_frame(self, track)
	else:
		draw_rect(track, Color("122a2c"))
		draw_rect(track, Color("739b7c"), false)
	var visible_finish_lanes: Array[int] = []
	for y in range(LANES):
		for x in range(COLUMNS):
			var position := Vector2i(x, y)
			var rect := tile_rect(position)
			var tile_key := "%d,%d" % [x, y]
			if is_fogged(game_state, position):
				draw_rect(rect, Color("111e2c"))
				continue
			var tile: String = terrain.get(tile_key, "")
			if tile == "pit" and frozen_pits.has(tile_key): tile = "frozen_pit"
			var has_boss: bool = x == COLUMNS - 2 and game_state.get("boss", {}).get("hp", 0) > 0
			var monster: String = "boss" if has_boss else monsters.get(tile_key, "")
			if carved_style:
				var artwork := "finish" if x == COLUMNS - 1 else tile
				if artwork == "finish": visible_finish_lanes.append(y)
				CARVED_ART.draw_tile(self, rect, artwork, position, anchors.get(tile_key, position), x == 0, has_boss)
			else:
				draw_original_tile(rect, tile, position, has_boss)
			if not monster.is_empty(): draw_monster_glyph(rect, monster)
			if has_boss: draw_rect(rect.grow(-2.0), Color("ff9e76"), false, 2.0)
			if game_state.get("portals", {}).has(tile_key):
				var center := rect.get_center()
				var radius := rect.size.x * 0.32
				draw_arc(center, radius, 0, TAU, 24, Color("edb6ff"), 2.5, true)
				draw_arc(center, radius * 0.65, 0, TAU, 18, Color("a76dff"), 2.0, true)
	if not visible_finish_lanes.is_empty():
		# Snow fog exposes one contiguous span of lanes in any column.
		var first := visible_finish_lanes[0]
		var rect := tile_rect(Vector2i(COLUMNS - 1, first))
		rect.size.y *= visible_finish_lanes.size()
		CARVED_ART.draw_finish(self, rect, first, visible_finish_lanes.size(), LANES)

func draw_original_tile(rect: Rect2, tile: String, cell: Vector2i, has_boss: bool) -> void:
	var color := Color("31534e") if (cell.x + cell.y) % 2 == 0 else Color("385e56")
	if cell.y % 2 == 1: color = color.lerp(Color("26424f"), 0.42)
	if cell.x == 0: color = Color("316b64")
	if cell.x == COLUMNS - 1: color = Color("8d693e")
	if not tile.is_empty(): color = TERRAIN_COLORS[tile].darkened(0.62)
	if has_boss: color = color.lerp(Color("61293b"), 0.65)
	draw_rect(rect, color)
	if cell.x == COLUMNS - 1:
		draw_finish_tile(rect)
	elif tile.is_empty() and (cell.x + 1) % 5 == 0:
		draw_circle(rect.get_center(), 1.8, Color("86ad99"), true, -1, true)
	if not tile.is_empty():
		var edge: Color = TERRAIN_COLORS[tile].lerp(color, 0.68)
		draw_rect(rect.grow(-1.5), edge, false, 1.0)
		draw_terrain(self, tile, rect.get_center(), rect.size.x * 0.37)

func draw_monster_glyph(rect: Rect2, monster: String) -> void:
	var glyph: String = ENCOUNTERS.MONSTER_GLYPHS[monster]
	var radius := maxf(3.0, rect.size.x * 0.20)
	var center := rect.end - Vector2.ONE * (radius + 3.0)
	var font := ThemeDB.fallback_font
	var font_size := maxi(9, roundi(radius * 1.37))
	var width := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := center.y + (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_circle(center, radius, Color("281c2b"), true, -1, true)
	draw_circle(center, radius, Color("ffb077"), false, 1.5, true)
	if glyph.is_empty(): ENCOUNTERS.draw_goblin_glyph(self, center, radius * 0.76)
	else: draw_string(font, Vector2(center.x - width * 0.5, baseline), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("ffd2a8"))

func draw_overlay() -> void:
	for cell_key in game_state.get("placed_this_turn", {}):
		var coordinates := String(cell_key).split(",")
		var cell_pos := Vector2i(int(coordinates[0]), int(coordinates[1]))
		var owner: int = game_state.placed_this_turn[cell_key]
		var tint: Color = colors[owner]
		tint.a = 0.24
		overlay.draw_rect(tile_rect(cell_pos), tint)
		overlay.draw_rect(tile_rect(cell_pos), colors[owner], false, 3.0)
	var flash_progress := (elapsed - terrain_flash_started) / TERRAIN_FLASH_DURATION
	if flash_progress >= 1.0:
		terrain_flashes.clear()
	else:
		for cell_pos in terrain_flashes:
			var flash: Color = TERRAIN_COLORS[terrain_flashes[cell_pos]]
			var pop := 1.0 - flash_progress
			var rect := tile_rect(cell_pos).grow(-3.0 * pop)
			flash.a = pop * 0.34
			overlay.draw_rect(rect, flash)
			flash.a = pop * 0.95
			overlay.draw_rect(rect, flash, false, 2.0 + pop * 2.0)
	if drag_target.x >= 0:
		var footprint := tile_rect(drag_target)
		for cell_pos in placement_cells(drag_terrain, drag_target):
			var target_rect := tile_rect(cell_pos)
			if carved_style:
				CARVED_ART.draw_tile(overlay, target_rect, drag_terrain, cell_pos, drag_target, false, false)
				footprint = footprint.merge(target_rect)
			else:
				overlay.draw_rect(target_rect, Color(1.0, 0.79, 0.40, 0.22))
				overlay.draw_rect(target_rect, Color("ffcf74"), false, 2.0)
		if carved_style:
			overlay.draw_rect(footprint, Color(1.0, 0.79, 0.40, 0.10))
			overlay.draw_rect(footprint, Color("ffcf74"), false, 2.0)
	elif placing and not selected_terrain.is_empty() and hover_tile.x >= 0:
		var cells := placement_cells(selected_terrain, hover_tile)
		var tint := Color("ffcf74") if terrain_fits(game_state, selected_terrain, cells, [], true) else Color("ff858f")
		for cell_pos in cells:
			if not is_track_tile(cell_pos.x, cell_pos.y): continue
			var rect := tile_rect(cell_pos).grow(-2)
			overlay.draw_rect(rect, Color(tint, 0.22))
			overlay.draw_rect(rect, tint, false, 2.0)
	if not hide_move_highlights:
		for tile in reachable_tiles:
			var rect := tile_rect(tile).grow(-1)
			overlay.draw_rect(rect, Color(0.36, 0.93, 0.72, 0.10 if carved_style else 0.28))
			overlay.draw_rect(rect, Color(0.50, 1.0, 0.81, 0.40 if carved_style else 0.65), false, 1.0)
	if spell_board_tile.x >= 0 and spell_drag not in TILE_SPELLS:
		var board_rect := Rect2(TRACK_ORIGIN, Vector2(tile_size() * COLUMNS, tile_size() * LANES))
		if is_instance_valid(visible_area):
			var visible_rect := visible_area.get_global_rect()
			var local_top_left := get_global_transform().affine_inverse() * visible_rect.position
			board_rect = board_rect.intersection(Rect2(local_top_left, visible_rect.size))
		board_rect = board_rect.grow(-2)
		overlay.draw_rect(board_rect, Color(0.82, 0.65, 1.0, 0.12))
		overlay.draw_rect(board_rect, Color("e9bdff"), false, 3.0)
	for tile in push_range:
		overlay.draw_rect(tile_rect(tile), Color(0.82, 0.65, 1.0, 0.20))
	for tile in spell_tiles:
		var target_rect := tile_rect(tile).grow(-2)
		if (spell_drag == tile_spell and spell_board_tile == tile) or (spell_drag.is_empty() and hover_tile == tile):
			overlay.draw_rect(target_rect, Color(0.91, 0.74, 1.0, 0.35))
		overlay.draw_rect(target_rect, Color("e9bdff"), false, 3.0)
	if not hide_move_highlights: draw_move_options()
	draw_tokens(tile_size())
	if spell_target >= 0 and spell_board_tile.x < 0:
		var center: Vector2 = rendered_centers.get(spell_target, tile_rect(positions[spell_target]).get_center())
		overlay.draw_arc(center, tile_size() * 0.38, 0, TAU, 32, Color("e9bdff"), 3.0, true)
	if not combat_notice.is_empty(): draw_combat_notice()

func draw_combat_notice() -> void:
	var age := elapsed - combat_notice_started
	if age >= COMBAT_NOTICE_DURATION:
		combat_notice = {}
		return
	var visible_rect := Rect2(Vector2.ZERO, size)
	if is_instance_valid(visible_area):
		visible_rect = visible_rect.intersection(get_global_transform().affine_inverse() * visible_area.get_global_rect())
	if visible_rect.size.x < 1.0: return
	var font := get_theme_default_font()
	var message: String = combat_notice.text
	var font_size := 14
	var width := font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 22.0
	var height := 27.0
	width = minf(width, visible_rect.size.x - 8.0)
	if width <= 22.0: return
	var position := Vector2(visible_rect.get_center().x - width * 0.5, visible_rect.position.y + 4.0)
	var tile: Vector2i = combat_notice.get("tile", Vector2i(-1, -1))
	var pointer_x := -1.0
	if tile.x >= 0:
		var tile_bounds := tile_rect(tile)
		if visible_rect.intersects(tile_bounds):
			position.x = clampf(tile_bounds.get_center().x - width * 0.5, visible_rect.position.x + 4.0, visible_rect.end.x - width - 4.0)
			position.y = maxf(position.y, tile_bounds.position.y - height - 4.0)
			pointer_x = clampf(tile_bounds.get_center().x, position.x + 10.0, position.x + width - 10.0)
	var alpha := clampf((COMBAT_NOTICE_DURATION - age) / 0.35, 0.0, 1.0)
	var ink := Color("c5efd1") if combat_notice.success else Color("ffd0ae")
	ink.a = alpha
	var bubble := StyleBoxFlat.new()
	bubble.bg_color = Color(0.055, 0.09, 0.135, alpha)
	bubble.border_color = Color(ink, alpha * 0.55)
	bubble.set_border_width_all(1)
	bubble.set_corner_radius_all(6)
	overlay.draw_style_box(bubble, Rect2(position, Vector2(width, height)))
	if pointer_x >= 0:
		var tip := Vector2(pointer_x, position.y + height - 1.0)
		var pointer := PackedVector2Array([tip + Vector2(-5, 0), tip + Vector2(0, 5), tip + Vector2(5, 0)])
		overlay.draw_colored_polygon(pointer, bubble.bg_color)
		overlay.draw_polyline(pointer, bubble.border_color, 1.0, true)
	var baseline := (height - font.get_height(font_size)) * 0.5 + font.get_ascent(font_size)
	overlay.draw_string(font, position + Vector2(11.0, baseline), message, HORIZONTAL_ALIGNMENT_LEFT, width - 22.0, font_size, ink)

func draw_move_options() -> void:
	for tile in move_options:
		var option: Dictionary = move_options[tile]
		var rect := tile_rect(tile)
		var stops: bool = option.tile == "quicksand"
		var tint := Color("ffc47c") if stops else (Color("fff1cc") if carved_style else Color("87ffdb"))
		if carved_style:
			draw_carved_move_corners(rect, tint, tile == hover_tile)
		else:
			var fill := Color(tint, 0.57 if tile == hover_tile else 0.34)
			overlay.draw_rect(rect.grow(-1), fill)
			overlay.draw_rect(rect.grow(-1), Color("102e2b"), false, 5.0)
			overlay.draw_rect(rect.grow(-1), tint, false, 4.0 if tile == hover_tile else 3.0)
		var font := ThemeDB.fallback_font
		var marker := "!" if stops else ("♞" if option.cost == 0 else ("↗" if option.jump else str(option.cost)))
		if option.forest_stride: marker = "»"
		if option.get("forest_followup", false): marker = "0"
		overlay.draw_rect(Rect2(rect.position + Vector2(4, 4), Vector2(16, 16)), Color("122a2c"))
		overlay.draw_string(font, rect.position + Vector2(7, 17), marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tint)

func draw_carved_move_corners(rect: Rect2, tint: Color, hovered: bool) -> void:
	var inner := rect.grow(-3.0)
	var length := minf(inner.size.x * 0.26, 13.0)
	overlay.draw_rect(inner, Color(tint, 0.19 if hovered else 0.07))
	for direction: Vector2 in [Vector2.ONE, Vector2(-1, 1), Vector2(1, -1), -Vector2.ONE]:
		var corner := inner.get_center() - inner.size * direction * 0.5
		var points := PackedVector2Array([corner + Vector2(direction.x * length, 0), corner, corner + Vector2(0, direction.y * length)])
		overlay.draw_polyline(points, Color("171819"), 5.0, true)
		overlay.draw_polyline(points, tint, 3.5 if hovered else 2.5, true)

func draw_finish_tile(rect: Rect2) -> void:
	var checker := rect.size / 4.0
	for row in range(4):
		for column in range(4):
			if (row + column) % 2 == 0:
				draw_rect(Rect2(rect.position + Vector2(column, row) * checker, checker), Color("edc47f"))

func token_opacity(tile: Vector2i, terrain: Dictionary) -> float:
	if tile.x < 0: return 0.0
	return FOREST_TOKEN_OPACITY if terrain.get("%d,%d" % [tile.x, tile.y], "") == "forest" else 1.0

func fade_opacity(player: int, resting_opacity: float) -> float:
	if not forest_fades.has(player): return resting_opacity
	var fade: Vector3 = forest_fades[player]
	var progress := clampf((elapsed - fade.z) / FOREST_FADE_DURATION, 0.0, 1.0)
	return lerpf(fade.x, fade.y, smoothstep(0.0, 1.0, progress))

func draw_tokens(cell: float) -> void:
	for p in range(positions.size()):
		var tile := positions[p]
		var resting_opacity := token_opacity(tile, terrain_snapshot)
		var opacity := fade_opacity(p, resting_opacity)
		if forest_fades.has(p) and elapsed - forest_fades[p].z >= FOREST_FADE_DURATION:
			forest_fades.erase(p)
			if tile.x < 0: rendered_centers.erase(p)
		if opacity <= 0.0: continue
		var center: Vector2 = rendered_centers[p] if tile.x < 0 else tile_rect(tile).get_center()
		if is_fogged(game_state, tile_at(center)): continue
		var count := positions.count(tile) if tile.x >= 0 else 1
		var radius := cell * (0.20 if count > 1 else 0.31)
		if count > 1:
			var index := positions.slice(0, p).count(tile)
			center += Vector2((index % 2 - 0.5) * cell * 0.46, (floorf(index / 2.0) - 0.5) * cell * 0.46)
		if move_started.has(p):
			var progress := (elapsed - float(move_started[p])) / MOVE_DURATION
			if progress >= 1.0:
				move_started.erase(p)
				move_origins.erase(p)
			else:
				var origin: Vector2 = move_origins[p]
				center = origin.lerp(center, ease(progress, 0.48))
				center.y -= sin(progress * PI) * cell * 0.28
				var trail: Color = colors[p]
				trail.a = 0.35 * (1.0 - progress) * opacity
				overlay.draw_line(origin, center, trail, radius * 0.8, true)
		rendered_centers[p] = center
		if p == active_player:
			var ring: Color = colors[p]
			var pulse := 0.5 + 0.5 * sin(elapsed * 5.0)
			ring.a = (0.40 + 0.40 * pulse) * opacity
			overlay.draw_arc(center, radius + 2.5 + pulse * 1.4, 0.0, TAU, 24, ring, 1.2, true)
		overlay.draw_circle(center + Vector2(0, 2), radius + 1, Color(Color("122329"), opacity), true, -1, true)
		overlay.draw_circle(center, radius, Color(colors[p], opacity), true, -1, true)
		overlay.draw_arc(center, radius - 0.7, PI, TAU, 16, Color(colors[p].lightened(0.52), opacity), 1.0, true)
		draw_player_icon(p, center, 14 if count > 1 else 20, overlay, opacity)

func draw_player_icon(player: int, center: Vector2, font_size: int, canvas: CanvasItem = self, opacity := 1.0) -> void:
	var font := ThemeDB.fallback_font
	var icon: String = PLAYER_ICONS[player]
	var width := font.get_string_size(icon, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := center.y + (font.get_ascent(font_size) - font.get_descent(font_size)) / 2
	canvas.draw_string(font, Vector2(center.x - width / 2, baseline), icon, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(Color("102036"), opacity))

static func draw_terrain(canvas: CanvasItem, tile: String, center: Vector2, radius: float) -> void:
	var accent: Color = TERRAIN_COLORS[tile]
	var shade := accent.darkened(0.48)
	var light := accent.lightened(0.43)
	var stroke := maxf(1.0, radius * 0.075)
	match tile:
		"stone":
			terrain_oval(canvas, center + Vector2(0.05, 0.55) * radius, radius * Vector2(0.98, 0.27), Color("17252e"))
			terrain_polygon(canvas, center, radius, [Vector2(-0.94, 0.48), Vector2(-0.58, -0.47), Vector2(0.02, -0.81), Vector2(0.58, -0.53), Vector2(0.76, 0.46), Vector2(0.08, 0.66)], accent)
			terrain_polygon(canvas, center, radius, [Vector2(-0.58, -0.47), Vector2(0.02, -0.81), Vector2(0.58, -0.53), Vector2(-0.13, -0.25)], light)
			terrain_polygon(canvas, center, radius, [Vector2(-0.13, -0.25), Vector2(0.58, -0.53), Vector2(0.76, 0.46), Vector2(0.08, 0.66)], shade)
			terrain_polygon(canvas, center, radius, [Vector2(0.58, 0.54), Vector2(0.82, 0.22), Vector2(1, 0.62), Vector2(0.77, 0.75)], accent.lightened(0.15))
		"pit", "frozen_pit":
			terrain_oval(canvas, center, radius * Vector2(1.0, 0.80), shade)
			terrain_oval(canvas, center - Vector2(0, 0.08) * radius, radius * Vector2(0.88, 0.64), accent)
			terrain_oval(canvas, center - Vector2(0, 0.07) * radius, radius * Vector2(0.68, 0.49), Color("22151c"))
			terrain_line(canvas, center, radius, [Vector2(-0.75, 0.21), Vector2(-0.49, 0.46), Vector2(0.03, 0.57), Vector2(0.56, 0.37)], light, stroke)
		"marsh", "swamp":
			var deep := tile == "swamp"
			var water := Color("31594d") if deep else Color("3c6862")
			terrain_oval(canvas, center + Vector2(0.03, 0.34) * radius, radius * Vector2(1.03, 0.50), water)
			for ripple in [Vector2(-0.44, 0.42), Vector2(0.39, 0.63), Vector2(0.32, 0.13)]:
				terrain_line(canvas, center + ripple * radius, radius, [Vector2(-0.24, 0), Vector2(0.24, 0)], accent.lightened(0.15), stroke)
			for x in [-0.61, -0.29, 0.50]:
				var base := Vector2(x, 0.37)
				var tip := Vector2(x * 1.26, -0.63 + absf(x) * 0.45)
				terrain_line(canvas, center, radius, [base, tip], light, stroke)
				terrain_line(canvas, center, radius, [base - Vector2(0, 0.13), base + Vector2(0.22, -0.37)], accent, stroke)
				if not deep: terrain_oval(canvas, center + tip * radius, radius * Vector2(0.08, 0.18), Color("c8a374"))
			if deep:
				terrain_polygon(canvas, center, radius, [Vector2(0.0, -0.1), Vector2(0.50, -0.23), Vector2(0.74, -0.04), Vector2(0.41, 0.06), Vector2(0.63, 0.22), Vector2(0.20, 0.27)], light)
		"ice", "cracked_ice":
			var rim := [Vector2(-0.92, -0.28), Vector2(-0.28, -0.82), Vector2(0.61, -0.65), Vector2(0.98, 0.14), Vector2(0.46, 0.74), Vector2(-0.47, 0.66)]
			terrain_polygon(canvas, center + Vector2(0, 0.11) * radius, radius, rim, shade)
			terrain_polygon(canvas, center, radius, rim, accent)
			terrain_polygon(canvas, center, radius, [rim[0], rim[1], rim[2], Vector2(0.27, -0.10), Vector2(-0.42, 0.23)], light)
			terrain_line(canvas, center, radius, [Vector2(-0.53, -0.25), Vector2(-0.15, -0.48)], Color("ecfcff"), stroke)
			if tile == "cracked_ice":
				var crack := Color("234c66")
				terrain_line(canvas, center, radius, [rim[1], Vector2(-0.10, -0.21), Vector2(0.29, -0.13), Vector2(0.06, 0.20), rim[4]], crack, stroke * 1.5)
				terrain_line(canvas, center, radius, [Vector2(0.06, 0.20), Vector2(-0.36, 0.44), rim[5]], crack, stroke)
		"bridge":
			terrain_oval(canvas, center, radius * Vector2(1.06, 0.73), Color("2e2229"))
			for plank in range(6):
				var rect := Rect2(center + Vector2(-0.99 + plank * 0.33, -0.45) * radius, Vector2(0.29, 0.9) * radius)
				canvas.draw_rect(rect, accent if plank % 2 == 0 else accent.darkened(0.18))
				if radius >= 12.0:
					for rail in [-0.28, 0.28]:
						canvas.draw_circle(rect.get_center() + Vector2(0, rail) * radius, radius * 0.045, shade, true, -1, true)
			for rail in [-0.51, 0.51]:
				terrain_line(canvas, center, radius, [Vector2(-1.04, rail), Vector2(1.02, rail)], light, stroke * 1.8)
		"forest":
			terrain_oval(canvas, center + Vector2(0, 0.57) * radius, radius * Vector2(1.04, 0.28), Color("16382e"))
			for tree in [Vector2(-0.58, 0.45), Vector2(0.56, 0.5), Vector2(0.02, 0.66)]:
				var base: Vector2 = center + tree * radius
				var tall: bool = tree.y > 0.6
				var scale := radius * (0.78 if tall else 0.57)
				terrain_line(canvas, base, scale, [Vector2(0, 0.14), Vector2(0, -0.8)], Color("ae825b"), stroke * 1.35)
				for level in range(2):
					var y := -0.13 - level * 0.40
					var polygon := [Vector2(-0.65 + level * 0.12, y), Vector2(0, y - 1.07), Vector2(0.65 - level * 0.12, y)]
					terrain_polygon(canvas, base, scale, polygon, accent.darkened(0.16) if tall else shade.lightened(0.12))
					terrain_polygon(canvas, base, scale, [polygon[0], polygon[1], Vector2(0, y)], light if tall else accent)
		"quicksand":
			for band in range(4):
				var size := 1.02 - band * 0.22
				var tint := shade.lerp(light, 0.68 - band * 0.17)
				terrain_oval(canvas, center + Vector2(-0.05 * band, 0.20 - 0.10 * band) * radius, radius * Vector2(size, size * 0.54), tint)
			terrain_line(canvas, center, radius, [Vector2(-0.70, 0.42), Vector2(-0.38, 0.54), Vector2(0.09, 0.54), Vector2(0.57, 0.37)], light, stroke)
			terrain_line(canvas, center, radius, [Vector2(-0.28, -0.15), Vector2(-0.04, -0.18), Vector2(0.13, -0.07)], accent, stroke)
		"cursed ground":
			var rift := [Vector2(-0.76, -0.78), Vector2(-0.09, -0.38), Vector2(-0.27, -0.02), Vector2(0.47, 0.24), Vector2(0.64, 0.82)]
			terrain_line(canvas, center, radius, rift, Color("221833"), stroke * 3.5)
			terrain_line(canvas, center, radius, rift, accent, stroke * 1.75)
			terrain_line(canvas, center, radius, [Vector2(0.72, -0.72), Vector2(0.30, -0.31), rift[2], Vector2(-0.55, 0.43), Vector2(-0.89, 0.53)], accent, stroke)
			canvas.draw_circle(center + Vector2(-0.29, -0.03) * radius, radius * 0.12, light, true, -1, true)
		"graveyard":
			terrain_oval(canvas, center + Vector2(0, 0.60) * radius, radius * Vector2(1.02, 0.23), Color("282631"))
			for grave in [Vector2(-0.64, 0.37), Vector2(0.62, 0.54), Vector2(-0.08, 0.63)]:
				var origin: Vector2 = center + grave * radius
				var size := radius * (1.0 if grave.y > 0.6 else 0.65)
				var slab := [Vector2(-0.34, 0), Vector2(-0.34, -0.75), Vector2(-0.14, -0.98), Vector2(0.17, -0.98), Vector2(0.35, -0.70), Vector2(0.35, 0)]
				terrain_polygon(canvas, origin + Vector2(0.11, 0.04) * radius, size, slab, shade)
				terrain_polygon(canvas, origin, size, slab, accent)
				terrain_line(canvas, origin, size, [Vector2(0, -0.75), Vector2(0, -0.33)], light, stroke)
				terrain_line(canvas, origin, size, [Vector2(-0.15, -0.59), Vector2(0.15, -0.59)], light, stroke)
		"snow":
			terrain_oval(canvas, center + Vector2(0, 0.42) * radius, radius * Vector2(1.02, 0.40), Color("52758a"))
			for ray in range(6):
				var axis := Vector2.UP.rotated(ray * TAU / 6.0)
				var side := axis.orthogonal()
				terrain_line(canvas, center, radius, [Vector2.ZERO, axis * 0.95], light, stroke * 1.3)
				terrain_line(canvas, center, radius, [axis * 0.75 + side * 0.22, axis * 0.49, axis * 0.75 - side * 0.22], light, stroke)
		"wasteland":
			terrain_oval(canvas, center, radius * Vector2(0.99, 0.70), shade)
			terrain_line(canvas, center, radius, [Vector2(-0.91, -0.19), Vector2(-0.33, -0.07), Vector2(-0.12, 0.24), Vector2(0.32, 0.09), Vector2(0.87, 0.41)], light, stroke)
			terrain_line(canvas, center, radius, [Vector2(0.22, -0.65), Vector2(0.07, -0.43), Vector2(-0.33, -0.07)], accent, stroke)
			terrain_line(canvas, center, radius, [Vector2(-0.12, 0.24), Vector2(-0.38, 0.71)], accent, stroke)
		"meadow":
			terrain_oval(canvas, center + Vector2(0, 0.54) * radius, radius * Vector2(1.02, 0.34), shade)
			for flower in [Vector2(-0.57, -0.24), Vector2(0.62, -0.13), Vector2(0, -0.56)]:
				var head: Vector2 = center + flower * radius
				terrain_line(canvas, center, radius, [flower * Vector2(0.8, 0) + Vector2(0, 0.69), flower], accent, stroke)
				for petal in range(5):
					var offset := Vector2.UP.rotated(petal * TAU / 5.0) * radius * 0.15
					canvas.draw_circle(head + offset, radius * 0.10, Color("fff1b0"), true, -1, true)
				canvas.draw_circle(head, radius * 0.10, Color("e4a34d"), true, -1, true)

static func terrain_polygon(canvas: CanvasItem, center: Vector2, radius: float, shape: Array, tint: Color) -> void:
	var points := PackedVector2Array()
	for point in shape: points.append(center + point * radius)
	canvas.draw_colored_polygon(points, tint)

static func terrain_line(canvas: CanvasItem, center: Vector2, radius: float, shape: Array, tint: Color, width: float) -> void:
	var points := PackedVector2Array()
	for point in shape: points.append(center + point * radius)
	canvas.draw_polyline(points, tint, width, true)

static func terrain_oval(canvas: CanvasItem, center: Vector2, size: Vector2, tint: Color) -> void:
	var points := PackedVector2Array()
	for segment in range(20):
		points.append(center + Vector2.RIGHT.rotated(segment * TAU / 20.0) * size)
	canvas.draw_colored_polygon(points, tint)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			pan_pressed = true
			pan_dragging = false
			pan_start = event.global_position
			pan_click_tile = tile_at(event.position)
			pan_scroll_start = visible_area.scroll_horizontal if visible_area is ScrollContainer else 0
		else:
			if not pan_pressed: return
			pan_pressed = false
			if not pan_dragging:
				if move_options.has(pan_click_tile):
					move_clicked.emit(move_options[pan_click_tile])
				elif spell_tiles.has(pan_click_tile) or (placing and pan_click_tile.x >= 0 and pan_click_tile.x < COLUMNS and pan_click_tile.y >= 0 and pan_click_tile.y < LANES):
					tile_clicked.emit(pan_click_tile.x, pan_click_tile.y)
			set_hover_tile(tile_at(get_local_mouse_position()))
		accept_event()
	elif event is InputEventMouseMotion:
		if pan_pressed:
			var delta: Vector2 = event.global_position - pan_start
			if delta.length() >= 6.0: pan_dragging = true
			if pan_dragging and visible_area is ScrollContainer:
				visible_area.scroll_horizontal = pan_scroll_start - int(delta.x)
				set_hover_tile(Vector2i(-1, -1))
				mouse_default_cursor_shape = Control.CURSOR_DRAG
				accept_event()
				return
		set_hover_tile(tile_at(event.position))

func set_hover_tile(tile: Vector2i) -> void:
	var over_track := is_track_tile(tile.x, tile.y)
	hover_tile = tile if over_track else Vector2i(-1, -1)
	var actionable := over_track and (placing or move_options.has(tile) or spell_tiles.has(tile))
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if actionable else Control.CURSOR_ARROW
	overlay.queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		pan_pressed = false
		pan_dragging = false
		if is_instance_valid(overlay): set_hover_tile(Vector2i(-1, -1))

func tile_size() -> float:
	if large_tiles:
		if is_instance_valid(visible_area) and visible_area.size.y > 10:
			return maxf(1.0, floorf((visible_area.size.y - TRACK_ORIGIN.y - 4) / LANES))
		return LARGE_TILE_PITCH
	return maxf(1.0, floorf(minf((size.x - TRACK_ORIGIN.x - 8) / COLUMNS, (size.y - TRACK_ORIGIN.y - 6) / LANES)))

func tile_at(point: Vector2) -> Vector2i:
	return Vector2i(((point - TRACK_ORIGIN) / tile_size()).floor())

func _get_tooltip(at_position: Vector2) -> String:
	var tile := tile_at(at_position)
	if not is_track_tile(tile.x, tile.y): return ""
	if is_fogged(game_state, tile): return "Hidden by snow fog"
	var tile_key := "%d,%d" % [tile.x, tile.y]
	var monster_terrain: String = game_state.get("monsters", {}).get(tile_key, "")
	if tile.x == COLUMNS - 2 and game_state.get("boss", {}).get("hp", 0) > 0: monster_terrain = "boss"
	var monster_note := ""
	if monster_terrain != "":
		var monster: Dictionary = ENCOUNTERS.BY_TERRAIN[monster_terrain]
		var stats: Dictionary = game_state.boss if monster_terrain == "boss" else game_state.get("monster_stats", {}).get(tile_key, {})
		var max_health: int = stats.get("max_hp", ENCOUNTERS.hit_points(monster))
		var health: int = stats.get("hp", max_health) if monster_terrain == "boss" else game_state.get("monster_health", {}).get(tile_key, max_health)
		monster_note = " · %s · Attack %d+ · %d/%d HP · %d DMG" % [monster.name, monster.target, health, max_health, stats.get("damage", 0)]
		if game_state.get("patrolling_monsters", {}).has(tile_key): monster_note += " · Patrolling"
	if move_options.has(tile):
		var option: Dictionary = move_options[tile]
		var detail := " · Ends movement" if option.tile == "quicksand" else (" · Gain 1 point" if option.tile == "meadow" else "")
		var action := "Jump here" if option.jump else "Move here"
		if option.forest_stride: action = "Forest stride · Cross two tiles"
		if option.get("forest_followup", false): action = "Forest stride · Free second tile"
		return "%s · Costs %d point%s%s%s" % [action, option.cost, "" if option.cost == 1 else "s", detail, monster_note]
	var terrain: String = game_state.terrain.get(tile_key, "")
	if spell_tiles.has(tile):
		if tile_spell == "smash": return "Break this stone and end your turn"
		if tile_spell == "wormhole": return "Place a Wormhole entrance"
		if tile_spell == "nuke": return "Turn this tile into Wasteland · Costs 2 points to enter"
		return "Push %s one tile toward the finish" % terrain
	if game_state.get("portals", {}).has(tile_key):
		var link: Variant = game_state.portals[tile_key]
		if link is String:
			var parts: PackedStringArray = link.split(",")
			return "Wormhole · Tile %d, lane %d%s" % [int(parts[0]) + 1, int(parts[1]) + 1, monster_note]
		return "Wormhole · Destination hidden%s" % monster_note
	if tile in push_range: return "In Telekinesis range · No available push"
	if terrain == "" and not monster_note.is_empty(): return monster_note.trim_prefix(" · ")
	if terrain == "cracked_ice": return "Cracked ice. Turns into a pit when the player leaves." + monster_note
	if terrain == "pit" and game_state.get("frozen_pits", {}).has(tile_key):
		return "Frozen pit · Blocks movement. Cross with Jump or a Bridge." + monster_note
	if terrain == "bridge": return "Bridge · Crosses %s%s" % [game_state.get("bridge_base", {}).get(tile_key, "a hazard"), monster_note]
	if terrain != "":
		return "%s · %s%s" % [terrain.capitalize(), terrain_descriptions.get(terrain, ""), monster_note]
	return "Tile %d · Lane %d" % [tile.x + 1, tile.y + 1]

func tile_rect(tile: Vector2i) -> Rect2:
	var cell := tile_size()
	return Rect2(TRACK_ORIGIN + Vector2(tile) * cell, Vector2.ONE * (cell - 1))

static func placement_cells(card: String, anchor: Vector2i) -> Array[Vector2i]:
	if card in ["swamp", "forest", "graveyard"]:
		return [anchor, anchor + Vector2i.RIGHT, anchor + Vector2i.DOWN, anchor + Vector2i(1, 1)]
	return [anchor]

static func is_track_tile(x: int, y: int) -> bool:
	return x >= 0 and x < COLUMNS and y >= 0 and y < LANES

static func is_fogged(state: Dictionary, tile: Vector2i) -> bool:
	if not state.has("fog_origin"): return false
	var origin: Vector2i = state.fog_origin
	var offset := (tile - origin).abs()
	return offset.x + offset.y > 3

static func terrain_fits(state: Dictionary, card: String, cells: Array[Vector2i], vacated: Array[Vector2i] = [], replace := false) -> bool:
	if replace and card == "wasteland":
		# Nuke can overwrite any single board tile. Moving Wasteland still follows the push rules.
		return cells.size() == 1 and is_track_tile(cells[0].x, cells[0].y)
	var changes_terrain := false
	for tile in cells:
		if tile.x <= 0 or tile.x >= COLUMNS - 2 or tile.y < 0 or tile.y >= LANES or is_fogged(state, tile):
			return false
		var ground: String = state.terrain.get("%d,%d" % [tile.x, tile.y], "")
		if ground != card: changes_terrain = true
		if card == "bridge":
			if ground not in ["pit", "quicksand"]: return false
		elif ground != "" and tile not in vacated:
			if not replace or ground in REPLACEMENT_EXCEPTIONS: return false
	return (not replace or changes_terrain) and not terrain_occupied(state, cells)

static func terrain_occupied(state: Dictionary, cells: Array[Vector2i]) -> bool:
	for player in state.players:
		if Vector2i(player.x, player.y) in cells: return true
	return false

static func push_source(state: Dictionary, tile: Vector2i) -> Array[Vector2i]:
	var tile_key := "%d,%d" % [tile.x, tile.y]
	var card: String = state.terrain.get(tile_key, "")
	if card in ["", "bridge", "cracked_ice"]: return []
	var curses: Dictionary = state.get("curses", {})
	if card == "cursed ground" and curses.has(tile_key):
		var patch: int = curses[tile_key]
		var cells: Array[Vector2i] = []
		for cell_key: String in curses:
			if curses[cell_key] != patch: continue
			var parts := cell_key.split(",")
			cells.append(Vector2i(int(parts[0]), int(parts[1])))
		return cells
	var anchors: Dictionary = state.get("terrain_anchors", {})
	if not anchors.has(tile_key): return [tile]
	var anchor: Vector2i = anchors[tile_key]
	var source: Array[Vector2i] = []
	for y in range(anchor.y - 1, anchor.y + 2):
		for x in range(anchor.x - 1, anchor.x + 2):
			if anchors.get("%d,%d" % [x, y]) == anchor:
				source.append(Vector2i(x, y))
	return source

static func push_destination(source: Array[Vector2i]) -> Array[Vector2i]:
	var destination: Array[Vector2i] = []
	for cell in source:
		destination.append(cell + Vector2i.RIGHT)
	return destination

func update_card_target(card: String, canvas_position: Vector2) -> void:
	var tile := tile_at(get_global_transform().affine_inverse() * canvas_position)
	drag_target = Vector2i(-1, -1)
	drag_terrain = card
	if accepts_terrain and (visible_area == null or visible_area.get_global_rect().has_point(canvas_position)):
		if terrain_fits(game_state, card, placement_cells(card, tile), [], true):
			drag_target = tile
	overlay.queue_redraw()

func drop_card(card: String, canvas_position: Vector2) -> void:
	update_card_target(card, canvas_position)
	var tile := drag_target
	clear_card_target()
	if tile.x >= 0:
		terrain_dropped.emit(card, tile.x, tile.y)

func clear_card_target() -> void:
	drag_target = Vector2i(-1, -1)
	overlay.queue_redraw()

func update_spell_target(card: String, canvas_position: Vector2) -> void:
	spell_drag = card
	spell_target = -1
	spell_board_tile = Vector2i(-1, -1)
	if visible_area != null and not visible_area.get_global_rect().has_point(canvas_position):
		overlay.queue_redraw()
		return
	var point: Vector2 = get_global_transform().affine_inverse() * canvas_position
	var tile := tile_at(point)
	if card in TILE_SPELLS:
		if spell_tiles.has(tile):
			spell_target = spell_actor
			spell_board_tile = tile
		overlay.queue_redraw()
		return
	if card != "slow" and tile.x >= 0 and tile.x < COLUMNS and tile.y >= 0 and tile.y < LANES:
		spell_target = spell_actor
		spell_board_tile = tile
		overlay.queue_redraw()
		return
	var closest := tile_size() * 0.35
	for p in range(positions.size()):
		if positions[p].x < 0: continue
		if (card == "slow" and p == spell_actor) or (card != "slow" and p != spell_actor): continue
		var center: Vector2 = rendered_centers.get(p, tile_rect(positions[p]).get_center())
		var distance := point.distance_to(center)
		if distance < closest:
			closest = distance
			spell_target = p
	overlay.queue_redraw()

func clear_spell_target() -> void:
	spell_target = -1
	spell_board_tile = Vector2i(-1, -1)
	spell_drag = ""
	overlay.queue_redraw()
