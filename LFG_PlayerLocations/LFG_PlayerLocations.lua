-- LFG - Player Locations
--
-- Companion for "LFG - How It Should Be" (by Always Fourth). Shows where a
-- listed player (or a group's leader) is right now, directly in the Browse
-- rows instead of only in the hover tooltip:
--
--   Thrall                    Light's Hope Chapel    60  [roles]
--   Stratholme              ● Eastern Plaguelands
--
-- Line 2: the zone, with the host's coloured dungeon-distance dot (or its
-- portal icon when the player is already in/at the dungeon).
-- Line 1: the subzone, only when Blizzard reports one.
--
-- A "Location" column heading sorts by distance to the dungeon: nearest
-- first, farthest first, default order (same cycle as Level/Role). The
-- sorting itself is the host's own, unused "distance" sort; this addon only
-- adds the heading and stores the choice in the host's per-character sort
-- settings, so it is remembered.
--
-- The host addon is never modified. This file hooks the host's row factory at
-- runtime, so host updates keep working as long as its internal names stay the
-- same. If they change, rows simply stay as they are (one chat note at most);
-- the host's hover tooltip keeps working either way.
--
-- No extra server traffic: the zone comes with every Group Finder search
-- result. No /who lookups are made.

local HOST_NAME = "LFG - How It Should Be"

local TEXT_GAP = 14   -- minimum space between the host's text and ours
local DOT_GAP = 5     -- space between dot and zone text
local ICON_GAP = 4    -- host's gap between the name and its icons
local LEVEL_GAP = 8   -- keep clear of the level column
local MIN_WIDTH = 36  -- hide rather than show a few letters
local ZONE_COLOR = { 0.80, 0.76, 0.69 }
local SUBZONE_COLOR = { 0.66, 0.62, 0.55 }
local FALLBACK_DOT = 8
local FALLBACK_COLORS = {
    near = { 0.30, 0.90, 0.40 },
    nearby = { 1, 0.78, 0.18 },
    far = { 1, 0.48, 0.12 },
    otherContinent = { 1, 0.30, 0.25 },
    unknown = { 0.56, 0.56, 0.56 },
}

local host
local installed = false
local reportedError = false

-- Forever can hide Group Finder values while chat messaging is locked down
-- (same check the host uses before touching a value).
local function Readable(value, kind)
    if canaccessvalue and not canaccessvalue(value) then return nil end
    if kind and type(value) ~= kind then return nil end
    return value
end

local function Text(value)
    value = Readable(value, "string")
    return value and value:find("%S") and value or nil
end

local function Escape(value)
    return (value:gsub("|", "||"))
end

local function ReportError(err)
    if reportedError then return end
    reportedError = true
    LFG_PlayerLocations_LastError = tostring(err)
    print("|cff80b380LFG - Player Locations:|r could not show a location (" .. tostring(err)
        .. "). \"LFG - How It Should Be\" may have changed; its hover tooltip still works.")
end

local function GetArea(entry)
    if Readable(entry.isDelisted, "boolean") == true then return nil end
    local leader = Readable(entry.leader, "table")
    return Text(entry.areaName) or (leader and Text(leader.areaName)) or nil
end

local function GetProximity(entry, area)
    local provider = Readable(host.ActivityProximity, "table")
    if not provider or type(provider.Get) ~= "function" then return nil end
    local activities = Readable(entry.activities, "table")
    if not activities then
        local activity = Text(entry.activity)
        activities = activity and { activity } or nil
    end
    local ok, result = pcall(provider.Get, provider, area, Readable(entry.activityIDs, "table"), activities)
    return ok and Readable(result, "table") or nil
end

-- Returns zone label, subzone label (nil when the reported area is the zone).
local function Labels(area, proximity)
    local parent = proximity and Text(proximity.parentZoneName)
    if parent and parent:lower() ~= area:lower() then
        return Escape(parent), Escape(area)
    end
    return Escape(area), nil
end

-- Returns the horizontal space the dot needs (0 when there is no dot).
local function SetDot(dot, proximity)
    if not proximity then
        dot:Hide()
        return 0
    end
    if type(host.SetActivityProximityIcon) == "function" then
        local ok, width = pcall(host.SetActivityProximityIcon, dot, proximity)
        if ok and type(width) == "number" and width > 0 then
            dot:Show()
            return dot:GetWidth() + DOT_GAP
        end
    end
    local color = FALLBACK_COLORS[Readable(proximity.status, "string") or "unknown"] or FALLBACK_COLORS.unknown
    dot:SetAtlas("CircleMask", false)
    dot:SetSize(FALLBACK_DOT, FALLBACK_DOT)
    dot:SetVertexColor(color[1], color[2], color[3])
    dot:Show()
    return FALLBACK_DOT + DOT_GAP
end

-- X offset of a cell the host placed with SetPoint("TOPLEFT", x, y) on the row.
local function CellX(row, cell)
    local point, relativeTo, _, x = cell:GetPoint(1)
    if point == "TOPLEFT" and relativeTo == row and type(x) == "number" then return x end
end

-- Puts text right-aligned so that it ends `rightX` px after the anchor's left
-- edge and uses at most `available` px. Returns false when it does not fit.
local function Place(fontString, label, anchor, rightX, available)
    if not label or available < MIN_WIDTH then
        fontString:Hide()
        return false
    end
    fontString:SetText(label)
    local width = fontString:GetUnboundedStringWidth() or 0
    fontString:ClearAllPoints()
    fontString:SetPoint("RIGHT", anchor, "LEFT", rightX, 0)
    -- Longer labels get cut with "..." by the client.
    fontString:SetWidth(math.min(math.ceil(width) + 1, math.floor(available)))
    fontString:Show()
    return true
end

local function NameIconsWidth(row)
    local width = 0
    for _, icon in ipairs({ row.nameClassIcon, row.newPlayerFriendlyIcon }) do
        if type(icon) == "table" and type(icon.IsShown) == "function" and icon:IsShown() then
            width = width + ICON_GAP + (icon:GetWidth() or 0)
        end
    end
    return width
end

local function Layout(row)
    local loc = row.lfgPlayerLocation
    local activity, name = row.activity, row.name
    if not loc.zone then
        loc.zoneText:Hide()
        loc.subText:Hide()
        loc.dot:Hide()
        return
    end

    -- Both lines end at the same x: where the activity cell ends, or before
    -- the level column when that comes first.
    local activityX = CellX(row, activity)
    local right = activity:GetWidth() or 0
    local levelX = Readable(row.layoutLevelX, "number")
    if activityX and levelX then right = math.min(right, levelX - LEVEL_GAP - activityX) end

    -- Line 2: dot + zone, after the activity text.
    local used = math.ceil(activity:GetUnboundedStringWidth() or 0)
    if Place(loc.zoneText, loc.zone, activity, right, right - used - TEXT_GAP - loc.dotWidth) then
        loc.dot:ClearAllPoints()
        loc.dot:SetPoint("RIGHT", loc.zoneText, "LEFT", -DOT_GAP, 0)
        loc.dot:SetShown(loc.dotWidth > 0)
    else
        loc.dot:Hide()
    end

    -- Line 1: subzone, after the name and its icons.
    local nameX = type(name) == "table" and type(name.GetUnboundedStringWidth) == "function" and CellX(row, name)
    if loc.subzone and activityX and nameX then
        local nameRight = right + activityX - nameX
        local nameUsed = math.ceil(name:GetUnboundedStringWidth() or 0) + NameIconsWidth(row)
        Place(loc.subText, loc.subzone, name, nameRight, nameRight - nameUsed - TEXT_GAP)
    else
        loc.subText:Hide()
    end
end

local function Update(row)
    local loc = row.lfgPlayerLocation
    loc.zone, loc.subzone, loc.dotWidth = nil, nil, 0
    local entry = Readable(row.entry, "table")
    local area = entry and GetArea(entry)
    if area then
        local proximity = GetProximity(entry, area)
        loc.zone, loc.subzone = Labels(area, proximity)
        loc.dotWidth = SetDot(loc.dot, proximity)
    end
    Layout(row)
end

local function Hide(row)
    local loc = row.lfgPlayerLocation
    loc.zone, loc.subzone = nil, nil
    loc.zoneText:Hide()
    loc.subText:Hide()
    loc.dot:Hide()
end

local function Safe(fn, row)
    local ok, err = pcall(fn, row)
    if not ok then
        pcall(Hide, row)
        ReportError(err)
    end
end

local function MakeText(row, font, color)
    local text = row:CreateFontString(nil, "ARTWORK")
    text:SetFontObject(font or GameFontHighlightSmall)
    text:SetJustifyH("RIGHT")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(false)
    text:SetMaxLines(1)
    text:SetTextColor(color[1], color[2], color[3])
    text:Hide()
    return text
end

local function HookShown(region, row)
    if type(region) == "table" and type(region.SetShown) == "function" then
        hooksecurefunc(region, "SetShown", function() Safe(Layout, row) end)
    end
end

local function Attach(row)
    -- Browse rows only; the whisper list has its own layout.
    if row.lfgPlayerLocation or row.isWhisper ~= false then return end
    local activity = row.activity
    if type(activity) ~= "table" or type(activity.SetText) ~= "function"
        or type(activity.GetUnboundedStringWidth) ~= "function" then return end

    local font = activity:GetFontObject()
    local dot = row:CreateTexture(nil, "ARTWORK")
    dot:SetSize(FALLBACK_DOT, FALLBACK_DOT)
    dot:Hide()
    row.lfgPlayerLocation = {
        zoneText = MakeText(row, font, ZONE_COLOR),
        subText = MakeText(row, font, SUBZONE_COLOR),
        dot = dot,
        dotWidth = 0,
    }

    -- The host sets row.entry before the activity text, re-places the
    -- activity cell (SetWidth) on every resize and toggles the icons next to
    -- the name (SetShown) after filling a row.
    hooksecurefunc(activity, "SetText", function() Safe(Update, row) end)
    hooksecurefunc(activity, "SetWidth", function() Safe(Layout, row) end)
    HookShown(row.nameClassIcon, row)
    HookShown(row.newPlayerFriendlyIcon, row)
end

---------------------------------------------------------------------------
-- "Location" heading: sort by distance
---------------------------------------------------------------------------

local SORT_KEY = "distance"
local SORT_LABEL = "Location"
local SORT_HINT = "Sort by how far the player or group leader is from the dungeon: "
    .. "nearest first, then farthest first, then default order. Unknown locations stay at the bottom."
local SORT_ARROW = "Interface\\AddOns\\" .. HOST_NAME .. "\\SortDirection.tga"
local sortControls = {}

local function GetSort(kind)
    local db = Readable(LFGEnhancedCharacterDB, "table")
    local sorts = db and Readable(db.listingSort, "table")
    return sorts and Readable(sorts[kind], "table")
end

local function HideHostArrows(hostButtons)
    for _, hostButton in pairs(hostButtons) do
        if type(hostButton) == "table" and type(hostButton.GetChildren) == "function" then
            for _, child in ipairs({ hostButton:GetChildren() }) do
                if type(child.SetDescending) == "function" then child:Hide() end
            end
        end
    end
end

local function UpdateSortIndicator(kind)
    local control = sortControls[kind]
    if not control then return end
    local sort = GetSort(kind)
    local active = sort ~= nil and sort.column == SORT_KEY
    control.arrow:SetShown(active)
    if not active then return end
    -- The host's "descending" for distance means descending closeness, i.e.
    -- nearest first; draw that as the normal (ascending) arrow.
    local flip = sort.descending ~= true
    control.arrow.art:SetTexCoord(0, 1, flip and 1 or 0, flip and 0 or 1)
    HideHostArrows(control.hostButtons)
end

local function OnSortClick(kind)
    local sort = GetSort(kind)
    if not sort then return end
    if sort.column ~= SORT_KEY then
        sort.column, sort.descending = SORT_KEY, true
    elseif sort.descending then
        sort.descending = false
    else
        sort.column, sort.descending = nil, nil
    end
    UpdateSortIndicator(kind)
    if type(host.OnOptionsChanged) == "function" then
        local ok, err = pcall(host.OnOptionsChanged, "lfgPlayerLocationsSort")
        if not ok then ReportError(err) end
    end
end

local function AddSortButton(header, hostButtons, kind)
    local level = Readable(hostButtons, "table") and hostButtons.level
    if type(level) ~= "table" or type(level.SetPoint) ~= "function" then return end

    local button = CreateFrame("Button", nil, header)
    local label = button:CreateFontString(nil, "ARTWORK")
    label:SetFontObject(_G.LFGEnhancedHeadingFont or GameFontNormal)
    label:SetText(SORT_LABEL)
    label:SetPoint("LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    label:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
    local arrow = CreateFrame("Frame", nil, button)
    arrow:SetSize(14, 14)
    arrow:SetPoint("LEFT", label, "RIGHT", 3, 0)
    arrow:EnableMouse(false)
    arrow.art = arrow:CreateTexture(nil, "OVERLAY")
    arrow.art:SetAllPoints()
    arrow.art:SetTexture(SORT_ARROW)
    arrow.art:SetVertexColor(1, 0.82, 0, 1)
    arrow:Hide()
    button:SetSize(math.ceil(label:GetUnboundedStringWidth() or 60) + 3 + 14, 22)

    button:SetScript("OnClick", function() OnSortClick(kind) end)
    button:SetScript("OnEnter", function(self)
        label:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(SORT_LABEL)
        GameTooltip:AddLine(SORT_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        label:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
        GameTooltip:Hide()
    end)

    -- Same right edge as the location column in the rows: just before the
    -- level column, which the host places with SetPoint("TOPLEFT", x, y).
    hooksecurefunc(level, "SetPoint", function(_, point, x, y)
        if point ~= "TOPLEFT" or type(x) ~= "number" or type(y) ~= "number" then return end
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", header, "TOPLEFT", x - LEVEL_GAP, y)
        local height = level:GetHeight()
        if type(height) == "number" and height > 0 then button:SetHeight(height) end
    end)
    -- Clicking Level/Role switches away from distance: hide our arrow.
    for _, hostButton in pairs(hostButtons) do
        if type(hostButton) == "table" and type(hostButton.HookScript) == "function" then
            hostButton:HookScript("OnClick", function() UpdateSortIndicator(kind) end)
        end
    end

    sortControls[kind] = { button = button, arrow = arrow, hostButtons = hostButtons }
    UpdateSortIndicator(kind)
end

-- The Browse panes are built once, at login. Catch the group and player panes
-- (not the whisper list) and add the heading next to the host's own ones.
local function WrapListingPanes()
    local original = host.CreateListingPane
    if type(original) ~= "function" then return end
    host.CreateListingPane = function(parent, options)
        local ok, kind = pcall(function()
            if type(options) ~= "table" or options.classLabel ~= nil
                or type(options.createSortButtons) ~= "function" then return nil end
            return options.groupRoles and "group" or "player"
        end)
        if ok and kind then
            local createSortButtons = options.createSortButtons
            options.createSortButtons = function(header)
                local buttons = createSortButtons(header)
                local added, err = pcall(AddSortButton, header, buttons, kind)
                if not added then ReportError(err) end
                return buttons
            end
        end
        return original(parent, options)
    end
end

---------------------------------------------------------------------------
-- Install
---------------------------------------------------------------------------

-- Every Browse row creates its role badges right after its name, level and
-- activity cells, so the badge factory is where new rows can be caught.
local function OnRoleBadge(parent)
    local ok, err = pcall(function()
        local row = type(parent) == "table" and type(parent.GetParent) == "function" and parent:GetParent()
        if type(row) == "table" and row.roleBar == parent then Attach(row) end
    end)
    if not ok then ReportError(err) end
end

local function Install()
    if installed then return true end
    host = Readable(LFGEnhanced, "table")
    if not host or type(host.CreateRoleBadge) ~= "function" then return false end
    installed = true
    hooksecurefunc(host, "CreateRoleBadge", OnRoleBadge)
    WrapListingPanes()
    return true
end

-- Normally the host loads first (OptionalDeps). If not, hook as soon as it has
-- loaded; its Browse rows are only built at login or later.
if not Install() then
    local events = CreateFrame("Frame")
    events:RegisterEvent("ADDON_LOADED")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function(self, event, name)
        if (event == "ADDON_LOADED" and name == HOST_NAME) or event == "PLAYER_LOGIN" then
            if Install() or event == "PLAYER_LOGIN" then
                self:UnregisterAllEvents()
            end
        end
    end)
end
