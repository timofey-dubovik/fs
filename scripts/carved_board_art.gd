extends RefCounted

const TRACK_ATLAS := "res://media/carved-track-atlas.png"
const TERRAIN_ATLAS := "res://media/carved-terrain-atlas.png"
const FOREST_ART := "res://media/carved-forest.png"
const MARSH_ART := "res://media/carved-marsh.png"
const FINISH_ART := "res://media/carved-finish-portal.png"

# The track atlas is the approved mockup. These regions avoid the original frame
# and pieces so the same artwork can be drawn at any location on the live board.
const SLATE := [
	Rect2(210, 79, 164, 142), Rect2(382, 79, 169, 142),
	Rect2(918, 79, 171, 142), Rect2(1812, 79, 161, 142),
	Rect2(39, 511, 163, 129), Rect2(382, 511, 169, 129),
]
const PAINTED_TILES := {
	"meadow": Rect2(1450, 80, 174, 141),
	"quicksand": Rect2(1633, 80, 169, 141),
	"ice": Rect2(1455, 378, 165, 121),
	"pit": Rect2(1633, 372, 169, 131),
}
const GRAVEYARD := [
	Rect2(1098, 80, 168, 144), Rect2(1268, 80, 173, 144),
	Rect2(1098, 226, 168, 138), Rect2(1268, 226, 173, 138),
]
const EXTRA_TILES := {
	"stone": Vector2i(0, 0), "swamp": Vector2i(2, 0),
	"bridge": Vector2i(0, 1), "cursed ground": Vector2i(1, 1), "snow": Vector2i(2, 1),
	"wasteland": Vector2i(0, 2), "frozen_pit": Vector2i(1, 2),
}
const BLEND_SIZE := 128

static var track_texture: Texture2D
static var terrain_texture: Texture2D
static var forest_texture: Texture2D
static var marsh_texture: Texture2D
static var finish_texture: Texture2D
static var track_pixels: Image
static var terrain_pixels: Image
static var blended_tiles: Dictionary[String, ImageTexture] = {}

static func draw_frame(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, Color("151619"))
	canvas.draw_rect(rect.grow(-0.5), Color("706557"), false, 1.0)
	canvas.draw_rect(rect.grow(-1.5), Color("403b37"), false, 1.0)
	canvas.draw_rect(rect.grow(-2.5), Color("222124"), false, 1.0)

static func draw_tile(canvas: CanvasItem, rect: Rect2, tile: String, cell: Vector2i, anchor: Vector2i, is_start: bool, has_boss: bool) -> void:
	if track_texture == null: track_texture = load(TRACK_ATLAS)
	var tint := Color.WHITE
	if is_start: tint = Color("b9ded1")
	if has_boss: tint = Color("dc9b9c")
	var ground: Rect2 = SLATE[(cell.x * 7 + cell.y * 5) % SLATE.size()]
	canvas.draw_texture_rect_region(track_texture, rect.grow(-0.5), ground, tint)
	var quadrant := (cell - anchor).clamp(Vector2i.ZERO, Vector2i.ONE)
	if tile == "forest":
		if forest_texture == null: forest_texture = load(FOREST_ART)
		var half_size := forest_texture.get_size() * 0.5
		var source := Rect2(Vector2(quadrant) * half_size, half_size)
		canvas.draw_texture_rect_region(forest_texture, rect, source, tint)
		# Keep the 2×2 footprint countable without cutting the canopy into copies.
		if quadrant.x == 1: canvas.draw_line(rect.position, rect.position + Vector2(0, rect.size.y), Color(0.04, 0.08, 0.06, 0.23))
		if quadrant.y == 1: canvas.draw_line(rect.position, rect.position + Vector2(rect.size.x, 0), Color(0.04, 0.08, 0.06, 0.23))
	elif tile == "marsh":
		if marsh_texture == null: marsh_texture = load(MARSH_ART)
		canvas.draw_texture_rect(marsh_texture, rect, false, tint)
	elif tile == "graveyard":
		var source: Rect2 = GRAVEYARD[quadrant.x + quadrant.y * 2]
		canvas.draw_texture_rect_region(track_texture, rect.grow(-0.5), source, tint)
	elif PAINTED_TILES.has(tile) or tile == "cracked_ice":
		var artwork := "ice" if tile == "cracked_ice" else tile
		if not blended_tiles.has(artwork):
			if track_pixels == null: track_pixels = track_texture.get_image()
			blended_tiles[artwork] = blend_atlas_region(track_pixels, PAINTED_TILES[artwork], BLEND_SIZE, artwork == "ice")
		canvas.draw_texture_rect(blended_tiles[artwork], rect, false, tint)
		if tile == "cracked_ice": draw_ice_fracture(canvas, rect)
	elif EXTRA_TILES.has(tile):
		if terrain_texture == null: terrain_texture = load(TERRAIN_ATLAS)
		var pitch := terrain_texture.get_size() / 3.0
		var source := Rect2(Vector2(EXTRA_TILES[tile]) * pitch, pitch).grow(-2.0)
		if tile == "bridge":
			canvas.draw_texture_rect_region(terrain_texture, rect.grow(-1.2), source, tint, true)
		else:
			if not blended_tiles.has(tile):
				if terrain_pixels == null: terrain_pixels = terrain_texture.get_image()
				blended_tiles[tile] = blend_atlas_region(terrain_pixels, source, BLEND_SIZE * 2 if tile == "swamp" else BLEND_SIZE)
			var artwork := blended_tiles[tile]
			if tile == "swamp":
				var half_size := artwork.get_size() * 0.5
				canvas.draw_texture_rect_region(artwork, rect, Rect2(Vector2(quadrant) * half_size, half_size), tint)
			else:
				canvas.draw_texture_rect(artwork, rect, false, tint)
	elif tile.is_empty() and not is_start and (cell.x + 1) % 5 == 0:
		canvas.draw_circle(rect.get_center(), 1.6, Color("a69f90"), true, -1, true)

static func blend_atlas_region(atlas: Image, rect: Rect2, size := BLEND_SIZE, ice_shore := false) -> ImageTexture:
	var art := atlas.get_region(Rect2i(rect))
	art.convert(Image.FORMAT_RGBA8)
	art.resize(size, size, Image.INTERPOLATE_LANCZOS)
	# Fade the painted material, leaving the actual slate seam and hitbox intact.
	for y in range(size):
		for x in range(size):
			var point := Vector2(x, y) * (2.0 / (size - 1)) - Vector2.ONE
			var pixel := art.get_pixel(x, y)
			if ice_shore:
				var angle := point.angle()
				var shore := 0.91 + 0.09 * cos(5.0 * angle + 0.55) + 0.042 * sin(11.0 * angle)
				pixel.a *= 1.0 - smoothstep(shore - 0.13, shore, point.length())
			else:
				var axes := point.abs()
				var edge := maxf(axes.x, axes.y) + 0.22 * pow(minf(axes.x, axes.y), 3.0)
				var ripple := 0.04 * sin(19.0 * point.x + 13.0 * point.y) + 0.026 * sin(35.0 * point.x - 22.0 * point.y)
				pixel.a *= 1.0 - smoothstep(0.70, 0.98, edge + ripple)
			art.set_pixel(x, y, pixel)
	return ImageTexture.create_from_image(art)

static func draw_ice_fracture(canvas: CanvasItem, rect: Rect2) -> void:
	var crack := PackedVector2Array([
		rect.position + rect.size * Vector2(0.25, 0.24),
		rect.position + rect.size * Vector2(0.37, 0.38),
		rect.position + rect.size * Vector2(0.63, 0.47),
		rect.position + rect.size * Vector2(0.51, 0.68),
		rect.position + rect.size * Vector2(0.65, 0.80),
	])
	var branch := PackedVector2Array([crack[3], rect.position + rect.size * Vector2(0.26, 0.60), rect.position + rect.size * Vector2(0.18, 0.68)])
	canvas.draw_polyline(branch, Color("214e62"), maxf(1.0, rect.size.x * 0.025), true)
	canvas.draw_polyline(crack, Color("214e62"), maxf(1.0, rect.size.x * 0.035), true)

static func draw_finish(canvas: CanvasItem, rect: Rect2, start_lane: int, visible_lanes: int, total_lanes: int) -> void:
	if finish_texture == null: finish_texture = load(FINISH_ART)
	var size := finish_texture.get_size()
	var side_margin := size.x * 0.12
	var lane_height := size.y / total_lanes
	var source := Rect2(side_margin, start_lane * lane_height, size.x - side_margin * 2.0, visible_lanes * lane_height)
	canvas.draw_texture_rect_region(finish_texture, rect, source)
