# Notice

Grand Compass HUD is copyright (c) 2026 skullfurious and is released under the GNU General Public License, version 3 or
(at your option) any later version. The full text is in `LICENSE`.

## License change

Versions up to and including 1.0.1 were released under the MIT license, and copies of those versions stay under it. From
the next release the code is GPL-3.0-or-later. The change lets Grand Compass HUD include GPL-licensed data and code from other
addons, so that it can work without them installed.

## Inputs

Anything Grand Compass HUD includes that it did not write is listed here with its source and terms, and is credited where it is used.

| Input | Used for | Terms |
|---|---|---|
| Herb, ore and chest data (`NodeData.lua`) | Herb, ore and chest positions | Generated from GatherLite's built-in Forever node data by Wuild (GPL-3.0-or-later distribution, includes MIT-licensed original code). Regenerated for each release with `tools/make_nodedata.py`. |
| Rare NPC data (`RareData.lua`) | Rare spawn points and patrol paths | Merged from RareScanner and Questie with the permission of their authors, as credited in `README.md`. That permission is for this data only; it is not part of the GPL grant above. |

New entries are added as outside data or code is brought in.
