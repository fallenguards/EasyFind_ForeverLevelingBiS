std = "lua51"
max_line_length = false
-- dev/ (the probe addon) stays out of git and the zip
exclude_files = { "dev/**" }

-- Standard WoW addon patterns, not real issues.
ignore = {
    "431",  -- shadowing upvalue
    "432",  -- shadowing upvalue argument
}

-- Globals this addon sets
globals = {
    "EasyFindForeverLevelingBiSDB",
}

-- The game, EasyFind and Forever Leveling BiS (read-only)
read_globals = {
    "UNIT_LEVEL_TEMPLATE",
    "EasyFind", "ForeverLevelingBiS_API", "ForeverLevelingBiSDB", "ForeverLevelingBiSChar",
    "ForeverLevelingBiS_ToggleWishList", "SlashCmdList",
    "C_Item", "C_Timer", "CreateBaseTooltipInfo", "C_AddOns", "C_QuestLog", "UnitFactionGroup", "CreateFrame", "GetLocale", "GetTime", "UnitLevel", "UnitClass", "UnitRace", "GetProfessions", "GetProfessionInfo",
    "GetInventoryItemID", "GetInventoryItemLink", "debugprofilestop",
    "IsAltKeyDown", "IsControlKeyDown", "IsShiftKeyDown", "DressUpItemLink",
    "ChatEdit_GetActiveWindow", "ChatEdit_InsertLink", "ChatFrame_OpenChat",
}
