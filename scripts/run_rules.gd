extends RefCounted

const TERRAIN := ["stone", "marsh", "pit", "swamp", "ice", "quicksand", "meadow", "bridge", "forest", "cursed ground", "graveyard", "snow"]
const MAGIC := ["haste", "jump", "agility", "slow", "dual wielding", "telekinesis", "nuke", "horse", "wormhole"]
const SPELL_COST := {"haste":2, "jump":2, "agility":1, "slow":2, "dual wielding":3, "telekinesis":1, "nuke":3, "horse":1, "wormhole":3}
const RACES := {
	"human":"Trade three terrain cards for one random card.",
	"elf":"Every pair of consecutive Forest steps costs 1 point, even around corners. +1 damage in forest and meadow.",
	"gnome":"Take one less damage. +1 damage against a monster with more current HP.",
	"orc":"Marsh and swamp cost one point. −1 max mana. Break an adjacent stone to end your turn.",
}
const SPECIALTIES := {
	"wizard":{"hp":8, "mana":4, "damage":2, "ability":""},
	"brawler":{"hp":12, "mana":2, "damage":4, "ability":""},
	"drunkard":{"hp":7, "mana":1, "damage":1, "ability":"Ordinary monsters ignore you."},
	"rogue":{"hp":10, "mana":3, "damage":3, "ability":"Steal a random card and cap your movement this turn at one point."},
}
const CARDS := {"terrain": TERRAIN, "magic": MAGIC}
const MAX_STARTING_CARDS := 99
const MAX_COPIES := 240
const MIN_RACERS := 2
const MAX_RACERS := 4
const DECK_PRESETS := {
	"Tiny": {"terrain_total": 36, "magic_copies": 2, "dual_wielding_copies": 1},
	"Small": {"terrain_total": 120, "magic_copies": 4, "dual_wielding_copies": 1},
	"Default": {"terrain_total": 240, "magic_copies": 7, "dual_wielding_copies": 2},
	"Extra large": {"terrain_total": 480, "magic_copies": 14, "dual_wielding_copies": 4},
}

static func defaults() -> Dictionary:
	var rules := deck_preset("Default")
	rules.starting = {"terrain": 5, "magic": 2}
	return rules

static func deck_preset(name: String) -> Dictionary:
	var preset: Dictionary = DECK_PRESETS[name]
	var decks := {"terrain": {}, "magic": {}}
	var terrain_total: int = preset.terrain_total
	var copies_per_terrain := floori(float(terrain_total) / TERRAIN.size())
	var extra_terrain := terrain_total % TERRAIN.size()
	for index in range(TERRAIN.size()):
		var copies := copies_per_terrain + (1 if index < extra_terrain else 0)
		decks.terrain[TERRAIN[index]] = {"enabled": true, "copies": copies}
	for card in MAGIC:
		var copies: int = preset.dual_wielding_copies if card == "dual wielding" else preset.magic_copies
		if card in ["nuke", "wormhole"]: copies = 2 if name == "Extra large" else 1
		decks.magic[card] = {"enabled": true, "copies": copies}
	return decks

static func total(rules: Dictionary, kind: String) -> int:
	var count := 0
	for card in CARDS[kind]:
		var entry: Dictionary = rules[kind][card]
		if entry.enabled: count += entry.copies
	return count

static func problem(rules: Dictionary, racers: int) -> String:
	if rules.size() != CARDS.size() + 1: return "Invalid run settings."
	var starting: Variant = rules.get("starting")
	if not starting is Dictionary or starting.size() != CARDS.size(): return "Invalid starting hand."
	for kind in CARDS:
		var amount: Variant = starting.get(kind)
		if not amount is int or amount < 0 or amount > MAX_STARTING_CARDS:
			return "Starting hands must contain 0–%d %s cards per racer." % [MAX_STARTING_CARDS, kind]
		var deck: Variant = rules.get(kind)
		if not deck is Dictionary or deck.size() != CARDS[kind].size(): return "Invalid %s deck." % kind
		for card in CARDS[kind]:
			var entry: Variant = deck.get(card)
			if not entry is Dictionary or entry.size() != 2: return "Invalid %s deck." % kind
			var enabled: Variant = entry.get("enabled")
			var copies: Variant = entry.get("copies")
			if not enabled is bool or not copies is int or copies < 1 or copies > MAX_COPIES:
				return "%s must have 1–%d copies. Switch it off to exclude it." % [card.capitalize(), MAX_COPIES]
		var needed: int = amount * racers
		var available := total(rules, kind)
		if needed > available:
			return "%s deck needs %d cards for %d racers. It has %d." % [kind.capitalize(), needed, racers, available]
	return ""

static func shuffled_deck(rules: Dictionary, kind: String) -> Array:
	var deck := []
	for card in CARDS[kind]:
		var entry: Dictionary = rules[kind][card]
		if entry.enabled:
			for copy in range(entry.copies):
				deck.append(card)
	deck.shuffle()
	return deck
