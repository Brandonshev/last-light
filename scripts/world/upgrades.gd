class_name Upgrades
## Workshop upgrades, risky tech and the sun shield: data + the effect maths.
## Numbers come from docs/BALANCE.md. Everything reads Game state, which the
## host owns and mirrors to the guest, so both sides compute the same values.


const NORMAL := {
	"backpack": { "name": "Backpack", "levels": [
		{ "wood": 6, "stone": 4 }, { "gold": 6, "scrap": 4 }, { "iron": 6, "crystal": 4 },
		{ "crystal": 8, "gold": 6 }, { "crystal": 12, "iron": 8 }],
		"desc": ["+3 backpack slots", "+3 backpack slots", "+3 backpack slots", "+4 backpack slots", "+4 backpack slots"] },
	"harvest": { "name": "Mining speed", "levels": [
		{ "stone": 6, "scrap": 3 }, { "gold": 6, "stone": 4 }, { "iron": 6, "gold": 4 },
		{ "crystal": 8, "iron": 4 }, { "crystal": 12, "gold": 6 }],
		"desc": ["Swing 25% faster", "Swing 25% faster", "Swing 25% faster", "Swing 25% faster", "Swing 25% faster"] },
	"fortune": { "name": "Fortune", "levels": [
		{ "wood": 6, "scrap": 4 }, { "gold": 6, "stone": 6 }, { "iron": 8, "gold": 4 },
		{ "crystal": 8, "iron": 6 }, { "crystal": 12, "gold": 8 }],
		"desc": ["+20% items from every hit", "+20% items from every hit", "+20% items from every hit",
			"+20% items from every hit", "+20% items from every hit"] },
	"move": { "name": "Move speed", "levels": [
		{ "wood": 5, "scrap": 3 }, { "gold": 5, "wood": 5 }, { "crystal": 5, "iron": 4 },
		{ "iron": 8, "gold": 6 }, { "crystal": 10, "iron": 6 }],
		"desc": ["Walk 10% faster", "Walk 10% faster", "Walk 10% faster", "Walk 10% faster", "Walk 10% faster"] },
	"tank": { "name": "Oxygen tank", "levels": [
		{ "scrap": 5, "stone": 3 }, { "iron": 6, "scrap": 4 }, { "crystal": 6, "iron": 4 }],
		"desc": ["Shared tank +25%", "Shared tank +25%", "Shared tank +25%"] },
	"gauge": { "name": "Tide gauge", "levels": [
		{ "scrap": 4, "wood": 3 }, { "gold": 5, "scrap": 3 }, { "iron": 5, "crystal": 3 }],
		"desc": ["Exact Earth-flood countdown", "Shows when YOUR tile floods", "Shows the sea's rise per minute"] },
}

const RISKY := {
	"drills": { "name": "Overclocked drills", "icon": "OD", "color": Color(1.0, 0.55, 0.2),
		"benefit": "Harvest 2x faster", "drawback": "Shared oxygen drains 30% faster", "cost": { "scrap": 6, "gold": 4 } },
	"cargo": { "name": "Heavy cargo pods", "icon": "HC", "color": Color(0.75, 0.6, 0.4),
		"benefit": "Carry 2x as much", "drawback": "Move 20% slower", "cost": { "wood": 8, "iron": 4 } },
	"sail": { "name": "Solar sail harvesters", "icon": "SS", "color": Color(1.0, 0.85, 0.3),
		"benefit": "+50% yield from every node", "drawback": "Earth's sea rises 25% faster", "cost": { "gold": 8, "scrap": 4 } },
	"pumps": { "name": "Tide pumps", "icon": "TP", "color": Color(0.4, 0.75, 1.0),
		"benefit": "Earth's sea rises 20% slower", "drawback": "Max oxygen -25%", "cost": { "stone": 8, "iron": 4 } },
}

const SHIELD_SEGMENTS := 12
const SHIELD := [
	{ "wood": 6, "stone": 4 }, { "wood": 6, "scrap": 5 }, { "stone": 8, "scrap": 5 },
	{ "gold": 8, "stone": 5 }, { "gold": 10, "wood": 6 }, { "gold": 10, "scrap": 6 },
	{ "iron": 10, "gold": 5 }, { "iron": 12, "stone": 6 }, { "iron": 12, "gold": 6 },
	# The last three need Sunseeds, which can only be synthesised in the factory on Umbra.
	{ "crystal": 10, "iron": 6, "wood": 4, "sunseed": 1 }, { "crystal": 12, "gold": 6, "scrap": 4, "sunseed": 2 },
	{ "crystal": 14, "iron": 8, "stone": 6, "sunseed": 3 },
]

const VOTE_TIME := 20.0


static func level(id: String) -> int:
	return int(Game.upgrades.get(id, 0))


static func has(risky_id: String) -> bool:
	return bool(Game.risky.get(risky_id, false))


static func max_level(id: String) -> int:
	return NORMAL[id].levels.size()


static func next_cost(id: String) -> Dictionary:
	var l := level(id)
	return NORMAL[id].levels[l] if l < max_level(id) else {}


static func shield_cost() -> Dictionary:
	return SHIELD[Game.shield] if Game.shield < SHIELD_SEGMENTS else {}


# ------------------------------------------------------------------ effects

static func pack_capacity() -> int:
	var l := level("backpack")
	return (8 + 3 * mini(l, 3) + 4 * maxi(l - 3, 0)) * (2 if has("cargo") else 1)


## Multiplier on swing rate (higher = faster).
static func harvest_mult() -> float:
	return (1.0 + 0.25 * level("harvest")) * (2.0 if has("drills") else 1.0)


static func move_mult() -> float:
	return (1.0 + 0.1 * level("move")) * (0.8 if has("cargo") else 1.0)


static func oxygen_max() -> float:
	return 100.0 * (1.0 + 0.25 * level("tank")) * (0.75 if has("pumps") else 1.0)


static func oxygen_drain_mult() -> float:
	return 1.3 if has("drills") else 1.0


## Extra items per hit (fractional, accumulated per player).
## Unstable orbit (post-game): richer nodes (+100% yield).
const UNSTABLE_YIELD := 1.0


static func yield_bonus() -> float:
	return 0.2 * level("fortune") + (0.5 if has("sail") else 0.0) + (UNSTABLE_YIELD if Game.unstable else 0.0)


## Earth's sea rise (levels per second): the sun heats up over time, every shield
## segment cools it. Starts at 1 level per 15 min, doubling after 40 min unshielded.
static func sea_rate() -> float:
	if Game.completed:
		return 0.0
	var r := (1.0 / 900.0) * (1.0 + Game.play_time / 2400.0) * (1.0 - 0.85 * Game.shield / SHIELD_SEGMENTS)
	return r * (1.25 if has("sail") else 1.0) * (0.8 if has("pumps") else 1.0)


static func gauge_level() -> int:
	return level("gauge")
