-- Forever Leveling BiS's word on gear: its gain over what the character
-- wears and the item's score, asked through its public API
-- (ForeverLevelingBiS_API) a few items a frame, and kept until the gear,
-- level, spec, weights or armor setting change. Nothing of its code or
-- data is copied.
local _, ns = ...
local IsAddOnLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
if not (IsAddOnLoaded and IsAddOnLoaded("ForeverLevelingBiS")) then return end

local L = ns.L
local function Say(text)
    print("|cff66ccff" .. L["EXT_NAME"] .. ":|r " .. text)
end

local API = EasyFind and EasyFind.API
if not (API and API.VERSION == 1 and (API.MINOR or 0) >= 10) then return Say(L["NEEDS_EASYFIND"]) end
local FLB = ForeverLevelingBiS_API
if not (type(FLB) == "table" and (FLB.version or 1) >= 2) then return Say(L["NEEDS_HOST"]) end

local C_Item, C_Timer = C_Item, C_Timer
local GetItemInfoInstant, RequestLoad = C_Item.GetItemInfoInstant, C_Item.RequestLoadItemDataByID
local debugprofilestop = debugprofilestop
local sformat, tconcat, tsort = string.format, table.concat, table.sort
local floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min

local RATE_BUDGET_MS = 4     -- rating time per frame
local RATE_FAST_MS = 12      -- while the player waits on @bis's ranking
local SETTLE_DELAY = 1       -- seconds after its change signal
local CHAR_SETTLE_DELAY = 12 -- seconds after login: it picks the character's saved entry late
local BIND_ON_EQUIP = 2
local REQ_GAP = 5            -- a drop naming no required level needs its item level less this, as @upgrades reads it
local LATER = { later = true } -- GetGain's option (its v4): gear for a level to come
local SUFFIX_LINK = "item:%d::::::::::::1:%d" -- an item with one bonus list: its random suffix
local MAX_TRIES = 3          -- loads an item may report done while still unready, before it counts as unwearable until a change

ns.API, ns.FLB = API, FLB

-- Module state in one table (upvalue limit).
local H = {
    ready = false,
    gen = 1,          -- bumped when every verdict goes stale
    gain = {},        -- itemID -> gain, false when the character cannot wear it now
    later = {},       -- itemID -> gain over what is worn, for gear of a level to come
    req = {},         -- itemID -> the level that gear needs
    score = {},       -- itemID -> score, for a gain's percent
    itemLevel = {},   -- itemID -> item level, read with a gain: equal scores' order
    floor = {},       -- itemID -> the level its sources open at, set by @bis (a quest's level); nil: a dungeon's only
    dropLevel = {},   -- itemID -> its dungeon's lowest creature level, when a dungeon's trash drops it
    zeroLevel = {},   -- itemID -> sold gear naming no required level: its vendor's zone's lowest level
    dropSide = {},    -- itemID -> "A" or "H": that dungeon is one side's
    reqLevel = {},    -- itemID -> its required level, from EasyFind's data: past reach, never asked or loaded
    AHEAD_MAX = 10,   -- levels a slot page's look ahead reaches at most
    link = {},        -- itemID -> the link it is rated as: its best random suffix
    suffixOf = {},    -- suffix cache key -> best bonus list, this gen
    suffixGen = 0,
    ratedGen = {},    -- itemID -> gen its verdict is of
    queue = {}, head = 1, queued = {},
    pending = {},     -- itemID -> true: it waits on item data
    wantLater = {},   -- itemID -> true: its gain at a level to come is asked too (a slot page was shown)
    tries = {},       -- itemID -> data waits this gen
    facts = { quality = {}, itemLevel = {}, req = {}, bind = {} }, -- itemID -> as its load gave them
    dead = {},        -- itemID -> true: the client could not load it; never asked again
    stats = { rates = 0, ms = 0, publishes = 0, dead = 0, gaveUp = 0,
              gainMs = 0, laterCalls = 0, laterMs = 0, infoMs = 0, scoreCalls = 0, scoreMs = 0,
              suffixCalls = 0, suffixMs = 0,
              judges = 0, upgradeRefreshes = 0, decorRefreshes = 0 },
    settled = false,
    fast = false,     -- @bis's build: the player waits on it
    stale = false,
    sig = nil,
    listeners = {},
    readyFns = {},
    ITEM_FLOOR = -1,  -- a floor of a quest with no known level: the item's level less REQ_GAP
}
ns.Host = H

local SKIP_LOCS = {
    [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true, INVTYPE_TABARD = true,
    INVTYPE_BODY = true, INVTYPE_AMMO = true, INVTYPE_QUIVER = true,
}

function H.EquipLoc(itemID)
    local loc = select(4, GetItemInfoInstant(itemID))
    if not loc or SKIP_LOCS[loc] then return nil end
    return loc
end

function H.IsGear(itemID)
    return itemID ~= nil and H.EquipLoc(itemID) ~= nil
end

-- False for an armor or weapon type the class never learns (a mage's
-- plate): read from the client's own item table, so nothing loads.
function H.CanEverWear(itemID)
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
    local judged = ns.Proficiency.judged[classID]
    if not (judged and judged[subclassID]) then return true end
    local mine = ns.Proficiency[select(2, UnitClass("player"))]
    return not mine or mine[classID][subclassID] == true
end

-- The level item `id`'s sources open at, its dungeon drop's level and
-- side, and its required level; a change rates it again.
function H.SetFloor(id, level, dropLevel, dropSide, reqLevel, zeroLevel)
    if H.floor[id] ~= level or H.dropLevel[id] ~= dropLevel or H.dropSide[id] ~= dropSide
        or H.reqLevel[id] ~= reqLevel or H.zeroLevel[id] ~= zeroLevel then
        H.floor[id], H.dropLevel[id], H.dropSide[id], H.reqLevel[id] = level, dropLevel, dropSide, reqLevel
        H.zeroLevel[id] = zeroLevel
        H.ratedGen[id] = nil
    end
end

local SIDES = { Alliance = "A", Horde = "H" }

-- The level a dungeon's drop opens at, nil for the other side's: a bind on
-- equip one from the auction house at its own level, else one naming no
-- required level at its dungeon's.
local function DropOpens(id, req, minLevel, bind)
    if bind == BIND_ON_EQUIP then return minLevel end
    local side = H.dropSide[id]
    if side and side ~= SIDES[UnitFactionGroup("player")] then return nil end
    return req > 0 and req or H.dropLevel[id]
end

-- Its quality, item level, required level and binding: kept from its load,
-- as thousands loading push each other out of the client's cache (a level
-- 29 hunter's picks gone a frame later, 2026-12-09).
local function Facts(id)
    local f = H.facts
    local _, _, quality, itemLevel, req, _, _, _, _, _, _, _, _, bind = C_Item.GetItemInfo(id)
    if req then
        f.quality[id], f.itemLevel[id], f.req[id], f.bind[id] = quality, itemLevel, req, bind
        return quality, itemLevel, req, bind
    end
    return f.quality[id], f.itemLevel[id], f.req[id], f.bind[id]
end

-- Item `id` with the random suffix that scores best, nil for an item
-- without; true second while loading. A suffix's stats are a share of a
-- budget set by item level, quality and slot, so below hit caps (no hit
-- priced) every armor piece of one tree and budget has the same best one.
-- A weapon's own: a caster suffix cuts its DPS.
local function BestLink(id)
    local tree = ns.Suffixes.items[id]
    if not tree then return nil end
    local quality, itemLevel = Facts(id)
    if not itemLevel then return nil, true end
    if H.suffixGen ~= H.gen then
        H.suffixOf, H.suffixGen = {}, H.gen
        H.hitPriced = FLB.GetHit ~= nil and FLB.GetHit() ~= nil
    end
    local _, _, _, loc, _, classID, subclassID = GetItemInfoInstant(id)
    local key = classID ~= 2 and not H.hitPriced
        and sformat("%d:%d:%d:%s:%d", tree, itemLevel, quality, loc, subclassID)
    local bonus = key and H.suffixOf[key]
    if not bonus then
        local st, t, best = H.stats, debugprofilestop(), nil
        local lists = ns.Suffixes.trees[tree]
        for i = 1, #lists do
            local score, loading = FLB.ScoreItem(sformat(SUFFIX_LINK, id, lists[i]))
            if loading then return nil, true end
            if score and (not best or score > best) then best, bonus = score, lists[i] end
        end
        st.suffixCalls, st.suffixMs = st.suffixCalls + #lists, st.suffixMs + debugprofilestop() - t
        if not bonus then return nil end
        if key then H.suffixOf[key] = bonus end
    end
    return sformat(SUFFIX_LINK, id, bonus)
end

local rater = CreateFrame("Frame")
rater:Hide()
local loader = CreateFrame("Frame")

local publishPending = false
local function Publish()
    if publishPending then return end
    publishPending = true
    C_Timer.After(0, function()
        publishPending = false
        local stale = H.stale
        H.stale = false
        H.stats.publishes = H.stats.publishes + 1
        for i = 1, #H.listeners do H.listeners[i](stale) end
    end)
end

function H.OnPublish(fn)
    H.listeners[#H.listeners + 1] = fn
end

-- No verdict for this gen: unwearable until the next change.
local function GiveUp(id)
    H.pending[id] = nil
    H.gain[id], H.later[id], H.req[id], H.score[id] = false, nil, nil, nil
    H.ratedGen[id] = H.gen
    H.settled = true
end

-- Its load result comes only for a load asked by id: without the ask,
-- 2,095 loaded items waited for good and every slot read as worn (2026-12-02).
local function Wait(id)
    H.pending[id] = true
    H.settled = true
    loader:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    RequestLoad(id)
end

local function Rate(id)
    local st = H.stats
    st.rates = st.rates + 1
    -- Answered without a load: gear never worn, or past your level or a
    -- slot page's reach (a build's thousands of calls and loads stuttered).
    local known = H.reqLevel[id]
    if not H.CanEverWear(id)
        or (known and known > UnitLevel("player") + (H.wantLater[id] and H.AHEAD_MAX or 0)) then
        H.gain[id], H.later[id], H.req[id], H.score[id] = false, nil, nil, nil
        H.ratedGen[id], H.tries[id], H.settled = H.gen, nil, true
        return
    end
    local t = debugprofilestop()
    local gain, loading = FLB.GetGain(id)
    if gain == nil and loading then return Wait(id) end
    -- Rated as its window ranks one: with its best random suffix.
    local link
    if gain ~= nil or H.wantLater[id] then
        link, loading = BestLink(id)
        if loading then return Wait(id) end
        if link and gain ~= nil then
            gain, loading = FLB.GetGain(link)
            if gain == nil and loading then return Wait(id) end
        end
    end
    local ask = link or id
    local t2 = debugprofilestop()
    st.gainMs = st.gainMs + t2 - t
    local later
    if gain == nil and H.wantLater[id] and FLB.version >= 4 then
        later, loading = FLB.GetGain(ask, nil, LATER)
        t = debugprofilestop()
        st.laterCalls, st.laterMs = st.laterCalls + 1, st.laterMs + t - t2
        t2 = t
        if later == nil and loading then return Wait(id) end
    end
    -- Its level check reads its own item data: gear it lacks passed at any
    -- level (118 upgrades above a level 14 mage's, raid and other, 2026-12-02),
    -- so the client's required level decides too. Forever names none for many
    -- drops (Naxxramas' Glacial Mantle). Read only for a gain: the read
    -- loads an uncached item, and most have none. Its own data names level 0
    -- for many (Argent Crusader, item level 62: a gain at 35, 2026-12-05).
    local minLevel, level
    if gain or later then
        local _, itemLevel, req, bind = Facts(id)
        t = debugprofilestop()
        st.infoMs = st.infoMs + t - t2
        if not req then return Wait(id) end
        H.itemLevel[id] = itemLevel
        level = UnitLevel("player")
        minLevel = req
        if minLevel == 0 then minLevel = H.zeroLevel[id] or (itemLevel and itemLevel - REQ_GAP) or 0 end
        -- A quest's reward needs the quest doable (@bis sets the level).
        local floor = H.floor[id]
        if floor == nil and not H.dropLevel[id] then floor = 0 end
        if floor == H.ITEM_FLOOR then floor = itemLevel and itemLevel - REQ_GAP or 0 end
        local opens = floor and max(minLevel, floor)
        if H.dropLevel[id] then
            local drop = DropOpens(id, req, minLevel, bind)
            opens = opens and drop and min(opens, drop) or opens or drop
        end
        if not opens then
            gain, later = nil, nil
        else
            minLevel = opens
            if gain and minLevel > level then gain, later = nil, gain end
        end
    end
    H.gain[id] = gain or false
    H.later[id] = later
    H.link[id] = link
    H.req[id] = later and max(minLevel, level + 1) or nil
    if gain or later then
        t = debugprofilestop()
        H.score[id] = FLB.ScoreItem(ask)
        st.scoreCalls, st.scoreMs = st.scoreCalls + 1, st.scoreMs + debugprofilestop() - t
    else
        H.score[id] = nil
    end
    H.ratedGen[id] = H.gen
    H.tries[id] = nil
    H.settled = true
end

-- Gear unwearable now, asked again for its gain at a level to come, at
-- once: a slot page's look ahead (asked for all, it doubled @bis's ranking).
function H.RateLater(ids)
    for i = 1, #ids do
        local id = ids[i]
        if not H.wantLater[id] and not H.dead[id] then
            H.wantLater[id] = true
            if H.ready and not H.pending[id] then Rate(id) end
        end
    end
end

-- Rated unless its verdict is of this gen; the old verdict shows meanwhile.
function H.Want(id)
    if not H.ready or H.dead[id] or H.ratedGen[id] == H.gen or H.pending[id] or H.queued[id] then return end
    H.queued[id] = true
    H.queue[#H.queue + 1] = id
    rater:Show()
end

function H.IsRated(id)
    return H.ratedGen[id] == H.gen or H.pending[id] == true or H.dead[id] == true
end

rater:SetScript("OnUpdate", function(self)
    local start = debugprofilestop()
    local stop = start + (H.fast and RATE_FAST_MS or RATE_BUDGET_MS)
    while H.head <= #H.queue do
        local id = H.queue[H.head]
        H.head = H.head + 1
        H.queued[id] = nil
        if H.ratedGen[id] ~= H.gen then Rate(id) end
        if debugprofilestop() > stop then
            H.stats.ms = H.stats.ms + debugprofilestop() - start
            return
        end
    end
    H.stats.ms = H.stats.ms + debugprofilestop() - start
    self:Hide()
    H.queue, H.head = {}, 1
    if H.settled then
        H.settled = false
        Publish()
    end
end)

-- An item the client failed to load stays unwearable: asked again, it
-- failed again every frame (22% CPU, 2026-12-02).
loader:SetScript("OnEvent", function(self, _, itemID, success)
    if not H.pending[itemID] then return end
    H.pending[itemID] = nil
    if next(H.pending) == nil then self:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
    if success == false then
        H.dead[itemID] = true
        H.stats.dead = H.stats.dead + 1
        GiveUp(itemID)
        return Publish()
    end
    -- Only the item's own loads count: a re-ask while it loads is no try.
    local tries = (H.tries[itemID] or 0) + 1
    H.tries[itemID] = tries
    if tries > MAX_TRIES then
        H.stats.gaveUp = H.stats.gaveUp + 1
        GiveUp(itemID)
        return Publish()
    end
    -- Its facts kept while the client holds it; rated in the rater's frame
    -- budget (rated here, a burst of loads took 140 ms frames, 2026-12-09).
    Facts(itemID)
    H.Want(itemID)
end)

-- Its verdict now: gain (false: cannot wear it now) and score, or nil
-- before the first rating.
function H.Verdict(id)
    H.Want(id)
    local gain = H.gain[id]
    if gain == nil then return nil end
    return gain, H.score[id]
end

local function Percent(gain, score)
    local base = score and score - gain
    return base and base > 0 and gain / base * 100 or nil
end

local function Format(gain, score, bare)
    local text = sformat("%+.1f", gain)
    if text == "+0.0" or text == "-0.0" then return nil end
    local pct = not bare and Percent(gain, score)
    if pct and abs(pct) >= 1 and abs(pct) < 1000 then
        text = text .. sformat(" (%+d%%)", pct < 0 and ceil(pct - 0.5) or floor(pct + 0.5))
    end
    return text, gain > 0
end

-- "+6.1 (+8%)" as its tooltip writes a gain, the percent only where it
-- says something; second value true for a gain, false for a loss.
function H.GainText(id, bare)
    local gain, score = H.Verdict(id)
    if not gain then return nil end
    return Format(gain, score, bare)
end

-- Gear for a level to come: its gain over what is worn now as text (nil
-- for none) and the level it needs; nil for gear of now or none.
function H.LaterText(id)
    local later = H.later[id]
    if not later then return nil end
    return Format(later, H.score[id]), H.req[id]
end

-- For @upgrades: the percent, true for a gain with no base (an empty
-- slot; with the gain to sort by, MINOR 16), false for none, nil while unrated.
function H.UpgradePercent(id)
    local gain, score = H.Verdict(id)
    if gain == nil then return nil end
    if not gain or gain <= 0 or sformat("%.1f", gain) == "0.0" then return false end
    local pct = Percent(gain, score)
    if not pct then return true, gain end
    return max(1, floor(pct + 0.5))
end

-- What its verdicts depend on: spec, weapon setup, level, worn gear,
-- weights and its armor setting (read from its saved settings). Any worn
-- piece counts for every slot: its scores price set bonuses and hit caps.
local function Signature()
    local spec, setup = FLB.GetSpec()
    local parts = { tostring(spec), tostring(setup), tostring(UnitLevel("player")) }
    -- A link's item string only: its name and color go blank as the client
    -- lets the item's data go (every rating reset 13 s after login, 2026-12-09).
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        parts[#parts + 1] = link and (link:match("|H(item:[^|]*)|h") or link) or ""
    end
    local weights = FLB.GetWeights()
    if type(weights) == "table" then
        local keys = {}
        for k in pairs(weights) do keys[#keys + 1] = k end
        tsort(keys)
        for i = 1, #keys do parts[#parts + 1] = keys[i] .. "=" .. tostring(weights[keys[i]]) end
    end
    local db = ForeverLevelingBiSDB
    db = type(db) == "table" and db or {}
    -- Its armor setting, and how far above you a quest it counts may be.
    parts[#parts + 1] = sformat("%s|%s|%s", tostring(db.classArmorOnly), tostring(db.questAbove), tostring(db.questAnyLevel))
    return tconcat(parts, "|"), parts
end

-- Its change signal also fires as item data loads: every verdict goes
-- stale only when the signature moved, else the waiting items are asked again.
local checkPending = false
local function Check()
    if checkPending or not H.ready then return end
    checkPending = true
    C_Timer.After(SETTLE_DELAY, function()
        checkPending = false
        local sig, parts = Signature()
        if sig ~= H.sig then
            H.sig, H.sigParts = sig, parts
            H.gen = H.gen + 1
            H.stale = true
            H.tries = {}
            for id in pairs(H.pending) do H.pending[id] = nil end
            Publish()
            return
        end
        for id in pairs(H.pending) do
            H.pending[id] = nil
            H.Want(id)
        end
    end)
end

function H.OnReady(fn)
    H.readyFns[#H.readyFns + 1] = fn
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    H.sig, H.sigParts = Signature()
    H.ready = true
    FLB.OnChanged(Check)
    C_Timer.After(CHAR_SETTLE_DELAY, Check)
    for i = 1, #H.readyFns do H.readyFns[i]() end
end)
