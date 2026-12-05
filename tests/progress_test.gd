extends SceneTree
## Solo checks for upgrades, risky tech votes, the sun shield ending and saving.
##   godot --path . -s res://tests/progress_test.gd
## Runs as an offline solo host, so a vote needs only this player's Yes.

var _fails := 0
var game: Node
var net: Node
var U


func _initialize() -> void:
	await process_frame
	game = root.get_node("Game")
	net = root.get_node("Net")
	U = load("res://scripts/world/upgrades.gd")
	await _test_effects()
	await _test_station_flow()
	await _test_cosmetics()
	print("RESULT: %s (%d failures)" % ["ALL PASS" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1


func _test_effects() -> void:
	game.reset_progress()
	_check(game.pack_capacity == 8, "base backpack holds 8")
	game.upgrades = { "backpack": 2, "harvest": 1, "move": 3, "tank": 1 }
	_check(game.pack_capacity == 14, "backpack L2 holds 14")
	_check(is_equal_approx(U.harvest_mult(), 1.25), "harvest L1 = 1.25x")
	_check(is_equal_approx(U.move_mult(), 1.3), "move L3 = 1.3x")
	_check(is_equal_approx(U.oxygen_max(), 125.0), "tank L1 = 125")
	game.upgrades = { "backpack": 5, "fortune": 3 }
	_check(game.pack_capacity == 25, "backpack L5 holds 25 (3+3+3+4+4 extra)")
	_check(is_equal_approx(U.yield_bonus(), 0.6), "fortune L3 = +60% items per hit")
	_check(U.next_cost("fortune") == U.NORMAL.fortune.levels[3] and U.max_level("fortune") == 5, "fortune goes to level 5")
	game.upgrades = { "backpack": 2, "harvest": 1, "move": 3, "tank": 1 }
	game.risky = { "drills": true, "cargo": true, "sail": true, "pumps": true }
	_check(game.pack_capacity == 28, "heavy cargo doubles the backpack (28)")
	_check(is_equal_approx(U.harvest_mult(), 2.5), "overclocked drills double harvest speed")
	_check(is_equal_approx(U.oxygen_drain_mult(), 1.3), "drills drain oxygen 30% faster")
	_check(is_equal_approx(U.move_mult(), 1.3 * 0.8), "heavy cargo slows walking 20%")
	_check(is_equal_approx(U.oxygen_max(), 125.0 * 0.75), "tide pumps cut max oxygen 25%")
	_check(is_equal_approx(U.sea_rate(), (1.0 / 900.0) * (1.0 + game.play_time / 2400.0) * (1.0 - 0.85 * game.shield / U.SHIELD_SEGMENTS) * 1.25 * 0.8), "sails speed Earth's sea, pumps slow it")
	game.reset_progress()


func _test_station_flow() -> void:
	game.reset_progress()
	game.ship_parts = { "engine": true, "hull": true, "antenna": true }
	game.unlocked = ["earth", "cinder", "glacis", "mire"]
	game.session_started = true
	var s = load("res://scenes/planet.tscn").instantiate()
	root.add_child(s)
	await process_frame
	s._arrive_t = 0.0
	var me: int = net.my_id
	_check(s.world.stations.size() == 4, "earth base has 4 stations (incl. wardrobe)")
	# Earth's water is the global sea level, not a per-run tide.
	game.sea = 1.5
	s.expedition._start()
	s.expedition.tick(0.1, s.avatars.keys())
	_check(is_equal_approx(s.world.liquid_level, s.world.def.liquid_start_level + 1.5), "earth liquid follows Game.sea")
	s.expedition.reset()
	game.sea = 0.0
	# Workshop: buying spends the bank and raises the level.
	game.bank = { "wood": 6, "stone": 4, "scrap": 0, "gold": 0, "iron": 0, "crystal": 0 }
	s._host_buy(me, "upgrade", "backpack")
	_check(U.level("backpack") == 1 and game.bank.wood == 0 and game.bank.stone == 0, "workshop: backpack L1 bought and paid")
	s._host_buy(me, "upgrade", "backpack")
	_check(U.level("backpack") == 1, "workshop: can't buy L2 without gold")
	# Risky tech: No cancels, Yes installs, timeout cancels, removal works.
	game.bank = { "wood": 20, "stone": 20, "scrap": 20, "gold": 20, "iron": 20, "crystal": 20 }
	s._host_vote_start(me, "drills", "install")
	_check(not s._vote.is_empty() and s.hud.vote_panel.visible, "vote panel opens")
	s._host_vote_cast(me, false)
	_check(not U.has("drills") and s._vote.is_empty(), "a No vote cancels the install")
	_check(game.bank.scrap == 20, "a failed vote costs nothing")
	s._host_vote_start(me, "drills", "install")
	s._host_vote_cast(me, true)
	_check(U.has("drills") and game.bank.scrap == 14 and game.bank.gold == 16, "a unanimous Yes installs and pays")
	_check(s.hud._risky_row.get_child_count() > 0, "HUD shows the risky-tech badge")
	s._host_vote_start(me, "sail", "install")
	s._vote.ends_in = 0.05
	await create_timer(0.3).timeout
	_check(not U.has("sail") and s._vote.is_empty(), "an unanswered vote times out")
	s._host_vote_start(me, "drills", "remove")
	s._host_vote_cast(me, true)
	_check(not U.has("drills"), "a vote can remove risky tech")
	# Shield: 12 segments, then the ending.
	game.bank = { "wood": 99, "stone": 99, "scrap": 99, "gold": 99, "iron": 99, "crystal": 99, "sunseed": 9 }
	for i in 11:
		s._host_buy(me, "shield", "segment")
	_check(game.shield == 11 and not game.completed, "11 segments, not finished yet")
	_check(s.world._shield_tag.text == "SUN SHIELD 11/12", "ship counter reads 11/12")
	s._host_buy(me, "shield", "segment")
	_check(game.shield == 12 and game.completed, "12th segment completes the game")
	await create_timer(5.0).timeout
	_check(s.hud._results.visible, "completion screen shows")
	_check(load("res://scripts/world/upgrades.gd").sea_rate() == 0.0, "a finished shield stops Earth's sea rising")
	s._host_buy(me, "shield", "segment")
	_check(game.shield == 12, "no 13th segment")
	# Saving round-trip.
	game.save_game()
	var before: Dictionary = game.progress_state().duplicate(true)
	game.reset_progress()
	_check(game.shield == 0, "reset clears progress")
	_check(game.load_game(), "save loads")
	_check(game.shield == 12 and game.completed and game.upgrades.get("backpack", 0) == 1, "loaded shield, ending and upgrades")
	_check(game.bank.hash() == before.bank.hash() and game.unlocked == before.unlocked, "loaded bank and planets")
	_check(game.save_summary().contains("COMPLETE"), "menu summary: %s" % game.save_summary())
	s.queue_free()
	await process_frame


func _test_cosmetics() -> void:
	var Cos = load("res://scripts/world/cosmetics.gd")
	var settings: Node = root.get_node("Settings")
	game.reset_progress()
	game.session_started = true
	settings.look_hat = "none"
	settings.look_suit = ""
	var s = load("res://scenes/planet.tscn").instantiate()
	root.add_child(s)
	await process_frame
	var me: int = net.my_id
	var av = s.avatars[me]
	_check(s.world.stations.has("wardrobe") and not s.world.stations.has("workshop"), "wardrobe is open before the ship is repaired")
	_check(game.visited == ["earth"], "landing marks Earth visited")
	_check(game.looks.get(me, {}).get("suit", "") == "ember" and av.hat_id == "none", "default look: Ember suit, no hat")
	s._choose_look("hat", "antenna")
	_check(av.hat_id == "none" and settings.look_hat == "none", "locked hat can't be worn")
	# An expedition that just made it: first haul, close call and deep breath at once.
	s.host_achievements({ "success": true, "items": 4, "time_left": 3.2, "min_o2": 0.7, "unstable": false })
	_check(game.achievements.has("first_haul") and game.achievements.has("close_call") and game.achievements.has("deep_breath"), "expedition achievements awarded")
	_check(s.hud._achieve.visible, "achievement banner shows")
	s.host_achievements({ "success": true, "items": 2, "time_left": 30.0, "min_o2": 0.2 })
	_check(game.achievements.size() == 3, "no double awards")
	s._choose_look("hat", "antenna")
	s._choose_look("suit", "moss")
	_check(av.hat_id == "antenna" and av.suit_id == "moss", "wear the unlocked Antenna hat and Moss suit")
	_check(settings.look_hat == "antenna" and settings.look_suit == "moss", "look saved in settings")
	_check(game.looks[me].hat == "antenna", "host recorded the look for everyone")
	# Stat and state based achievements.
	game.stats["ice_broken"] = 20
	game.stats["banked_gold"] = 500
	game.risky = { "drills": true, "cargo": true, "sail": true, "pumps": true }
	game.upgrades = { "backpack": 5 }
	game.visited = ["earth", "cinder", "glacis", "mire"]
	game.ship_parts = { "engine": true, "hull": true, "antenna": true }
	s.host_achievements({})
	for id in ["icebreaker", "gold_rush", "mad_scientist", "maxed", "explorer", "repair_crew"]:
		_check(game.achievements.has(id), "earned " + id)
	game.risky = {}
	s.world._build_stations()
	# Unstable orbit only after the shield.
	s._host_buy(me, "unstable", "toggle")
	_check(not game.unstable, "unstable orbit locked before the shield is complete")
	game.bank = { "wood": 99, "stone": 99, "scrap": 99, "gold": 99, "iron": 99, "crystal": 99, "sunseed": 9 }
	for i in 12:
		game.bank = { "wood": 99, "stone": 99, "scrap": 99, "gold": 99, "iron": 99, "crystal": 99, "sunseed": 9 }
		s._host_buy(me, "shield", "segment")
	_check(game.completed and game.achievements.has("sunkeeper"), "shield complete earns Sunkeeper")
	s._host_buy(me, "unstable", "toggle")
	_check(game.unstable, "unstable orbit engaged")
	var U = load("res://scripts/world/upgrades.gd")
	_check(is_equal_approx(U.yield_bonus(), 1.0), "unstable: yield +100%")
	# An unstable run: best haul recorded, Orbit breaker earned.
	s.expedition._start()
	game.packs[me] = ["wood", "wood", "stone", "scrap", "wood"]
	s.expedition._finish(true, [me])
	_check(int(game.best_haul.get("earth", 0)) == 5 and s.expedition.results.get("new_best", false), "best haul 5 recorded on Earth")
	_check(game.achievements.has("unstable_run"), "Orbit breaker earned")
	_check(game.achievements.size() == Cos.ACHIEVEMENTS.size(), "all %d achievements earned" % Cos.ACHIEVEMENTS.size())
	var c: Vector2i = Cos.unlock_counts()
	_check(c.x == c.y and c.y == 14, "all 14 cosmetics unlocked (%d/%d)" % [c.x, c.y])
	var pct: float = game.completion_percent()
	_check(absf(pct - 100.0 * (4.0 + 5.0 / 26.0) / 5.0) < 0.01, "completion with 5/26 upgrade levels (got %.1f)" % pct)
	s.hud.logbook.toggle()
	await process_frame
	_check(s.hud.logbook.visible and s.hud.menu_open(), "logbook opens")
	# Save round trip keeps achievements, hauls and the orbit.
	game.save_game()
	game.reset_progress()
	game.load_game()
	_check(game.achievements.size() == Cos.ACHIEVEMENTS.size() and int(game.best_haul.get("earth", 0)) == 5 and game.unstable, "save keeps achievements, hauls, unstable orbit")
	s.queue_free()
	await process_frame
