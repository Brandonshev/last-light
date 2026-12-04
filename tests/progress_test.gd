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
	game.risky = { "drills": true, "cargo": true, "sail": true, "pumps": true }
	_check(game.pack_capacity == 28, "heavy cargo doubles the backpack (28)")
	_check(is_equal_approx(U.harvest_mult(), 2.5), "overclocked drills double harvest speed")
	_check(is_equal_approx(U.oxygen_drain_mult(), 1.3), "drills drain oxygen 30% faster")
	_check(is_equal_approx(U.move_mult(), 1.3 * 0.8), "heavy cargo slows walking 20%")
	_check(is_equal_approx(U.oxygen_max(), 125.0 * 0.75), "tide pumps cut max oxygen 25%")
	_check(is_equal_approx(U.tide_speed(), 1.25) and is_equal_approx(U.tide_delay(), 20.0), "sails speed the tide, pumps delay it")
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
	_check(s.world.stations.size() == 3, "earth base has 3 stations")
	# Tide pumps delay the tide by 20 s.
	game.risky = { "pumps": true }
	s.expedition._start()
	s.expedition.elapsed = 15.0
	_check(is_equal_approx(s.expedition.tide_level(15.0), s.world.def.liquid_start_level), "pumps: tide still flat at 15 s")
	s.expedition.reset()
	game.risky = {}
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
	game.bank = { "wood": 99, "stone": 99, "scrap": 99, "gold": 99, "iron": 99, "crystal": 99 }
	for i in 11:
		s._host_buy(me, "shield", "segment")
	_check(game.shield == 11 and not game.completed, "11 segments, not finished yet")
	_check(s.world._shield_tag.text == "SUN SHIELD 11/12", "ship counter reads 11/12")
	s._host_buy(me, "shield", "segment")
	_check(game.shield == 12 and game.completed, "12th segment completes the game")
	await create_timer(5.0).timeout
	_check(s.hud._results.visible, "completion screen shows")
	_check(s.world.liquid_level < 0.0, "earth's tide receded (%.2f)" % s.world.liquid_level)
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
