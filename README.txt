LAST LIGHT  v1.1.0
Online co-op for 2 players. The sun keeps getting hotter and Earth's ice is
melting, so Earth's sea rises every minute you play. Fly to the other worlds,
harvest them (no time limit there) and build a 12-segment shield around the
sun before the sea reaches Earth's launch pad. Faster = less of Earth drowned.
The first time you press Host or Join, Mission Control briefs you on every
control (replay it any time with "How to play" on the main menu).
About 25-30 minutes to reach the moon, then a hard factory act on top.

WHAT'S IN THIS ZIP
  Last Light.app     macOS (Apple Silicon and Intel, macOS 11 or later)
  Last Light.exe     Windows 10/11 (64-bit)
  Last Light.pck     game data for Windows (keep it next to the .exe)
  README.txt         this file

------------------------------------------------------------------
OPENING THE GAME ON macOS
------------------------------------------------------------------
The app is ad-hoc signed but not notarized, so macOS blocks it the first
time. You only need to do this once.

 1. Unzip, then drag "Last Light.app" into your Applications folder.
    (Running it from Downloads can cause problems.)
 2. Right-click (or Control-click) "Last Light.app" and choose Open,
    then click Open in the dialog.

If there is no Open button (macOS 15 Sequoia and later):
 3. Double-click the app once and dismiss the warning.
 4. Open System Settings > Privacy & Security, scroll down to
    "Last Light was blocked..." and click "Open Anyway". Confirm with your
    password or Touch ID, then launch the app again.

Last resort, if macOS says the app "is damaged" or still won't open:
 5. Open Terminal and run (with the quotes):
        xattr -dr com.apple.quarantine "/Applications/Last Light.app"
    then open the app normally.

On first launch macOS may ask to allow incoming network connections. Click
Allow (this is only used for the direct-IP fallback below).

WINDOWS: unzip the whole folder first (don't run it from inside the zip),
then double-click "Last Light.exe". If SmartScreen appears, click
"More info" then "Run anyway". The game isn't code-signed, so some
antivirus tools may flag it by mistake; allow it or restore it from
quarantine.

------------------------------------------------------------------
PLAYING TOGETHER
------------------------------------------------------------------
Online (recommended, works across the internet):
  Player 1: type a name, click HOST. A 4-letter ROOM CODE appears.
  Player 2: type a name, type the room code, click JOIN.
  When both names show in the lobby, the host clicks Start
  (or Continue to resume a saved world).

Direct IP (fallback if the online server can't be reached):
  Both players on the same network (or the host's port 7777 forwarded).
  Player 1 clicks HOST; the lobby shows the host's LAN address.
  Player 2 types that IP address (for example 192.168.1.20) in the
  room code box and clicks JOIN.

The host's machine keeps the save. Hosting again later offers Continue.
If the guest drops out, the host keeps playing and the guest can rejoin
with the same room code. If the host quits, the guest returns to the menu;
the world is saved on the host's machine, so just host again and Continue.

------------------------------------------------------------------
CONTROLS
------------------------------------------------------------------
  WASD / arrows   move (you harvest trees, rocks and ore automatically
                  by walking up to them)
  Space           jump (clears one extra cliff level)
  Z / C           swing the camera around you (or drag with right mouse)
  E               use a station, launch (hold E on the pad, both players)
  Y / N           vote yes / no (big decisions need BOTH players)
  M or Tab        star map (travel between worlds)
  Q               drop a "come here" marker for your crewmate
  L               crew logbook (achievements, % complete)
  Esc             menu: settings, logbook, leave

  On the moon Umbra (factory):
  B               open / close the build bar
  1-9, 0          pick a building (belt, drill, smelter, kiln, press,
                  lens grinder, refinery, synthesizer, generator, solar)
  Left mouse      place (drag to lay a line of belts)
  R               turn the belt direction (or the belt under the mouse)
  X / O           remove tool (full refund) / overclock tool (1 Sunseed)
  Right mouse     leave build mode

------------------------------------------------------------------
HOW IT WORKS
------------------------------------------------------------------
 - Land, harvest, carry it to the STOCKPILE to bank it, or launch with it.
 - The OXYGEN tank is SHARED: it drains for both of you. Blue canisters
   refill it. Run out and the expedition fails.
 - The TIDE rises row by row. Get back to the ship pad before it floods,
   or you lose whatever you are carrying.
 - Back on Earth: repair the ship, buy upgrades at the Workshop, install
   RISKY TECH (big benefit, real drawback, both players must vote yes;
   can be removed), and build shield segments at the Shield Console.
 - Worlds: Earth (rising sea), Cinder (lava, geysers), Glacis (meltwater,
   cracking ice), Mire (acid, spore clouds).
 - Finish all 12 shield segments to win. Hats, suits and Unstable Orbit
   runs are there for 100%.

ACT 3: UMBRA
 - Leaving Mire, a solar flare cripples the ship and you crash on Umbra,
   a dead moon with a quicksilver tide. The Lumen Drive is slag.
 - Rebuild it with 3 SUNSEEDS (plus 6 frames, 4 lenses) at the LUMEN
   DRIVE console. Sunseeds can't be mined: you have to build a factory.
 - Chain: ore -> smelter/kiln -> press/grinder -> refinery -> synthesizer.
   A belt pointing INTO a machine feeds it; machines drop their output onto
   belts leading away from them (belts running past are left alone). Everything that reaches the Hub is banked.
 - The factory only runs during a shift, and power is shared: when demand
   beats supply EVERY machine slows. Flooded belts lose their items.
 - Shield segments 10-12 also need Sunseeds, so you'll be back.

Credits: see the game's CREDITS (Kenney CC0 assets, Godot Engine MIT).
