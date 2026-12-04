class_name PlanetDef
extends RefCounted
## Everything that makes a planet different is data in here.
## The generator (PlanetWorld) turns it into tiles, nodes and visuals.

var id := ""
var display_name := ""
var seed := 1
var blurb := ""                  ## one line for the star map
var resource_main := "wood"      ## the planet's signature resource
var unlock_cost := {}            ## ship upgrade paid from the bank to fly here the first time
var map_color := Color.WHITE     ## planet disc colour on the star map

# --- shape -----------------------------------------------------------------
var radius := 5                  ## hex radius of the main island
var edge_noise := 0.35           ## how ragged the coastline is (0 = perfect hexagon)
var max_level := 6               ## tallest hill (in levels)
var base_level := 3              ## flattened base area height
var expansions := 8              ## locked ghost tiles around the island
var expansion_costs: Array = []  ## [{wood:5}, {stone:4, wood:2}, ...] cycled/escalated

# --- look ------------------------------------------------------------------
## Top colour per height band: index = level (clamped to the last entry).
var top_colors: Array[Color] = []
var side_color := Color(0.45, 0.3, 0.2)
var sky_top := Color(0.3, 0.5, 0.8)
var sky_horizon := Color(0.95, 0.7, 0.5)
var sun_color := Color(1.0, 0.8, 0.6)
var sun_energy := 1.4
var fog_color := Color(0.8, 0.7, 0.6)
var ambient := Color(0.6, 0.6, 0.7)
var decorations: Array = []      ## model paths (or [path, tint]) scattered on mid-level tiles
var fog_density := 0.0025
var ambient_energy := 0.45
var particles := "none"          ## none | pollen | embers | snow | spores
var particle_color := Color.WHITE

# --- liquid / hazard ---------------------------------------------------------
var liquid_type := "water"       ## water | lava | meltwater | acid
var liquid_color := Color(0.15, 0.45, 0.75, 0.8)
var liquid_emission := 0.0
var liquid_start_level := 0.5    ## in terrain levels
var hazard_type := "none"        ## none | geysers | cracking_ice | spores
var foam_color := Color(1, 1, 1)
var deep_color := Color(0.05, 0.2, 0.45, 0.92)

# --- hazards ---------------------------------------------------------------------
var geyser_interval := 3.2       ## seconds between eruptions (shrinks as the tide rises)
var geyser_warn := 1.6           ## glow telegraph before an eruption
var geyser_damage := 35.0
var geyser_push := 1.8
var crack_fraction := 0.22       ## share of tiles that are cracked ice
var crack_delay := 0.9           ## seconds after stepping on before it gives way
var refreeze_time := 10.0
var spore_count := 4
var spore_radius := 1.9 * Hex.SIZE
var spore_drain := 1.6           ## extra shared-oxygen % per second, per player inside

# --- expedition tuning ----------------------------------------------------------
var tide_duration := 150.0       ## seconds from leaving the pad until the pad floods
var tide_power := 2.2            ## >1 = slow start, fast finish
var calm_fraction := 0.25        ## first part of the run reads as "Exploring"
var o2_drain := 0.3              ## shared tank % per second, per player off the pad
var o2_harvest := 0.25           ## extra % per second while swinging a tool
var o2_canisters := 4            ## pickups spawned per expedition
var rich_level := 2              ## nodes at or below this level are rich...
var rich_bonus := 2              ## ...and hold this many extra resources

# --- resources -----------------------------------------------------------------
## type -> {resource, hp, regrow, models[], height, bands:[min,max level], count, tint?, glow?}
var node_types := {}


func top_color(level: int) -> Color:
	return top_colors[clampi(level, 0, top_colors.size() - 1)]
