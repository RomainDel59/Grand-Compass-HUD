# Grand Compass HUD

A compass bar for World of Warcraft Forever. It shows N/E/S/W letters, ticks and degrees across the top of the screen, and points to nearby quests, herbs, ore, chests, rares, party members and your corpse. The bar fills as you gain XP. 24 themes are included.

(Images: Themes Showcase GIF, XP tooltip demo GIF, Horde, Alliance and Daylight theme images.)

## Features

- 24 built-in themes, plus your own saved themes, with codes you can share. A Daylight option changes the colors with the game's clock.
- An XP fill built into the bar, with a tooltip that shows your XP, XP remaining and rested XP. With no rested XP left, it shows XP per hour instead.
- Markers for quests (with Questie's icons when it is installed), tracked quest, rares, treasures, herbs, ore, chests, party members and your corpse.
- A Next Node pointer that leads you from node to node, and Highlight Node, which lights up the real herb, ore or chest when you arrive.
- Idle fading, a box that shows while the game's Edit Mode is open so you can move the bar there, and a setup tour on first load.

## Getting started

1. Install the addon and fully restart the game. A /reload is not enough for a new addon.
2. The setup tour opens on first load. Pick a theme and choose what the bar points to.
3. Type /gcompass for settings, or right-click the bar for the quick menu.
4. To move the bar, type /gcompass unlock, drag it, then /gcompass lock.

## Gathering and rare data

Herb, ore and chest positions are built in, current as of each release (about 12,000 herbs, 6,700 ore and 2,600 chests, from GatherLite's Forever data). About 420 rare NPCs with spawn points and patrol paths are built in as well. Nothing else is needed.

The game gives addons no way to see gathering nodes in the world, so a marker can point at a node that has not respawned yet. If GatherLite or GatherMate2 (with GatherMate2_Data) is installed, an optional button saves any nodes they hold beyond the built-in data. Grand Compass HUD never changes those addons.

## Walking routes

Grand Compass HUD plans no routes itself. With Grand Navigator, Shortest Path Forever or PathLab installed, the Next Node becomes the node with the shortest walk, and the Next Node and tracked quest point along the route. Grand Navigator is used first when several are on. Without one, markers point in a straight line. The choice is under Data Sources in the right-click menu.

## Commands

- /gcompass opens settings.
- /gcompass unlock and /gcompass lock control dragging.
- /gcompass center centers the bar.
- /gcompass reset resets settings and keeps your saved themes.
- /gcompass install resets everything except saved themes and runs the setup tour again.

## Upgrading from CHUD

This addon was renamed from CHUD. Delete the old CHUD folder, because two compass bars would draw otherwise. To keep your settings and themes, copy WTF\Account\<your account>\SavedVariables\CHUD.lua to GrandCompassHUD.lua in the same folder while the game is closed.

## Questions

**Why does the compass disappear in dungeons?** The game does not give addons your facing direction there. The compass comes back when you leave.

**Why is there nothing to gather on my bar?** Turn on herbs, ore or chests in the marker menu. The data is built in.

**Where is the default XP bar?** It is hidden because the compass has its own XP fill. You can bring it back in /gcompass.

## Known limitations

- Quest and marker features depend on the game's map data and are still being tested.
- Only tested on WoW Forever.

## Feedback

Comment below. Please say what you were doing and include the output of /gcompass debug.

## Credits and disclosure

Programming is about half human and half AI, especially the radian maths.

Artwork is human made, including the MS Paint banner. Testing is done by me and hundreds of users.

Additional contributers can be found on the Github repository.

The rare NPC data comes from RareScanner and the Questie database. The herb, ore and chest data comes from GatherLite by Wuild.

License: GPL-3.0-or-later.
