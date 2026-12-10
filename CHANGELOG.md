# Changelog

## 1.5.0

- The "Location" heading sorts again. LFG - How It Should Be 1.9.10 and later ignore the sort key
  this add-on used, so the list stayed in its default order although the arrow was shown. The
  add-on now sorts the list itself: nearest first, farthest first, default order. Players and
  groups with an unknown location stay at the bottom. Your earlier choice is taken over once per
  character.
- Clicking Level or Role now switches cleanly from Location to that sorting.
- "Clear filters" now really resets the location filter, and the button also shows while only the
  location filter is on.
- Groups show the leader's location first, like LFG - How It Should Be 1.9.12.
- If a future LFG - How It Should Be ships its own Location heading, this add-on leaves the
  sorting to it and keeps only the filter button.
- Tested against LFG - How It Should Be 1.9.12. `/reload` is enough after updating.

## 1.4.0

- New location filter: a small button left of the "Location" heading shows only players and
  groups near the dungeon. Choose up to 3 zones away, same zone as the dungeon, or in the dungeon
  or at its entrance. Players and groups with an unknown distance are hidden while it is on.
- One setting covers Groups and Solo Players and is remembered per character. While it is on,
  the button has a gold border and the listing count names the filter. Right-click the button
  or use "Clear filters" to turn it off.
- Needs a full game restart after updating (new saved setting).

## 1.3.0

- Listings with a note look tidier. The zone sits in a fixed-width column, then a thin divider,
  then the note, so all notes start at the same place. Zone names longer than the column are cut
  with "…".

## 1.2.0

- The location now has its own line under each Browse row: the coloured distance dot, then the
  zone, then the subzone when one is reported. The name and activity lines look like the
  original again.
- Listings with a note keep the note on that line, after the zone.
- The details panel still shows only real notes.

## 1.1.0

- New "Location" column heading in the Groups and Solo Players lists sorts by distance to the
  dungeon. The 1st click puts the nearest first, the 2nd the farthest first, and the 3rd returns
  to the default order. The choice is remembered per character.

## 1.0.0

- Shows the zone, with the dungeon-distance dot, and the subzone, when one is reported, directly
  in the Browse rows of LFG - How It Should Be.
