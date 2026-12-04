# Last Light: balance sheet (v0.6.0)

Target: two new players finish the 12-segment sun shield in **25-30 minutes**.

## 1. Time budget

| Item | Time |
|---|---|
| One expedition (leave pad to launch) | ~2:00 (Earth floods at 2:30, Mire at 1:45) |
| Overhead per run (results, shopping, travel 5 s) | ~0:30 |
| **One run, all in** | **~2:30** |
| Runs in 25-30 min | **10-12** |

## 2. Expected income per run (two new players, no upgrades)

A new pair gathers about 35 items on Earth and about 40 on later planets, where rich low nodes hold more.
Those are cautious numbers. Bots with perfect pathing manage 13+ in 10 seconds, and nodes are not the limit:
Earth alone holds about 100 items and regrows them in 25-35 s.

| Planet | Rich bonus | Main resource / run | Second resource / run | Total / run |
|---|---|---|---|---|
| Earth | +2 | wood ~15 | stone ~12, scrap ~8 | **35** |
| Cinder | +3 | gold ~25 | stone ~15 | **40** |
| Glacis | +4 | iron ~25 | scrap ~15 | **40** |
| Mire | +5 | crystal ~25 | wood ~15 | **40** |

**Planned 11-run route:** Earth ×3, Cinder ×3, Glacis ×3, Mire ×2.

| Resource | Income over the route |
|---|---|
| Wood | 45 (Earth) + 30 (Mire) = **75** |
| Stone | 36 (Earth) + 45 (Cinder) = **81** |
| Scrap | 24 (Earth) + 45 (Glacis) = **69** |
| Gold | **75** |
| Iron | **75** |
| Crystal | **50** |
| **Total** | **~425** |

## 3. Required costs (the critical path)

| Purchase | Wood | Stone | Scrap | Gold | Iron | Crystal | Items |
|---|---|---|---|---|---|---|---|
| Ship repair (Engine, Hull, Antenna) | 11 | 8 | 6 | | | | 25 |
| Unlock Cinder | 6 | 6 | 4 | | | | 16 |
| Unlock Glacis | | 6 | | 10 | | | 16 |
| Unlock Mire | | | | 6 | 10 | | 16 |
| Sun shield, 12 segments (below) | 22 | 29 | 20 | 45 | 48 | 36 | 200 |
| **Required total** | **39** | **49** | **30** | **61** | **58** | **36** | **273** |
| Income (route above) | 75 | 81 | 69 | 75 | 75 | 50 | 425 |
| **Spare for upgrades** | 36 | 32 | 39 | 14 | 17 | 14 | **152** |

About 64% of income is needed to win. The other ~150 items buy roughly 10-12 upgrade levels or risky tech.
Upgrades shorten later runs, which is what keeps the total near 25-30 min rather than 35.

## 4. Sun shield segments

Later segments need off-world materials, so the crew has to keep travelling.

| # | Cost | Items | Running total |
|---|---|---|---|
| 1 | 6 wood, 4 stone | 10 | 10 |
| 2 | 6 wood, 5 scrap | 11 | 21 |
| 3 | 8 stone, 5 scrap | 13 | 34 |
| 4 | 8 gold, 5 stone | 13 | 47 |
| 5 | 10 gold, 6 wood | 16 | 63 |
| 6 | 10 gold, 6 scrap | 16 | 79 |
| 7 | 10 iron, 5 gold | 15 | 94 |
| 8 | 12 iron, 6 stone | 18 | 112 |
| 9 | 12 iron, 6 gold | 18 | 130 |
| 10 | 10 crystal, 6 iron, 4 wood | 20 | 150 |
| 11 | 12 crystal, 6 gold, 4 scrap | 22 | 172 |
| 12 | 14 crystal, 8 iron, 6 stone | 28 | 200 |

## 5. Workshop upgrades (3 levels each, optional)

| Upgrade | Per level | L1 | L2 | L3 |
|---|---|---|---|---|
| Backpack | +3 slots (8 → 17) | 6 wood, 4 stone | 6 gold, 4 scrap | 6 iron, 4 crystal |
| Harvest speed | +25% swing rate | 6 stone, 3 scrap | 6 gold, 4 stone | 6 iron, 4 gold |
| Move speed | +10% | 5 wood, 3 scrap | 5 gold, 5 wood | 5 crystal, 4 iron |
| Oxygen tank | +25% capacity | 5 scrap, 3 stone | 6 iron, 4 scrap | 6 crystal, 4 iron |
| Tide gauge | L1 exact countdown · L2 shows when *your* tile floods · L3 evacuation warning 15 s earlier | 4 scrap, 3 wood | 5 gold, 3 scrap | 5 iron, 3 crystal |

All 15 levels cost 158 items, about what the route leaves spare. A pair can buy most of them, but not all.

## 6. Risky tech (both players must vote Yes within 20 s)

| Tech | Benefit | Drawback | Cost |
|---|---|---|---|
| Overclocked drills | harvest 2× faster | shared oxygen drains 30% faster | 6 scrap, 4 gold |
| Heavy cargo pods | carry 2× | move 20% slower | 8 wood, 4 iron |
| Solar sail harvesters | +50% yield from every node | tide rises 25% faster | 8 gold, 4 scrap |
| Tide pumps | tide starts 20 s later | max oxygen −25% | 8 stone, 4 iron |

Risky tech is the swing factor. Drills plus cargo roughly doubles income per run, at the cost of oxygen and speed.
A crew that takes it well can finish in about 20 minutes; one that takes it badly floods more pads.

## 7. Sanity check against the clock

| Phase | Runs | Clock | What gets bought |
|---|---|---|---|
| Earth | 1-3 | 0:00-7:30 | repair (25), Cinder (16), shield 1-3 (34), backpack L1 |
| Cinder | 4-6 | 7:30-15:00 | Glacis (16), shield 4-6 (45), harvest L1-L2 |
| Glacis | 7-9 | 15:00-22:30 | Mire (16), shield 7-9 (51), oxygen tank L1-L2 |
| Mire | 10-11 | 22:30-27:30 | shield 10-12 (70) |

Shield segments are bought at the console on Earth, so each phase ends with a hop home.
That is 5 s of travel each way, already inside the 0:30 overhead.
