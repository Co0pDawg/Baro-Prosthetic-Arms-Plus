-- Tests for the bundle's start-up file (Lua/Autorun/init.lua): one suite of tests/run_tests.lua.
-- It loads the real init.lua, with all five features, in each game mode against stubs that let every
-- feature register, and checks which hooks and patches each mode gets (the matrix in init.lua's
-- header). A hosted game is two of these: its own game is a multiplayer client, its server process a
-- dedicated server. The stubs only record:
--   * Hook.Add(event, name, fn) keeps one function per name and event, as LuaCs does (world.add_fails
--     names one hook whose Add raises); Hook.Patch records the identifier.
--   * LuaUserData has the members the installs call (RegisterType, MakeFieldAccessible,
--     MakeMethodAccessible, CreateEnumTable, CreateStatic); nothing is checked about them here.
--   * Game.RoundStarted is false, so the upgrade step's load-time scan does not run.
--   * Networking.Receive(name, fn) records the message name (the arm light's switch and answer).

local mod_dir = assert((...), "run through tests/run_tests.lua")
local init_path = mod_dir .. "/Lua/Autorun/init.lua"

local real_print = print
local passed, failed = 0, 0
local current = "?"

local function check(name, condition, detail)
    if condition then
        passed = passed + 1
    else
        failed = failed + 1
        real_print("FAIL [" .. current .. "] " .. name .. (detail and (": " .. detail) or ""))
    end
end

local function eq(name, got, want)
    check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
end

local world

local function reset_world(mode)
    world = { hooks = {}, patches = {}, logs = {}, receives = {} }
    ArmWheel = nil
    ProstheticArmsPlus = nil
    CLIENT = mode.client
    SERVER = mode.server
    Game = { IsMultiplayer = mode.multiplayer, RoundStarted = false, Paused = false }
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            if world.add_fails == name then error("hook " .. name .. " refused") end
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(identifier) world.patches[identifier] = true end,
    }
    Networking = { Receive = function(name) world.receives[name] = true end }
    LuaUserData = {
        RegisterType = function(name) return { descriptor = name } end,
        MakeFieldAccessible = function() end,
        MakeMethodAccessible = function() end,
        CreateEnumTable = function() return {} end,
        CreateStatic = function()
            return setmetatable({ IsDialogOpen = false }, { __call = function() return {} end })
        end,
    }
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

local function load_mod()
    local chunk = assert(loadfile(init_path))
    chunk(mod_dir)
end

local function names(map)
    local out = {}
    for name in pairs(map or {}) do out[#out + 1] = name end
    table.sort(out)
    return table.concat(out, ",")
end

local function logged(fragment)
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then return true end
    end
    return false
end

-- The game modes, as LuaCs sets CLIENT, SERVER and Game.IsMultiplayer in them.
local MODES = {
    { name = "single player", client = true, server = false, multiplayer = false },
    { name = "joined client (and a host's own game)", client = true, server = false, multiplayer = true },
    { name = "dedicated server (and a host's server process)", client = false, server = true, multiplayer = true },
}

-- What each mode registers (init.lua's matrix), by event and identifier.
local WANT = {
    ["single player"] = {
        think = "ArmWheel.think,ProstheticArmsPlus.armLightThink,ProstheticArmsPlus.autoHandThink,"
            .. "ProstheticArmsPlus.sawThink,ProstheticArmsPlus.think",
        ["item.created"] = "ProstheticArmsPlus.itemCreated",
        roundStart = "ProstheticArmsPlus.armLightRoundStart,ProstheticArmsPlus.roundStart",
        roundEnd = "ProstheticArmsPlus.armLightRoundEnd,ProstheticArmsPlus.autoHandRoundEnd,ProstheticArmsPlus.roundEnd",
        patches = "ArmWheel.guiDraw,ArmWheel.updateLocalControls,ProstheticArmsPlus.freeHands,"
            .. "ProstheticArmsPlus.picked",
        receives = "",
        wheel_active = true,
        light_provider = true,
    },
    ["joined client (and a host's own game)"] = {
        think = "ArmWheel.think,ProstheticArmsPlus.armLightThink,ProstheticArmsPlus.sawThink",
        ["item.created"] = "",
        roundStart = "ProstheticArmsPlus.armLightRoundStart",
        roundEnd = "ProstheticArmsPlus.armLightRoundEnd",
        patches = "ArmWheel.guiDraw,ArmWheel.updateLocalControls,ProstheticArmsPlus.freeHands",
        receives = "ProstheticArmsPlus.armLight.state",
        wheel_active = true,
        light_provider = true,
    },
    ["dedicated server (and a host's server process)"] = {
        think = "ProstheticArmsPlus.armLightThink,ProstheticArmsPlus.autoHandThink,ProstheticArmsPlus.think",
        ["item.created"] = "ProstheticArmsPlus.itemCreated",
        roundStart = "ProstheticArmsPlus.armLightRoundStart,ProstheticArmsPlus.roundStart",
        roundEnd = "ProstheticArmsPlus.armLightRoundEnd,ProstheticArmsPlus.autoHandRoundEnd,ProstheticArmsPlus.roundEnd",
        patches = "ProstheticArmsPlus.freeHands,ProstheticArmsPlus.picked",
        receives = "ProstheticArmsPlus.armLight.set",
        wheel_active = nil,
        light_provider = nil,
    },
}

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

for _, mode in ipairs(MODES) do
    test("matrix: " .. mode.name, function()
        reset_world(mode)
        load_mod()
        local want = WANT[mode.name]
        for _, event in ipairs({ "think", "item.created", "roundStart", "roundEnd" }) do
            eq(event .. " hooks", names(world.hooks[event]), want[event])
        end
        eq("patches", names(world.patches), want.patches)
        eq("net messages received", names(world.receives), want.receives)
        eq("wheel", ArmWheel and ArmWheel.active, want.wheel_active)
        eq("the arm light's provider", ArmWheel and ArmWheel.light_providers.ProstheticArmsPlus ~= nil, want.light_provider)
        eq("the arm light is on", ProstheticArmsPlus.ArmLight.enabled, true)
        check("no arm light off line", not logged("arm light off"))
        eq("one global table", type(ProstheticArmsPlus), "table")
        eq("one version", ProstheticArmsPlus.VERSION, "1.0.0")
        check("saw line", logged(mode.client and "[ProstheticArmsPlus] arm saw surgery on (v1.0.0)"
            or "[ProstheticArmsPlus] arm saw surgery is client-side"))
        check("auto hand line", logged("[ProstheticArmsPlus] auto hand on"))
        check("loaded line", logged(mode.client and mode.multiplayer
            and "[ProstheticArmsPlus] loaded (v1.0.0, multiplayer client)" or "[ProstheticArmsPlus] loaded (v1.0.0)"))
    end)
end

test("the upgrade step's think failing to register leaves the saw, the wheel and the arm light installed", function()
    reset_world(MODES[1])
    world.add_fails = "ProstheticArmsPlus.think"
    local ok, err = pcall(load_mod)
    check("the unwrapped Hook.Add raised", not ok and tostring(err):find("ProstheticArmsPlus.think refused", 1, true) ~= nil,
        tostring(err))
    local think = world.hooks.think or {}
    check("saw surgery installed", think["ProstheticArmsPlus.sawThink"] ~= nil)
    check("saw line", logged("[ProstheticArmsPlus] arm saw surgery on (v1.0.0)"))
    check("the wheel installed", think["ArmWheel.think"] ~= nil and ArmWheel ~= nil and ArmWheel.active == true)
    check("the arm light installed", think["ProstheticArmsPlus.armLightThink"] ~= nil
        and ProstheticArmsPlus.ArmLight.enabled == true and ArmWheel.light_providers.ProstheticArmsPlus ~= nil)
    check("no arm light off line", not logged("arm light off"))
end)

test("a Lua reload registers nothing twice", function()
    reset_world(MODES[1])
    load_mod()
    local before = names(world.hooks.think) .. "|" .. names(world.patches)
    load_mod()
    eq("same hooks and patches", names(world.hooks.think) .. "|" .. names(world.patches), before)
end)

test("no old global or log prefix is left", function()
    reset_world(MODES[1])
    load_mod()
    eq("no UtilityArmPlus", rawget(_G, "UtilityArmPlus"), nil)
    eq("no MedicArm", rawget(_G, "MedicArm"), nil)
    for _, line in ipairs(world.logs) do
        check("prefix of: " .. line, line:find("[ProstheticArmsPlus] ", 1, true) == 1
            or line:find("[ArmWheel] ", 1, true) == 1)
    end
end)

for _, t in ipairs(tests) do
    current = t.name
    local ok, err = pcall(t.fn)
    print = real_print
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. current .. "] " .. tostring(err))
    end
end

return passed, failed
