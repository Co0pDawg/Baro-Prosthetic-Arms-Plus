-- Unit tests for the arm battery (Lua/battery.lua): one suite of tests/run_tests.lua, run on a plain Lua
-- interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua, Lua/autohand.lua, Lua/quality.lua, Lua/armlight.lua and Lua/battery.lua (init.lua's
-- wiring is tests/lua/bundle.lua's) against stub game globals, with the shapes LuaCs/MoonSharp give them:
--   * An item has ID, Prefab.Identifier, Removed, Quality, Condition (the setter clamps to 0-100, as
--     Item.Condition does, and logs each write: world.ops), ParentInventory, Container, Components and
--     OwnInventory. A battery tool and the arm flashlight have a one-slot inventory; the baton and the sonar
--     carry the arm light's glow (a LightComponent "armlightbeam").
--   * An item inventory has Capacity, GetItemAt (0-based) and the index TryPutItem, which puts into an empty
--     slot only (world.refuse_put refuses, world.put_throws raises); a member it lacks raises when read.
--   * The game's moves: a put takes the item out of where it was (its old container's OnItemRemoved
--     After-patches fire, the slot already empty, ItemInventory.cs:169-173), places it and fires
--     OnItemContained's After-patches (ItemInventory.cs:91-135). A character's hands fire nothing.
--   * The arm's own moves (SwappableProsthetic.cs): set_mode is SetMode (the tool in the hand back into the
--     arm, then the new mode's tool out of the arm into the hand, :383-391), reset_mode is ResetMode (every
--     tool back, :413-443), which AttemptToFreeHands runs for auto hand's stow (:313-324) and Drop runs for an
--     arm taken off (:445-459).
--   * The use costs: hit(baton) is MeleeWeapon.HandleImpact (Before-patches, the vanilla OnUse drain on the
--     baton's contained cell, After-patches), ping(sonar) is Item.Use from the sonar's update, the same way.
--     BATON_COST and SONAR_COST are the installed game's (tests/test_battery.py pins them).
--   * A character's inventory has IsInLimbSlot, GetItemInLimbSlot, FindLimbSlot and the index TryPutItem by
--     InvSlotType number.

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

-- The installed game's battery costs: stunbaton (weapons.xml, MeleeWeapon OnUse on Contained, "8 usages with
-- normal battery") and handheldsonar (tools.xml, Sonar OnUse on Contained, per ping).
local BATON_COST = -12.5
local SONAR_COST = -1.0
-- The owner's shares by quality level 0 to 3: normal 100%, good 85%, excellent 70%, masterwork 50%.
local SHARES = { 1.0, 0.85, 0.70, 0.50 }

-- Stub world ----------------------------------------------------------------------------------------

local SLOT = { None = 0, RightHand = 2, LeftHand = 4, RightHandProsthetic = 1024, LeftHandProsthetic = 2048 }
local SLOT_NAME = {}
for name, value in pairs(SLOT) do SLOT_NAME[value] = name end

local ARM_TOOLS = {
    securityarmprosthetic = { "securityarm_stunbaton", "armflashlight" },
    diverarmprosthetic = { "diverarm_harpoongun", "diverarm_knife", "diverarm_sonar", "armflashlight" },
}
local ONE_SLOT = { securityarm_stunbaton = true, diverarm_sonar = true, armflashlight = true }
local GLOW = { securityarm_stunbaton = true, diverarm_sonar = true, diverarm_knife = true, diverarm_harpoongun = true }

local world
local next_id
local raws = {}

local function copy(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function log(op) world.ops[#world.ops + 1] = op end

local function new_item(id, label, opts)
    opts = opts or {}
    next_id = next_id + 1
    local raw = {
        ID = next_id, Removed = false, label = label or id, components = {}, Quality = opts.quality or 0,
        Condition = opts.condition or 100, Prefab = { Identifier = id },
    }
    local item = setmetatable({}, {
        __index = function(_, key)
            if key == "Components" then return copy(raw.components) end
            return raw[key]
        end,
        __newindex = function(_, key, value)
            if key == "Condition" then
                value = math.max(0, math.min(100, value))
                log("charge " .. raw.label .. "=" .. tostring(value))
            end
            raw[key] = value
        end,
    })
    raws[item] = raw
    world.items[#world.items + 1] = item
    return item
end

local function raw(item) return raws[item] end

local function patches(key, kind)
    local out = {}
    for _, entry in ipairs(world.patch_list) do
        if entry.key == key and entry.kind == kind then out[#out + 1] = entry.fn end
    end
    return out
end

local CONTAINED = "Barotrauma.Items.Components.ItemContainer.OnItemContained"
local REMOVED = "Barotrauma.Items.Components.ItemContainer.OnItemRemoved"
local HIT = "Barotrauma.Items.Components.MeleeWeapon.HandleImpact"
local USE = "Barotrauma.Item.Use"

-- Runs a void method's After-patches; each must return nothing.
local function fire_patches(key, instance, ptable)
    for _, fn in ipairs(patches(key, "After")) do
        local n = select("#", fn(instance, ptable))
        eq(key .. " After-patch returns nothing", n, 0)
    end
end

local put

-- Takes `item` out of where it is: a hand, or a container slot (whose OnItemRemoved After-patches fire).
local function detach(item)
    local inventory = raw(item).ParentInventory
    if inventory == nil then return end
    raw(item).ParentInventory = nil
    raw(item).Container = nil
    local limbs = rawget(inventory, "limbs")
    if limbs ~= nil then
        for name, held in pairs(limbs) do
            if held == item then limbs[name] = nil end
        end
        return
    end
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == item then inventory.slots[i] = nil end
    end
    fire_patches(REMOVED, inventory.Container, { containedItem = item })
end

-- An item inventory; a member it lacks raises when read, as on userdata.
local function give_inventory(item, capacity)
    local container = { Name = "ItemContainer", Item = item }
    local inventory = { Capacity = capacity, Owner = item, Container = container, slots = {} }
    inventory.GetItemAt = function(index) return inventory.slots[index + 1] end
    inventory.Contains = function(thing)
        for i = 1, capacity do
            if inventory.slots[i] == thing then return true end
        end
        return false
    end
    inventory.TryPutItem = function(thing, index, swap, combine, user, network, ...)
        world.puts[#world.puts + 1] = { item = thing, owner = item, args = select("#", ...) + 6, swap = swap,
            combine = combine, user = user, network = network }
        if world.put_throws then error("put broke", 0) end
        if world.refuse_put then return false end
        return put(item, thing, index + 1)
    end
    raw(item).OwnInventory = setmetatable(inventory, { __index = function(_, key)
        error("cannot access field " .. tostring(key) .. " of userdata<Barotrauma.ItemInventory>")
    end })
    raw(item).components[#raw(item).components + 1] = container
end

local function place(owner, item, slot)
    local inventory = raw(owner).OwnInventory
    inventory.slots[slot] = item
    raw(item).ParentInventory = inventory
    raw(item).Container = owner
end

-- ItemInventory.TryPutItem into `owner`'s slot (1-based): an empty slot only.
put = function(owner, item, slot)
    local inventory = raw(owner).OwnInventory
    if inventory.slots[slot] ~= nil then return false end
    detach(item)
    place(owner, item, slot)
    log("put " .. raw(item).label .. " in " .. raw(owner).label)
    fire_patches(CONTAINED, inventory.Container, { containedItem = item, triggerOnInsertedEffects = true })
    return true
end

local function first_free(owner)
    local inventory = raw(owner).OwnInventory
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == nil then return i end
    end
end

local function new_cell(label, charge)
    return new_item("batterycell", label, { condition = charge or 100 })
end

-- An arm of `id` and quality level `quality` with its own tools in its slots; its flashlight holds a full cell.
local function new_arm(id, label, quality)
    local arm = new_item(id, label, { quality = quality })
    local tools = ARM_TOOLS[id]
    give_inventory(arm, #tools)
    local r = raw(arm)
    r.tools = {}
    for i, tool_id in ipairs(tools) do
        local tool = new_item(tool_id, label .. "." .. tool_id)
        if ONE_SLOT[tool_id] then give_inventory(tool, 1) end
        if GLOW[tool_id] then
            raw(tool).components[#raw(tool).components + 1] = { Name = "LightComponent", Identifier = "armlightbeam",
                IsOn = false }
        end
        place(arm, tool, i)
        r.tools[tool_id] = tool
    end
    local cell = new_cell(label .. ".cell")
    place(r.tools.armflashlight, cell, 1)
    r.cell = cell
    -- SwappableProsthetic: AttemptToFreeHands(item, true) runs ResetMode (filled in below).
    r.components[#r.components + 1] = { Name = "SwappableProsthetic", AttemptToFreeHands = function()
        world.reset_mode(arm)
    end }
    return arm
end

local function tool(arm, id) return raw(arm).tools[id] end
local function cell(arm) return raw(arm).cell end
local function cell_in(item) return raw(item).OwnInventory.slots[1] end

local function new_character()
    next_id = next_id + 1
    local limbs = {}
    local inventory = { limbs = limbs }
    local character = { ID = next_id, Inventory = inventory, IsDead = false, Removed = false, IsPlayer = true }
    inventory.Owner = character
    inventory.IsInLimbSlot = function(item, slot) return item ~= nil and limbs[SLOT_NAME[slot]] == item end
    inventory.GetItemInLimbSlot = function(slot) return limbs[SLOT_NAME[slot]] end
    inventory.FindLimbSlot = function(slot) return slot end
    -- The index overload: a put into a free hand slot.
    inventory.TryPutItem = function(item, index)
        local hand = SLOT_NAME[index]
        if limbs[hand] ~= nil then return false end
        detach(item)
        limbs[hand] = item
        raw(item).ParentInventory = inventory
        return true
    end
    return character
end

local function wear(character, arm, side)
    detach(arm)
    character.Inventory.limbs[side .. "HandProsthetic"] = arm
    raw(arm).ParentInventory = character.Inventory
end

-- Who wears the arm, and on which side, or nil.
local function wearer(arm)
    local inventory = raw(arm).ParentInventory
    local limbs = inventory and rawget(inventory, "limbs")
    if limbs == nil then return nil end
    for _, side in ipairs({ "Left", "Right" }) do
        if limbs[side .. "HandProsthetic"] == arm then return inventory, side end
    end
end

-- The arm's own tool out of it (in any hand of its wearer's), or nil.
local function tool_out(arm)
    for _, t in pairs(raw(arm).tools) do
        if raw(t).Container ~= arm then return t end
    end
end

-- SetMode: the tool in the hand back into the arm, then `id`'s tool out into the hand (nil: the bare hand).
local function set_mode(arm, id)
    local inventory, side = wearer(arm)
    local out = tool_out(arm)
    if out ~= nil then check("SetMode: back into the arm", put(arm, out, first_free(arm))) end
    if id ~= nil then
        local t = tool(arm, id)
        detach(t)
        inventory.limbs[side .. "Hand"] = t
        raw(t).ParentInventory = inventory
    end
end

local function reset_mode(arm)
    local out = tool_out(arm)
    if out ~= nil then put(arm, out, first_free(arm)) end
end

-- Drop: the arm leaves its wearer, then ResetMode.
local function take_off(arm)
    detach(arm)
    reset_mode(arm)
end

-- MeleeWeapon.HandleImpact on the baton: Before-patches, the vanilla drain (`drain`, default BATON_COST: a hit
-- on a character) on its contained cell, After-patches.
local function hit(baton, drain)
    local instance = { Name = "MeleeWeapon", Item = baton }
    for _, fn in ipairs(patches(HIT, "Before")) do eq("HandleImpact Before returns nothing", select("#", fn(instance, {})), 0) end
    local c = cell_in(baton)
    if c ~= nil then c.Condition = c.Condition + (drain or BATON_COST) end
    fire_patches(HIT, instance, {})
end

-- Item.Use on `item`: Before-patches, `original` (default: the sonar's ping drain on its contained cell),
-- After-patches.
local function use(item, original)
    local ptable = { deltaTime = 0.016 }
    for _, fn in ipairs(patches(USE, "Before")) do eq("Item.Use Before returns nothing", select("#", fn(item, ptable)), 0) end
    if original then
        original()
    else
        local c = cell_in(item)
        if c ~= nil then c.Condition = c.Condition + SONAR_COST end
    end
    fire_patches(USE, item, ptable)
end

local function hooks(event) return world.hooks[event] or {} end

local function fire(event, ...)
    for _, fn in pairs(hooks(event)) do fn(...) end
end

local function think(delta) fire("think", delta or 0.05) end

local function install_stubs()
    next_id = 100
    raws = {}
    world = { hooks = {}, patch_list = {}, items = {}, logs = {}, ops = {}, puts = {}, round_started = true }
    world.reset_mode = reset_mode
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
            world.patch_list[#world.patch_list + 1] = { id = id, key = key, kind = kind, fn = fn, params = params }
        end,
    }
    LuaUserData = {
        RegisterType = function(name) return { descriptor = name } end,
        MakeFieldAccessible = function() end,
        MakePropertyAccessible = function() end,
    }
    Networking = { Receive = function() end }
    Item = setmetatable({}, { __index = function(_, key) if key == "ItemList" then return copy(world.items) end end })
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

-- Loads the five scripts into a fresh ProstheticsPlus, installs the arm light where the game is authoritative
-- (its beams), and the arm battery for `authoritative` (default true).
local function load_battery(authoritative)
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "autohand.lua", "quality.lua", "armlight.lua", "battery.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    if authoritative ~= false then ProstheticsPlus.ArmLight.install(true, false) end
    ProstheticsPlus.Battery.install(authoritative ~= false)
    return ProstheticsPlus.Battery, ProstheticsPlus
end

local function logs_matching(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

-- Every battery cell is in exactly one slot of some item's inventory: none dropped, none in two places.
local function cells_kept()
    for _, item in ipairs(world.items) do
        if raw(item).Prefab.Identifier == "batterycell" then
            local inventory = raw(item).ParentInventory
            if inventory == nil or raw(item).Removed then return false end
            local n = 0
            for _, owner in ipairs(world.items) do
                local own = raw(owner).OwnInventory
                if own ~= nil then
                    for i = 1, own.Capacity do
                        if own.slots[i] == item then n = n + 1 end
                    end
                end
            end
            if n ~= 1 then return false end
        end
    end
    return true
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- A Security Arm of quality level `quality` worn on the left, in the bare hand, the battery loaded for
-- `authoritative` (default true).
local function security_world(quality, authoritative)
    install_stubs()
    local player = new_character()
    local arm = new_arm("securityarmprosthetic", "S", quality or 0)
    wear(player, arm, "Left")
    local B, UAP = load_battery(authoritative)
    return B, arm, player, UAP
end

local function diver_world(quality, authoritative)
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", quality or 0)
    wear(player, arm, "Left")
    local B, UAP = load_battery(authoritative)
    return B, arm, player, UAP
end

-- Install --------------------------------------------------------------------------------------------

test("install: where authoritative, six patches, a think and the round hooks, and one on line", function()
    security_world()
    local by_id, ids = {}, {}
    for _, entry in ipairs(world.patch_list) do
        if entry.id:find("battery", 1, true) then
            by_id[entry.id] = entry
            ids[#ids + 1] = entry.id
        end
    end
    eq("patches in order", table.concat(ids, ","), "ProstheticsPlus.batteryContained,ProstheticsPlus.batteryRemoved,"
        .. "ProstheticsPlus.batteryHitBefore,ProstheticsPlus.batteryHitAfter,ProstheticsPlus.batteryUseBefore,"
        .. "ProstheticsPlus.batteryUseAfter")
    eq("OnItemContained by its two parameters, After", table.concat(by_id["ProstheticsPlus.batteryContained"].params, ",")
        .. ":" .. by_id["ProstheticsPlus.batteryContained"].kind, "Barotrauma.Item,System.Boolean:After")
    eq("OnItemRemoved by its one parameter", table.concat(by_id["ProstheticsPlus.batteryRemoved"].params, ","),
        "Barotrauma.Item")
    eq("HandleImpact by name (private, one method; its Fixture is another assembly's type)",
        by_id["ProstheticsPlus.batteryHitBefore"].params, nil)
    eq("HandleImpact Before", by_id["ProstheticsPlus.batteryHitBefore"].kind, "Before")
    eq("Item.Use by its five parameters", table.concat(by_id["ProstheticsPlus.batteryUseAfter"].params, ","),
        "System.Single,Barotrauma.Character,Barotrauma.Limb,Barotrauma.Entity,Barotrauma.Character")
    check("think", hooks("think")["ProstheticsPlus.batteryThink"] ~= nil)
    check("round start", hooks("roundStart")["ProstheticsPlus.batteryRoundStart"] ~= nil)
    check("round end", hooks("roundEnd")["ProstheticsPlus.batteryRoundEnd"] ~= nil)
    eq("on line", logs_matching("[ProstheticsPlus] arm battery on"), 1)
    eq("the shares", table.concat(ProstheticsPlus.Battery.QUALITY_COST, ","), table.concat(SHARES, ","))
end)

test("a multiplayer client registers nothing and moves nothing, but reads the arm's battery", function()
    local B, arm = security_world(3, false)
    eq("no patch", #world.patch_list, 0)
    eq("no hook", next(world.hooks), nil)
    eq("no line", logs_matching("arm battery"), 0)
    eq("the read: the flashlight's cell", B.of(arm), cell(arm))
    -- The server's move arrives through the game's sync: the cell in the baton out.
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("nothing moved here", raw(cell(arm)).Container, tool(arm, "armflashlight"))
    put(tool(arm, "securityarm_stunbaton"), cell(arm), 1)
    eq("the read follows it into the baton out", B.of(arm), cell(arm))
end)

test("a patch that cannot be registered turns the feature off with one line", function()
    install_stubs()
    world.patch_fails = HIT
    local player = new_character()
    local arm = new_arm("securityarmprosthetic", "S", 0)
    wear(player, arm, "Left")
    local B = load_battery()
    eq("off", B.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm battery off: method 'HandleImpact' not found"), 1)
    eq("no on line", logs_matching("arm battery on"), 0)
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("the patches registered before it do nothing", raw(cell(arm)).Container, tool(arm, "armflashlight"))
    eq("the full cost while off", B.share(arm), 1.0)
end)

-- The moves ------------------------------------------------------------------------------------------

test("baton: the cell moves in at the next think after the mode change, and back when the mode leaves it", function()
    local B, arm = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    eq("not yet: the tool was in limbo at the removal", raw(c).Container, light)
    eq("the read: the flashlight's, still inside", B.of(arm), c)
    think()
    eq("in the baton", raw(c).Container, baton)
    eq("the read: the cell in the baton out", B.of(arm), c)
    local last = world.puts[#world.puts]
    eq("the index put, all ten arguments", last.args, 10)
    check("no swap, no combine, its network event", last.swap == false and last.combine == false
        and last.user == nil and last.network == true)
    set_mode(arm, "armflashlight")
    eq("back in the flashlight before it went out", raw(c).Container, light)
    think()
    eq("still there", raw(c).Container, light)
    set_mode(arm, "securityarm_stunbaton")
    think()
    set_mode(arm, nil)
    eq("Shift put-away (the bare hand): back in the flashlight", raw(c).Container, light)
    check("no cell lost or doubled", cells_kept())
    eq("no charge touched", raw(c).Condition, 100)
end)

test("sonar: the cell moves in and back as the mode changes to it and away", function()
    local B, arm = diver_world()
    local sonar, light, c = tool(arm, "diverarm_sonar"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "diverarm_harpoongun")
    think()
    eq("not for the gun", raw(c).Container, light)
    set_mode(arm, "diverarm_sonar")
    think()
    eq("in the sonar", raw(c).Container, sonar)
    eq("the read", B.of(arm), c)
    set_mode(arm, "diverarm_knife")
    eq("back for the knife", raw(c).Container, light)
    set_mode(arm, "diverarm_sonar")
    think()
    set_mode(arm, "diverarm_harpoongun")
    eq("back for the gun (the coil mode's battery)", raw(c).Container, light)
    check("no cell lost or doubled", cells_kept())
end)

test("a tool that holds its own cell keeps it: nothing goes into an occupied slot", function()
    local B, arm = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    local own = new_cell("own", 60)
    place(baton, own, 1)
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("the baton keeps its own", cell_in(baton), own)
    eq("the flashlight keeps its", raw(c).Container, light)
    eq("no put tried", #world.puts, 0)
    eq("the arm's battery: the flashlight's, as before", B.of(arm), c)
    set_mode(arm, "armflashlight")
    eq("the flashlight's slot is taken: the baton keeps its own", cell_in(baton), own)
    check("no cell lost or doubled", cells_kept())
end)

test("the flashlight's slot taken on the way back: the cell stays in the tool, and is used from there", function()
    local _, arm = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    local second = new_cell("second", 40)
    put(light, second, 1) -- the player puts a second cell in the flashlight inside the arm (or a test does)
    set_mode(arm, nil)
    eq("stays in the baton", raw(c).Container, baton)
    eq("the second stays in the flashlight", raw(second).Container, light)
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("the baton's slot is taken: nothing moves", raw(second).Container, light)
    eq("the baton uses its own", cell_in(baton), c)
    check("no cell lost or doubled", cells_kept())
end)

test("a cell the player puts into the tool out goes back to the flashlight when the mode leaves", function()
    local _, arm = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    local fresh = new_cell("fresh", 100)
    local bag = new_item("toolbelt", "bag")
    give_inventory(bag, 1)
    put(bag, c, 1) -- the player takes the cell out to a bag
    put(baton, fresh, 1) -- and puts a fresh one in the baton out
    set_mode(arm, nil)
    eq("the fresh cell to the flashlight", raw(fresh).Container, light)
    eq("the old one stays in the bag", raw(c).Container, bag)
    check("no cell lost or doubled", cells_kept())
end)

test("auto hand's stow and switch-back: the cell goes back with the tool and out with it again", function()
    local _, arm, player, UAP = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    local stowed = UAP.AutoHand.stow(player, {}, function() return true end)
    eq("stowed", #stowed, 1)
    eq("the baton is back in the arm", raw(baton).Container, arm)
    eq("its cell back in the flashlight", raw(c).Container, light)
    UAP.AutoHand.switch_back(stowed[1])
    eq("the baton is in the hand again", player.Inventory.limbs.LeftHand, baton)
    think()
    eq("the cell with it", raw(c).Container, baton)
    check("no cell lost or doubled", cells_kept())
end)

test("the arm taken off: the tool goes back into the arm and its cell to the flashlight", function()
    local _, arm = security_world()
    local light, c = tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    take_off(arm)
    eq("back in the flashlight", raw(c).Container, light)
    think()
    eq("nothing more", raw(c).Container, light)
    check("no cell lost or doubled", cells_kept())
end)

test("round end: the tool stays out with its cell; a move not yet made is forgotten", function()
    local B, arm = security_world()
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    fire("roundEnd")
    eq("the cell stays in the baton in the hand", raw(c).Container, baton)
    set_mode(arm, nil)
    set_mode(arm, "securityarm_stunbaton")
    fire("roundEnd")
    think()
    eq("the move after the round's end is dropped: the cell stays in the flashlight", raw(c).Container, light)
    eq("the read still finds it", B.of(arm), c)
    check("no cell lost or doubled", cells_kept())
end)

test("puts while no round runs (a map loading) move nothing", function()
    local _, arm = security_world()
    local baton, light = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight")
    world.round_started = false
    set_mode(arm, "securityarm_stunbaton")
    world.round_started = true
    think()
    eq("not moved in", raw(cell(arm)).Container, light)
    set_mode(arm, nil)
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("moved in while the round runs", raw(cell(arm)).Container, baton)
    world.round_started = false
    set_mode(arm, nil)
    eq("not moved back while no round runs", raw(cell(arm)).Container, baton)
    check("no cell lost or doubled", cells_kept())
end)

test("a tool back in its arm before the next think gets nothing; nor one not in the arm's hand", function()
    local _, arm, player = security_world()
    local baton, light = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight")
    set_mode(arm, "securityarm_stunbaton")
    set_mode(arm, nil)
    think()
    eq("stays in the flashlight", raw(cell(arm)).Container, light)
    -- A bot puts the baton in the other hand: not the hand the arm works.
    detach(baton)
    player.Inventory.limbs.RightHand = baton
    raw(baton).ParentInventory = player.Inventory
    think()
    eq("not for the other hand", raw(cell(arm)).Container, light)
end)

test("a put the game refuses leaves the cell where it was", function()
    local _, arm = security_world()
    local light = tool(arm, "armflashlight")
    world.refuse_put = true
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("tried once", #world.puts, 1)
    eq("still in the flashlight", raw(cell(arm)).Container, light)
    check("no cell lost or doubled", cells_kept())
end)

-- The reads ------------------------------------------------------------------------------------------

test("the beams and the coil mode read the cell while it is in the tool out", function()
    local _, arm, player, UAP = security_world()
    local baton, c = tool(arm, "securityarm_stunbaton"), cell(arm)
    local AL = UAP.ArmLight
    set_mode(arm, "securityarm_stunbaton")
    think()
    AL.set_wanted(arm, player, true)
    AL.update(0)
    local glow
    for _, component in ipairs(raw(baton).components) do
        if component.Name == "LightComponent" then glow = component end
    end
    eq("the baton's glow lit from the cell in it", glow.IsOn, true)
    AL.update(1.0)
    near("the glow drains that cell the flashlight's 0.2 a second, unscaled", raw(c).Condition, 100 - 0.2 * 1.0)
    raw(c).Condition = 0
    AL.update(1.0)
    eq("an empty cell in the baton: out", glow.IsOn, false)
    -- The Diver's Arm: the coil mode's power read (Quality.battery / charged) with the cell in the sonar out.
    local _, diver = diver_world(0)
    set_mode(diver, "diverarm_sonar")
    think()
    eq("the coil read finds the cell in the sonar", ProstheticsPlus.Quality.battery(diver), cell(diver))
    eq("charged", ProstheticsPlus.Quality.charged(diver), true)
end)

-- The use cost ---------------------------------------------------------------------------------------

test("a baton hit costs the arm's quality share of the vanilla 12.5, at each level", function()
    for level = 0, 3 do
        local _, arm = security_world(level)
        local baton, c = tool(arm, "securityarm_stunbaton"), cell(arm)
        set_mode(arm, "securityarm_stunbaton")
        think()
        hit(baton)
        near("level " .. level, raw(c).Condition, 100 + BATON_COST * SHARES[level + 1])
        hit(baton)
        near("level " .. level .. ", twice", raw(c).Condition, 100 + 2 * BATON_COST * SHARES[level + 1])
    end
end)

test("a sonar ping costs the arm's quality share of the vanilla 1.0, at each level", function()
    for level = 0, 3 do
        local _, arm = diver_world(level)
        local sonar, c = tool(arm, "diverarm_sonar"), cell(arm)
        set_mode(arm, "diverarm_sonar")
        think()
        use(sonar)
        near("level " .. level, raw(c).Condition, 100 + SONAR_COST * SHARES[level + 1])
    end
end)

test("the share is the arm's level, not the tool's; a level out of range is clamped", function()
    local _, arm = security_world(0)
    local baton, c = tool(arm, "securityarm_stunbaton"), cell(arm)
    raw(baton).Quality = 3
    set_mode(arm, "securityarm_stunbaton")
    think()
    hit(baton)
    near("a normal arm: the full cost", raw(c).Condition, 100 + BATON_COST)
    raw(arm).Quality = 7
    hit(baton)
    near("above masterwork: masterwork", raw(c).Condition, 100 + BATON_COST + BATON_COST * 0.5)
    raw(arm).Quality = -1
    hit(baton)
    near("below normal: normal", raw(c).Condition, 100 + 2.5 * BATON_COST)
end)

test("a cell at 0 stays at 0, and a hit that drains nothing gets nothing back", function()
    local _, arm = security_world(3)
    local baton, c = tool(arm, "securityarm_stunbaton"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    hit(baton, 0) -- a wall: the cost's Conditional wants a character
    eq("no change", raw(c).Condition, 100)
    raw(c).Condition = 5
    hit(baton)
    eq("emptied by the vanilla cost: stays empty", raw(c).Condition, 0)
    hit(baton)
    eq("an empty cell: still 0", raw(c).Condition, 0)
end)

test("the tool's own cell gets the share too; a baton or sonar of no arm pays the full cost", function()
    local _, arm = security_world(3)
    local baton = tool(arm, "securityarm_stunbaton")
    local own = new_cell("own", 100)
    place(baton, own, 1)
    set_mode(arm, "securityarm_stunbaton")
    think()
    hit(baton)
    near("its own cell, masterwork", raw(own).Condition, 100 + BATON_COST * 0.5)
    local loose = new_item("securityarm_stunbaton", "loose")
    give_inventory(loose, 1)
    local lc = new_cell("loose.cell", 100)
    place(loose, lc, 1)
    hit(loose)
    near("no arm: the full cost", raw(lc).Condition, 100 + BATON_COST)
end)

test("no refund of the beam's or the flashlight's drain, of another item's use, or of a swapped cell", function()
    local _, arm, player, UAP = security_world(3)
    local baton, light, c = tool(arm, "securityarm_stunbaton"), tool(arm, "armflashlight"), cell(arm)
    -- The flashlight in the hand drains its cell itself (its OnActive); a use of it is no use here.
    set_mode(arm, "armflashlight")
    use(light, function() c.Condition = c.Condition - 0.2 end)
    near("the flashlight's drain: unscaled", raw(c).Condition, 99.8)
    -- The beam's drain comes from the arm light's think, outside any use.
    set_mode(arm, "securityarm_stunbaton")
    think()
    UAP.ArmLight.set_wanted(arm, player, true)
    UAP.ArmLight.update(0)
    UAP.ArmLight.update(2.0)
    near("the beam's drain: unscaled", raw(c).Condition, 99.8 - 0.4)
    -- A baton hit whose call swaps the cell: the new cell is not the one watched.
    local other = new_cell("other", 80)
    local instance = { Item = baton }
    for _, fn in ipairs(patches(HIT, "Before")) do fn(instance, {}) end
    detach(c)
    raw(c).ParentInventory = nil
    put(baton, other, 1)
    other.Condition = 80 + BATON_COST
    fire_patches(HIT, instance, {})
    near("a swapped cell: nothing back", raw(other).Condition, 80 + BATON_COST)
    -- Another item's Item.Use is not watched.
    local vanilla = new_item("handheldsonar", "a vanilla sonar")
    give_inventory(vanilla, 1)
    local vc = new_cell("v", 50)
    place(vanilla, vc, 1)
    use(vanilla)
    near("another item: the full drain", raw(vc).Condition, 50 + SONAR_COST)
end)

-- Failures -------------------------------------------------------------------------------------------

test("a failure logs one line, turns the feature off and leaves every cell where it is", function()
    local B, arm = security_world(3)
    local baton, c = tool(arm, "securityarm_stunbaton"), cell(arm)
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("in the baton", raw(c).Container, baton)
    world.put_throws = true
    set_mode(arm, nil)
    eq("off", B.enabled, false)
    eq("one line", logs_matching("[ProstheticsPlus] arm battery off: put broke"), 1)
    eq("the cell stays in the baton inside the arm", raw(c).Container, baton)
    world.put_throws = false
    set_mode(arm, "securityarm_stunbaton")
    think()
    set_mode(arm, nil)
    eq("no moves while off", raw(c).Container, baton)
    set_mode(arm, "securityarm_stunbaton")
    hit(baton)
    near("the full cost while off", raw(c).Condition, 100 + BATON_COST)
    world.put_throws = true
    B.fail("again")
    eq("still one line", logs_matching("arm battery off"), 1)
    check("no cell lost or doubled", cells_kept())
end)

test("a failure in the think leaves the cell in the flashlight", function()
    local B, arm = security_world()
    world.put_throws = true
    set_mode(arm, "securityarm_stunbaton")
    think()
    eq("off", B.enabled, false)
    eq("in the flashlight", raw(cell(arm)).Container, tool(arm, "armflashlight"))
    check("no cell lost or doubled", cells_kept())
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
