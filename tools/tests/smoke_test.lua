-- Loads the addon's toc files against a stubbed game, a recording EasyFind.API and a made-up
-- ForeverLevelingBiS_API, then checks what it registered and what it says: the gain, best in slot
-- and wish list marks on EasyFind's rows, @bis, @wish, the @upgrades judge and the settings.
-- Usage: lua smoke_test.lua <addon dir> <toc> <addon name> [sources|noapi|oldapi|noaddon|oldhost]
-- sources: EasyFind offers quest and crafted gear, an item's sources page and pages of rows in order;
-- noapi: no EasyFind API; oldapi: EasyFind before API MINOR 10; noaddon: Forever Leveling BiS not
-- installed (the extension loads beside it and must say nothing); oldhost: its API before version 2.
-- luacheck: std lua54
-- luacheck: ignore 111 112 113 121 122 212
local dir, tocName, addon, mode = arg[1], arg[2], arg[3], arg[4] or "normal"

local Stub
local stubMeta = {}
stubMeta.__index = function(t, k)
    if k == "GetName" then return function() return nil end end
    if k == "IsShown" or k == "IsVisible" or k == "GetChecked" then return function() return false end end
    local v = Stub()
    rawset(t, k, v)
    return v
end
stubMeta.__call = function() return Stub() end
function Stub() return setmetatable({}, stubMeta) end

local frames = {}
local function NewFrame()
    local f = Stub()
    local scripts, events = {}, {}
    f.shown = true
    rawset(f, "SetScript", function(self, which, fn) scripts[which] = fn end)
    rawset(f, "RegisterEvent", function(self, e) events[e] = true end)
    rawset(f, "UnregisterEvent", function(self, e) events[e] = nil end)
    rawset(f, "Show", function(self) self.shown = true end)
    rawset(f, "Hide", function(self) self.shown = false end)
    f.scripts, f.events = scripts, events
    frames[#frames + 1] = f
    return f
end

local toc = assert(io.open(dir .. "/" .. tocName)):read("a")
local saved = {}
for list in toc:gmatch("## SavedVariables[%w]*:%s*([^\r\n]+)") do
    for name in list:gmatch("[%w_]+") do saved[name] = true end
end

-- The game's own strings (HEADSLOT and the like) are absent here, so the addon's English fallbacks show.
local env = setmetatable({}, { __index = function(t, k)
    local v = rawget(_G, k)
    if v ~= nil or saved[k] or k:match("^[A-Z][A-Z0-9_]+$") or k:match("^ForeverLevelingBiS") then return v end
    v = Stub()
    rawset(t, k, v)
    return v
end })

local now = 100
_G.CreateFrame = NewFrame
_G.GetLocale = function() return "enUS" end
_G.GetTime = function() return now end
_G.UnitLevel = function() return 30 end
_G.UnitFactionGroup = function() return "Horde" end
_G.UnitClass = function() return "Mage", "MAGE", 8 end
_G.UnitRace = function() return "Orc", "Orc", 2 end
-- Tailoring (skill line 197) is the one profession known.
_G.GetProfessions = function() return 1 end
_G.GetProfessionInfo = function() return "Tailoring", 1, 150, 300, 0, 0, 197 end
_G.debugprofilestop = function() return os.clock() * 1000 end
-- Timers wait for Tick, which moves the clock to each in turn.
local timers = {}
_G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }
_G.C_AddOns = { IsAddOnLoaded = function(name) return not (mode == "noaddon" and name == "ForeverLevelingBiS") end }

-- The items: drops (head, rings, a two-hander and a shield, a chest that loses, a trinket still
-- loading), a quest reward (feet), the worn legs, a reagent that is no gear.
local LOCS = {
    [101] = "INVTYPE_HEAD", [102] = "INVTYPE_HEAD", [103] = "INVTYPE_HEAD",
    [104] = "INVTYPE_FINGER", [105] = "INVTYPE_FINGER", [106] = "INVTYPE_FINGER",
    [107] = "INVTYPE_2HWEAPON", [108] = "INVTYPE_SHIELD", [109] = "INVTYPE_CHEST", [110] = "INVTYPE_TRINKET",
    [201] = "INVTYPE_FEET", [202] = "INVTYPE_FEET", [300] = "INVTYPE_LEGS", [999] = "", [111] = "INVTYPE_SHOULDER", [112] = "INVTYPE_WRIST",
    [113] = "INVTYPE_CHEST", [114] = "INVTYPE_CHEST", [203] = "INVTYPE_HEAD", [115] = "INVTYPE_BACK", [116] = "INVTYPE_BACK",
    [204] = "INVTYPE_HEAD", [117] = "INVTYPE_NECK", [118] = "INVTYPE_NECK", [119] = "INVTYPE_TRINKET",
    [120] = "INVTYPE_TRINKET", [205] = "INVTYPE_WRIST", [206] = "INVTYPE_WAIST",
    [121] = "INVTYPE_TRINKET", [122] = "INVTYPE_TRINKET", [207] = "INVTYPE_HAND",
    [208] = "INVTYPE_WRIST", [209] = "INVTYPE_WRIST", [210] = "INVTYPE_WRIST", [211] = "INVTYPE_WRIST",
    [212] = "INVTYPE_CHEST", [213] = "INVTYPE_WRIST", [214] = "INVTYPE_WRIST", [125] = "INVTYPE_BACK", [216] = "INVTYPE_FINGER", [217] = "INVTYPE_WAIST", [218] = "INVTYPE_WAIST",
    [223] = "INVTYPE_WAIST", [219] = "INVTYPE_HEAD", [224] = "INVTYPE_HEAD", [220] = "INVTYPE_WRIST", [221] = "INVTYPE_NECK",
    [222] = "INVTYPE_CLOAK", [225] = "INVTYPE_SHOULDER", [226] = "INVTYPE_SHOULDER", [227] = "INVTYPE_WAIST", [215] = "INVTYPE_WAIST",
    [128] = "INVTYPE_CLOAK", [129] = "INVTYPE_CLOAK",
}
-- Item class and subclass as the client's item table has them: 204 is plate, which a mage never wears.
local TYPES = { [204] = { 4, 4 } }
-- Required levels as the client gives them; 111 is a raid's, which its data lacks (passed at any level);
-- 112 names none, as many Forever drops do: its item level less 5 decides.
-- 113 and 114 are for levels to come, which its data knows: its gain only with the later option.
-- 212 is past a slot page's look ahead (EasyFind names its required level, 45).
local LEVELS = { [221] = 0, [222] = 0, [111] = 60, [112] = 0, [113] = 35, [114] = 32, [208] = 0, [209] = 25, [210] = 25 }
local LATER = { [113] = 4, [114] = 1, [212] = 6 }
local ITEM_LEVELS = { [128] = 30, [129] = 31, [112] = 88, [207] = 50, [208] = 50 }
-- Dungeon trash drops (the Alliance's dungeon for 209 and 210): 210 binds on equip.
local BINDS = { [208] = 1, [209] = 1, [210] = 2 }
-- 117 and 118 drop with random suffixes (tree 900, bonus lists 1 to 3): plain they gain nothing.
local SUFFIX_GAINS = { ["117:1"] = 2, ["117:2"] = 7, ["117:3"] = 4, ["118:1"] = 1, ["118:2"] = 5, ["118:3"] = 3 }
local SUFFIX_SCORES = { ["117:1"] = 12, ["117:2"] = 17, ["117:3"] = 14, ["118:1"] = 11, ["118:2"] = 15, ["118:3"] = 13 }
-- 119 and 120 share one limit category: only one of them is worn.
local LIMITS = { [119] = 715, [120] = 715 }
-- 106 is unique: one ring place; one not unique takes both, as its window's (2026-12-08).
local UNIQUE = { [106] = true }
-- 121 is a worn trinket (score 29.5, the other place empty): 122 gains over the empty place
-- but scores under it. 207 is a reward of a quest EasyFind names no level for, item level 50.
local GAINS = { [227] = 1, [216] = 20, [217] = 5, [221] = 6, [222] = 6, [128] = 4, [129] = 4, [125] = 3, [213] = 1, [214] = 1, [211] = 2, [208] = 2, [209] = 2.5, [210] = 3, [122] = 6, [207] = 4, [117] = 0.01, [118] = 0.01, [119] = 8, [120] = 7.5, [205] = 6, [206] = 5, [204] = 8, [112] = 9, [111] = 13, [101] = 5, [102] = 2, [104] = 3, [105] = 1, [106] = 4, [107] = 10, [108] = 3, [109] = -2, [110] = 7, [201] = 6, [203] = 1, [300] = 0 }
local SCORES = { [227] = 0, [216] = 40, [217] = 10, [221] = 10, [222] = 10, [128] = 11, [129] = 11, [125] = 10, [213] = 5, [214] = 5, [211] = 12, [208] = 12, [209] = 13, [210] = 14, [121] = 29.5, [122] = 29, [207] = 4, [117] = 10, [118] = 10, [119] = 31, [120] = 30, [205] = 6, [206] = 5, [112] = 9, [111] = 23, [101] = 20, [102] = 17, [104] = 10, [105] = 8, [106] = 12, [107] = 40, [108] = 9, [109] = 18, [110] = 30, [201] = 6, [203] = 18, [300] = 15, [113] = 22, [114] = 19 }
local loaded = { [110] = false, [115] = false, [116] = false }
local unnamed = { [104] = true }   -- the client has not named it yet
-- Not in the client's cache: a gain counts only once the client confirms its level,
-- as the host passes gear at any level, its own data's level 0 items too (2026-12-02,
-- 2026-12-05: an uncached gain trusted put level 50 quest gear in a level 35's picks).
local uncached = { [106] = true }
local requested, infoRead = {}, {}
_G.C_Item = {
    GetItemInfoInstant = function(id)
        local t = TYPES[id] or { 4, 0 }
        return id, nil, nil, LOCS[id], nil, t[1], t[2]
    end,
    GetItemNameByID = function(id) if unnamed[id] then return nil end return "Item " .. id end,
    GetItemIconByID = function(id) return 1000 + id end,
    GetItemInfo = function(id)
        -- A random suffix's link: named with it ("Item 117 of 2").
        local base, bonus = tostring(id):match("^item:(%d+):+1:(%d+)$")
        if base then return "Item " .. base .. " of " .. bonus, "|Hitem:" .. base .. "::1:" .. bonus .. "|h" end
        infoRead[id] = true
        if uncached[id] then return nil end
        return "Item " .. id, "item:" .. id, 3, ITEM_LEVELS[id] or 20, LEVELS[id] or 1,
               nil, nil, nil, nil, nil, nil, nil, nil, BINDS[id] or 1
    end,
    GetItemCount = function(id) return id == 102 and 1 or 0 end,
    GetItemUniquenessByID = function(id)
        if LIMITS[id] then return false, "Seals", 1, LIMITS[id] end
        return UNIQUE[id] == true
    end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
}
local WORN = { [7] = 300, [13] = 121 }
_G.GetInventoryItemID = function(_, slot) return WORN[slot] end
local wornNameless = false -- the client let the worn items' data go: names and colors blank
_G.GetInventoryItemLink = function(_, slot)
    local id = WORN[slot]
    if not id then return nil end
    if wornNameless then return "|cnIQ1:|Hitem:" .. id .. "::|h[]|h|r" end
    return "|cnIQ3:|Hitem:" .. id .. "::|h[Item " .. id .. "]|h|r"
end

-- Quest 9001 is done.
_G.C_QuestLog = { IsQuestFlaggedCompleted = function(q) return q == 9001 end }

local printed = {}
_G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, " ")
end
local function Say(s) io.stdout:write(s, "\n") end

-- Forever Leveling BiS's API, as its API.md has it.
local spec = "arms"
local hostChanged = {}
local FLB = { version = mode == "oldhost" and 1 or 4 }
local asked = {}
local suffixScored = 0
local function Suffixed(link)
    if type(link) ~= "string" then return nil end
    local id, bonus = link:match("^item:(%d+):+1:(%d+)$")
    return id and (id .. ":" .. bonus)
end
function FLB.GetGain(id, _, opts)
    asked[id] = true
    if loaded[id] == false then return nil, true end
    if opts and opts.later then return LATER[id] end
    local suffixed = Suffixed(id)
    if suffixed then return SUFFIX_GAINS[suffixed] end
    return GAINS[id]
end
function FLB.ScoreItem(id)
    local suffixed = Suffixed(id)
    if suffixed then
        suffixScored = suffixScored + 1
        return SUFFIX_SCORES[suffixed]
    end
    if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end
    return SCORES[id]
end
function FLB.GetSpec() return spec, "twohand", "WARRIOR" end
function FLB.GetWeights() return { str = 2, sta = 1 } end
function FLB.OnChanged(fn) hostChanged[#hostChanged + 1] = fn end
_G.ForeverLevelingBiS_API = FLB
_G.ForeverLevelingBiSChar = { key = "Al Test-Realm" }
_G.ForeverLevelingBiSDB = {
    chars = { ["Al Test-Realm"] = { wish = { { id = 102 } }, wishLists = { { id = 1, name = "Tank", items = { { id = 101 } } } } } },
    wishLists = { { id = 2, name = "Alts", account = true, items = { { id = 104 } } } },
}
local hostOpened, trackerToggled = 0, 0
_G.SlashCmdList = { FOREVERLEVELINGBIS = function() hostOpened = hostOpened + 1 end }
_G.ForeverLevelingBiS_ToggleWishList = function() trackerToggled = trackerToggled + 1 end

-- EasyFind.API as an extension sees it, every registration and call kept.
local registered = { extensions = {}, providers = {}, decorators = {}, actions = {}, listeners = {} }
local calls = {}
local function Called(what, ...) calls[#calls + 1] = { what, ... } end
local function Last(what)
    for i = #calls, 1, -1 do if calls[i][1] == what then return calls[i] end end
end
local DROPS = {
    { itemID = 101, name = "Item 101", bossName = "Lord", instanceName = "Hollow" },
    { itemID = 102, name = "Item 102", bossName = "Lord", instanceName = "Hollow" },
    { itemID = 103, name = "Item 103", bossName = "Lord", instanceName = "Hollow" },
    { itemID = 204, name = "Item 204", bossName = "Lord", instanceName = "Hollow" },
    { itemID = 104, name = "Item 104", bossName = "Lady", instanceName = "Hollow" },
    { itemID = 105, name = "Item 105", bossName = "Lady", instanceName = "Hollow", boe = true, quality = 3 },
    { itemID = 106, name = "Item 106", bossName = "Lady", instanceName = "Hollow" },
    { itemID = 107, name = "Item 107", bossName = "King", instanceName = "Keep" },
    { itemID = 108, name = "Item 108", bossName = "King", instanceName = "Keep" },
    { itemID = 109, name = "Item 109", bossName = "King", instanceName = "Keep" },
    { itemID = 110, name = "Item 110", bossName = "King", instanceName = "Keep" },
    { itemID = 111, name = "Item 111", bossName = "Lich", instanceName = "Raid" },
    { itemID = 112, name = "Item 112", bossName = "Lich", instanceName = "Raid" },
    { itemID = 113, name = "Item 113", bossName = "Duke", instanceName = "Spire", reqLevel = 35 },
    { itemID = 114, name = "Item 114", bossName = "Duke", instanceName = "Spire", reqLevel = 32 },
    { itemID = 212, name = "Item 212", bossName = "Duke", instanceName = "Spire", reqLevel = 45 },
    { itemID = 999, name = "Item 999", bossName = "King", instanceName = "Keep" },
    { itemID = 117, name = "Item 117", bossName = "King", instanceName = "Keep" },
    { itemID = 118, name = "Item 118", bossName = "King", instanceName = "Keep" },
    { itemID = 119, name = "Item 119", bossName = "King", instanceName = "Keep" },
    { itemID = 120, name = "Item 120", bossName = "King", instanceName = "Keep" },
    { itemID = 122, name = "Item 122", bossName = "King", instanceName = "Keep" },
}
-- EasyFind's quest, crafted and sold gear (sources mode); a test may add rows.
local GEAR = {
    { itemID = 201, name = "Item 201", kind = "quest", dungeonQuest = true, level = 28, note = "Quest: Long Walk, level 28",
      keywords = { "Long Walk" } },
    { itemID = 101, name = "Item 101", kind = "quest", level = 20, note = "Quest: Twice" },
    { itemID = 202, name = "Item 202", kind = "quest", level = 50, note = "Quest: Far Off, level 50" },
    { itemID = 205, name = "Item 205", kind = "quest", questID = 9002, level = 40, note = "Quest: Uphill, level 40" },
    { itemID = 206, name = "Item 206", kind = "quest", questID = 9001, level = 28, note = "Quest: Done, level 28" },
    { itemID = 207, name = "Item 207", kind = "quest", questID = 9003, note = "Quest: Unknown" },
    { itemID = 211, name = "Item 211", kind = "quest", questID = 9004, level = 33, minLevel = 31, note = "Quest: Gated, level 33" },
    { itemID = 203, name = "Item 203", kind = "world", quality = 2, minLevel = 25, maxLevel = 33, note = "World drop: Creatures of level 25 to 33" },
    { itemID = 208, name = "Item 208", kind = "dungeon", minLevel = 28, maxLevel = 34, note = "Crypt: Creatures of level 28 to 34" },
    { itemID = 209, name = "Item 209", kind = "dungeon", minLevel = 24, maxLevel = 30, side = "A", note = "Jail: Creatures of level 24 to 30" },
    { itemID = 210, name = "Item 210", kind = "dungeon", boe = true, minLevel = 24, maxLevel = 30, side = "A", note = "Jail: Creatures of level 24 to 30" },
    { itemID = 213, name = "Item 213", kind = "sold", pvp = true, repFaction = 889, repStanding = 6, note = "Sold by: Outrider" },
    { itemID = 214, name = "Item 214", kind = "sold", repFaction = 76, repStanding = 5, note = "Sold by: Trader" },
    { itemID = 215, name = "Item 215", kind = "crafted", note = "Crafted: Smith" },
}
if mode ~= "noapi" then
    local API = { VERSION = 1, MINOR = mode == "oldapi" and 9 or (mode == "sources" and 22 or 13) }
    function API.RegisterExtension(def) registered.extensions[def.id] = def end
    function API.RegisterSearchProvider(def) registered.providers[def.key] = def end
    function API.RegisterRowDecorator(def) registered.decorators[def.id] = def end
    function API.RegisterUpgradeJudge(def) registered.judge = def Called("judge", def.extension) end
    function API.UnregisterUpgradeJudge(id) registered.judge = nil Called("unjudge", id) end
    function API.RefreshUpgrades() Called("upgrades") end
    function API.RefreshRowDecorations() Called("repaint") end
    function API.RefreshSearchProvider(key) Called("refresh", key) end
    function API.ShowScope(key, text) Called("scope", key, text) return true end
    function API.OpenSearch(text) Called("search", text) return true end
    function API.RegisterAction(id, name, fn) registered.actions[id .. "." .. name] = fn end
    function API.Fire(id, event, ...) Called("fire", id, event, ...) end
    function API.On(id, event, fn) registered.listeners[id .. "." .. event] = fn end
    function API.HasAction(id, name)
        if id == "loot" then return true end
        return mode == "sources" and id == "sources" and name == "gear"
    end
    function API.CallAction(id, name, arg)
        if id == "loot" and name == "ensure" then arg() return true end
        if id == "loot" and name == "entries" then return DROPS end
        if id == "loot" and name == "open" then Called("lootopen", arg) return true end
        if id == "sources" and name == "gear" then
            Called("gearread")
            return GEAR
        end
    end
    if mode == "sources" then
        function API.ShowItemSources(id) Called("sources", id) return true end
        function API.LinkChecklists(id, def) assert(registered.extensions[id]) registered.links = def end
        function API.RegisterListAction(def) assert(registered.extensions[def.extension]) registered.listAction = def end
        function API.LinkedChecklist(id, key, title) Called("checklist", id, key, title) return registered.noteID end
        function API.SyncChecklist(note, entries) Called("sync", note, entries) end
        function API.OpenNote(note) Called("note", note) end
        function API.ShowRows(key, title, rows, parent) Called("rows", key, title, rows, parent) return true end
    end
    _G.EasyFind = { API = API }
end

local ns = {}
local count = 0
for line in toc:gmatch("[^\r\n]+") do
    if line:match("%.lua") and not line:match("^#") then
        local file = line:match("^(%S+)")
        local path = dir .. "/" .. file:gsub("\\", "/")
        local chunk, err = loadfile(path, "t", env)
        if not chunk then Say("LOAD " .. err) os.exit(1) end
        local ok, runErr = pcall(chunk, addon, ns)
        if not ok then Say("RUN " .. file .. ": " .. tostring(runErr)) os.exit(1) end
        count = count + 1
    end
end
Say("loaded " .. count .. " files (" .. mode .. ")")
if ns.Suffixes then
    ns.Suffixes.items[117], ns.Suffixes.items[118], ns.Suffixes.trees[900] = 900, 900, { 1, 2, 3 }
end

local failed = false
local function Check(ok, what)
    Say((ok and "PASS " or "FAIL ") .. what)
    if not ok then failed = true end
end

local function Fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

-- Frames run until every shown OnUpdate hides itself and every timer
-- due within `span` seconds (all of them without one) has run.
local function Tick(span)
    local stop = span and now + span or math.huge
    for _ = 1, 1000 do
        local any = false
        for _, f in ipairs(frames) do
            if f.shown and f.scripts.OnUpdate then
                any = true
                f.scripts.OnUpdate(f, 0.016)
            end
        end
        if not any then
            local first
            for i, t in ipairs(timers) do
                if t.at <= stop and (not first or t.at < timers[first].at) then first = i end
            end
            if not first then return end
            local t = table.remove(timers, first)
            if t.at > now then now = t.at end
            t.fn()
        end
    end
end

if mode ~= "normal" and mode ~= "sources" then
    Check(next(registered.extensions) == nil and next(registered.providers) == nil and next(registered.decorators) == nil,
          "nothing registered (" .. mode .. ")")
    if mode == "noaddon" then
        Check(printed[1] == nil, "no Forever Leveling BiS: nothing said")
    elseif mode == "oldhost" then
        Check(printed[1] ~= nil and printed[1]:find("Update Forever Leveling BiS", 1, true) ~= nil, "says Forever Leveling BiS needs an update")
    else
        Check(printed[1] ~= nil and printed[1]:find("Update EasyFind", 1, true) ~= nil, "says EasyFind needs an update")
    end
    os.exit(failed and 1 or 0)
end

local ext, D = registered.extensions.flbis, registered.decorators.flbis
local P, W = registered.providers.bis, registered.providers.wish
Check(ext ~= nil and ext.name == "Forever Leveling BiS" and ext.icon ~= nil and ext.open ~= nil and ext.settings ~= nil,
      "the extension, with its name, icon, open and settings")
Check(P ~= nil and P.extension == "flbis" and P.lazy == true and P.aliases[1] == "bis", "the @bis provider")
Check(W ~= nil and W.extension == "flbis" and W.lazy == true, "the @wish provider, its key the scope's word")
-- The bar shows a provider's key as its @ word: "@flbis-best" read as nonsense (2026-11-30).
Check(P.key == P.aliases[1] and W.key == W.aliases[1], "each provider's key is its own @ word")
Check(D ~= nil and type(D.applies) == "function" and type(D.subtext) == "function", "the row decorator")
-- A decorator shares the scope of a provider keyed as its id: @bis listed every marked row (2026-11-25).
Check(registered.providers[D.id] == nil, "no provider keyed as the decorator's id")
Check(registered.judge == nil, "no judge before the world is entered")

-- A list of gear saved as a shopping list: what is not held yet, once each.
if mode == "sources" then
    local act = registered.listAction
    local gear = { { flbisList = "bis", itemID = 101, name = "Item 101" }, { flbisList = "bis", itemID = 102, name = "Item 102" },
                   { flbisList = "bis", itemID = 104, name = "Item 104" }, { flbisList = "wish", itemID = 104, name = "Item 104" },
                   { itemID = 105, name = "Item 105" } }
    Check(registered.links.items == true and act.label(gear, true) == "Save as shopping list (2)", "the button counts the gear not held: "
          .. tostring(act.label(gear, true)))
    Check(act.label(gear, false) == nil and act.label({ gear[1], gear[2] }, true) == nil, "no button in plain search or for one piece")
    Check(#act.tooltip(gear, true).rows == 2, "its tooltip names them")
    act.onClick(gear)
    Check(Last("sync") == nil and printed[#printed]:find("Notes Extension", 1, true) ~= nil, "no Notes: says what the list needs")
    registered.noteID = 7
    act.onClick(gear)
    local sync = Last("sync")
    Check(sync[2] == 7 and #sync[3] == 2 and sync[3][1].line.item == 101 and sync[3][2].line.item == 104 and Last("note")[2] == 7,
          "the list saved and opened")
    printed[#printed] = nil
end

-- An item still loading at the ranking holds nothing up: waiting for loads
-- kept "Ranking" past 20 s (2026-12-02); it joins once it arrives.
loaded[101] = false
Fire("PLAYER_ENTERING_WORLD")
Tick()
Check(registered.judge ~= nil and registered.judge.extension == "flbis", "@upgrades judged by its scores once in the world")
Check(registered.actions["flbis.judges"] and registered.actions["flbis.judges"]() == true, "the judges action says so (the Pawn extension asks)")

local function Names(rows)
    local out = {}
    for i = 1, #rows do out[i] = rows[i].name .. " [" .. tostring(rows[i].searchCommandDesc) .. "]" end
    return table.concat(out, "; ")
end

-- @bis with nothing typed: each slot's pick; typing searches every slot's rows.
local function Picks()
    local out = {}
    for _, row in ipairs(P.rows()) do if P.browse(row) then out[#out + 1] = row end end
    return out
end

-- @bis: ranked when the player looks, never at login or in the background ("you are
-- literally shredding cpu every reload", 2026-12-02); EasyFind's quest and crafted gear
-- is read then too; the gain at a level to come waits for a slot's page (asked of every
-- item, it doubled the ranking).
Check(next(asked) == nil, "nothing rated at login")
if mode == "sources" then Check(Last("gearread") == nil, "quest and crafted gear are not read at login") end
P.rows()
Tick()
local stats0 = registered.actions["flbis.stats"]()
Check(stats0.built == true and stats0.laterCalls == 0, "ranked on the first look, no look ahead asked yet")
Check(P.rows()[1].flbisRow ~= true and Names(Picks()):find("Item 101", 1, true) == nil, "ranked without the item still loading")
-- The level read loads an uncached item: only gear with a gain is read (2026-12-03).
Check(infoRead[113] == nil and infoRead[115] == nil, "gear with no gain now is not read for its level")
-- A type the class never learns is never asked of it nor loaded (a mage's plate, 2026-12-03).
Check(not asked[204] and not infoRead[204] and not requested[204], "a mage's plate is never asked about or loaded")
-- Its load result comes only for a load asked by id (2026-12-02).
Check(requested[101] == true, "the loading item is asked of the client")
Check(Names(Picks()):find("Item 106", 1, true) == nil and requested[106] == true,
      "an upgrade of unknown level is no pick until the client loads it")
loaded[101], uncached[106] = nil, nil
Fire("ITEM_DATA_LOAD_RESULT", 101, true)
Fire("ITEM_DATA_LOAD_RESULT", 106, true)
Tick()
if mode == "sources" then
    Check(Last("gearread") ~= nil and not asked[202], "read at the ranking; a quest past look ahead's reach is not rated")
end
local rows = Picks()
-- Only upgrades: a worn piece is never a pick (2026-12-02).
-- A random suffix item is ranked with its best suffix, as its window ranks one (Jet Chain: its
-- window's neck pick, plain it gains nothing, 2026-12-05); one of a limit category (Enriched Seal
-- and Darkspear Voodoo Seal, 2026-12-05); a quest's reward only once the quest is doable, never
-- after it is done (Courier's Clasp, a level 53 quest's, picked at 35, 2026-12-05).
-- A second trinket must beat the worn one, not the empty place (122 under worn 121, 2026-12-05).
local expected = "Item 101 [Head, Hollow: Lord]; Item 117 of 2 [Neck, Keep: King]; Item 106 [Finger, Hollow: Lady]; "
    .. "Item 104 [Finger, Hollow: Lady]; Item 119 [Trinket, Keep: King]; Item 107 [Main Hand, Keep: King]"
if mode == "sources" then
    expected = "Item 101 [Head, Hollow: Lord]; Item 117 of 2 [Neck, Keep: King]; Item 210 [Wrist, Jail: Creatures of level 24 to 30]; "
        .. "Item 201 [Feet, Quest: Long Walk, level 28]; "
        .. "Item 106 [Finger, Hollow: Lady]; Item 104 [Finger, Hollow: Lady]; Item 119 [Trinket, Keep: King]; "
        .. "Item 107 [Main Hand, Keep: King]"
end
Check(Names(rows) == expected, "@bis: " .. Names(rows))
Check(D.subtext({ itemID = 117, category = "Loot" }) == "+7.0 (+70%), BiS", "a random suffix item's gain is its best suffix's: "
      .. tostring(D.subtext({ itemID = 117, category = "Loot" })))
-- Suffix stats are a share of one budget: armor of one tree, level, quality and slot shares its best suffix.
local suffixCalls = registered.actions["flbis.stats"]().suffixCalls
Check(suffixCalls == 3 and D.subtext({ itemID = 118, category = "Loot" }) == "+5.0 (+50%)",
      "one tree's suffixes are scored once for armor of one budget (" .. tostring(suffixCalls) .. " scores)")
UNIQUE[106] = nil
registered.actions["flbis.rebuild"]()
Tick()
local rings = {}
for _, row in ipairs(Picks()) do if row.searchCommandDesc:find("^Finger") then rings[#rings + 1] = row.itemID end end
Check(table.concat(rings, ",") == "106,106", "a ring not unique fills both places: " .. table.concat(rings, ","))
UNIQUE[106] = true
registered.actions["flbis.rebuild"]()
Tick()
-- Its Sources settings: PvP gear only when turned on, a reputation's
-- vendor gear unless turned off (Advisor's Ring, 2026-12-08).
if mode == "sources" then
    local explain = registered.actions["flbis.explain"]
    Check(explain(213).src == nil and explain(214).src == "sold", "PvP gear is left out; reputation gear counts")
    ForeverLevelingBiSDB.pvp, ForeverLevelingBiSDB.vendorRep = true, false
    registered.actions["flbis.rebuild"]()
    Tick()
    Check(explain(213).src == "sold" and explain(214).src == nil, "PvP on and reputation off: as its settings say")
    ForeverLevelingBiSDB.pvp, ForeverLevelingBiSDB.vendorRep = nil, nil
    registered.actions["flbis.rebuild"]()
    Tick()
    -- Every other switch (2026-12-09): each item's section, or "-" when left out.
    -- A dungeon's BoE drop (105, blue) counts as BoE only; world drops (203, green) are BoE.
    local function Sections()
        local out = {}
        for _, id in ipairs({ 101, 102, 105, 201, 203, 205, 208, 214, 215 }) do out[#out + 1] = explain(id).src or "-" end
        return table.concat(out, ",")
    end
    local all = "dungeon,dungeon,dungeon,quest,world,quest,dungeon,sold,crafted"
    Check(Sections() == all, "every source counts by default: " .. Sections())
    local cases = {
        { "quest", { quest = false }, "dungeon,dungeon,dungeon,-,world,-,dungeon,sold,crafted" },
        { "dungeon quests", { questDungeon = false }, "dungeon,dungeon,dungeon,-,world,quest,dungeon,sold,crafted" },
        { "drops", { drop = false }, "quest,-,dungeon,quest,world,quest,-,sold,crafted" },
        { "BoE", { boe = false }, "dungeon,dungeon,-,quest,-,quest,dungeon,sold,crafted" },
        { "dungeons' BoE", { boeDungeon = false }, "dungeon,dungeon,-,quest,world,quest,dungeon,sold,crafted" },
        { "green BoE", { boeUncommon = false }, "dungeon,dungeon,dungeon,quest,-,quest,dungeon,sold,crafted" },
        { "blue BoE", { boeRare = false }, "dungeon,dungeon,-,quest,world,quest,dungeon,sold,crafted" },
        { "crafted", { crafted = false }, "dungeon,dungeon,dungeon,quest,world,quest,dungeon,sold,-" },
        { "vendor", { vendor = false }, "dungeon,dungeon,dungeon,quest,world,quest,dungeon,-,crafted" },
    }
    for _, case in ipairs(cases) do
        for k, v in pairs(case[2]) do ForeverLevelingBiSDB[k] = v end
        registered.actions["flbis.rebuild"]()
        Tick()
        Check(Sections() == case[3], case[1] .. " off: " .. Sections())
        for k in pairs(case[2]) do ForeverLevelingBiSDB[k] = nil end
    end
    registered.actions["flbis.rebuild"]()
    Tick()
    -- A switch changed in its window ranks again on the next look, with no change of gear.
    ForeverLevelingBiSDB.quest = false
    P.rows()
    Tick()
    Check(Sections() == cases[1][3], "a switch changed: @bis ranks again on the next look: " .. Sections())
    ForeverLevelingBiSDB.quest = nil
    P.rows()
    Tick()
    Check(Sections() == all, "and back: " .. Sections())

    -- Who can have an item, as its window decides (2026-12-09).
    local gearCount, dropCount = #GEAR, #DROPS
    local function Rebuild() registered.actions["flbis.rebuild"]() Tick() end
    local function Srcs(ids)
        local out = {}
        for _, id in ipairs(ids) do out[#out + 1] = explain(id).src or "-" end
        return table.concat(out, ",")
    end
    -- A ring not unique comes twice only from a source besides a quest, which gives one.
    GEAR[#GEAR + 1] = { itemID = 216, name = "Item 216", kind = "quest", level = 20, note = "Quest: Ring" }
    -- A craft counts from the level its skill rank is trained at; one that binds on pickup
    -- only for a profession known (Tailoring here).
    GEAR[#GEAR + 1] = { itemID = 217, name = "Item 217", kind = "crafted", skill = 164, rank = 250, note = "Crafted: 250" }
    GEAR[#GEAR + 1] = { itemID = 218, name = "Item 218", kind = "crafted", skill = 164, rank = 50, bop = true, note = "Crafted: Smith" }
    GEAR[#GEAR + 1] = { itemID = 223, name = "Item 223", kind = "crafted", skill = 197, rank = 50, bop = true, note = "Crafted: Tailor" }
    -- A quest for another class, one for orc mages; a starting zone's vendor for humans.
    GEAR[#GEAR + 1] = { itemID = 219, name = "Item 219", kind = "quest", level = 20, reqClass = 1, note = "Quest: Warriors" }
    GEAR[#GEAR + 1] = { itemID = 224, name = "Item 224", kind = "quest", level = 20, reqClass = 128, reqRace = 2, setID = 77,
                        note = "Quest: Orc mages" }
    GEAR[#GEAR + 1] = { itemID = 220, name = "Item 220", kind = "sold", npcID = 501, startRaces = 1, note = "Sold by: Elwynn" }
    -- Naming no required level: sold gear from its zone's lowest level, a boss's from its dungeon's.
    GEAR[#GEAR + 1] = { itemID = 221, name = "Item 221", kind = "sold", npcID = 502, minLevel = 40, note = "Sold by: Far" }
    DROPS[#DROPS + 1] = { itemID = 222, name = "Item 222", bossName = "Deep", instanceName = "Pit", npcID = 900, minLevel = 45 }
    Rebuild()
    local fingers = {}
    for _, row in ipairs(Picks()) do if row.searchCommandDesc:find("^Finger") then fingers[#fingers + 1] = row.itemID end end
    Check(table.concat(fingers, ",") == "216,106", "a quest's ring fills one place: " .. table.concat(fingers, ","))
    local ids = { 217, 218, 223, 219, 224, 220, 221, 222 }
    Check(Srcs(ids) == "crafted,-,crafted,-,quest,-,sold,dungeon",
          "bind on pickup crafts, quests and starting zone vendors as its window has them: " .. Srcs(ids))
    Check(explain(217).gain == false and explain(221).gain == false and explain(222).gain == false,
          "a level 250 craft, a level 40 zone's ware and a level 45 dungeon's drop: none for a level 30")
    -- Its blacklist, changed in its window: out on the next look.
    local char = ForeverLevelingBiSDB.chars["Al Test-Realm"]
    char.blacklist = { item = { [223] = true }, set = { [77] = true }, vendor = { [502] = "Far" }, rep = { [76] = "Trade" },
                       boss = { [900] = "Deep" }, dungeon = { Hollow = true } }
    P.rows()
    Tick()
    ids = { 223, 224, 221, 214, 222, 102, 101 }
    Check(Srcs(ids) == "-,-,-,-,-,-,quest", "its blacklist: items, sets, vendors, reputations, bosses, dungeons: " .. Srcs(ids))
    char.blacklist = nil
    for i = #GEAR, gearCount + 1, -1 do GEAR[i] = nil end
    for i = #DROPS, dropCount + 1, -1 do DROPS[i] = nil end
    Rebuild()
end
if mode == "sources" then
    local up, done = registered.actions["flbis.explain"](205), registered.actions["flbis.explain"](206)
    Check(up.src == "quest" and up.floor == 37 and up.gain == false and up.later == 6,
          "a quest 10 levels up: its reward is for later, from 3 levels under the quest's")
    Check(done.src == nil and not asked[206], "a done quest's reward is no candidate, never rated")
    local unknown = registered.actions["flbis.explain"](207)
    Check(unknown.src == "quest" and unknown.gain == false and unknown.later == 4,
          "a quest of no known level: its reward's item level stands for it (Stick No Rock, 2026-12-05)")
    local gated = registered.actions["flbis.explain"](211)
    Check(gated.floor == 31 and gated.gain == false and gated.later == 2,
          "a quest that asks a level above 3 under its own: its reward waits for that level")
    local crypt, jail, boe = registered.actions["flbis.explain"](208), registered.actions["flbis.explain"](209),
        registered.actions["flbis.explain"](210)
    Check(crypt.src == "dungeon" and crypt.dropLevel == 28 and crypt.gain == 2,
          "a dungeon's drop with no required level opens at its dungeon's level, not its item level's")
    Check(jail.src == nil and not jail.gain and jail.later == nil,
          "the other side's dungeon: its bind on pickup drop is no candidate")
    Check(boe.src == "dungeon" and boe.gain == 3, "its bind on equip drop still is, from the auction house")
end
Check(rows[1].scopedName == true and rows[1].icon == 1101 and rows[1].flbisList == true, "its rows: found by name only under @bis, with the item's icon")

-- The trinket waited on its item data: it joins once rated.
loaded[110] = nil
Fire("ITEM_DATA_LOAD_RESULT", 110, true)
Tick()
local stats = registered.actions["flbis.stats"]()
Check(stats.built == true and stats.queued == 0 and stats.pending == 0, "the stats action: built, nothing queued or waiting")
rows = Picks()
Check(Names(rows):find("Item 110 [Trinket, Keep: King]", 1, true) ~= nil, "a late item joins @bis: " .. Names(rows))

-- The marks after a row's subtext.
local function Mark(row)
    if not D.applies(row) then return nil end
    return D.subtext(row)
end
Check(Mark({ itemID = 101, category = "Loot" }) == "+5.0 (+33%), BiS, Tank", "a best in slot drop on a wish list: " .. tostring(Mark({ itemID = 101 })))
Check(Mark({ itemID = 102, category = "Loot" }) == "+2.0 (+13%), Wish list", "a smaller gain on the first list: " .. tostring(Mark({ itemID = 102 })))
Check(Mark({ itemID = 109, category = "Loot" }) == "-2.0 (-10%)", "a loss, as its tooltip writes one: " .. tostring(Mark({ itemID = 109 })))
Check(Mark({ itemID = 103 }) == nil, "gear the character cannot wear: nothing")
Check(Mark({ itemID = 204, category = "Loot" }) == nil and not asked[204], "a mage's plate row: nothing, never asked")
Check(Mark({ itemID = 111 }) == nil and not Names(Picks()):find("Item 111", 1, true),
      "gear above the character's level: no mark, no pick, though its gain passed")
Check(Mark({ itemID = 111, flbisList = true }) == "+13.0 (+130%), Level 60",
      "in its slot's ranking it shows its gain then and the level: " .. tostring(Mark({ itemID = 111, flbisList = true })))
Check(Mark({ itemID = 112 }) == nil and not Names(Picks()):find("Item 112", 1, true)
      and Mark({ itemID = 112, flbisList = true }) == "+9.0, Level 83",
      "a drop naming no required level: its item level less 5 decides: " .. tostring(Mark({ itemID = 112, flbisList = true })))
-- What is worn is no row of @bis: its picks showed every worn piece (2026-12-02).
local wornRow = false
for _, row in ipairs(P.rows()) do if row.itemID == 300 then wornRow = true end end
Check(not wornRow, "no worn piece in @bis, picks or slot pages")

-- Hovering a row: the item as it is rated, the worn piece beside it.
local shownTip = {}
_G.CreateBaseTooltipInfo = function(getter, link) return { getterName = getter, getterArgs = { link } } end
local tip = { ProcessInfo = function(_, info) shownTip.info = info end }
local function Shown() return shownTip.info and shownTip.info.compareItem and shownTip.info.getterArgs[1] end
Check(P.tooltip(rows[1], tip) == true and Shown() == "item:" .. rows[1].itemID, "an @bis row shows its item's tooltip, compared")
Check(P.tooltip({ itemID = 117 }, tip) and Shown() == "item:117::::::::::::1:2",
      "a random suffix item's tooltip is its best suffix's: " .. tostring(Shown()))
Check(W.tooltip ~= nil and P.tooltip({ name = "Ranking" }, tip) == false, "@wish rows too; the ranking line has none")
Check(Mark({ itemID = 300 }) == nil, "worn gear: nothing")
Check(Mark({ itemID = 999 }) == nil and Mark({ name = "Somewhere" }) == nil, "no gear, no item: nothing")
Check(Mark({ itemID = 101, upgradeSlot = 1 }) == "BiS, Tank", "an @upgrades row shows its percent already: " .. tostring(Mark({ itemID = 101, upgradeSlot = 1 })))
Check(Mark(rows[1]) == "+5.0 (+33%)", "@bis rows take the gain alone")

-- The judge's verdicts.
local rate = registered.judge.rate
Check(rate(101) == 33 and rate(103) == false and rate(109) == false and rate(999) == nil, "the judge: percent, no upgrade, not gear")
if mode == "sources" then
    local empty, gain = rate(201)
    Check(empty == true and gain == 6, "an empty slot's verdict carries its gain to sort by")
end

-- @wish: every list, the item's name once the client has it.
local wish = W.rows()
Check(Names(wish) == "Item 102 [Wish list, You have it]; Item 101 [Tank]", "@wish: " .. Names(wish))
Check(requested[104] == true, "an unnamed item is asked of the server")
unnamed[104] = nil
now = now + 5
D.applies({ itemID = 1 })
Check(Last("refresh") and Last("refresh")[2] == "wish", "@wish is built again on a later look")
wish = W.rows()
Check(Names(wish):find("Item 104 [Alts]", 1, true) ~= nil, "the account's list: " .. Names(wish))
table.insert(ForeverLevelingBiSDB.wishLists[1].items, { id = 106 })
now = now + 5
calls = {}
D.applies({ itemID = 1 })
Check(Last("refresh") and Last("refresh")[2] == "wish", "a list edited in Forever Leveling BiS rebuilds @wish")
Check(Mark({ itemID = 106 }) == "+4.0 (+50%), BiS, Alts", "the new entry marks its row")

-- A slot's page: its ranked rows, its picks first, then the rest; typing @bis finds them all.
-- The chest's look ahead is asked when its page is first shown.
Check(Mark({ itemID = 113, flbisList = true }) == nil, "no look ahead before its slot page")
Check(not (asked[113] or asked[114] or asked[212] or requested[113] or requested[212]),
      "gear above your level is never asked of the host or loaded at the ranking")
P.pages()[5].rows()
Tick()
Check(asked[113] and asked[114] and not asked[212] and not requested[212],
      "a slot page asks its look ahead's gear, never gear past its reach")
local heads = {}
for _, row in ipairs(P.rows()) do if row.flbisGroup == rows[1].flbisGroup then heads[#heads + 1] = row.itemID end end
Check(table.concat(heads, ",") == (mode == "sources" and "101,203,102" or "101,102"), "the head slot ranks its rows, the pick first: " .. table.concat(heads, ","))
Check(not P.browse({ itemID = 102, flbisGroup = 1 }), "a slot's other rows wait for typing")
local chest = {}
for _, row in ipairs(P.rows()) do if row.searchCommandDesc:find("^Chest") then chest[#chest + 1] = row.itemID end end
Check(table.concat(chest, ",") == "109,114,113",
      "a slot's page keeps the alternatives, then the next levels' gear, nearest first: " .. table.concat(chest, ","))
Check(Mark({ itemID = 113, flbisList = true }) == "+4.0 (+22%), Level 35", "gear for a level to come: " .. tostring(Mark({ itemID = 113, flbisList = true })))

-- Its pages under @bis: "@bis feet" or "@bis boots" opens a slot's ranking, in order.
local function Ids(list)
    local out = {}
    for _, row in ipairs(list) do
        out[#out + 1] = row.heading and ("[" .. row.heading .. (row.folded and "*]" or "]")) or tostring(row.itemID)
    end
    return table.concat(out, ",")
end
local slotPages = P.pages()
Check(#slotPages == 15 and slotPages[10].title == "Feet" and slotPages[10].words[1] == "Feet",
      "a page per slot, titled by the slot, its English name first")
local words = table.concat(slotPages[10].words, ",") .. "|" .. table.concat(slotPages[11].words, ",")
Check(words:find("boots", 1, true) and words:find("ring", 1, true), "each answers to the words players use: " .. words)
-- A page ranks every source together, then each source folded (2026-12-08);
-- gear from one source has its section alone.
local headPage = mode == "sources" and "[All sources (3)],101,203,102,[Dungeons (2)*],101,102,[World drops (1)*],203"
    or "[Dungeons (2)],101,102"
Check(Ids(slotPages[1].rows()) == headPage,
      "a page: all sources ranked, then each source folded: " .. Ids(slotPages[1].rows()))
Check(Ids(slotPages[5].rows()) == "[Dungeons (1)],109,[Best in Slot (look ahead)*],114,113",
      "look ahead folded under its own heading, the nearest level first: " .. Ids(slotPages[5].rows()))
Check(Ids(slotPages[9].rows()) == "", "what is worn is no row of its page: " .. Ids(slotPages[9].rows()))
if mode == "sources" then
    Check(Ids(slotPages[10].rows()) == "[Quests (1)],201", "a quest reward under Quests: " .. Ids(slotPages[10].rows()))
end
local headed = false
for _, row in ipairs(P.rows()) do headed = headed or row.heading ~= nil end
Check(not headed, "headings stay out of @bis's search")
Check(P.pages() == slotPages, "the pages are kept, not built per keystroke")
local wishPages = W.pages()
local titles = {}
for i, page in ipairs(wishPages) do titles[i] = page.title end
Check(table.concat(titles, ",") == "Wish list,Tank,Alts", "a page per wish list: " .. table.concat(titles, ","))
Check(Ids(wishPages[2].rows()) == "101" and wishPages[1].words[2] == "Wish" and wishPages[1].words[3] == "list",
      "a list's page holds its items and answers to each word of its name")
Check(W.pages() == wishPages, "list pages are kept while the lists stay as they are")
Check(Mark({ itemID = 109, flbisList = true }) == "-2.0 (-10%)", "an alternative's row shows its loss")

-- The gestures: click the slot's best, Alt the sources, Ctrl try on, Shift link.
local held = {}
_G.IsAltKeyDown = function() return held.alt == true end
_G.IsControlKeyDown = function() return held.ctrl == true end
_G.IsShiftKeyDown = function() return held.shift == true end
local tried, linked
_G.DressUpItemLink = function(link) tried = link end
_G.ChatEdit_InsertLink = function(link) linked = link return true end
calls = {}
P.select(rows[1])
if mode == "sources" then
    local page = Last("rows")
    Check(page and page[2] == "bis" and page[3] == "Head" and page[4][1].heading and page[4][2].itemID == 101 and page[4][3].itemID == 203,
          "a click shows the head slot's ranked page")
    Check(page and page[5] == "bis", "the slot's page steps back to @bis")
else
    Check(Last("scope") and Last("scope")[2] == "bis" and Last("scope")[3] == "Head", "a click narrows @bis to the slot")
end
held.alt = true
P.select(rows[1])
if mode == "sources" then
    Check(Last("sources") and Last("sources")[2] == 101, "Alt opens the item's sources page")
else
    Check(Last("lootopen") and Last("lootopen")[2] == 101, "Alt on a drop: directions to it, until EasyFind opens sources")
    P.select({ name = "Item 201", itemID = 201 })
    Check(Last("search") and Last("search")[2] == "Item 201", "Alt on anything else: EasyFind's search for it")
end
held.alt, held.ctrl = nil, true
P.select(rows[1])
Check(tried == "item:101", "Ctrl tries it on")
held.ctrl, held.shift = nil, true
P.select(rows[1])
Check(linked == "item:101", "Shift links it in chat")
held.shift = nil
local hint = P.hint(rows[1])
Check(type(hint) == "table" and hint.click == "Slot ranking" and hint.ctrl == "Try on" and hint.shift == "Link"
      and hint.alt == (mode == "sources" and "Sources" or "Directions"), "the hover hint names each gesture")

-- The tile: @bis in slot order where EasyFind shows rows in order, else its scope.
calls = {}
ext.open()
if mode == "sources" then
    local shown = Last("rows")
    Check(shown and shown[2] == "bis" and shown[3] == "Best in slot" and shown[4][1].itemID == 101, "the tile shows @bis in slot order")
else
    Check(Last("scope") and Last("scope")[2] == "bis", "the tile opens @bis")
end
local menu = ext.menu()
Check(#menu == 5 and menu[1].label == "Wish lists" and menu[4].label == "Open Forever Leveling BiS", "the tile's menu")
menu[1].onClick()
Check(Last("scope")[2] == "wish", "Wish lists opens @wish")
menu[2].onClick()
Check(Last("scope")[2] == "upgrades", "Upgrades opens @upgrades")
menu[4].onClick()
menu[5].onClick()
Check(hostOpened == 1 and trackerToggled == 1, "its window and its wish list tracker open from the menu")

-- A new spec: every verdict stale, @bis ranked again on the next look.
GAINS[102] = 9
spec = "fury"
calls = {}
asked = {}
hostChanged[1]()
Tick()
Check(asked[106] == nil and registered.actions["flbis.stats"]().built == false, "a change rates nothing in the background")
P.rows()
Tick()
P.rows()
Tick()
rows = Picks()
Check(rows[1].itemID == 102, "a spec change ranks again: " .. Names(rows))
Check(Last("repaint") ~= nil and Last("upgrades") ~= nil, "rows repaint and @upgrades is built again")
calls = {}
hostChanged[1]()
Tick()
Check(Last("refresh") == nil, "its change signal with nothing changed builds nothing")

-- An item the client cannot load is never asked again: it failed again every
-- frame (22% CPU, 2026-12-02). One that stays loading is given up after a few waits.
local tries = 0
local GetGain = FLB.GetGain
FLB.GetGain = function(id, ...)
    if id == 115 or id == 116 then tries = tries + 1 end
    return GetGain(id, ...)
end
D.subtext({ itemID = 115 })
Tick()
Fire("ITEM_DATA_LOAD_RESULT", 115, false)
Tick()
tries = 0
for _ = 1, 5 do
    D.subtext({ itemID = 115 })
    hostChanged[1]()
    Tick()
end
Check(tries == 0, "a failed load is never asked again (" .. tries .. " asks)")
tries = 0
D.subtext({ itemID = 116 })
Tick()
for _ = 1, 10 do
    Fire("ITEM_DATA_LOAD_RESULT", 116, true)
    hostChanged[1]()
    Tick()
end
stats = registered.actions["flbis.stats"]()
local asks = tries
tries = 0
for _ = 1, 5 do
    Fire("ITEM_DATA_LOAD_RESULT", 116, true)
    hostChanged[1]()
    Tick()
end
Check(tries == 0 and stats.pending == 0 and stats.queued == 0 and stats.gaveUp == 1,
      "a load that never ends is given up (" .. asks .. " asks), then asked nothing more")

-- Thousands loading push each other out of the client's cache: an item is
-- rated on its load, before it is gone (a level 29 hunter's picks, 2026-12-09).
uncached[125] = true
D.subtext({ itemID = 125 })
Tick()
uncached[125] = nil
local GetGain0, rated = FLB.GetGain, 0
FLB.GetGain = function(...) rated = rated + 1 return GetGain0(...) end
Fire("ITEM_DATA_LOAD_RESULT", 125, true)
FLB.GetGain = GetGain0
-- Rated in the rater's frame budget, never in the load event (a burst of loads
-- took 140 ms frames, 2026-12-09).
Check(rated == 0, "a load rates nothing in its event (" .. rated .. " asks)")
uncached[125] = true
Tick()
local e125 = registered.actions["flbis.explain"](125)
Check(e125.gain == 3 and e125.pending == nil, "rated on its load, before the client lets it go (" .. tostring(e125.gain) .. ")")
uncached[125] = nil

-- Equal scores: the higher item level first, as its window ranks them
-- (Cutthroat's Vest over Scaled Leather Tunic, 2026-12-09).
DROPS[#DROPS + 1] = { itemID = 128, name = "Item 128", bossName = "King", instanceName = "Keep" }
DROPS[#DROPS + 1] = { itemID = 129, name = "Item 129", bossName = "King", instanceName = "Keep" }
registered.actions["flbis.rebuild"]()
Tick()
local cloak
for _, row in ipairs(P.rows()) do
    if row.flbisPick and (row.itemID == 128 or row.itemID == 129) then cloak = row.itemID end
end
Check(cloak == 129, "equal scores: the higher item level is the pick (" .. tostring(cloak) .. ")")
DROPS[#DROPS], DROPS[#DROPS - 1] = nil, nil
registered.actions["flbis.rebuild"]()
Tick()

-- Its window lists no gear that scores nothing (a ring scoring 0 picked on a level 14
-- mage, 2026-12-09), and no boss drop of the other side's dungeon (Hall of Thanes
-- for a Horde one) but a BoE one, which sells.
DROPS[#DROPS + 1] = { itemID = 225, name = "Item 225", bossName = "Thane", instanceName = "Hall", side = "A" }
DROPS[#DROPS + 1] = { itemID = 226, name = "Item 226", bossName = "Thane", instanceName = "Hall", side = "A", boe = true }
DROPS[#DROPS + 1] = { itemID = 227, name = "Item 227", bossName = "King", instanceName = "Keep" }
registered.actions["flbis.rebuild"]()
Tick()
local listed = {}
for _, row in ipairs(P.rows()) do if row.itemID then listed[row.itemID] = true end end
local ex = registered.actions["flbis.explain"]
Check(ex(225).src == nil and ex(226).src == "dungeon", "the other side's dungeon: its boss drops out, a BoE one kept")
Check(not listed[227], "gear that scores nothing is in no list")
for _ = 1, 3 do DROPS[#DROPS] = nil end
registered.actions["flbis.rebuild"]()
Tick()

-- A worn link's name and color going blank is no change of gear (every
-- rating reset 13 s after login, 2026-12-09); an enchant is.
local gen0 = registered.actions["flbis.stats"]().gen
wornNameless = true
hostChanged[1]()
Tick()
Check(registered.actions["flbis.stats"]().gen == gen0, "a worn link going nameless resets no rating")
wornNameless = false
hostChanged[1]()
Tick()
Check(registered.actions["flbis.stats"]().gen == gen0, "nor its name coming back")

-- Settings: switches save only while off; the judge steps aside for the Pawn extension.
local boxes = {}
local kit = setmetatable({}, { __index = function(_, k)
    return function(_, label, get, set)
        if k == "Checkbox" then boxes[#boxes + 1] = { label = label, get = get, set = set } end
        return Stub()
    end
end })
local ok, err = pcall(ext.settings, Stub(), kit)
Check(ok and #boxes == 5, "the settings page builds five switches" .. (ok and "" or (": " .. tostring(err))))
-- The worn piece beside our rows without Shift: off by default, set here or
-- in the filter flyout (2026-12-08).
local flyout = ext.options and ext.options[1]
Check(flyout and flyout.label == boxes[5].label and P.compare(rows[1]) == false and W.compare == P.compare,
      "compare without Shift: off, on the settings page and the filter flyout")
flyout.set(true)
Check(boxes[5].get() == true and P.compare(rows[1]) == true and env.EasyFindForeverLevelingBiSDB.compare == true,
      "compare without Shift: on from the flyout, saved, asked on hover")
boxes[5].set(false)
Check(P.compare(rows[1]) == false and env.EasyFindForeverLevelingBiSDB.compare == nil, "compare without Shift: off again, saved as nothing")
Check(boxes[4].get() == true, "@upgrades is judged by default")
boxes[4].set(false)
Check(registered.judge == nil, "off: no judge")
local db = env.EasyFindForeverLevelingBiSDB
Check(db and db.noJudge == true and Last("unjudge") and Last("fire")[3] == "judgeChanged" and Last("fire")[4] == false,
      "off: the judge leaves and the Pawn extension is told")
Check(registered.actions["flbis.judges"]() == false, "the judges action says off")
boxes[4].set(true)
Check(db.noJudge == nil and registered.judge ~= nil, "on again: saved as nothing, judging again")
boxes[1].set(false)
Check(Mark({ itemID = 102 }) == "BiS, Wish list", "gain off: " .. tostring(Mark({ itemID = 102 })))
boxes[2].set(false)
boxes[3].set(false)
Check(Mark({ itemID = 102 }) == nil, "every mark off: nothing")

os.exit(failed and 1 or 0)
