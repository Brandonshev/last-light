# Last Light v1.0.0: hand test script (Windows + Mac)

Two builds are in `export/`:

| File | Use |
|---|---|
| `export/Game A.zip` | **The submission.** Release build. No debug keys. |
| `export/test/Last Light TEST build.zip` | Same game with debug keys, so you can skip ahead. Never submit this one. |

TEST build keys (any player; on a Mac press **fn** + the key):
F6 = +40 of every material · F7 = repair the ship · F8 = repair + unlock all planets · F9 = tide +20 s · F10 = oxygen to 5% · F11 = this window keeps holding E (for two windows on one keyboard).

Both builds share one save per machine. The save lives on the **host**:
- Windows: `%APPDATA%\Godot\app_userdata\Last Light\last_light_save.json`
- Mac: `~/Library/Application Support/Godot/app_userdata/Last Light/last_light_save.json`

Before starting, delete that file on both machines so you start fresh (or rename it to keep it).

Tick each box. Write down anything odd, with **which machine** and **roughly when**.

---

## Solo test on one Windows PC (two windows, TEST build)

Only the window you last clicked takes your keys, so always click a window before playing in it.

**Set up**
1. Open `last-light\export\test`, right-click **Last Light TEST build.zip** → **Extract All** → **Extract**.
2. `Win + R` → `%APPDATA%\Godot\app_userdata\Last Light` → rename `last_light_save.json` to `old_save.json`.
3. In the extracted folder, double-click **Last Light.exe** (if a blue box appears: **More info → Run anyway**). Do it again so there are **two windows**. Put them side by side.

**Join**
4. **Left:** type `A` → **Host**. Note the 4-letter code.
5. **Right:** type `B` → type the code in lower case → **Join**.
6. **Left:** **Start**. ✅ Both astronauts appear on Earth, in different colours.

**Harvest, oxygen, launch**
7. **Left:** walk into trees and rocks. ✅ Items stack on your back; the right window shows A moving.
8. **Left:** carry them to the stockpile. ✅ The bank goes up in both windows.
9. ✅ The oxygen bar (top) matches in both windows. A blue canister refills it.
10. **Right:** walk B onto the ship pad → press **F11** ("auto-hold E ON").
11. **Left:** walk A onto the pad → **hold E**. ✅ The ship launches; results show in both windows.

**Tide loss**
12. Next run. **Right:** press **F11** to turn auto-hold off, harvest a few items, stay out.
13. **Left:** press **F9** a few times. ✅ The tide catches B; results show B's items as **Lost**.

**Repair and vote**
14. **Left:** press **F7** (repair), then **F6** (materials).
15. **Left:** at the Risky Tech bench press **E** and propose one. **Right:** press **N** → ✅ refused. Propose again, **Y** in both → ✅ installed, HUD shows RISKY TECH.

**Every planet**
16. **Left:** **F8** → **M** → pick **Cinder**. **Right:** **Y**.
17. Do a quick run, launch (F11 on the right). ✅ Lava and geysers look the same in both windows.
18. Repeat for **Glacis**, **Mire**, then **Earth**.

**Shield**
19. **Left:** **F6** → Shield Console → **E** to build a segment. ✅ A panel appears around the sun in both windows.

**Disconnect and save**
20. During a run, close the **right** window. ✅ Left says "B left - the room stays open for them".
21. Open the game again, type `B` and the same code → **Join**. ✅ B is back in the game.
22. Close the **left** window. ✅ The right window goes back to the menu, no freeze.
23. Open the game, type `A` → **Host**. ✅ **Continue** is offered and progress is there.

**Release build (2 minutes)**
24. In `export`, extract **Game A.zip**. Open its **Last Light.exe** twice.
25. Host and join as before, press **F6**. ✅ Nothing happens (no cheat keys in the real game).

**Report:** for each problem, the step number, which window, what you expected, what happened. Or "no issues".

---

## Two machines (Windows + Mac)

## 0. Mac install (release build, `Game A.zip`)

- [ ] Copy `Game A.zip` to the Mac (AirDrop, USB or download; a download is the realistic judge case).
- [ ] Double-click to unzip. You get `Last Light.app`, `Last Light.exe` and `README.txt`.
- [ ] Drag `Last Light.app` to Applications. Follow README's "Opening the game on macOS" section exactly, as a judge would.
      Note which route worked (right-click Open / Open Anyway / xattr) and your macOS version and chip (M1/M2/Intel).
- [ ] The app icon (sun, shield, tide) shows in Finder and the Dock.
- [ ] The boot splash shows, then the menu with the logo and **v1.0.0** in the bottom-right.
- [ ] If asked to allow incoming network connections, click Allow.
- [ ] Settings: toggle Fullscreen on/off and Quality High/Low. Music and volume sliders work.

## 1. Windows host + Mac guest, through the relay (release build)

**Join**
- [ ] Windows: type a name, **Host**. A 4-letter code appears.
- [ ] Mac: type a different name, type the code (try it lower-case), **Join**. Both names appear in the lobby on both screens.
- [ ] Windows: **Start**. Both land on Earth next to the wrecked ship, each in a different suit colour.

**Harvest and bank**
- [ ] Both walk into trees and rocks: tools swing, items stack on your back, both screens show the other moving smoothly.
- [ ] Carry items to the STOCKPILE: the bank numbers go up on **both** screens.
- [ ] Q drops a marker the other player can see.

**Oxygen (shared)**
- [ ] The oxygen bar drains while either player is out and is the same on both screens.
- [ ] Pick up a blue canister: the shared bar refills on both screens.

**Tide escape**
- [ ] Watch the tide gauge. When it starts rising, both stand on the ship pad and **hold E** together: launch succeeds and the results screen shows on both.
- [ ] Next run, the guest (Mac) deliberately stays out with items in the pack: the tide catches them, the results show those items as **Lost** on both screens.

**Repair and vote**
- [ ] Bank enough to repair the Engine, Hull and Antenna (glowing markers by the ship). About 2-3 runs.
- [ ] After repair, the Workshop, Risky Tech bench and Shield Console appear. Buy one Workshop upgrade.
- [ ] At the Risky Tech bench, propose a risky tech. Both see the vote. **Mac votes N**: it is refused on both screens. Propose again, **both Y**: it installs, and its drawback shows on the HUD (RISKY TECH row). Remove it again.

> Release-build check done. For the rest, both quit and switch to the **TEST build** (same save, it carries on).

## 2. Windows host + Mac guest, continued (TEST build)

**Save and continue**
- [ ] Windows: Host → the lobby offers **Continue**. Mac joins with the new code. Continue: the bank, repairs and upgrade are all still there.

**Travel to each planet**
- [ ] Press F8 (unlock) and F6 (+40 materials) a couple of times.
- [ ] Press M for the star map. Windows proposes **Cinder**; Mac sees the proposal and presses Y. Both travel.
- [ ] Cinder: lava tide and geysers. Harvest gold, launch together.
- [ ] Repeat for **Glacis** (meltwater, cracking ice) and **Mire** (acid tide, spore clouds), then back to **Earth**.
      On each: both screens show the same hazards at the same time, and you can launch successfully.

**Shield segment**
- [ ] On Earth, at the Shield Console, build one shield segment. A new panel appears around the sun on both screens.
- [ ] Optional: F6 several times and build all 12 to see the ending and the victory screen.

**Mid-game disconnect**
- [ ] During an expedition, **quit the Mac guest** (Cmd+Q). Windows shows "<name> left - the room stays open for them" and can keep playing (the Mac's backpack is lost, the bank is safe).
- [ ] Mac relaunches and joins the **same room code**: it drops back into the game with the correct bank and planet.
- [ ] Now **quit the Windows host**. The Mac returns to the menu with a clear message (no freeze, no crash).

## 3. Mac host + Windows guest, through the relay

Use the release build (`Game A.zip`) for the first block, the TEST build for the rest.

- [ ] Mac: Host (new world). Windows joins with the code. Start.
- [ ] Harvest, bank, and one successful launch together.
- [ ] Let the oxygen run out (F10 in the TEST build sets it to 5%): at zero, anyone off the pad loses suit health, collapses, drops their pack and respawns a few seconds later. Both screens agree. Standing on the pad keeps you safe.
- [ ] One vote (risky tech or travel) where Windows proposes and Mac accepts.
- [ ] TEST build: F8, travel to one other planet and back, build one shield segment.
- [ ] Both quit. Mac hosts again → **Continue** → the progress is there.
- [ ] Disconnect: during a run, unplug Wi-Fi on the **Windows guest** for 10 s, then reconnect and rejoin with the code.
- [ ] Quit the Mac host mid-run: Windows returns to the menu cleanly.

## 4. Direct-IP fallback (same network, optional but quick)

- [ ] Windows: Host. The lobby shows "Same network? They can also join with IP: ...".
- [ ] Mac: type that IP in the code box, Join. It connects and plays.
- [ ] Swap: Mac hosts, Windows joins with the Mac's IP (the Mac may ask to allow incoming connections).

## What to send back

For each problem: the step number, which machine, what you expected and what happened.
Also: your Mac model and macOS version, which "open" route worked, and whether it ever felt slow (roughly what frame rate or how laggy the other player looked).
