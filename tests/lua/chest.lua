-- Unit tests for the harness cap (Lua/chest.lua): one suite of tests/run_tests.lua, run on a plain Lua
-- interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua and Lua/chest.lua (init.lua's wiring is tests/lua/bundle.lua's) against stub game
-- globals, with the shapes LuaCs/MoonSharp give them:
--   * An item has ID, Removed and a Prefab with Identifier and ConfigElement. The implant's ConfigElement is
--     built from its StatValue elements in the real Items/chest.xml; the harness's from HARNESS_FLOW, the
--     installed game's value (a test pins it to the game's file when the game is installed). GetChildElements
--     hands back a table for the implant and an iterator function for the harness (two of the shapes
--     UAP.child_elements takes; tests/lua/quality.lua runs it on each, MoonSharp's enumerable wrapper included).
--   * A character has ID, Removed, an Inventory with GetItemInLimbSlot (by InvSlotType number; world.read_fails
--     raises) and ChangeStat (adds to its own stat sum, as Character.cs:6638-6648 does; world.ops logs each
--     call). ResetTalents clears that sum and fires the After-patches (Character.cs:6278-6284).
--   * flow(character) is what Character.GetStatValue gives (Character.cs:6564-6595): the stat sum (talents and
--     ChangeStat), plus each item in a slot that is not Any or a hand (OnWearablesChanged's rule,
--     Character.cs:6597-6635), by its prefab's XML value, before the game's clamp (Ragdoll.cs:1815).
--   * The game's moves: wear, stash (into an Any slot), drop and give each fire Character.OnWearablesChanged's
--     After-patches for the character whose items changed, after the change (Wearable.cs:603, 701, 760;
--     Pickable.Drop removes the item first, Pickable.cs:333); world.silent skips them (a save's items put on
--     before Lua is loaded).

local mod_dir = assert((...), "run through tests/run_tests.lua")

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

local function near(name, got, want)
    check(name, type(got) == "number" and math.abs(got - want) < 1e-9, "got " .. tostring(got) .. ", want " .. tostring(want))
end

-- The installed game's safetyharness (Content/Items/Jobgear/Mechanic/mechanic_talent_items.xml): StatValue
-- FlowResistance 0.9, slots "Any,OuterClothes".
local HARNESS_FLOW = 0.9
local GAME_HARNESS_FILE = (os.getenv("BAROTRAUMA_DIR") or "D:/Steam Library/steamapps/common/Barotrauma")
    .. "/Content/Items/Jobgear/Mechanic/mechanic_talent_items.xml"
local FLOW_STAT = 327 -- any number: StatTypes.FlowResistance as CreateEnumTable hands it over

-- The XML ---------------------------------------------------------------------------------------------------

local function read_file(path)
    local file = io.open(path, "r")
    if file == nil then return nil end
    local text = file:read("*a")
    file:close()
    return text
end

-- The <Item identifier="id"> block of an item file's text.
local function item_block(text, id)
    local start = text:find('<Item%s[^>]-identifier="' .. id .. '"')
    assert(start ~= nil, "no item " .. id)
    local stop = text:find("</Item>", start, true)
    return text:sub(start, stop)
end

-- The (stattype, value) pairs of the StatValue elements in an item block, as written.
local function stat_values(block)
    local out = {}
    for attrs in block:gmatch("<[Ss]tat[Vv]alue%s([^>]*)>") do
        local stat = attrs:match('stattype="([^"]*)"')
        local value = attrs:match('value="([^"]*)"')
        out[#out + 1] = { stat = stat, value = tonumber(value) }
    end
    return out
end

local CHEST_XML = assert(read_file(mod_dir .. "/Items/chest.xml"), "Items/chest.xml")
local IMPLANT_STATS = stat_values(item_block(CHEST_XML, "chestimplant_safetyharness"))

-- A ContentXElement for a list of (stattype, value) pairs: a <Wearable> with those <StatValue> children.
local function config_element(stats, as_iterator)
    local children = {}
    for _, pair in ipairs(stats) do
        children[#children + 1] = {
            GetAttributeString = function(name, default)
                if name == "stattype" then return pair.stat end
                return default
            end,
            GetAttributeFloat = function(name, default)
                if name == "value" then return pair.value end
                return default
            end,
        }
    end
    local wearable = {
        GetChildElements = function(name)
            local list = string.lower(name) == "statvalue" and children or {}
            if not as_iterator then return list end
            local i = 0
            return function()
                i = i + 1
                return list[i]
            end
        end,
    }
    return {
        GetChildElement = function(name)
            if string.lower(name) == "wearable" then return wearable end
            return nil
        end,
    }
end

-- Stub world ----------------------------------------------------------------------------------------

local SLOT = { Any = 1, RightHand = 2, LeftHand = 4, OuterClothes = 32, HealthInterface = 512 }
local NOT_WORN = { Any = true, RightHand = true, LeftHand = true }

local world
local next_id

local PREFABS = {}

local function new_item(id)
    next_id = next_id + 1
    local item = { ID = next_id, Removed = false, Prefab = PREFABS[id] }
    assert(item.Prefab ~= nil, "no prefab " .. id)
    return item
end

local function patches(method)
    local out = {}
    for _, entry in ipairs(world.patch_list) do
        if entry.method == method and entry.kind == "After" then out[#out + 1] = entry.fn end
    end
    return out
end

-- Runs a void method's After-patches on `character`; each must return nothing.
local function fire_patches(method, character, ptable)
    for _, fn in ipairs(patches(method)) do
        local n = select("#", fn(character, ptable or {}))
        eq(method .. " After-patch returns nothing", n, 0)
    end
end

local function recount(character)
    if world.silent then return end
    fire_patches("Barotrauma.Character.OnWearablesChanged", character)
end

local function new_character(name)
    next_id = next_id + 1
    local character = { ID = next_id, Removed = false, name = name, stats = {}, slots = {}, any = {} }
    character.Inventory = {
        GetItemInLimbSlot = function(slot)
            world.reads = world.reads + 1
            if world.read_fails then error("inventory unreadable", 0) end
            for name_, value in pairs(SLOT) do
                if value == slot then return character.slots[name_] end
            end
            error("no slot " .. tostring(slot))
        end,
    }
    character.ChangeStat = function(stat, value)
        assert(stat == FLOW_STAT, "ChangeStat on another stat: " .. tostring(stat))
        world.ops[#world.ops + 1] = name .. " " .. string.format("%+.2f", value)
        character.stats[stat] = (character.stats[stat] or 0) + value
    end
    character.ResetTalents = function()
        character.stats = {}
        fire_patches("Barotrauma.Character.ResetTalents", character, { talentPointReduction = 0 })
    end
    return character
end

-- The FlowResistance Character.GetStatValue gives `character`, before the clamp.
local function flow(character)
    local sum = character.stats[FLOW_STAT] or 0
    for slot, item in pairs(character.slots) do
        if not NOT_WORN[slot] and item ~= nil then
            for _, pair in ipairs(item.Prefab.stats) do
                if pair.stat == "FlowResistance" then sum = sum + pair.value end
            end
        end
    end
    return sum
end

-- Takes `item` off whoever has it, worn or in an Any slot; their recount.
local function take(item)
    for _, character in ipairs(world.characters) do
        for slot, held in pairs(character.slots) do
            if held == item then
                character.slots[slot] = nil
                recount(character)
                return
            end
        end
        for i, held in ipairs(character.any) do
            if held == item then
                table.remove(character.any, i)
                return
            end
        end
    end
end

local function wear(character, item, slot)
    take(item)
    assert(character.slots[slot] == nil, slot .. " taken")
    character.slots[slot] = item
    recount(character)
end

local function stash(character, item)
    take(item)
    character.any[#character.any + 1] = item
end

local function think() for _, fn in pairs(world.hooks.think or {}) do fn(0.05) end end
local function fire(event) for _, fn in pairs(world.hooks[event] or {}) do fn() end end

local function logged(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

local function install_stubs()
    next_id = 100
    world = {
        hooks = {}, patch_list = {}, logs = {}, ops = {}, characters = {}, reads = 0, round_started = true,
    }
    PREFABS.chestimplant_safetyharness = {
        Identifier = "chestimplant_safetyharness", stats = IMPLANT_STATS, ConfigElement = config_element(IMPLANT_STATS),
    }
    local harness_stats = { { stat = "FlowResistance", value = HARNESS_FLOW } }
    PREFABS.safetyharness = {
        Identifier = "safetyharness", stats = harness_stats, ConfigElement = config_element(harness_stats, true),
    }
    PREFABS.divingsuit = { Identifier = "divingsuit", stats = {}, ConfigElement = config_element({}) }
    CLIENT, SERVER = true, false
    Game = setmetatable({ Paused = false, IsMultiplayer = false }, {
        __index = function(_, key) if key == "RoundStarted" then return world.round_started end end,
    })
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(id, class, method, params, fn, kind)
            if type(params) == "function" and kind == nil then
                params, fn, kind = nil, params, fn -- by name only
            end
            assert(params == nil or type(params) == "table", "parameter types are a table")
            assert(type(fn) == "function" and kind ~= nil, "Hook.Patch(id, class, method[, params], fn, kind)")
            local key = class .. "." .. method
            if world.patch_fails == key then error("method '" .. method .. "' not found", 0) end
            world.patch_list[#world.patch_list + 1] = { id = id, method = key, kind = kind, fn = fn, params = params }
        end,
    }
    LuaUserData = {
        CreateEnumTable = function(name)
            assert(name == "Barotrauma.StatTypes", "enum " .. tostring(name))
            return { FlowResistance = FLOW_STAT, CPRBoost = 1 }
        end,
    }
    Character = setmetatable({}, {
        __index = function(_, key)
            if key == "CharacterList" then
                local out = {}
                for i, character in ipairs(world.characters) do out[i] = character end
                return out
            end
        end,
    })
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

local function load_chest()
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "chest.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    ProstheticsPlus.Chest.install()
    return ProstheticsPlus.Chest
end

local function add_character(name)
    local character = new_character(name)
    world.characters[#world.characters + 1] = character
    return character
end

-- A fresh world with the harness cap on and one character, "diver", holding an implant and a harness in Any slots.
local function setup()
    install_stubs()
    local C = load_chest()
    local diver = add_character("diver")
    local implant = new_item("chestimplant_safetyharness")
    local harness = new_item("safetyharness")
    stash(diver, implant)
    stash(diver, harness)
    return C, diver, implant, harness
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- The data --------------------------------------------------------------------------------------------------

test("the implant's XML is FlowResistance 0.60, and the cap is 0.95", function()
    eq("one StatValue", #IMPLANT_STATS, 1)
    eq("its stat", IMPLANT_STATS[1].stat, "FlowResistance")
    near("its value", IMPLANT_STATS[1].value, 0.60)
    local C = setup()
    near("STACK_CAP", C.STACK_CAP, 0.95)
    eq("on line", logged("[ProstheticsPlus] chest cap on"), 1)
end)

test("the harness's value is the installed game's (skipped without the game)", function()
    local text = read_file(GAME_HARNESS_FILE)
    if text == nil then return end
    local stats = stat_values(item_block(text, "safetyharness"))
    eq("one StatValue", #stats, 1)
    eq("its stat", stats[1].stat, "FlowResistance")
    near("HARNESS_FLOW", stats[1].value, HARNESS_FLOW)
    local slots = item_block(text, "safetyharness"):match('<Wearable slots="([^"]*)"')
    eq("its slots", slots, "Any,OuterClothes")
end)

test("the values are read from the prefabs, once per identifier", function()
    local C, diver, implant, harness = setup()
    near("implant", C.flow_of(implant), 0.60)
    near("harness", C.flow_of(harness), HARNESS_FLOW)
    PREFABS.safetyharness.ConfigElement = nil -- a second read would raise
    near("harness again", C.flow_of(new_item("safetyharness")), HARNESS_FLOW)
    near("diver untouched", flow(diver), 0)
end)

-- The rule ----------------------------------------------------------------------------------------------------

test("the implant alone reads 0.60 and changes nothing", function()
    local _, diver, implant = setup()
    wear(diver, implant, "HealthInterface")
    think()
    near("implant alone", flow(diver), 0.60)
    eq("no ChangeStat", #world.ops, 0)
end)

test("the harness alone reads the game's 0.9 and changes nothing", function()
    local _, diver, _, harness = setup()
    wear(diver, harness, "OuterClothes")
    think()
    near("harness alone", flow(diver), HARNESS_FLOW)
    eq("no ChangeStat", #world.ops, 0)
end)

test("both worn sum to 0.95, in either order", function()
    local _, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    think()
    wear(diver, harness, "OuterClothes")
    think()
    near("implant then harness", flow(diver), 0.95)
    eq("one change", table.concat(world.ops, ","), "diver -0.55")

    local _, other, implant2, harness2 = setup()
    wear(other, harness2, "OuterClothes")
    think()
    wear(other, implant2, "HealthInterface")
    think()
    near("harness then implant", flow(other), 0.95)
    think()
    eq("still one change", #world.ops, 1)
end)

test("taking the harness off restores 0.60 at the next think", function()
    local _, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    near("both", flow(diver), 0.95)
    stash(diver, harness)
    think()
    near("harness in the bag", flow(diver), 0.60)
    wear(diver, harness, "OuterClothes")
    think()
    near("worn again", flow(diver), 0.95)
    take(harness)
    think()
    near("harness dropped", flow(diver), 0.60)
    eq("changes", table.concat(world.ops, ","), "diver -0.55,diver +0.55,diver -0.55,diver +0.55")
end)

test("taking the implant off restores the harness's 0.9 and the implant's own 0.60 elsewhere", function()
    local _, diver, implant, harness = setup()
    local medic = add_character("medic")
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    stash(diver, implant)
    think()
    near("harness alone", flow(diver), HARNESS_FLOW)
    wear(medic, implant, "HealthInterface")
    think()
    near("the implant on another character", flow(medic), 0.60)
    near("the first keeps the harness's", flow(diver), HARNESS_FLOW)
    eq("medic never changed", table.concat(world.ops, ","):find("medic", 1, true), nil)
end)

test("the implant handed to a character with a harness caps there and not here", function()
    local _, diver, implant, harness = setup()
    local medic = add_character("medic")
    local harness2 = new_item("safetyharness")
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    wear(medic, harness2, "OuterClothes")
    think()
    wear(medic, implant, "HealthInterface")
    think()
    near("diver: harness alone", flow(diver), HARNESS_FLOW)
    near("medic: both", flow(medic), 0.95)
end)

test("a harness in the inventory but not worn does not count", function()
    local _, diver, implant = setup()
    wear(diver, implant, "HealthInterface")
    think()
    near("implant with a harness in the bag", flow(diver), 0.60)
    eq("no ChangeStat", #world.ops, 0)
end)

test("another item in the outer clothes slot does not count", function()
    local _, diver, implant = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, new_item("divingsuit"), "OuterClothes")
    think()
    near("implant with a suit", flow(diver), 0.60)
    eq("no ChangeStat", #world.ops, 0)
end)

test("two characters: one wearing both, one only the implant", function()
    local _, diver, implant, harness = setup()
    local medic = add_character("medic")
    local implant2 = new_item("chestimplant_safetyharness")
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    wear(medic, implant2, "HealthInterface")
    think()
    near("both", flow(diver), 0.95)
    near("implant only", flow(medic), 0.60)
    eq("only the wearer of both changed", table.concat(world.ops, ","), "diver -0.55")
end)

test("other sources still add: a talent's FlowResistance on top of the pair and of the implant", function()
    local _, diver, implant, harness = setup()
    diver.stats[FLOW_STAT] = 0.1
    wear(diver, implant, "HealthInterface")
    think()
    near("implant and talent", flow(diver), 0.70)
    wear(diver, harness, "OuterClothes")
    think()
    near("pair and talent (the game clamps it to 1)", flow(diver), 1.05)
    stash(diver, harness)
    think()
    near("back", flow(diver), 0.70)
end)

test("a character without the implant is never touched", function()
    local _, diver, _, harness = setup()
    local nobody = add_character("nobody")
    wear(diver, harness, "OuterClothes")
    ProstheticsPlus.Chest.mark_all()
    think()
    eq("no ChangeStat", #world.ops, 0)
    near("nobody", flow(nobody), 0)
end)

-- When ------------------------------------------------------------------------------------------------------

test("both already worn at round start (a loaded save)", function()
    install_stubs()
    world.round_started = false
    local C = load_chest()
    local diver = add_character("diver")
    world.silent = true
    wear(diver, new_item("chestimplant_safetyharness"), "HealthInterface")
    wear(diver, new_item("safetyharness"), "OuterClothes")
    world.silent = false
    think()
    near("nothing before the round", flow(diver), 1.5)
    world.round_started = true
    fire("roundStart")
    think()
    near("capped from round start", flow(diver), 0.95)
    eq("on", C.enabled, true)
end)

test("both put on while the round loads are capped once it runs", function()
    install_stubs()
    world.round_started = false
    load_chest()
    local diver = add_character("diver")
    wear(diver, new_item("chestimplant_safetyharness"), "HealthInterface")
    wear(diver, new_item("safetyharness"), "OuterClothes")
    think()
    near("not before the round runs", flow(diver), 1.5)
    world.round_started = true
    think()
    near("at the first think of the round", flow(diver), 0.95)
end)

test("a Lua reload mid-round: the stop gives back, the new install caps once", function()
    local _, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    near("both", flow(diver), 0.95)
    fire("stop")
    near("stop gives back", flow(diver), 1.5)
    world.hooks, world.patch_list = {}, {}
    load_chest()
    think()
    near("capped once after the reload", flow(diver), 0.95)
end)

test("a think with nothing marked reads nothing", function()
    local _, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    local reads = world.reads
    think()
    think()
    eq("no inventory read", world.reads, reads)
end)

test("a talent respec clears the amount; the character is capped again", function()
    local _, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    diver.ResetTalents()
    near("cleared by the game", flow(diver), 1.5)
    think()
    near("capped again", flow(diver), 0.95)
    stash(diver, harness)
    think()
    near("implant alone after", flow(diver), 0.60)
end)

test("round end gives every amount back", function()
    local _, diver, implant, harness = setup()
    local medic = add_character("medic")
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    wear(medic, new_item("chestimplant_safetyharness"), "HealthInterface")
    wear(medic, new_item("safetyharness"), "OuterClothes")
    think()
    near("diver", flow(diver), 0.95)
    near("medic", flow(medic), 0.95)
    fire("roundEnd")
    near("diver: the items' own values", flow(diver), 1.5)
    near("medic: the items' own values", flow(medic), 1.5)
    stash(diver, harness)
    wear(diver, harness, "OuterClothes")
    think()
    near("nothing after round end", flow(diver), 1.5)
end)

test("a removed character is forgotten without a call", function()
    local C, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    diver.Removed = true
    recount(diver)
    think()
    eq("forgotten", next(C.applied), nil)
    eq("one change only", #world.ops, 1)
    fire("roundEnd")
    eq("nothing given back to a removed character", #world.ops, 1)
end)

-- A body that despawns with its items worn gets no recount (Wearable.Unequip on removal does not call
-- OnWearablesChanged), and the game hands its ID to a later spawn.
local function despawn_then_reuse()
    local C, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    diver.Removed = true
    local newcomer = add_character("newcomer")
    newcomer.ID = diver.ID
    return C, newcomer
end

test("a newcomer with a removed wearer's ID and no implant is untouched", function()
    local C, newcomer = despawn_then_reuse()
    local ops = #world.ops
    recount(newcomer)
    think()
    near("no flow resistance", flow(newcomer), 0)
    eq("no change made", #world.ops, ops)
    eq("old entry dropped", next(C.applied), nil)
end)

test("a newcomer with a removed wearer's ID wearing both is capped", function()
    local _, newcomer = despawn_then_reuse()
    wear(newcomer, new_item("chestimplant_safetyharness"), "HealthInterface")
    wear(newcomer, new_item("safetyharness"), "OuterClothes")
    think()
    near("capped", flow(newcomer), 0.95)
end)

-- Failures ----------------------------------------------------------------------------------------------------

test("a failure restores the implant's 0.60, logs once and turns the cap off", function()
    local C, diver, implant, harness = setup()
    wear(diver, implant, "HealthInterface")
    wear(diver, harness, "OuterClothes")
    think()
    near("both", flow(diver), 0.95)
    world.read_fails = true
    recount(diver)
    think()
    near("the items' own values again: the implant's 0.60 and the harness's 0.9", flow(diver), 1.5)
    eq("off", C.enabled, false)
    eq("one off line", logged("[ProstheticsPlus] chest cap off: inventory unreadable"), 1)
    world.read_fails = false
    stash(diver, harness)
    wear(diver, harness, "OuterClothes")
    think()
    diver.ResetTalents()
    fire("roundEnd")
    think()
    eq("still one off line", logged("chest cap off"), 1)
    near("nothing more", flow(diver), 1.5)
end)

test("a failed patch at install turns the cap off with one line", function()
    install_stubs()
    world.patch_fails = "Barotrauma.Character.ResetTalents"
    local C = load_chest()
    eq("off", C.enabled, false)
    eq("one off line", logged("[ProstheticsPlus] chest cap off: method 'ResetTalents' not found"), 1)
    eq("no on line", logged("chest cap on"), 0)
end)

test("a missing StatTypes member turns the cap off", function()
    install_stubs()
    LuaUserData.CreateEnumTable = function() return {} end
    local C = load_chest()
    eq("off", C.enabled, false)
    eq("off line", logged("chest cap off: "), 1)
    eq("nothing patched", #world.patch_list, 0)
end)

test("the patches and hooks: names, classes, kinds and parameter types", function()
    setup()
    local got = {}
    for _, entry in ipairs(world.patch_list) do
        got[#got + 1] = entry.id .. " " .. entry.method .. " " .. entry.kind .. " "
            .. (entry.params and table.concat(entry.params, ",") or "-")
    end
    table.sort(got)
    eq("patches", table.concat(got, "|"), "ProstheticsPlus.chestResetTalents Barotrauma.Character.ResetTalents After "
        .. "System.Int32|ProstheticsPlus.chestWearables Barotrauma.Character.OnWearablesChanged After -")
    for event, name in pairs({ think = "ProstheticsPlus.chestThink", roundStart = "ProstheticsPlus.chestRoundStart",
        roundEnd = "ProstheticsPlus.chestRoundEnd", stop = "ProstheticsPlus.chestStop" }) do
        check(event .. " hook", world.hooks[event] ~= nil and world.hooks[event][name] ~= nil)
    end
    eq("one global table", type(ProstheticsPlus.Chest), "table")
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
