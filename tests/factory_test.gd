extends SceneTree
## Headless rules test for the Umbra factory simulation.
##   godot --headless --path . -s res://tests/factory_test.gd

var _fails := 0


func _check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		_fails += 1


func _run(sim, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		sim.tick(0.1)
		t += 0.1


func _initialize() -> void:
	var Sim = load("res://scripts/game/factory_sim.gd")
	var D = load("res://scripts/world/factory_data.gd")
	var E := Vector2i(1, 0)      # Hex.DIRS[0]

	# --- 1. drill -> belt -> belt -> hub, powered by a solar panel
	var bank := {}
	var sim = Sim.new()
	sim.deposit_at = func(c): return "ferrite" if c == Vector2i(0, 0) else ""
	sim.on_hub = func(i): bank[i] = int(bank.get(i, 0)) + 1
	sim.make("drill", Vector2i(0, 0))
	sim.make("belt", Vector2i(1, 0), 0)
	sim.make("belt", Vector2i(2, 0), 0)
	sim.make("hub", Vector2i(3, 0))
	sim.make("solar", Vector2i(0, 3))
	_run(sim, 20.0)
	_check(int(bank.get("ferrite", 0)) >= 5, "drill -> belts -> hub delivers ferrite (%d)" % int(bank.get("ferrite", 0)))
	_check(sim.supply == 10.0 and sim.demand == 6.0, "solar supplies 10, drill draws 6")

	# --- 2. no power: nothing moves out of the drill
	bank.clear()
	sim.remove(Vector2i(0, 3))
	_run(sim, 10.0)
	_check(int(bank.get("ferrite", 0)) <= 2, "no power -> drill stops (%d trickled from belts)" % int(bank.get("ferrite", 0)))
	_check(sim.at(Vector2i(0, 0)).st == Sim.St.NO_POWER, "drill reports NO_POWER")

	# --- 3. brownout: demand above supply slows everything proportionally
	var sim2 = Sim.new()
	sim2.deposit_at = func(_c): return "silica"
	sim2.make("solar", Vector2i(5, 5))
	for i in 4:
		sim2.make("drill", Vector2i(i * 3, 0))
	sim2.tick(0.1)
	_check(absf(sim2.ratio - 10.0 / 24.0) < 0.01, "4 drills on one panel run at %.0f%% speed" % (sim2.ratio * 100.0))

	# --- 4. smelter: belt in, belt out, recipe consumes inputs
	var sim3 = Sim.new()
	var out3 := {}
	sim3.on_hub = func(i): out3[i] = int(out3.get(i, 0)) + 1
	sim3.make("solar", Vector2i(9, 9))
	sim3.make("belt", Vector2i(-1, 0), 0)          # points east into the smelter
	sim3.make("smelter", Vector2i(0, 0))
	sim3.make("belt", Vector2i(1, 0), 0)           # points away from it
	sim3.make("hub", Vector2i(2, 0))
	for k in 6:
		sim3.feed(Vector2i(0, 0), "ferrite")       # hand-feed fills the buffer up to 2x recipe
	_check(int(sim3.at(Vector2i(0, 0)).inbuf.get("ferrite", 0)) == 4, "smelter buffer caps at 4 ferrite")
	_check(not sim3.feed(Vector2i(0, 0), "silica"), "smelter refuses silica")
	_run(sim3, 12.0)
	_check(int(out3.get("plate", 0)) == 2, "2x(2 ferrite) -> 2 plates delivered (%d)" % int(out3.get("plate", 0)))
	_check(int(sim3.at(Vector2i(0, 0)).inbuf.get("ferrite", 0)) == 0, "inputs consumed")
	# Belt feeding into the smelter.
	sim3.at(Vector2i(-1, 0)).items.append(["ferrite", 0.0])
	sim3.at(Vector2i(-1, 0)).items.append(["ferrite", 0.0])
	_run(sim3, 3.0)
	_check(int(sim3.at(Vector2i(0, 0)).inbuf.get("ferrite", 0)) + int(out3.get("plate", 0)) * 2 >= 5, "belt pointing in feeds the smelter")

	# --- 5. the tide: flooded belts lose items, flooded machines stop
	var wet := {}
	var sim4 = Sim.new()
	sim4.is_flooded = func(c): return wet.has(c)
	sim4.deposit_at = func(_c): return "lumen"
	sim4.make("solar", Vector2i(9, 9))
	sim4.make("drill", Vector2i(0, 0))
	sim4.make("belt", Vector2i(1, 0), 0)
	_run(sim4, 4.0)
	var had: int = sim4.at(Vector2i(1, 0)).items.size()
	wet[Vector2i(1, 0)] = true
	wet[Vector2i(0, 0)] = true
	_run(sim4, 1.0)
	_check(had > 0 and sim4.at(Vector2i(1, 0)).items.is_empty() and sim4.lost >= had, "flooded belt loses its items (%d lost)" % sim4.lost)
	_check(sim4.at(Vector2i(0, 0)).st == Sim.St.FLOODED, "flooded drill reports FLOODED")

	# --- 6. generator burns helium for power
	var sim5 = Sim.new()
	sim5.make("generator", Vector2i(0, 0))
	sim5.feed(Vector2i(0, 0), "helium")
	sim5.feed(Vector2i(0, 0), "helium")
	sim5.tick(0.1)
	_check(sim5.supply == 40.0, "fuelled generator supplies 40")
	_run(sim5, 25.0)
	_check(sim5.supply == 0.0, "generator runs dry after 2 helium (20 s)")

	# --- 7. overclock: +50% speed, +75% power
	var sim6 = Sim.new()
	sim6.deposit_at = func(_c): return "ferrite"
	sim6.make("solar", Vector2i(9, 9))
	var d = sim6.make("drill", Vector2i(0, 0))
	d.oc = 1
	sim6.tick(0.1)
	_check(absf(sim6.demand - 10.5) < 0.01, "overclocked drill draws 10.5")

	# --- 8. full chain to a sunseed
	var sim7 = Sim.new()
	var got := {}
	sim7.on_hub = func(i): got[i] = int(got.get(i, 0)) + 1
	for i in 6:
		sim7.make("solar", Vector2i(20 + i, 20))
	sim7.make("synth", Vector2i(0, 0))
	sim7.make("hub", Vector2i(1, 0))
	for item in ["prism", "prism", "lens", "frame"]:
		sim7.feed(Vector2i(0, 0), item)
	_run(sim7, 15.0)
	_check(int(got.get("sunseed", 0)) == 1, "synthesizer makes a SUNSEED straight into a neighbouring hub")

	# --- 9. belts pointing at each other deadlock instead of swapping
	var sim8 = Sim.new()
	sim8.make("belt", Vector2i(0, 0), 0)
	sim8.make("belt", Vector2i(1, 0), 3)
	sim8.at(Vector2i(0, 0)).items.append(["plate", 0.0])
	_run(sim8, 3.0)
	_check(sim8.at(Vector2i(0, 0)).items.size() == 1, "head-to-head belts hold their items")

	# --- 10. save / load / network state round trip
	var saved: Array = sim3.to_save()
	var sim9 = Sim.new()
	sim9.load_save(saved)
	_check(sim9.buildings.size() == sim3.buildings.size() - 1, "save/load keeps every building except the hub")
	var st: Dictionary = sim4.pack_state()
	var mirror = Sim.new()
	for e in sim4.full_list():
		mirror.make(e[1], Vector2i(e[2], e[3]), e[4], e[0])
	mirror.unpack_state(JSON.parse_string(JSON.stringify(st)))
	_check(mirror.at(Vector2i(0, 0)).st == Sim.St.FLOODED and mirror.supply == sim4.supply, "client mirror matches host state")

	# --- passing belts: a belt running beside a drill (not straight away from it) gets nothing
	var simp = Sim.new()
	simp.deposit_at = func(c): return "ferrite" if c == Vector2i(0, 0) else ""
	simp.make("solar", Vector2i(9, 9))
	simp.make("drill", Vector2i(0, 0))
	simp.make("belt", Vector2i(1, 0), 2)           # mid-line belt passing the drill...
	simp.make("belt", Vector2i(1, 1), 2)           # ...fed by this one
	_run(simp, 8.0)
	_check(simp.at(Vector2i(1, 0)).items.is_empty() and simp.at(Vector2i(0, 0)).out.size() >= 2, "belt passing a drill mid-line picks nothing up")
	simp.make("belt", Vector2i(-1, 0), 4)          # a line leading diagonally away from the drill
	_run(simp, 3.0)
	_check(not simp.at(Vector2i(-1, 0)).items.is_empty(), "belt leading away from a drill takes its output")
	var simm = Sim.new()
	simm.deposit_at = func(c): return "ferrite" if c == Vector2i(0, 0) else ""
	simm.make("solar", Vector2i(9, 9))
	simm.make("drill", Vector2i(0, 0))
	simm.make("belt", Vector2i(1, 0), 0)           # straight away from the drill...
	simm.make("belt", Vector2i(1, 1), 2)           # ...with another line merging into it
	_run(simm, 4.0)
	_check(not simm.at(Vector2i(1, 0)).items.is_empty(), "merging into a drill's output belt keeps the drill outputting")

	# --- jam: the wrong item at the end of a belt makes the machine say so
	var simj = Sim.new()
	simj.make("solar", Vector2i(9, 9))
	simj.make("belt", Vector2i(-1, 0), 0)
	simj.make("smelter", Vector2i(0, 0))
	simj.at(Vector2i(-1, 0)).items.append(["silica", 0.9])
	_run(simj, 1.0)
	_check(simj.at(Vector2i(0, 0)).st == Sim.St.JAMMED, "silica stuck on a smelter's input belt -> JAMMED")
	simj.at(Vector2i(-1, 0)).items.clear()
	_run(simj, 0.5)
	_check(simj.at(Vector2i(0, 0)).st == Sim.St.STARVED, "cleared belt -> back to STARVED")

	# --- the whole Umbra chain, ore to SUNSEED, under the "belts leading away" rule
	var simc = Sim.new()
	var got_c := {}
	var ores := { Vector2i(-9, 0): "ferrite", Vector2i(-6, 3): "ferrite", Vector2i(6, 3): "silica", Vector2i(0, -6): "lumen", Vector2i(1, -6): "lumen" }
	simc.deposit_at = func(c): return ores.get(c, "")
	simc.on_hub = func(i): got_c[i] = int(got_c.get(i, 0)) + 1
	for k in 14:
		simc.make("solar", Vector2i(30 + k * 2, 30))
	simc.make("synth", Vector2i(0, 0))
	simc.make("hub", Vector2i(1, 0))
	# frame line from the west: drill -> smelter -> press -> synth
	simc.make("drill", Vector2i(-9, 0))
	simc.make("belt", Vector2i(-8, 0), 0)
	simc.make("belt", Vector2i(-7, 0), 0)
	simc.make("smelter", Vector2i(-6, 0))
	simc.make("belt", Vector2i(-5, 0), 0)
	simc.make("belt", Vector2i(-4, 0), 0)
	simc.make("press", Vector2i(-3, 0))
	simc.make("belt", Vector2i(-2, 0), 0)
	simc.make("belt", Vector2i(-1, 0), 0)
	# prism line from the north: 2 lumen drills -> refinery -> synth
	simc.make("drill", Vector2i(0, -6))
	simc.make("drill", Vector2i(1, -6))
	simc.make("belt", Vector2i(1, -5), 3)           # second drill's belt merges west...
	simc.make("belt", Vector2i(0, -5), 5)           # ...into the main lumen line
	simc.make("belt", Vector2i(0, -4), 5)
	simc.make("refinery", Vector2i(0, -3))
	simc.make("belt", Vector2i(0, -2), 5)
	simc.make("belt", Vector2i(0, -1), 5)
	# lens line from the south: plate (west) + glass (east) -> grinder -> synth
	simc.make("drill", Vector2i(-6, 3))
	simc.make("belt", Vector2i(-5, 3), 0)
	simc.make("belt", Vector2i(-4, 3), 0)
	simc.make("smelter", Vector2i(-3, 3))
	simc.make("belt", Vector2i(-2, 3), 0)
	simc.make("belt", Vector2i(-1, 3), 0)
	simc.make("drill", Vector2i(6, 3))
	simc.make("belt", Vector2i(5, 3), 3)
	simc.make("belt", Vector2i(4, 3), 3)
	simc.make("kiln", Vector2i(3, 3))
	simc.make("belt", Vector2i(2, 3), 3)
	simc.make("belt", Vector2i(1, 3), 3)
	simc.make("grinder", Vector2i(0, 3))
	simc.make("belt", Vector2i(0, 2), 2)
	simc.make("belt", Vector2i(0, 1), 2)
	_run(simc, 150.0)
	_check(int(got_c.get("sunseed", 0)) >= 2, "full chain: ore -> plate/glass/lumen -> frame/lens/prism -> %d SUNSEED(s) in 150 s" % int(got_c.get("sunseed", 0)))
	var junk := 0
	for k in got_c:
		if k != "sunseed":
			junk += int(got_c[k])
	_check(junk == 0, "full chain: nothing but sunseeds reached the hub (%s)" % [got_c])
	var jammed := []
	for c in simc.buildings:
		if simc.buildings[c].st == Sim.St.JAMMED:
			jammed.append(simc.buildings[c].type)
	_check(jammed.is_empty(), "full chain: no machine jammed by a stray item %s" % [jammed])

	print("RESULT: %s (%d failures)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(1 if _fails > 0 else 0)
