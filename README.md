# Grand Compass HUD

A compass bar for World of Warcraft Forever. It shows N/E/S/W letters, ticks and degrees across the top of the screen,
with themes, an XP fill built into the bar, fading hairline edges, and optional quest, rare, treasure and gathering markers.

## Install

Download the Grand Compass HUD zip.

* Extract it into World of Warcraft\_forever_\Interface\AddOns\. The path should end in AddOns\GrandCompassHUD\GrandCompassHUD.toc. Windows’ “Extract All” often creates an extra nested folder, which breaks the addon, so check that GrandCompassHUD.toc sits directly inside the GrandCompassHUD folder.
* Fully restart the game. The new addon probably doesn’t appear with /reload.
* On the character select screen, open AddOns and confirm Grand Compass HUD is enabled.
* In game, type /gcompass for settings or right-click the bar for the quick menu.

## Use

- `/gcompass` opens settings. `/gcompass unlock`, `/gcompass lock`, `/gcompass center` and `/gcompass reset` do what they say.
- `/gcompass install` asks first, then resets every setting and the gathering data you refreshed, and runs the setup tour as on a first install: themes, what to show, gathering and rare data (the optional refresh happens there, only when you press the button), and fading. It also opens by itself the first time.
- Right-click the bar for the quick menu (markers, unlock, center). Data Sources at its bottom holds the walking route addon choice and Copy URL buttons for the recommended addons.
- `/gcompass debug` collects diagnostic reports into one copyable window, useful when reporting a problem.

## Walking routes

Grand Compass HUD plans no routes itself. With **Grand Navigator**, **Shortest Path Forever** or **PathLab** installed, the Next Node becomes the node with the shortest walk instead of the nearest in a straight line, and the Next Node and the tracked quest aim the bar along the route. Grand Navigator and PathLab also give the walking yards left. Grand Navigator is used first when several are on, and a line in chat at login says when more than one is switched on. Shortest Path Forever is used to rank nodes only. Pick one, or Off, under Data Sources in the marker menu. With none installed, everything points in a straight line. The setup tour shows which are found.

## Upgrading from CHUD

This addon was renamed from CHUD. Delete the old `CHUD` folder (two compass bars would draw otherwise). To keep your settings and saved themes, copy `WTF\Account\<your account>\SavedVariables\CHUD.lua` to `GrandCompassHUD.lua` in the same folder while the game is closed; the addon reads it on first load and leaves the original alone. Theme codes made before the rename still import. The command is now `/gcompass`.

## Questie

If Questie is installed, Grand Compass HUD uses its map icons for quest objectives, turn-ins and quest givers, and turns this on
automatically. The focused quest gets the largest icon, other icons shrink with distance, and clicking a quest icon on the
bar focuses that quest. Questie options are in the right-click menu. Without Questie, Grand Compass HUD uses the game's own quest markers.

## Gathering and rare data

Herb, ore and chest positions are built into Grand Compass HUD, current as of the release date (about 12,000 herbs, 6,700 ore and 2,600 chests), so nothing else is needed. The data comes from GatherLite and is credited below. The optional **Refresh Gathering Data** button saves any nodes that an installed **GatherLite** or **GatherMate2** (with GatherMate2_Data) holds beyond that, such as ones you found yourself, and never changes those addons. Each release ships a fresh copy of the data.
- **Rare NPCs** are built into Grand Compass HUD (about 420 rares with spawn points and patrol paths), so nothing else is needed. Grand Compass HUD records your rare kills itself and hides those rares for 30 minutes. **RareScanner** is not needed; its kill records are honored too when it is installed.
- The Next Node pointer leads you to the nearest unvisited node, and Highlight Node lights up the real object when you arrive. It adjusts a few game targeting settings and gives them back when switched off.

## Credits

The herb, ore and chest data in `NodeData.lua` comes from GatherLite by Wuild (GPL-3.0-or-later). The rare NPC data in `RareData.lua` is merged from the RareScanner addon (spawn points and patrol paths) and the Questie database (names, levels and additional spawns). Thanks to their authors and contributors.

## Status

Beta. The marker features depend on map and quest APIs that have not been fully tested on Forever. I was able to get some things partially working but I need feedback going forward.

## License

GPL-3.0-or-later, see `LICENSE`. Versions up to and including 1.0.1 were released under the MIT license and stay available under it. Third-party inputs and their terms are listed in `NOTICE.md`.
