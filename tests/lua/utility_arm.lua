-- Unit tests for the upgrade step and auto hand (utility, medic and Diver's arms): one suite of
-- tests/run_tests.lua, run on a plain Lua interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/Autorun/init.lua (which loads Lua/core.lua, Lua/autohand.lua and Lua/saw.lua)
-- against stub game globals. The shared tool wheel steps aside here (ArmWheel is preset to a newer
-- version, by its own contract), so it cannot register SwappableProsthetic or open linkedItems for
-- core; tests/lua/medic_arm.lua and tests/lua/bundle.lua test it. Saw surgery registers its own think
-- on a client; tick() runs only this suite's hooks, by name. The stubs model the shapes the code
-- relies on, as LuaCs/MoonSharp hand them to Lua:
--   * Item.ItemList, Item.Components and Pickable.AllowedSlots arrive as fresh 1-based table copies
--     (MoonSharp ClrToScriptConversions: IList -> table).
--   * InvSlotType values are numbers (LuaCs DefaultLuaRegistrar skips enums; MoonSharp sends
--     unregistered enums as numbers): RightHand 2, LeftHand 4, the prosthetic slots 1024 and 2048
--     (CharacterInventory.cs:13-17). AutoHand.slot_has_hand is also tested on flag-name text.
--   * An arm's OwnInventory has Capacity, GetItemAt(index) with 0-based slot indexes
--     (Inventory.cs:456), Contains, ForceRemoveFromSlot / ForceToSlot (Inventory.cs:1129-1147,
--     which refuse nothing, so the stub checks the target slot is free) and CreateNetworkEvent.
--   * A character's inventory has IsInLimbSlot, GetItemInLimbSlot and FindLimbSlot by InvSlotType,
--     the 10-argument index overload of TryPutItem (CharacterInventory.cs:689), and
--     AttemptToFreeHandsFor(item, force), which with force moves every worn arm's tool from its hand
--     to the arm's first free slot (SwappableProsthetic.AttemptToFreeHands -> ResetMode), unless the
--     test marks that arm stuck. Both TryPutItem stand-ins run their patches (call_patched):
--       - the index overload is a documented mirror of CharacterInventory.cs:689-739 for the hand
--         slots: a stuck item (an arm's tool in a hand) is refused; a slot that holds an item is
--         refused (base.TryPutItem's swap or combine is not mirrored: no test swaps or combines);
--         otherwise every hand of the item's slot entries that name this hand must be free, and the
--         item goes into those hands. An item without Pickables (an arm's tool) names just this hand.
--       - TryPutItemWithAutoEquipCheck(item, user, allowedSlots[, createNetworkEvent]) is a documented
--         mirror of CharacterInventory.cs:433-495 and 497-687 for the slots the tests use: a free Any
--         slot first when both the list and the item allow Any; then each slot entry, entries whose
--         hands are all free first, where a held item in a needed hand is moved to an Any slot when it
--         is not stuck and the Any slots are not full (that happens even when another needed hand
--         refuses, as in the game's loop, :595-619), else the entry is refused. `allowedSlots` that is
--         not a table (Item.AllowedSlots, a HashSet) stands for the item's own slots. Not mirrored: the
--         drop of an item that allows dropping on swap (:465-477; arm tools do not), the wearable check
--         (:440-447) and the severed-hand skip (:583-594).
--       - IsAnySlotAvailable(item) is true when the item has an Any slot entry and the character's Any
--         slots are not full (CharacterInventory.CanBePutInSlot keeps other items out, :360-364).
--     An item is interactable unless the test marks it, and an inventory is unlocked unless marked.
--   * Entity.Spawner.AddItemToSpawnQueue records its calls and insists on all 8 arguments
--     (EntitySpawner.cs:319); flush() then puts each tool in the first free slot, as
--     ItemSpawnInfo.Spawn -> Inventory.TryPutItem does (EntitySpawner.cs:68-100).
--   * SwappableProsthetic.linkedItems is private: reading or writing it raises until
--     LuaUserData.MakeFieldAccessible has been called for it. It is a table (a CLR list copy) or nil.
--     MakeMethodAccessible is there too, as in LuaCs (the weapon mount's install calls it).
--   * Hook.Patch: Before callbacks run before the original, After callbacks after it with
--     ptable.OriginalReturnValue; a callback that returns any value (even nil) replaces the result,
--     one that returns nothing does not (LuaPatcherService: DynValue.IsVoid check). Calling a patched
--     stub method from Lua runs its patches again, as the Harmony-patched method does.

local mod_dir = assert((...), "run through tests/run_tests.lua")
local init_path = mod_dir .. "/Lua/Autorun/init.lua"

local CUTTER, CROWBAR = "utilityarm_plasmacutter", "utilityarm_crowbar"
local ORIGINALS = { "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool" }
local FLASH = "armflashlight"
-- An arm saved by the version before the flashlight: five tools.
local ALL_FIVE = { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER, CROWBAR }
local ALL_SIX = { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER, CROWBAR, FLASH }
local SIX_IN_ORDER = table.concat(ALL_SIX, ",")
-- What an old three-tool arm is given, in mode order.
local NEW3 = CUTTER .. "," .. CROWBAR .. "," .. FLASH
local TOOL_SET = {}
for _, tool in ipairs(ALL_SIX) do TOOL_SET[tool] = true end

local SLOT = {
    None = 0, Any = 1, RightHand = 2, LeftHand = 4, OuterClothes = 32,
    RightHandProsthetic = 1024, LeftHandProsthetic = 2048,
}
local SLOT_NAME = {}
for name, value in pairs(SLOT) do SLOT_NAME[value] = name end
local HAND_INDEX = { RightHand = 5, LeftHand = 6 } -- what FindLimbSlot returns for the hands
local PICKED = "Barotrauma.Items.Components.Pickable.OnPicked"
local FREE_HANDS = "Barotrauma.CharacterInventory.AttemptToFreeHandsFor"
local TAKE = "Barotrauma.CharacterInventory.TryPutItemWithAutoEquipCheck"
local PUT = "Barotrauma.CharacterInventory.TryPutItem"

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

-- Stub world ----------------------------------------------------------------------------------------

local world
local next_id

local function copy(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function count(...) return select("#", ...), ... end

local function fire(event, ...)
    for _, fn in pairs(world.hooks[event] or {}) do fn(...) end
end

local function new_item(identifier, tags)
    next_id = next_id + 1
    local item = { ID = next_id, Prefab = { Identifier = identifier }, Removed = false, Tags = tags or "" }
    item.IsInteractable = function(character, hidden)
        check("IsInteractable gets a character and allowHiddenItems", character ~= nil and hidden == false)
        return item.not_interactable ~= true
    end
    world.items[#world.items + 1] = item
    return item
end

local function linked(n)
    local list = {}
    for i = 1, n do list[i] = "tool " .. i end
    return list
end

-- Runs a patched stub method: Before patches, the original, then After patches (see the header).
local function call_patched(key, instance, ptable, original)
    local patch = world.patches[key] or {}
    if patch.Before then
        local n = count(patch.Before(instance, ptable))
        eq("a Before patch returns nothing", n, 0)
    end
    local result = original(ptable)
    if patch.After then
        ptable.OriginalReturnValue = result
        local n, value = count(patch.After(instance, ptable))
        if n > 0 then
            world.replaced = world.replaced + 1
            result = value
        end
    end
    return result
end

local function first_free(inventory)
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == nil then return i end
    end
    return nil
end

-- Takes an item out of whatever stub inventory holds it.
local function detach(item)
    local inventory = item.ParentInventory
    if inventory == nil then return end
    if inventory.slots then
        for i = 1, inventory.Capacity do
            if inventory.slots[i] == item then inventory.slots[i] = nil end
        end
    end
    if inventory.limbs then
        for name, held in pairs(inventory.limbs) do
            if held == item then inventory.limbs[name] = nil end
        end
    end
    item.ParentInventory = nil
end

local function is_tool(item)
    return item ~= nil and TOOL_SET[item.Prefab.Identifier] == true
end

-- An item a swappable prosthetic keeps in the hand (CanBeUnheld false): an arm's tool or an arm blade.
local function is_stuck(item)
    return item ~= nil and (is_tool(item) or item.stuck == true)
end

-- SwappableProsthetic.ResetMode in the stub: the prosthetic's item in its own hand goes back to its
-- first free slot, unless the test marks the prosthetic stuck (ForceMode).
local function reset_mode(arm)
    local wearer_inventory = arm.ParentInventory
    if arm.stuck or wearer_inventory == nil or wearer_inventory.limbs == nil then return end
    local limbs = wearer_inventory.limbs
    for _, side in ipairs({ "Left", "Right" }) do
        local held = limbs[side .. "Hand"]
        if limbs[side .. "HandProsthetic"] == arm and is_stuck(held) then
            local free = first_free(arm.OwnInventory)
            if free then
                limbs[side .. "Hand"] = nil
                arm.OwnInventory.slots[free] = held
                held.ParentInventory = arm.OwnInventory
            end
        end
    end
end

-- SwappableProsthetic stand-in whose private linkedItems can be used only once it is accessible, and
-- whose public AttemptToFreeHands(item, force) (SwappableProsthetic.cs:313-324) is reachable only
-- once the internal type is registered; forced, it runs reset_mode.
local function new_swappable(list, arm)
    local raw = { Name = "SwappableProsthetic", linkedItems = list }
    raw.AttemptToFreeHands = function(...)
        local n = select("#", ...)
        check("AttemptToFreeHands gets 2 arguments", n == 2, "got " .. n)
        if not world.registered["Barotrauma.SwappableProsthetic"] then
            error("cannot call AttemptToFreeHands on an unregistered type")
        end
        local item, force = ...
        check("AttemptToFreeHands gets an item", item ~= nil)
        world.stow_calls = world.stow_calls + 1
        if world.free_hands_throws then error("free hands broke") end
        if force == true then reset_mode(arm) end
    end
    local function guard()
        if not world.accessible["Barotrauma.SwappableProsthetic.linkedItems"] then
            error("Cannot access field linkedItems")
        end
    end
    return setmetatable({}, {
        __index = function(_, key)
            if key == "linkedItems" then guard() end
            return raw[key]
        end,
        __newindex = function(_, key, value)
            if key == "linkedItems" then guard() end
            raw[key] = value
        end,
    }), raw
end

-- A utility arm whose slots hold the given tool identifiers (nil or false = empty slot). Its cached
-- tool list (opts.linked, false for none) defaults to one entry per tool given, nil when empty.
-- opts.components: more components, between the ItemContainer and the SwappableProsthetic.
local function new_arm(identifier, tools, opts)
    opts = opts or {}
    local arm = new_item(identifier or "utilityarmprosthetic")
    local slots = {}
    local inventory = { Capacity = opts.capacity or 6, slots = slots, Owner = arm }
    inventory.GetItemAt = function(index)
        check("GetItemAt index is a number", type(index) == "number")
        return slots[index + 1]
    end
    inventory.Contains = function(item)
        for i = 1, inventory.Capacity do
            if slots[i] == item then return true end
        end
        return false
    end
    inventory.ForceRemoveFromSlot = function(item, index)
        check("ForceRemoveFromSlot finds the item in that slot", slots[index + 1] == item)
        slots[index + 1] = nil
        world.force_moves = world.force_moves + 1
    end
    inventory.ForceToSlot = function(item, index)
        check("ForceToSlot target slot " .. index .. " is free", slots[index + 1] == nil)
        slots[index + 1] = item
        item.ParentInventory = inventory
    end
    inventory.CreateNetworkEvent = function() world.net_events = world.net_events + 1 end
    local given = 0
    for i = 1, inventory.Capacity do
        if tools and tools[i] then
            slots[i] = new_item(tools[i])
            slots[i].ParentInventory = inventory
            given = given + 1
        end
    end
    arm.OwnInventory = inventory
    local list = opts.linked
    if list == nil and given > 0 then list = linked(given) end
    if list == false then list = nil end
    local swappable, raw = new_swappable(list, arm)
    arm.swappable = raw
    local components = { { Name = "Wearable" }, { Name = "Wearable" }, { Name = "ItemContainer" } }
    for _, extra in ipairs(opts.components or {}) do components[#components + 1] = extra end
    if not opts.no_swappable then components[#components + 1] = swappable end
    setmetatable(arm, { __index = function(_, key) if key == "Components" then return copy(components) end end })
    arm.Components = nil
    return arm
end

-- The slot entries of an item's Pickable stand-ins (each component's AllowedSlots list).
local function pickable_slots(item)
    local out = {}
    for _, component in ipairs(rawget(item, "Components") or {}) do
        for _, slot in ipairs(component.AllowedSlots or {}) do out[#out + 1] = slot end
    end
    return out
end

local function has_slot(slots, wanted)
    for _, slot in ipairs(slots) do
        if slot == wanted then return true end
    end
    return false
end

-- The hands a slot entry names, right first.
local function hands_of(slot)
    local hands = {}
    for _, hand in ipairs({ "RightHand", "LeftHand" }) do
        if math.floor(slot / SLOT[hand]) % 2 == 1 then hands[#hands + 1] = hand end
    end
    return hands
end

-- A character with a CharacterInventory stand-in (see the header).
local function new_character(opts)
    opts = opts or {}
    next_id = next_id + 1
    local character = {
        ID = next_id, IsPlayer = opts.player ~= false, IsBot = opts.bot == true, IsRemotePlayer = false,
        IsDead = false, Removed = false, any_full = opts.any_full == true,
    }
    local limbs = {}
    local inventory = { Owner = character, limbs = limbs }
    inventory.IsInLimbSlot = function(item, slot)
        return item ~= nil and limbs[SLOT_NAME[slot]] == item
    end
    inventory.GetItemInLimbSlot = function(slot) return limbs[SLOT_NAME[slot]] end
    inventory.FindLimbSlot = function(slot) return HAND_INDEX[SLOT_NAME[slot]] or -1 end
    inventory.IsAnySlotAvailable = function(item)
        return has_slot(pickable_slots(item), SLOT.Any) and not character.any_full
    end
    local function place(item, hands)
        detach(item)
        for _, hand in ipairs(hands) do limbs[hand] = item end
        item.ParentInventory = inventory
    end
    local function to_any(item)
        detach(item)
        item.ParentInventory = inventory
    end
    -- The index overload (see the header). Outside a test's drag (world.dragging) only auto hand calls
    -- it, to put a tool back or to retry a take: never swapping or combining, always for the wearer.
    inventory.TryPutItem = function(...)
        local n = select("#", ...)
        check("TryPutItem gets all 10 arguments", n == 10, "got " .. n)
        local item, index, allow_swapping, allow_combine, user, network, ignore_condition, trigger, ignore_stuck,
            replace_limb = ...
        if not world.dragging then
            check("TryPutItem without swapping or combining", allow_swapping == false and allow_combine == false)
            check("TryPutItem user is the wearer", user == character)
        end
        local ptable = {
            item = item, index = index, allowSwapping = allow_swapping, allowCombine = allow_combine, user = user,
            createNetworkEvent = network, ignoreCondition = ignore_condition, triggerOnInsertedEffects = trigger,
            ignoreStuckInHand = ignore_stuck, allowReplacingIntactLimb = replace_limb,
        }
        return call_patched(PUT, inventory, ptable, function()
            world.put_backs = world.put_backs + 1
            local hand = nil
            for name, i in pairs(HAND_INDEX) do
                if i == index then hand = name end
            end
            if world.put_fails or world.refused == item or hand == nil or limbs[hand] ~= nil then return false end
            local slots = pickable_slots(item)
            if #slots == 0 then
                place(item, { hand })
                return true
            end
            local target = nil
            for _, slot in ipairs(slots) do
                local hands = hands_of(slot)
                if has_slot(hands, hand) then
                    for _, other in ipairs(hands) do
                        if limbs[other] ~= nil and limbs[other] ~= item then return false end
                    end
                    target = hands
                end
            end
            if target == nil then return false end
            place(item, target)
            return true
        end)
    end
    -- TryPutItemWithAutoEquipCheck (see the header).
    inventory.TryPutItemWithAutoEquipCheck = function(...)
        local n = select("#", ...)
        check("TryPutItemWithAutoEquipCheck gets 3 or 4 arguments", n == 3 or n == 4, "got " .. n)
        local item, user, allowed, network = ...
        local ptable = { item = item, user = user, allowedSlots = allowed, createNetworkEvent = network ~= false }
        return call_patched(TAKE, inventory, ptable, function()
            world.take_calls = world.take_calls + 1
            local slots = type(allowed) == "table" and allowed or pickable_slots(item)
            if has_slot(slots, SLOT.Any) and has_slot(pickable_slots(item), SLOT.Any) and not character.any_full then
                to_any(item)
                return true
            end
            local function all_free(slot)
                for _, hand in ipairs(hands_of(slot)) do
                    if limbs[hand] ~= nil then return false end
                end
                return true
            end
            local ordered = {}
            for _, slot in ipairs(slots) do
                if slot ~= SLOT.Any and all_free(slot) then ordered[#ordered + 1] = slot end
            end
            for _, slot in ipairs(slots) do
                if slot ~= SLOT.Any and not all_free(slot) then ordered[#ordered + 1] = slot end
            end
            for _, slot in ipairs(ordered) do
                local hands = hands_of(slot)
                if #hands == 0 then
                    if limbs[SLOT_NAME[slot]] == nil then
                        place(item, { SLOT_NAME[slot] })
                        return true
                    end
                else
                    local free = true
                    for _, hand in ipairs(hands) do
                        local held = limbs[hand]
                        if held ~= nil and held ~= item then
                            if is_stuck(held) or character.any_full then free = false else to_any(held) end
                        end
                    end
                    if free then
                        place(item, hands)
                        return true
                    end
                end
            end
            return false
        end)
    end
    inventory.AttemptToFreeHandsFor = function(...)
        local n = select("#", ...)
        check("AttemptToFreeHandsFor gets 2 arguments", n == 2, "got " .. n)
        local item, force = ...
        return call_patched(FREE_HANDS, inventory, { itemToEquip = item, force = force }, function(ptable)
            world.free_hands_calls = world.free_hands_calls + 1
            if world.free_hands_throws then error("free hands broke") end
            if ptable.force ~= true then return end
            -- Every worn item's AttemptToFreeHands runs (CharacterInventory.cs:333-343): every
            -- swappable prosthetic stows, utility arm or not.
            for _, side in ipairs({ "Left", "Right" }) do
                local arm = limbs[side .. "HandProsthetic"]
                if arm and arm.OwnInventory then reset_mode(arm) end
            end
        end)
    end
    character.Inventory = inventory
    return character
end

local function wear(character, arm, side)
    character.Inventory.limbs[side .. "HandProsthetic"] = arm
    arm.ParentInventory = character.Inventory
end

local function take_off(character, arm, side)
    character.Inventory.limbs[side .. "HandProsthetic"] = nil
    arm.ParentInventory = nil
end

-- The wearer switches the arm to the tool in `slot`: it moves to the arm's hand.
local function hold(character, arm, slot, side)
    local tool = arm.OwnInventory.slots[slot]
    arm.OwnInventory.slots[slot] = nil
    character.Inventory.limbs[side .. "Hand"] = tool
    tool.ParentInventory = character.Inventory
    return tool
end

-- The wearer switches the arm back to the bare hand: the tool goes to the first free slot (SetMode).
local function bare_hand(character, arm, side)
    local tool = character.Inventory.limbs[side .. "Hand"]
    character.Inventory.limbs[side .. "Hand"] = nil
    local free = first_free(arm.OwnInventory)
    arm.OwnInventory.slots[free] = tool
    tool.ParentInventory = arm.OwnInventory
end

local function in_hand(character, side)
    local item = character.Inventory.limbs[side .. "Hand"]
    return item and item.Prefab.Identifier or "-"
end

-- Picking in the stub: an Any slot unless the character's are full, else every hand the slot names
-- must be free (CharacterInventory.TryPutItem, which cannot move a tool that cannot be unheld).
local function stub_pick(item, slots, picker)
    local limbs = picker.Inventory.limbs
    for _, slot in ipairs(slots) do
        if slot == SLOT.Any then
            if not picker.any_full then
                item.ParentInventory = picker.Inventory
                return true
            end
        else
            local hands = {}
            for _, hand in ipairs({ "RightHand", "LeftHand" }) do
                if math.floor(slot / SLOT[hand]) % 2 == 1 then hands[#hands + 1] = hand end
            end
            if #hands > 0 then
                local free = true
                for _, hand in ipairs(hands) do
                    if limbs[hand] ~= nil then free = false end
                end
                if free then
                    for _, hand in ipairs(hands) do limbs[hand] = item end
                    item.ParentInventory = picker.Inventory
                    return true
                end
            elseif limbs[SLOT_NAME[slot]] == nil then
                limbs[SLOT_NAME[slot]] = item
                item.ParentInventory = picker.Inventory
                return true
            end
        end
    end
    return false
end

-- An item on the floor with a Holdable (a Pickable) allowed in `slots`.
local function new_pickup(identifier, slots, tags)
    local item = new_item(identifier, tags)
    local pickable = { Name = "Holdable", Item = item, AllowedSlots = slots }
    pickable.OnPicked = function(...)
        local n = select("#", ...)
        check("OnPicked gets 3 arguments", n == 3, "got " .. n)
        local picker, pick_stack, play_sound = ...
        world.pick_calls = world.pick_calls + 1
        return call_patched(PICKED, pickable, { picker = picker, pickDroppedStack = pick_stack, playSound = play_sound },
            function() return stub_pick(item, slots, picker) end)
    end
    item.Components = { { Name = "LightComponent" }, pickable }
    return item, pickable
end

-- Holdable.OnPicked(picker) -> base.OnPicked(picker) -> OnPicked(picker, true) (Pickable.cs:148-150).
local function pick(character, pickable)
    return pickable.OnPicked(character, true, true)
end

local function put_down(item) detach(item) end

local CRATE_SLOTS = { SLOT.RightHand + SLOT.LeftHand } -- metalcrate: slots="RightHand+LeftHand"
local ONE_HANDED = { SLOT.Any, SLOT.RightHand, SLOT.LeftHand }

local function slot_ids(arm)
    local out = {}
    for i = 1, arm.OwnInventory.Capacity do
        local item = arm.OwnInventory.slots[i]
        out[i] = item and item.Prefab.Identifier or "-"
    end
    return table.concat(out, ",")
end

-- Moves a tool out of an unworn arm (it is nowhere) or back into its slot.
local function take_out(arm, slot)
    local item = arm.OwnInventory.slots[slot]
    arm.OwnInventory.slots[slot] = nil
    return item
end

local function put_back(arm, slot, item)
    arm.OwnInventory.slots[slot] = item
    item.ParentInventory = arm.OwnInventory
end

-- Runs the spawn queue: each tool goes to the first free slot of its inventory (and fires
-- item.created, as the Item constructor does). `skip` names an identifier that never lands.
local function flush(skip)
    local queue = world.queue
    world.queue = {}
    for _, entry in ipairs(queue) do
        local inventory = entry.inventory
        local free = first_free(inventory)
        if free and entry.prefab.Identifier ~= skip then
            local item = new_item(entry.prefab.Identifier)
            inventory.slots[free] = item
            item.ParentInventory = inventory
            fire("item.created", item)
        end
    end
end

local stub_globals = {
    "CLIENT", "SERVER", "Game", "Hook", "Item", "ItemPrefab", "Entity", "InvSlotType", "LuaUserData", "Character",
    "ArmWheel",
}

-- The weapon mount's patches on a method named alone (Lua/mount.lua: the only methods of their names).
local BY_NAME_PATCHES = {
    ["ProstheticsPlus.mountSellable"] = true, ["ProstheticsPlus.mountListBefore"] = true,
    ["ProstheticsPlus.mountListAfter"] = true, ["ProstheticsPlus.qualitySellable"] = true,
    ["ProstheticsPlus.qualitySaveAndQuit"] = true, -- arm quality's Save & Quit restore (Lua/quality.lua)
    ["ProstheticsPlus.takeItem"] = true, -- auto hand's Patch C on TryPutItemWithAutoEquipCheck
    -- the arm battery's baton hit (Lua/battery.lua): the private MeleeWeapon.HandleImpact, the only one
    ["ProstheticsPlus.batteryHitBefore"] = true, ["ProstheticsPlus.batteryHitAfter"] = true,
}

local function install_stubs(opts)
    opts = opts or {}
    next_id = 100
    world = {
        hooks = {}, printed = {}, items = {}, queue = {}, calls = {}, accessible = {}, registered = {},
        patches = {}, patch_ids = {}, round_started = opts.round_started ~= false,
        force_moves = 0, net_events = 0, put_backs = 0, free_hands_calls = 0, pick_calls = 0, replaced = 0,
        stow_calls = 0, take_calls = 0, dragging = false, refused = nil,
        controlled = nil,
    }
    CLIENT = opts.client ~= false
    SERVER = opts.server == true
    Game = setmetatable({ IsMultiplayer = opts.multiplayer == true }, {
        __index = function(_, key) if key == "RoundStarted" then return world.round_started end end,
    })
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            if opts.add_fails == event then error("hook " .. event .. " refused") end
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(...)
            local n = select("#", ...)
            local identifier, class_name, method, params, callback, hook_type = ...
            if BY_NAME_PATCHES[identifier] then
                -- Hook.Patch(identifier, class, method, callback, type): a method named without its parameters
                check("Hook.Patch by name gets identifier, class, method, callback, type", n == 5, "got " .. n)
                params, callback, hook_type = {}, params, callback
            else
                check("Hook.Patch gets identifier, class, method, parameter types, callback, type", n == 6, "got " .. n)
            end
            local key = class_name .. "." .. method
            if opts.patch_fails == key then
                error("method '" .. method .. "' not found in class '" .. class_name .. "'")
            end
            world.patches[key] = world.patches[key] or {}
            world.patches[key][hook_type] = callback
            world.patch_ids[#world.patch_ids + 1] = identifier .. "=" .. key .. ":" .. hook_type
                .. "(" .. table.concat(params, ",") .. ")"
        end,
    }
    Item = setmetatable({}, { __index = function(_, key) if key == "ItemList" then return copy(world.items) end end })
    ItemPrefab = {
        GetItemPrefab = function(identifier)
            if opts.missing_prefab == identifier then return nil end
            return { Identifier = identifier }
        end,
    }
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    Character = setmetatable({}, {
        __index = function(_, key) if key == "Controlled" then return world.controlled end end,
    })
    Entity = {}
    Entity.Spawner = {
            AddItemToSpawnQueue = function(...)
                local n = select("#", ...)
                local prefab, inventory, condition, quality, on_spawned, if_full, ignore_limbs, slot = ...
                check("AddItemToSpawnQueue gets all 8 arguments", n == 8, "got " .. n)
                check("condition, quality and onSpawned are nil", condition == nil and quality == nil and on_spawned == nil)
                eq("spawnIfInventoryFull", if_full, false)
                eq("ignoreLimbSlots", ignore_limbs, false)
                eq("slot", slot, SLOT.None)
                world.calls[#world.calls + 1] = { id = prefab.Identifier, inventory = inventory }
                if opts.queue_fails then error("spawn queue refused") end
                world.queue[#world.queue + 1] = { prefab = prefab, inventory = inventory }
            end,
    }
    if opts.no_spawner then Entity.Spawner = nil end
    LuaUserData = {
        RegisterType = function(name)
            if opts.register_fails then error("type not found: " .. name) end
            world.registered[name] = true
            return { name = name }
        end,
        MakeFieldAccessible = function(descriptor, field)
            world.accessible[descriptor.name .. "." .. field] = true
        end,
        MakeMethodAccessible = function(descriptor, method)
            world.accessible[descriptor.name .. "." .. method] = true
        end,
        MakePropertyAccessible = function(descriptor, property)
            world.accessible[descriptor.name .. "." .. property] = true
        end,
    }
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        world.printed[#world.printed + 1] = table.concat(parts, " ")
    end
end

-- Loads the mod; `opts.setup` runs after the stubs exist and before init.lua (to place arms that
-- already exist when the script loads). `opts.keep_world` reloads the script into the same world.
local function load_mod(opts)
    opts = opts or {}
    if opts.keep_world then
        world.hooks = {}
        world.patches = {}
    else
        install_stubs(opts)
    end
    if opts.setup then opts.setup() end
    ProstheticsPlus = nil
    -- A newer wheel from another mod: armwheel.lua steps aside. It takes the arm light's provider
    -- (Lua/armlight.lua; tests/lua/arm_light.lua tests the light).
    ArmWheel = { VERSION = math.huge, add_light_provider = function() return true end }
    local chunk = assert(loadfile(init_path))
    chunk(mod_dir)
end

local function count_printed(fragment)
    local n = 0
    for _, line in ipairs(world.printed) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

local function printed(fragment) return count_printed(fragment) > 0 end

-- Runs the think hooks for `seconds` of game time: the upgrade pass, then the auto hand checks.
local function tick(seconds)
    local think = world.hooks.think or {}
    local steps = math.floor(seconds / 0.05 + 0.5)
    for _ = 1, steps do
        if think["ProstheticsPlus.think"] then think["ProstheticsPlus.think"](0.05) end
        if think["ProstheticsPlus.autoHandThink"] then think["ProstheticsPlus.autoHandThink"](0.05) end
    end
end

local function call_ids()
    local out = {}
    for i, call in ipairs(world.calls) do out[i] = call.id end
    return table.concat(out, ",")
end

local function candidates()
    return ProstheticsPlus.candidate_count()
end

local function pending_switch_backs()
    local n = 0
    for _ in pairs(ProstheticsPlus.AutoHand.pending) do n = n + 1 end
    return n
end

local scenarios = {}
local function scenario(name, fn) scenarios[#scenarios + 1] = { name = name, fn = fn } end

-- Upgrade scenarios -------------------------------------------------------------------------------

scenario("both arm ids are candidates, other ids are not", function()
    load_mod()
    local UAP = ProstheticsPlus
    local function item(id) return { ID = 1, Prefab = { Identifier = id } } end
    check("utilityarmprosthetic", UAP.is_arm(item("utilityarmprosthetic")))
    check("utilityarmprosthetic_damaged", UAP.is_arm(item("utilityarmprosthetic_damaged")))
    for _, id in ipairs({ "utilityarm_wrench", "utilityarm_plasmacutter", "armbladeprosthetic_crude",
        "utilityarmprosthetic2", "xutilityarmprosthetic", "" }) do
        check("not an arm: " .. id, not UAP.is_arm(item(id)))
    end
    check("nil item is not an arm", not UAP.is_arm(nil))
end)

scenario("an old arm gets exactly the cutter then the crowbar after the stable second look", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    eq("found by the load-time scan", candidates(), 1)
    tick(0.05)
    eq("nothing on first sight", #world.calls, 0)
    tick(0.5)
    eq("nothing within the second", #world.calls, 0)
    tick(0.5)
    eq("queued cutter then crowbar", call_ids(), NEW3)
    check("into the arm's own inventory", world.calls[1].inventory == arm.OwnInventory and world.calls[2].inventory == arm.OwnInventory)
    flush()
    eq("mode order kept", slot_ids(arm), SIX_IN_ORDER)
    tick(1.0)
    eq("tool list refreshed", arm.swappable.linkedItems, nil)
    check("upgrade line", printed("utilityarmprosthetic #" .. arm.ID .. ": added plasma cutter, crowbar and flashlight; the new modes are ready."))
    eq("one upgrade line", count_printed(": added "), 1)
    eq("dropped once done", candidates(), 0)
    eq("nothing reordered", world.force_moves, 0)
    tick(10)
    eq("no more queueing", #world.calls, 3)
end)

scenario("the damaged arm is upgraded the same way", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic_damaged", ORIGINALS) end })
    tick(1.1)
    eq("queued all three", call_ids(), NEW3)
    flush()
    tick(1.0)
    eq("six tools", slot_ids(arm), SIX_IN_ORDER)
    check("upgrade line names the damaged arm", printed("utilityarmprosthetic_damaged #"))
end)

scenario("two looks less than a second apart do not count as stable", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    local UAP = ProstheticsPlus
    local rec = UAP.state.arms[arm.ID]
    UAP.process(rec)
    UAP.process(rec)
    UAP.state.clock = UAP.state.clock + 0.5
    UAP.process(rec)
    eq("same state seen three times within half a second: nothing", #world.calls, 0)
    UAP.state.clock = UAP.state.clock + 0.5
    UAP.process(rec)
    eq("a second after the first look: queued", call_ids(), NEW3)
    UAP.process(rec)
    eq("a second process while pending queues nothing", #world.calls, 3)
end)

-- The arm's cached tool list as the game holds it: the tool items themselves (linkedItems), so an
-- entry can be Removed. linked(n) gives n placeholder entries that are never removed.
local function linked_tools(arm)
    local list = {}
    for i = 1, arm.OwnInventory.Capacity do
        if arm.OwnInventory.slots[i] then list[#list + 1] = arm.OwnInventory.slots[i] end
    end
    return list
end

scenario("a changed state restarts the stable second", function()
    local arm
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER })
        arm.swappable.linkedItems = linked_tools(arm)
    end })
    tick(0.05)
    local cutter = take_out(arm, 4) -- the cutter vanished between the looks: a different state
    cutter.Removed = true -- a tool outside every inventory removes itself (OnNotContained Remove)
    tick(1.0)
    eq("first look at the new state: nothing", #world.calls, 0)
    tick(1.0)
    eq("second look: both queued", call_ids(), NEW3)
end)

scenario("an unworn arm missing a DLC tool is not upgraded", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    local lost = take_out(arm, 2)
    tick(10)
    eq("nothing queued while the wrench is gone", #world.calls, 0)
    eq("one waiting line", count_printed("a tool is out of the arm"), 1)
    eq("still a candidate", candidates(), 1)
    put_back(arm, 2, lost)
    tick(2.1)
    eq("queued once the tool is back", call_ids(), NEW3)
    eq("still one waiting line", count_printed("a tool is out of the arm"), 1)
end)

scenario("a half-filled new arm is not upgraded on first sight", function()
    load_mod()
    local arm = new_arm("utilityarmprosthetic", {})
    fire("item.created", arm)
    eq("remembered from item.created", candidates(), 1)
    tick(0.05)
    eq("empty arm: nothing", #world.calls, 0)
    -- The spawn queue lands the arm's own tools one batch at a time.
    for i = 1, 3 do put_back(arm, i, new_item(ORIGINALS[i])) end
    tick(1.0)
    eq("half filled, first sight: nothing", #world.calls, 0)
    put_back(arm, 4, new_item(CUTTER))
    put_back(arm, 5, new_item(CROWBAR))
    put_back(arm, 6, new_item(FLASH))
    local built = linked(6) -- the arm's first Update builds its list from the six tools
    arm.swappable.linkedItems = built
    tick(1.0)
    eq("filled by the game: nothing queued", #world.calls, 0)
    eq("dropped", candidates(), 0)
    check("no refresh for an arm the script did not touch", arm.swappable.linkedItems == built)
    eq("no log lines about the arm", count_printed("#" .. arm.ID), 0)
end)

scenario("an arm with the crowbar and the flashlight missing gets only those two", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER }) end })
    tick(1.1)
    eq("only the crowbar and the flashlight", call_ids(), CROWBAR .. "," .. FLASH)
    flush()
    tick(1.0)
    eq("six tools", slot_ids(arm), SIX_IN_ORDER)
    check("line names only the crowbar and the flashlight", printed(": added crowbar and flashlight; "))
end)

scenario("an arm with the cutter and the flashlight missing gets them, the cutter into slot 4", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], false, CROWBAR }) end })
    tick(1.1)
    eq("the cutter and the flashlight", call_ids(), CUTTER .. "," .. FLASH)
    flush()
    eq("cutter in slot 4, flashlight in slot 6", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("an arm whose crowbar sits in slot 4 gets the cutter and the flashlight and is put in order", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CROWBAR }) end })
    tick(1.1)
    eq("the cutter and the flashlight", call_ids(), CUTTER .. "," .. FLASH)
    flush()
    eq("the cutter landed in slot 5", slot_ids(arm), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CROWBAR, CUTTER, FLASH }, ","))
    tick(1.0)
    eq("put in mode order", slot_ids(arm), SIX_IN_ORDER)
    eq("synced", world.net_events, 1)
    eq("refreshed", arm.swappable.linkedItems, nil)
end)

scenario("no second queue while a spawn is pending, and a lost spawn gives up once", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("queued", #world.calls, 3)
    tick(5)
    eq("no double queue while pending", #world.calls, 3)
    tick(6)
    eq("still no double queue", #world.calls, 3)
    eq("timeout line names both", count_printed("the added plasma cutter, crowbar and flashlight did not arrive; it is left as it is."), 1)
    eq("dropped after the timeout", candidates(), 0)
    world.queue = {}
    tick(20)
    eq("never queued again this round", #world.calls, 3)
end)

scenario("a partial spawn names what arrived and still refreshes", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    flush(CUTTER) -- only the crowbar and the flashlight land, in slots 4 and 5
    tick(11)
    eq("one timeout line naming all three", count_printed("the crowbar and flashlight arrived but the plasma cutter did not"), 1)
    eq("crowbar and flashlight moved to their own slots", slot_ids(arm),
        table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, FLASH }, ","))
    eq("refreshed", arm.swappable.linkedItems, nil)
    check("upgrade line names the crowbar and the flashlight", printed(": added crowbar and flashlight; the new modes are ready."))
    eq("dropped", candidates(), 0)
end)

scenario("the refresh waits until the wearer's tool is back in the arm", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
    end })
    tick(1.1)
    flush()
    hold(wearer, arm, 1, "Left") -- the player switched to the screwdriver before the next pass
    tick(3)
    eq("no refresh with a tool out", #arm.swappable.linkedItems, 3)
    eq("no upgrade line yet", count_printed(": added "), 0)
    eq("no waiting line for an arm already given its tools", count_printed("a tool is out"), 0)
    bare_hand(wearer, arm, "Left")
    tick(1.0)
    eq("refreshed with five inside", arm.swappable.linkedItems, nil)
    eq("one upgrade line", count_printed(": added "), 1)
    eq("still only two spawns", #world.calls, 3)
end)

scenario("a mode switch before the spawn lands is put back in mode order", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Right")
    end })
    tick(1.1)
    eq("queued", #world.calls, 3)
    hold(wearer, arm, 1, "Right") -- mode 1 in the frame before the flush frees slot 1
    flush()
    eq("cutter landed in slot 1", slot_ids(arm), table.concat({ CUTTER, ORIGINALS[2], ORIGINALS[3], CROWBAR, FLASH, "-" }, ","))
    bare_hand(wearer, arm, "Right") -- the screwdriver returns to the first free slot, 6
    eq("six tools out of order", slot_ids(arm), table.concat({ CUTTER, ORIGINALS[2], ORIGINALS[3], CROWBAR, FLASH, ORIGINALS[1] }, ","))
    tick(1.0)
    eq("mode order restored", slot_ids(arm), SIX_IN_ORDER)
    eq("four tools moved", world.force_moves, 4)
    eq("one network event", world.net_events, 1)
    eq("refreshed after the reorder", arm.swappable.linkedItems, nil)
    eq("one upgrade line", count_printed(": added plasma cutter, crowbar and flashlight; the new modes are ready."), 1)
    eq("no extra spawns", #world.calls, 3)
end)

scenario("a throwing refresh still finishes the arm and logs the failure once", function()
    local a1, a2
    load_mod({
        register_fails = true,
        setup = function()
            a1 = new_arm("utilityarmprosthetic", ORIGINALS)
            a2 = new_arm("utilityarmprosthetic_damaged", ORIGINALS)
        end,
    })
    tick(1.1)
    flush()
    tick(1.0)
    eq("both dropped as done", candidates(), 0)
    eq("failure logged once", count_printed("the new modes will appear after the next save and reload"), 1)
    check("failure line has the prefix", printed("[ProstheticsPlus] could not refresh an arm's tool list ("))
    check("failure line has the error", printed("type not found: Barotrauma.SwappableProsthetic"))
    eq("two upgrade lines", count_printed(": added plasma cutter, crowbar and flashlight; the new modes appear after the next save and reload."), 2)
    eq("six spawns", #world.calls, 6)
    tick(10)
    eq("no retry", #world.calls, 6)
    eq("arm 1 kept its six tools", slot_ids(a1), SIX_IN_ORDER)
    eq("arm 2 kept its six tools", slot_ids(a2), SIX_IN_ORDER)
end)

scenario("a throwing AddItemToSpawnQueue logs once, drops the arm and never retries", function()
    load_mod({ queue_fails = true, setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("one attempt", #world.calls, 1)
    eq("one line", count_printed("could not add utilityarm_plasmacutter: "), 1)
    check("line has the error", printed("spawn queue refused"))
    eq("dropped", candidates(), 0)
    tick(10)
    eq("no retry", #world.calls, 1)
end)

scenario("an arm without the component logs the refresh failure", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", ORIGINALS, { no_swappable = true }) end })
    tick(1.1)
    flush()
    tick(1.0)
    check("no component line", printed("the arm has no SwappableProsthetic component"))
    eq("done", candidates(), 0)
end)

scenario("the field is made accessible before it is written", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    flush()
    tick(1.0)
    check("type registered", world.registered["Barotrauma.SwappableProsthetic"] == true)
    check("field accessible", world.accessible["Barotrauma.SwappableProsthetic.linkedItems"] == true)
    eq("no failure line", count_printed("could not refresh"), 0)
end)

-- The registered patches as "identifier=class.method:kind(params)", without the weapon mount's
-- (Lua/mount.lua), arm quality's (Lua/quality.lua) and the arm in front's (Lua/armdepth.lua), whose
-- registrations per game mode tests/lua/bundle.lua pins.
local MOUNT_PATCHES = {
    ["ProstheticsPlus.mountCanPut"] = true, ["ProstheticsPlus.mountSellable"] = true,
    ["ProstheticsPlus.mountContained"] = true, ["ProstheticsPlus.mountRemoved"] = true, ["ProstheticsPlus.mountSetModeBefore"] = true,
    ["ProstheticsPlus.mountSetModeAfter"] = true, ["ProstheticsPlus.mountListBefore"] = true,
    ["ProstheticsPlus.mountListAfter"] = true, ["ProstheticsPlus.mountSlots"] = true,
    ["ProstheticsPlus.armDepthHeld"] = true,
    ["ProstheticsPlus.qualityCanPut"] = true, ["ProstheticsPlus.qualitySellable"] = true,
    ["ProstheticsPlus.qualityContained"] = true, ["ProstheticsPlus.qualityRemoved"] = true,
    ["ProstheticsPlus.qualitySaveAndQuit"] = true, ["ProstheticsPlus.qualityUse"] = true,
    ["ProstheticsPlus.batteryContained"] = true, ["ProstheticsPlus.batteryRemoved"] = true,
    ["ProstheticsPlus.batteryHitBefore"] = true, ["ProstheticsPlus.batteryHitAfter"] = true,
    ["ProstheticsPlus.batteryUseBefore"] = true, ["ProstheticsPlus.batteryUseAfter"] = true,
}
-- The arm in front's client hooks (Lua/armdepth.lua), left out of the counts below.
local DEPTH_HOOKS = {
    ["ProstheticsPlus.armDepthThink"] = true, ["ProstheticsPlus.armDepthRoundStart"] = true,
    ["ProstheticsPlus.armDepthRoundEnd"] = true, ["ProstheticsPlus.armDepthStop"] = true,
}
-- Patch B, then Patch C's two (the take by name only; the index TryPutItem by its ten parameter types).
local PATCHES_B_C = "ProstheticsPlus.freeHands=" .. FREE_HANDS .. ":Before(Barotrauma.Item,System.Boolean);"
    .. "ProstheticsPlus.takeItem=" .. TAKE .. ":After();"
    .. "ProstheticsPlus.putItem=" .. PUT .. ":After(Barotrauma.Item,System.Int32,System.Boolean,System.Boolean,"
    .. "Barotrauma.Character,System.Boolean,System.Boolean,System.Boolean,System.Boolean,System.Boolean)"

local function patches_but_mount()
    local out = {}
    for _, entry in ipairs(world.patch_ids) do
        if not MOUNT_PATCHES[entry:match("^([^=]*)=") or entry] then out[#out + 1] = entry end
    end
    return table.concat(out, ";")
end

scenario("the multiplayer-client guard queues nothing and registers only the inventory-move patch", function()
    load_mod({ client = true, multiplayer = true, setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    -- On a client the only thinks are saw surgery's (tests/lua/medic_arm.lua) and the arm in front's: none
    -- of the upgrade or auto hand.
    local others = 0
    for name in pairs(world.hooks.think or {}) do
        if name ~= "ProstheticsPlus.sawThink" and name ~= "ProstheticsPlus.qualityThink" and not DEPTH_HOOKS[name] then
            others = others + 1
        end
    end
    eq("no think hook but the saw's, arm quality's and the arm in front's", others, 0)
    local created = {}
    for name in pairs(world.hooks["item.created"] or {}) do
        if name ~= "ProstheticsPlus.mountItemCreated" and name ~= "ProstheticsPlus.qualityItemCreated" then
            created[#created + 1] = name
        end
    end
    eq("no item.created hook but the mount's and arm quality's", table.concat(created, ","), "")
    local round_end = {}
    for name in pairs(world.hooks.roundEnd or {}) do
        if not DEPTH_HOOKS[name] and name ~= "ProstheticsPlus.qualityRoundEnd" then round_end[#round_end + 1] = name end
    end
    eq("no roundEnd hook but the arm in front's and arm quality's", table.concat(round_end, ","), "")
    check("client load line", printed("multiplayer client): the server upgrades the arms."))
    check("auto hand line", printed("[ProstheticsPlus] auto hand on (multiplayer client: the server handles pickups)"))
    eq("only the inventory-move patches B and C", patches_but_mount(), PATCHES_B_C)
    eq("nothing queued", #world.calls, 0)
end)

scenario("a dedicated server (SERVER, multiplayer) runs the upgrade", function()
    load_mod({ client = false, server = true, multiplayer = true,
        setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("queued on the server", #world.calls, 3)
end)

scenario("single player (CLIENT, not SERVER) runs the upgrade and registers every patch", function()
    load_mod({ client = true, server = false, multiplayer = false,
        setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("queued in single player", #world.calls, 3)
    eq("patches A, B and C", patches_but_mount(), PATCHES_B_C .. ";"
        .. "ProstheticsPlus.picked=" .. PICKED .. ":After(Barotrauma.Character,System.Boolean,System.Boolean)")
    check("auto hand on", printed("[ProstheticsPlus] auto hand on"))
end)

scenario("roundEnd clears state and roundStart scans once", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(0.05)
    eq("candidate", candidates(), 1)
    fire("roundEnd")
    eq("no candidates after roundEnd", candidates(), 0)
    check("arms table empty", next(ProstheticsPlus.state.arms) == nil)
    fire("item.created", new_arm("utilityarmprosthetic", ORIGINALS))
    eq("item.created ignored after roundEnd", candidates(), 0)
    tick(5)
    eq("nothing queued between rounds", #world.calls, 0)
    fire("roundStart")
    eq("both arms found by the roundStart scan", candidates(), 2)
    tick(1.1)
    eq("both upgraded", #world.calls, 6)
end)

scenario("no round running at load: no scan until roundStart", function()
    load_mod({ round_started = false, setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    eq("no load-time scan", candidates(), 0)
    world.round_started = true
    fire("roundStart")
    eq("scanned at roundStart", candidates(), 1)
end)

scenario("candidates are not processed while Game.RoundStarted is false", function()
    load_mod({ round_started = false })
    fire("item.created", new_arm("utilityarmprosthetic", ORIGINALS))
    tick(5)
    eq("nothing queued while loading", #world.calls, 0)
end)

scenario("repeated hooks and scans give one candidate and one set of tools", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    fire("item.created", arm)
    fire("item.created", arm)
    ProstheticsPlus.scan()
    ProstheticsPlus.scan()
    eq("one candidate", candidates(), 1)
    tick(1.1)
    eq("one set queued", call_ids(), NEW3)
    ProstheticsPlus.scan()
    tick(3)
    eq("rescan while pending: no second set", #world.calls, 3)
    flush()
    tick(1.0)
    ProstheticsPlus.scan()
    fire("item.created", arm)
    tick(5)
    eq("full arm found again: nothing queued", #world.calls, 3)
    eq("still six tools", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("a Lua reload after the tools landed refreshes the arm quietly", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("queued", #world.calls, 3)
    flush()
    load_mod({ keep_world = true }) -- before the pass that would have refreshed it
    eq("rescanned after reload", candidates(), 1)
    eq("the old three-tool list", #arm.swappable.linkedItems, 3)
    tick(1.0)
    eq("refreshed after the reload", arm.swappable.linkedItems, nil)
    eq("no upgrade line (quiet)", count_printed(": added "), 0)
    eq("dropped", candidates(), 0)
    tick(5)
    eq("no new spawns after reload", #world.calls, 3)
    eq("six tools", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("a Lua reload while the spawn is still queued gives six tools in order, once", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(1.1)
    eq("queued", #world.calls, 3)
    load_mod({ keep_world = true }) -- the queue has not flushed yet
    tick(0.05)
    flush() -- the next frame, inside the new script's stable second
    tick(2)
    eq("no extra spawn calls", #world.calls, 3)
    eq("six tools in order", slot_ids(arm), SIX_IN_ORDER)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("dropped", candidates(), 0)
end)

scenario("a full arm whose list already has six tools is not refreshed", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ALL_SIX) end })
    local list = arm.swappable.linkedItems
    tick(2)
    check("list untouched", arm.swappable.linkedItems == list)
    eq("dropped", candidates(), 0)
end)

scenario("an arm whose tool list already has five gets nothing queued (a tool in the other hand)", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wearer = new_character({ bot = true, player = false })
        wear(wearer, arm, "Left")
        -- A bot took the cutter into the other hand: the arm's own hand is empty.
        local cutter = take_out(arm, 4)
        wearer.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = wearer.Inventory
    end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("dropped", candidates(), 0)
    eq("nothing logged about the arm", count_printed("#" .. arm.ID), 0)
end)

scenario("no item spawner: one line, the arm dropped, a stowed tool handed back", function()
    local arm, wearer
    load_mod({ no_spawner = true, setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 2, "Left")
    end })
    tick(1.05)
    eq("stowed once", world.stow_calls, 1)
    eq("one line", count_printed("the game's item spawner is not available; it is left as it is."), 1)
    eq("dropped", candidates(), 0)
    eq("the wrench is back in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    tick(5)
    eq("still one line", count_printed("item spawner"), 1)
end)

-- A worn arm whose new cutter a bot holds in the opposite hand; after a load the arm's list holds five.
local function arm_with_cutter_in_other_hand()
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(5) })
    local wearer = new_character({ bot = true, player = false })
    wear(wearer, arm, "Left")
    local cutter = take_out(arm, 4)
    wearer.Inventory.limbs.RightHand = cutter
    cutter.ParentInventory = wearer.Inventory
    return arm, wearer
end

scenario("a five-tool list blocks a second cutter when the other side wears its own utility arm", function()
    local left, right
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wear(bot, left, "Left")
        wear(bot, right, "Right")
        -- The bot holds the left arm's cutter in its right hand: the right arm owns that hand.
        local cutter = take_out(left, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("left arm untouched", slot_ids(left), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, FLASH }, ","))
    eq("right arm untouched", slot_ids(right), SIX_IN_ORDER)
end)

scenario("a cutter in the wearer's other hand counts as the arm's at round start", function()
    load_mod({ round_started = false })
    local arm = arm_with_cutter_in_other_hand()
    world.round_started = true
    fire("roundStart")
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("no stow", world.stow_calls, 0)
    eq("dropped", candidates(), 0)
    eq("nothing logged about the arm", count_printed("#" .. arm.ID), 0)
end)

scenario("a cutter in the wearer's other hand counts as the arm's at Lua reload", function()
    local arm
    load_mod({ setup = function() arm = arm_with_cutter_in_other_hand() end })
    tick(5)
    load_mod({ keep_world = true })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("container unchanged", slot_ids(arm), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, FLASH }, ","))
end)

scenario("a Lua reload after landing, with the wearer's wrench out, still rebuilds the list", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        local other = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wear(wearer, other, "Right")
        hold(wearer, other, 5, "Right") -- a second, upgraded arm with its crowbar out
    end })
    tick(1.1)
    flush()
    hold(wearer, arm, 2, "Left") -- the wearer picks the wrench before the refresh
    load_mod({ keep_world = true })
    tick(0.05)
    eq("the old three-tool list", #arm.swappable.linkedItems, 3)
    tick(1.0)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("the wrench is back in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("only this arm was asked to stow", world.stow_calls, 1)
    eq("the other arm's crowbar never left", in_hand(wearer, "Right"), CROWBAR)
    eq("tools in mode order", slot_ids(arm), table.concat({ ORIGINALS[1], "-", ORIGINALS[3], CUTTER, CROWBAR, FLASH }, ","))
    eq("dropped", candidates(), 0)
    eq("no extra spawns", #world.calls, 3)
end)

scenario("a Lua reload after landing, with a stow that fails, refreshes once the tools are inside", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Right")
    end })
    tick(1.1)
    flush()
    hold(wearer, arm, 2, "Right")
    arm.stuck = true
    load_mod({ keep_world = true })
    tick(3)
    eq("still the old list", #arm.swappable.linkedItems, 3)
    eq("still a candidate", candidates(), 1)
    eq("the wrench stays out", in_hand(wearer, "Right"), ORIGINALS[2])
    bare_hand(wearer, arm, "Right")
    tick(1.0)
    eq("refreshed once the wrench is back", arm.swappable.linkedItems, nil)
    eq("dropped", candidates(), 0)
end)

scenario("a bot-worn old arm with a tool out is upgraded and handed its tool back", function()
    local arm, bot
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        bot = new_character({ bot = true, player = false })
        wear(bot, arm, "Left")
        hold(bot, arm, 3, "Left")
    end })
    tick(1.05)
    flush()
    tick(1.0)
    eq("upgraded", arm.swappable.linkedItems, nil)
    eq("the welder is back in the bot's hand", in_hand(bot, "Left"), ORIGINALS[3])
end)

scenario("a game item in an old arm's own hand is not a tool: the arm is still upgraded", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        local wrench = new_item("wrench") -- a vanilla wrench picked up in the bare hand
        wearer.Inventory.limbs.LeftHand = wrench
        wrench.ParentInventory = wearer.Inventory
    end })
    tick(1.1)
    eq("all three queued", call_ids(), NEW3)
    eq("no stow for a held game item", world.stow_calls, 0)
    eq("the wrench stays in hand", in_hand(wearer, "Left"), "wrench")
end)

scenario("a removed arm is dropped", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ORIGINALS) end })
    arm.Removed = true
    tick(1.1)
    eq("dropped", candidates(), 0)
    eq("nothing queued", #world.calls, 0)
end)

scenario("an arm with three slots (another mod's arm wins) is left alone", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", ORIGINALS, { capacity = 3 }) end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("one line", count_printed("has 3 tool slots, not 6"), 1)
    eq("dropped", candidates(), 0)
end)

scenario("something that is not one of the arm's tools is left alone", function()
    load_mod({ setup = function() new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "oxygentank" }) end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("one line", count_printed("an unexpected item (oxygentank) is in the arm; it is left as it is."), 1)
end)

scenario("a missing prefab is logged and nothing is queued", function()
    load_mod({ missing_prefab = CROWBAR, setup = function() new_arm("utilityarmprosthetic", ORIGINALS) end })
    tick(5)
    eq("nothing queued (not even the cutter)", #world.calls, 0)
    eq("one line", count_printed("item utilityarm_crowbar not found"), 1)
end)

scenario("think does nothing while there are no candidates", function()
    load_mod()
    tick(10)
    eq("clock did not run", ProstheticsPlus.state.clock, 0)
end)

scenario("a hook error is logged, not raised", function()
    load_mod()
    ProstheticsPlus.state = nil -- breaks every callback
    world.hooks.think["ProstheticsPlus.think"](0.05)
    check("think failure line", printed("[ProstheticsPlus] think failed: "))
end)

-- Five-tool arms (saved before the flashlight) ----------------------------------------------------------

scenario("a five-tool arm gets the flashlight as its sixth tool", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ALL_FIVE) end })
    tick(1.1)
    eq("only the flashlight", call_ids(), FLASH)
    check("into the arm's own inventory", world.calls[1].inventory == arm.OwnInventory)
    flush()
    eq("in slot 6", slot_ids(arm), SIX_IN_ORDER)
    tick(1.0)
    eq("tool list refreshed", arm.swappable.linkedItems, nil)
    eq("one upgrade line", count_printed("utilityarmprosthetic #" .. arm.ID .. ": added flashlight; the new modes are ready."), 1)
    eq("dropped once done", candidates(), 0)
    eq("nothing reordered", world.force_moves, 0)
    tick(10)
    ProstheticsPlus.scan()
    fire("item.created", arm)
    tick(5)
    eq("nothing added twice", #world.calls, 1)
    eq("still six tools", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("a five-tool arm with its cutter out is stowed, given the flashlight and handed the cutter back", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ALL_FIVE)
        wearer = new_character()
        wear(wearer, arm, "Right")
        hold(wearer, arm, 4, "Right")
    end })
    tick(1.05)
    eq("stowed once", world.stow_calls, 1)
    eq("queued in the same pass", call_ids(), FLASH)
    flush()
    eq("the flashlight in slot 6, after the stowed cutter", slot_ids(arm), SIX_IN_ORDER)
    tick(1.0)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("the cutter is back in hand", in_hand(wearer, "Right"), CUTTER)
    eq("one upgrade line", count_printed(": added flashlight; the new modes are ready."), 1)
    eq("dropped", candidates(), 0)
    tick(5)
    eq("nothing added twice", #world.calls, 1)
end)

scenario("a five-tool arm whose stow fails waits for the bare hand, then gets only the flashlight", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ALL_FIVE)
        arm.stuck = true
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 5, "Left")
    end })
    tick(10)
    eq("nothing queued with the crowbar out", #world.calls, 0)
    eq("one waiting line", count_printed("a tool is out of the arm; it gets its new tools once all its tools are back"), 1)
    bare_hand(wearer, arm, "Left")
    tick(2.1)
    eq("the flashlight once the crowbar is back", call_ids(), FLASH)
    flush()
    tick(1.0)
    eq("six tools in order", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("a Lua reload while a five-tool arm's flashlight is queued adds it once", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ALL_FIVE) end })
    tick(1.1)
    eq("queued", call_ids(), FLASH)
    load_mod({ keep_world = true }) -- before the queue flushes
    tick(0.05)
    flush()
    tick(2)
    eq("no second flashlight", #world.calls, 1)
    eq("six tools in order", slot_ids(arm), SIX_IN_ORDER)
    eq("refreshed quietly after the reload", arm.swappable.linkedItems, nil)
    eq("dropped", candidates(), 0)
end)

scenario("a Lua reload after a five-tool arm's flashlight landed refreshes it quietly, once", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ALL_FIVE) end })
    tick(1.1)
    flush()
    load_mod({ keep_world = true })
    eq("the old five-tool list", #arm.swappable.linkedItems, 5)
    tick(1.0)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("no upgrade line (quiet)", count_printed(": added "), 0)
    tick(5)
    eq("no second flashlight", #world.calls, 1)
end)

scenario("a five-tool arm whose list already holds six (a bot holds a tool elsewhere) gets nothing", function()
    local arm
    load_mod({ setup = function() arm = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(6) }) end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("dropped", candidates(), 0)
end)

-- Five- and four-tool arms never get a second copy of a tool they own -------------------------------------
-- The five-tool versions of the six-tool scenarios above and below (an arm that already has a tool
-- never gets a second one), and the same states for a four-tool arm (one new tool missing).

-- calls queued into `inventory`, in order.
local function calls_into(inventory)
    local out = {}
    for _, call in ipairs(world.calls) do
        if call.inventory == inventory then out[#out + 1] = call.id end
    end
    return table.concat(out, ",")
end

-- A bot wearing `arm` on the left whose tool in `slot` sits in the bot's right hand (no prosthetic
-- worn there, so that tool can only be this arm's).
local function bot_holds_in_other_hand(arm, slot)
    local bot = new_character({ bot = true, player = false })
    wear(bot, arm, "Left")
    local tool = take_out(arm, slot)
    bot.Inventory.limbs.RightHand = tool
    tool.ParentInventory = bot.Inventory
    return bot, tool
end

scenario("five tools, list of five, a bot holds the cutter in the other hand: only the flashlight", function()
    local arm, bot
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        bot = bot_holds_in_other_hand(arm, 4)
    end })
    tick(5)
    eq("only the flashlight", call_ids(), FLASH)
    flush()
    tick(5)
    eq("no second cutter", count_printed("added plasma cutter"), 0)
    eq("the cutter still in the other hand", in_hand(bot, "Right"), CUTTER)
    eq("never queued again", #world.calls, 1)
end)

for _, when in ipairs({ "round start", "Lua reload" }) do
    scenario("five tools, list of four after a load, cutter in the other hand, at " .. when .. ": only the flashlight", function()
        local arm
        if when == "round start" then
            load_mod({ round_started = false })
            arm = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(4) })
            bot_holds_in_other_hand(arm, 4)
            world.round_started = true
            fire("roundStart")
        else
            load_mod({ setup = function()
                arm = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(4) })
                bot_holds_in_other_hand(arm, 4)
            end })
            tick(0.5)
            load_mod({ keep_world = true })
        end
        tick(5)
        eq("only the flashlight", call_ids(), FLASH)
        flush()
        tick(5)
        eq("once", #world.calls, 1)
        eq("no cutter in the arm", slot_ids(arm):find(CUTTER, 1, true), nil)
    end)
end

scenario("a five-tool list blocks a second cutter when the other side wears its own utility arm", function()
    local left, right
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        left = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        right = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        wear(bot, left, "Left")
        wear(bot, right, "Right")
        -- The bot holds the left arm's cutter in its right hand: the right arm owns that hand.
        local cutter = take_out(left, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("left arm untouched", slot_ids(left), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, "-" }, ","))
    eq("right arm untouched", slot_ids(right), table.concat(ALL_FIVE, ",") .. ",-")
end)

scenario("the same with a six-tool arm on the other side: no second cutter for the five-tool arm", function()
    local left
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        left = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wear(bot, left, "Left")
        wear(bot, right, "Right")
        local cutter = take_out(left, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("nothing queued", call_ids(), "")
end)

scenario("a four-tool arm whose cutter is held on a utility arm's side gets nothing", function()
    local left
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        left = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER })
        left.swappable.linkedItems = linked_tools(left) -- the four tools themselves
        local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wear(bot, left, "Left")
        wear(bot, right, "Right")
        local cutter = take_out(left, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("nothing queued (the listed cutter exists, out of sight)", call_ids(), "")
end)

scenario("a five-tool arm with its wrench out and its cutter in a bot's other hand gets only the flashlight", function()
    local arm, bot
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ALL_FIVE)
        bot = new_character({ bot = true, player = false })
        wear(bot, arm, "Left")
        hold(bot, arm, 2, "Left")
        local cutter = take_out(arm, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("only the flashlight, after the stow", call_ids(), FLASH)
    eq("stowed once", world.stow_calls, 1)
    flush()
    tick(5)
    eq("the wrench back in hand", in_hand(bot, "Left"), ORIGINALS[2])
    eq("the cutter still in the other hand", in_hand(bot, "Right"), CUTTER)
    eq("once", #world.calls, 1)
end)

scenario("a four-tool arm with its wrench out and its cutter in a bot's other hand gets crowbar and flashlight", function()
    local arm, bot
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", { ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], CUTTER })
        bot = new_character({ bot = true, player = false })
        wear(bot, arm, "Left")
        hold(bot, arm, 2, "Left")
        local cutter = take_out(arm, 4)
        bot.Inventory.limbs.RightHand = cutter
        cutter.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("no second cutter", call_ids(), CROWBAR .. "," .. FLASH)
    flush()
    tick(5)
    eq("the wrench back in hand", in_hand(bot, "Left"), ORIGINALS[2])
    eq("once", #world.calls, 2)
end)

for _, case in ipairs({ { slot = 4, name = "cutter" }, { slot = 5, name = "crowbar" } }) do
    for _, when in ipairs({ "round start", "Lua reload", "item.created" }) do
        scenario("a five-tool arm with its " .. case.name .. " in hand at " .. when .. " gets only the flashlight", function()
            local arm, wearer
            local function make()
                wearer = new_character()
                arm = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
                wear(wearer, arm, "Right")
                hold(wearer, arm, case.slot, "Right")
            end
            if when == "round start" then
                load_mod({ round_started = false })
                make()
                world.round_started = true
                fire("roundStart")
            elseif when == "Lua reload" then
                load_mod({ setup = make })
                tick(0.5)
                load_mod({ keep_world = true })
            else
                load_mod()
                make()
                fire("item.created", arm)
            end
            tick(5)
            eq("only the flashlight", call_ids(), FLASH)
            flush()
            tick(5)
            eq("the " .. case.name .. " back in hand", in_hand(wearer, "Right"), ALL_FIVE[case.slot])
            eq("once", #world.calls, 1)
            eq("six tools in all", slot_ids(arm):gsub("[^,]", ""):len() + 1, 6)
        end)
    end
end

scenario("two worn arms: a five-tool arm with its cutter out and a three-tool arm each get only theirs", function()
    local left, right, wearer
    load_mod({ setup = function()
        wearer = new_character()
        left = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        right = new_arm("utilityarmprosthetic", ORIGINALS)
        wear(wearer, left, "Left")
        wear(wearer, right, "Right")
        hold(wearer, left, 4, "Left")
    end })
    tick(1.1)
    eq("the right arm gets all three (the left hand's cutter is not its own)", calls_into(right.OwnInventory), NEW3)
    eq("the left arm only the flashlight", calls_into(left.OwnInventory), FLASH)
    flush()
    tick(2)
    eq("right arm in order", slot_ids(right), SIX_IN_ORDER)
    eq("cutter back in the left hand", in_hand(wearer, "Left"), CUTTER)
    eq("four spawns in all", #world.calls, 4)
end)

-- An arm's tools include the one in its hand ----------------------------------------------------------

local function upgraded_arm_holding(slot, side)
    local wearer = new_character()
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, side)
    hold(wearer, arm, slot, side)
    return arm, wearer
end

for _, case in ipairs({ { slot = 4, name = "cutter" }, { slot = 5, name = "crowbar" } }) do
    scenario("an upgraded arm with its " .. case.name .. " in hand gets nothing at round start", function()
        load_mod({ round_started = false })
        upgraded_arm_holding(case.slot, "Left")
        world.round_started = true
        fire("roundStart")
        eq("candidate from the scan", candidates(), 1)
        tick(5)
        eq("nothing queued", #world.calls, 0)
        eq("nothing logged about arms", count_printed("#"), 0)
        eq("dropped", candidates(), 0)
    end)

    scenario("an upgraded arm with its " .. case.name .. " in hand gets nothing at Lua reload", function()
        local arm, wearer
        load_mod({ setup = function() arm, wearer = upgraded_arm_holding(case.slot, "Right") end })
        tick(5)
        load_mod({ keep_world = true })
        tick(5)
        eq("nothing queued", #world.calls, 0)
        eq("nothing logged about arms", count_printed("#"), 0)
        eq("the tool stays in hand", in_hand(wearer, "Right"), ALL_SIX[case.slot])
        eq("no stow", world.stow_calls, 0)
        check("arm untouched", #arm.swappable.linkedItems == 6)
    end)

    scenario("an upgraded arm with its " .. case.name .. " in hand gets nothing via item.created", function()
        load_mod()
        local arm = upgraded_arm_holding(case.slot, "Left")
        fire("item.created", arm)
        eq("remembered", candidates(), 1)
        tick(5)
        eq("nothing queued", #world.calls, 0)
        eq("nothing logged about arms", count_printed("#"), 0)
    end)
end

scenario("two worn arms each count only the tool in their own hand", function()
    local left, right, wearer
    load_mod({ setup = function()
        wearer = new_character()
        left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        right = new_arm("utilityarmprosthetic", ORIGINALS)
        wear(wearer, left, "Left")
        wear(wearer, right, "Right")
        hold(wearer, left, 4, "Left") -- the left arm's cutter is in the left hand
    end })
    tick(1.1)
    eq("the right arm gets all three (the left hand's cutter is not its own)", call_ids(), NEW3)
    check("into the right arm", world.calls[1].inventory == right.OwnInventory)
    flush()
    tick(1.0)
    eq("right arm in order", slot_ids(right), SIX_IN_ORDER)
    eq("left arm untouched", slot_ids(left), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, FLASH }, ","))
    eq("cutter still in the left hand", in_hand(wearer, "Left"), CUTTER)
    eq("one upgrade line", count_printed(": added "), 1)
end)

-- An old arm with a tool out (stow, upgrade, put it back) -------------------------------------------

scenario("an old arm with its wrench out is stowed, upgraded and handed the wrench back", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 2, "Left")
    end })
    tick(0.05)
    eq("first look: nothing", world.stow_calls, 0)
    tick(1.0)
    eq("stowed once", world.stow_calls, 1)
    eq("bare hand for the upgrade", in_hand(wearer, "Left"), "-")
    eq("queued in the same pass", call_ids(), NEW3)
    flush()
    eq("tools in order", slot_ids(arm), SIX_IN_ORDER)
    tick(1.0)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("the wrench is back in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("wrench left its slot", slot_ids(arm), table.concat({ ORIGINALS[1], "-", ORIGINALS[3], CUTTER, CROWBAR, FLASH }, ","))
    eq("one upgrade line", count_printed(": added plasma cutter, crowbar and flashlight; the new modes are ready."), 1)
    eq("no waiting line", count_printed("a tool is out"), 0)
    eq("dropped", candidates(), 0)
end)

scenario("an old arm whose stow fails waits for the bare hand as before", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        arm.stuck = true -- ResetMode does nothing (e.g. ForceMode)
        wearer = new_character()
        wear(wearer, arm, "Right")
        hold(wearer, arm, 3, "Right")
    end })
    tick(10)
    eq("tried once", world.stow_calls, 1)
    eq("nothing queued", #world.calls, 0)
    eq("one waiting line", count_printed("a tool is out of the arm"), 1)
    bare_hand(wearer, arm, "Right")
    tick(2.1)
    eq("upgraded once the wearer picks the bare hand", call_ids(), NEW3)
end)

scenario("an old arm whose wearer picks a mode during the upgrade keeps that mode", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 2, "Left")
    end })
    tick(1.05)
    eq("stowed and queued", #world.calls, 3)
    flush()
    hold(wearer, arm, 1, "Left") -- the wearer picks the screwdriver before the next pass
    tick(1.0)
    eq("no refresh with a tool out", #arm.swappable.linkedItems, 3)
    bare_hand(wearer, arm, "Left")
    tick(1.0)
    eq("refreshed", arm.swappable.linkedItems, nil)
    eq("the wrench is not forced back", in_hand(wearer, "Left"), "-")
end)

-- Auto hand ----------------------------------------------------------------------------------------

-- A player wearing an upgraded left arm with the tool in `slot` out, in single player.
local function setup_auto_hand(slot, opts)
    opts = opts or {}
    load_mod(opts)
    local wearer = new_character({ player = opts.player, bot = opts.bot, any_full = opts.any_full })
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, "Left")
    if slot then hold(wearer, arm, slot, "Left") end
    world.controlled = wearer
    return wearer, arm
end

scenario("a crate picked with a tool out: stowed, retried, and the tool returns when the hands free up", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    local result = pick(wearer, pickable)
    eq("the pickup succeeds", result, true)
    eq("the original result was replaced once", world.replaced, 1)
    eq("tried twice (original and retry)", world.pick_calls, 2)
    eq("stowed once", world.stow_calls, 1)
    check("the crate is in both hands", wearer.Inventory.limbs.LeftHand == crate and wearer.Inventory.limbs.RightHand == crate)
    check("the wrench is inside the arm", arm.OwnInventory.Contains(arm.OwnInventory.slots[2]) and slot_ids(arm) == SIX_IN_ORDER)
    eq("one switch-back pending", pending_switch_backs(), 1)
    tick(2)
    eq("still carrying: no switch-back", in_hand(wearer, "Left"), "metalcrate")
    put_down(crate)
    tick(0.3)
    eq("the wrench is back in the hand", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("a retry that still fails puts the tool straight back", function()
    local wearer = setup_auto_hand(4)
    wearer.Inventory.limbs.RightHand = new_item("toolbox") -- the other hand is busy too
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("the pickup fails", pick(wearer, pickable), false)
    eq("retried once", world.pick_calls, 2)
    eq("the cutter is back in the hand at once", in_hand(wearer, "Left"), CUTTER)
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("a pickup that would succeed anyway is left alone", function()
    local wearer = setup_auto_hand(3)
    local _, pickable = new_pickup("wrench", ONE_HANDED) -- goes to a free Any slot
    eq("picked", pick(wearer, pickable), true)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[3])
end)

scenario("a one-handed item with the other hand full takes the arm's hand, and the tool comes back after", function()
    local wearer = setup_auto_hand(5, { any_full = true })
    local held = new_item("flashlight")
    wearer.Inventory.limbs.RightHand = held
    local item, pickable = new_pickup("wrench", ONE_HANDED)
    eq("picked", pick(wearer, pickable), true)
    check("into the arm's hand", wearer.Inventory.limbs.LeftHand == item)
    put_down(item)
    tick(0.3)
    eq("crowbar back", in_hand(wearer, "Left"), CROWBAR)
end)

scenario("a diving suit is not blocked by the arm", function()
    local wearer = setup_auto_hand(2, { any_full = true })
    local _, pickable = new_pickup("divingsuit", { SLOT.OuterClothes })
    eq("worn", pick(wearer, pickable), true)
    eq("no stow", world.stow_calls, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
end)

scenario("a bot picker is left alone", function()
    local wearer = setup_auto_hand(2, { player = false, bot = true })
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("fails as in vanilla", pick(wearer, pickable), false)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
end)

scenario("no arm, or an arm in the bare hand, is left alone", function()
    load_mod()
    local plain = new_character()
    plain.Inventory.limbs.RightHand = new_item("toolbox")
    plain.Inventory.limbs.LeftHand = new_item("flashlight")
    local _, crate = new_pickup("metalcrate", CRATE_SLOTS)
    eq("no arm: fails as in vanilla", pick(plain, crate), false)
    local wearer = setup_auto_hand(nil)
    wearer.Inventory.limbs.RightHand = new_item("toolbox")
    local _, crate2 = new_pickup("metalcrate", CRATE_SLOTS)
    eq("bare-hand arm: fails as in vanilla", pick(wearer, crate2), false)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
end)

scenario("handcuffs are left alone", function()
    local wearer = setup_auto_hand(2, { any_full = true })
    local _, cuffs = new_pickup("handcuffs", CRATE_SLOTS, "handlocker,smallitem")
    eq("fails as in vanilla", pick(wearer, cuffs), false)
    eq("no stow", world.stow_calls, 0)
end)

scenario("a wearer who switched mode before the hands freed gets no switch-back", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    -- Switching to the screwdriver while carrying: the arm clears the hand (SetMode puts the crate away).
    put_down(crate)
    hold(wearer, arm, 1, "Left")
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    bare_hand(wearer, arm, "Left")
    tick(1)
    eq("the wrench is not forced back", in_hand(wearer, "Left"), "-")
end)

scenario("an arm taken off is forgotten", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    take_off(wearer, arm, "Left")
    put_down(crate)
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    eq("nothing put in the hand", world.put_backs, 0)
end)

scenario("a wearer who dies is forgotten", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    wearer.IsDead = true
    put_down(crate)
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    eq("wrench stays in the arm", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("roundEnd clears the pending switch-backs", function()
    local wearer = setup_auto_hand(2)
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    eq("pending", pending_switch_backs(), 1)
    fire("roundEnd")
    eq("cleared", pending_switch_backs(), 0)
end)

scenario("two arms: a failed retry stows once (the retry does not re-enter the patch)", function()
    load_mod()
    local wearer = new_character()
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    right.stuck = true
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 2, "Left")
    hold(wearer, right, 3, "Right")
    world.controlled = wearer
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("the pickup fails", pick(wearer, pickable), false)
    eq("each arm asked once", world.stow_calls, 2)
    eq("tried twice", world.pick_calls, 2)
    eq("the left wrench is back", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("the right welder never left", in_hand(wearer, "Right"), ORIGINALS[3])
    eq("no auto hand failure", count_printed("auto hand off"), 0)
end)

scenario("two arms: a crate stows both tools and both come back", function()
    load_mod()
    local wearer = new_character()
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic_damaged", ALL_SIX, { linked = linked(6) })
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 4, "Left")
    hold(wearer, right, 1, "Right")
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("picked", pick(wearer, pickable), true)
    eq("two pending", pending_switch_backs(), 2)
    put_down(crate)
    tick(0.3)
    eq("left cutter back", in_hand(wearer, "Left"), CUTTER)
    eq("right screwdriver back", in_hand(wearer, "Right"), ORIGINALS[1])
end)

-- A crude arm blade (a swappable prosthetic without ForceMode, DLC Prosthetics.xml:279 and its crude variant; the
-- arm blade itself is one of the package's arms, Items/descendantarms.xml) worn with its blade out.
local function wear_blade(character, side)
    local blade_arm = new_arm("armbladeprosthetic_crude", { "armblade" }, { capacity = 1 })
    blade_arm.OwnInventory.slots[1].stuck = true
    wear(character, blade_arm, side)
    hold(character, blade_arm, 1, side)
    return blade_arm
end

scenario("an arm blade out on the other arm: a crate fails as in vanilla and both stay out", function()
    local wearer = setup_auto_hand(2)
    wear_blade(wearer, "Right")
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("the pickup fails (the blade holds the other hand)", pick(wearer, pickable), false)
    eq("the blade was never stowed", in_hand(wearer, "Right"), "armblade")
    eq("the wrench is straight back", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("only the utility arm was asked", world.stow_calls, 1)
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("an arm blade out on the other arm: a one-handed pickup takes only the utility arm's hand", function()
    local wearer = setup_auto_hand(5, { any_full = true })
    wear_blade(wearer, "Right")
    local item, pickable = new_pickup("wrench", ONE_HANDED)
    eq("picked", pick(wearer, pickable), true)
    check("into the utility arm's hand", wearer.Inventory.limbs.LeftHand == item)
    eq("the blade is untouched", in_hand(wearer, "Right"), "armblade")
    put_down(item)
    tick(0.3)
    eq("crowbar back", in_hand(wearer, "Left"), CROWBAR)
    eq("the blade is still out", in_hand(wearer, "Right"), "armblade")
end)

scenario("an arm blade out on the other arm stays out while an old utility arm is upgraded", function()
    local arm, wearer
    load_mod({ setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 2, "Left")
        wear_blade(wearer, "Right")
    end })
    tick(1.05)
    eq("stowed and queued", #world.calls, 3)
    eq("the blade stays out during the upgrade", in_hand(wearer, "Right"), "armblade")
    flush()
    tick(1.0)
    eq("upgraded", slot_ids(arm), table.concat({ ORIGINALS[1], "-", ORIGINALS[3], CUTTER, CROWBAR, FLASH }, ","))
    eq("the wrench is back", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("the blade is still out", in_hand(wearer, "Right"), "armblade")
end)

scenario("an old arm upgraded beside a second utility arm stows only its own tool", function()
    local old, other, wearer
    load_mod({ setup = function()
        old = new_arm("utilityarmprosthetic", ORIGINALS)
        other = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
        wearer = new_character()
        wear(wearer, old, "Left")
        wear(wearer, other, "Right")
        hold(wearer, old, 2, "Left")
        hold(wearer, other, 5, "Right")
    end })
    tick(1.05)
    eq("one arm asked to stow", world.stow_calls, 1)
    eq("the old arm's wrench is stowed", in_hand(wearer, "Left"), "-")
    eq("the other arm keeps its crowbar out", in_hand(wearer, "Right"), CROWBAR)
    flush()
    tick(1.0)
    eq("the wrench is back", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("the crowbar never left", in_hand(wearer, "Right"), CROWBAR)
end)

scenario("two utility arms, an item for one hand only: only that arm stows", function()
    load_mod()
    local wearer = new_character({ any_full = true })
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 2, "Left")
    hold(wearer, right, 3, "Right")
    local item, pickable = new_pickup("rightglove", { SLOT.RightHand })
    eq("picked", pick(wearer, pickable), true)
    check("into the right hand", wearer.Inventory.limbs.RightHand == item)
    eq("the left wrench never left", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("one pending (the right arm)", pending_switch_backs(), 1)
    put_down(item)
    tick(0.3)
    eq("right welder back", in_hand(wearer, "Right"), ORIGINALS[3])
end)

scenario("a failing pickup that needs no hand leaves the tool out", function()
    local wearer = setup_auto_hand(2, { any_full = true })
    wearer.Inventory.limbs.OuterClothes = new_item("divingsuit") -- the suit slot is taken
    local _, pickable = new_pickup("divingsuit", { SLOT.OuterClothes })
    eq("fails as in vanilla", pick(wearer, pickable), false)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
end)

scenario("a stowed tool that left the arm is not switched back", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    local wrench = arm.OwnInventory.slots[2]
    detach(wrench) -- something moved the wrench out of the arm (it is no longer inside it)
    put_down(crate)
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    eq("nothing put in the hand", world.put_backs, 0)
    eq("the hand stays empty", in_hand(wearer, "Left"), "-")
end)

scenario("a tool that cannot be put back is retried a few times, then given up with one line", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    world.put_fails = true
    put_down(crate)
    tick(0.3)
    eq("one failed try, still pending", pending_switch_backs(), 1)
    tick(2)
    eq("given up", pending_switch_backs(), 0)
    eq("three tries", world.put_backs, 3)
    eq("one line", count_printed("[ProstheticsPlus] auto hand: could not put the utilityarm_wrench back in the hand"), 1)
    eq("the wrench is still in the arm", slot_ids(arm), SIX_IN_ORDER)
    world.put_fails = false
    tick(2)
    eq("no more tries", world.put_backs, 3)
end)

-- Gives a held tool its own container accepting the listed identifiers (ItemContainer.CanBeContained).
local function give_container(tool, accepts)
    local set = {}
    for _, id in ipairs(accepts) do set[id] = true end
    tool.OwnInventory = { Container = { CanBeContained = function(item) return set[item.Prefab.Identifier] == true end } }
end

for _, case in ipairs({
    { slot = 4, tank = "oxygentank", name = "an oxygen tank onto the held plasma cutter" },
    { slot = 3, tank = "weldingfueltank", name = "a fuel tank onto the held welding tool" },
}) do
    scenario("patch B: dragging " .. case.name .. " leaves the tool in hand for the tank to go in", function()
        local wearer = setup_auto_hand(case.slot)
        give_container(wearer.Inventory.limbs.LeftHand, { case.tank })
        local tank = new_pickup(case.tank, ONE_HANDED)
        wearer.Inventory.AttemptToFreeHandsFor(tank, false) -- client Inventory.cs:1480, before TryPutItem
        eq("no stow", world.stow_calls, 0)
        eq("the tool stays in hand", in_hand(wearer, "Left"), ALL_SIX[case.slot])
        eq("nothing pending", pending_switch_backs(), 0)
        local other = new_pickup("wrench", ONE_HANDED)
        wearer.Inventory.AttemptToFreeHandsFor(other, false)
        eq("an item the tool cannot take still stows it", world.stow_calls, 1)
    end)
end

scenario("a pickup switch-back is forgotten when the player no longer controls the wearer", function()
    local wearer, arm = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    wearer.IsPlayer = false -- the player switched to another crew member; the AI drives this one now
    world.controlled = new_character()
    put_down(crate)
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    eq("nothing put in the hand", world.put_backs, 0)
    eq("the wrench stays in the arm", slot_ids(arm), SIX_IN_ORDER)
end)

scenario("two utility arms, a one-handed item: one arm stows, the other keeps its tool", function()
    load_mod()
    local wearer = new_character({ any_full = true })
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 2, "Left")
    hold(wearer, right, 3, "Right")
    local item, pickable = new_pickup("wrench", ONE_HANDED)
    eq("picked", pick(wearer, pickable), true)
    eq("one arm asked", world.stow_calls, 1)
    check("into the right hand (listed first)", wearer.Inventory.limbs.RightHand == item)
    eq("the left wrench never left", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("one pending", pending_switch_backs(), 1)
end)

scenario("two utility arms, a one-handed item: the other arm is tried when the first does not free", function()
    load_mod()
    local wearer = new_character({ any_full = true })
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    right.stuck = true
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 2, "Left")
    hold(wearer, right, 3, "Right")
    local item, pickable = new_pickup("wrench", ONE_HANDED)
    eq("picked", pick(wearer, pickable), true)
    eq("both arms asked, one at a time", world.stow_calls, 2)
    eq("one retry", world.pick_calls, 2)
    check("into the left hand", wearer.Inventory.limbs.LeftHand == item)
    eq("the right welder stays out", in_hand(wearer, "Right"), ORIGINALS[3])
end)

scenario("patch B: dragging an item onto the arm's hand stows the tool for the local player", function()
    local wearer, arm = setup_auto_hand(5)
    local item = new_pickup("wrench", ONE_HANDED)
    wearer.Inventory.AttemptToFreeHandsFor(item, false) -- client Inventory.cs:1480
    eq("the original ran once", world.free_hands_calls, 1)
    eq("the arm was asked to stow", world.stow_calls, 1)
    eq("crowbar stowed", slot_ids(arm), SIX_IN_ORDER)
    eq("switch-back pending", pending_switch_backs(), 1)
    wearer.Inventory.limbs.LeftHand = item
    item.ParentInventory = wearer.Inventory
    tick(1)
    eq("still busy", in_hand(wearer, "Left"), "wrench")
    put_down(item)
    tick(0.3)
    eq("crowbar back", in_hand(wearer, "Left"), CROWBAR)
end)

scenario("patch B leaves other characters, handcuffs, items for other slots and forced calls alone", function()
    local wearer = setup_auto_hand(5)
    local other = new_character() -- someone else is the local player, with a tool out too
    local other_arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(other, other_arm, "Left")
    hold(other, other_arm, 1, "Left")
    world.controlled = other
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), false)
    eq("not the local player's own character", world.free_hands_calls, 1)
    eq("the local player's own tool is not touched", in_hand(other, "Left"), ORIGINALS[1])
    world.controlled = wearer
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("handcuffs", CRATE_SLOTS, "handlocker"), false)
    eq("handcuffs", world.free_hands_calls, 2)
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("divingsuit", { SLOT.OuterClothes }), false)
    eq("an item that needs no hand", world.free_hands_calls, 3)
    world.controlled = nil
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), false)
    eq("no local player (a dedicated server)", world.free_hands_calls, 4)
    eq("tool still in hand", in_hand(wearer, "Left"), CROWBAR)
    world.controlled = wearer
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), true) -- the AI's forced call
    eq("a forced call runs once, untouched", world.free_hands_calls, 5)
    eq("patch B asked no arm to stow", world.stow_calls, 0)
    eq("stowed by the caller itself", in_hand(wearer, "Left"), "-")
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("patch B does nothing on a dedicated server", function()
    load_mod({ client = false, server = true, multiplayer = true })
    local wearer = new_character()
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, "Left")
    hold(wearer, arm, 2, "Left")
    world.controlled = wearer
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), false)
    eq("only the original ran", world.free_hands_calls, 1)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
end)

scenario("patch B on a multiplayer client is registered but does not stow", function()
    load_mod({ client = true, multiplayer = true })
    local wearer = new_character()
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, "Left")
    hold(wearer, arm, 2, "Left")
    world.controlled = wearer
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), false)
    eq("only the original ran", world.free_hands_calls, 1)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("a throwing patch registration turns auto hand off and the upgrade still works", function()
    local arm, wearer
    load_mod({ patch_fails = PICKED, setup = function()
        arm = new_arm("utilityarmprosthetic", ORIGINALS)
        wearer = new_character()
        wear(wearer, arm, "Left")
        hold(wearer, arm, 2, "Left")
    end })
    eq("one off line", count_printed("[ProstheticsPlus] auto hand off: "), 1)
    check("it names the error", printed("method 'OnPicked' not found in class 'Barotrauma.Items.Components.Pickable'"))
    check("load line says off", printed("[ProstheticsPlus] auto hand off"))
    eq("no auto hand think", (world.hooks.think or {})["ProstheticsPlus.autoHandThink"], nil)
    -- Patch B registered before the failure stays inert.
    world.controlled = wearer
    local calls = world.free_hands_calls
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("crate", CRATE_SLOTS), false)
    eq("patch B inert", world.free_hands_calls, calls + 1)
    -- The upgrade (with its stow and give-back) still runs.
    tick(1.1)
    eq("queued", call_ids(), NEW3)
    flush()
    tick(1.0)
    eq("upgraded", slot_ids(arm), table.concat({ ORIGINALS[1], "-", ORIGINALS[3], CUTTER, CROWBAR, FLASH }, ","))
    eq("wrench handed back", in_hand(wearer, "Left"), ORIGINALS[2])
    check("loaded", printed("[ProstheticsPlus] loaded (v1.0.3)"))
end)

scenario("a throwing engine call inside the patch turns auto hand off once", function()
    local wearer = setup_auto_hand(2)
    world.free_hands_throws = true
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("fails as in vanilla", pick(wearer, pickable), false)
    eq("one off line", count_printed("[ProstheticsPlus] auto hand off: "), 1)
    check("names the error", printed("free hands broke"))
    world.free_hands_throws = false
    local _, again = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, again)
    eq("off for the session", world.replaced, 0)
    eq("still one off line", count_printed("[ProstheticsPlus] auto hand off: "), 1)
end)

scenario("slot_has_hand reads numbers and flag-name text", function()
    load_mod()
    local has = ProstheticsPlus.AutoHand.slot_has_hand
    check("6 has LeftHand", has(6, "LeftHand"))
    check("6 has RightHand", has(6, "RightHand"))
    check("1 (Any) has no hand", not has(1, "LeftHand") and not has(1, "RightHand"))
    check("2048 (LeftHandProsthetic) is not the left hand", not has(2048, "LeftHand"))
    local function named(text) return setmetatable({}, { __tostring = function() return text end }) end
    check("text RightHand, LeftHand", has(named("RightHand, LeftHand"), "LeftHand"))
    check("text LeftHandProsthetic is not LeftHand", not has(named("LeftHandProsthetic"), "LeftHand"))
end)

-- Patch C: puts into the hands that never ask the arms ---------------------------------------------------
-- The stand-ins' slots are the installed game's: metalcrate's Holdable slots="RightHand+LeftHand"
-- (Content/Items/Containers/containers.xml:302, as the other crates :317-362), coilgunammobox's
-- slots="RightHand,LeftHand" with no Any (Content/Items/Weapons/coilgun.xml:315; chaingun.xml:247 and
-- railgun.xml:148 alike).

local AMMO_BOX_SLOTS = { SLOT.RightHand, SLOT.LeftHand }
local RIFLE_SLOTS = { SLOT.Any, SLOT.RightHand + SLOT.LeftHand } -- two-handed, and fits a pocket

-- An item in a container (a deconstructor's output, an ammo shelf): its ParentInventory is the
-- container's. Its Item.AllowedSlots is the game's HashSet, which does not reach Lua as a table.
local function container_item(identifier, slots, tags)
    local item = new_pickup(identifier, slots, tags)
    item.AllowedSlots = function() end
    next_id = next_id + 1
    item.ParentInventory = { Owner = { ID = next_id }, Locked = false }
    return item
end

-- Documented mirror of the quick-use take (a double-click on an item in a container, or in another
-- character's inventory: client CharacterInventory.cs:1064-1090): an open equipped sub-inventory takes
-- it first when it can (`sub`, a function), else TryPutItemWithAutoEquipCheck(item,
-- Character.Controlled, item.AllowedSlots, true).
local function quick_take(character, item, sub)
    if sub ~= nil and sub(item) then return true end
    return character.Inventory.TryPutItemWithAutoEquipCheck(item, character, item.AllowedSlots, true)
end

-- Documented mirror of a drop on a hand slot (client Inventory.cs:1476-1483): AttemptToFreeHandsFor(item)
-- only when that slot holds a stuck item, then TryPutItem(item, slot, allowSwapping, allowCombine,
-- Character.Controlled) with the other parameters at their defaults.
local function drop_on_hand(character, item, hand)
    local inventory = character.Inventory
    world.dragging = true
    if is_stuck(inventory.limbs[hand]) then inventory.AttemptToFreeHandsFor(item, false) end
    local result = inventory.TryPutItem(item, HAND_INDEX[hand], true, true, character, true, false, true, false, false)
    world.dragging = false
    return result
end

local function holds_both(character, item)
    return character.Inventory.limbs.RightHand == item and character.Inventory.limbs.LeftHand == item
end

-- A player wearing an upgraded arm on `side` with the tool in `slot` out, in single player.
local function setup_side(side, slot, opts)
    opts = opts or {}
    load_mod(opts)
    local wearer = new_character({ any_full = opts.any_full })
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, side)
    hold(wearer, arm, slot, side)
    world.controlled = wearer
    return wearer, arm
end

scenario("patch C: a crate taken from a container with a tool out: stowed, retried, and the tool returns", function()
    local wearer, arm = setup_auto_hand(2)
    local crate = container_item("metalcrate", CRATE_SLOTS)
    eq("taken", quick_take(wearer, crate), true)
    eq("one take, failed and replaced by the retry", world.take_calls .. "/" .. world.replaced, "1/1")
    eq("stowed once", world.stow_calls, 1)
    check("the crate is in both hands", holds_both(wearer, crate))
    eq("the wrench is inside the arm", slot_ids(arm), SIX_IN_ORDER)
    eq("one switch-back pending", pending_switch_backs(), 1)
    tick(2)
    eq("still carrying: no switch-back", in_hand(wearer, "Left"), "metalcrate")
    put_down(crate)
    tick(0.3)
    eq("the wrench is back in the hand", in_hand(wearer, "Left"), ORIGINALS[2])
    eq("nothing pending", pending_switch_backs(), 0)
    eq("no auto hand failure", count_printed("auto hand off"), 0)
end)

scenario("patch C: the same from another character's inventory, and with the tool on the right arm", function()
    local wearer = setup_side("Right", 4)
    local crate = container_item("explosivecrate", CRATE_SLOTS)
    crate.ParentInventory = new_character().Inventory -- TakeFromCharacter, client :1064-1070
    eq("taken", quick_take(wearer, crate), true)
    check("in both hands", holds_both(wearer, crate))
    put_down(crate)
    tick(0.3)
    eq("the cutter is back", in_hand(wearer, "Right"), CUTTER)
end)

scenario("patch C: an ammo box with the other hand full takes the arm's hand; the other hand stays", function()
    local wearer = setup_auto_hand(5, { any_full = true })
    local held = new_item("flashlight")
    wearer.Inventory.limbs.RightHand = held
    held.ParentInventory = wearer.Inventory
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    eq("taken", quick_take(wearer, box), true)
    check("into the arm's hand", wearer.Inventory.limbs.LeftHand == box)
    check("the flashlight stays in the other hand", wearer.Inventory.limbs.RightHand == held)
    put_down(box)
    tick(0.3)
    eq("crowbar back", in_hand(wearer, "Left"), CROWBAR)
end)

scenario("patch C: an ammo box with the other hand free goes there, and nothing is stowed", function()
    local wearer = setup_auto_hand(5, { any_full = true })
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    eq("taken", quick_take(wearer, box), true)
    check("into the free hand", wearer.Inventory.limbs.RightHand == box)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), CROWBAR)
end)

scenario("patch C: two arms, an ammo box: exactly one arm stows, a crate stows both", function()
    load_mod()
    local wearer = new_character()
    local left = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local right = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, left, "Left")
    wear(wearer, right, "Right")
    hold(wearer, left, 2, "Left")
    hold(wearer, right, 3, "Right")
    world.controlled = wearer
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    eq("taken", quick_take(wearer, box), true)
    eq("one arm asked", world.stow_calls, 1)
    check("into the right hand (the box lists it first)", wearer.Inventory.limbs.RightHand == box)
    eq("the left wrench stays out", in_hand(wearer, "Left"), ORIGINALS[2])
    put_down(box)
    tick(0.3)
    eq("the right welder is back", in_hand(wearer, "Right"), ORIGINALS[3])
    local crate = container_item("metalcrate", CRATE_SLOTS)
    eq("crate taken", quick_take(wearer, crate), true)
    check("in both hands", holds_both(wearer, crate))
    eq("two pending", pending_switch_backs(), 2)
    put_down(crate)
    tick(0.3)
    eq("both back", in_hand(wearer, "Left") .. "," .. in_hand(wearer, "Right"), ORIGINALS[2] .. "," .. ORIGINALS[3])
end)

for _, case in ipairs({
    { side = "Left", drop = "RightHand", name = "the free right hand slot, tool in the left" },
    { side = "Right", drop = "LeftHand", name = "the free left hand slot, tool in the right" },
    { side = "Left", drop = "LeftHand", name = "the tool's own hand slot (patch B stows first)" },
}) do
    scenario("patch C: a crate dragged onto " .. case.name .. " goes into both hands", function()
        local wearer, arm = setup_side(case.side, 2)
        local crate = container_item("metalcrate", CRATE_SLOTS)
        eq("dropped", drop_on_hand(wearer, crate, case.drop), true)
        check("in both hands", holds_both(wearer, crate))
        eq("stowed once", world.stow_calls, 1)
        eq("the wrench is inside the arm", slot_ids(arm), SIX_IN_ORDER)
        put_down(crate)
        tick(0.3)
        eq("the wrench is back", in_hand(wearer, case.side), ORIGINALS[2])
    end)
end

scenario("patch C: an ammo box dragged onto the tool's hand slot with the other hand full goes there", function()
    local wearer = setup_auto_hand(3, { any_full = true })
    wearer.Inventory.limbs.RightHand = new_item("flashlight")
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    eq("dropped", drop_on_hand(wearer, box, "LeftHand"), true)
    check("in the arm's hand", wearer.Inventory.limbs.LeftHand == box)
    put_down(box)
    tick(0.3)
    eq("welder back", in_hand(wearer, "Left"), ORIGINALS[3])
end)

scenario("patch C: an item that may go in a free Any slot is not stowed for; with the pockets full it is", function()
    local wearer = setup_auto_hand(2)
    local rifle = container_item("rifle", RIFLE_SLOTS)
    eq("refused as in vanilla", drop_on_hand(wearer, rifle, "RightHand"), false)
    eq("no stow", world.stow_calls, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    wearer.any_full = true
    eq("pockets full: dropped", drop_on_hand(wearer, rifle, "RightHand"), true)
    check("in both hands", holds_both(wearer, rifle))
    eq("stowed once", world.stow_calls, 1)
end)

scenario("patch C: an item the held tool takes is not stowed for", function()
    local wearer = setup_auto_hand(4, { any_full = true })
    give_container(wearer.Inventory.limbs.LeftHand, { "oxygentank" })
    local tank = container_item("oxygentank", ONE_HANDED)
    eq("refused (the combine is not mirrored)", drop_on_hand(wearer, tank, "LeftHand"), false)
    eq("no stow", world.stow_calls, 0)
    eq("the cutter stays out", in_hand(wearer, "Left"), CUTTER)
end)

scenario("patch C leaves handcuffs, bots, other characters and an arm blade's hand alone", function()
    local wearer = setup_auto_hand(2, { any_full = true })
    eq("handcuffs refused", quick_take(wearer, container_item("handcuffs", CRATE_SLOTS, "handlocker,smallitem")), false)
    -- The local player is someone else, with a tool out too (the wearer is a bot or another player).
    local other = new_character()
    local other_arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(other, other_arm, "Left")
    hold(other, other_arm, 1, "Left")
    world.controlled = other
    eq("not the local player's own character", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("the drop neither", drop_on_hand(wearer, container_item("metalcrate", CRATE_SLOTS), "RightHand"), false)
    eq("the local player's own tool is not touched", in_hand(other, "Left"), ORIGINALS[1])
    world.controlled = nil
    eq("no local player", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("no stow", world.stow_calls, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    world.controlled = wearer
    wear_blade(wearer, "Right")
    eq("an arm blade holds the other hand: refused", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("still no stow", world.stow_calls, 0)
    eq("the blade stays out", in_hand(wearer, "Right"), "armblade")
    eq("nothing pending", pending_switch_backs(), 0)
end)

scenario("patch C leaves a put refused for another reason alone: locked inventories, an item not interactable", function()
    local wearer = setup_auto_hand(2)
    local crate = container_item("metalcrate", CRATE_SLOTS)
    wearer.Inventory.Locked = true
    eq("own inventory locked", quick_take(wearer, crate), false)
    wearer.Inventory.Locked = false
    crate.ParentInventory.Locked = true
    eq("the container locked", quick_take(wearer, crate), false)
    crate.ParentInventory.Locked = false
    crate.not_interactable = true
    eq("not interactable", quick_take(wearer, crate), false)
    eq("no stow", world.stow_calls, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
    crate.not_interactable = false
    eq("then taken", quick_take(wearer, crate), true)
    eq("stowed once", world.stow_calls, 1)
end)

scenario("patch C: an open equipped sub-inventory takes the item first, and nothing is stowed", function()
    local wearer = setup_auto_hand(2)
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    local function backpack(item)
        item.ParentInventory = { Owner = { ID = 1 } }
        return true
    end
    eq("taken", quick_take(wearer, box, backpack), true)
    eq("the character's inventory was not tried", world.take_calls, 0)
    eq("no stow", world.stow_calls, 0)
end)

scenario("patch C: a retry that still fails puts the tool straight back", function()
    local wearer = setup_auto_hand(4)
    local crate = container_item("metalcrate", CRATE_SLOTS)
    world.refused = crate
    eq("fails", quick_take(wearer, crate), false)
    eq("stowed once", world.stow_calls, 1)
    eq("the cutter is back in the hand at once", in_hand(wearer, "Left"), CUTTER)
    eq("nothing pending", pending_switch_backs(), 0)
    eq("result not replaced", world.replaced, 0)
    eq("a drag onto the free hand: refused too", drop_on_hand(wearer, crate, "RightHand"), false)
    eq("stowed again", world.stow_calls, 2)
    eq("the cutter is back again", in_hand(wearer, "Left"), CUTTER)
    eq("still nothing pending", pending_switch_backs(), 0)
    world.refused = nil
    eq("then the drag works", drop_on_hand(wearer, crate, "RightHand"), true)
    eq("pending once it worked", pending_switch_backs(), 1)
end)

scenario("patch C does not act while auto hand is busy (a retry runs it again)", function()
    local wearer = setup_auto_hand(2)
    ProstheticsPlus.AutoHand.busy = true
    eq("take refused", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("drop refused", drop_on_hand(wearer, container_item("metalcrate", CRATE_SLOTS), "RightHand"), false)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    ProstheticsPlus.AutoHand.busy = false
end)

scenario("patch C on a multiplayer client is registered but does not stow", function()
    load_mod({ client = true, multiplayer = true })
    local wearer = new_character()
    local arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    wear(wearer, arm, "Left")
    hold(wearer, arm, 2, "Left")
    world.controlled = wearer
    eq("take refused as in the DLC", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("drop refused as in the DLC", drop_on_hand(wearer, container_item("metalcrate", CRATE_SLOTS), "RightHand"), false)
    eq("no stow", world.stow_calls, 0)
    eq("tool still in hand", in_hand(wearer, "Left"), ORIGINALS[2])
end)

scenario("patch C reads the take's own slot list when it reaches Lua as a table", function()
    local wearer = setup_auto_hand(5, { any_full = true })
    wearer.Inventory.limbs.RightHand = new_item("flashlight")
    local box = container_item("coilgunammobox", AMMO_BOX_SLOTS)
    -- Only the right hand, which the flashlight holds: no arm is in the way of that list.
    eq("refused", wearer.Inventory.TryPutItemWithAutoEquipCheck(box, wearer, { SLOT.RightHand }, true), false)
    eq("no stow", world.stow_calls, 0)
    eq("the crowbar stays out", in_hand(wearer, "Left"), CROWBAR)
    eq("the item's own slots then free the arm's hand", quick_take(wearer, box), true)
    check("in the arm's hand", wearer.Inventory.limbs.LeftHand == box)
end)

scenario("patch C leaves a floor pickup to patch A: one stow, one retry", function()
    local wearer = setup_auto_hand(2)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    -- Pickable.OnPicked puts the item with TryPutItemWithAutoEquipCheck(item, picker, allowedSlots)
    -- (Pickable.cs:174): the pickable's own list, a table.
    pickable.OnPicked = function(picker, pick_stack, play_sound)
        world.pick_calls = world.pick_calls + 1
        return call_patched(PICKED, pickable, { picker = picker, pickDroppedStack = pick_stack, playSound = play_sound },
            function() return picker.Inventory.TryPutItemWithAutoEquipCheck(crate, picker, CRATE_SLOTS) end)
    end
    eq("picked", pick(wearer, pickable), true)
    eq("stowed once", world.stow_calls, 1)
    eq("OnPicked twice (patch A's retry)", world.pick_calls, 2)
    eq("the take twice", world.take_calls, 2)
    eq("only patch A replaced a result", world.replaced, 1)
    check("in both hands", holds_both(wearer, crate))
end)

scenario("a throwing engine call inside patch C turns auto hand off once; the put stays refused", function()
    local wearer = setup_auto_hand(2)
    world.free_hands_throws = true
    eq("refused", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("one off line", count_printed("[ProstheticsPlus] auto hand off: "), 1)
    check("names the error", printed("free hands broke"))
    world.free_hands_throws = false
    eq("off for the session", quick_take(wearer, container_item("metalcrate", CRATE_SLOTS)), false)
    eq("still one off line", count_printed("[ProstheticsPlus] auto hand off: "), 1)
end)

-- Auto hand on the medic arms -------------------------------------------------------------------------

local MEDIC_TOOLS = {
    medicarmprosthetic = { "medicarm_bonesaw", "medicarm_syringegun", "medicarm_pouch", FLASH },
    medicarmprosthetic_advanced = { "medicarm_bonesaw", "medicarm_advancedsyringegun", "medicarm_pouch", FLASH },
}
local MEDIC_ARMS = { "medicarmprosthetic", "medicarmprosthetic_advanced" }
local SAW, POUCH, MEDIC_FLASH = 1, 3, 4 -- the medic arms' tool slots (modes): saw, gun, pouch, flashlight

-- A medic arm (Items/medicarm.xml) holding its four tools, which it keeps in the hand (stuck, as
-- SwappableProsthetic makes them), with (advanced arm) its scanner among its components.
local function new_medic_arm(identifier)
    local extra = {}
    if identifier == "medicarmprosthetic_advanced" then extra[#extra + 1] = { Name = "StatusHUD" } end
    local arm = new_arm(identifier, MEDIC_TOOLS[identifier], { capacity = 4, components = extra })
    for i = 1, 4 do arm.OwnInventory.slots[i].stuck = true end
    return arm
end

-- A player wearing a medic arm on the left with the tool in `slot` out, in single player.
local function setup_medic_hand(identifier, slot, opts)
    opts = opts or {}
    load_mod(opts)
    local wearer = new_character({ player = opts.player, bot = opts.bot, any_full = opts.any_full })
    local arm = new_medic_arm(identifier)
    wear(wearer, arm, "Left")
    if slot then hold(wearer, arm, slot, "Left") end
    world.controlled = wearer
    return wearer, arm
end

local function medic_slots(identifier) return table.concat(MEDIC_TOOLS[identifier], ",") end

-- Gives a held tool its own container whose one Containable takes the listed tags or identifiers
-- minus the excluded tags (ItemContainer.CanBeContained -> RelatedItem.MatchesItem, excluded first).
local function give_tag_container(tool, items, excluded)
    local function tags_of(item)
        local set = { [item.Prefab.Identifier] = true }
        for tag in string.gmatch(item.Tags or "", "[^,]+") do set[tag] = true end
        return set
    end
    tool.OwnInventory = { Container = { CanBeContained = function(item)
        local tags = tags_of(item)
        for _, tag in ipairs(excluded or {}) do
            if tags[tag] then return false end
        end
        for _, tag in ipairs(items) do
            if tags[tag] then return true end
        end
        return false
    end } }
end

scenario("a medic arm's flashlight in its own hand is not the utility arm's on the other side", function()
    local utility, wearer
    load_mod({ setup = function()
        wearer = new_character()
        utility = new_arm("utilityarmprosthetic", ALL_FIVE)
        local medic = new_medic_arm("medicarmprosthetic")
        wear(wearer, utility, "Left")
        wear(wearer, medic, "Right")
        hold(wearer, medic, MEDIC_FLASH, "Right") -- the medic arm in flashlight mode
    end })
    tick(1.1)
    eq("the utility arm still gets its own flashlight", call_ids(), FLASH)
    check("into the utility arm", world.calls[1].inventory == utility.OwnInventory)
    flush()
    tick(1.0)
    eq("six tools", slot_ids(utility), SIX_IN_ORDER)
    eq("the medic arm keeps its flashlight in hand", in_hand(wearer, "Right"), FLASH)
end)

scenario("a utility arm's flashlight held by a bot in the other hand still counts as the arm's", function()
    local arm
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        arm = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(5) })
        wear(bot, arm, "Left")
        local flash = take_out(arm, 6)
        bot.Inventory.limbs.RightHand = flash
        flash.ParentInventory = bot.Inventory
    end })
    tick(5)
    eq("nothing queued", #world.calls, 0)
    eq("dropped", candidates(), 0)
end)

scenario("a battery for the medic arm's held flashlight does not stow it (patch B)", function()
    local wearer, arm = setup_medic_hand("medicarmprosthetic", MEDIC_FLASH)
    local flash = wearer.Inventory.limbs.LeftHand
    give_tag_container(flash, { "mobilebattery" })
    local battery = new_item("batterycell", "mobilebattery")
    battery.Components = { { Name = "Holdable", AllowedSlots = { SLOT.Any, SLOT.RightHand, SLOT.LeftHand } } }
    wearer.Inventory.AttemptToFreeHandsFor(battery, false)
    eq("not stowed", world.stow_calls, 0)
    eq("the flashlight stays in hand", in_hand(wearer, "Left"), FLASH)
    eq("arm keeps its other tools", slot_ids(arm), "medicarm_bonesaw,medicarm_syringegun,medicarm_pouch,-")
end)

for _, id in ipairs(MEDIC_ARMS) do
    for slot = 1, 3 do
        local tool = MEDIC_TOOLS[id][slot]
        scenario(id .. ": a crate picked with the " .. tool .. " out is stowed, retried, and comes back", function()
            local wearer, arm = setup_medic_hand(id, slot)
            local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
            eq("the pickup succeeds", pick(wearer, pickable), true)
            eq("tried twice (original and retry)", world.pick_calls, 2)
            eq("stowed once", world.stow_calls, 1)
            check("the crate is in both hands", wearer.Inventory.limbs.LeftHand == crate and wearer.Inventory.limbs.RightHand == crate)
            eq("the tool is inside the arm", slot_ids(arm), medic_slots(id))
            eq("one switch-back pending", pending_switch_backs(), 1)
            tick(1)
            eq("still carrying: no switch-back", in_hand(wearer, "Left"), "metalcrate")
            put_down(crate)
            tick(0.3)
            eq("the tool is back in the hand", in_hand(wearer, "Left"), tool)
            eq("nothing pending", pending_switch_backs(), 0)
        end)
    end

    scenario(id .. ": a one-handed item with the other hand full takes the arm's hand, then the tool returns", function()
        local wearer = setup_medic_hand(id, 2, { any_full = true })
        wearer.Inventory.limbs.RightHand = new_item("flashlight")
        local item, pickable = new_pickup("wrench", ONE_HANDED)
        eq("picked", pick(wearer, pickable), true)
        eq("one arm asked", world.stow_calls, 1)
        check("into the arm's hand", wearer.Inventory.limbs.LeftHand == item)
        put_down(item)
        tick(0.3)
        eq("the gun is back", in_hand(wearer, "Left"), MEDIC_TOOLS[id][2])
    end)

    scenario(id .. ": a retry that still fails puts the tool straight back", function()
        local wearer = setup_medic_hand(id, SAW)
        wearer.Inventory.limbs.RightHand = new_item("toolbox")
        local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        eq("the pickup fails", pick(wearer, pickable), false)
        eq("retried once", world.pick_calls, 2)
        eq("the saw is back in the hand at once", in_hand(wearer, "Left"), "medicarm_bonesaw")
        eq("nothing pending", pending_switch_backs(), 0)
    end)

    scenario(id .. ": a wearer who chose a mode meanwhile gets no switch-back", function()
        local wearer, arm = setup_medic_hand(id, POUCH)
        local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        pick(wearer, pickable)
        put_down(crate)
        hold(wearer, arm, SAW, "Left")
        tick(0.3)
        eq("forgotten", pending_switch_backs(), 0)
        bare_hand(wearer, arm, "Left")
        tick(1)
        eq("the pouch is not forced back", in_hand(wearer, "Left"), "-")
    end)

    scenario(id .. ": an arm taken off is forgotten", function()
        local wearer, arm = setup_medic_hand(id, 2)
        local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        pick(wearer, pickable)
        take_off(wearer, arm, "Left")
        put_down(crate)
        tick(0.3)
        eq("forgotten", pending_switch_backs(), 0)
        eq("nothing put in the hand", world.put_backs, 0)
    end)

    scenario(id .. ": a bot wearer is left alone", function()
        local wearer = setup_medic_hand(id, SAW, { player = false, bot = true })
        local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        eq("fails as in vanilla", pick(wearer, pickable), false)
        eq("no stow", world.stow_calls, 0)
        eq("result not replaced", world.replaced, 0)
        eq("the saw stays in the hand", in_hand(wearer, "Left"), "medicarm_bonesaw")
    end)

    scenario(id .. ": patch B: medicine dragged onto the held pouch stays for the pouch, a saw does not", function()
        local wearer = setup_medic_hand(id, POUCH)
        give_tag_container(wearer.Inventory.limbs.LeftHand, { "chem", "medical" }, { "tool", "weapon" })
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("antibleeding1", ONE_HANDED, "smallitem,medical"), false)
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("antidama1", ONE_HANDED, "smallitem,chem,medical,syringe,opiate"), false)
        eq("no stow for medicine", world.stow_calls, 0)
        eq("the pouch stays in hand", in_hand(wearer, "Left"), "medicarm_pouch")
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("bonesaw", ONE_HANDED, "smallitem,medical,tool"), false)
        eq("a medical tool the pouch refuses stows it", world.stow_calls, 1)
        eq("stowed", in_hand(wearer, "Left"), "-")
    end)

    scenario(id .. ": patch B: syringes dragged onto the held gun stay for the gun, other items do not", function()
        local wearer = setup_medic_hand(id, 2)
        give_tag_container(wearer.Inventory.limbs.LeftHand, { "syringe" })
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("antidama1", ONE_HANDED, "smallitem,chem,medical,syringe,opiate"), false)
        eq("no stow for a syringe", world.stow_calls, 0)
        eq("the gun stays in hand", in_hand(wearer, "Left"), MEDIC_TOOLS[id][2])
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("antibleeding1", ONE_HANDED, "smallitem,medical"), false)
        eq("a bandage the gun cannot take stows it", world.stow_calls, 1)
    end)

    scenario(id .. ": patch B: the held saw itself is never stowed for (saw surgery)", function()
        local wearer = setup_medic_hand(id, SAW)
        local saw = wearer.Inventory.limbs.LeftHand
        saw.Components = { { Name = "MeleeWeapon", AllowedSlots = { SLOT.RightHand, SLOT.LeftHand } } }
        wearer.Inventory.AttemptToFreeHandsFor(saw, false)
        eq("no stow", world.stow_calls, 0)
        eq("the saw stays in hand", in_hand(wearer, "Left"), "medicarm_bonesaw")
        eq("nothing pending", pending_switch_backs(), 0)
        eq("no pickup", world.pick_calls, 0)
    end)

    scenario(id .. ": patch B on a multiplayer client does not stow", function()
        local wearer = setup_medic_hand(id, POUCH, { client = true, multiplayer = true })
        wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED), false)
        eq("only the original ran", world.free_hands_calls, 1)
        eq("the pouch stays in hand", in_hand(wearer, "Left"), "medicarm_pouch")
    end)

    scenario(id .. ": an item in its hand that is not its own tool is not stowed", function()
        local wearer, arm = setup_medic_hand(id, nil)
        local other = new_item("utilityarm_wrench") -- another arm's tool, in this arm's hand
        other.stuck = true
        wearer.Inventory.limbs.LeftHand = other
        wearer.Inventory.limbs.RightHand = new_item("toolbox")
        local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        eq("fails as in vanilla", pick(wearer, pickable), false)
        eq("no stow", world.stow_calls, 0)
        eq("the arm is untouched", slot_ids(arm), medic_slots(id))
    end)
end

scenario("a utility arm and a medic arm: an item for one hand stows only that arm", function()
    load_mod()
    local wearer = new_character({ any_full = true })
    local utility = new_arm("utilityarmprosthetic", ALL_SIX, { linked = linked(6) })
    local medic = new_medic_arm("medicarmprosthetic")
    wear(wearer, utility, "Left")
    wear(wearer, medic, "Right")
    hold(wearer, utility, 2, "Left")
    hold(wearer, medic, SAW, "Right")
    world.controlled = wearer
    local item, pickable = new_pickup("rightglove", { SLOT.RightHand })
    eq("picked", pick(wearer, pickable), true)
    eq("one arm asked", world.stow_calls, 1)
    check("into the right hand", wearer.Inventory.limbs.RightHand == item)
    eq("the utility arm's wrench never left", in_hand(wearer, "Left"), ORIGINALS[2])
    put_down(item)
    tick(0.3)
    eq("the saw is back", in_hand(wearer, "Right"), "medicarm_bonesaw")
    -- An inventory drag onto the utility arm's hand stows only the utility arm.
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("leftglove", { SLOT.LeftHand }), false)
    eq("the utility arm stowed", in_hand(wearer, "Left"), "-")
    eq("the saw stays out", in_hand(wearer, "Right"), "medicarm_bonesaw")
end)

scenario("a utility arm and an advanced medic arm: a crate stows both tools and both come back", function()
    load_mod()
    local wearer = new_character()
    local utility = new_arm("utilityarmprosthetic_damaged", ALL_SIX, { linked = linked(6) })
    local medic = new_medic_arm("medicarmprosthetic_advanced")
    wear(wearer, utility, "Left")
    wear(wearer, medic, "Right")
    hold(wearer, utility, 4, "Left")
    hold(wearer, medic, 2, "Right")
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("picked", pick(wearer, pickable), true)
    eq("two pending", pending_switch_backs(), 2)
    put_down(crate)
    tick(0.3)
    eq("cutter back", in_hand(wearer, "Left"), CUTTER)
    eq("advanced gun back", in_hand(wearer, "Right"), "medicarm_advancedsyringegun")
end)

scenario("the upgrade step takes medic arms, worn or not, and leaves complete ones alone", function()
    local worn, loose, wearer
    load_mod({ setup = function()
        worn = new_medic_arm("medicarmprosthetic")
        loose = new_medic_arm("medicarmprosthetic_advanced")
        wearer = new_character()
        wear(wearer, worn, "Left")
        hold(wearer, worn, SAW, "Left")
    end })
    eq("both are candidates at load", candidates(), 2)
    fire("item.created", new_medic_arm("medicarmprosthetic"))
    fire("roundStart")
    eq("all three after round start", candidates(), 3)
    tick(3)
    eq("every complete arm dropped", candidates(), 0)
    eq("nothing queued", #world.calls, 0)
    eq("no stow", world.stow_calls, 0)
    eq("the saw stays out", in_hand(wearer, "Left"), "medicarm_bonesaw")
    eq("both arms untouched", slot_ids(worn) .. "|" .. slot_ids(loose),
        "-,medicarm_syringegun,medicarm_pouch," .. FLASH .. "|" .. medic_slots("medicarmprosthetic_advanced"))
    eq("no unexpected-item line", count_printed("unexpected item"), 0)
end)

-- Auto hand on the Diver's Arm ----------------------------------------------------------------------

local DIVER_ID = "diverarmprosthetic"
local LAUNCHER = "diverarm_flarelauncher"
local DIVER_TOOLS = { "diverarm_harpoongun", "diverarm_knife", "diverarm_sonar", FLASH, LAUNCHER }
local DIVER_SLOTS = table.concat(DIVER_TOOLS, ",")
local GUN, KNIFE, SONAR, DIVER_FLASH = 1, 2, 3, 4 -- the Diver's Arm's tool slots (modes); 5 the launcher

-- A Diver's Arm (Items/diverarm.xml) holding its five tools, stuck in the hand as SwappableProsthetic
-- makes them.
local function new_diver_arm()
    local arm = new_arm(DIVER_ID, DIVER_TOOLS, { capacity = 5 })
    for i = 1, 5 do arm.OwnInventory.slots[i].stuck = true end
    return arm
end

-- A player wearing a Diver's Arm on the left with the tool in `slot` out, in single player.
local function setup_diver_hand(slot, opts)
    opts = opts or {}
    load_mod(opts)
    local wearer = new_character({ player = opts.player, bot = opts.bot, any_full = opts.any_full })
    local arm = new_diver_arm()
    wear(wearer, arm, "Left")
    if slot then hold(wearer, arm, slot, "Left") end
    world.controlled = wearer
    return wearer, arm
end

for slot = 1, 3 do
    local tool = DIVER_TOOLS[slot]
    scenario(DIVER_ID .. ": a crate picked with the " .. tool .. " out is stowed, retried, and comes back", function()
        local wearer, arm = setup_diver_hand(slot)
        local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
        eq("the pickup succeeds", pick(wearer, pickable), true)
        eq("tried twice (original and retry)", world.pick_calls, 2)
        eq("stowed once", world.stow_calls, 1)
        check("the crate is in both hands", wearer.Inventory.limbs.LeftHand == crate and wearer.Inventory.limbs.RightHand == crate)
        eq("the tool is inside the arm", slot_ids(arm), DIVER_SLOTS)
        eq("one switch-back pending", pending_switch_backs(), 1)
        tick(1)
        eq("still carrying: no switch-back", in_hand(wearer, "Left"), "metalcrate")
        put_down(crate)
        tick(0.3)
        eq("the tool is back in the hand", in_hand(wearer, "Left"), tool)
        eq("nothing pending", pending_switch_backs(), 0)
    end)
end

scenario(DIVER_ID .. ": a wearer who chose a mode meanwhile gets no switch-back", function()
    local wearer, arm = setup_diver_hand(SONAR)
    local crate, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    pick(wearer, pickable)
    put_down(crate)
    hold(wearer, arm, KNIFE, "Left")
    tick(0.3)
    eq("forgotten", pending_switch_backs(), 0)
    eq("the knife the wearer chose stays", in_hand(wearer, "Left"), "diverarm_knife")
end)

scenario(DIVER_ID .. ": patch B: a spear dragged onto the held gun stays for the gun, other items do not", function()
    local wearer = setup_diver_hand(GUN)
    -- The harpoon gun's container takes harpoonammo, and a flashlight in its sub-slot.
    give_tag_container(wearer.Inventory.limbs.LeftHand, { "harpoonammo", "flashlight" })
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("spear", ONE_HANDED, "smallitem,harpoonammo"), false)
    eq("no stow for a spear", world.stow_calls, 0)
    eq("the gun stays in hand", in_hand(wearer, "Left"), "diverarm_harpoongun")
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("wrench", ONE_HANDED, "smallitem,tool"), false)
    eq("a wrench the gun cannot take stows it", world.stow_calls, 1)
    eq("stowed", in_hand(wearer, "Left"), "-")
end)

scenario(DIVER_ID .. ": patch B: a battery dragged onto the held sonar stays for the sonar, other items do not", function()
    local wearer = setup_diver_hand(SONAR)
    give_tag_container(wearer.Inventory.limbs.LeftHand, { "mobilebattery" })
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("batterycell", ONE_HANDED, "smallitem,mobilebattery"), false)
    eq("no stow for a battery", world.stow_calls, 0)
    eq("the sonar stays in hand", in_hand(wearer, "Left"), "diverarm_sonar")
    wearer.Inventory.AttemptToFreeHandsFor(new_pickup("spear", ONE_HANDED, "smallitem,harpoonammo"), false)
    eq("a spear the sonar cannot take stows it", world.stow_calls, 1)
end)

scenario(DIVER_ID .. ": a bot wearer is left alone", function()
    local wearer = setup_diver_hand(KNIFE, { player = false, bot = true })
    local _, pickable = new_pickup("metalcrate", CRATE_SLOTS)
    eq("fails as in vanilla", pick(wearer, pickable), false)
    eq("no stow", world.stow_calls, 0)
    eq("the knife stays in the hand", in_hand(wearer, "Left"), "diverarm_knife")
end)

-- Another mod's After-patch on Pickable.OnPicked (with its own retry) may run before this one: its
-- retry already put the item in the picker's hands while OriginalReturnValue is still false.
scenario("patch A: an item another mod's retry already put in the picker's inventory is left alone", function()
    local wearer, arm = setup_diver_hand(GUN, { any_full = true })
    local item = new_item("wrench")
    local pickable = { Name = "Holdable", Item = item, AllowedSlots = ONE_HANDED }
    pickable.OnPicked = function(picker, pick_stack, play_sound)
        world.pick_calls = world.pick_calls + 1
        return call_patched(PICKED, pickable, { picker = picker, pickDroppedStack = pick_stack, playSound = play_sound },
            function()
                -- The other mod's retry: the item lands in the free right hand; the original failed.
                wearer.Inventory.limbs.RightHand = item
                item.ParentInventory = picker.Inventory
                return false
            end)
    end
    item.Components = { pickable }
    eq("the original result stands", pick(wearer, pickable), false)
    eq("no retry", world.pick_calls, 1)
    eq("no stow", world.stow_calls, 0)
    eq("result not replaced", world.replaced, 0)
    eq("the gun stays out", in_hand(wearer, "Left"), "diverarm_harpoongun")
    eq("the item stays where the other mod put it", in_hand(wearer, "Right"), "wrench")
    eq("nothing pending", pending_switch_backs(), 0)
    eq("the arm is untouched", slot_ids(arm), "-,diverarm_knife,diverarm_sonar," .. FLASH .. "," .. LAUNCHER)
end)

scenario("auto hand serves exactly the package's eleven arms, each with its tools in mode order", function()
    load_mod()
    local ids = {}
    for id in pairs(ProstheticsPlus.AutoHand.ARM_TOOLS) do ids[#ids + 1] = id end
    table.sort(ids)
    eq("the arms", table.concat(ids, ","),
        "armbladeprosthetic,diverarmprosthetic,flamerarmprosthetic,kinetichammerprosthetic,medicarmprosthetic,"
        .. "medicarmprosthetic_advanced,prosthetic_propulsionarm,prosthetichmgarm,securityarmprosthetic,"
        .. "utilityarmprosthetic,utilityarmprosthetic_damaged")
    eq("the Diver's Arm's tools", table.concat(ProstheticsPlus.AutoHand.ARM_TOOLS.diverarmprosthetic, ","), DIVER_SLOTS)
    eq("the utility arm's tools", table.concat(ProstheticsPlus.AutoHand.ARM_TOOLS.utilityarmprosthetic, ","), SIX_IN_ORDER)
    eq("the advanced arm's tools", table.concat(ProstheticsPlus.AutoHand.ARM_TOOLS.medicarmprosthetic_advanced, ","),
        medic_slots("medicarmprosthetic_advanced"))
end)

-- The upgrade step on every arm of the package ------------------------------------------------------
-- Each arm (Lua/core.lua, UAP.ARMS) in mode order, and how many of its first tools every saved arm has had
-- (its base tools); each shorter list after them is an older version's arm, which gets the rest.
local UPGRADES = {
    { id = "utilityarmprosthetic", tools = ALL_SIX, base = 3 },
    { id = "utilityarmprosthetic_damaged", tools = ALL_SIX, base = 3 },
    { id = "medicarmprosthetic", tools = MEDIC_TOOLS.medicarmprosthetic, base = 3 },
    { id = "medicarmprosthetic_advanced", tools = MEDIC_TOOLS.medicarmprosthetic_advanced, base = 3 },
    { id = DIVER_ID, tools = DIVER_TOOLS, base = 3 },
    { id = "securityarmprosthetic", tools = { "securityarm_stunbaton", FLASH }, base = 1 },
    { id = "flamerarmprosthetic", tools = { "flamerarm_flamer", FLASH }, base = 1 },
    { id = "prosthetichmgarm", tools = { "prosthetichmgarm_hmg", FLASH }, base = 1 },
    { id = "kinetichammerprosthetic", tools = { "kinetichammer", FLASH }, base = 1 },
    { id = "armbladeprosthetic", tools = { "armblade_blade", FLASH }, base = 1 },
    { id = "prosthetic_propulsionarm", tools = { "prosthetic_propulsionarm_propulsionitem", FLASH }, base = 1 },
}

local function first(list, n)
    local out = {}
    for i = 1, n do out[i] = list[i] end
    return out
end

local function joined(list, from)
    local out = {}
    for i = from, #list do out[#out + 1] = list[i] end
    return table.concat(out, ",")
end

scenario("the step's own lists are each arm's tools in mode order, base first", function()
    load_mod()
    local UAP = ProstheticsPlus
    local ids = {}
    for id in pairs(UAP.ARMS) do ids[#ids + 1] = id end
    table.sort(ids)
    eq("the arms", table.concat(ids, ","), "armbladeprosthetic,diverarmprosthetic,flamerarmprosthetic,"
        .. "kinetichammerprosthetic,medicarmprosthetic,medicarmprosthetic_advanced,prosthetic_propulsionarm,"
        .. "prosthetichmgarm,securityarmprosthetic,utilityarmprosthetic,utilityarmprosthetic_damaged")
    for _, case in ipairs(UPGRADES) do
        local kind = UAP.ARMS[case.id]
        eq(case.id .. ": tools", table.concat(kind.tools, ","), table.concat(case.tools, ","))
        eq(case.id .. ": base", table.concat(kind.base, ","), table.concat(first(case.tools, case.base), ","))
        eq(case.id .. ": the same as auto hand's", table.concat(UAP.AutoHand.ARM_TOOLS[case.id], ","),
            table.concat(case.tools, ","))
    end
end)

for _, case in ipairs(UPGRADES) do
    local n = #case.tools
    for have = case.base, n - 1 do
        scenario(case.id .. " saved with " .. have .. " tools gets the rest once, in its own slots", function()
            local arm
            load_mod({ setup = function()
                arm = new_arm(case.id, first(case.tools, have), { capacity = n })
            end })
            eq("a candidate", candidates(), 1)
            tick(1.1)
            eq("queued the missing tools in mode order", call_ids(), joined(case.tools, have + 1))
            flush()
            eq("each tool in its own slot: the old modes keep their numbers", slot_ids(arm),
                table.concat(case.tools, ","))
            tick(1.0)
            eq("tool list refreshed", arm.swappable.linkedItems, nil)
            eq("one upgrade line", count_printed(case.id .. " #" .. arm.ID .. ": added "), 1)
            eq("dropped once done", candidates(), 0)
            local calls = #world.calls
            -- Run again: a later scan, the arm created again, the next round.
            ProstheticsPlus.scan()
            fire("item.created", arm)
            tick(3)
            fire("roundStart")
            tick(3)
            eq("nothing added twice", #world.calls, calls)
            eq("still each tool once", slot_ids(arm), table.concat(case.tools, ","))
        end)
    end

    scenario(case.id .. " saved with its base tools and one in hand: stowed, upgraded, handed back", function()
        local arm, wearer
        load_mod({ setup = function()
            arm = new_arm(case.id, first(case.tools, case.base), { capacity = n })
            -- Stuck in the hand as SwappableProsthetic makes the arm's tools.
            for i = 1, n do
                if arm.OwnInventory.slots[i] then arm.OwnInventory.slots[i].stuck = true end
            end
            wearer = new_character()
            wear(wearer, arm, "Left")
            hold(wearer, arm, 1, "Left")
        end })
        tick(1.05)
        eq("stowed once", world.stow_calls, 1)
        eq("queued in the same pass", call_ids(), joined(case.tools, case.base + 1))
        flush()
        eq("every tool in its own slot", slot_ids(arm), table.concat(case.tools, ","))
        tick(1.0)
        eq("the first tool is back in hand", in_hand(wearer, "Left"), case.tools[1])
        eq("dropped", candidates(), 0)
        local calls = #world.calls
        tick(5)
        fire("roundStart")
        tick(5)
        eq("nothing added twice", #world.calls, calls)
    end)

    scenario(case.id .. " with every tool and one in hand is left alone", function()
        local arm, wearer
        load_mod({ setup = function()
            arm = new_arm(case.id, case.tools, { capacity = n })
            wearer = new_character()
            wear(wearer, arm, "Right")
            hold(wearer, arm, n, "Right")
        end })
        tick(5)
        eq("nothing queued", #world.calls, 0)
        eq("no stow", world.stow_calls, 0)
        eq("the tool stays out", in_hand(wearer, "Right"), case.tools[n])
        eq("dropped", candidates(), 0)
    end)
end

scenario("a dedicated server (SERVER, multiplayer) gives a four-tool Diver's Arm its flare launcher", function()
    local arm
    load_mod({ client = false, server = true, multiplayer = true,
        setup = function() arm = new_arm(DIVER_ID, first(DIVER_TOOLS, 4), { capacity = 5 }) end })
    tick(1.1)
    eq("queued on the server", call_ids(), LAUNCHER)
    flush()
    tick(1.0)
    eq("mode 5", slot_ids(arm), DIVER_SLOTS)
    check("upgrade line", printed(DIVER_ID .. " #" .. arm.ID .. ": added flare launcher; the new modes are ready."))
end)

scenario("a utility crowbar in the hand under a medic arm still counts as the utility arm's", function()
    local utility, medic, wearer
    load_mod({ setup = function()
        utility = new_arm("utilityarmprosthetic", ALL_SIX)
        medic = new_medic_arm("medicarmprosthetic")
        wearer = new_character()
        wear(wearer, utility, "Left")
        wear(wearer, medic, "Right")
        -- A bot's equip put the utility arm's crowbar in the medic arm's hand.
        local crowbar = take_out(utility, 5)
        wearer.Inventory.limbs.RightHand = crowbar
        crowbar.ParentInventory = wearer.Inventory
        utility.swappable.linkedItems = linked(5)
    end })
    tick(5)
    eq("no second crowbar", #world.calls, 0)
    eq("the utility arm keeps its five", slot_ids(utility), "utilityarm_screwdriver,utilityarm_wrench,"
        .. "utilityarm_weldingtool,utilityarm_plasmacutter,-,armflashlight")
end)

scenario("an arm with fewer slots than its tools (another mod's arm) is left alone", function()
    load_mod({ setup = function() new_arm(DIVER_ID, first(DIVER_TOOLS, 4), { capacity = 4 }) end })
    tick(2)
    eq("nothing queued", #world.calls, 0)
    eq("one line", count_printed("has 4 tool slots, not 5"), 1)
end)

-- A tool in the opposite hand under a package arm that already holds its own copy ---------------------
-- After a load an arm's list holds only its container and its own hand (SwappableProsthetic.cs:203-214),
-- so a tool of this arm held in the other hand is out of sight. When the arm worn on that side owns that
-- identifier but already holds one inside, the one in its hand may be this arm's: the arm waits (nothing
-- queued, dropped for the round) instead of risking a duplicate or refreshing that tool out of its modes.

-- The other side's arm for these scenarios, by kind.
local OTHER_ARMS = {
    { name = "a medic arm", make = function() return new_medic_arm("medicarmprosthetic") end, flash = MEDIC_FLASH },
    { name = "a Diver's Arm", make = new_diver_arm, flash = DIVER_FLASH },
}

scenario("two utility arms, a five-tool arm's cutter in the other arm's hand, list rebuilt to four: nothing queued", function()
    local left, right, cutter
    load_mod({ setup = function()
        local bot = new_character({ bot = true, player = false })
        left = new_arm("utilityarmprosthetic", ALL_FIVE)
        right = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        wear(bot, left, "Left")
        wear(bot, right, "Right")
        cutter = take_out(left, 4)
        bot.Inventory.limbs.RightHand = cutter -- the right arm's own cutter is inside it
        cutter.ParentInventory = bot.Inventory
        left.swappable.linkedItems = linked_tools(left) -- rebuilt after a load: the four tools inside
    end })
    tick(5)
    eq("nothing queued for the left arm", calls_into(left.OwnInventory), "")
    eq("no second cutter", count_printed("added plasma cutter"), 0)
    eq("the left arm dropped for the round", ProstheticsPlus.state.arms[left.ID], nil)
    eq("the left arm untouched", slot_ids(left), table.concat({ ORIGINALS[1], ORIGINALS[2], ORIGINALS[3], "-", CROWBAR, "-" }, ","))
    tick(5)
    eq("never queued later", calls_into(left.OwnInventory), "")
end)

for _, kind in ipairs(OTHER_ARMS) do
    scenario("a utility arm's flashlight in " .. kind.name .. "'s hand, its own inside, list rebuilt to five: nothing queued", function()
        local utility
        load_mod({ setup = function()
            local wearer = new_character()
            utility = new_arm("utilityarmprosthetic", ALL_FIVE)
            utility.swappable.linkedItems = linked_tools(utility) -- rebuilt after a load: five, no flashlight
            local other = kind.make()
            wear(wearer, utility, "Left")
            wear(wearer, other, "Right")
            local flashlight = new_item(FLASH) -- the utility arm's flashlight, held on the other side
            wearer.Inventory.limbs.RightHand = flashlight
            flashlight.ParentInventory = wearer.Inventory
        end })
        tick(5)
        eq("nothing queued", call_ids(), "")
        eq("no second flashlight", count_printed("added flashlight"), 0)
        eq("the utility arm dropped for the round", ProstheticsPlus.state.arms[utility.ID], nil)
    end)

    scenario(kind.name .. "'s own flashlight in its own hand: the five-tool utility arm still gets its flashlight", function()
        local utility, wearer
        load_mod({ setup = function()
            wearer = new_character()
            utility = new_arm("utilityarmprosthetic", ALL_FIVE)
            local other = kind.make()
            wear(wearer, utility, "Left")
            wear(wearer, other, "Right")
            hold(wearer, other, kind.flash, "Right") -- its container now has no flashlight
        end })
        tick(1.1)
        eq("the flashlight, once", calls_into(utility.OwnInventory), FLASH)
        flush()
        tick(1.0)
        eq("six tools", slot_ids(utility), SIX_IN_ORDER)
        eq("the other arm keeps its flashlight in hand", in_hand(wearer, "Right"), FLASH)
    end)
end

scenario("two worn five-tool utility arms each holding its own tool each get one flashlight", function()
    local left, right, wearer
    load_mod({ setup = function()
        wearer = new_character()
        left = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        right = new_arm("utilityarmprosthetic", ALL_FIVE, { linked = linked(5) })
        wear(wearer, left, "Left")
        wear(wearer, right, "Right")
        hold(wearer, left, 4, "Left")
        hold(wearer, right, 5, "Right")
    end })
    tick(1.1)
    eq("the left arm: one flashlight", calls_into(left.OwnInventory), FLASH)
    eq("the right arm: one flashlight", calls_into(right.OwnInventory), FLASH)
    flush()
    tick(2)
    eq("the cutter back in the left hand", in_hand(wearer, "Left"), CUTTER)
    eq("the crowbar back in the right hand", in_hand(wearer, "Right"), CROWBAR)
    eq("two spawns in all", #world.calls, 2)
end)

-- Runner ------------------------------------------------------------------------------------------

for _, s in ipairs(scenarios) do
    current = s.name
    local ok, err = xpcall(s.fn, debug.traceback)
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. current .. "] " .. tostring(err))
    end
end

print = real_print
for _, name in ipairs(stub_globals) do _G[name] = nil end
ProstheticsPlus = nil
return passed, failed
