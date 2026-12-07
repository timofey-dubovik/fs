extends RefCounted

const SPAWN_DISTANCE := 6
const FORWARD_SPAWN_BONUS := 20
const FIGHT_ROLLS := 3
const BY_TERRAIN := {
	"meadow": {"name":"Thistle Imp", "chance":12, "target":3, "reward":["terrain"]},
	"marsh": {"name":"Mud Toad", "chance":18, "target":3, "reward":["terrain"]},
	"forest": {"name":"Briar Wolf", "chance":27, "target":4, "reward":["magic"]},
	"swamp": {"name":"Bog Troll", "chance":30, "target":5, "reward":["terrain", "magic"]},
	"ice": {"name":"Frost Mite", "chance":15, "target":3, "reward":["terrain"]},
	"bridge": {"name":"Toll Goblin", "chance":12, "target":4, "reward":["magic"]},
	"quicksand": {"name":"Sandlurker", "chance":18, "target":4, "reward":["bridge"]},
	"wasteland": {"name":"Ash Golem", "chance":38, "target":5, "reward":["magic", "magic"]},
}

static func hit_points(monster: Dictionary) -> int:
	return 2 if monster.target in [3, 4] else 1

static func can_avoid(encounter: Dictionary) -> bool:
	var rolls: Array = encounter.rolls
	return rolls.is_empty() or (rolls.size() == 1 and rolls[0] < BY_TERRAIN[encounter.monster].target)

static func reward_description(reward: Array) -> String:
	var parts := PackedStringArray()
	for kind in ["terrain", "magic"]:
		var count := reward.count(kind)
		if count > 0: parts.append("%d %s card%s" % [count, kind, "" if count == 1 else "s"])
	if "bridge" in reward: parts.append("a Bridge card")
	return " and ".join(parts)
