-- Unit tests for the flare launcher (Lua/flare.lua): one suite of tests/run_tests.lua, run on a plain Lua
-- interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua, Lua/autohand.lua and Lua/flare.lua (init.lua's wiring is tests/lua/bundle.lua's)
-- against stub game globals, with the shapes LuaCs/MoonSharp give them:
--   * An item has ID, Prefab.Identifier, Removed, Container, ParentInventory, SimPosition, Components (its
--     LightComponents: Name, IsOn), body (Mass, LinearVelocity, FarseerBody.IsBullet, ApplyLinearImpulse, which
--     records the impulse), WaterDragCoefficient and ResetWaterDragCoefficient. The launcher has OwnInventory:
--     two slots, each a stack, GetItemAt(i) giving the stack's first item (Inventory.GetItemAt).
--   * Item.Drop(dropper, createNetworkEvent, setTransform, ignoreStuckInHand) takes the item out of its stack and
--     records the call; SetTransform(simPosition, rotation) records the place. Item.Remove and Entity.Spawner
--     record any use: the launcher never spawns or deletes an item.
--   * A character has ID, Name, IsDead, Removed, AllowInput, WorldPosition, CursorWorldPosition, SimPosition,
--     AnimController.AimSourceSimPos, SelectedItem, SelectedSecondaryItem, IsKeyDown (world keys by InputType)
--     and an Inventory with GetItemInLimbSlot by InvSlotType number; a crate's inventory has none (reading it
--     raises). An item's Prefab may carry DisableItemUsageWhenSelected; a gun has a RangedWeapon component.
--   * Submarine.PickBody(from, to, ignored, category) records each cast and returns world.pick(category) (nil:
--     nothing in the way); Physics holds the category names.
--   * Vector2(x, y) is a table with X and Y; think is F.update(delta), one frame at a time.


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
    check(name, type(got) == "number" and math.abs(got - want) < 1e-6, "got " .. tostring(got) .. ", want " .. want)
end

-- Stub world ----------------------------------------------------------------------------------------

local SLOT = { RightHand = 2, LeftHand = 4, RightHandProsthetic = 1024, LeftHandProsthetic = 2048 }
local SLOT_NAME = {}
for name, value in pairs(SLOT) do SLOT_NAME[value] = name end

local world
local next_id

local function new_item(id, opts)
    opts = opts or {}
    next_id = next_id + 1
    local item = {
        ID = next_id, Removed = false, Prefab = { Identifier = id }, Name = opts.name or id,
        SimPosition = { X = 0, Y = 0 }, WaterDragCoefficient = 5.0, lights = {},
    }
    for i = 1, opts.lights or 0 do item.lights[i] = { Name = "LightComponent", IsOn = false } end
    if opts.mass then
        item.body = {
            Mass = opts.mass, LinearVelocity = { X = 0, Y = 0 }, FarseerBody = { IsBullet = false }, impulses = {},
        }
        item.body.ApplyLinearImpulse = function(impulse)
            if world.impulse_fails then error("impulse refused") end
            item.body.impulses[#item.body.impulses + 1] = impulse
            item.body.LinearVelocity = { X = impulse.X / item.body.Mass, Y = impulse.Y / item.body.Mass }
        end
    end
    item.ResetWaterDragCoefficient = function() item.WaterDragCoefficient = 5.0 end
    item.Remove = function() world.removed = world.removed + 1 end
    item.SetTransform = function(position, rotation)
        item.SimPosition = position
        item.rotation = rotation
    end
    setmetatable(item, { __index = function(_, key)
        if key == "Components" then
            local out = {}
            for i, light in ipairs(item.lights) do out[i] = light end
            out[#out + 1] = { Name = "Holdable" }
            if opts.ranged then out[#out + 1] = { Name = "RangedWeapon" } end
            return out
        end
        return nil
    end })
    world.items[#world.items + 1] = item
    return item
end

-- A launcher: two stack slots, each a Lua list of items (the stack's first item is what GetItemAt gives).
local function new_launcher()
    local launcher = new_item("diverarm_flarelauncher", { mass = 2, lights = 1 })
    local stacks = { {}, {} }
    launcher.stacks = stacks
    launcher.SimPosition = { X = 3, Y = 2 }
    launcher.OwnInventory = {
        Capacity = 2,
        GetItemAt = function(i)
            if world.read_fails then error("inventory read refused") end
            return stacks[i + 1][1]
        end,
    }
    return launcher
end

-- `count` items of `id` (mass `mass`) loaded into the launcher's slot `slot` (1 or 2).
local function load(launcher, slot, id, count, mass)
    local out = {}
    for _ = 1, count do
        local flare = new_item(id, { mass = mass or 0.5, lights = 1 })
        flare.Container = launcher
        flare.ParentInventory = launcher.OwnInventory
        flare.Drop = function(dropper, network, set_transform, ignore_stuck)
            world.drops[#world.drops + 1] = { item = flare, dropper = dropper, network = network,
                set_transform = set_transform, ignore_stuck = ignore_stuck }
            local stack = launcher.stacks[slot]
            for i, it in ipairs(stack) do
                if it == flare then table.remove(stack, i) break end
            end
            flare.Container, flare.ParentInventory = nil, nil
            flare.SimPosition = launcher.SimPosition
        end
        table.insert(launcher.stacks[slot], flare)
        out[#out + 1] = flare
    end
    return out
end

local function new_character(name)
    next_id = next_id + 1
    local limbs = {}
    local character = {
        ID = next_id, Name = name or "Diver", IsDead = false, Removed = false, AllowInput = true,
        WorldPosition = { X = 100, Y = 100 }, CursorWorldPosition = { X = 300, Y = 100 }, keys = {},
        SimPosition = { X = 1, Y = 1 }, AnimController = { AimSourceSimPos = { X = 1, Y = 1.5 } },
    }
    local inventory = { limbs = limbs, Owner = character }
    inventory.GetItemInLimbSlot = function(slot) return limbs[SLOT_NAME[slot]] end
    character.Inventory = inventory
    character.IsKeyDown = function(input) return character.keys[input] == true end
    return character
end

local function wear(character, arm, side)
    character.Inventory.limbs[side .. "HandProsthetic"] = arm
    arm.ParentInventory = character.Inventory
end

local function take_out(item)
    local inventory = item.ParentInventory
    local limbs = inventory ~= nil and rawget(inventory, "limbs") or nil
    if limbs ~= nil then
        for name, held in pairs(limbs) do
            if held == item then limbs[name] = nil end
        end
    end
    item.ParentInventory, item.Container = nil, nil
end

local function to_hand(character, item, side)
    take_out(item)
    character.Inventory.limbs[(side or "Left") .. "Hand"] = item
    item.ParentInventory = character.Inventory
end

-- The launcher back in its arm (a mode swap or auto hand's stow).
local function into_arm(item, arm)
    take_out(item)
    item.Container = arm
    item.ParentInventory = { Owner = arm }
end

local function new_crate()
    local crate = new_item("metalcrate")
    crate.OwnInventory = setmetatable({ Owner = crate }, { __index = function(_, key)
        error("cannot access field " .. tostring(key) .. " of userdata<Barotrauma.ItemInventory>")
    end })
    return crate
end

local function install_stubs()
    next_id = 100
    world = { hooks = {}, items = {}, logs = {}, drops = {}, removed = 0, spawner_reads = 0, round_started = true }
    Game = setmetatable({ Paused = false, IsMultiplayer = false }, {
        __index = function(_, key) if key == "RoundStarted" then return world.round_started end end,
    })
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
    }
    Item = setmetatable({}, { __index = function(_, key)
        if key == "ItemList" then
            local out = {}
            for i, item in ipairs(world.items) do out[i] = item end
            return out
        end
    end })
    Entity = setmetatable({}, { __index = function()
        world.spawner_reads = world.spawner_reads + 1
        return nil
    end })
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    InputType = { Shoot = "Shoot", Aim = "Aim" }
    world.casts = {}
    Physics = { CollisionWall = "wall", CollisionLevel = "level", CollisionItemBlocking = "blocking",
        CollisionCharacter = "character" }
    Submarine = {
        PickBody = function(from, to, ignored, category)
            world.casts[#world.casts + 1] = { from = from, to = to, ignored = ignored, category = category }
            if world.pick ~= nil then return world.pick(category) end
            return nil
        end,
    }
    Vector2 = function(x, y) return { X = x, Y = y } end
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

local function load_flare(authoritative)
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "autohand.lua", "flare.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    ProstheticsPlus.Flare.install(authoritative ~= false)
    return ProstheticsPlus.Flare
end

local function logs_matching(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

local FRAME = 0.05

-- One think with these keys held.
local function frame(F, character, shoot, aim)
    character.keys.Shoot, character.keys.Aim = shoot == true, aim == true
    for _, fn in pairs(world.hooks.think or {}) do fn(FRAME) end
    if next(world.hooks.think or {}) == nil then F.update(FRAME) end
end

-- Aim, hold shoot for `frames` more frames after the press, then let go of shoot with aim held.
local function shot(F, character, frames)
    frame(F, character, true, true) -- the press: the charge starts at 0
    for _ = 1, frames or 0 do frame(F, character, true, true) end
    frame(F, character, false, true) -- the release fires
end

-- Lets any cooldown run out with no keys held.
local function wait(F, character, seconds)
    for _ = 1, math.ceil(seconds / FRAME) do frame(F, character, false, false) end
end

-- A Diver's Arm worn on the left, its flare launcher in the left hand, two stacks loaded.
local function diver_world(opts)
    opts = opts or {}
    install_stubs()
    local player = new_character()
    local arm = new_item("diverarmprosthetic")
    wear(player, arm, "Left")
    local launcher = new_launcher()
    to_hand(player, launcher, "Left")
    local first = load(launcher, 1, "flare", opts.first or 2, 0.5)
    local second = load(launcher, 2, opts.second_id or "glowstick", opts.second or 1, 0.25)
    local F = load_flare(opts.authoritative)
    return F, player, launcher, first, second, arm
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local T -- the tuning table, read after load

-- Install ----------------------------------------------------------------------------------------------

test("install where authoritative: four hooks and one on line; on a client nothing", function()
    local F, _, found = diver_world()
    for event, name in pairs({ think = "ProstheticsPlus.flareThink", ["item.created"] = "ProstheticsPlus.flareItemCreated",
        roundStart = "ProstheticsPlus.flareRoundStart", roundEnd = "ProstheticsPlus.flareRoundEnd" }) do
        local names = {}
        for hook in pairs(world.hooks[event] or {}) do names[#names + 1] = hook end
        eq(event .. " hook", table.concat(names, ","), name)
    end
    eq("one on line", logs_matching("[ProstheticsPlus] flare launcher on"), 1)
    eq("the launcher found at load", F.launchers[found.ID], found)

    local client = diver_world({ authoritative = false })
    eq("client: no hooks", next(world.hooks), nil)
    eq("client: no on line", logs_matching("flare launcher on"), 0)
    eq("client: no launcher looked for", next(client.launchers), nil)
end)

test("the tuning table: a tap lob, the 40 mm grenade's 20 at one second, a throw's swing between shots", function()
    local F = diver_world()
    T = F.TUNING
    check("the tap is a lob below a hand throw's 6", T.TAP_SPEED > 0 and T.TAP_SPEED < 6)
    eq("full speed", T.FULL_SPEED, 20.0)
    eq("charge time", T.CHARGE_TIME, 1.0)
    eq("cooldown", T.COOLDOWN, 0.5)
    near("speed at 0", F.speed(0), T.TAP_SPEED)
    near("speed at 0.5", F.speed(0.5), (T.TAP_SPEED + T.FULL_SPEED) / 2)
    near("speed at 1", F.speed(1.0), T.FULL_SPEED)
    near("speed at 3 is clamped", F.speed(3.0), T.FULL_SPEED)
end)

-- Firing ------------------------------------------------------------------------------------------------

test("a tap fires one real flare from the stack: dropped, at the muzzle, lit, a lob along the aim", function()
    local F, player, launcher, first = diver_world()
    T = F.TUNING
    shot(F, player, 0)
    eq("one drop", #world.drops, 1)
    local drop = world.drops[1]
    eq("the stack's first flare", drop.item, first[1])
    eq("dropped by the holder", drop.dropper, player)
    eq("with a network event", drop.network, true)
    eq("placed", drop.set_transform, true)
    eq("not past a stuck hand", drop.ignore_stuck, false)
    eq("one left in the first stack", #launcher.stacks[1], 1)
    eq("the second stack untouched", #launcher.stacks[2], 1)
    local flare = first[1]
    eq("lit", flare.lights[1].IsOn, true)
    near("at the muzzle: x", flare.SimPosition.X, 3 + T.MUZZLE)
    near("at the muzzle: y", flare.SimPosition.Y, 2)
    near("pointing along the aim", flare.rotation, 0)
    eq("one impulse", #flare.body.impulses, 1)
    near("impulse x = tap speed x mass", flare.body.impulses[1].X, T.TAP_SPEED * 0.5)
    near("impulse y", flare.body.impulses[1].Y, 0)
    eq("continuous collision in flight", flare.body.FarseerBody.IsBullet, true)
    eq("a projectile's water drag in flight", flare.WaterDragCoefficient, 0.1)
    eq("nothing spawned", world.spawner_reads, 0)
    eq("nothing removed", world.removed, 0)
    eq("the launcher itself unmoved", launcher.ParentInventory, player.Inventory)
end)

test("the hold sets the speed: tap, half a second, a full second, and longer clamps", function()
    for _, case in ipairs({ { frames = 0, held = 0 }, { frames = 10, held = 0.5 }, { frames = 20, held = 1.0 },
        { frames = 30, held = 1.5 } }) do
        local F, player, _, first = diver_world()
        T = F.TUNING
        shot(F, player, case.frames)
        local speed = T.TAP_SPEED + (T.FULL_SPEED - T.TAP_SPEED) * math.min(1, case.held / T.CHARGE_TIME)
        near(case.held .. " s: impulse = speed x mass", first[1].body.impulses[1].X, speed * 0.5)
    end
end)

test("the impulse scales with the item's mass: the same hold gives the same speed", function()
    local F, player, launcher, first = diver_world({ first = 1, second = 1 })
    T = F.TUNING
    shot(F, player, 20)
    wait(F, player, 1)
    local glowstick = launcher.stacks[2][1]
    shot(F, player, 20)
    near("flare (mass 0.5)", first[1].body.impulses[1].X, T.FULL_SPEED * 0.5)
    near("glowstick (mass 0.25)", glowstick.body.impulses[1].X, T.FULL_SPEED * 0.25)
    near("same speed", first[1].body.LinearVelocity.X, glowstick.body.LinearVelocity.X)
end)

test("the aim is the line from the holder to the cursor; the cursor on the holder fires straight up", function()
    local F, player, _, first = diver_world()
    T = F.TUNING
    player.CursorWorldPosition = { X = 100, Y = 400 } -- straight up from (100, 100)
    shot(F, player, 0)
    near("up: x", first[1].body.impulses[1].X, 0)
    near("up: y", first[1].body.impulses[1].Y, T.TAP_SPEED * 0.5)
    wait(F, player, 1)
    player.CursorWorldPosition = { X = 100, Y = 100 }
    shot(F, player, 0)
    near("on the holder: up", first[2].body.impulses[1].Y, T.TAP_SPEED * 0.5)
    near("on the holder: no x", first[2].body.impulses[1].X, 0)
end)

test("one item per shot, the first slot's stack first, then the second's; empty fires nothing", function()
    local F, player, launcher, first, second = diver_world({ first = 2, second = 1 })
    shot(F, player, 0)
    wait(F, player, 1)
    shot(F, player, 0)
    wait(F, player, 1)
    eq("two from the first stack", #launcher.stacks[1], 0)
    eq("the second still full", #launcher.stacks[2], 1)
    shot(F, player, 0)
    wait(F, player, 1)
    eq("then the second stack", #launcher.stacks[2], 0)
    eq("in order", table.concat({ tostring(world.drops[1].item == first[1]), tostring(world.drops[2].item == first[2]),
        tostring(world.drops[3].item == second[1]) }, ","), "true,true,true")
    shot(F, player, 0)
    eq("empty: nothing more", #world.drops, 3)
    eq("no error line", logs_matching("off"), 0)
    eq("nothing spawned or removed", world.spawner_reads + world.removed, 0)
end)

test("an EK electro flare and a chemlight are lit the same way, every light of the item", function()
    install_stubs()
    local player = new_character()
    wear(player, new_item("diverarmprosthetic"), "Right")
    local launcher = new_launcher()
    to_hand(player, launcher, "Right")
    local electro = load(launcher, 1, "ekutility_electroflare", 1, 0.4)[1]
    electro.lights[2] = { Name = "LightComponent", IsOn = false }
    local F = load_flare()
    shot(F, player, 0)
    eq("first light on", electro.lights[1].IsOn, true)
    eq("second light on", electro.lights[2].IsOn, true)
    eq("the right-side arm fires its own launcher", #world.drops, 1)
end)

test("shots are at least the cooldown apart", function()
    local F, player = diver_world({ first = 3 })
    T = F.TUNING
    shot(F, player, 0)
    shot(F, player, 0) -- pressed again within the cooldown: ignored
    eq("one shot", #world.drops, 1)
    wait(F, player, T.COOLDOWN)
    shot(F, player, 0)
    eq("after the cooldown, the next", #world.drops, 2)
end)

test("letting go of both keys in the same frame still fires", function()
    local F, player = diver_world()
    frame(F, player, true, true)
    frame(F, player, true, true)
    frame(F, player, false, false)
    eq("fired", #world.drops, 1)
end)

-- Where the shot starts ----------------------------------------------------------------------------------

test("a clear line from the shoulder to the muzzle: the flare starts at the muzzle; walls, level, blocking items cast",
    function()
    local F, player, _, first = diver_world()
    T = F.TUNING
    shot(F, player, 0)
    near("at the muzzle: x", first[1].SimPosition.X, 3 + T.MUZZLE)
    eq("three casts", #world.casts, 3)
    local categories = {}
    for i, cast in ipairs(world.casts) do
        categories[i] = cast.category
        eq("cast " .. i .. " from the aim source", cast.from, player.AnimController.AimSourceSimPos)
        near("cast " .. i .. " to the muzzle: x", cast.to.X, 3 + T.MUZZLE)
        near("cast " .. i .. " to the muzzle: y", cast.to.Y, 2)
    end
    eq("categories", table.concat(categories, ","), "wall,level,blocking")
end)

test("a wall or closed door between the shoulder and the muzzle: the flare starts at the holder", function()
    for _, blocked in ipairs({ "wall", "level", "blocking" }) do
        local F, player, _, first = diver_world()
        T = F.TUNING
        world.pick = function(category) if category == blocked then return { UserData = "wall" } end end
        shot(F, player, 0)
        eq(blocked .. ": one drop", #world.drops, 1)
        eq(blocked .. ": at the holder", first[1].SimPosition, player.SimPosition)
        near(blocked .. ": still launched along the aim", first[1].body.impulses[1].X, T.TAP_SPEED * 0.5)
        eq(blocked .. ": lit", first[1].lights[1].IsOn, true)
    end
end)

test("a failing cast starts the flare at the holder; the launcher stays on", function()
    local F, player, launcher, first = diver_world()
    world.pick = function() error("cast refused") end
    shot(F, player, 0)
    eq("one drop", #world.drops, 1)
    eq("at the holder", first[1].SimPosition, player.SimPosition)
    eq("no off line", logs_matching("flare launcher off"), 0)
    eq("still on", F.enabled, true)
    world.pick = nil
    wait(F, player, 1)
    shot(F, player, 0)
    near("the next one from the muzzle", first[2].SimPosition.X, launcher.SimPosition.X + F.TUNING.MUZZLE)
end)

test("the rotation without math.atan2 (Lua 5.3+): math.atan(y, x)", function()
    local saved = math.atan2
    rawset(math, "atan2", nil)
    local ok, err = pcall(function()
        local F, player, _, first = diver_world()
        player.CursorWorldPosition = { X = 100, Y = 400 }
        shot(F, player, 0)
        near("straight up", first[1].rotation, math.pi / 2)
        eq("no off line", logs_matching("flare launcher off"), 0)
    end)
    rawset(math, "atan2", saved)
    if not ok then error(err, 0) end
end)

-- The game's own use gates ------------------------------------------------------------------------------

local GATES = {
    { "a ranged weapon in the other hand", function(player)
        player.Inventory.limbs.RightHand = new_item("revolver", { ranged = true })
    end, function(player) player.Inventory.limbs.RightHand = nil end },
    { "a periscope selected", function(player)
        local periscope = new_item("periscope")
        periscope.Prefab.DisableItemUsageWhenSelected = true
        player.SelectedItem = periscope
    end, function(player) player.SelectedItem = nil end },
    { "a secondary item that disables use selected", function(player)
        local item = new_item("periscope")
        item.Prefab.DisableItemUsageWhenSelected = true
        player.SelectedSecondaryItem = item
    end, function(player) player.SelectedSecondaryItem = nil end },
}

for _, gate in ipairs(GATES) do
    test("no charge and no shot while the game refuses use: " .. gate[1], function()
        local F, player, launcher = diver_world()
        gate[2](player)
        shot(F, player, 10)
        eq("no drop", #world.drops, 0)
        eq("no charge", F.charging[launcher.ID], nil)
        -- drawn in the middle of a charge: the charge ends, and its release fires nothing
        gate[3](player)
        frame(F, player, true, true)
        frame(F, player, true, true)
        gate[2](player)
        frame(F, player, true, true)
        gate[3](player)
        frame(F, player, false, true)
        eq("mid-charge: no drop", #world.drops, 0)
        -- gone: the launcher fires again
        shot(F, player, 0)
        eq("then a shot", #world.drops, 1)
    end)
end

test("a melee weapon or a selected cabinet in the other hand does not stop the launcher", function()
    local F, player = diver_world()
    player.Inventory.limbs.RightHand = new_item("divingknife")
    player.SelectedItem = new_item("cabinet")
    shot(F, player, 0)
    eq("fired", #world.drops, 1)
end)

-- No shot -------------------------------------------------------------------------------------------------

local INTERRUPTS = {
    { "the launcher back into the arm (a mode swap)", function(_, launcher, arm) into_arm(launcher, arm) end },
    { "the arm taken off", function(player) player.Inventory.limbs.LeftHandProsthetic = nil end },
    { "stunned", function(player) player.AllowInput = false end },
    { "dead", function(player) player.IsDead = true end },
    { "the aim let go while shooting", function(player) player.keys.Aim = false end, true },
    { "another character holds it", function(_, launcher)
        local other = new_character("Thief")
        wear(other, new_item("diverarmprosthetic"), "Left")
        to_hand(other, launcher, "Left")
    end },
}

for _, case in ipairs(INTERRUPTS) do
    test("no shot when the charge is interrupted: " .. case[1], function()
        local F, player, launcher, first, _, arm = diver_world()
        frame(F, player, true, true)
        frame(F, player, true, true)
        case[2](player, launcher, arm)
        if case[3] then
            frame(F, player, true, false) -- aim up, shoot still down: the charge ends
        else
            frame(F, player, true, true)
        end
        -- whatever happens next, the old charge never fires
        player.AllowInput, player.IsDead = true, false
        frame(F, player, false, true)
        frame(F, player, false, false)
        eq("no drop", #world.drops, 0)
        eq("the flare still loaded", launcher.stacks[1][1], first[1])
        eq("no impulse", #first[1].body.impulses, 0)
    end)
end

test("no shot from a launcher in a hand its arm does not work, in a crate or on the floor", function()
    -- the Diver's Arm on the left, the launcher in the right hand (no arm there)
    local F, player, launcher = diver_world()
    to_hand(player, launcher, "Right")
    shot(F, player, 10)
    eq("wrong side: no drop", #world.drops, 0)
    -- a Utility Arm on the right
    wear(player, new_item("utilityarmprosthetic"), "Right")
    shot(F, player, 10)
    eq("another arm's hand: no drop", #world.drops, 0)
    local crate = new_crate()
    take_out(launcher)
    launcher.ParentInventory = crate.OwnInventory
    shot(F, player, 10)
    eq("in a crate: no drop", #world.drops, 0)
    take_out(launcher)
    shot(F, player, 10)
    eq("on the floor: no drop", #world.drops, 0)
    eq("no error line", logs_matching("off"), 0)
end)

test("no shot while aiming without the shoot key, or shooting without the aim key", function()
    local F, player = diver_world()
    for _ = 1, 10 do frame(F, player, false, true) end
    frame(F, player, false, false)
    for _ = 1, 10 do frame(F, player, true, false) end
    frame(F, player, false, false)
    eq("no drop", #world.drops, 0)
end)

test("a paused game counts no charge time", function()
    local F, player, _, first = diver_world()
    T = F.TUNING
    frame(F, player, true, true)
    Game.Paused = true
    for _ = 1, 20 do frame(F, player, true, true) end
    Game.Paused = false
    frame(F, player, false, true)
    near("still a tap", first[1].body.impulses[1].X, T.TAP_SPEED * 0.5)
end)

-- Flight, tracking ----------------------------------------------------------------------------------------

test("a flight ends when the flare slows down or after the flight time: drag and collision put back", function()
    local F, player, _, first = diver_world()
    T = F.TUNING
    shot(F, player, 20)
    local flare = first[1]
    frame(F, player, false, false)
    eq("still flying fast", flare.body.FarseerBody.IsBullet, true)
    flare.body.LinearVelocity = { X = 1, Y = 1 }
    frame(F, player, false, false)
    eq("slow: no continuous collision", flare.body.FarseerBody.IsBullet, false)
    eq("slow: its own drag", flare.WaterDragCoefficient, 5.0)
    eq("no longer tracked", F.flying[flare.ID], nil)

    wait(F, player, 1)
    shot(F, player, 20)
    local second = first[2]
    for _ = 1, math.ceil(T.FLIGHT_TIME / FRAME) + 1 do
        second.body.LinearVelocity = { X = 15, Y = 0 }
        frame(F, player, false, false)
    end
    eq("timed out: its own drag", second.WaterDragCoefficient, 5.0)
    eq("timed out: tracked no more", F.flying[second.ID], nil)
end)

test("launchers are found at load, when created and at round start; a removed one is forgotten", function()
    local F, player, launcher = diver_world()
    eq("found at load", F.launchers[launcher.ID], launcher)
    local made = new_launcher()
    for _, fn in pairs(world.hooks["item.created"]) do fn(made) end
    eq("created", F.launchers[made.ID], made)
    for _, fn in pairs(world.hooks["item.created"]) do fn(new_item("flare")) end
    local n = 0
    for _ in pairs(F.launchers) do n = n + 1 end
    eq("a flare is no launcher", n, 2)
    made.Removed = true
    frame(F, player, false, false)
    eq("removed: forgotten", F.launchers[made.ID], nil)
    for _, fn in pairs(world.hooks.roundEnd) do fn() end
    eq("round end: none", next(F.launchers), nil)
    for _, fn in pairs(world.hooks.roundStart) do fn() end
    eq("round start: found again", F.launchers[launcher.ID], launcher)
end)

-- Failure ----------------------------------------------------------------------------------------------

test("a failing engine call turns the launcher off with one line and leaves the loaded flares", function()
    local F, player, launcher, first = diver_world({ first = 3 })
    shot(F, player, 20)
    local flying = first[1]
    eq("one in flight", F.flying[flying.ID] ~= nil, true)
    wait(F, player, 1)
    flying.body.LinearVelocity = { X = 20, Y = 0 } -- still flying fast
    world.read_fails = true
    shot(F, player, 0)
    eq("one off line", logs_matching("[ProstheticsPlus] flare launcher off: "), 1)
    eq("off", F.enabled, false)
    eq("the flares still loaded", #launcher.stacks[1], 2)
    eq("the one in flight got its own drag back", flying.WaterDragCoefficient, 5.0)
    eq("and its collision", flying.body.FarseerBody.IsBullet, false)
    world.read_fails = false
    shot(F, player, 0)
    eq("off for the session: no more shots", #world.drops, 1)
    eq("still one line", logs_matching("flare launcher off"), 1)
end)

test("a failure after the drop leaves the flare dropped, not deleted, and the rest loaded", function()
    local F, player, launcher, first = diver_world({ first = 2 })
    world.impulse_fails = true
    shot(F, player, 0)
    eq("one off line", logs_matching("[ProstheticsPlus] flare launcher off: "), 1)
    eq("the first flare is out, lit, not removed", first[1].lights[1].IsOn and first[1].Removed == false, true)
    eq("nothing removed", world.removed, 0)
    eq("the second still loaded", launcher.stacks[1][1], first[2])
end)

test("a failing hook registration turns the launcher off with one line; its think does nothing", function()
    install_stubs()
    local add = Hook.Add
    Hook.Add = function(event, name, fn)
        if event == "roundStart" then error("hook refused") end
        add(event, name, fn)
    end
    local F = load_flare()
    eq("off", F.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] flare launcher off: "), 1)
    eq("no on line", logs_matching("flare launcher on"), 0)
    local player = new_character()
    wear(player, new_item("diverarmprosthetic"), "Left")
    local launcher = new_launcher()
    to_hand(player, launcher, "Left")
    load(launcher, 1, "flare", 1)
    F.launchers[launcher.ID] = launcher
    shot(F, player, 0)
    eq("no drop", #world.drops, 0)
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
