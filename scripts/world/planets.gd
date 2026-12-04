class_name Planets
## Planet catalogue. Adding a world = adding a function that returns a PlanetDef.

const NATURE := "res://assets/kenney/nature-kit/Models/GLTF format/"
const SPACE := "res://assets/kenney/space-kit/Models/GLTF format/"
const SURVIVAL := "res://assets/kenney/survival-kit/Models/GLB format/"

## Display info for every resource in the game.
const RESOURCES := {
	"wood": { "name": "Wood", "color": Color(0.72, 0.48, 0.25), "model": SURVIVAL + "resource-wood.glb" },
	"stone": { "name": "Stone", "color": Color(0.62, 0.64, 0.68), "model": SURVIVAL + "resource-stone.glb" },
	"scrap": { "name": "Scrap", "color": Color(0.55, 0.75, 0.85), "model": SURVIVAL + "metal-panel-narrow.glb" },
}


static func get_def(id: String) -> PlanetDef:
	match id:
		"earth": return earth()
	return earth()


static func earth() -> PlanetDef:
	var d := PlanetDef.new()
	d.id = "earth"
	d.display_name = "Earth"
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
