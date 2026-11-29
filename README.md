# LFG - Player Locations

An add-on for **World of Warcraft: Forever** that extends the Group Finder add-on
**LFG - How It Should Be** by Always Fourth (on CurseForge).

It shows where each listed player, or a group's leader, is right now, directly in the Browse list.
You no longer have to hover over every row:

```
Groups                          Location ^  Level  Role
Thrall                    Light's Hope Chapel    60  [roles]
Stratholme              ● Eastern Plaguelands
```

- **Second line:** the zone, with the same coloured dot as the add-on's hover tooltip:
  - portal icon: in the dungeon or at its entrance
  - green: same zone as the dungeon
  - yellow: 1–3 zones away
  - orange: 4 or more zones away
  - red: other continent
  - grey: unknown (e.g. quest or zone listings)
- **First line:** the exact subzone, only when Blizzard reports one.
- **"Location" heading:** sorts the Groups and Solo Players lists by distance to the dungeon.
  - 1st click: nearest first
  - 2nd click: farthest first
  - 3rd click: default order

  Unknown locations stay at the bottom. Your choice is remembered per character, like the
  Level and Role sorting.
- Groups show their leader's location. The other members' locations are still only available
  through "Check Locations" in the details panel, which does a /who lookup.
- If a row is too narrow, the subzone is dropped first. After that, long zone names are cut
  with "…".

The location comes with the normal Group Finder search results. This add-on sends nothing to the
server and makes no /who lookups.

## Requirements

- World of Warcraft: Forever
- **LFG - How It Should Be**, installed and enabled

## Install

- **WowUp-CF:** Get Addons → Install from URL → `https://github.com/adminmh-git/LFG_PlayerLocations`
- **By hand:** download `LFG_PlayerLocations-<version>-forever.zip` from the
  [latest release](https://github.com/adminmh-git/LFG_PlayerLocations/releases/latest). Extract it
  into `World of Warcraft\_forever_\Interface\AddOns\`. The result must be
  `...\AddOns\LFG_PlayerLocations\LFG_PlayerLocations.toc`.

Restart the game after the first install; `/reload` does not detect a new add-on.

## How it works

The add-on does not change any file of LFG - How It Should Be. At runtime it hooks the host's row
and column-heading factories:

- `LFGEnhanced.CreateRoleBadge` and `LFGEnhanced.CreateListingPane`

Rows are drawn with the host's own helpers:

- `ActivityProximity:Get` for the zone and the distance
- `SetActivityProximityIcon` for the dot

The sorting uses the host's own, otherwise unused `"distance"` sort key.

Updates of the host therefore do not remove it. If a future host version renames those internals,
the locations simply stop appearing in the rows, with at most one chat note. The hover tooltip
keeps working.

This is an unofficial companion and is not affiliated with the author of LFG - How It Should Be.

## Tests

```
pip install lupa luaparser
python tests/run_test.py
```

The tests run the add-on against a small mock of the WoW API and of the host's row and pane code.
They do not replace testing in game.
