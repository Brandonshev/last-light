class_name FactoryData
## Umbra factory: every item, recipe and building is data in here.
## The simulation (FactorySim) and visuals (Factory) read from these tables.

## Items made or mined on Umbra (display info lives in Planets.RESOURCES).
const RAW := ["ferrite", "silica", "helium", "lumen"]
const MADE := ["plate", "glass", "frame", "lens", "prism", "sunseed"]

## Building id -> spec.
##   kind: belt | drill | machine | generator | solar | hub
##   recipe (machines): { in: {item: n}, out: item, time: seconds }
##   power: draw while working (generators/solar: supply, as a positive "gen")
const BUILDINGS := {
	"belt": { "name": "Belt", "kind": "belt", "cost": { "ferrite": 1 }, "power": 0, "key": "1",
		"desc": "Carries items. Drag to lay a line; R turns it." },
	"drill": { "name": "Drill", "kind": "drill", "cost": { "plate": 4, "ferrite": 4 }, "power": 6, "time": 3.0, "key": "2",
		"desc": "Place on an ore deposit. Mines one ore every 3 s." },
	"smelter": { "name": "Smelter", "kind": "machine", "cost": { "plate": 5, "silica": 4 }, "power": 8, "key": "3",
		"recipe": { "in": { "ferrite": 2 }, "out": "plate", "time": 4.0 }, "desc": "2 ferrite -> 1 plate" },
	"kiln": { "name": "Kiln", "kind": "machine", "cost": { "plate": 5, "silica": 4 }, "power": 8, "key": "4",
		"recipe": { "in": { "silica": 2 }, "out": "glass", "time": 4.0 }, "desc": "2 silica -> 1 glass" },
	"press": { "name": "Press", "kind": "machine", "cost": { "plate": 8, "glass": 4 }, "power": 12, "key": "5",
		"recipe": { "in": { "plate": 2 }, "out": "frame", "time": 6.0 }, "desc": "2 plate -> 1 frame" },
	"grinder": { "name": "Lens grinder", "kind": "machine", "cost": { "plate": 8, "glass": 4 }, "power": 12, "key": "6",
		"recipe": { "in": { "plate": 1, "glass": 1 }, "out": "lens", "time": 6.0 }, "desc": "1 plate + 1 glass -> 1 lens" },
	"refinery": { "name": "Refinery", "kind": "machine", "cost": { "frame": 3, "glass": 6 }, "power": 18, "key": "7",
		"recipe": { "in": { "lumen": 3 }, "out": "prism", "time": 8.0 }, "desc": "3 lumen -> 1 prism" },
	"synth": { "name": "Synthesizer", "kind": "machine", "cost": { "frame": 6, "lens": 4, "plate": 10 }, "power": 30, "key": "8",
		"recipe": { "in": { "prism": 2, "lens": 1, "frame": 1 }, "out": "sunseed", "time": 14.0 },
		"desc": "2 prism + 1 lens + 1 frame -> 1 SUNSEED" },
	"generator": { "name": "Generator", "kind": "generator", "cost": { "plate": 6, "glass": 2 }, "power": 0, "gen": 40, "burn": 10.0, "key": "9",
		"fuel": "helium", "desc": "+40 power. Burns 1 helium every 10 s." },
	"solar": { "name": "Solar panel", "kind": "solar", "cost": { "glass": 4, "plate": 2 }, "power": 0, "gen": 10, "key": "0",
		"desc": "+10 power, always on." },
	"hub": { "name": "Hub", "kind": "hub", "cost": {}, "power": 0, "key": "",
		"desc": "Everything that reaches the hub goes into the shared bank." },
}
## Build bar order.
const BAR := ["belt", "drill", "smelter", "kiln", "press", "grinder", "refinery", "synth", "generator", "solar"]

const BELT_SPEED := 1.2          ## tiles per second
const BELT_SLOTS := 2            ## items per belt tile (spacing 1/BELT_SLOTS)
const OUT_CAP := 4               ## items a machine can hold finished
const IN_MULT := 2               ## input buffer = recipe amount x this
const OC_MAX := 2                ## sunseeds per machine
const OC_SPEED := 0.5            ## +50% speed per sunseed
const OC_POWER := 0.75           ## +75% power per sunseed
const BUILD_RANGE := 4           ## hexes from the player (walk out to build)

## Escaping Umbra: installed at the Drive console next to the wreck.
const DRIVE_COST := { "sunseed": 3, "frame": 6, "lens": 4 }
## What the crash leaves you.
const SALVAGE := { "plate": 18, "glass": 6 }


static func spec(id: String) -> Dictionary:
	return BUILDINGS.get(id, {})


static func is_machine(id: String) -> bool:
	var k: String = spec(id).get("kind", "")
	return k in ["drill", "machine", "generator"]


## Items a building will take in right now (given its input buffer).
static func accepts(b: Dictionary, item: String) -> bool:
	var s := spec(b.type)
	match s.get("kind", ""):
		"hub":
			return true
		"generator":
			return item == s.fuel and int(b.inbuf.get(item, 0)) < 4
		"machine":
			var need: Dictionary = s.recipe.in
			return need.has(item) and int(b.inbuf.get(item, 0)) < int(need[item]) * IN_MULT
	return false
