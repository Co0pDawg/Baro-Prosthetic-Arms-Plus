-- luacheck config for Utility Arm Plus. Run from the repo root:
--   luacheck UtilityArmPlus/Lua tests/run_tests.lua
-- MoonSharp (the LuaCs interpreter) is close to Lua 5.2.
std = "lua52"
max_line_length = 140

-- Engine globals provided by LuaCs, read-only for the mod.
local luacs_globals = {
    "Hook", "Game", "CLIENT", "SERVER", "LuaUserData", "Item", "ItemPrefab", "Entity", "InvSlotType", "Character",
}

-- UtilityArmPlus is the mod's one global table (STANDARDS.md: one global named after the mod).
files["UtilityArmPlus/Lua"] = {
    globals = { "UtilityArmPlus" },
    read_globals = luacs_globals,
}

-- The test runner defines stubs for the same globals, and swaps print to capture log lines.
files["tests/run_tests.lua"] = {
    globals = {
        "UtilityArmPlus", "Hook", "Game", "CLIENT", "SERVER", "LuaUserData", "Item", "ItemPrefab", "Entity",
        "InvSlotType", "Character", "print",
    },
}
