"""Offline tests for LFG_PlayerLocations: Lua syntax check plus a run of the addon
against a small mock of the WoW API and of the "LFG - How It Should Be" row/pane code.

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

-- generic region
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
function Region:ClearAllPoints() self.points = {} end
function Region:SetWidth(w) self.width = w end
function Region:GetWidth() return self.width or 0 end
function Region:SetHeight(h) self.height = h end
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

local Frame = setmetatable({}, { __index = Region })
function Frame:CreateFontString() local f = new(FontString); f.parent = self; f.shown = true; return f end
function Frame:CreateTexture() local t = new(Texture); t.parent = self; t.shown = true; return t end
function Frame:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function Frame:UnregisterAllEvents() self.events = {} end
function Frame:SetScript(k, fn) self.scripts = self.scripts or {}; self.scripts[k] = fn end

allFrames = {}
function CreateFrame(kind, name, parent)
  local f = new(Frame); f.parent = parent; f.shown = true
  table.insert(allFrames, f)
  return f
end
function FireEvent(event, ...)
  for _, f in ipairs(allFrames) do
    if f.events and f.events[event] and f.scripts and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
GameFontHighlightSmall = { name = "GameFontHighlightSmall" }

function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) local r = table.pack(orig(...)); fn(...); return table.unpack(r, 1, r.n) end
end

function MakeHost()
  LFGEnhanced = {}
  local addon = LFGEnhanced
  function addon.CreateRoleBadge(parent, size) local b = CreateFrame("Frame", nil, parent); return b end
  addon.ActivityProximity = {}
  addon.ProximityMode = "ok"
  function addon.ActivityProximity:Get(area, ids, names)
    if addon.ProximityMode == "error" then error("boom") end
    local zones = { ["Light's Hope Chapel"] = "Eastern Plaguelands", ["Stratholme"] = "Stratholme" }
    if area == "Stratholme" then return { status = "near", atDungeon = true, label = "In dungeon or at entrance", parentZoneName = "Stratholme" } end
    if area == "Orgrimmar" then return { status = "otherContinent", label = "Different continent" } end
    return { status = "nearby", label = "2 zones away", parentZoneName = zones[area] }
  end
  function addon.SetActivityProximityIcon(texture, proximity)
    texture:SetShown(proximity ~= nil)
    if not proximity then return 0 end
    if proximity.atDungeon then texture:SetSize(14, 14); texture:SetTexture("portal") else texture:SetSize(8, 8); texture:SetAtlas("CircleMask") end
    return texture:GetWidth() + 5
  end
end

-- Mimics Listings.lua MakeListingRow + LayoutListingRow + SetListing
function MakeRow(isWhisper)
  local row = CreateFrame("Button", nil, nil)
  row.name = row:CreateFontString(); row.level = row:CreateFontString(); row.activity = row:CreateFontString()
  row.activity:SetFontObject({ name = "LFGEnhancedListingActivityFont" })
  row.nameClassIcon = row:CreateTexture(); row.nameClassIcon:SetSize(20, 20); row.nameClassIcon:Hide()
  row.newPlayerFriendlyIcon = CreateFrame("Button", nil, row); row.newPlayerFriendlyIcon:SetSize(16, 16); row.newPlayerFriendlyIcon:Hide()
  row.isWhisper = isWhisper
  row.roleBar = CreateFrame("Frame", nil, row)
  for i = 1, 3 do LFGEnhanced.CreateRoleBadge(row.roleBar, 22) end
  return row
end
function LayoutRow(row, wide, width)
  local levelX, rolesX, activityX
  if wide then
    local lastRolesX = width - 31 - 4 - 122 - 6
    local levelGap = 54
    levelX = math.min(math.floor(8 + (lastRolesX - 8) * 0.72), lastRolesX - levelGap)
    rolesX = levelX + levelGap
  else
    levelX = width - 31 - 4 - 28
    rolesX = width - 122 - 3
  end
  activityX = 8
  row.layoutLevelX = levelX
  row.name:SetPoint("TOPLEFT", 8, -6)
  row.activity:SetPoint("TOPLEFT", activityX, -24)
  row.activity:SetWidth(math.max(1, rolesX - activityX - 5))
end
function SetListing(row, entry)
  row.entry = entry
  if not entry then row:Hide(); return end
  row.name:SetText(entry.name)
  row.level:SetText("60")
  local activity = entry.activity or "-"
  if entry.activities and #entry.activities > 1 then activity = activity .. " +" .. (#entry.activities - 1) end
  row.activity:SetText(activity)
  row.newPlayerFriendlyIcon:SetShown(entry.friendly == true)
end
function Show(label, row)
  local loc = row.lfgPlayerLocation
  if not loc then print(label .. ": NOT ATTACHED"); return end
  local _, _, _, zx = loc.zoneText:GetPoint(1)
  local _, _, _, sx = loc.subText:GetPoint(1)
  print(string.format("%-16s L1 sub=%-24s shown=%-5s w=%-4s endX=%-4s | L2 zone=%-22s shown=%-5s w=%-4s endX=%-4s dot=%s/%s",
    label, string.format("%q", tostring(loc.subText.text)), tostring(loc.subText.shown), tostring(loc.subText.width), tostring(sx and sx + 8),
    string.format("%q", tostring(loc.zoneText.text)), tostring(loc.zoneText.shown), tostring(loc.zoneText.width), tostring(zx and zx + 8),
    tostring(loc.dot.shown), tostring(loc.dot.atlas or loc.dot.file)))
end
'''
lua.execute(MOCK)

TESTS = r'''
local function S(row) return row.lfgPlayerLocation.subText end
local function Z(row) return row.lfgPlayerLocation.zoneText end
local LHC = { name = "Thrall Doomhammer", areaName = "Light's Hope Chapel", activity = "Stratholme", activities = { "Stratholme" }, activityIDs = { 1 } }

-- 1) normal load order: host first, then addon
MakeHost()
assert(load(ADDON_SRC, "=LFG_PlayerLocations"))("LFG_PlayerLocations", {})
local row = MakeRow(false)
LayoutRow(row, true, 473)          -- default window: each list ~473 px wide
SetListing(row, LHC)
Show("default 473", row)
assert(Z(row).shown and Z(row).text == "Eastern Plaguelands" and S(row).shown and S(row).text == "Light's Hope Chapel")
local _, _, _, zx = Z(row):GetPoint(1); local _, _, _, sx = S(row):GetPoint(1)
assert(zx == sx, "both lines must end at the same x")
assert(zx + 8 <= row.layoutLevelX - 8, "must end before the level column")

LayoutRow(row, true, 573)          -- bigger window
Show("wide 573", row)
LayoutRow(row, false, 340)         -- compact layout
Show("compact 340", row)
assert(Z(row).shown)
LayoutRow(row, false, 220)         -- far too narrow
Show("too narrow 220", row)
assert(not Z(row).shown and not row.lfgPlayerLocation.dot.shown)

-- new-player icon appears after the row was filled -> subzone must re-layout
LayoutRow(row, true, 473)
SetListing(row, { name = "Averyveryverylongname Surname", friendly = true, areaName = "Light's Hope Chapel", activity = "Stratholme" })
Show("long name+icon", row)
assert(not S(row).shown or S(row).width < 60, "subzone must yield to a long name")

-- the area is the zone itself: no subzone line
SetListing(row, { name = "Thrall", areaName = "Tanaris", activity = "Zul'Farrak" })
Show("zone only", row)
assert(Z(row).text == "Tanaris" and not S(row).shown)

-- in the dungeon: portal icon, instance name once
SetListing(row, { name = "Jaina", areaName = "Stratholme", activity = "Stratholme", activities = { "Stratholme" }, activityIDs = { 1 } })
Show("at dungeon", row)
assert(Z(row).text == "Stratholme" and not S(row).shown and row.lfgPlayerLocation.dot.file == "portal")

-- group listing: leader's area
SetListing(row, { name = "Group", leader = { areaName = "Orgrimmar" }, activity = "Scholomance", activities = { "Scholomance", "Stratholme", "LBRS" }, activityIDs = { 1, 2, 3 } })
Show("group leader", row)
assert(Z(row).text == "Orgrimmar")

-- delisted / no area -> nothing
SetListing(row, { name = "Gone", areaName = "Orgrimmar", isDelisted = true, activity = "X" })
Show("delisted", row)
assert(not Z(row).shown and not S(row).shown and not row.lfgPlayerLocation.dot.shown)
SetListing(row, { name = "NoArea", activity = "X" })
assert(not Z(row).shown)

-- pipe characters are escaped
SetListing(row, { name = "Pipe", areaName = "Foo|Bar", activity = "X" })
Show("escaped", row)
assert(Z(row).text == "Foo||Bar")

-- provider throws -> area still shown, no dot
LFGEnhanced.ProximityMode = "error"
SetListing(row, { name = "Err", areaName = "Tanaris", activity = "ZF" })
Show("provider error", row)
assert(Z(row).text == "Tanaris" and not row.lfgPlayerLocation.dot.shown)
LFGEnhanced.ProximityMode = "ok"

-- whisper rows are left alone
local whisper = MakeRow(true)
Show("whisper row", whisper)
assert(whisper.lfgPlayerLocation == nil)

-- 2) reversed load order: addon before host
LFGEnhanced = nil
allFrames = {}
assert(load(ADDON_SRC, "=LFG_PlayerLocations"))("LFG_PlayerLocations", {})
MakeHost()
FireEvent("ADDON_LOADED", "SomethingElse")
FireEvent("ADDON_LOADED", "LFG - How It Should Be")
local late = MakeRow(false)
LayoutRow(late, true, 473)
SetListing(late, LHC)
Show("late install", late)
assert(late.lfgPlayerLocation and Z(late).shown)

-- 3) host missing entirely: no errors
LFGEnhanced = nil
allFrames = {}
assert(load(ADDON_SRC, "=LFG_PlayerLocations"))("LFG_PlayerLocations", {})
FireEvent("PLAYER_LOGIN")
print("host missing: OK, no error")
print("LastError=" .. tostring(LFG_PlayerLocations_LastError))
print("ALL TESTS PASSED")
'''
lua.execute(TESTS)

MOCK2 = r'''
-- children, scripts, colors, tooltip
local baseCreateFrame = CreateFrame
function CreateFrame(kind, name, parent)
  local f = baseCreateFrame(kind, name, parent)
  if parent then parent.children = parent.children or {}; table.insert(parent.children, f) end
  f.HookScript = function(self, k, fn)
    self.scripts = self.scripts or {}
    local old = self.scripts[k]
    self.scripts[k] = function(...) if old then old(...) end; fn(...) end
  end
  f.GetChildren = function(self) return table.unpack(self.children or {}) end
  f.GetHeight = function(self) return self.height or 0 end
  f.EnableMouse = function() end
  f.Click = function(self) if self.scripts and self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end end
  local ct = f.CreateTexture
  f.CreateTexture = function(self, ...) local t = ct(self, ...); t.SetAllPoints = function() end
    t.SetTexCoord = function(tt, a, b, c, d) tt.coord = { a, b, c, d } end; return t end
  return f
end
local function color(r, g, b) return { GetRGB = function() return r, g, b end } end
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR = color(1, 0.82, 0), color(1, 1, 1)
GameFontNormal = { name = "GameFontNormal" }
LFGEnhancedHeadingFont = { name = "LFGEnhancedHeadingFont" }
GameTooltip = { SetOwner = function() end, SetText = function(self, t) self.title = t end,
  AddLine = function(self, t) self.line = t end, Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end }

-- host: Listings.CreateListingPane + Browse.MakeSortButtons (level + role, host arrows)
function MakeHost2()
  MakeHost()
  local addon = LFGEnhanced
  addon.refreshes = 0
  addon.OnOptionsChanged = function(key) addon.refreshes = addon.refreshes + 1; addon.lastKey = key end
  LFGEnhancedCharacterDB = { listingSort = { group = {}, player = {}, whispers = {} } }
  function addon.CreateListingPane(parent, options)
    local pane = CreateFrame("Frame", nil, parent)
    local header = CreateFrame("Button", nil, pane)
    pane.header = header
    pane.sortButtons = options.createSortButtons(header)
    for _, b in pairs(pane.sortButtons) do b:SetHeight(22) end
    function pane:LayoutHeader(levelX) self.sortButtons.level:SetPoint("TOPLEFT", levelX, -4) end
    return pane
  end
  function addon.HostSortButtons(kind)
    return function(header)
      local buttons = {}
      for _, key in ipairs(kind == "player" and { "level", "role" } or { "level" }) do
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
        end)
        buttons[key] = b
      end
      return buttons
    end
  end
end
'''
lua.execute(MOCK2)

TESTS2 = r'''
LFGEnhanced = nil
allFrames = {}
MakeHost2()
assert(load(ADDON_SRC, "=LFG_PlayerLocations"))("LFG_PlayerLocations", {})
-- Browse.BuildPanel creates group, player and whisper panes
local groups = LFGEnhanced.CreateListingPane(nil, { groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("group") })
local players = LFGEnhanced.CreateListingPane(nil, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
local whispers = LFGEnhanced.CreateListingPane(nil, { classLabel = function() end, groupRoles = function() end, createSortButtons = LFGEnhanced.HostSortButtons("whispers") })

local function ours(pane)
  for _, c in ipairs(pane.header.children or {}) do
    local isHost = false
    for _, b in pairs(pane.sortButtons) do if b == c then isHost = true end end
    if not isHost then return c end
  end
end
local gBtn, pBtn = ours(groups), ours(players)
assert(gBtn and pBtn, "Location heading missing")
assert(ours(whispers) == nil, "whisper pane must not get a heading")
local arrowOf = function(btn) return btn.children[1] end

groups:LayoutHeader(225)
local p, rel, rp, x, y = gBtn:GetPoint(1)
print(string.format("group heading: %s of header at x=%s y=%s width=%s height=%s", p, tostring(x), tostring(y), tostring(gBtn.width), tostring(gBtn.height)))
assert(p == "TOPRIGHT" and rel == groups.header and x == 217 and gBtn.height == 22)

local sort = LFGEnhancedCharacterDB.listingSort.group
local function state(label)
  local a = arrowOf(gBtn)
  print(string.format("%-28s column=%-9s descending=%-5s ourArrow=%-5s coord=%s hostLevelArrow=%s refreshes=%d",
    label, tostring(sort.column), tostring(sort.descending), tostring(a.shown), a.art.coord and table.concat(a.art.coord, ",") or "-",
    tostring(groups.sortButtons.level.arrow.shown), LFGEnhanced.refreshes))
end
state("start")
assert(not arrowOf(gBtn).shown)

groups.sortButtons.level:Click()                 -- user sorted by level first
state("after Level click")
gBtn:Click()
state("Location click 1 (nearest)")
assert(sort.column == "distance" and sort.descending == true and arrowOf(gBtn).shown and not groups.sortButtons.level.arrow.shown)
assert(arrowOf(gBtn).art.coord[3] == 0, "nearest first = normal arrow")
gBtn:Click()
state("Location click 2 (farthest)")
assert(sort.column == "distance" and sort.descending == false and arrowOf(gBtn).art.coord[3] == 1)
gBtn:Click()
state("Location click 3 (default)")
assert(sort.column == nil and not arrowOf(gBtn).shown)
gBtn:Click()
groups.sortButtons.level:Click()                 -- switching to Level hides our arrow
state("Level click while distance")
assert(sort.column == "level" and not arrowOf(gBtn).shown)
assert(LFGEnhanced.refreshes == 4 and LFGEnhanced.lastKey == "lfgPlayerLocationsSort")

-- players pane is independent
pBtn:Click()
assert(LFGEnhancedCharacterDB.listingSort.player.column == "distance" and sort.column == "level")

-- remembered choice: a pane built when the setting is already "distance" shows the arrow
LFGEnhancedCharacterDB.listingSort.player = { column = "distance", descending = true }
local players2 = LFGEnhanced.CreateListingPane(nil, { createSortButtons = LFGEnhanced.HostSortButtons("player") })
assert(arrowOf(ours(players2)).shown, "remembered sort must show the arrow")

-- tooltip
gBtn.scripts.OnEnter(gBtn)
assert(GameTooltip.shown and GameTooltip.title == "Location")
gBtn.scripts.OnLeave(gBtn)
assert(not GameTooltip.shown)

-- rows still get locations with the pane wrapper installed
local row = MakeRow(false)
LayoutRow(row, true, 473)
SetListing(row, { name = "Thrall Doomhammer", areaName = "Light's Hope Chapel", activity = "Stratholme" })
assert(row.lfgPlayerLocation.zoneText.shown)
print("LastError=" .. tostring(LFG_PlayerLocations_LastError))
print("SORT TESTS PASSED")
'''
lua.execute(TESTS2)
