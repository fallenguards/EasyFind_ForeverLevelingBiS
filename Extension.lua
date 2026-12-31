-- EasyFind's side: the tile, its gain, best in slot and wish list marks
-- on EasyFind's gear rows, @upgrades judged by its scores, @bis and @wish,
-- and the settings page.
local _, ns = ...
local H, Best, Wish = ns.Host, ns.Best, ns.Wish
if not (H and Best and Wish) then return end
local API, L = ns.API, ns.L

local KEY = "flbis"
local ICON = "Interface\\AddOns\\EasyFind_ForeverLevelingBiS\\bis"
local LEVEL_FMT = type(UNIT_LEVEL_TEMPLATE) == "string" and UNIT_LEVEL_TEMPLATE or "Level %d"
local sformat = string.format

local function DB()
    EasyFindForeverLevelingBiSDB = EasyFindForeverLevelingBiSDB or {}
    return EasyFindForeverLevelingBiSDB
end

-- Switches are saved only while off.
local function On(off)
    return not DB()[off]
end

local function Set(off, on)
    if on then
        DB()[off] = nil
    else
        DB()[off] = true
    end
end

-- The worn piece beside our rows' tooltips without Shift: off until set.
local function Compare()
    return DB().compare == true
end

local function SetCompare(on)
    DB().compare = on or nil
end

-- ==== @upgrades =============================================================

local judged = {}
local judging = false

local function Judge(itemID)
    H.stats.judges = H.stats.judges + 1
    if not H.IsGear(itemID) then return nil end
    local verdict, gain = H.UpgradePercent(itemID)
    if verdict ~= nil then judged[itemID] = true end
    return verdict, gain
end

local function SetJudging(on)
    if on == judging or not API.RegisterUpgradeJudge then return end
    judging = on
    if on then
        API.RegisterUpgradeJudge({ extension = KEY, rate = Judge })
    else
        API.UnregisterUpgradeJudge(KEY)
        judged = {}
    end
    if API.RefreshUpgrades then API.RefreshUpgrades() end
    -- The Pawn extension judges when this one does not.
    API.Fire(KEY, "judgeChanged", on)
end

-- ==== marks on EasyFind's rows ==============================================

-- After the row's subtext: the gain as its tooltip writes it, BiS, the
-- wish lists the item is on. Own list rows take the gain alone; @upgrades
-- rows judged here show the percent already.
local function Parts(row)
    Wish.Touch()
    local id = row.itemID
    if not id or row.flbisRow then return nil end
    local out
    local own = row.flbisList
    if On("noGain") and H.IsGear(id) and not (judging and row.upgradeSlot) then
        out = H.GainText(id)
    end
    -- A slot's gear of a level to come: its gain then, and that level.
    local laterText, level = H.LaterText(id)
    if own and level then
        local need = sformat(LEVEL_FMT, level)
        out = laterText and On("noGain") and (laterText .. ", " .. need) or need
    end
    if not own and On("noBest") and Best.IsBest(id) then
        out = out and (out .. ", " .. L["BEST_MARK"]) or L["BEST_MARK"]
    end
    if not own and On("noWish") then
        local names = Wish.Names(id)
        if names then out = out and (out .. ", " .. names) or names end
    end
    return out
end

-- The item as it is rated (its best random suffix), where Forever Leveling
-- BiS adds its lines, the worn piece beside it as the Adventure Guide's.
local function Tooltip(row, tooltip)
    local id = row.itemID
    if not id then return false end
    local link = H.link[id] or ("item:" .. id)
    if CreateBaseTooltipInfo and tooltip.ProcessInfo then
        local info = CreateBaseTooltipInfo("GetHyperlink", link)
        info.compareItem = true
        tooltip:ProcessInfo(info)
    else
        tooltip:SetHyperlink(link)
    end
    return true
end

-- On hover, what each gesture does.
local function Hint(row)
    if not row.itemID then return nil end
    return { click = L["HINT_SLOT"], alt = Best.SourcesWord(row), ctrl = L["HINT_TRYON"], shift = L["HINT_LINK"] }
end

-- ==== a list of gear saved as a shopping list ===============================

-- The gear a list names that the character does not hold, once each.
local function ToGet(rows)
    local out, seen = {}, {}
    for i = 1, #rows do
        local id = rows[i].flbisList and not rows[i].flbisNameless and rows[i].itemID
        if id and not seen[id] and (C_Item.GetItemCount(id, true) or 0) == 0 then
            seen[id] = true
            out[#out + 1] = rows[i]
        end
    end
    return out
end

local function ListLabel(rows, scoped)
    if not scoped then return nil end
    local n = #ToGet(rows)
    if n < 2 then return nil end
    return sformat(L["LIST_CHECKLIST_FMT"], n), n
end

local function ListTip(rows, scoped)
    if not scoped then return nil end
    return { text = L["LIST_CHECKLIST_TIP"], rows = ToGet(rows) }
end

local function SaveList(rows)
    local entries = {}
    for _, row in ipairs(ToGet(rows)) do
        entries[#entries + 1] = { ref = "item:" .. row.itemID, line = { link = "item", item = row.itemID, target = 1 } }
    end
    if #entries == 0 then return end
    local noteID = API.LinkedChecklist(KEY, "gear", L["NOTE_TITLE"], true)
    if not noteID then return print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. L["NEED_NOTES"]) end
    API.SyncChecklist(noteID, entries)
    API.OpenNote(noteID)
end

-- ==== registration ==========================================================

local function OpenHost()
    local open = SlashCmdList and SlashCmdList.FOREVERLEVELINGBIS
    if open then open("") end
end

local function ToggleTracker()
    if type(ForeverLevelingBiS_ToggleWishList) == "function" then ForeverLevelingBiS_ToggleWishList() end
end

local function Settings(page, kit)
    local below = kit.Title(page, L["EXT_NAME"], L["SETTINGS_HINT"])
    local switches = {
        { "noGain", L["OPT_GAIN"] },
        { "noBest", L["OPT_BEST"] },
        { "noWish", L["OPT_WISH"] },
        { "noJudge", L["OPT_JUDGE"], L["OPT_JUDGE_TIP"] },
    }
    for i = 1, #switches do
        local off, label, tip = switches[i][1], switches[i][2], switches[i][3]
        local box = kit.Checkbox(page, label,
            function() return On(off) end,
            function(on)
                Set(off, on)
                if off == "noJudge" then SetJudging(on) end
                if API.RefreshRowDecorations then API.RefreshRowDecorations() end
            end, tip)
        -- The first 8 left of the title: its label under the title's first letter.
        box:SetPoint("TOPLEFT", below, "BOTTOMLEFT", i == 1 and -8 or 0, i == 1 and -8 or -4)
        below = box
    end
    kit.Checkbox(page, L["OPT_COMPARE"], Compare, SetCompare):SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -4)
end

API.RegisterExtension({
    id = KEY,
    name = L["EXT_NAME"],
    description = L["EXT_DESC"],
    icon = ICON,
    keywords = { "bis", "best in slot", "wish list" },
    open = Best.Show,
    menu = function()
        return {
            { kind = "action", label = L["WISH_LABEL"], onClick = Wish.Show },
            { kind = "action", label = L["MENU_UPGRADES"], onClick = function() API.ShowScope("upgrades") end },
            { kind = "separator" },
            { kind = "action", label = L["MENU_OPEN"], onClick = OpenHost },
            { kind = "action", label = L["MENU_TRACKER"], onClick = ToggleTracker },
        }
    end,
    settings = Settings,
    resetSettings = function()
        local db = DB()
        db.noGain, db.noBest, db.noWish, db.noJudge, db.compare = nil, nil, nil, nil, nil
        SetJudging(true)
        if API.RefreshRowDecorations then API.RefreshRowDecorations() end
    end,
    options = { { label = L["OPT_COMPARE"], get = Compare, set = SetCompare } },
})

if (API.MINOR or 0) >= 22 and API.RegisterListAction and API.LinkChecklists then
    API.LinkChecklists(KEY, { category = { key = "ForeverLevelingBiS", label = L["EXT_NAME"] }, items = true })
    API.RegisterListAction({ key = KEY, extension = KEY, kind = "checklist", label = ListLabel, onClick = SaveList, tooltip = ListTip })
end

API.RegisterSearchProvider({
    key = Best.KEY,
    label = L["BEST_LABEL"],
    extension = KEY,
    catalog = true,
    icon = ICON,
    words = { "bis", "best in slot" },
    aliases = { "bis" },
    lazy = true,
    rows = Best.Rows,
    pages = Best.Pages,
    browse = Best.Browse,
    select = Best.Open,
    tooltip = Tooltip,
    compare = Compare,
    hint = Hint,
})

API.RegisterSearchProvider({
    key = Wish.KEY,
    label = L["WISH_LABEL"],
    extension = KEY,
    icon = ICON,
    words = { "wish list", "wishlist" },
    aliases = { "wish", "wishlist" },
    lazy = true,
    rows = Wish.Rows,
    pages = Wish.Pages,
    select = Best.Open,
    tooltip = Tooltip,
    compare = Compare,
    hint = Hint,
})

API.RegisterRowDecorator({
    id = KEY,
    label = L["EXT_NAME"],
    applies = function(row) return Parts(row) ~= nil end,
    subtext = Parts,
})

-- Whether @upgrades is judged here; the Pawn extension asks at login.
API.RegisterAction(KEY, "judges", function() return judging end)
API.RegisterAction(KEY, "stats", Best.Stats)
API.RegisterAction(KEY, "rebuild", Best.Rebuild)
API.RegisterAction(KEY, "explain", Best.Explain)

H.OnPublish(function()
    local st = H.stats
    if API.RefreshRowDecorations then
        st.decorRefreshes = st.decorRefreshes + 1
        API.RefreshRowDecorations()
    end
    if judging and next(judged) and API.RefreshUpgrades then
        st.upgradeRefreshes = st.upgradeRefreshes + 1
        API.RefreshUpgrades()
    end
end)

H.OnReady(function()
    if On("noJudge") then SetJudging(true) end
end)
