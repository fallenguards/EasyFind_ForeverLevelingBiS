-- Forever Leveling BiS's wish lists: the character's own and the account's,
-- read from its saved data (its API has none), never written. A row of an
-- item on one names the list; @wish lists them all.
local _, ns = ...
local H = ns.Host
if not H then return end
local API, L = ns.API, ns.L

local C_Item = C_Item
local tconcat = table.concat

local KEY = "wish"
local INDEX_AGE = 1       -- seconds an index of the lists is kept
local NONE = {}

local W = {
    index = {},           -- itemID -> list names
    builtAt = nil,
    sig = nil,            -- the lists' shape the rows were built from
    rowsSig = nil,
    byName = {},          -- list name -> its rows
    pages = nil,
    pagesSig = nil,
}
local Wish = {}
ns.Wish = Wish

-- Every list this character sees, in its order: the character's first
-- list, its others, the account's.
function Wish.Lists()
    local out = {}
    local db, me = ForeverLevelingBiSDB, ForeverLevelingBiSChar
    if type(db) ~= "table" then return out end
    local key = type(me) == "table" and me.key
    local char = key and type(db.chars) == "table" and db.chars[key]
    if type(char) == "table" then
        out[1] = { name = char.wishName or L["WISH_DEFAULT"], items = char.wish or NONE }
        for _, list in ipairs(char.wishLists or NONE) do
            out[#out + 1] = { name = list.name or L["WISH_DEFAULT"], items = list.items or NONE }
        end
    end
    for _, list in ipairs(db.wishLists or NONE) do
        out[#out + 1] = { name = list.name or L["WISH_DEFAULT"], items = list.items or NONE }
    end
    return out
end

-- The item's lists by name, rebuilt at most once a second; the rows of
-- @wish are built again when the lists changed.
local function Index()
    local now = GetTime()
    if W.builtAt and now - W.builtAt < INDEX_AGE then return W.index end
    W.builtAt = now
    local index, parts = {}, {}
    local lists = Wish.Lists()
    for i = 1, #lists do
        local list = lists[i]
        parts[#parts + 1] = list.name
        for _, e in ipairs(list.items) do
            local id = type(e) == "table" and e.id
            if id then
                local names = index[id]
                if not names then
                    names = {}
                    index[id] = names
                end
                if names[#names] ~= list.name then names[#names + 1] = list.name end
                parts[#parts + 1] = id
            end
        end
    end
    W.index = index
    W.sig = tconcat(parts, "|")
    if W.rowsSig and W.sig ~= W.rowsSig then
        W.rowsSig = nil
        API.RefreshSearchProvider(KEY)
    end
    return index
end

function Wish.Names(itemID)
    local names = Index()[itemID]
    return names and tconcat(names, ", ") or nil
end

function Wish.Rows()
    Index()
    W.rowsSig = W.sig
    local rows, missing, byName = {}, false, {}
    local lists = Wish.Lists()
    for i = 1, #lists do
        local list = lists[i]
        local own = byName[list.name] or {}
        byName[list.name] = own
        for _, e in ipairs(list.items) do
            local id = type(e) == "table" and e.id
            local name = id and C_Item.GetItemNameByID(id)
            if id and not name then
                C_Item.RequestLoadItemDataByID(id)
                missing = true
            elseif id then
                local desc = list.name
                if (C_Item.GetItemCount(id, true) or 0) > 0 then desc = desc .. ", " .. L["OWNED"] end
                rows[#rows + 1] = {
                    name = name,
                    itemID = id,
                    icon = C_Item.GetItemIconByID(id),
                    scopedName = true,
                    flbisList = true,
                    searchCommandDesc = desc,
                    keywords = { list.name },
                }
                own[#own + 1] = rows[#rows]
            end
        end
    end
    -- An item the client has not named yet: built again on a later look.
    if missing then W.rowsSig = "" end
    W.byName = byName
    return rows
end

-- Its pages under @wish (MINOR 15): "@wish tank" opens the Tank list. Built
-- again only when the lists changed: asked on every keystroke.
function Wish.Pages()
    Index()
    if W.pages and W.pagesSig == W.sig then return W.pages end
    W.pagesSig = W.sig
    local pages = {}
    for _, list in ipairs(Wish.Lists()) do
        local name = list.name
        local words = { name }
        for word in name:gmatch("%S+") do
            if word ~= name then words[#words + 1] = word end
        end
        pages[#pages + 1] = { title = name, words = words, rows = function()
            Wish.Rows()
            return W.byName[name] or NONE
        end }
    end
    W.pages = pages
    return pages
end

-- The lists looked at again (each paint asks): @wish follows their edits.
function Wish.Touch()
    Index()
end

function Wish.Show()
    W.builtAt = nil
    Index()
    API.RefreshSearchProvider(KEY)
    API.ShowScope(KEY)
end

Wish.KEY = KEY
