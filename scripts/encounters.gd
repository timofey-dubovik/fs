extends RefCounted

const SPAWN_DISTANCE := 6
const FORWARD_SPAWN_BONUS := 20
const BLOCK_TARGET := 4
const AVOID_TARGET := 4
const POWER := {
	"weak":{"hp":Vector2i(5, 7), "damage":Vector2i(1, 2)},
	"medium":{"hp":Vector2i(8, 12), "damage":Vector2i(2, 3)},
	"strong":{"hp":Vector2i(12, 15), "damage":Vector2i(4, 5)},
	"boss":{"hp":Vector2i(20, 25), "damage":Vector2i(6, 6)},
}
const MONSTER_GLYPHS := {
	"marsh":"👹", "swamp":"🦟", "ice":"❄", "quicksand":"🦂", "meadow":"🐝", "bridge":"⚔",
	"forest":"🐺", "wasteland":"👻", "snow":"🐻", "cursed ground":"", "graveyard":"☠", "boss":"♛",
}
const BY_TERRAIN := {
	"marsh":{"name":"Troll", "power":"strong", "chance":18, "target":5, "reward":["terrain", "magic"]},
	"swamp":{"name":"Mosquito", "power":"weak", "chance":30, "target":3, "reward":["terrain"]},
	"ice":{"name":"Yeti", "power":"strong", "chance":15, "target":5, "reward":["magic", "magic"]},
	"quicksand":{"name":"Scorpion", "power":"weak", "chance":18, "target":3, "reward":["bridge"]},
	"meadow":{"name":"Hummingbee", "power":"weak", "chance":12, "target":3, "reward":["terrain"]},
	"bridge":{"name":"Maradeur", "power":"medium", "chance":12, "target":4, "reward":["magic"]},
	"forest":{"name":"Wolf", "power":"medium", "chance":27, "target":4, "reward":["magic"]},
	"wasteland":{"name":"Ghost", "power":"strong", "chance":38, "target":5, "reward":["magic", "magic"]},
	"snow":{"name":"White Bear", "power":"medium", "chance":18, "target":4, "reward":["terrain", "terrain"]},
	"cursed ground":{"name":"Ugly Goblin", "power":"medium", "chance":22, "target":4, "reward":["terrain", "magic"]},
	"graveyard":{"name":"Skeleton", "power":"medium", "chance":20, "target":4, "reward":["magic"]},
	"boss":{"name":"Finish Line Guardian", "power":"boss", "chance":0, "target":4, "reward":[]},
}

static func draw_goblin_glyph(canvas: CanvasItem, center: Vector2, radius: float) -> void:
	var face := PackedVector2Array([
		Vector2(-1, -0.46), Vector2(-0.47, -0.26), Vector2(-0.34, -0.66), Vector2(0.36, -0.66),
		Vector2(0.49, -0.26), Vector2(1, -0.46), Vector2(0.68, 0.08), Vector2(0.42, 0.19),
		Vector2(0.31, 0.62), Vector2(-0.31, 0.62), Vector2(-0.42, 0.19), Vector2(-0.68, 0.08),
	])
	for i in range(face.size()): face[i] = center + face[i] * radius
	canvas.draw_colored_polygon(face, Color("c9d39d"))
	canvas.draw_line(center + Vector2(-0.29, -0.23) * radius, center + Vector2(-0.09, -0.13) * radius, Color("242129"), 1.5, true)
	canvas.draw_line(center + Vector2(0.29, -0.23) * radius, center + Vector2(0.09, -0.13) * radius, Color("242129"), 1.5, true)
	canvas.draw_line(center + Vector2(-0.14, 0.30) * radius, center + Vector2(0.14, 0.30) * radius, Color("242129"), 1.2, true)

static func stats(kind: String) -> Dictionary:
	var range_data: Dictionary = POWER[BY_TERRAIN[kind].power]
	var health := randi_range(range_data.hp.x, range_data.hp.y)
	return {"hp":health, "max_hp":health, "damage":randi_range(range_data.damage.x, range_data.damage.y)}

static func hit_points(monster: Dictionary) -> int:
	return POWER[monster.power].hp.x

static func can_avoid(encounter: Dictionary) -> bool:
	if encounter.monster == "boss" or encounter.has("pending"): return false
	var rolls: Array = encounter.rolls
	return rolls.is_empty() or (rolls.size() == 2 and rolls[0].value < BY_TERRAIN[encounter.monster].target)

static func avoid_target(encounter: Dictionary) -> int:
	return AVOID_TARGET + int(not encounter.rolls.is_empty())

static func reward_description(reward: Array) -> String:
	var parts := PackedStringArray()
	for kind in ["terrain", "magic"]:
		var count := reward.count(kind)
		if count > 0: parts.append("%d %s card%s" % [count, kind, "" if count == 1 else "s"])
	if "bridge" in reward: parts.append("a Bridge card")
	return " and ".join(parts)
