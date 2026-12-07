extends RefCounted

const BOARD = preload("res://scripts/board.gd")
const BOSS_COLUMN := BOARD.COLUMNS - 2
const BLOCKED := ["stone", "pit", "cracked_ice"]
const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

static func key(tile: Vector2i) -> String:
	return "%d,%d" % [tile.x, tile.y]

static func coordinates(tile_key: String) -> Vector2i:
	var parts := tile_key.split(",")
	return Vector2i(int(parts[0]), int(parts[1]))

static func can_see(state: Dictionary, player: Dictionary, tile: Vector2i) -> bool:
	var origin := Vector2i(player.x, player.y)
	if state.get("fog", false) or state.terrain.get(key(origin)) == "snow":
		var offset := (tile - origin).abs()
		return offset.x + offset.y <= 3
	return true

static func boss_blocks(state: Dictionary, start: Vector2i, destination: Vector2i) -> bool:
	return state.get("boss", {}).get("hp", 0) > 0 and destination.x >= BOSS_COLUMN and (start.x < BOSS_COLUMN or destination.x > BOSS_COLUMN)

static func walkable(state: Dictionary, tile: Vector2i) -> bool:
	var tile_key := key(tile)
	return BOARD.is_track_tile(tile.x, tile.y) and (state.get("portals", {}).has(tile_key) or state.terrain.get(tile_key, "") not in BLOCKED)

static func portal_candidates(state: Dictionary, entrance: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for x in range(maxi(1, entrance.x - 3), mini(BOSS_COLUMN, entrance.x + 6)):
		for y in range(BOARD.LANES):
			var tile := Vector2i(x, y)
			if tile == entrance or not walkable(state, tile): continue
			if state.portals.has(key(tile)) or state.portal_exits.has(key(tile)) or tile in state.portal_exits.values(): continue
			tiles.append(tile)
	return tiles

static func can_place_portal(state: Dictionary, entrance: Vector2i) -> bool:
	return entrance.x > 0 and entrance.x < BOSS_COLUMN and walkable(state, entrance) and not state.portals.has(key(entrance))

static func place_portal(state: Dictionary, entrance: Vector2i) -> bool:
	if not can_place_portal(state, entrance): return false
	var tiles := portal_candidates(state, entrance)
	if tiles.is_empty(): return false
	var tile_key := key(entrance)
	var exit: Vector2i = tiles.pick_random()
	for other in state.portal_exits:
		if state.portal_exits[other] != entrance: continue
		var alternatives := portal_candidates(state, coordinates(other))
		alternatives.erase(exit)
		if alternatives.is_empty(): return false
		state.portal_exits[other] = alternatives.pick_random()
		break
	state.portals[tile_key] = true
	state.portal_exits[tile_key] = exit
	return true

static func portal_arrival(state: Dictionary, entrance: Vector2i) -> Vector2i:
	var tile_key := key(entrance)
	if not state.portal_exits.has(tile_key):
		var linked: Variant = state.portals.get(tile_key)
		return coordinates(linked) if linked is String else entrance
	var exit: Vector2i = state.portal_exits[tile_key]
	state.portals[key(exit)] = tile_key
	state.portals[tile_key] = key(exit)
	state.portal_exits.erase(tile_key)
	return exit

static func patrol(state: Dictionary, remove: Callable) -> void:
	var occupied := {}
	for player in state.players:
		if not player.get("conceded", false): occupied[key(Vector2i(player.x, player.y))] = true
	for tile_key in state.monster_homes.keys():
		var current := coordinates(tile_key)
		var home: Vector2i = state.monster_homes[tile_key]
		var candidates: Array[Vector2i] = []
		for tile in ([home] if current != home else neighbors(current)):
			if tile.x <= 0 or tile.x >= BOSS_COLUMN or not walkable(state, tile): continue
			var other := key(tile)
			if occupied.has(other) or state.monsters.has(other) or (tile != home and tile in state.monster_homes.values()): continue
			candidates.append(tile)
		if candidates.is_empty(): continue
		var target := key(candidates.pick_random())
		state.monsters[target] = state.monsters[tile_key]
		state.monster_health[target] = state.monster_health[tile_key]
		state.monster_stats[target] = state.monster_stats[tile_key]
		state.monster_homes[target] = home
		remove.call(tile_key)

static func neighbors(tile: Vector2i) -> Array[Vector2i]:
	return [tile + Vector2i.LEFT, tile + Vector2i.RIGHT, tile + Vector2i.UP, tile + Vector2i.DOWN]

static func curse_growth(state: Dictionary) -> Dictionary:
	var patches := {}
	for tile_key in state.curses:
		var patch: int = state.curses[tile_key]
		if not patches.has(patch): patches[patch] = []
		patches[patch].append(coordinates(tile_key))
	var growth := {}
	for patch: int in patches:
		var first: Vector2i = patches[patch][0]
		var low := first
		var high := first
		for cell: Vector2i in patches[patch]:
			low = low.min(cell)
			high = high.max(cell)
		var candidates: Array[Vector2i] = []
		for cell: Vector2i in patches[patch]:
			for tile in neighbors(cell):
				if tile.x <= 0 or tile.x >= BOSS_COLUMN or not BOARD.is_track_tile(tile.x, tile.y): continue
				var span := high.max(tile) - low.min(tile)
				var tile_key := key(tile)
				if span.x > 2 or span.y > 2 or tile in candidates: continue
				if state.terrain.get(tile_key, "") in BLOCKED + ["cursed ground"] or growth.has(tile_key): continue
				if BOARD.terrain_occupied(state, [tile]): continue
				candidates.append(tile)
		if not candidates.is_empty(): growth[key(candidates.pick_random())] = patch
	return growth
