class_name Planets
## Planet catalogue. Adding a world = adding a function that returns a PlanetDef.

const NATURE := "res://assets/kenney/nature-kit/Models/GLTF format/"
const SPACE := "res://assets/kenney/space-kit/Models/GLTF format/"
const SURVIVAL := "res://assets/kenney/survival-kit/Models/GLB format/"

## Travel order: each planet is unlocked by a ship upgrade once the previous one is open.
const ORDER := ["earth", "cinder", "glacis", "mire"]

## Display info for every resource in the game.
const RESOURCES := {
	"wood": { "name": "Wood", "color": Color(0.72, 0.48, 0.25), "model": SURVIVAL + "resource-wood.glb" },
	"stone": { "name": "Stone", "color": Color(0.62, 0.64, 0.68), "model": SURVIVAL + "resource-stone.glb" },
	"scrap": { "name": "Scrap", "color": Color(0.55, 0.75, 0.85), "model": SURVIVAL + "metal-panel-narrow.glb" },
	"gold": { "name": "Gold", "color": Color(1.0, 0.78, 0.2), "model": SURVIVAL + "resource-stone-large.glb",
		"tint": Color(1.0, 0.75, 0.15), "glow": 0.6 },
	"iron": { "name": "Iron", "color": Color(0.55, 0.6, 0.75), "model": SURVIVAL + "metal-panel-screws-narrow.glb",
		"tint": Color(0.6, 0.66, 0.82) },
	"crystal": { "name": "Crystal", "color": Color(0.85, 0.4, 1.0), "model": SPACE + "rock_crystals.glb",
		"tint": Color(0.9, 0.45, 1.0), "glow": 1.2 },
	# --- Umbra (the factory moon) ---
	"ferrite": { "name": "Ferrite", "color": Color(0.78, 0.36, 0.22), "model": SURVIVAL + "resource-stone.glb",
		"tint": Color(0.75, 0.32, 0.18), "moon": true },
	"silica": { "name": "Silica", "color": Color(0.9, 0.88, 0.78), "model": SPACE + "rock_crystals.glb",
		"tint": Color(0.95, 0.93, 0.85), "moon": true },
	"helium": { "name": "Helium ice", "color": Color(0.55, 0.85, 1.0), "model": SPACE + "rock_crystals.glb",
		"tint": Color(0.6, 0.88, 1.0), "glow": 0.4, "moon": true },
	"lumen": { "name": "Lumen", "color": Color(1.0, 0.92, 0.45), "model": SPACE + "rock_crystals.glb",
		"tint": Color(1.0, 0.9, 0.4), "glow": 1.4, "moon": true },
	"plate": { "name": "Plate", "color": Color(0.7, 0.72, 0.78), "model": SURVIVAL + "metal-panel-narrow.glb",
		"tint": Color(0.72, 0.74, 0.8), "moon": true },
	"glass": { "name": "Glass", "color": Color(0.6, 0.95, 0.95), "model": SURVIVAL + "metal-panel-narrow.glb",
		"tint": Color(0.55, 0.95, 1.0), "glow": 0.3, "moon": true },
	"frame": { "name": "Frame", "color": Color(0.5, 0.55, 0.68), "model": SURVIVAL + "metal-panel-screws-narrow.glb",
		"tint": Color(0.45, 0.5, 0.65), "moon": true },
	"lens": { "name": "Lens", "color": Color(0.45, 0.75, 1.0), "model": SURVIVAL + "bottle.glb",
		"tint": Color(0.45, 0.75, 1.0), "glow": 0.6, "moon": true },
	"prism": { "name": "Prism", "color": Color(1.0, 0.55, 0.9), "model": SPACE + "rock_crystals.glb",
		"tint": Color(1.0, 0.55, 0.9), "glow": 1.5, "moon": true },
	"sunseed": { "name": "SUNSEED", "color": Color(1.0, 0.75, 0.2), "model": SPACE + "meteor.glb",
		"tint": Color(1.0, 0.7, 0.15), "glow": 3.0, "moon": true },
}

## The crashed ship on Earth needs these three parts before it can fly.
const SHIP_PARTS := {
	"engine": { "name": "Engine", "cost": { "stone": 5, "scrap": 3 } },
	"hull": { "name": "Hull", "cost": { "wood": 7, "stone": 3 } },
	"antenna": { "name": "Antenna", "cost": { "scrap": 3, "wood": 4 } },
}

static var _cache := {}


static func get_def(id: String) -> PlanetDef:
	match id:
		"cinder": return cinder()
		"glacis": return glacis()
		"mire": return mire()
		"umbra": return umbra()
	return earth()


## Cached definitions for UI lookups (star map, bank rows).
static func info(id: String) -> PlanetDef:
	if not _cache.has(id):
		_cache[id] = get_def(id)
	return _cache[id]


## Resources the crew can currently find (rows shown in the bank).
static func known_resources(unlocked: Array) -> Array:
	if Game.planet == "umbra":
		return FactoryData.RAW + FactoryData.MADE
	var out := ["wood", "stone", "scrap"]
	for id in unlocked:
		if id == "umbra":
			continue
		for t in info(id).node_types.values():
			if not out.has(t.resource):
				out.append(t.resource)
	return out


static func earth() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "earth"
	d.display_name = "Earth"
	d.blurb = "Home. The sea rises as the ice melts. Wood, stone and scrap."
	d.resource_main = "wood"
	d.map_color = Color(0.3, 0.6, 0.9)
	d.seed = 20261205
	d.radius = 6
	d.edge_noise = 0.55
	d.max_level = 6
	d.base_level = 3
	d.expansions = 8
	d.expansion_costs = [
		{ "wood": 4 }, { "stone": 4 }, { "wood": 3, "scrap": 2 }, { "wood": 6, "stone": 2 },
		{ "stone": 6, "scrap": 2 }, { "wood": 8, "stone": 4 }, { "scrap": 6, "stone": 4 }, { "wood": 10, "stone": 6, "scrap": 4 },
	]
	d.top_colors = [
		Color(0.93, 0.84, 0.6),   # 0 wet sand
		Color(0.96, 0.87, 0.62),  # 1 beach
		Color(0.55, 0.82, 0.35),  # 2 grass
		Color(0.45, 0.76, 0.3),   # 3 grass
		Color(0.35, 0.64, 0.27),  # 4 dark grass
		Color(0.55, 0.55, 0.5),   # 5 rock
		Color(0.72, 0.72, 0.7),   # 6 high rock
	]
	d.side_color = Color(0.55, 0.38, 0.25)
	# The sun is swelling: warm, slightly hazy sky even at home.
	d.sky_top = Color(0.32, 0.48, 0.78)
	d.sky_horizon = Color(1.0, 0.72, 0.48)
	d.sun_color = Color(1.0, 0.82, 0.62)
	d.sun_energy = 1.5
	d.fog_color = Color(0.95, 0.78, 0.62)
	d.ambient = Color(0.62, 0.62, 0.72)
	d.particles = "pollen"
	d.particle_color = Color(1.0, 0.95, 0.7, 0.7)
	d.decorations = [
		NATURE + "plant_bush.glb", NATURE + "plant_bushSmall.glb", NATURE + "flower_yellowA.glb",
		NATURE + "flower_redA.glb", NATURE + "flower_purpleB.glb", NATURE + "mushroom_redGroup.glb",
	]
	d.liquid_type = "water"
	d.liquid_color = Color(0.18, 0.55, 0.85, 0.82)
	d.liquid_start_level = 0.6
	d.hazard_type = "none"
	d.node_types = {
		"tree": { "resource": "wood", "hp": 3, "regrow": 25.0, "height": 2.2, "bands": [2, 4], "count": 14,
			"models": [NATURE + "tree_default.glb", NATURE + "tree_oak.glb", NATURE + "tree_pineRoundA.glb", NATURE + "tree_fat.glb"] },
		"rock": { "resource": "stone", "hp": 4, "regrow": 30.0, "height": 1.1, "bands": [3, 6], "count": 9,
			"models": [NATURE + "rock_largeA.glb", NATURE + "rock_largeB.glb", NATURE + "stone_largeC.glb"] },
		"scrap": { "resource": "scrap", "hp": 3, "regrow": 35.0, "height": 0.9, "bands": [1, 2], "count": 6,
			"models": [SPACE + "barrels.glb", SPACE + "machine_barrel.glb", SPACE + "barrels_rail.glb"] },
	}
	return d


## Volcanic: black basalt, glowing lava tide, geysers.
static func cinder() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "cinder"
	d.display_name = "Cinder"
	d.blurb = "Black rock over a lava sea. Gold veins. Geysers erupt."
	d.resource_main = "gold"
	d.unlock_cost = { "wood": 18, "stone": 18, "scrap": 12 }
	d.map_color = Color(0.95, 0.4, 0.12)
	d.seed = 7741
	d.radius = 6
	d.edge_noise = 0.6
	d.max_level = 6
	d.base_level = 3
	d.expansions = 6
	d.expansion_costs = [{ "stone": 4 }, { "gold": 3 }, { "stone": 3, "gold": 2 }, { "gold": 5 }, { "stone": 6, "gold": 3 }, { "gold": 8 }]
	d.top_colors = [
		Color(0.42, 0.14, 0.06), Color(0.3, 0.13, 0.09), Color(0.2, 0.17, 0.17), Color(0.15, 0.14, 0.15),
		Color(0.22, 0.2, 0.2), Color(0.32, 0.29, 0.28), Color(0.42, 0.38, 0.35),
	]
	d.side_color = Color(0.14, 0.1, 0.1)
	d.sky_top = Color(0.16, 0.05, 0.08)
	d.sky_horizon = Color(0.95, 0.38, 0.14)
	d.sun_color = Color(1.0, 0.58, 0.32)
	d.sun_energy = 1.35
	d.fog_color = Color(0.55, 0.2, 0.1)
	d.fog_density = 0.006
	d.ambient = Color(0.75, 0.45, 0.38)
	d.ambient_energy = 0.55
	d.particles = "embers"
	d.particle_color = Color(1.0, 0.55, 0.15)
	d.decorations = [
		[NATURE + "rock_smallA.glb", Color(0.2, 0.18, 0.18)], [NATURE + "rock_smallC.glb", Color(0.25, 0.2, 0.2)],
		[SPACE + "crater.glb", Color(0.3, 0.2, 0.18)], [SPACE + "bones.glb", Color(0.85, 0.8, 0.7)],
		[NATURE + "rock_tallB.glb", Color(0.18, 0.15, 0.15)],
	]
	d.liquid_type = "lava"
	d.liquid_color = Color(0.72, 0.17, 0.03, 0.98)
	d.deep_color = Color(0.3, 0.04, 0.02, 1.0)
	d.foam_color = Color(1.0, 0.75, 0.25)
	d.liquid_emission = 0.45
	d.liquid_start_level = 0.6
	d.hazard_type = "geysers"
	d.tide_duration = 135.0
	d.rich_bonus = 3
	d.node_types = {
		"gold": { "resource": "gold", "hp": 3, "regrow": 25.0, "height": 1.1, "bands": [1, 3], "count": 11,
			"tint": Color(1.0, 0.72, 0.15), "glow": 0.5,
			"models": [SPACE + "rock_crystalsLargeA.glb", SPACE + "rock_crystalsLargeB.glb"] },
		"basalt": { "resource": "stone", "hp": 4, "regrow": 30.0, "height": 1.2, "bands": [3, 6], "count": 8,
			"tint": Color(0.22, 0.2, 0.21),
			"models": [NATURE + "rock_largeA.glb", NATURE + "rock_tallA.glb", NATURE + "rock_largeD.glb"] },
	}
	return d


## Frozen: white and teal ice, meltwater tide, cracked tiles.
static func glacis() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "glacis"
	d.display_name = "Glacis"
	d.blurb = "Ice shelves over meltwater. Iron. Cracked ice gives way."
	d.resource_main = "iron"
	d.unlock_cost = { "gold": 30, "stone": 20 }
	d.map_color = Color(0.6, 0.92, 0.98)
	d.seed = 9152
	d.radius = 6
	d.edge_noise = 0.5
	d.max_level = 6
	d.base_level = 3
	d.expansions = 6
	d.expansion_costs = [{ "iron": 3 }, { "scrap": 4 }, { "iron": 4, "scrap": 2 }, { "iron": 6 }, { "iron": 6, "gold": 3 }, { "iron": 9 }]
	d.top_colors = [
		Color(0.55, 0.82, 0.88), Color(0.72, 0.9, 0.94), Color(0.86, 0.95, 0.98), Color(0.95, 0.98, 1.0),
		Color(0.84, 0.92, 0.97), Color(0.7, 0.82, 0.9), Color(0.92, 0.96, 1.0),
	]
	d.side_color = Color(0.42, 0.66, 0.78)
	d.sky_top = Color(0.3, 0.5, 0.75)
	d.sky_horizon = Color(0.82, 0.93, 1.0)
	d.sun_color = Color(0.88, 0.95, 1.0)
	d.sun_energy = 1.25
	d.fog_color = Color(0.82, 0.9, 0.96)
	d.fog_density = 0.005
	d.ambient = Color(0.7, 0.8, 0.92)
	d.ambient_energy = 0.55
	d.particles = "snow"
	d.particle_color = Color(1, 1, 1, 0.9)
	d.decorations = [
		[NATURE + "tree_pineSmallA.glb", Color(0.85, 0.95, 1.0)], [NATURE + "rock_smallB.glb", Color(0.75, 0.9, 0.98)],
		[NATURE + "rock_tallC.glb", Color(0.6, 0.88, 0.95)], [NATURE + "tree_pineSmallC.glb", Color(0.8, 0.93, 0.98)],
	]
	d.liquid_type = "meltwater"
	d.liquid_color = Color(0.32, 0.78, 0.85, 0.78)
	d.deep_color = Color(0.05, 0.3, 0.45, 0.95)
	d.foam_color = Color(0.95, 1.0, 1.0)
	d.liquid_emission = 0.15
	d.liquid_start_level = 0.6
	d.hazard_type = "cracking_ice"
	d.tide_duration = 120.0
	d.rich_bonus = 4
	d.node_types = {
		"iron": { "resource": "iron", "hp": 4, "regrow": 28.0, "height": 1.1, "bands": [1, 4], "count": 11,
			"tint": Color(0.55, 0.6, 0.75),
			"models": [SPACE + "meteor_detailed.glb", SPACE + "meteor.glb", SPACE + "meteor_half.glb"] },
		"wreck": { "resource": "scrap", "hp": 3, "regrow": 35.0, "height": 0.9, "bands": [2, 5], "count": 6,
			"tint": Color(0.75, 0.9, 1.0),
			"models": [SPACE + "barrels.glb", SPACE + "machine_barrel.glb", SPACE + "craft_miner.glb"] },
	}
	return d


## Swamp: purple and green, acid tide, drifting spore clouds.
static func mire() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "mire"
	d.display_name = "Mire"
	d.blurb = "Acid swamp. Crystal. Spore clouds choke the shared tank."
	d.resource_main = "crystal"
	d.unlock_cost = { "iron": 30, "gold": 18 }
	d.map_color = Color(0.55, 0.85, 0.3)
	d.seed = 3307
	d.radius = 6
	d.edge_noise = 0.65
	d.max_level = 6
	d.base_level = 3
	d.expansions = 6
	d.expansion_costs = [{ "crystal": 3 }, { "wood": 5 }, { "crystal": 4, "wood": 3 }, { "crystal": 6 }, { "crystal": 6, "iron": 3 }, { "crystal": 10 }]
	d.top_colors = [
		Color(0.24, 0.3, 0.14), Color(0.3, 0.4, 0.17), Color(0.36, 0.5, 0.2), Color(0.42, 0.32, 0.52),
		Color(0.5, 0.36, 0.6), Color(0.4, 0.3, 0.48), Color(0.56, 0.45, 0.66),
	]
	d.side_color = Color(0.24, 0.17, 0.27)
	d.sky_top = Color(0.17, 0.09, 0.27)
	d.sky_horizon = Color(0.52, 0.74, 0.34)
	d.sun_color = Color(0.85, 1.0, 0.72)
	d.sun_energy = 1.1
	d.fog_color = Color(0.38, 0.48, 0.3)
	d.fog_density = 0.007
	d.ambient = Color(0.58, 0.5, 0.7)
	d.ambient_energy = 0.55
	d.particles = "spores"
	d.particle_color = Color(0.7, 1.0, 0.4)
	d.decorations = [
		NATURE + "mushroom_tanTall.glb", NATURE + "mushroom_redGroup.glb", NATURE + "lily_large.glb",
		NATURE + "stump_old.glb", [NATURE + "plant_bushLarge.glb", Color(0.55, 0.35, 0.65)], NATURE + "mushroom_tanGroup.glb",
	]
	d.liquid_type = "acid"
	d.liquid_color = Color(0.48, 0.95, 0.18, 0.86)
	d.deep_color = Color(0.12, 0.35, 0.05, 0.96)
	d.foam_color = Color(0.9, 1.0, 0.6)
	d.liquid_emission = 1.0
	d.liquid_start_level = 0.6
	d.hazard_type = "spores"
	d.tide_duration = 105.0
	d.rich_bonus = 5
	d.node_types = {
		"crystal": { "resource": "crystal", "hp": 4, "regrow": 28.0, "height": 1.0, "bands": [1, 3], "count": 11,
			"tint": Color(0.85, 0.4, 1.0), "glow": 1.0,
			"models": [SPACE + "rock_crystals.glb", SPACE + "rock_crystalsLargeA.glb", SPACE + "rock_crystalsLargeB.glb"] },
		"bog_tree": { "resource": "wood", "hp": 3, "regrow": 25.0, "height": 2.2, "bands": [2, 5], "count": 10,
			"models": [NATURE + "tree_thin_dark.glb", NATURE + "tree_plateau_dark.glb", NATURE + "tree_detailed_dark.glb"] },
	}
	return d


## Umbra: the dead moon the crew crash on after Mire. Grey dust, a quicksilver
## tide, and the only place anything can be MADE rather than mined.
static func umbra() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "umbra"
	d.display_name = "Umbra"
	d.blurb = "A dead moon of quicksilver pools. Build a factory to synthesise Sunseeds."
	d.resource_main = "lumen"
	d.map_color = Color(0.72, 0.72, 0.78)
	d.seed = 6610
	d.radius = 7
	d.edge_noise = 0.5
	d.max_level = 6
	d.base_level = 4
	d.expansions = 4
	d.expansion_costs = [{ "ferrite": 6 }, { "silica": 6 }, { "ferrite": 8, "silica": 4 }, { "plate": 6 }]
	d.top_colors = [
		Color(0.36, 0.36, 0.4), Color(0.42, 0.42, 0.46), Color(0.5, 0.5, 0.54), Color(0.58, 0.58, 0.62),
		Color(0.66, 0.66, 0.7), Color(0.74, 0.74, 0.78), Color(0.84, 0.84, 0.88),
	]
	d.side_color = Color(0.3, 0.3, 0.34)
	d.sky_top = Color(0.03, 0.03, 0.07)
	d.sky_horizon = Color(0.35, 0.22, 0.28)
	d.sun_color = Color(1.0, 0.85, 0.75)
	d.sun_energy = 1.6
	d.fog_color = Color(0.18, 0.16, 0.22)
	d.fog_density = 0.0035
	d.ambient = Color(0.55, 0.55, 0.7)
	d.ambient_energy = 0.4
	d.particles = "snow"
	d.particle_color = Color(0.8, 0.8, 0.85, 0.35)
	d.decorations = [
		[SPACE + "crater.glb", Color(0.45, 0.45, 0.5)], [SPACE + "craterLarge.glb", Color(0.42, 0.42, 0.47)],
		[SPACE + "rocks_smallA.glb", Color(0.5, 0.5, 0.55)], [SPACE + "meteor_half.glb", Color(0.4, 0.38, 0.42)],
	]
	d.liquid_type = "quicksilver"
	d.liquid_color = Color(0.72, 0.74, 0.8, 0.96)
	d.deep_color = Color(0.25, 0.26, 0.32, 1.0)
	d.foam_color = Color(1.0, 1.0, 1.0)
	d.liquid_emission = 0.08
	d.liquid_start_level = 0.6
	d.hazard_type = "none"
	d.tide_duration = 210.0
	d.calm_fraction = 0.3
	d.o2_drain = 0.42
	d.o2_harvest = 0.25
	d.o2_canisters = 5
	d.rich_level = 2
	d.rich_bonus = 2
	d.node_types = {
		"ferrite": { "resource": "ferrite", "hp": 5, "regrow": 25.0, "height": 1.0, "bands": [2, 4], "count": 7,
			"tint": Color(0.7, 0.3, 0.17),
			"models": [SPACE + "rock_largeA.glb", SPACE + "rock_largeB.glb", SPACE + "rock.glb"] },
		"silica": { "resource": "silica", "hp": 5, "regrow": 25.0, "height": 1.0, "bands": [2, 5], "count": 6,
			"tint": Color(0.95, 0.93, 0.85),
			"models": [SPACE + "rock_crystals.glb", SPACE + "rock_crystalsLargeA.glb"] },
		"helium": { "resource": "helium", "hp": 4, "regrow": 30.0, "height": 1.0, "bands": [4, 6], "count": 5,
			"tint": Color(0.6, 0.88, 1.0), "glow": 0.4,
			"models": [SPACE + "rock_crystalsLargeB.glb", SPACE + "rock_crystals.glb"] },
		"lumen": { "resource": "lumen", "hp": 4, "regrow": 35.0, "height": 1.0, "bands": [1, 2], "count": 5,
			"tint": Color(1.0, 0.9, 0.4), "glow": 1.6,
			"models": [SPACE + "rock_crystalsLargeA.glb", SPACE + "rock_crystalsLargeB.glb"] },
	}
	return d
