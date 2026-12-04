# Last Light: three story directions for the last day

**Where the story is today.** The game tells its story through:
- the menu tagline ("The sun is dying. The tide is rising."),
- one line per planet on the star map,
- coach tips,
- a victory screen.

There is no intro, no characters and no story beats in between. Judges play for 30 minutes, so they mostly see gameplay with no reason to care.
Each idea below adds a story you can **see in the first 2 minutes**, keeps paying off on every planet, and lands an ending.
Each is about **8-10 hours** of build, which leaves time for playtest fixes, the Mac check and a final bug pass before Sat 11:59 pm AEDT.

All three share the same delivery tools, so the rest of each plan is mostly writing and content:
- **Intro sequence:** about 30 s, skippable, drawn in the same flat art style as the menu backdrop. It shows on a new game only.
- **Radio box:** a portrait, a name and typed-out text, in a corner of the HUD. It is shown to **both** players at once and never pauses play.
- **Story beats:** events that fire the first time something happens (first landing on a planet, first tide, first shield segment ...). The host sends them, and they are saved so they never repeat.

---

## Story 1: "The Ship Remembers": a companion and the crews who came before

**Premise.** Your wrecked ship has an onboard AI, **WREN**. It is dry, worried, and fond of you both, and it's your mission voice.
As you repair the ship, WREN's memory comes back in pieces. You learn you aren't the first crew: three earlier crews were sent to the same worlds and never came home.
Their **black boxes** lie half-sunk on Cinder, Glacis and Mire. Each one plays a short, increasingly desperate log, and each holds the plan for the next part of the shield.
The last box reveals that the third crew got the shield almost finished, then lost it to a flare while one of them waited too long for the other.
WREN begs you not to repeat that.

**How it plays.**
- **Intro:** the crash on Earth. WREN boots up ("...two life signs. Good. I was worried I'd be talking to myself."), sees the rising sea, and gives the plan in three sentences.
- **WREN reacts** to what you do. About 40 short lines, each firing once:
  - your first tide ("That water is not supposed to be there.");
  - low oxygen;
  - when one of you is caught ("I've got their suit beacon... it's fine. It's fine.");
  - each repair, each planet unlock, shield segments 1, 6 and 11.
- **Black box on each planet:** a glowing beacon in the low ground, so the tide threatens it.
  - You carry it back to the ship like a resource; lose it and it respawns next run.
  - On Earth it plays a 4-6 line log in the radio box, with the old crew's portraits.
  - It unlocks that planet's later shield segments, so the story and the progress are linked.
- **Ending:** when the last segment is placed, WREN reads the final entry from the lost crew's captain. The sun dims to gold, and WREN says it can finally rest. Credits roll over the healed menu backdrop.

**Why it's strong.**
- It's the clearest story for a 30-minute judge: one voice that's always there, and a mystery that grows on every planet.
- A companion who reacts to the tide and oxygen makes the core mechanics feel like part of the story (theme, 10 points).
- WREN's commentary on near-misses makes runs funnier and tenser (enjoyment, 20 points).

**Build plan (about 9 h).**

| Step | Work | Hours |
|---|---|---|
| 1 | Story system: beat triggers, the radio box UI with a portrait and typing sound, network sync, save | 2 |
| 2 | Intro sequence (crash, WREN boots, the plan), skippable, new games only | 2 |
| 3 | Write the script: WREN's ~40 reaction lines plus the 3 black-box logs | 1.5 |
| 4 | Black-box carryable on Cinder, Glacis and Mire, logs played on return, gating later shield segments | 2 |
| 5 | Ending sequence, credits, Logbook "Story" page, autotests | 1.5 |

---

## Story 2: "Refuge": the survivors you bring home

**Premise.** Earth isn't empty: the rising seas scattered the last few people across the system.
On each world one survivor is holed up somewhere the tide is about to reach:
- **Ash**, a miner on Cinder;
- **Juno**, a hydrologist on Glacis;
- **Pip**, a kid botanist on Mire.

Rescue them and they come back to Earth and settle on your base. Each one **runs a station**, gives the base new life, and asks a favour that sends you back out.
By the end, the shield isn't only about saving a planet: it's about the small town you built on the last dry ground.

**How it plays.**
- **Intro:** the two of you look over a flooded Earth. A distress call crackles in from Cinder, and the hook is "someone's still out there".
- **Rescue run:** the survivor's position shows on the map. Reach them, and they follow the nearest player at walking pace.
  The tide is the threat: get them to the pad before it floods. If they're caught, they're washed back to their shelter and you try again next run; there's no permadeath.
  It's a natural moment for two players: one escorts, one clears the way.
- **Settlement:**
  - Each rescued survivor appears on Earth with their own little house tile, which raises the base and makes Earth visibly busier.
  - Ash takes over the Workshop and gives a discount.
  - Juno reads the tides and adds a 5 s earlier warning.
  - Pip grows oxygen plants, so expeditions start with a bigger tank.
  - Each has a few lines of dialogue that change as the shield grows.
- **Favours:** one small request each, such as "bring me 5 crystal from Mire". Each gives a cosmetic and a story line.
- **Ending:** the shield closes. All four of you watch the sun cool from the shore, and the survivors each say a closing line. A "town" picture shows everyone you saved.

**Why it's strong.**
- It has the strongest emotional hook: real faces to save.
- The escort is a new co-op moment (multiplayer, 15 points).
- The growing settlement shows progress at a glance (progression, 10 points).
- Survivors' perks turn the story into upgrades, so it feeds the core loop.

**Build plan (about 10 h).**

| Step | Work | Hours |
|---|---|---|
| 1 | Story system and radio box (as in Story 1) | 2 |
| 2 | Intro sequence with the distress call | 1.5 |
| 3 | Survivor NPC: built from the avatar model in their own colours, follow/escort on the host, tide-caught reset, sync | 2.5 |
| 4 | Rescue placement on 3 planets; Earth settlement tiles, houses and idle animation; station perks | 2 |
| 5 | Dialogue and favours writing, ending and town picture, autotests | 2 |

---

## Story 3: "The Star That Sleeps": a mystery with two endings

**Premise.** Everyone assumes the sun is simply dying. But the shield pieces you build aren't your design: they're copied from **ancient alien ruins** found half-flooded on every world.
Each ruin holds a mural, and together they tell the truth. The sun isn't dying, it's **waking**. A long-gone civilisation, the Wardens, built the shield to keep it asleep, and the rising tides are its first breaths.
At the end, the crew must **vote**:
- **Seal it.** Finish the shield, save the worlds, and the sun sleeps for another age.
- **Wake it.** Open the shield and let the star become something new. It is a strange, beautiful ending that drowns the old worlds and births a new one.

Both players have to agree, so the final choice is the game's biggest "decide together" moment.

**How it plays.**
- **Intro:** a short mission brief from Earth Control, followed by a static-filled transmission in an unknown language that nobody can explain.
- **Ruins:** a ruin on each planet, with a **two-person puzzle door**: two pressure plates far apart, which both players must stand on before the tide covers them.
  Inside is a mural shown as a full-screen painted panel with one line of translated text, plus a glyph that counts toward decoding.
  The more glyphs you have, the more of the alien transmission plays in plain words.
- **Echoes:** as the shield grows, the sun's "breathing" pulses in sync with the tide, a subtle sound and visual, and the transmission gets clearer.
- **Two endings** behind the final vote, each with its own short sequence and closing card. The Logbook tracks "Endings seen: 1/2", which gives judges a reason to talk about what they chose.

**Why it's strong.**
- It's the most original of the three (originality, 20 points), with a twist judges will remember.
- The puzzle doors are true co-op.
- Two endings help replayability (10 points).
- It recasts the theme itself: the rising tide is the sun waking up.
- **Risk:** the twist only lands for players who reach the end, so the murals have to be intriguing on their own.

**Build plan (about 10 h).**

| Step | Work | Hours |
|---|---|---|
| 1 | Story system and radio box (as in Story 1) | 2 |
| 2 | Intro sequence and the "unknown transmission" audio and text effect | 1.5 |
| 3 | Ruin structure on 3 planets, two-plate puzzle door (host checks both plates), mural panels (flat painted art in code) | 3 |
| 4 | Glyph decoding, the sun breathing in sync with the tide | 1.5 |
| 5 | Final vote, two ending sequences, Logbook endings, autotests | 2 |

---

## Comparison

| | Story 1 "The Ship Remembers" | Story 2 "Refuge" | Story 3 "The Star That Sleeps" |
|---|---|---|---|
| Visible in first 2 min | WREN talks from the crash onward | Distress call, then a rescue on the first trip | Intro transmission, but ruins start on planet 2 |
| Main feeling | Warm, funny, tense | Hopeful, protective | Mysterious, epic |
| New co-op moment | Carrying black boxes | Escorting survivors | Two-plate puzzle doors |
| Strongest rubric gain | Enjoyment, theme | Multiplayer, progression | Originality, replayability |
| Risk | Lowest | Medium (escort AI over the network) | Medium (the payoff is late) |
| Build time | ~9 h | ~10 h | ~10 h |

## Recommendation

**Story 1, "The Ship Remembers".**
- WREN gives judges a character and a voice from the first second, and reacts to everything they do for the whole 30 minutes.
- The lost-crew mystery builds steadily, and it is the safest to build in a day.

If it lands early, Story 3's **two-plate ruin doors** could be added as the place where the black boxes are kept, which adds co-op depth without the second ending.

Reply with **1, 2 or 3**, or a mix ("1 with the ruin doors").
