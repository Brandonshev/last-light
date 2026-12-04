# Act 3: Umbra, the factory moon (design)

## Story beat
On the **first flight out of Mire**, whatever course is set, a solar flare hits the ship.
The crew crash-lands on **Umbra**, a dead grey moon with a rising **quicksilver tide**.
The ship's drive is slag, and nothing on the four worlds can rebuild it.
The crew has to build a **factory** that synthesises **Sunseeds**: artificial cores of captured starlight.
Sunseeds repair the **Lumen Drive** so the crew can fly home.
They are also needed for the **last three shield segments**, so the crew must come back and keep the factory running.
Sunseeds can also be slotted into machines to **overclock** them.

## Why it's hard
- **Four tiers.** Raw ore goes through smelters, presses and refineries, then a synthesizer. Every tier needs belts routed correctly.
- **Shared power budget.** Generators burn helium and solar panels are weak. When demand is higher than supply, **every** machine slows down.
- **The tide.** Lumen, the rare ore, only lies in **low craters** that flood mid-shift. Flooded machines stop, and items on flooded belts are destroyed. Players choose where to build and when to retreat.
- **Shared oxygen.** It drains faster here (there's no atmosphere). Building and hauling cost time outside the hab.
- **Low start.** The crash leaves only a little salvage. Everything after that has to be produced.

## Shifts
- Umbra uses the normal expedition loop. Leaving the pad starts a **shift**. The tide rises, the crew retreats to the hab (the ship pad) and holds E to end the shift.
- The factory **keeps all its buildings** between shifts, but it **only runs during a shift**. Sitting safely on the pad produces nothing: the tide is the price of every item.
- Players build within **4 hexes** of where they stand, so building also means walking out.
- At the end of a shift the tide drains.

## Items

| Item | Source |
|---|---|
| ferrite (rust ore) | Nodes and drills, mid ground |
| silica (pale crystal) | Nodes and drills |
| helium (frost) | Nodes and drills, high ground. Generator fuel |
| lumen (glowing ore) | Nodes and drills, **low ground only** |
| plate | Smelter: 2 ferrite, 4 s |
| glass | Kiln: 2 silica, 4 s |
| frame | Press: 2 plate, 6 s |
| lens | Grinder: 1 plate + 1 glass, 6 s |
| prism | Refinery: 3 lumen, 8 s |
| **sunseed** | Synthesizer: 2 prism + 1 lens + 1 frame, 14 s |

## Buildings

| Building | Cost | Power | Notes |
|---|---|---|---|
| Belt | 1 ferrite | 0 | Moves items 1.2 tiles/s, holds 2. Drag to lay a line. Belts may run over ore |
| Drill | 4 plate, 4 ferrite | 6 | Must sit on a deposit. One ore every 3 s |
| Smelter / Kiln | 5 plate, 4 silica | 8 | |
| Press / Grinder | 8 plate, 4 glass | 12 | |
| Refinery | 3 frame, 6 glass | 18 | |
| Synthesizer | 6 frame, 4 lens, 10 plate | 30 | |
| Generator | 6 plate, 2 glass | +40 | Burns 1 helium every 10 s |
| Solar panel | 4 glass, 2 plate | +10 | Always on |

- **Input:** a belt pointing **into** a machine feeds it.
- **Output:** a machine drops its output onto a neighbouring belt that leads **away** from it (the belt's next tile is further from the machine). Belts running past alongside a machine never pick up its output.
- **Jams:** a belt holding an item a machine never takes (e.g. lumen into a Synthesizer) stops dead; the machine shows WRONG ITEM ON BELT. Remove that belt to clear it.
- Players can also hand-feed: walking up to a machine with a full pack loads what it accepts.
- The **Hub** (the stockpile by the ship) accepts any item into the shared bank.
- **Overclock:** spend 1 Sunseed on a machine for +50% speed and +75% power. A machine takes up to 2.
- **Deconstruct:** refunds the full cost.

## Goals
- **Escape:** at the Drive console, install 3 sunseeds, 6 frames and 4 lenses. The star map unlocks and Umbra stays on it.
- **Shield segments 10 / 11 / 12:** these now also cost 1 / 2 / 3 sunseeds.
- **Starting salvage:** 18 plates and 6 glass. That is enough for 2 drills, a smelter and a solar panel, then the crew must make plates.

## Controls (on Umbra)
| Key | Action |
|---|---|
| B | Open or close the build bar |
| 1-9 | Pick a building |
| Left mouse | Place; drag to lay belts |
| R | Rotate the belt direction |
| X | Deconstruct tool |
| O | Overclock tool |
| Right mouse / Esc | Leave build mode |

## Networking
- The host simulates the factory at 10 Hz.
- Building, removing, rotating and overclocking are client **requests**. The host validates them and broadcasts the change.
- The host sends a compact factory state at 5 Hz: items on belts, machine progress, power. Clients move belt items forward between updates.
- The full factory goes in the join snapshot and the save.
