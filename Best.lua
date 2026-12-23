-- @bis: the character's best gear per slot now. EasyFind's boss drops
-- (and the quest rewards and crafted gear EasyFind offers through its
-- "sources" action, when it does) judged by Forever Leveling BiS: what the
-- character can wear now, the biggest gain over what it wears first; a
-- slot's page adds what the next levels bring.
local _, ns = ...
local H = ns.Host
if not H then return end
local API, FLB, L = ns.API, ns.FLB, ns.L

local C_Item, C_Timer = C_Item, C_Timer
local GetUniqueness = C_Item.GetItemUniquenessByID
local sformat, tsort = string.format, table.sort
local debugprofilestop = debugprofilestop

-- The scope's word. Never the extension's id: a decorator shares the scope
-- of a provider keyed as its id, and @bis then listed every row it marks.
local KEY = "bis"

-- The slots in the character window's order; rings and trinkets take two.
local GROUPS = {
    { label = "HEADSLOT", en = "Head", worn = { 1 }, locs = { INVTYPE_HEAD = true },
      words = { "helm", "helmet", "hat" } },
    { label = "NECKSLOT", en = "Neck", worn = { 2 }, locs = { INVTYPE_NECK = true },
      words = { "amulet", "necklace" } },
    { label = "SHOULDERSLOT", en = "Shoulder", worn = { 3 }, locs = { INVTYPE_SHOULDER = true },
      words = { "shoulders", "pauldrons" } },
    { label = "BACKSLOT", en = "Back", worn = { 15 }, locs = { INVTYPE_CLOAK = true },
      words = { "cloak", "cape" } },
    { label = "CHESTSLOT", en = "Chest", worn = { 5 }, locs = { INVTYPE_CHEST = true, INVTYPE_ROBE = true },
      words = { "robe", "tunic" } },
    { label = "WRISTSLOT", en = "Wrist", worn = { 9 }, locs = { INVTYPE_WRIST = true },
      words = { "bracers", "wrists" } },
    { label = "HANDSSLOT", en = "Hands", worn = { 10 }, locs = { INVTYPE_HAND = true },
      words = { "gloves", "gauntlets" } },
    { label = "WAISTSLOT", en = "Waist", worn = { 6 }, locs = { INVTYPE_WAIST = true },
      words = { "belt", "girdle" } },
    { label = "LEGSSLOT", en = "Legs", worn = { 7 }, locs = { INVTYPE_LEGS = true },
      words = { "pants", "leggings" } },
    { label = "FEETSLOT", en = "Feet", worn = { 8 }, locs = { INVTYPE_FEET = true },
      words = { "boots" } },
    { label = "FINGER0SLOT", en = "Finger", worn = { 11, 12 }, locs = { INVTYPE_FINGER = true },
      words = { "ring", "rings", "fingers" } },
    { label = "TRINKET0SLOT", en = "Trinket", worn = { 13, 14 }, locs = { INVTYPE_TRINKET = true },
      words = { "trinkets" } },
    { label = "MAINHANDSLOT", en = "Main Hand", worn = { 16 }, main = true,
      locs = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true },
      words = { "main", "mainhand", "weapon" } },
    { label = "SECONDARYHANDSLOT", en = "Off Hand", worn = { 17 }, off = true,
      locs = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true },
      words = { "off", "offhand", "shield" } },
    { label = "RANGEDSLOT", en = "Ranged", worn = { 18 },
      locs = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true },
      words = { "bow", "gun", "crossbow", "wand", "thrown", "relic", "idol", "totem", "libram" } },
}

local B = {
    cand = nil,       -- { id, loc, name, text, drop, keywords }
    rows = nil,       -- every slot's rows: @bis searches them all
    picks = {},       -- each slot's best, in slot order: @bis with nothing typed
    slots = {},       -- slot index -> its ranked rows
    wantSlot = nil,   -- the slot page asked for before the build
    best = {},        -- itemID -> true: a pick of this build
    late = nil,       -- itemIDs that waited on item data at the build
    building = false,
    startedAt = 0,    -- debugprofilestop() the build began
    buildMs = nil,    -- the last build's time, for the dev probe
    prof = {},        -- the last build's phases in ms, for the dev probe
    laterAsked = {},  -- slot index -> true: its gear's look ahead gains were asked
    built = false,
    gear = nil,       -- EasyFind's non-drop gear, false where it has none
    sourcesKey = nil, -- its Sources settings the candidates were read with
    wantOpen = nil,   -- GetTime() of an open asked for before the build
}
local OPEN_WAIT = 15  -- seconds an early open still shows the finished page
local NAME_WAIT = 1.5 -- seconds a finished build waits for its shown rows' names
-- A slot page's sections, in order: where the gear comes from.
local SECTION_ORDER = { "quest", "dungeon", "raid", "crafted", "world", "sold" }
local SECTIONS = { quest = "SECTION_QUEST", dungeon = "SECTION_DUNGEON", raid = "SECTION_RAID",
                   crafted = "SECTION_CRAFTED", world = "SECTION_WORLD", sold = "SECTION_SOLD" }
local LATE_WAIT = 0.5 -- seconds late verdicts gather before the picks are made again
local SLOT_LIST = 15  -- pieces a slot's page ranks, per section
local QUEST_SPAN = 5  -- a quest's level above its reward's required level, at most
local QUEST_ABOVE = 3 -- levels above yours a quest counts, unless its setting says otherwise
local Best = {}
ns.Best = Best

local function SlotLabel(g)
    local text = _G[g.label]
    return type(text) == "string" and text or g.en
end

-- The levels above yours a quest may be, from its Quests setting.
local function QuestAbove()
    local db = ForeverLevelingBiSDB
    if type(db) ~= "table" then return QUEST_ABOVE end
    if db.questAnyLevel then return math.huge end
    return tonumber(db.questAbove) or QUEST_ABOVE
end

-- Its Sources settings, as its saved data has them: each off only once set false, PvP on once true.
local SOURCE_KEYS = { "quest", "drop", "crafted", "boe", "vendor", "pvp", "vendorRep", "questDungeon",
                      "boeUncommon", "boeRare", "boeEpic", "boeDungeon" }

local function SourceDB()
    local db = ForeverLevelingBiSDB
    return type(db) == "table" and db or {}
end

-- Its blacklist for this character (its saved data): items, sets, bosses,
-- dungeons, vendors and reputations whose gear it never offers.
local BLACKLIST_KINDS = { "item", "set", "boss", "dungeon", "vendor", "rep" }

local function Blacklist()
    local db, me = ForeverLevelingBiSDB, ForeverLevelingBiSChar
    local key = type(me) == "table" and me.key
    local char = key and type(db) == "table" and type(db.chars) == "table" and db.chars[key]
    local bl = type(char) == "table" and char.blacklist
    return type(bl) == "table" and bl or nil
end

local function SourcesKey()
    local db, parts = SourceDB(), {}
    for i = 1, #SOURCE_KEYS do parts[i] = tostring(db[SOURCE_KEYS[i]]) end
    local bl = Blacklist()
    for _, kind in ipairs(BLACKLIST_KINDS) do
        local keys = {}
        for k in pairs(bl and type(bl[kind]) == "table" and bl[kind] or {}) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        parts[#parts + 1] = kind .. ":" .. table.concat(keys, ",")
    end
    return table.concat(parts, "|")
end

-- Bind on equip gear: BoE on, its quality's switch on, a dungeon's own too.
local function BoEOut(db, g, dungeon)
    if db.boe == false or (dungeon and db.boeDungeon == false) then return true end
    local q = g.quality
    if not q then return false end
    return (q <= 2 and db.boeUncommon == false) or (q == 3 and db.boeRare == false)
        or (q >= 4 and db.boeEpic == false)
end

-- Whether its Sources settings leave out entry `g`, gear of section `kind`:
-- a dungeon's BoE drop counts as BoE only, world drops are BoE.
local function SourceOut(kind, g)
    local db = SourceDB()
    if kind == "dungeon" or kind == "raid" then
        if g.boe then return BoEOut(db, g, true) end
        return db.drop == false
    elseif kind == "world" then
        return BoEOut(db, g, false)
    elseif kind == "crafted" then
        return db.crafted == false
    elseif kind == "quest" then
        return db.quest == false or (g.dungeonQuest == true and db.questDungeon == false)
    elseif kind == "sold" then
        if g.pvp then return db.pvp ~= true end
        return db.vendor == false or (g.repFaction ~= nil and db.vendorRep == false)
    end
    return false
end

local function Listed(bl, kind, key)
    local t = key ~= nil and bl[kind]
    return type(t) == "table" and t[key] ~= nil
end

-- Mask bit `index` (a class or race id) set, or no mask: anyone.
local function HasBit(mask, index)
    if not mask or mask == 0 then return true end
    -- Arithmetic, not bit.band: Skyborne race bits sit at 94 and 95.
    return index ~= nil and mask % 2 ^ index >= 2 ^ (index - 1)
end

-- The character's professions by skill line, nil when the client cannot tell.
local function Professions()
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local out, list = {}, { GetProfessions() }
    for i = 1, 5 do
        local skillLine = list[i] and select(7, GetProfessionInfo(list[i]))
        if skillLine then out[skillLine] = true end
    end
    return out
end

-- Whether this character cannot have gear of section `kind` from entry
-- `g`: its blacklist, a quest for another class or race, a starting
-- zone's vendor for those born elsewhere, a bind on pickup craft of a
-- profession it lacks.
local function Closed(kind, g, me)
    -- The other side's dungeon (Hall of Thanes is the Alliance's); its BoE drops sell.
    if (kind == "dungeon" or kind == "raid") and g.side and me.side and g.side ~= me.side and not g.boe then
        return true
    end
    local bl = me.blacklist
    if bl then
        if Listed(bl, "item", g.itemID) or Listed(bl, "set", g.setID) then return true end
        if (kind == "dungeon" or kind == "raid")
            and (Listed(bl, "boss", g.npcID) or Listed(bl, "dungeon", g.instanceName)) then
            return true
        end
        if kind == "sold" and (Listed(bl, "vendor", g.npcID) or Listed(bl, "rep", g.repFaction)) then return true end
    end
    if kind == "quest" then return not (HasBit(g.reqClass, me.class) and HasBit(g.reqRace, me.race)) end
    if kind == "sold" then return not HasBit(g.startRaces, me.race) end
    if kind == "crafted" then return g.bop == true and me.known ~= nil and not me.known[g.skill] end
    return false
end

-- A craft counts from the level its skill rank is trained at.
local function CraftFloor(rank)
    if not rank or rank <= 75 then return 0 end
    return rank <= 150 and 10 or rank <= 225 and 20 or 35
end

-- Every gear item with a source EasyFind knows, once each, with the
-- section its slot page lists it under, and the level its sources open
-- at (H.SetFloor): a quest's from the quest's level, the lowest of them;
-- a dungeon's trash drop's from the dungeon (floor nil, its level apart).
-- A done quest's reward is gone unless the character has it.
local function Candidates()
    local out, seen, floors, dropLevels, dropSides, reqs, zeros = {}, {}, {}, {}, {}, {}, {}
    local above = QuestAbove()
    local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    local me = { class = select(3, UnitClass("player")), race = select(3, UnitRace("player")),
                 side = ({ Alliance = "A", Horde = "H" })[UnitFactionGroup("player")],
                 known = Professions(), blacklist = Blacklist() }
    local function Open(kind, g)
        return not SourceOut(kind, g) and not Closed(kind, g, me)
    end
    local function Add(id, name, text, src, keywords, floor, boss, req)
        if not id then return end
        if type(req) == "number" then reqs[id] = req end
        if seen[id] then
            -- A second copy needs a source besides a quest, which gives one.
            if src ~= "quest" then seen[id].twice = true end
            local was = floors[id]
            if was == nil or was == H.ITEM_FLOOR then
                floors[id] = floor or was
            elseif floor ~= nil and floor ~= H.ITEM_FLOOR then
                floors[id] = math.min(was, floor)
            end
            return
        end
        local loc = H.EquipLoc(id)
        if not loc or not H.CanEverWear(id) then return end
        out[#out + 1] = { id = id, loc = loc, name = name, text = text, src = src,
                          drop = boss, keywords = keywords, twice = src ~= "quest" }
        seen[id], floors[id] = out[#out], floor
    end
    local drops = API.CallAction("loot", "entries")
    if type(drops) == "table" then
        for i = 1, #drops do
            local e = drops[i]
            local kind = e.isRaid and "raid" or "dungeon"
            if Open(kind, e) then
                local text = e.instanceName and e.bossName and sformat("%s: %s", e.instanceName, e.bossName)
                    or e.instanceName or e.bossName
                -- One naming no required level counts from its dungeon's lowest level.
                Add(e.itemID, e.name, text, kind, { e.instanceName, e.bossName }, not e.minLevel and 0 or nil, true,
                    e.reqLevel)
                if e.itemID and e.minLevel then
                    dropLevels[e.itemID] = math.min(dropLevels[e.itemID] or e.minLevel, e.minLevel)
                end
            end
        end
    end
    -- Quest rewards, crafted and sold gear, once the player asked for @bis;
    -- quests past look ahead's reach are left unrated.
    local gear, top = B.gear, UnitLevel("player") + H.AHEAD_MAX + QUEST_SPAN
    if gear then
        for i = 1, #gear do
            local g = gear[i]
            if type(g) == "table" and SECTIONS[g.kind] and Open(g.kind, g) then
                if g.kind == "dungeon" then
                    -- A boss's loot is the loot action's: these are its trash and rares.
                    Add(g.itemID, g.name, g.note, g.kind, g.keywords, nil, nil, g.reqLevel)
                    if g.itemID and g.minLevel then
                        dropLevels[g.itemID] = math.min(dropLevels[g.itemID] or g.minLevel, g.minLevel)
                        dropSides[g.itemID] = g.side
                    end
                elseif g.kind ~= "quest" then
                    local floor = g.kind == "crafted" and CraftFloor(g.rank) or 0
                    Add(g.itemID, g.name, g.note, g.kind, g.keywords, floor, nil, g.reqLevel)
                    -- Sold gear naming no required level counts from its zone's lowest level.
                    if g.kind == "sold" and g.itemID and g.minLevel then zeros[g.itemID] = g.minLevel end
                elseif (g.level or 0) <= top
                    and not (g.questID and done and done(g.questID) and C_Item.GetItemCount(g.itemID, true) == 0) then
                    -- Doable from its required level, else 3 under its own (the host's
                    -- Quests setting); with no known level the item's decides.
                    local floor = (g.level or 0) > 0 and math.max(g.minLevel or 0, g.level - above) or H.ITEM_FLOOR
                    Add(g.itemID, g.name, g.note, g.kind, g.keywords, floor, nil, g.reqLevel)
                end
            end
        end
    end
    for i = 1, #out do
        local id = out[i].id
        H.SetFloor(id, floors[id], dropLevels[id], dropSides[id], reqs[id], zeros[id])
    end
    return out
end

-- EasyFind's quest, crafted and sold gear (its "sources" "gear", MINOR 15):
-- read once, as it costs a frame or more. True when just read.
local function FetchGear()
    if B.gear ~= nil or not API.HasAction("sources", "gear") then return false end
    local t = debugprofilestop()
    local list = API.CallAction("sources", "gear")
    B.prof.fetchMs = debugprofilestop() - t
    B.gear = type(list) == "table" and list or false
    return B.gear ~= false
end

-- Read on a look when no build has yet: a list built without it is built
-- again, as is one built before its Sources settings changed.
local function GearNow()
    local fetched = FetchGear()
    if (fetched and B.building) or (B.built and (fetched or B.sourcesKey ~= SourcesKey())) then
        B.cand, B.built, B.building = nil, false, false
        Best.Start(true)
    end
end

-- Named as it is rated: with its best random suffix.
local function ItemName(c)
    local link = H.link[c.id]
    local name = link and C_Item.GetItemInfo(link) or C_Item.GetItemNameByID(c.id)
    if type(name) == "string" and name ~= "" then return name end
    return c.name
end

-- The gain follows from the decorator, so it repaints as verdicts change.
local function Row(c, label)
    local name = ItemName(c)
    return {
        name = name or ("item:" .. c.id),
        flbisNameless = not name or nil,
        itemID = c.id,
        -- The suffix it is rated as, for a price or a search of that one.
        itemLink = H.link[c.id],
        icon = C_Item.GetItemIconByID(c.id),
        scopedName = true,
        flbisList = true,
        flbisDrop = c.drop or nil,
        searchCommandDesc = c.text and (label .. ", " .. c.text) or label,
        keywords = c.keywords,
    }
end

-- Equal scores: the higher item level first, as its window ranks them.
local function Tie(a, b)
    local la, lb = H.itemLevel[a.id] or 0, H.itemLevel[b.id] or 0
    if la ~= lb then return la > lb end
    return a.id < b.id
end

local function ByGain(a, b)
    local ga, gb = H.gain[a.id] or 0, H.gain[b.id] or 0
    if ga ~= gb then return ga > gb end
    local sa, sb = H.score[a.id] or 0, H.score[b.id] or 0
    if sa ~= sb then return sa > sb end
    return Tie(a, b)
end

local function ByScore(a, b)
    local sa, sb = H.score[a.id] or 0, H.score[b.id] or 0
    if sa ~= sb then return sa > sb end
    return Tie(a, b)
end

-- Rings and trinkets: upgrades and worn pieces (c.score) together.
local function ByPlaceScore(a, b)
    local sa, sb = a.score or H.score[a.id] or 0, b.score or H.score[b.id] or 0
    if sa ~= sb then return sa > sb end
    return Tie(a, b)
end

local function ByLevel(a, b)
    local la, lb = H.req[a.id] or 0, H.req[b.id] or 0
    if la ~= lb then return la < lb end
    local sa, sb = H.score[a.id] or 0, H.score[b.id] or 0
    if sa ~= sb then return sa > sb end
    return Tie(a, b)
end

local function IsUpgrade(gain)
    local least = FLB.UPGRADE_GAIN
    if least then return gain >= least end
    return gain > 0 and sformat("%.1f", gain) ~= "0.0"
end

-- Its Look ahead setting for this character (its saved data), else its widest.
local function AheadLevels()
    local db, me = ForeverLevelingBiSDB, ForeverLevelingBiSChar
    local key = type(me) == "table" and me.key
    local char = key and type(db) == "table" and type(db.chars) == "table" and db.chars[key]
    local n = type(char) == "table" and tonumber(char.ahead)
    return n and n > 0 and n or H.AHEAD_MAX
end

-- A heading and its rows on a slot's page, none for no rows; @bis's
-- search gets the rows alone (all), once each.
local function Section(page, all, heading, rows, folded)
    if #rows == 0 then return end
    page[#page + 1] = { heading = heading, name = heading, folded = folded or nil }
    for i = 1, #rows do
        page[#page + 1] = rows[i]
        if all then all[#all + 1] = rows[i] end
    end
end

-- Every candidate rated (or waiting on item data): each slot's picks (its
-- biggest gains over what is worn, two for rings and trinkets; none where
-- nothing beats it), and its page: what the character can wear now ranked
-- by its score, all sources and then each folded, then look ahead folded.
local function Pick()
    local _, setup = FLB.GetSpec()
    local dual = setup == "dualwield"
    local picks, all, best, slots = {}, {}, {}, {}
    local mainIsTwoHand = false
    for gi = 1, #GROUPS do
        local g = GROUPS[gi]
        local slotRows = {}
        slots[gi] = slotRows
        if not (g.off and mainIsTwoHand) then
            local label = SlotLabel(g)
            local wornIDs = {}
            for i = 1, #g.worn do
                local id = GetInventoryItemID("player", g.worn[i])
                if id then wornIDs[id] = true end
            end
            local bySource, gains, later = {}, {}, {}
            for i = 1, #B.cand do
                local c = B.cand[i]
                local takes = g.locs[c.loc] or (g.off and dual and c.loc == "INVTYPE_WEAPON")
                -- Gear that scores nothing is in no list of its window's, but a relic.
                local scores = (H.score[c.id] or 0) > 0 or c.loc == "INVTYPE_RELIC"
                local gain = takes and scores and not wornIDs[c.id] and H.gain[c.id]
                if gain then
                    local list = bySource[c.src] or {}
                    bySource[c.src] = list
                    list[#list + 1] = c
                    if IsUpgrade(gain) then gains[#gains + 1] = c end
                elseif takes and H.later[c.id] then
                    later[#later + 1] = c
                end
            end
            tsort(gains, ByGain)
            local n, taken = #g.worn, 0
            -- Two places: the best two of the upgrades and the worn pieces by score. A second
            -- upgrade must beat the piece still worn, not the empty place the first fills
            -- (Worgenbane Talisman under Roogug's Severed Head, 2026-12-05).
            local pool = gains
            if n > 1 then
                pool = {}
                for i = 1, #gains do pool[i] = gains[i] end
                for i = 1, n do
                    local link = GetInventoryItemLink("player", g.worn[i])
                    local score = link and FLB.ScoreItem(link)
                    if score then
                        pool[#pool + 1] = { id = GetInventoryItemID("player", g.worn[i]), worn = true, score = score }
                    end
                end
                tsort(pool, ByPlaceScore)
            end
            local rowOf, limits, twins = {}, {}, {}
            for i = 1, #pool do
                local c = pool[i]
                if taken >= n then break end
                -- One limit category ("Unique-Equipped: ...") is worn only so many.
                local unique, _, most, limit = GetUniqueness(c.id)
                local fits = not (limit and most) or (limits[limit] or 0) < most
                if c.worn then
                    if fits then
                        if limit then limits[limit] = (limits[limit] or 0) + 1 end
                        taken = taken + 1
                    end
                elseif not best[c.id] and fits then
                    -- Not unique and had besides a quest (which gives one): both places, as its window's.
                    local copies = (unique or limit or not c.twice) and 1 or n - taken
                    for _ = 1, copies do
                        if limit then limits[limit] = (limits[limit] or 0) + 1 end
                        taken = taken + 1
                        local row = Row(c, label)
                        row.flbisGroup, row.flbisPick = gi, true
                        if rowOf[c.id] then twins[#twins + 1] = row else rowOf[c.id] = row end
                        picks[#picks + 1] = row
                    end
                    best[c.id] = true
                    if g.main and taken == 1 and c.loc == "INVTYPE_2HWEAPON" then mainIsTwoHand = true end
                end
            end
            -- Look ahead, as its window's: upgrades within its range, the nearest level first.
            local ahead, top = {}, UnitLevel("player") + AheadLevels()
            tsort(later, ByLevel)
            for i = 1, #later do
                local c = later[i]
                if #ahead >= SLOT_LIST then break end
                if H.req[c.id] <= top and IsUpgrade(H.later[c.id]) then
                    local row = Row(c, label)
                    row.flbisGroup = gi
                    ahead[#ahead + 1] = row
                end
            end
            -- Every source ranked together first, then each source folded
            -- (one source: its own section alone).
            local every, sources = {}, 0
            for si = 1, #SECTION_ORDER do
                local list = bySource[SECTION_ORDER[si]]
                if list then sources = sources + 1 end
                for i = 1, list and #list or 0 do every[#every + 1] = list[i] end
            end
            local function Ranked(list, keep)
                tsort(list, ByScore)
                local rows = {}
                for i = 1, #list do
                    rows[i] = keep and rowOf[list[i].id] or Row(list[i], label)
                    rows[i].flbisGroup = gi
                end
                return rows
            end
            local whole = sources > 1
            if whole then
                Section(slotRows, all, sformat(L["SECTION_ALL_FMT"], L["SECTION_EVERY"], #every), Ranked(every, true))
            end
            for si = 1, #SECTION_ORDER do
                local list = bySource[SECTION_ORDER[si]]
                if list then
                    local name = L[SECTIONS[SECTION_ORDER[si]]]
                    Section(slotRows, not whole and all or nil, sformat(L["SECTION_ALL_FMT"], name, #list),
                        Ranked(list, not whole), whole)
                end
            end
            Section(slotRows, all, L["SECTION_AHEAD"], ahead, true)
            -- The second place's copy: in @bis's picks, on no page.
            for i = 1, #twins do all[#all + 1] = twins[i] end
        end
    end
    return picks, all, best, slots
end

local function Publish()
    local t = debugprofilestop()
    B.picks, B.rows, B.best, B.slots = Pick()
    local t2 = debugprofilestop()
    API.RefreshSearchProvider(KEY)
    if API.RefreshRowDecorations then API.RefreshRowDecorations() end
    B.prof.pickMs, B.prof.refreshMs = t2 - t, debugprofilestop() - t2
    B.prof.publishes = (B.prof.publishes or 0) + 1
end

local function ShowAsked()
    local asked = B.wantOpen
    B.wantOpen = nil
    if asked and GetTime() - asked <= OPEN_WAIT then
        if B.wantSlot then Best.ShowSlot(B.wantSlot) else Best.Show() end
    end
end

-- Shown rows the client has not named (EasyFind's sold gear comes
-- unnamed: "item:5820", 2026-12-02): asked by id, waited for a moment.
local namer = CreateFrame("Frame")
local function NamesDone()
    if not B.naming then return end
    B.naming = nil
    B.prof.namesMs = debugprofilestop() - (B.prof.namesFrom or 0)
    namer:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
    Publish()
    ShowAsked()
end
namer:SetScript("OnEvent", function(_, _, itemID)
    local naming = B.naming
    if not (naming and naming[itemID]) then return end
    naming[itemID] = nil
    if next(naming) == nil then NamesDone() end
end)

local function Nameless()
    local out
    for _, rows in ipairs({ B.picks, B.rows }) do
        for i = 1, #rows do
            if rows[i].flbisNameless then
                out = out or {}
                out[rows[i].itemID] = true
            end
        end
    end
    return out
end

local function Finish()
    B.building, B.built = false, true
    local late
    for i = 1, #B.cand do
        local id = B.cand[i].id
        if H.pending[id] then
            late = late or {}
            late[id] = true
        end
    end
    B.late, B.dirty = late, false
    Publish()
    local nameless = Nameless()
    if nameless then
        B.naming, B.prof.namesFrom = nameless, debugprofilestop()
        namer:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        for id in pairs(nameless) do C_Item.RequestLoadItemDataByID(id) end
        C_Timer.After(NAME_WAIT, NamesDone)
        return
    end
    ShowAsked()
end

-- Asks for every candidate's verdict; called again as each batch is rated.
-- Items still loading join once they arrive: waiting for them held the
-- page on "Ranking" past 20 s (2026-12-02).
local function Step()
    if not (B.building and B.cand) then return end
    local waiting = false
    for i = 1, #B.cand do
        local id = B.cand[i].id
        if not H.IsRated(id) then
            H.Want(id)
            waiting = true
        end
    end
    if waiting then return end
    H.fast = false
    local now = debugprofilestop()
    B.prof.rateMs = now - (B.prof.rateFrom or now)
    B.prof.rates = H.stats.rates - (B.prof.ratesFrom or 0)
    B.buildMs = now - B.startedAt
    Finish()
end

local function Build()
    local p = B.prof
    p.ensureMs = debugprofilestop() - B.startedAt
    FetchGear()
    local t = debugprofilestop()
    B.cand, B.laterAsked, B.sourcesKey = Candidates(), {}, SourcesKey()
    p.candMs, p.candidates = debugprofilestop() - t, #B.cand
    p.rateFrom, p.ratesFrom = debugprofilestop(), H.stats.rates
    Step()
end

-- `fast`: the player waits on it, so it rates with a bigger slice of each frame.
function Best.Start(fast)
    if fast then H.fast = true end
    if B.building or not H.ready then return end
    B.building, B.startedAt = true, debugprofilestop()
    B.prof = { fast = fast == true, fetchMs = B.prof.fetchMs }
    local loaded = API.CallAction("loot", "ensure", Build)
    if loaded == false then Build() end
end

local latePending = false
local function PublishLate()
    latePending = false
    if B.built then
        B.dirty = false
        Publish()
    end
end

-- Verdicts came in: the build goes on; gone stale (gear, level, spec), a
-- done list is built again on the next look, never in the background
-- ("you are literally shredding cpu every reload", 2026-12-02); an item
-- that waited on its data joins the picks once rated.
H.OnPublish(function(stale)
    if B.building then return Step() end
    if stale and B.built then
        B.built, B.late = false, nil
        return
    end
    if not (B.built and B.late) then return end
    -- Gear wearable now changes the picks at once; gear for later only a
    -- slot's look ahead, made again when a slot page is next shown.
    local arrived, now = false, false
    for id in pairs(B.late) do
        if H.ratedGen[id] == H.gen then
            B.late[id] = nil
            arrived = true
            if H.gain[id] then now = true end
        end
    end
    if next(B.late) == nil then B.late = nil end
    if arrived then B.dirty = true end
    if now and not latePending then
        latePending = true
        C_Timer.After(LATE_WAIT, PublishLate)
    end
end)

API.On("loot", "changed", function()
    local again = B.building
    B.cand, B.built, B.building = nil, false, false
    if again then Best.Start(H.fast) end
end)

function Best.IsBest(itemID)
    return B.built and B.best[itemID] == true
end

function Best.Rows()
    GearNow()
    if B.built then return B.rows end
    Best.Start(true)
    return { { name = L["RANKING"], flbisRow = true, scopedName = true } }
end

-- @bis with nothing typed: the picks; typing searches every slot's rows.
function Best.Browse(row)
    return row.flbisPick == true or row.flbisRow == true
end

-- The slot an item goes in (a one-hander: the main hand), or nil.
function Best.GroupOf(itemID)
    local loc = itemID and H.EquipLoc(itemID)
    if not loc then return nil end
    for gi = 1, #GROUPS do
        if GROUPS[gi].locs[loc] or (GROUPS[gi].main and loc == "INVTYPE_WEAPON") then return gi end
    end
end

-- A page of rows in the order given where EasyFind shows one (MINOR 14),
-- else the scope searched for `text`; before the build, the scope says it
-- is ranking and the page follows once built.
-- `parent`: the scope a slot's page steps back to (MINOR 15; ignored before).
local function ShowPage(title, rows, text, parent)
    if B.built and API.ShowRows and API.ShowRows(KEY, title, rows, parent) then return end
    if not B.built then
        B.wantOpen = API.ShowRows and GetTime() or nil
        Best.Start(true)
    end
    API.ShowScope(KEY, text)
end

function Best.Show()
    GearNow()
    B.wantSlot = nil
    ShowPage(L["BEST_LABEL"], B.picks)
end

-- One slot's page: the ranking now, what is worn in it, then look ahead.
-- A slot's look ahead: the gain at a level to come of its gear the
-- character cannot wear now, asked when its page is first shown, then
-- with every build (asked for all, it doubled @bis's ranking).
local function AskLater(gi)
    if not B.built or B.laterAsked[gi] then return end
    B.laterAsked[gi] = true
    local g, ids = GROUPS[gi], {}
    for i = 1, #B.cand do
        local c = B.cand[i]
        if (g.locs[c.loc] or ((g.main or g.off) and c.loc == "INVTYPE_WEAPON")) and H.gain[c.id] == false then
            ids[#ids + 1] = c.id
        end
    end
    local t = debugprofilestop()
    H.RateLater(ids)
    B.prof.laterMs, B.prof.laterIds = debugprofilestop() - t, #ids
    for i = 1, #ids do
        if H.pending[ids[i]] then
            B.late = B.late or {}
            B.late[ids[i]] = true
        end
    end
    B.dirty = true
end

-- Late look ahead verdicts, folded in before a slot page shows.
local function Fresh(gi)
    AskLater(gi)
    if B.built and B.dirty then
        B.dirty = false
        Publish()
    end
end

function Best.ShowSlot(gi)
    local label = SlotLabel(GROUPS[gi])
    GearNow()
    Fresh(gi)
    B.wantSlot = gi
    -- Stacked on @bis (MINOR 15) the pill reads "@bis @Feet"; alone it names @bis.
    local title = (API.MINOR or 0) >= 15 and label or sformat(L["SLOT_TITLE_FMT"], label)
    ShowPage(title, B.built and B.slots[gi] or {}, label, KEY)
end

local function InsertChatLink(link)
    local active = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if active and active:IsShown() then
        active:Insert(link)
    elseif not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then
        ChatFrame_OpenChat(link)
    end
end

-- Alt: the item's sources page where EasyFind offers it to extensions,
-- else a drop's directions, else EasyFind's search for it.
local function Sources(row)
    if API.ShowItemSources and API.ShowItemSources(row.itemID) then return end
    if row.flbisDrop and API.CallAction("loot", "open", row.itemID) then return end
    API.OpenSearch(row.name)
end

function Best.SourcesWord(row)
    if API.ShowItemSources then return L["HINT_SOURCES"] end
    return row.flbisDrop and L["HINT_DIRECTIONS"] or L["HINT_SEARCH"]
end

-- A row's gestures: the click lists its slot's best, Alt its sources,
-- Ctrl tries it on, Shift links it.
function Best.Open(row)
    if not row.itemID then return end
    local link = select(2, C_Item.GetItemInfo(H.link[row.itemID] or row.itemID))
    if IsAltKeyDown() then return Sources(row) end
    if IsControlKeyDown() then
        if link and DressUpItemLink then DressUpItemLink(link) end
        return
    end
    if IsShiftKeyDown() then
        if link then InsertChatLink(link) end
        return
    end
    local gi = row.flbisGroup or Best.GroupOf(row.itemID)
    if gi then return Best.ShowSlot(gi) end
    Sources(row)
end

-- Its pages under @bis (MINOR 15): "@bis feet" or "@bis boots" opens the
-- slot's ranking; each slot answers to the client's slot name, its English
-- one and the words players use for it.
local pages = {}
for gi = 1, #GROUPS do
    local g = GROUPS[gi]
    local label = SlotLabel(g)
    local words = { g.en, label }
    for i = 1, #g.words do words[#words + 1] = g.words[i] end
    pages[gi] = { title = label, words = words, rows = function()
        GearNow()
        Fresh(gi)
        if B.built then return B.slots[gi] end
        B.wantSlot = nil
        Best.Start(true)
        return { { name = L["RANKING"], flbisRow = true, scopedName = true } }
    end }
end

function Best.Pages()
    return pages
end

Best.KEY = KEY

-- What rating cost so far, for the dev probe.
function Best.Stats()
    local s = H.stats
    local pending, queued, sample = 0, #H.queue - H.head + 1, {}
    for id in pairs(H.pending) do
        pending = pending + 1
        if #sample < 25 then sample[#sample + 1] = id end
    end
    return { rates = s.rates, ms = s.ms, publishes = s.publishes, dead = s.dead, gaveUp = s.gaveUp,
             pending = pending, queued = queued, candidates = B.cand and #B.cand or 0,
             built = B.built, building = B.building, waiting = sample, buildMs = B.buildMs,
             gainMs = s.gainMs, laterCalls = s.laterCalls, laterMs = s.laterMs, infoMs = s.infoMs,
             scoreCalls = s.scoreCalls, scoreMs = s.scoreMs, suffixCalls = s.suffixCalls, suffixMs = s.suffixMs, prof = B.prof,
             judges = s.judges, upgradeRefreshes = s.upgradeRefreshes, decorRefreshes = s.decorRefreshes,
             gen = H.gen, sigParts = H.sigParts }
end

-- One item's state, for the dev probe.
function Best.Explain(id)
    local src
    for i = 1, B.cand and #B.cand or 0 do
        if B.cand[i].id == id then src = B.cand[i].src end
    end
    return { src = src, gain = H.gain[id], later = H.later[id], req = H.req[id], score = H.score[id],
             rated = H.ratedGen[id] == H.gen, pending = H.pending[id], dead = H.dead[id],
             tries = H.tries[id], ever = H.CanEverWear(id), floor = H.floor[id], suffix = H.link[id],
             dropLevel = H.dropLevel[id], dropSide = H.dropSide[id] }
end

-- A cold build, as after login, for the dev probe: every verdict asked again.
function Best.Rebuild()
    H.gen = H.gen + 1
    B.cand, B.built, B.building = nil, false, false
    Best.Start(true)
end
