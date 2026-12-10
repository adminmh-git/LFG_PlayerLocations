"""Offline tests for LFG_PlayerLocations: Lua syntax check plus a run of the addon
against a small mock of the WoW API and of the "LFG - How It Should Be" row, note,
details and pane code.

    pip install lupa luaparser
    python tests/run_test.py [extra-site-packages-dir] [path/to/LFG_PlayerLocations.lua]
"""
import sys, pathlib
if len(sys.argv) > 1 and sys.argv[1]:
    sys.path.insert(0, sys.argv[1])  # optional folder with lupa + luaparser
from luaparser import ast
from lupa.lua54 import LuaRuntime

default_addon = pathlib.Path(__file__).resolve().parent.parent / "LFG_PlayerLocations" / "LFG_PlayerLocations.lua"
addon_file = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else default_addon
src = addon_file.read_text(encoding="utf-8")
ast.parse(src)
print("syntax OK")

lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().ADDON_SRC = src

MOCK = r'''
local function new(proto) return setmetatable({}, { __index = proto }) end

---------------------------------------------------------------- WoW API mock
local Region = {}
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:SetShown(v) self.shown = v and true or false end
function Region:IsShown() return self.shown end
function Region:SetPoint(p, rel, rp, x, y)
  if type(rel) == "number" then rel, rp, x, y = self.parent, p, rel, rp end
  self.points = self.points or {}
  for i, q in ipairs(self.points) do if q[1] == p then table.remove(self.points, i); break end end
  table.insert(self.points, { p, rel or self.parent, rp or p, x or 0, y or 0 })
end
function Region:GetPoint(i) local q = self.points and self.points[i or 1]; if q then return q[1], q[2], q[3], q[4], q[5] end end
function Region:PointByName(name) for _, q in ipairs(self.points or {}) do if q[1] == name then return q end end end
function Region:ClearAllPoints() self.points = {} end
local function sized(self) if self.scripts and self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self) end end
function Region:SetWidth(w) local c = self.width ~= w; self.width = w; if c then sized(self) end end
function Region:GetWidth() return self.width or 0 end
function Region:SetHeight(h) local c = self.height ~= h; self.height = h; if c then sized(self) end end
function Region:GetHeight() return self.height or 0 end
function Region:SetSize(w, h) self.width, self.height = w, h end
function Region:GetParent() return self.parent end

local FontString = setmetatable({}, { __index = Region })
function FontString:SetText(t) self.text = t end
function FontString:GetText() return self.text end
function FontString:GetUnboundedStringWidth()
  local plain = (self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|")
  return #plain * 6
end
function FontString:SetFontObject(f) self.font = f end
function FontString:GetFontObject() return self.font end
for _, m in ipairs({ "SetJustifyH", "SetJustifyV", "SetWordWrap", "SetMaxLines", "SetTextColor" }) do FontString[m] = function() end end

local Texture = setmetatable({}, { __index = Region })
function Texture:SetAtlas(a) self.atlas, self.file = a, nil end
function Texture:SetTexture(f) self.file, self.atlas = f, nil end
function Texture:SetVertexColor(r, g, b) self.color = { r, g, b } end
function Texture:SetAllPoints() end
function Texture:SetTexCoord(a, b, c, d) self.coord = { a, b, c, d } end
function Texture:SetColorTexture(r, g, b, a) self.colorTexture = { r, g, b, a } end
function Texture:SetAlpha(a) self.alpha = a end

local Frame = setmetatable({}, { __index = Region })
function Frame:CreateFontString() local f = new(FontString); f.parent = self; f.shown = true; return f end
function Frame:CreateTexture() local t = new(Texture); t.parent = self; t.shown = true; return t end
function Frame:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function Frame:UnregisterAllEvents() self.events = {} end
function Frame:SetScript(k, fn) self.scripts = self.scripts or {}; self.scripts[k] = fn end
function Frame:HookScript(k, fn)
  self.scripts = self.scripts or {}
  local old = self.scripts[k]
  self.scripts[k] = function(...) if old then old(...) end; fn(...) end
end
function Frame:GetChildren() return table.unpack(self.children or {}) end
function Frame:EnableMouse() end
function Frame:RegisterForClicks(...) self.clicks = { ... } end
function Frame:Click(button)   -- Button:Click fires PreClick, then OnClick
  if self.scripts and self.scripts.PreClick then self.scripts.PreClick(self, button or "LeftButton") end
  if self.scripts and self.scripts.OnClick then self.scripts.OnClick(self, button or "LeftButton") end
end

allFrames = {}
function CreateFrame(kind, name, parent)
  local f = new(Frame); f.parent = parent; f.shown = true
  if parent then parent.children = parent.children or {}; table.insert(parent.children, f) end
  table.insert(allFrames, f)
  return f
end
function FireEvent(event, ...)
  for _, f in ipairs(allFrames) do
    if f.events and f.events[event] and f.scripts and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) local r = table.pack(orig(...)); fn(...); return table.unpack(r, 1, r.n) end
end
local function color(r, g, b) return { GetRGB = function() return r, g, b end } end
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR = color(1, 0.82, 0), color(1, 1, 1)
GameFontHighlightSmall, GameFontNormal = { name = "GameFontHighlightSmall" }, { name = "GameFontNormal" }
LFGEnhancedHeadingFont = { name = "LFGEnhancedHeadingFont" }
GameTooltip = { SetOwner = function() end, SetText = function(self, t) self.title = t; self.lines = {} end,
  AddLine = function(self, t) self.line = t; table.insert(self.lines, t) end, Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end }
timers = {}
C_Timer = { After = function(_, fn) table.insert(timers, fn) end }
function RunTimers() local list = timers; timers = {}; for _, fn in ipairs(list) do fn() end end
-- Blizzard_Menu: MenuUtil.CreateContextMenu(owner, generator(owner, rootDescription))
MenuUtil = { CreateContextMenu = function(owner, generator)
  local root = { radios = {} }
  function root:CreateTitle(t) self.title = t end
  function root:CreateRadio(text, isSelected, setSelected, data)
    table.insert(self.radios, { text = text, isSelected = function() return isSelected(data) end, select = function() setSelected(data) end })
  end
  generator(owner, root)
  LastMenu = root
  return root
end }

---------------------------------------------------------------- host mock
-- Mirrors the parts of LFG - How It Should Be 1.9.12 the addon touches.
function MakeHost(opts)
  opts = opts or {}
  LFGEnhanced = {}
  local addon = LFGEnhanced
  addon.Filters = {}
  function addon.Filters.GetListingNote(entry)          -- Filters.lua ReadListingNote
    if type(entry) ~= "table" then return nil end
    local text = entry.comment
    if type(text) == "string" and text:find("%S") then return text end
  end
  if not opts.noMatches then
    function addon.Filters.Matches(listing, settings, prepared)  -- Filters.lua (roles, level, class, playstyle)
      return listing ~= nil and not listing.blocked
    end
  end
  -- Filters.lua 1.9.7+: hidden listings; only the Clear filters button uses these two
  addon.hiddenCount = 0
  function addon.Filters.HasHiddenListings() return addon.hiddenCount > 0 end
  function addon.Filters.ClearHiddenListings() addon.hiddenCount = 0 end
  function addon.CreateRoleBadge(parent, size) return CreateFrame("Frame", nil, parent) end
  addon.ActivityProximity = {}
  addon.ProximityMode = "ok"
  function addon.ActivityProximity:Get(area, ids, names)
    if addon.ProximityMode == "error" then error("boom") end
    local zones = { ["Light's Hope Chapel"] = "Eastern Plaguelands" }
    if area == "Stratholme" then return { status = "near", atDungeon = true, parentZoneName = "Stratholme" } end
    if area == "Orgrimmar" then return { status = "otherContinent" } end
    if area == "Tirisfal Glades" then return { status = "near", zoneSteps = 0 } end
    if area == "Stranglethorn Vale" then return { status = "far", zoneSteps = 6 } end
    if area == "Moonglade" then return { status = "unknown" } end
    return { status = "nearby", parentZoneName = zones[area], zoneSteps = area == "Tanaris" and 2 or 1 }
  end
  function addon.SetActivityProximityIcon(texture, proximity)
    texture:SetShown(proximity ~= nil)
    if not proximity then return 0 end
    if proximity.atDungeon then texture:SetSize(14, 14); texture:SetTexture("portal") else texture:SetSize(8, 8); texture:SetAtlas("CircleMask") end
    return texture:GetWidth() + 5
  end
  function addon.ActivityProximityMarkup(proximity)          -- Details.lua
    return proximity.atDungeon and "|Tportal:14:14|t" or ("|A:CircleMask:8:8|a<" .. proximity.status .. ">")
  end
  addon.refreshes = 0
  addon.OnOptionsChanged = function(key)                       -- Browse.lua: Refresh()
    addon.refreshes = addon.refreshes + 1; addon.lastKey = key
    addon.Present()
  end
  LFGEnhancedCharacterDB = { listingSort = { group = {}, player = {}, whispers = {} } }
  if not opts.noDetails then
    function addon.CreateListingDetails(parent, options)       -- Details.lua drawer:UpdateListing
      local drawer = CreateFrame("Frame", nil, parent)
      function drawer:UpdateListing(entry) self.noteCard = addon.Filters.GetListingNote(entry); return "ok" end
      return drawer
    end
  end
  addon.panes, addon.listings = {}, { group = {}, player = {} }
  function addon.CreateListingPane(parent, options)            -- Listings.lua header part
    local pane = CreateFrame("Frame", nil, parent)
    local header = CreateFrame("Button", nil, pane)
    pane.header = header
    pane.sortButtons = options.createSortButtons(header)
    for _, b in pairs(pane.sortButtons) do b:SetHeight(22) end
    function pane:LayoutHeader(levelX) self.sortButtons.level:SetPoint("TOPLEFT", levelX, -4) end
    pane.sets = 0
    function pane:SetListings(list)                            -- Listings.lua pane:SetListings
      self.sets = self.sets + 1
      local names = {}
      for i, e in ipairs(list) do names[i] = e.name end
      self.shownNames = table.concat(names, ",")
    end
    pane:SetListings({})
    local kind = options.classLabel and "whispers" or options.groupRoles and "group" or "player"
    addon.panes[kind] = pane
    return pane
  end
  -- Browse.lua SortListings (1.9.10+): "distance" falls back to the default
  -- column while the host's own Location column is switched off.
  local function SortListings(entries, sort, defaultColumn)
    local key = sort.column or defaultColumn
    if key == "distance" then key = defaultColumn end
    for i, e in ipairs(entries) do e.order = i end
    local descending = sort.column == key and sort.descending
    table.sort(entries, function(a, b)
      local x, y = a[key], b[key]
      if key == "activity" then x, y = x and x:lower(), y and y:lower() end
      if x == y then return a.order < b.order end
      if x == nil then return false elseif y == nil then return true end
      if descending then return x > y end
      return x < y
    end)
  end
  -- Browse.lua UpdateListings: filter, sort, then draw unless the entries are
  -- the same as last time (pane.browsePresentedListings).
  function addon.Present()
    for _, kind in ipairs({ "group", "player" }) do
      local pane = addon.panes[kind]
      if pane then
        local entries = {}
        for _, e in ipairs(addon.listings[kind]) do
          if addon.Filters.Matches(e, {}, {}) then entries[#entries + 1] = e end
        end
        SortListings(entries, LFGEnhancedCharacterDB.listingSort[kind], "activity")
        local previous = pane.browsePresentedListings
        local unchanged = previous and #previous == #entries
        if unchanged then
          for i, e in ipairs(entries) do if previous[i] ~= e then unchanged = false; break end end
        end
        if not unchanged then
          pane:SetListings(entries)
          pane.browsePresentedListings = entries
        end
      end
    end
  end
  function addon.HostSortButtons(kind, native)                 -- Browse.lua MakeSortButtons
    return function(header)
      local buttons = {}
      local keys = kind == "player" and { "level", "role" } or { "level" }
      if native then keys[#keys + 1] = "distance" end
      for _, key in ipairs(keys) do
        local b = CreateFrame("Button", nil, header)
        local arrow = CreateFrame("Frame", nil, b)
        function arrow:SetDescending(d) self.descending = d end
        arrow:Hide()
        b.arrow = arrow
        b:SetScript("OnClick", function()
          local sort = LFGEnhancedCharacterDB.listingSort[kind]
          if sort.column ~= key then sort.column, sort.descending = key, false
          elseif not sort.descending then sort.descending = true
          else sort.column, sort.descending = nil, nil end
          for k2, b2 in pairs(buttons) do b2.arrow:SetShown(sort.column == k2) end
          addon.Present()                                      -- Refresh(kind)
        end)
        buttons[key] = b
      end
      return buttons
    end
  end
end

-- Listings.lua MakeListingRow (Browse rows have note icon + note line)
function MakeRow(isWhisper)
  local row = CreateFrame("Button", nil, nil)
  row.name = row:CreateFontString(); row.level = row:CreateFontString(); row.activity = row:CreateFontString()
  row.activity:SetFontObject({ name = "LFGEnhancedListingActivityFont" })
  if not isWhisper then
    row.noteIcon = CreateFrame("Button", nil, row); row.noteIcon:SetSize(14, 12); row.noteIcon:Hide()
    row.noteLine = row:CreateFontString(); row.noteLine:SetHeight(15); row.noteLine:Hide()
  end
  row.isWhisper = isWhisper
  row.roleBar = CreateFrame("Frame", nil, row)
  for i = 1, 3 do LFGEnhanced.CreateRoleBadge(row.roleBar, 22) end
  return row
end
-- Listings.lua RebuildEntryOffsets: +18 px when the entry has a note
function RowHeight(entry) return 46 + (LFGEnhanced.Filters.GetListingNote(entry) and 18 or 0) end
-- Listings.lua LayoutListingRow (wide Browse layout, note part)
function LayoutRow(row, width, entry)
  row:SetWidth(width)
  row:SetHeight(RowHeight(entry))
  local firstLineY = (18 + 15 - 46) / 2
  local activityY = firstLineY - 18
  row.activity:SetPoint("TOPLEFT", 8, activityY)
  local noteY = activityY - 15 - 3
  row.noteIcon:ClearAllPoints()
  row.noteIcon:SetPoint("TOPLEFT", 8, noteY - 1)
  row.noteLine:SetPoint("TOPLEFT", 8 + 14 + 6, noteY)
  row.noteLine:SetPoint("TOPRIGHT", -8, noteY)
end
-- Listings.lua SetListing
function SetListing(row, entry)
  local noteText = LFGEnhanced.Filters.GetListingNote(entry)
  row.noteText = noteText
  row.noteIcon:SetShown(entry ~= nil and noteText ~= nil)
  row.noteLine:SetShown(entry ~= nil and noteText ~= nil)
  row.noteLine:SetText(noteText and noteText:gsub("%s+", " "):match("^%s*(.-)%s*$") or "")
  row.entry = entry
  if not entry then row:Hide(); return end
  row:Show()
  row.name:SetText(entry.name)
  row.level:SetText("60")
  row.activity:SetText(entry.activity or "-")
end
function Show(label, row)
  local loc = row.lfgPlayerLocation
  if not loc then print(label .. ": NOT ATTACHED"); return end
  local _, _, _, tx, ty = loc.text:GetPoint(1)
  local icon = row.noteIcon:PointByName("TOPLEFT")
  local line = row.noteLine:PointByName("TOPLEFT")
  local _, _, _, dx = loc.divider:GetPoint(1)
  print(string.format("%-18s h=%-3s zone=%-58s shown=%-5s at=(%s,%s) w=%-4s dot=%-5s %-10s | divider %-5s x=%-4s | noteIcon %-5s x=%-4s noteLine %-5s x=%-4s text=%q",
    label, tostring(row.height), string.format("%q", tostring(loc.text.text)), tostring(loc.text.shown), tostring(tx), tostring(ty),
    tostring(loc.text.width), tostring(loc.dot.shown), tostring(loc.dot.atlas or loc.dot.file),
    tostring(loc.divider.shown), tostring(dx),
    tostring(row.noteIcon.shown), tostring(icon and icon[4]), tostring(row.noteLine.shown), tostring(line and line[4]), tostring(row.noteLine.text)))
end
function Load() assert(load(ADDON_SRC, "=LFG_PlayerLocations"))("LFG_PlayerLocations", {}) end
'''
lua.execute(MOCK)

ROWS = r'''
MakeHost()
Load()
local drawer = LFGEnhanced.CreateListingDetails(nil, {})
local row = MakeRow(false)
local Z = function() return row.lfgPlayerLocation.text end
local function Fill(entry, width) SetListing(row, entry); LayoutRow(row, width or 473, entry) end

-- 1) location, no note: extra line with "● Zone · Subzone", no note icon
local e1 = { name = "Thrall", areaName = "Light's Hope Chapel", activity = "Stratholme", activities = { "Stratholme" }, activityIDs = { 1 } }
Fill(e1)
Show("subzone, no note", row)
assert(row.height == 64, "row must get the extra line")
assert(Z().shown and Z().text:find("Eastern Plaguelands", 1, true) and Z().text:find("Light's Hope Chapel", 1, true))
assert(not row.noteIcon.shown and not row.noteLine.shown, "blank note must not show the note icon")
local _, _, _, tx, ty = Z():GetPoint(1)
assert(tx == 8 + 13 and ty == -42.5 - 7.5, "zone line sits on the note line, after the dot")

-- details panel must never see the blank note
assert(drawer:UpdateListing(e1) == "ok" and drawer.noteCard == nil, "details got a blank note")
assert(LFGEnhanced.Filters.GetListingNote(e1) == " ", "rows get the blank note")

-- 2) location + real note: zone column (no subzone) | divider | note
-- column = "Eastern Plaguelands" (19 chars * 6 + 1 = 115) + dot 8 + gap 5 = 128
local divider = row.lfgPlayerLocation.divider
local e2 = { name = "Jaina", areaName = "Light's Hope Chapel", comment = "LF healer, fast run", activity = "Scholomance +2" }
Fill(e2)
Show("zone + real note", row)
assert(row.height == 64 and Z().text == "Eastern Plaguelands")
assert(row.noteIcon.shown and row.noteLine.text == "LF healer, fast run")
assert(divider.shown and divider:GetPoint(1) and select(4, divider:GetPoint(1)) == 8 + 128 + 8, "divider after the zone column")
assert(row.noteIcon:PointByName("TOPLEFT")[4] == 144 + 1 + 8 and row.noteLine:PointByName("TOPLEFT")[4] == 28 + 145, "note starts after the divider")
assert(row.noteLine:PointByName("TOPRIGHT")[4] == -8, "note keeps its right edge")
assert(drawer:UpdateListing(e2) and drawer.noteCard == "LF healer, fast run", "details keep the real note")

-- a short zone: the note still starts at the same x (aligned notes)
Fill({ name = "Garrosh", areaName = "Tanaris", comment = "need tank", activity = "ZF" })
Show("short zone + note", row)
assert(Z().text == "Tanaris" and row.noteIcon:PointByName("TOPLEFT")[4] == 153 and select(4, divider:GetPoint(1)) == 144)
-- a zone longer than the column is cut, the note does not move
Fill({ name = "Cairne", areaName = "Stonetalon Mountains", comment = "lfm", activity = "WC" })
Show("long zone + note", row)
assert(Z().width == 115 and row.noteIcon:PointByName("TOPLEFT")[4] == 153)

-- host re-layout (window resize) keeps the shift
Fill(e2)
LayoutRow(row, 573, e2)
Show("resize keeps shift", row)
assert(row.noteLine:PointByName("TOPLEFT")[4] == 173 and divider.shown)

-- 3) back to a row without note: note position reset, no divider
Fill({ name = "Rexxar", areaName = "Tanaris", activity = "Zul'Farrak" })
Show("zone only", row)
assert(Z().text == "Tanaris" and row.noteLine:PointByName("TOPLEFT")[4] == 28 and row.noteIcon:PointByName("TOPLEFT")[4] == 8)
assert(not divider.shown)

-- 4) no location, no note: no extra line, nothing drawn
Fill({ name = "Nobody", activity = "X" })
Show("no location", row)
assert(row.height == 46 and not Z().shown and not row.lfgPlayerLocation.dot.shown)

-- 5) no location + real note: host note untouched
Fill({ name = "Quiet", comment = "need tank", activity = "X" })
Show("note only", row)
assert(not Z().shown and row.noteIcon.shown and row.noteLine:PointByName("TOPLEFT")[4] == 28)

-- 6) in the dungeon: portal icon, name once
Fill({ name = "Jaina", areaName = "Stratholme", activity = "Stratholme", activities = { "Stratholme" }, activityIDs = { 1 } })
Show("at dungeon", row)
assert(Z().text == "Stratholme" and row.lfgPlayerLocation.dot.file == "portal")

-- 7) group: leader's area; delisted: nothing
Fill({ name = "Group", isGroup = true, leader = { areaName = "Orgrimmar" }, activity = "Scholomance" })
Show("group leader", row)
assert(Z().text == "Orgrimmar")
Fill({ name = "Group2", isGroup = true, areaName = "Tanaris", leader = { areaName = "Orgrimmar" }, activity = "SM" })
assert(Z().text == "Orgrimmar", "leader's area comes first")
Fill({ name = "Gone", areaName = "Orgrimmar", isDelisted = true, activity = "X" })
assert(row.height == 46 and not Z().shown)

-- 8) too narrow: hidden, note not shifted, no divider
Fill(e2, 70)
Show("too narrow", row)
assert(not Z().shown and row.noteLine:PointByName("TOPLEFT")[4] == 28 and not divider.shown)

-- 9) proximity provider throws: zone without dot
LFGEnhanced.ProximityMode = "error"
Fill({ name = "Err", areaName = "Tanaris", activity = "ZF" })
Show("provider error", row)
local _, _, _, ex = Z():GetPoint(1)
assert(Z().text == "Tanaris" and not row.lfgPlayerLocation.dot.shown and ex == 8)
LFGEnhanced.ProximityMode = "ok"

-- 10) escaping, whisper entries, whisper rows
Fill({ name = "Pipe", areaName = "Foo|Bar", activity = "X" })
assert(Z().text == "Foo||Bar")
assert(LFGEnhanced.Filters.GetListingNote({ isWhisper = true, areaName = "Tanaris" }) == nil, "no blank note for whispers")
local whisper = MakeRow(true)
assert(whisper.lfgPlayerLocation == nil)
print("LastError=" .. tostring(LFG_PlayerLocations_LastError))
print("ROW TESTS PASSED")
'''
lua.execute(ROWS)

SORT = r'''
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
LFG_PlayerLocations_LastError = nil
MakeHost()
Load()
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
local groups = LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local players = LFGEnhanced.CreateListingPane(nil, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
local whispers = LFGEnhanced.CreateListingPane(nil, { classLabel = function() end, groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("whispers") })
function OurHeading(pane)
  for _, c in ipairs(pane.header.children or {}) do
    local isHost = false
    for _, b in pairs(pane.sortButtons) do if b == c then isHost = true end end
    if not isHost and not (c.points and c.points[1] and c.points[1][1] == "RIGHT") then return c end
  end
end
local ours = OurHeading
local gBtn, pBtn = ours(groups), ours(players)
assert(gBtn and pBtn and ours(whispers) == nil)
local arrowOf = function(btn) return btn.children[1] end
groups:LayoutHeader(225)
local p, rel, _, x, y = gBtn:GetPoint(1)
assert(p == "TOPRIGHT" and rel == groups.header and x == 217 and gBtn.height == 22)

-- listings (made-up names), host default order = by activity
LFGEnhanced.listings.group = {
  { name = "Far", isGroup = true, leader = { areaName = "Stranglethorn Vale" }, activity = "ZF", level = 50 },
  { name = "Unknown", isGroup = true, leader = { areaName = "Moonglade" }, activity = "BFD", level = 30 },
  { name = "AtDungeon", isGroup = true, leader = { areaName = "Stratholme" }, activity = "Strat", level = 58 },
  { name = "OtherContinent", isGroup = true, leader = { areaName = "Orgrimmar" }, activity = "Scholo", level = 60 },
  { name = "Nearby", isGroup = true, leader = { areaName = "Tanaris" }, activity = "ZF", level = 45 },
  { name = "SameZone", isGroup = true, areaName = "Orgrimmar", leader = { areaName = "Tirisfal Glades" }, activity = "SM", level = 35 },
  { name = "NoArea", isGroup = true, activity = "AAA", level = 20 },
}
local DEFAULT = "NoArea,Unknown,OtherContinent,SameZone,AtDungeon,Far,Nearby"
local NEAR = "AtDungeon,SameZone,Nearby,Far,OtherContinent,NoArea,Unknown"
local FAR = "OtherContinent,Far,Nearby,SameZone,AtDungeon,NoArea,Unknown"
LFGEnhanced.Present()
assert(groups.shownNames == DEFAULT, groups.shownNames)

local hostSort = LFGEnhancedCharacterDB.listingSort.group
local function own(kind) return LFG_PlayerLocationsCharDB.sort and LFG_PlayerLocationsCharDB.sort[kind] end

-- 1st click: nearest first (also when the host had Level sorting before)
groups.sortButtons.level:Click()
assert(hostSort.column == "level")
local before = LFGEnhanced.refreshes
gBtn:Click()
assert(own("group") == "near" and hostSort.column == nil, "own state, host back to its default order")
assert(groups.shownNames == NEAR, groups.shownNames)
assert(arrowOf(gBtn).shown and arrowOf(gBtn).art.coord[3] == 0)
assert(LFGEnhanced.refreshes == before + 1 and LFGEnhanced.lastKey == "lfgPlayerLocationsSort")

-- the list is redrawn even when the host's entries did not change
local sets = groups.sets
LFGEnhanced.Present()
assert(groups.shownNames == NEAR and groups.sets == sets + 1, "host refresh keeps the distance order")

-- 2nd click: farthest first (unknown still last); 3rd: default
gBtn:Click()
assert(own("group") == "far" and groups.shownNames == FAR, groups.shownNames)
assert(arrowOf(gBtn).art.coord[3] == 1)
gBtn:Click()
assert(own("group") == nil and not arrowOf(gBtn).shown and groups.shownNames == DEFAULT, groups.shownNames)

-- the host's own heading takes over: ours is dropped before the host sorts
gBtn:Click()
assert(groups.shownNames == NEAR)
groups.sortButtons.level:Click()
assert(own("group") == nil and not arrowOf(gBtn).shown and hostSort.column == "level")
assert(groups.shownNames == "NoArea,Unknown,SameZone,Nearby,Far,AtDungeon,OtherContinent", groups.shownNames)
-- a host heading click without our sort active changes nothing of ours
groups.sortButtons.level:Click()
assert(own("group") == nil and hostSort.column == "level" and hostSort.descending == true)

-- lists are separate
pBtn:Click()
assert(own("player") == "near" and own("group") == nil)
LFG_PlayerLocationsCharDB.sort.player = "far"
local players2 = LFGEnhanced.CreateListingPane(nil, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
assert(arrowOf(ours(players2)).shown and arrowOf(ours(players2)).art.coord[3] == 1)
gBtn.scripts.OnEnter(gBtn); assert(GameTooltip.shown and GameTooltip.title == "Location")
gBtn.scripts.OnLeave(gBtn); assert(not GameTooltip.shown)

-- proximity provider throws while sorting: unknown keys, no error, list still drawn
gBtn:Click()
LFGEnhanced.ProximityMode = "error"
LFGEnhanced.Present()
assert(groups.shownNames == DEFAULT, groups.shownNames)
LFGEnhanced.ProximityMode = "ok"
assert(LFG_PlayerLocations_LastError == nil, tostring(LFG_PlayerLocations_LastError))
print("SORT TESTS PASSED")

-- migration of a 1.4.0 choice (stored as the host's "distance" sort) --------
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
MakeHost()
LFGEnhancedCharacterDB.listingSort.group = { column = "distance", descending = true }    -- nearest first
LFGEnhancedCharacterDB.listingSort.player = { column = "distance", descending = false }  -- farthest first
Load()
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
local mg = LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local mp = LFGEnhanced.CreateListingPane(nil, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
assert(LFG_PlayerLocationsCharDB.sort.group == "near" and LFG_PlayerLocationsCharDB.sort.player == "far")
assert(LFGEnhancedCharacterDB.listingSort.group.column == nil and LFGEnhancedCharacterDB.listingSort.player.column == nil)
assert(LFG_PlayerLocationsCharDB.sortMigrated.group and LFG_PlayerLocationsCharDB.sortMigrated.player)
assert(arrowOf(ours(mg)).shown and arrowOf(ours(mp)).art.coord[3] == 1)
-- once only
LFG_PlayerLocationsCharDB.sort.group = nil
LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
assert(LFG_PlayerLocationsCharDB.sort.group == nil)

-- saved variables arrive after the panes: migrated then
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
MakeHost()
Load()
local lg = LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
LFGEnhancedCharacterDB.listingSort.group = { column = "distance", descending = false }
LFG_PlayerLocationsCharDB = { locationFilter = "zone" }
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
assert(LFG_PlayerLocationsCharDB.sort.group == "far" and LFGEnhancedCharacterDB.listingSort.group.column == nil)
assert(LFG_PlayerLocationsCharDB.locationFilter == "zone" and arrowOf(ours(lg)).shown)
-- no host distance sort: nothing to move, flag set anyway
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
MakeHost()
Load()
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
assert(LFG_PlayerLocationsCharDB.sort == nil and LFG_PlayerLocationsCharDB.sortMigrated.group == true)
print("SORT MIGRATION TESTS PASSED")

-- a host with its own Location heading: no heading or sorting from us -------
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
MakeHost()
LFGEnhancedCharacterDB.listingSort.group = { column = "distance", descending = false }
Load()
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
local body = CreateFrame("Frame", nil, CreateFrame("Frame"))
local ng = LFGEnhanced.CreateListingPane(body, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group", true) })
assert(ours(ng) == nil, "no own heading next to the host's")
local filterBtn
for _, c in ipairs(ng.header.children) do if c.points and c.points[1] and c.points[1][1] == "RIGHT" then filterBtn = c end end
assert(filterBtn and select(2, filterBtn:GetPoint(1)) == ng.sortButtons.distance, "filter button next to the host's Location heading")
assert(LFGEnhancedCharacterDB.listingSort.group.column == "distance", "host's own distance sort untouched")
assert(LFG_PlayerLocationsCharDB == nil or LFG_PlayerLocationsCharDB.sort == nil)
LFG_PlayerLocationsCharDB = { sort = { group = "far" } }
LFGEnhanced.listings.group = { { name = "B", activity = "B", leader = { areaName = "Orgrimmar" } }, { name = "A", activity = "A", leader = { areaName = "Stratholme" } } }
LFGEnhanced.Present()
assert(ng.shownNames == "A,B", "pane not re-sorted by us: " .. ng.shownNames)
print("NATIVE HOST TESTS PASSED")

-- load order: addon before host
LFGEnhanced = nil
allFrames = {}
Load()
MakeHost()
FireEvent("ADDON_LOADED", "SomethingElse")
FireEvent("ADDON_LOADED", "LFG - How It Should Be")
local late = MakeRow(false)
local e = { name = "Late", areaName = "Tanaris", activity = "ZF" }
SetListing(late, e); LayoutRow(late, 473, e)
assert(late.lfgPlayerLocation and late.lfgPlayerLocation.text.shown and late.height == 64)

-- host without a details panel: no blank notes (would show as empty note cards)
LFGEnhanced = nil
allFrames = {}
MakeHost({ noDetails = true })
Load()
assert(LFGEnhanced.Filters.GetListingNote({ areaName = "Tanaris" }) == nil)

-- host missing entirely: no errors
LFGEnhanced = nil
allFrames = {}
Load()
FireEvent("PLAYER_LOGIN")
print("LastError=" .. tostring(LFG_PlayerLocations_LastError))
print("ALL TESTS PASSED")
'''
lua.execute(SORT)

FILTER = r'''
-- Location filter ------------------------------------------------------------
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocations_LastError = nil
LFG_PlayerLocationsCharDB = nil
MakeHost()
Load()
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")   -- no saved data yet
-- Browse.lua: panel -> body -> panes, then the footer (count, Clear filters)
local panel = CreateFrame("Frame")
local body = CreateFrame("Frame", nil, panel)
local groups = LFGEnhanced.CreateListingPane(body, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local players = LFGEnhanced.CreateListingPane(body, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
local whispers = LFGEnhanced.CreateListingPane(CreateFrame("Frame"), { classLabel = function() end, groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("whispers") })
panel.resultCount = panel:CreateFontString()
-- Browse.lua MakeFilters (1.9.7+): a local "Clear filters" button; whether it
-- shows comes from UpdateClearFilters (asks Filters.HasHiddenListings)
local hostCleared = 0
local hostClear = CreateFrame("Button", nil, CreateFrame("Frame", nil, panel))
panel.UpdateClearFilters = function() hostClear.shown = LFGEnhanced.Filters.HasHiddenListings() end
hostClear:SetScript("OnClick", function()
  hostCleared = hostCleared + 1
  LFGEnhanced.Filters.ClearHiddenListings()
  LFGEnhanced.Present()
  panel.UpdateClearFilters()
end)
panel.UpdateClearFilters()
assert(not hostClear.shown)
RunTimers()

-- our header children: the Location heading and the filter button (anchored RIGHT)
local function parts(pane)
  local sortBtn, filterBtn
  for _, c in ipairs(pane.header.children or {}) do
    local isHost = false
    for _, b in pairs(pane.sortButtons) do if b == c then isHost = true end end
    if not isHost then
      if c.points and c.points[1] and c.points[1][1] == "RIGHT" then filterBtn = c else sortBtn = sortBtn or c end
    end
  end
  return sortBtn, filterBtn
end
local gSort, gFilter = parts(groups)
local pSort, pFilter = parts(players)
assert(gSort and gFilter and pSort and pFilter, "both lists get a filter button")
assert(select(2, parts(whispers)) == nil, "no filter button on the whisper list")
local p, rel, rp, x = gFilter:GetPoint(1)
assert(p == "RIGHT" and rel == gSort and rp == "LEFT" and x == -6, "filter button sits left of the Location heading")
assert(gFilter.width == 20 and gFilter.clicks[2] == "RightButtonUp")
local OFF_BORDER, ON_BORDER = 0.54, 0.96
assert(gFilter.border.colorTexture[1] == OFF_BORDER and gFilter.icon.alpha == 0.6 and gFilter.icon.atlas == "CircleMask")

local Matches = LFGEnhanced.Filters.Matches
local L = {
  at      = { areaName = "Stratholme", activity = "Stratholme" },
  zone    = { areaName = "Tirisfal Glades", activity = "Scarlet Monastery" },
  nearby  = { areaName = "Tanaris", activity = "Zul'Farrak" },
  far     = { areaName = "Stranglethorn Vale", activity = "Zul'Farrak" },
  other   = { areaName = "Orgrimmar", activity = "Scholomance" },
  unknown = { areaName = "Moonglade", activity = "Quests" },
  noarea  = { activity = "X" },
  group   = { isGroup = true, leader = { areaName = "Tirisfal Glades" }, activity = "SM" },
  blocked = { areaName = "Stratholme", activity = "Stratholme", blocked = true },
}
local function visible()
  local out = {}
  for _, k in ipairs({ "at", "zone", "nearby", "far", "other", "unknown", "noarea", "group", "blocked" }) do
    if Matches(L[k], {}, {}) then table.insert(out, k) end
  end
  return table.concat(out, ",")
end

-- off: host result only; footer unchanged
assert(visible() == "at,zone,nearby,far,other,unknown,noarea,group", visible())
panel.resultCount:SetText("9 listings")
assert(panel.resultCount.text == "9 listings")

-- the menu: title + 4 choices with the host's dot markup
gFilter:Click("LeftButton")
assert(LastMenu.title == "Location filter" and #LastMenu.radios == 4)
assert(LastMenu.radios[1].text == "All locations" and LastMenu.radios[1].isSelected())
assert(LastMenu.radios[2].text:find("<nearby>", 1, true) and LastMenu.radios[2].text:find("Up to 3 zones away", 1, true))
assert(LastMenu.radios[3].text:find("<near>", 1, true) and LastMenu.radios[4].text:find("portal", 1, true))
local before = LFGEnhanced.refreshes

-- up to 3 zones
LastMenu.radios[2].select()
assert(LFG_PlayerLocationsCharDB.locationFilter == "nearby" and LFGEnhanced.lastKey == "lfgPlayerLocationsFilter" and LFGEnhanced.refreshes == before + 1)
assert(visible() == "at,zone,nearby,group", visible())
panel.resultCount:SetText("4 listings")
assert(panel.resultCount.text == "4 listings · Within 3 zones", panel.resultCount.text)
panel.resultCount:SetText("")
assert(panel.resultCount.text == "", "no suffix on an empty count (status message shown instead)")
gFilter:Click(); assert(LastMenu.radios[2].isSelected() and not LastMenu.radios[1].isSelected())
for _, btn in ipairs({ gFilter, pFilter }) do
  assert(btn.border.colorTexture[1] == ON_BORDER and btn.icon.alpha == 1 and btn.icon.atlas == "CircleMask")
end

-- same zone
LastMenu.radios[3].select()
assert(visible() == "at,zone,group", visible())
panel.resultCount:SetText("3 listings")
assert(panel.resultCount.text == "3 listings · Same zone only")

-- at the dungeon (from the other list's button: one shared setting)
pFilter:Click(); LastMenu.radios[4].select()
assert(visible() == "at", visible())
assert(gFilter.icon.file == "portal" and pFilter.icon.file == "portal")
print("FILTER MENU TESTS PASSED")

-- tooltip
gFilter.scripts.OnEnter(gFilter)
assert(GameTooltip.title == "Location filter" and GameTooltip.lines[1]:find("in the dungeon or at its entrance", 1, true))
gFilter.scripts.OnLeave(gFilter); assert(not GameTooltip.shown)

-- right-click: show all
gFilter:Click("RightButton")
assert(LFG_PlayerLocationsCharDB.locationFilter == nil and visible() == "at,zone,nearby,far,other,unknown,noarea,group")
assert(gFilter.border.colorTexture[1] == OFF_BORDER)
gFilter.scripts.OnEnter(gFilter); assert(GameTooltip.lines[1] == "Showing all locations.")

-- "Clear filters" shows while the filter is on, and resets it too
gFilter:Click(); LastMenu.radios[3].select()
assert(hostClear.shown, "host's Clear filters button shown for the location filter")
local refreshesBefore = LFGEnhanced.refreshes
hostClear:Click()
assert(hostCleared == 1 and LFG_PlayerLocationsCharDB.locationFilter == nil and not hostClear.shown)
assert(LFGEnhanced.refreshes == refreshesBefore, "no extra refresh: the host refreshes after clearing")
assert(gFilter.border.colorTexture[1] == OFF_BORDER)
-- the host's own hidden listings still count
LFGEnhanced.hiddenCount = 2; panel.UpdateClearFilters(); assert(hostClear.shown)
hostClear:Click(); assert(not hostClear.shown and LFGEnhanced.hiddenCount == 0)

-- proximity provider broken: unknown distance, hidden while filtering
gFilter:Click(); LastMenu.radios[2].select()
LFGEnhanced.ProximityMode = "error"
assert(visible() == "", visible())
LFGEnhanced.ProximityMode = "ok"

-- no menu API: clicking steps through the choices
local menu = MenuUtil; MenuUtil = nil
gFilter:Click(); assert(LFG_PlayerLocationsCharDB.locationFilter == "zone")
gFilter:Click(); assert(LFG_PlayerLocationsCharDB.locationFilter == "dungeon")
gFilter:Click(); assert(LFG_PlayerLocationsCharDB.locationFilter == nil)
MenuUtil = menu
assert(LFG_PlayerLocations_LastError == nil, tostring(LFG_PlayerLocations_LastError))
print("FILTER TESTS PASSED")

-- saved setting is restored after the file ran (and a bad value means "all")
LFGEnhanced = nil
allFrames = {}
LFG_PlayerLocationsCharDB = nil
MakeHost()
Load()
local g2 = LFGEnhanced.CreateListingPane(CreateFrame("Frame", nil, CreateFrame("Frame")), { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local _, f2 = parts(g2)
assert(f2.border.colorTexture[1] == OFF_BORDER)
LFG_PlayerLocationsCharDB = { locationFilter = "zone" }
FireEvent("ADDON_LOADED", "LFG_PlayerLocations")
assert(f2.border.colorTexture[1] == ON_BORDER, "button redrawn when the saved setting arrives")
assert(LFGEnhanced.Filters.Matches({ areaName = "Tanaris", activity = "ZF" }) == false)
assert(LFGEnhanced.Filters.Matches({ areaName = "Tirisfal Glades", activity = "SM" }) == true)
LFG_PlayerLocationsCharDB.locationFilter = "bogus"
assert(LFGEnhanced.Filters.Matches({ areaName = "Moonglade", activity = "Q" }) == true)

-- host without Filters.Matches: no filter button, heading still there
LFGEnhanced = nil
allFrames = {}
MakeHost({ noMatches = true })
Load()
local g3 = LFGEnhanced.CreateListingPane(CreateFrame("Frame"), { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local s3, f3 = parts(g3)
assert(s3 and f3 == nil)
print("LastError=" .. tostring(LFG_PlayerLocations_LastError))
print("ALL FILTER TESTS PASSED")
'''
lua.execute(FILTER)
