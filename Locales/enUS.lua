local _, ns = ...

-- Every string the player sees. Other locales override keys in files of
-- their own; a missing key falls back to this one.
local L = setmetatable({}, { __index = function(_, k) return k end })
ns.L = L

L["EXT_NAME"] = "Forever Leveling BiS"
L["EXT_DESC"] = "Your best gear per slot and your wish lists, scored by Forever Leveling BiS."
L["SETTINGS_HINT"] = "Scores come from Forever Leveling BiS, for the spec and weights picked in it."

L["BEST_LABEL"] = "Best in slot"
L["WISH_LABEL"] = "Wish lists"
L["RANKING"] = "Ranking your gear..."
L["WORN"] = "Worn"
L["BEST_MARK"] = "BiS"
L["WISH_DEFAULT"] = "Wish list"
L["OWNED"] = "You have it"
L["HINT_SOURCES"] = "Sources"
L["SLOT_TITLE_FMT"] = "BiS: %s"
L["HINT_SLOT"] = "Slot ranking"
L["SECTION_EVERY"] = "All sources"
L["SECTION_QUEST"] = "Quests"
L["SECTION_DUNGEON"] = "Dungeons"
L["SECTION_RAID"] = "Raids"
L["SECTION_CRAFTED"] = "Crafted"
L["SECTION_WORLD"] = "World drops"
L["SECTION_SOLD"] = "Vendors"
L["SECTION_ALL_FMT"] = "%s (%d)"
L["SECTION_AHEAD"] = "Best in Slot (look ahead)"
L["HINT_DIRECTIONS"] = "Directions"
L["HINT_SEARCH"] = "Search"
L["HINT_TRYON"] = "Try on"
L["HINT_LINK"] = "Link"
L["LIST_CHECKLIST_FMT"] = "Save as shopping list (%d)"
L["LIST_CHECKLIST_TIP"] = "Saves the gear you do not have yet as a list in Notes. A piece ticks itself once you have it."
L["NOTE_TITLE"] = "Gear to get"
L["NEED_NOTES"] = "A list needs the EasyFind: Notes Extension."

L["OPT_GAIN"] = "Gain on gear rows"
L["OPT_BEST"] = "Mark best in slot gear"
L["OPT_WISH"] = "Mark wish list items"
L["OPT_JUDGE"] = "Rank @upgrades by its scores"
L["OPT_JUDGE_TIP"] = "Off: EasyFind's own comparison, or Pawn's with the Pawn extension."
L["OPT_COMPARE"] = "Compare with worn gear without Shift"

L["MENU_OPEN"] = "Open Forever Leveling BiS"
L["MENU_TRACKER"] = "Wish list tracker"
L["MENU_UPGRADES"] = "Upgrades"

L["NEEDS_EASYFIND"] = "This EasyFind is too old for the Forever Leveling BiS extension. Update EasyFind."
L["NEEDS_HOST"] = "This Forever Leveling BiS has no scores for other addons yet. Update Forever Leveling BiS."
