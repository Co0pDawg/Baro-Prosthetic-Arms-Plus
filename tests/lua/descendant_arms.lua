-- Unit tests for the DLC weapon arms of Items/descendantarms.xml (the Flamer, HMG, Kinetic Hammer, Arm Blade
-- and Propulsion arms, each given the arm flashlight as mode 2): one suite of tests/run_tests.lua, run on a
-- plain Lua interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua and Lua/autohand.lua (init.lua's wiring is tests/lua/bundle.lua's) against
-- stub game globals, and drives the upgrade step (UAP.update) on arms saved before the change, with their
-- one DLC tool, and auto hand on an upgraded arm (a crate pickup, fuel or ammunition dragged onto the weapon):
--   * An item has ID, Prefab.Identifier, Removed, ParentInventory, OwnInventory and Components (a fresh
--     1-based table copy). An arm's one component is its SwappableProsthetic: linkedItems (the tools it
--     had at load) and AttemptToFreeHands, which puts the tool in the arm's own hand back into the arm's
--     first free slot, as ResetMode does (SwappableProsthetic.cs:413-443).
--   * An item's inventory has Capacity, GetItemAt, Contains, ForceRemoveFromSlot, ForceToSlot and
--     CreateNetworkEvent. Capacity is the prefab's (ItemContainer.cs:65 does not save it), so a saved arm has
--     the override's 2 unless another mod's one-slot arm is active.
--   * A character's inventory has IsInLimbSlot, GetItemInLimbSlot, FindLimbSlot and TryPutItem by
--     InvSlotType number; a cabinet's inventory has no IsInLimbSlot (reading it raises).
--   * Entity.Spawner.AddItemToSpawnQueue records the call; flush() spawns each queued item into the
--     first free slot of its inventory (EntitySpawner.cs:68-100).
-- Each weapon holds a stand-in item of its own (fuel, ammunition) where it has a container, so the step is
-- seen to leave the weapon and what is in it alone.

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

-- The five arms, their DLC tool and a stand-in for what that tool holds (nil: the tool holds nothing).
local FLASH = "armflashlight"
local ARMS = {
    { id = "flamerarmprosthetic", tool = "flamerarm_flamer", content = "incendiumfueltank" },
    { id = "prosthetichmgarm", tool = "prosthetichmgarm_hmg", content = "hmgammo" },
    { id = "kinetichammerprosthetic", tool = "kinetichammer", content = "phosphorus" },
    { id = "armbladeprosthetic", tool = "armblade_blade" },
    { id = "prosthetic_propulsionarm", tool = "prosthetic_propulsionarm_propulsionitem", content = "incendiumfueltank" },
}

-- Stub world ----------------------------------------------------------------------------------------

local SLOT = { None = 0, RightHand = 2, LeftHand = 4, RightHandProsthetic = 1024, LeftHandProsthetic = 2048 }
local SLOT_NAME = {}
for name, value in pairs(SLOT) do SLOT_NAME[value] = name end

local world

local function copy(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function identifier(value)
    return setmetatable({}, { __tostring = function() return value end })
end

-- An item's own inventory of `capacity` slots (0-based for the game's calls, slots[i + 1] here).
local function new_container(owner, capacity)
    local inv = { owner = owner, slots = {}, Capacity = capacity }
    function inv.GetItemAt(i) return inv.slots[i + 1] end
    function inv.Contains(item)
        for i = 1, inv.Capacity do
            if inv.slots[i] == item then return true end
        end
        return false
    end
    function inv.ForceRemoveFromSlot(item, i)
        assert(inv.slots[i + 1] == item, "ForceRemoveFromSlot: not in that slot")
        inv.slots[i + 1] = nil
    end
    function inv.ForceToSlot(item, i)
        assert(inv.slots[i + 1] == nil, "ForceToSlot: slot taken")
        inv.slots[i + 1] = item
        item.ParentInventory = inv
    end
    function inv.CreateNetworkEvent() world.network_events = world.network_events + 1 end
    return inv
end

local function new_item(id, capacity)
    world.next_id = world.next_id + 1
    local item = { ID = world.next_id, Prefab = { Identifier = identifier(id) }, Removed = false, components = {} }
    if capacity then item.OwnInventory = new_container(item, capacity) end
    setmetatable(item, { __index = function(t, key)
        if key == "Components" then return copy(rawget(t, "components")) end
    end })
    world.items[#world.items + 1] = item
    return item
end

-- Takes an item out of wherever it is.
local function detach(item)
    local inv = item.ParentInventory
    if inv == nil then return end
    if inv.limbs then
        for name, held in pairs(inv.limbs) do
            if held == item then inv.limbs[name] = nil end
        end
    else
        for i = 1, inv.Capacity do
            if inv.slots[i] == item then inv.slots[i] = nil end
        end
    end
    item.ParentInventory = nil
end

local function first_free(inv)
    for i = 1, inv.Capacity do
        if inv.slots[i] == nil then return i end
    end
    return nil
end

local function put_in(inv, item, slot)
    detach(item)
    slot = slot or first_free(inv)
    assert(slot ~= nil and inv.slots[slot] == nil, "put_in: no free slot")
    inv.slots[slot] = item
    item.ParentInventory = inv
end

local function new_character()
    world.next_id = world.next_id + 1
    local character = { ID = world.next_id, Removed = false, IsDead = false, IsPlayer = true }
    local inv = { limbs = {}, Owner = character }
    function inv.IsInLimbSlot(item, slot) return inv.limbs[SLOT_NAME[slot]] == item end
    function inv.GetItemInLimbSlot(slot) return inv.limbs[SLOT_NAME[slot]] end
    function inv.FindLimbSlot(slot) return slot end
    function inv.TryPutItem(item, index, _allow_swap, _allow_combine, _user, _create_event, _ignore_condition,
            _check_hands, _allow_drop, _replace)
        local name = SLOT_NAME[index]
        if name == nil or inv.limbs[name] ~= nil then return false end
        detach(item)
        inv.limbs[name] = item
        item.ParentInventory = inv
        world.put_backs = world.put_backs + 1
        return true
    end
    character.Inventory = inv
    return character
end

-- A cabinet: an item inventory, which has no limb slots (IsInLimbSlot raises when called).
local function new_cabinet()
    return new_item("supplycabinet", 8).OwnInventory
end

-- An arm saved before the change: its one DLC tool (with its stand-in contents), its capacity the
-- prefab's (2 after the override), and the tool list the game rebuilt at load (the one tool).
local function new_arm(case, capacity)
    local arm = new_item(case.id, capacity or 2)
    local tool = new_item(case.tool, case.content and 1 or nil)
    local content = nil
    if case.content then
        -- What the weapon's Containable takes (ItemContainer.CanBeContained(Item), ItemContainer.cs:568-572).
        tool.OwnInventory.Container = {
            CanBeContained = function(item) return tostring(item.Prefab.Identifier) == case.content end,
        }
        content = new_item(case.content)
        put_in(tool.OwnInventory, content)
    end
    put_in(arm.OwnInventory, tool, 1)
    local swappable = { Name = "SwappableProsthetic", linkedItems = { tool } }
    -- ResetMode: the tool in the arm's own hand goes back into the arm.
    function swappable.AttemptToFreeHands(_item, force)
        assert(force == true, "AttemptToFreeHands: not forced")
        world.stow_calls = world.stow_calls + 1
        local inv = arm.ParentInventory
        for _, side in ipairs({ "Left", "Right" }) do
            if inv and inv.limbs and inv.limbs[side .. "HandProsthetic"] == arm then
                local held = inv.limbs[side .. "Hand"]
                if held ~= nil and held.Prefab and tostring(held.Prefab.Identifier) == case.tool then
                    put_in(arm.OwnInventory, held)
                end
            end
        end
        return true
    end
    arm.components[1] = swappable
    arm.swappable = swappable
    return arm, tool, content
end

local function wear(character, arm, side)
    detach(arm)
    character.Inventory.limbs[side .. "HandProsthetic"] = arm
    arm.ParentInventory = character.Inventory
end

-- The arm's tool out in the arm's own hand (the arm in mode 1).
local function hold(character, tool, side)
    detach(tool)
    character.Inventory.limbs[side .. "Hand"] = tool
    tool.ParentInventory = character.Inventory
end

local function slot_ids(arm)
    local out = {}
    for i = 1, arm.OwnInventory.Capacity do
        local item = arm.OwnInventory.slots[i]
        out[i] = item and tostring(item.Prefab.Identifier) or "-"
    end
    return table.concat(out, ",")
end

local stub_globals = {
    "LuaUserData", "InvSlotType", "Entity", "ItemPrefab", "Game", "Item", "Character", "Hook", "ProstheticsPlus",
}

local function install_stubs()
    world = {
        next_id = 0, items = {}, queue = {}, logs = {}, network_events = 0, stow_calls = 0, put_backs = 0,
    }
    LuaUserData = {
        RegisterType = function(name) return { name = name } end,
        MakeFieldAccessible = function() end,
    }
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    -- Counts the arguments really passed (select("#", ...)), so a dropped trailing one is seen.
    Entity = { Spawner = { AddItemToSpawnQueue = function(...)
        local prefab, inventory, _, _, _, spawn_if_full = ...
        world.queue[#world.queue + 1] = {
            id = prefab.Identifier, inventory = inventory, args = select("#", ...), spawn_if_full = spawn_if_full,
        }
    end } }
    ItemPrefab = { GetItemPrefab = function(id) return { Identifier = id } end }
    Game = { RoundStarted = true, IsMultiplayer = false }
    Character = setmetatable({}, { __index = function(_, key) if key == "Controlled" then return world.controlled end end })
    Hook = { HookMethodType = { Before = 1, After = 2 }, Patch = function() end, Add = function() end }
    Item = setmetatable({}, { __index = function(_, key) if key == "ItemList" then return copy(world.items) end end })
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

local function load_mod()
    install_stubs()
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "autohand.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    ProstheticsPlus.AutoHand.reset()
    return ProstheticsPlus
end

-- Spawns every queued item into the first free slot of its inventory (none: it is not made).
local function flush()
    for _, call in ipairs(world.queue) do
        local slot = first_free(call.inventory)
        if slot ~= nil then put_in(call.inventory, new_item(call.id), slot) end
    end
    world.queue = {}
end

-- Runs the upgrade step's think hook for `seconds`, in frames of 0.1 s.
local function tick(seconds)
    for _ = 1, math.floor(seconds * 10 + 0.5) do ProstheticsPlus.update(0.1) end
end

local function count_logged(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if string.find(line, fragment, 1, true) then n = n + 1 end
    end
    return n
end

-- Tests -----------------------------------------------------------------------------------------------

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

test("each arm's lists: its DLC tool as the base, the flashlight added (mode 2)", function()
    local UAP = load_mod()
    for _, case in ipairs(ARMS) do
        local kind = UAP.ARMS[case.id]
        check(case.id .. " served", kind ~= nil)
        eq(case.id .. ": base", table.concat(kind.base, ","), case.tool)
        eq(case.id .. ": added", table.concat(kind.added, ","), FLASH)
        eq(case.id .. ": auto hand's tools", table.concat(UAP.AutoHand.ARM_TOOLS[case.id], ","), case.tool .. "," .. FLASH)
        eq(case.id .. ": the flashlight's name", UAP.TOOL_NAMES[FLASH], "flashlight")
    end
end)

for _, case in ipairs(ARMS) do
    test(case.id .. " saved with its weapon in a cabinet gets the flashlight in slot 2", function()
        local UAP = load_mod()
        local arm, tool, content = new_arm(case)
        put_in(new_cabinet(), arm)
        UAP.scan()
        eq("a candidate", UAP.candidate_count(), 1)
        tick(2.1)
        eq("one tool queued", #world.queue, 1)
        eq("the flashlight", world.queue[1] and world.queue[1].id, FLASH)
        eq("into the arm", world.queue[1] and world.queue[1].inventory, arm.OwnInventory)
        eq("every argument passed", world.queue[1] and world.queue[1].args, 8)
        eq("not spawned if the arm is full", world.queue[1] and world.queue[1].spawn_if_full, false)
        flush()
        tick(1.0)
        eq("two tools in mode order", slot_ids(arm), case.tool .. "," .. FLASH)
        eq("the same weapon", arm.OwnInventory.slots[1], tool)
        if content then
            eq("what the weapon holds is untouched", tool.OwnInventory.slots[1], content)
            eq("and still in the weapon", content.ParentInventory, tool.OwnInventory)
        else
            eq("the weapon holds nothing", tool.OwnInventory, nil)
        end
        eq("tool list refreshed", arm.swappable.linkedItems, nil)
        eq("one upgrade line", count_logged(case.id .. " #" .. arm.ID .. ": added flashlight; the new modes are ready."), 1)
        eq("done", UAP.candidate_count(), 0)
        tick(5)
        UAP.on_round_start()
        tick(5)
        eq("nothing added twice", #world.queue, 0)
        eq("still two tools", slot_ids(arm), case.tool .. "," .. FLASH)
    end)

    test(case.id .. " saved worn with its weapon out: stowed, the flashlight added, the weapon handed back", function()
        local UAP = load_mod()
        local arm, tool, content = new_arm(case)
        local wearer = new_character()
        wear(wearer, arm, "Right")
        hold(wearer, tool, "Right")
        UAP.scan()
        tick(2.1)
        eq("stowed once", world.stow_calls, 1)
        eq("the flashlight queued", world.queue[1] and world.queue[1].id, FLASH)
        flush()
        tick(1.0)
        eq("the weapon is back in the arm's hand", wearer.Inventory.limbs.RightHand, tool)
        eq("handed back once", world.put_backs, 1)
        eq("the flashlight in slot 2, the weapon's slot free while it is out", slot_ids(arm), "-," .. FLASH)
        if content then
            eq("what the weapon holds is untouched", tool.OwnInventory.slots[1], content)
            eq("and still in the weapon", content.ParentInventory, tool.OwnInventory)
        end
        eq("tool list refreshed", arm.swappable.linkedItems, nil)
        eq("one upgrade line", count_logged("added flashlight; the new modes are ready."), 1)
        eq("done", UAP.candidate_count(), 0)
        eq("the other hand untouched", wearer.Inventory.limbs.LeftHand, nil)
    end)

    test(case.id .. " saved worn in the bare hand gets the flashlight; the hand stays bare", function()
        local UAP = load_mod()
        local arm, tool = new_arm(case)
        local wearer = new_character()
        wear(wearer, arm, "Left")
        UAP.scan()
        tick(2.1)
        eq("no stow", world.stow_calls, 0)
        flush()
        tick(1.0)
        eq("two tools in mode order", slot_ids(arm), case.tool .. "," .. FLASH)
        eq("the same weapon", arm.OwnInventory.slots[1], tool)
        eq("the hand stays bare", wearer.Inventory.limbs.LeftHand, nil)
        eq("done", UAP.candidate_count(), 0)
    end)

    test(case.id .. " with one tool slot (another mod's one-tool arm active) is left alone", function()
        local UAP = load_mod()
        local arm, tool, content = new_arm(case, 1)
        put_in(new_cabinet(), arm)
        UAP.scan()
        tick(5)
        eq("nothing queued", #world.queue, 0)
        eq("one line", count_logged(case.id .. " #" .. arm.ID .. ": has 1 tool slots, not 2; another mod's version"
            .. " of the arm is active, so it is left as it is."), 1)
        eq("the arm untouched", slot_ids(arm), case.tool)
        eq("the same weapon", arm.OwnInventory.slots[1], tool)
        if content then eq("what the weapon holds is untouched", tool.OwnInventory.slots[1], content) end
        eq("the tool list untouched", arm.swappable.linkedItems and arm.swappable.linkedItems[1], tool)
        eq("dropped", UAP.candidate_count(), 0)
    end)

    test(case.id .. " with both tools is left alone", function()
        local UAP = load_mod()
        local arm = new_arm(case)
        put_in(arm.OwnInventory, new_item(FLASH), 2)
        arm.swappable.linkedItems = { arm.OwnInventory.slots[1], arm.OwnInventory.slots[2] }
        put_in(new_cabinet(), arm)
        UAP.scan()
        tick(5)
        eq("nothing queued", #world.queue, 0)
        eq("no line", count_logged("ProstheticsPlus"), 0)
        eq("dropped", UAP.candidate_count(), 0)
    end)
end

-- Auto hand (Lua/autohand.lua) on the DLC arms, as tests/lua/utility_arm.lua drives it on the Diver's and
-- Security arms: Patch A's After-patch on Pickable.OnPicked and Patch B's Before-patch on
-- CharacterInventory.AttemptToFreeHandsFor are called as LuaCs would call them, and the switch-back by
-- its think hook (AH.update).

local CRATE_SLOTS = { SLOT.RightHand + SLOT.LeftHand } -- metalcrate: slots="RightHand+LeftHand"
local ONE_HANDED = { 1, SLOT.RightHand, SLOT.LeftHand } -- Any, RightHand, LeftHand

local function find_case(id)
    for _, case in ipairs(ARMS) do
        if case.id == id then return case end
    end
end

-- A player in single player wearing an upgraded arm (weapon in slot 1, flashlight in slot 2) on the right
-- with its weapon out, and auto hand installed as Lua/Autorun/init.lua does outside a multiplayer client.
local function setup_auto_hand(case)
    local UAP = load_mod()
    UAP.AutoHand.install(false)
    local arm, tool, content = new_arm(case)
    put_in(arm.OwnInventory, new_item(FLASH), 2)
    local wearer = new_character()
    wear(wearer, arm, "Right")
    hold(wearer, tool, "Right")
    world.controlled = wearer
    world.pick_calls = 0
    return UAP, wearer, arm, tool, content
end

-- An item on the floor whose Pickable allows `slots`. Its OnPicked fills every hand one slot entry needs
-- when they are all free (vanilla), then runs Patch A's After-patch, whose value, when it returns one,
-- replaces the result (LuaPatcherService.cs:550-580).
local function new_pickup(id, slots)
    local item = new_item(id)
    local pickable = { Name = "Pickable", Item = item, AllowedSlots = slots }
    function pickable.OnPicked(picker, pick_stack, play_sound)
        world.pick_calls = world.pick_calls + 1
        local limbs, result = picker.Inventory.limbs, false
        for _, slot in ipairs(slots) do
            local hands = {}
            for _, hand in ipairs({ "RightHand", "LeftHand" }) do
                if math.floor(slot / SLOT[hand]) % 2 == 1 then hands[#hands + 1] = hand end
            end
            local free = #hands > 0
            for _, hand in ipairs(hands) do free = free and limbs[hand] == nil end
            if free then
                for _, hand in ipairs(hands) do limbs[hand] = item end
                item.ParentInventory = picker.Inventory
                result = true
                break
            end
        end
        local replaced = ProstheticsPlus.AutoHand.on_picked(pickable, {
            OriginalReturnValue = result, picker = picker, pickDroppedStack = pick_stack, playSound = play_sound,
        })
        if replaced ~= nil then return replaced end
        return result
    end
    item.components[1] = pickable
    return item, pickable
end

-- Runs auto hand's think hook for `seconds`, in frames of 0.1 s.
local function hand_tick(seconds)
    for _ = 1, math.floor(seconds * 10 + 0.5) do ProstheticsPlus.AutoHand.update(0.1) end
end

local function pending_switch_backs()
    local n = 0
    for _ in pairs(ProstheticsPlus.AutoHand.pending) do n = n + 1 end
    return n
end

-- A drag of `item` onto the wearer's `side` hand slot, which holds an item: the client first calls
-- AttemptToFreeHandsFor(item, false) (Inventory.cs:1476-1480; Patch B runs before it), then, the slot
-- still taken, combines the item into what is held there when that takes it and has room
-- (Inventory.cs:633-643 -> ItemContainer.Combine). Returns true when the item went in.
local function drag_onto_hand(wearer, item, side)
    ProstheticsPlus.AutoHand.on_free_hands(wearer.Inventory, { itemToEquip = item, force = false })
    local held = wearer.Inventory.limbs[side .. "Hand"]
    if held == nil or held.OwnInventory == nil or held.OwnInventory.Container == nil then return false end
    if not held.OwnInventory.Container.CanBeContained(item) or first_free(held.OwnInventory) == nil then
        return false
    end
    put_in(held.OwnInventory, item)
    return true
end

for _, id in ipairs({ "flamerarmprosthetic", "armbladeprosthetic" }) do
    local case = find_case(id)
    test(id .. ": a crate picked with the weapon out stows it, and it comes back once the crate is put down", function()
        local _, wearer, arm, tool = setup_auto_hand(case)
        local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        eq("the pickup succeeds", pickable.OnPicked(wearer, false, true), true)
        eq("tried twice (original and retry)", world.pick_calls, 2)
        eq("stowed once", world.stow_calls, 1)
        check("the crate is in both hands", wearer.Inventory.limbs.RightHand == crate
            and wearer.Inventory.limbs.LeftHand == crate)
        eq("the weapon is inside the arm", slot_ids(arm), case.tool .. "," .. FLASH)
        eq("one switch-back pending", pending_switch_backs(), 1)
        hand_tick(1)
        eq("still carrying: no switch-back", wearer.Inventory.limbs.RightHand, crate)
        detach(crate)
        hand_tick(0.3)
        eq("the weapon is back in the arm's hand", wearer.Inventory.limbs.RightHand, tool)
        eq("the flashlight stays in the arm", slot_ids(arm), "-," .. FLASH)
        eq("nothing pending", pending_switch_backs(), 0)
    end)
end

for _, id in ipairs({ "flamerarmprosthetic", "prosthetichmgarm" }) do
    local case = find_case(id)
    test(id .. ": Patch B: " .. case.content .. " dragged onto the held weapon goes in; the weapon stays out", function()
        local _, wearer, _, tool, content = setup_auto_hand(case)
        detach(content) -- spent: the weapon's slot is empty
        local refill = new_item(case.content)
        refill.components[1] = { Name = "Pickable", AllowedSlots = ONE_HANDED }
        eq("it goes into the weapon", drag_onto_hand(wearer, refill, "Right"), true)
        eq("no stow", world.stow_calls, 0)
        eq("the weapon stays in the hand", wearer.Inventory.limbs.RightHand, tool)
        eq("in the weapon", tool.OwnInventory.slots[1], refill)
        local wrench = new_item("wrench")
        wrench.components[1] = { Name = "Pickable", AllowedSlots = ONE_HANDED }
        eq("a wrench does not go in", drag_onto_hand(wearer, wrench, "Right"), false)
        eq("a wrench the weapon cannot take stows it", world.stow_calls, 1)
        eq("stowed", wearer.Inventory.limbs.RightHand, nil)
    end)
end

-- Runner ----------------------------------------------------------------------------------------------

for _, t in ipairs(tests) do
    current = t.name
    local ok, err = xpcall(t.fn, debug.traceback)
    print = real_print
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. current .. "] " .. tostring(err))
    end
end

for _, name in ipairs(stub_globals) do _G[name] = nil end
return passed, failed
