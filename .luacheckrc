-- luacheck config for Prosthetics Plus. Run from the repo root:
--   luacheck ProstheticsPlus/Lua tests/run_tests.lua tests/lua
-- MoonSharp (the LuaCs interpreter) is close to Lua 5.2.
std = "lua52"
max_line_length = 140

-- Engine globals provided by LuaCs, read-only for the mod.
local luacs_globals = {
    "Hook", "Game", "CLIENT", "SERVER", "LuaUserData", "Item", "ItemPrefab", "Entity", "InvSlotType", "Character",
    "CharacterHealth", "PlayerInput", "Inventory", "GUI", "InputType", "Networking", "TextManager", "Vector2",
    "Color", "SpriteEffects", "DeliveryMethod", "LimbType", "Submarine", "Physics",
}

-- ProstheticsPlus is the mod's one global table (STANDARDS.md: one global named after the mod).
-- ArmWheel is the second, a recorded exception: armwheel.lua is shared unchanged between several arm
-- mods, and one global that every copy can see is how the newest copy finds and replaces the others.
files["ProstheticsPlus/Lua"] = {
    globals = { "ProstheticsPlus", "ArmWheel" },
    read_globals = luacs_globals,
}

-- The test suites define stubs for the same globals, and swap print to capture log lines; the runner
-- removes what each suite leaves behind.
local test_globals = { "ProstheticsPlus", "ArmWheel", "print" }
for _, name in ipairs(luacs_globals) do test_globals[#test_globals + 1] = name end
files["tests/run_tests.lua"] = { globals = test_globals }
files["tests/lua"] = { globals = test_globals }
