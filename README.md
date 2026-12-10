# LFG - Player Locations

An add-on for **World of Warcraft: Forever** that extends the Group Finder add-on
**LFG - How It Should Be** by Always Fourth (on CurseForge).

It shows where each listed player, or a group's leader, is right now, on an extra line under each
row of the Browse list. You no longer have to hover over every row:

```
Groups                      [●] Location ^  Level  Role
Thrall                                         60  [roles]
Stratholme
● Eastern Plaguelands · Light's Hope Chapel

Jaina                                          58  [roles]
Scholomance +2
● Tanaris              │ [note] LF healer, fast run
```

- **Extra line:** shows the zone, with the same coloured dot as the add-on's hover tooltip:
  - portal icon: in the dungeon or at its entrance
  - green: same zone as the dungeon
  - yellow: 1–3 zones away
  - orange: 4 or more zones away
  - red: other continent
  - grey: unknown (e.g. quest or zone listings)
- **Subzone:** added after the zone when Blizzard reports one.
- **Listings with a note:** the zone and the note share that line. The zone sits in a fixed-width
  column, then a thin divider, then the note, so all notes start at the same place. Zone names
  longer than the column are cut with "…". LFG - How It Should Be gives each row at most one
  extra line, so the zone and the note cannot each have their own.
- **"Location" heading:** sorts the Groups and Solo Players lists by distance to the dungeon.
  - 1st click: nearest first
  - 2nd click: farthest first
  - 3rd click: default order

  Unknown locations stay at the bottom. Your choice is remembered per character, like the
  Level and Role sorting. Clicking Level or Role switches back to that sorting.
- **Location filter** (the small button left of "Location"): shows only players and groups that
  are close to the dungeon and hides everyone else.
  - All locations (default)
  - Up to 3 zones away: yellow or green dot, or the portal icon
  - Same zone as dungeon: green dot or the portal icon
  - In dungeon or at entrance: portal icon only

  Players and groups with an unknown distance are hidden while the filter is on. One setting
  covers both lists and is remembered per character. While the filter is on, the button has a gold
  border and the listing count at the bottom says so (e.g. "12 listings · Same zone only").
  The host's "Clear filters" button also shows while the filter is on. Right-click the button or
  use "Clear filters" to show everyone again.
- **Groups** show their leader's location. The other members' locations are still only available
  through "Check Locations" in the details panel, which does a /who lookup.

The location comes with the normal Group Finder search results. This add-on sends nothing to the
server and makes no /who lookups.

## Requirements

- World of Warcraft: Forever
- **LFG - How It Should Be**, installed and enabled (tested with 1.9.12)

## Install

- **WowUp-CF:** Get Addons → Install from URL → `https://github.com/adminmh-git/LFG_PlayerLocations`
- **By hand:** download `LFG_PlayerLocations-<version>-forever.zip` from the
  [latest release](https://github.com/adminmh-git/LFG_PlayerLocations/releases/latest). Extract it
  into `World of Warcraft\_forever_\Interface\AddOns\`. The result must be
  `...\AddOns\LFG_PlayerLocations\LFG_PlayerLocations.toc`.

Restart the game after the first install; `/reload` does not detect a new add-on.

## How it works

The add-on does not change any file of LFG - How It Should Be. Everything is hooked at runtime:

- **Extra line:** the host gives a row one extra line when the listing has a note
  (`Filters.GetListingNote`). For listings with a location but no note, this add-on reports a blank
  note, which gives the row its extra line. It then hides the host's note icon again. The details
  panel (`drawer:UpdateListing`) always sees the real note.
- **Rows:** `LFGEnhanced.CreateRoleBadge` catches new rows. Zone and distance come from the host's
  `ActivityProximity:Get` and `SetActivityProximityIcon`.
- **Heading:** added through `LFGEnhanced.CreateListingPane` → `createSortButtons`. The host sorts
  and filters its list as usual. This add-on wraps the list pane's `SetListings` and re-orders that
  list by distance right before the host draws it. (Host versions up to 1.9.8 had a usable
  `"distance"` sort key, which 1.4.0 used; 1.9.10 and later ignore it while their own Location
  column is switched off. If a host version turns that column on, this add-on leaves the sorting to
  the host and only adds the filter button.)
- **Filter:** wraps the host's `Filters.Matches`. Its "Clear filters" button uses
  `Filters.ClearHiddenListings` and `Filters.HasHiddenListings`, which this add-on extends to
  include the location filter.

Updates of the host therefore do not remove it. If a future host version renames those internals,
the add-on stays out of the way, with at most one chat note. The hover tooltip keeps working.

This is an unofficial companion and is not affiliated with the author of LFG - How It Should Be.

## Tests

```
pip install lupa luaparser
python tests/run_test.py
```

The tests run the add-on against a small mock of the WoW API and of the host's row, note, details
and pane code. They do not replace testing in game.
