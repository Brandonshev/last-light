class_name FactorySim
extends RefCounted
## Umbra factory rules, with no visuals or networking (so it can be unit tested).
## The HOST ticks it; clients only mirror its state.
##
## Buildings sit on hex cells. A belt points one way (dir = index into Hex.DIRS).
##  - A belt pointing INTO a building feeds it.
##  - A building drops its output onto a neighbouring belt that leads AWAY from it (the
##    belt's next tile is further from the building). Belts running past alongside it, or
##    pointing into it, never pick up its output.
##    (or straight into a neighbouring hub).
## Power is one shared grid: if demand beats supply, every machine slows down.

enum St { IDLE, WORKING, FLOODED, NO_POWER, BLOCKED, STARVED, NO_ORE, JAMMED }

## Item <-> small integer for compact network messages.
const CODES := ["ferrite", "silica", "helium", "lumen", "plate", "glass", "frame", "lens", "prism", "sunseed"]

var buildings := {}          ## Vector2i -> building Dictionary
var by_id := {}              ## id -> Vector2i
var is_flooded: Callable     ## (Vector2i) -> bool
var deposit_at: Callable     ## (Vector2i) -> String ("" = no deposit)
var on_hub: Callable         ## (String item) -> void
var supply := 0.0
var demand := 0.0
var ratio := 1.0
var produced := {}           ## item -> made this shift (machines and drills)
var lost := 0                ## items destroyed by the tide this shift
var _next_id := 1


func _init() -> void:
	is_flooded = func(_c): return false
	deposit_at = func(_c): return ""
	on_hub = func(_i): pass


# ============================================================== editing

func make(type: String, cell: Vector2i, dir := 0, id := 0) -> Dictionary:
	if id <= 0:
		id = _next_id
	_next_id = maxi(_next_id, id + 1)
	var b := { "id": id, "type": type, "cell": cell, "dir": dir, "items": [], "inbuf": {}, "out": [],
		"prog": 0.0, "oc": 0, "fuel": 0.0, "rr": 0, "st": St.IDLE }
	buildings[cell] = b
	by_id[id] = cell
	return b


func remove(cell: Vector2i) -> Dictionary:
	var b: Dictionary = buildings.get(cell, {})
	if b.is_empty():
		return {}
	buildings.erase(cell)
	by_id.erase(b.id)
	return b


func at(cell: Vector2i) -> Dictionary:
	return buildings.get(cell, {})


func get_by_id(id: int) -> Dictionary:
	return buildings.get(by_id.get(id, Vector2i(9999, 9999)), {})


## The cell a belt (or anything with a dir) points at.
static func ahead(b: Dictionary) -> Vector2i:
	return b.cell + Hex.DIRS[int(b.dir) % 6]


## Direction index from a to its neighbour b (-1 if not neighbours).
static func dir_to(a: Vector2i, b: Vector2i) -> int:
	return Hex.DIRS.find(b - a)


func speed_mult(b: Dictionary) -> float:
	return 1.0 + FactoryData.OC_SPEED * int(b.oc)


func power_draw(b: Dictionary) -> float:
	return float(FactoryData.spec(b.type).get("power", 0)) * (1.0 + FactoryData.OC_POWER * int(b.oc))


## Hand-feeding (a player walks up with a full pack). True if taken.
func feed(cell: Vector2i, item: String) -> bool:
	var b := at(cell)
	if b.is_empty() or b.type == "belt" or is_flooded.call(cell):
		return false
	if not FactoryData.accepts(b, item):
		return false
	if b.type == "hub":
		on_hub.call(item)
	else:
		b.inbuf[item] = int(b.inbuf.get(item, 0)) + 1
	return true


# ============================================================== simulation

func tick(dt: float) -> void:
	# 1) Power: supply from panels and fuelled generators, demand from machines with work.
	supply = 0.0
	demand = 0.0
	var workers := []
	for c in buildings:
		var b: Dictionary = buildings[c]
		var s := FactoryData.spec(b.type)
		var wet: bool = is_flooded.call(c)
		match s.kind:
			"solar":
				b.st = St.FLOODED if wet else St.WORKING
				if not wet:
					supply += float(s.gen)
			"generator":
				if wet:
					b.st = St.FLOODED
					continue
				if b.fuel <= 0.0 and int(b.inbuf.get(s.fuel, 0)) > 0:
					b.inbuf[s.fuel] = int(b.inbuf[s.fuel]) - 1
					b.fuel = float(s.burn)
				if b.fuel > 0.0:
					b.fuel = maxf(0.0, b.fuel - dt)
					supply += float(s.gen)
					b.st = St.WORKING
				else:
					b.st = St.JAMMED if b.get("jam", false) else St.STARVED
			"drill":
				if wet:
					b.st = St.FLOODED
				elif deposit_at.call(c) == "":
					b.st = St.NO_ORE
				elif b.out.size() >= FactoryData.OUT_CAP:
					b.st = St.BLOCKED
				else:
					workers.append(b)
			"machine":
				if wet:
					b.st = St.FLOODED
				elif b.out.size() >= FactoryData.OUT_CAP:
					b.st = St.BLOCKED
				elif not _has_inputs(b, s.recipe):
					# A belt holding an item this machine never takes jams its input.
					b.st = St.JAMMED if b.get("jam", false) else St.STARVED
				else:
					workers.append(b)
	for b in workers:
		demand += power_draw(b)
	ratio = 1.0 if demand <= 0.0 else clampf(supply / demand, 0.0, 1.0)
	# 2) Work.
	for b in workers:
		var s := FactoryData.spec(b.type)
		if ratio < 0.02:
			b.st = St.NO_POWER
			continue
		b.st = St.WORKING if ratio > 0.99 else St.NO_POWER
		var t: float = s.time if s.kind == "drill" else s.recipe.time
		b.prog += dt * ratio * speed_mult(b) / t
		if b.prog >= 1.0:
			b.prog -= 1.0
			var item: String
			if s.kind == "drill":
				item = deposit_at.call(b.cell)
			else:
				for k in s.recipe.in:
					b.inbuf[k] = int(b.inbuf.get(k, 0)) - int(s.recipe.in[k])
				item = s.recipe.out
				b.prog = 0.0
			b.out.append(item)
			produced[item] = int(produced.get(item, 0)) + 1
	# 3) Buildings push finished items out.
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.out.is_empty() or is_flooded.call(c):
			continue
		_push_out(b)
	# 4) Belts move.
	for c in buildings:
		buildings[c].erase("jam")
	var spacing := 1.0 / FactoryData.BELT_SLOTS
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.type != "belt":
			continue
		if is_flooded.call(c):
			lost += b.items.size()
			b.items.clear()
			b.st = St.FLOODED
			continue
		b.st = St.IDLE if b.items.is_empty() else St.WORKING
		var limit := 1.0
		for e in b.items:
			e[1] = minf(float(e[1]) + dt * FactoryData.BELT_SPEED, limit)
			limit = float(e[1]) - spacing
		if not b.items.is_empty() and float(b.items[0][1]) >= 1.0:
			if _hand_over(b, b.items[0][0]):
				b.items.pop_front()
			else:
				b.st = St.BLOCKED
				_mark_jam(at(ahead(b)), b.items[0][0])


func _mark_jam(t: Dictionary, item: String) -> void:
	if t.is_empty():
		return
	var s := FactoryData.spec(t.type)
	if s.get("kind", "") == "machine" and not s.recipe.in.has(item):
		t["jam"] = true
	elif s.get("kind", "") == "generator" and item != s.fuel:
		t["jam"] = true


func _has_inputs(b: Dictionary, recipe: Dictionary) -> bool:
	for k in recipe.in:
		if int(b.inbuf.get(k, 0)) < int(recipe.in[k]):
			return false
	return true


## A belt's front item tries to leave onto whatever it points at.
func _hand_over(belt: Dictionary, item: String) -> bool:
	var tc := ahead(belt)
	var t := at(tc)
	if t.is_empty() or is_flooded.call(tc):
		return false
	if t.type == "belt":
		# Two belts pointing at each other never pass items.
		if ahead(t) == belt.cell:
			return false
		return _belt_take(t, item)
	return feed(tc, item)


func _belt_take(belt: Dictionary, item: String) -> bool:
	var spacing := 1.0 / FactoryData.BELT_SLOTS
	if not belt.items.is_empty() and float(belt.items[-1][1]) < spacing:
		return false
	belt.items.append([item, 0.0])
	return true


func _push_out(b: Dictionary) -> void:
	for k in 6:
		var d := (int(b.rr) + k) % 6
		var nc: Vector2i = b.cell + Hex.DIRS[d]
		var n := at(nc)
		if n.is_empty() or is_flooded.call(nc):
			continue
		var ok := false
		if n.type == "belt" and Hex.distance(ahead(n), b.cell) == 2:
			ok = _belt_take(n, b.out[0])
		elif n.type == "hub":
			on_hub.call(b.out[0])
			ok = true
		if ok:
			b.out.pop_front()
			b.rr = (d + 1) % 6
			return


# ============================================================== save / sync

func to_save() -> Array:
	var out := []
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.type == "hub":
			continue
		out.append([b.type, c.x, c.y, b.dir, b.oc, b.inbuf, b.out, snappedf(b.fuel, 0.1), b.items])
	return out


func load_save(list: Array) -> void:
	for e in list:
		var b := make(str(e[0]), Vector2i(int(e[1]), int(e[2])), int(e[3]))
		b.oc = int(e[4])
		for k in e[5]:
			b.inbuf[str(k)] = int(e[5][k])
		for i in e[6]:
			b.out.append(str(i))
		b.fuel = float(e[7])
		for it in e[8]:
			b.items.append([str(it[0]), float(it[1])])


## Every building, for a joining client (ids included so later updates line up).
func full_list() -> Array:
	var out := []
	for c in buildings:
		var b: Dictionary = buildings[c]
		out.append([b.id, b.type, c.x, c.y, b.dir, b.oc])
	return out


## Compact live state (5 Hz): power, machine progress/status, belt contents.
func pack_state() -> Dictionary:
	var m := []
	var belts := []
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.type == "belt":
			if b.items.is_empty() and b.st != St.FLOODED:
				continue
			var row := [b.id]
			for e in b.items:
				row.append(CODES.find(e[0]))
				row.append(snappedf(float(e[1]), 0.01))
			belts.append(row)
		elif b.type != "hub":
			m.append([b.id, snappedf(b.prog, 0.01), b.st, b.out.size(), snappedf(b.fuel, 0.1), _inbuf_codes(b)])
	return { "pw": [supply, demand], "m": m, "b": belts }


func _inbuf_codes(b: Dictionary) -> Array:
	var a := []
	for k in b.inbuf:
		if int(b.inbuf[k]) > 0:
			a.append(CODES.find(k))
			a.append(int(b.inbuf[k]))
	return a


func unpack_state(d: Dictionary) -> void:
	supply = float(d.pw[0])
	demand = float(d.pw[1])
	ratio = 1.0 if demand <= 0.0 else clampf(supply / demand, 0.0, 1.0)
	var seen := {}
	for row in d.b:
		var b := get_by_id(int(row[0]))
		if b.is_empty():
			continue
		seen[b.id] = true
		b.items.clear()
		var i := 1
		while i + 1 < row.size():
			b.items.append([CODES[int(row[i])], float(row[i + 1])])
			i += 2
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.type == "belt" and not seen.has(b.id):
			b.items.clear()
	for row in d.m:
		var b := get_by_id(int(row[0]))
		if b.is_empty():
			continue
		b.prog = float(row[1])
		b.st = int(row[2])
		b.out.resize(int(row[3]))
		b.out.fill("")
		b.fuel = float(row[4])
		b.inbuf.clear()
		var j := 0
		while j + 1 < row[5].size():
			b.inbuf[CODES[int(row[5][j])]] = int(row[5][j + 1])
			j += 2


## Clients: slide belt items between updates so motion stays smooth.
func extrapolate(dt: float) -> void:
	var spacing := 1.0 / FactoryData.BELT_SLOTS
	for c in buildings:
		var b: Dictionary = buildings[c]
		if b.type != "belt" or b.items.is_empty():
			continue
		var limit := 1.0
		for e in b.items:
			e[1] = minf(float(e[1]) + dt * FactoryData.BELT_SPEED, limit)
			limit = float(e[1]) - spacing
