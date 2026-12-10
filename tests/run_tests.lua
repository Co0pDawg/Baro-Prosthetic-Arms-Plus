-- Runs every Lua test suite of Prosthetics Plus on a plain Lua interpreter, from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Each suite in tests/lua/ builds its own stub game globals, loads the real Lua/Autorun/init.lua and
-- returns (passed, failed). Between suites the runner removes every global a suite or the mod left
-- behind (ProstheticsPlus, ArmWheel, the stubs) and restores print, so no suite sees another's world.
--   utility_arm  the upgrade step (Lua/core.lua) and auto hand (Lua/autohand.lua)
--   medic_arm    saw surgery (Lua/saw.lua) and the tool wheel (Lua/armwheel.lua)
--   arm_light    the arm light (Lua/armlight.lua): the switch, the beams, the battery, multiplayer
--   security_arm the Security Arm's weapon mount (Lua/mount.lua) and how the other modules treat it
--   descendant_arms the DLC weapon arms (Items/descendantarms.xml): the upgrade step gives a saved one-tool arm
--                its flashlight
--   quality      arm quality (Lua/quality.lua): the hand-down, the Diver's Arm gun slot and its guards
--   battery      the arm battery (Lua/battery.lua): the moves, the reads and the use cost by quality
--   arm_depth    the arm in front (Lua/armdepth.lua): the depth swap by facing and the held items
--   flare        the flare launcher (Lua/flare.lua): the charge, the shot, the stacks, the interrupts
--   chest        the harness cap (Lua/chest.lua): the implant and a worn harness at 95%, either alone as the game
--                has it
--   bundle       the start-up file: what each game mode registers, and armwheel.lua unchanged

local script_dir = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local mod_dir = script_dir .. "/../ProstheticsPlus"
local SUITES = { "utility_arm", "medic_arm", "arm_light", "security_arm", "descendant_arms", "quality", "battery",
    "arm_depth", "flare", "chest", "bundle" }

local real_print = print
local original_globals = {}
for name in pairs(_G) do original_globals[name] = true end

local function clean_globals()
    for name in pairs(_G) do
        if not original_globals[name] then _G[name] = nil end
    end
    print = real_print
end

local total_passed, total_failed = 0, 0
for _, name in ipairs(SUITES) do
    local chunk = assert(loadfile(script_dir .. "/lua/" .. name .. ".lua"))
    local ok, passed, failed = pcall(chunk, mod_dir)
    clean_globals()
    if not ok then
        real_print("ERROR [" .. name .. "] " .. tostring(passed))
        passed, failed = 0, 1
    end
    real_print(string.format("%s: %d passed, %d failed", name, passed, failed))
    total_passed, total_failed = total_passed + passed, total_failed + failed
end

real_print(string.format("%d passed, %d failed", total_passed, total_failed))
if total_failed > 0 then os.exit(1) end
