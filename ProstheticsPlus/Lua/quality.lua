-- Prosthetics Plus arm quality: each arm's quality level goes to its built-in tools, and the Diver's Arm harpoon
-- gun's gun slot (Items/diverarm.xml) gives the gun the stored Harpoon Gun's or Harpoon Coil-Rifle's quality and,
-- for the coil-rifle, its firing values. Loaded by Lua/Autorun/init.lua after Lua/mount.lua (it uses
-- UAP.identifier_of, UAP.to_array, UAP.hand_item, UAP.is_deconstructor and AutoHand.ARM_TOOLS / is_own_tool, and
-- Battery.of / share from Lua/battery.lua, loaded before any install);
-- its state is ProstheticsPlus.Quality.
--
-- Nothing is spawned, swapped or saved: every machine that runs the mod's Lua (single player, a server, a
-- client) works the values out from what it sees, because the game syncs an item's quality only in its spawn
-- data (Item.cs:311, client Item.cs:2435) and never syncs a later change. Without LuaCs the tools keep the
-- quality they were made or saved with, the gun keeps its own firing values and the gun slot takes nothing.
--   * Hand-down: a built-in tool's quality level is its arm's (Item.Quality, which only writes an item that has a
--     Quality component, Item.cs:1074-1087). An arm's tools are the items in its container and the tool in the
--     hand the worn arm works, each one only when it is that arm's own tool by identifier (AutoHand.ARM_TOOLS): a
--     weapon mounted on a Security Arm (Lua/mount.lua) is never one, so it keeps its own quality. The tool in the
--     hand is found from the worn arm (UAP.hand_item: the hand on the arm's side) and proven the arm's by its
--     identifier alone, not by its ProstheticSwappableIndex or the arm's tool list: a multiplayer client never
--     sets the index (only SwappableProsthetic.InitializeLinkedItems does, SwappableProsthetic.cs:246-253, which
--     Update skips on a client, :121-125), and the list is not built until the arm's first Update after a load.
--     Done when a tool goes into an arm (the
--     ItemContainer.OnItemContained After-patch), one frame after an arm or tool is created (item.created fires
--     in the Item constructor, before a fabricated or synced item gets its quality), at round start and at load
--     while a round runs.
--   * The gun slot: the slot's Containable lists harpoongun and harpooncoilrifle and also excludes both, so it
--     takes nothing without Lua (RelatedItem.MatchesItem checks the exclusion first, RelatedItem.cs:172-194).
--     Each gun's RelatedItem is its own (ItemContainer.cs:358-392) and the exclusion is not saved (only
--     RequiredItems are, ItemComponent.cs:1223-1245), so this file lifts it on each gun at item.created, round
--     start and load (RelatedItem.JoinedExcludedIdentifiers, public). The spear and flashlight slots are not
--     touched.
--   * The stored gun (every process; the slot's content is synced by the game): whenever it changes (the
--     OnItemContained and OnItemRemoved After-patches on the gun), the gun's quality is the stored gun's, or the
--     arm's when the slot is empty; with a coil-rifle stored and power (below) the gun's RangedWeapon takes the
--     coil-rifle's launchimpulse, maxchargetime, reload, weapondamagemodifier, spread, unskilledspread and
--     holdtrigger, and otherwise its own. Both sets of values are read from the prefabs' XML (ItemPrefab.ConfigElement), with
--     the C# default for an absent attribute (RangedWeapon.cs:27-105), so taking the coil-rifle out restores the
--     gun's values exactly. WeaponDamageModifier and MaxChargeTime have private setters, made reachable at
--     install (LuaUserData.MakePropertyAccessible); a value that cannot be set is logged once and left as it is.
--     HoldTrigger also switches on the coil-rifle look (the gun's DecorativeSprites' conditional). Spear
--     capacity and the shot sound stay the gun's. WeaponDamageModifier and MaxChargeTime are saved with the item
--     (IsPropertySaveable.Yes), so every gun gets its own values back before the campaign saves: at round end,
--     and at single-player Save & Quit, which saves without ending the round (GameMain.QuitToMainMenu,
--     client GameMain.cs:1190-1204: a Before-patch on CampaignMode.HandleSaveAndQuit, which it calls first).
--     A stored gun's spears stay in it: the gun fires its own spears first and then the stored gun's
--     (RangedWeapon.cs:353-379 looks in contained items' contents too).
--   * Coil power (every process; battery Condition is synced by the game, Item.cs:2601-2618): the coil-rifle's
--     values and look need the arm's one battery, the one that feeds the arm light (Lua/battery.lua: Battery.of,
--     the cell in the arm's flashlight inside the arm or in the arm's battery tool out; Lua/armlight.lua:
--     ArmLight.has_charge; read, not copied). No flashlight, no battery or an empty one: the gun fires with its
--     own values and look, and keeps the stored coil-rifle's quality. A stored Harpoon Gun needs no battery.
--     Re-evaluated whenever the gun is evaluated, and on each think for the guns holding a coil-rifle (a battery
--     going in, out or running out, or the flashlight leaving the arm, fires no patch here; the check is a table
--     lookup and a few reads per such gun).
--   * The shot's cost (where the game is authoritative: single player, a server process): an After-patch on
--     RangedWeapon.Use(float, Character) that returned true (a shot: the reload timer set and the charge spent,
--     RangedWeapon.cs:245-345; false for no user, aim or reload blocking and an uncharged trigger, :248-250, and
--     Item.UseItemComponent applies the coil-rifle's own OnUse effects only then, Item.cs:3756-3764) takes from
--     the arm's battery, for a gun with coil values on, what the real coil-rifle's shot takes: the Condition of
--     its prefab's OnUse StatusEffect on a contained item (weapons.xml: -8.3, "12 usages"), read from its XML,
--     times the arm's quality share (Battery.share: 100% normal to 50% masterwork, Lua/battery.lua).
--     A shot that empties the battery turns the coil values off for the next shot.
--   * No selling, no deconstructing (every process, public reads only, on while the rest is off): an After-patch
--     on CargoManager.IsItemSellable refuses a Diver's Arm whose gun holds a stored gun, that gun, and the stored
--     gun inside it (the sale would remove a tool, which deletes what it holds); an After-patch on
--     ItemInventory.CanBePutInSlot refuses such an arm going into a deconstructor (which removes the arm's
--     contents, removecontaineditemsondeconstruct), a gun going into the gun slot of a harpoon gun tool inside a
--     deconstructor, and, while this file is off, any gun going into the gun slot. A check that raises while it
--     looks at a Diver's Arm or a gun put refuses.
-- Every patch, hook and engine call is wrapped: a failure logs "arm quality off: <reason>" once, closes every
-- gun slot again, gives every gun its own firing values back (best effort) and stops the rest. Tools keep the
-- quality they have. The two refusal patches are registered first, so they stay on.

local UAP = ProstheticsPlus
local Q = UAP.Quality or {}
UAP.Quality = Q

Q.ARM_ID = "diverarmprosthetic"
Q.GUN = "diverarm_harpoongun"
Q.GUN_SLOT = 2 -- after the spears (0) and the flashlight (1)
Q.COIL = "harpooncoilrifle"
Q.STORED = { harpoongun = true, harpooncoilrifle = true }
Q.CLOSED = "harpoongun,harpooncoilrifle" -- the slot's excludeditems in Items/diverarm.xml
Q.SLOT_TYPES = { "Barotrauma.Item", "System.Int32", "System.Boolean", "System.Boolean" }
Q.RANGED_WEAPON = "Barotrauma.Items.Components.RangedWeapon"
-- The coil-rifle's firing values the gun takes: the RangedWeapon property, its XML attribute, the C# default for
-- an absent attribute (RangedWeapon.cs), and whether its setter is private.
Q.STATS = {
    { prop = "LaunchImpulse", attr = "launchimpulse", default = 0.0 },
    { prop = "MaxChargeTime", attr = "maxchargetime", default = 0.0, private = true },
    { prop = "Reload", attr = "reload", default = 1.0 },
    { prop = "WeaponDamageModifier", attr = "weapondamagemodifier", default = 1.0, private = true },
    { prop = "Spread", attr = "spread", default = 0.0 },
    { prop = "UnskilledSpread", attr = "unskilledspread", default = 0.0 },
    { prop = "HoldTrigger", attr = "holdtrigger", default = false },
}

Q.USE_TYPES = { "System.Single", "Barotrauma.Character" }

function Q.reset()
    Q.pending = {}   -- item ID -> item created this frame, handed its quality at the next think
    Q.coil_guns = {} -- gun ID -> gun holding a coil-rifle, checked for power each think
    Q.powered = {}   -- gun ID -> true while the gun has the coil-rifle's values
end

Q.unsettable = Q.unsettable or {} -- property -> true once it could not be made reachable or set
Q.values = Q.values or {}         -- prefab identifier -> { property -> value } from its XML
Q.costs = Q.costs or {}           -- prefab identifier -> battery Condition change per shot, from its XML

local function id_of(item)
    return tostring(item.Prefab.Identifier)
end

local function is_gun(item)
    return item ~= nil and id_of(item) == Q.GUN
end

local function is_stored_kind(item)
    return item ~= nil and Q.STORED[id_of(item)] == true
end

-- Every gun slot is closed again and every gun gets its own values, one at a time, best effort.
local function close_all()
    local ok, items = pcall(function() return UAP.to_array(Item.ItemList) end)
    if not ok then return end
    for _, item in ipairs(items) do
        pcall(function()
            if is_gun(item) then
                Q.set_open(item, false)
                Q.set_stats(item, nil)
            end
        end)
    end
end

-- Turns the module off for the session, logging the reason once. The refusals stay on.
function Q.fail(err)
    if Q.enabled == false then return end
    Q.enabled = false
    UAP.Log("arm quality off: " .. tostring(err))
    Q.reset()
    close_all()
end

-- Reading the world -----------------------------------------------------------------------------------

-- True for one of the package's arms (AutoHand.ARM_TOOLS).
function Q.is_arm(item)
    return item ~= nil and UAP.AutoHand.ARM_TOOLS[id_of(item)] ~= nil
end

-- The arm's own tools: those in its container and the one in the hand the worn arm works, each an own tool by
-- identifier (no tool index: a client has none). Never a weapon mounted on a Security Arm, which is not one.
function Q.tools_of(arm)
    local out = {}
    local inventory = arm.OwnInventory
    for i = 0, inventory.Capacity - 1 do
        local tool = inventory.GetItemAt(i)
        if tool ~= nil and UAP.AutoHand.is_own_tool(arm, tool) then out[#out + 1] = tool end
    end
    local held = UAP.hand_item(arm)
    if held ~= nil and UAP.AutoHand.is_own_tool(arm, held) then
        out[#out + 1] = held
    end
    return out
end

-- The arm `tool` belongs to: the arm it is in, or the arm worn on the side of the hand that holds it. Nil for
-- anything else.
function Q.arm_of(tool)
    local parent = tool.Container
    if parent ~= nil then
        if Q.is_arm(parent) and UAP.AutoHand.is_own_tool(parent, tool) then return parent end
        return nil
    end
    local inventory = tool.ParentInventory
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        -- A crate's inventory has no GetItemInLimbSlot: the read raises, and the tool has no arm.
        local read, held = pcall(function() return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end)
        if not read then return nil end
        if held ~= nil and held.ID == tool.ID then
            local arm = inventory.GetItemInLimbSlot(InvSlotType[side.prosthetic])
            if arm ~= nil and Q.is_arm(arm) and UAP.AutoHand.is_own_tool(arm, tool) then return arm end
        end
    end
    return nil
end

-- The gun in the gun slot, or nil.
function Q.stored(tool)
    return tool.OwnInventory.GetItemAt(Q.GUN_SLOT)
end

-- True when `arm` (a Diver's Arm) has its gun, in it or in its hand, holding a stored gun.
function Q.arm_holds_gun(arm)
    local inventory = arm.OwnInventory
    for i = 0, inventory.Capacity - 1 do
        local tool = inventory.GetItemAt(i)
        if is_gun(tool) and Q.stored(tool) ~= nil then return true end
    end
    local held = UAP.hand_item(arm)
    return is_gun(held) and Q.stored(held) ~= nil
end

local function component_of(item, name)
    for _, component in ipairs(UAP.to_array(item.Components)) do
        if tostring(component.Name) == name then return component end
    end
    error("the " .. id_of(item) .. " has no " .. name)
end

-- The firing values in a prefab's RangedWeapon element, read once per identifier.
function Q.values_of(item)
    local id = id_of(item)
    local values = Q.values[id]
    if values ~= nil then return values end
    local element = item.Prefab.ConfigElement.GetChildElement("RangedWeapon")
    if element == nil then error("the " .. id .. " prefab has no RangedWeapon") end
    values = {}
    for _, stat in ipairs(Q.STATS) do
        if type(stat.default) == "boolean" then
            values[stat.prop] = element.GetAttributeBool(stat.attr, stat.default)
        else
            values[stat.prop] = element.GetAttributeFloat(stat.attr, stat.default)
        end
    end
    Q.values[id] = values
    return values
end

-- The child elements of `element` named `name` as an array: LuaCs hands a list over as a table and another
-- enumerable as an iterator function (or, failing both, a userdata with GetEnumerator).
local function child_elements(element, name)
    local list = element.GetChildElements(name)
    if type(list) == "table" then return UAP.to_array(list) end
    local out = {}
    if type(list) == "function" then
        for child in list do out[#out + 1] = child end
        return out
    end
    local enumerator = list.GetEnumerator()
    while enumerator.MoveNext() do out[#out + 1] = enumerator.Current end
    return out
end

-- The battery Condition change of one shot of a prefab's RangedWeapon: its OnUse StatusEffect on a contained
-- item with a Condition (the coil-rifle's battery, weapons.xml), read once per identifier.
function Q.shot_cost(item)
    local id = id_of(item)
    local cost = Q.costs[id]
    if cost ~= nil then return cost end
    local element = item.Prefab.ConfigElement.GetChildElement("RangedWeapon")
    if element == nil then error("the " .. id .. " prefab has no RangedWeapon") end
    for _, effect in ipairs(child_elements(element, "StatusEffect")) do
        local kind = string.lower(tostring(effect.GetAttributeString("type", "")))
        local target = string.lower(tostring(effect.GetAttributeString("target", "")))
        local change = effect.GetAttributeFloat("Condition", 0)
        if kind == "onuse" and target:find("contained", 1, true) ~= nil and change < 0 then
            Q.costs[id] = change
            return change
        end
    end
    error("the " .. id .. " prefab has no OnUse battery cost")
end

-- `arm`'s battery (Battery.of: the cell in its flashlight inside it, or in its battery tool out), or nil.
function Q.battery(arm)
    if arm == nil then return nil end
    return UAP.Battery.of(arm)
end

-- True while `arm`'s battery has charge.
function Q.charged(arm)
    return UAP.ArmLight.has_charge(Q.battery(arm)) == true
end

-- Writing -------------------------------------------------------------------------------------------

-- Opens (lifts the exclusion of) or closes the gun's gun slot.
function Q.set_open(tool, open)
    local found = false
    for _, related in ipairs(UAP.to_array(tool.OwnInventory.Container.AllSubContainableItems)) do
        if tostring(related.JoinedIdentifiers):find(Q.COIL, 1, true) ~= nil then
            related.JoinedExcludedIdentifiers = open and "" or Q.CLOSED
            found = true
        end
    end
    if not found then error("the harpoon gun tool has no gun slot") end
end

local function set_quality(item, level)
    if item.Quality ~= level then item.Quality = level end
end

-- The gun's RangedWeapon takes `coil`'s values, or its own with `coil` nil. A value that cannot be set is
-- logged once and left as it is.
function Q.set_stats(tool, coil)
    local weapon = component_of(tool, "RangedWeapon")
    local values = Q.values_of(coil or tool)
    for _, stat in ipairs(Q.STATS) do
        if not Q.unsettable[stat.prop] then
            local value = values[stat.prop]
            local ok, err = pcall(function()
                if weapon[stat.prop] ~= value then weapon[stat.prop] = value end
            end)
            if not ok then
                Q.unsettable[stat.prop] = true
                UAP.Log("arm quality: cannot set the harpoon gun's " .. stat.prop .. " (" .. tostring(err)
                    .. "); it keeps its value")
            end
        end
    end
end

-- The gun's quality from its gun slot (or its arm, `arm` or found, when the slot is empty), and its values:
-- the stored coil-rifle's while the arm's battery has charge, else its own.
function Q.apply_gun(tool, arm)
    local stored = Q.stored(tool)
    if stored ~= nil and not is_stored_kind(stored) then stored = nil end
    arm = arm or Q.arm_of(tool)
    if stored ~= nil then
        set_quality(tool, stored.Quality)
    elseif arm ~= nil then
        set_quality(tool, arm.Quality)
    end
    local coil = (stored ~= nil and id_of(stored) == Q.COIL) and stored or nil
    Q.coil_guns[tool.ID] = coil and tool or nil
    local powered = coil ~= nil and Q.charged(arm)
    Q.powered[tool.ID] = powered or nil
    Q.set_stats(tool, powered and coil or nil)
end

-- Each gun holding a coil-rifle whose power changed since it was last evaluated is evaluated again.
local function check_power()
    for id, gun in pairs(Q.coil_guns) do
        if gun.Removed == true then
            Q.coil_guns[id], Q.powered[id] = nil, nil
        else
            local stored = Q.stored(gun)
            if stored == nil or id_of(stored) ~= Q.COIL
                or Q.charged(Q.arm_of(gun)) ~= (Q.powered[id] == true) then
                Q.apply_gun(gun)
            end
        end
    end
end

-- One tool of `arm` takes the arm's quality (the gun: see Q.apply_gun).
function Q.hand_down_tool(arm, tool)
    if is_gun(tool) then
        Q.apply_gun(tool, arm)
    else
        set_quality(tool, arm.Quality)
    end
end

-- Every own tool of `arm` takes the arm's quality.
function Q.hand_down(arm)
    for _, tool in ipairs(Q.tools_of(arm)) do Q.hand_down_tool(arm, tool) end
end

-- Patches and hooks ------------------------------------------------------------------------------------

local function guarded(fn, ...)
    if Q.enabled ~= true then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then
        Q.fail(result)
        return nil
    end
    return result
end

-- After-patch on ItemContainer.OnItemContained(Item, bool), every process: a tool into its arm takes the arm's
-- quality; a gun into the gun slot sets the gun's quality and values. Returns nothing.
function Q.on_contained(instance, ptable)
    guarded(function()
        local owner = instance.Item
        local item = ptable["containedItem"]
        if owner == nil or item == nil then return end
        if is_gun(owner) then
            if is_stored_kind(item) then Q.apply_gun(owner) end
        elseif Q.is_arm(owner) and UAP.AutoHand.is_own_tool(owner, item) then
            Q.hand_down_tool(owner, item)
        end
    end)
end

-- After-patch on ItemContainer.OnItemRemoved(Item), every process: a gun out of the gun slot (the slot is
-- already empty, ItemInventory.cs:169-173) gives the gun its arm's quality and its own values. Returns nothing.
function Q.on_removed(instance, ptable)
    guarded(function()
        local owner = instance.Item
        if owner == nil or not is_gun(owner) or not is_stored_kind(ptable["containedItem"]) then return end
        Q.apply_gun(owner)
    end)
end

-- What a put goes into: "deconstructor", "gun" (a harpoon gun tool's inventory) or nil.
local function put_target(instance)
    local owner = instance.Owner -- an ItemInventory's owner is always an Item
    local id = id_of(owner)
    if id == Q.GUN then return "gun", owner end
    if UAP.is_deconstructor(owner, id) then return "deconstructor", owner end
    return nil
end

local function in_deconstructor(item)
    local parent = item.Container
    while parent ~= nil do
        if UAP.is_deconstructor(parent) then return true end
        parent = parent.Container
    end
    return false
end

-- Returns false to refuse, nothing otherwise.
local function can_put(target, owner, item, slot)
    if target == "deconstructor" then
        if id_of(item) == Q.ARM_ID and Q.arm_holds_gun(item) then return false end
        return
    end
    if slot ~= Q.GUN_SLOT or not is_stored_kind(item) then return end
    if Q.enabled ~= true then return false end -- the slot is for this file's open slot only
    if in_deconstructor(owner) then return false end
end

-- After-patch on ItemInventory.CanBePutInSlot(Item, int, bool, bool), every process, on while the rest is
-- off. Returns at once unless the game would allow the put and it goes into a deconstructor or a harpoon gun
-- tool. Returns false only to refuse, else nothing (any returned value, nil included, replaces the result).
function Q.on_can_put(instance, ptable)
    if ptable.OriginalReturnValue ~= true then return end
    local known, target, owner = pcall(put_target, instance)
    if not known then
        Q.fail(target)
        return
    end
    if target == nil then return end
    local ok, result = pcall(can_put, target, owner, ptable["item"], ptable["i"])
    if not ok then
        Q.fail(result)
        return false
    end
    if result == false then return false end
end

-- True when `item` must not be sold: a Diver's Arm whose gun holds a stored gun, such a gun, or the gun
-- stored in it.
local function keep(item)
    local id = id_of(item)
    if id == Q.ARM_ID then return Q.arm_holds_gun(item) end
    if id == Q.GUN then return Q.stored(item) ~= nil end
    if Q.STORED[id] then
        local parent = item.Container
        return parent ~= nil and is_gun(parent)
    end
    return false
end

-- After-patch on CargoManager.IsItemSellable(Item, IEnumerable<SoldEntity>), by name (the only method of
-- that name). Returns false only to keep an item off the sell list, else nothing. An error refuses.
function Q.on_sellable(_, ptable)
    local item = ptable["item"]
    if ptable.OriginalReturnValue ~= true or item == nil then return end
    local ok, kept = pcall(keep, item)
    if not ok then
        Q.fail(kept)
        return false
    end
    if kept then return false end
end

-- item.created: a gun's slot opens now; an arm or a tool gets its quality at the next think, once the game
-- has set the new item's own quality.
function Q.on_item_created(item)
    guarded(function()
        if item == nil then return end
        if is_gun(item) then Q.set_open(item, true) end
        if is_gun(item) or Q.is_arm(item) or Q.TOOL_IDS[id_of(item)] then
            Q.pending[item.ID] = item
        end
    end)
end

-- think: the items created since the last frame, then the power of each gun holding a coil-rifle.
function Q.update()
    if Q.enabled ~= true then return end
    if next(Q.pending) ~= nil then
        local pending = Q.pending
        Q.pending = {}
        guarded(function()
            for _, item in pairs(pending) do
                if item.Removed ~= true then
                    if Q.is_arm(item) then
                        Q.hand_down(item)
                    else
                        local arm = Q.arm_of(item)
                        if arm ~= nil then Q.hand_down_tool(arm, item) end
                    end
                end
            end
        end)
    end
    if Q.enabled == true and next(Q.coil_guns) ~= nil then guarded(check_power) end
end

-- After-patch on RangedWeapon.Use(float, Character), where the game is authoritative: a shot (Use returned
-- true) of a gun with the coil-rifle's values takes the coil-rifle's shot cost, times the arm's quality share,
-- from the arm's battery; a shot that empties it turns the coil values off. Returns nothing.
function Q.on_use(instance, ptable)
    if ptable.OriginalReturnValue ~= true then return end
    guarded(function()
        local gun = instance.Item
        if not is_gun(gun) or Q.powered[gun.ID] ~= true then return end
        local stored = Q.stored(gun)
        if stored == nil or id_of(stored) ~= Q.COIL then return end
        local arm = Q.arm_of(gun)
        local battery = Q.battery(arm)
        if not UAP.ArmLight.has_charge(battery) then return end
        local cost = Q.shot_cost(stored) * UAP.Battery.share(arm)
        battery.Condition = math.max(0, (tonumber(battery.Condition) or 0) + cost)
        if not UAP.ArmLight.has_charge(battery) then Q.apply_gun(gun, arm) end
    end)
end

-- Round start, and load while a round runs: every gun slot opens and every arm hands its quality down.
function Q.apply_all()
    guarded(function()
        Q.reset()
        local items = UAP.to_array(Item.ItemList)
        for _, item in ipairs(items) do
            if is_gun(item) then Q.set_open(item, true) end
        end
        for _, item in ipairs(items) do
            if Q.is_arm(item) then Q.hand_down(item) end
        end
    end)
end

-- Round end, before the campaign saves: every gun gets its own values back (the saved two among them).
function Q.on_round_end()
    guarded(function()
        Q.reset()
        for _, item in ipairs(UAP.to_array(Item.ItemList)) do
            if is_gun(item) then Q.set_stats(item, nil) end
        end
    end)
end

-- Before-patch on CampaignMode.HandleSaveAndQuit(), by name (no parameters, no overload): single-player Save &
-- Quit saves without ending the round, so every gun gets its own values back here, as at round end. Returns
-- nothing.
function Q.on_save_and_quit()
    Q.on_round_end()
end

-- Install --------------------------------------------------------------------------------------------

-- The RelatedItem and ContentXElement types, then each private setter: a missing one is only that value
-- left as it is (logged once).
local function make_accessible()
    LuaUserData.RegisterType("Barotrauma.RelatedItem")
    LuaUserData.RegisterType("Barotrauma.ContentXElement")
    local descriptor = LuaUserData.RegisterType(Q.RANGED_WEAPON)
    for _, stat in ipairs(Q.STATS) do
        if stat.private then
            local ok, err = pcall(LuaUserData.MakePropertyAccessible, descriptor, stat.prop)
            if not ok then
                Q.unsettable[stat.prop] = true
                UAP.Log("arm quality: cannot set the harpoon gun's " .. stat.prop .. " (" .. tostring(err)
                    .. "); it keeps its value")
            end
        end
    end
end

-- Registers the two refusal patches first (they stay if anything after them fails), then makes the members
-- reachable and registers the rest on every process, and the shot's cost where `authoritative` (single
-- player, a server process).
function Q.install(authoritative)
    Q.reset()
    Q.enabled = true
    Q.authoritative = authoritative == true
    Q.unsettable = {}
    Q.values = {}
    Q.costs = {}
    Q.TOOL_IDS = {} -- every own tool's identifier, of any arm (filled below)
    local ok, err = pcall(function()
        local after = Hook.HookMethodType.After
        Hook.Patch("ProstheticsPlus.qualityCanPut", "Barotrauma.ItemInventory", "CanBePutInSlot", Q.SLOT_TYPES,
            Q.on_can_put, after)
        Hook.Patch("ProstheticsPlus.qualitySellable", "Barotrauma.CargoManager", "IsItemSellable", Q.on_sellable, after)
    end)
    if not ok then
        Q.fail(err)
        return
    end
    ok, err = pcall(function()
        for _, tools in pairs(UAP.AutoHand.ARM_TOOLS) do
            for _, tool in ipairs(tools) do Q.TOOL_IDS[tool] = true end
        end
        local light, battery = UAP.ArmLight, UAP.Battery
        if light == nil or type(light.has_charge) ~= "function" or battery == nil or type(battery.of) ~= "function"
            or type(battery.share) ~= "function" then
            error("the arm's battery reads (Lua/armlight.lua, Lua/battery.lua) are missing")
        end
        make_accessible()
        local after = Hook.HookMethodType.After
        local container = "Barotrauma.Items.Components.ItemContainer"
        Hook.Patch("ProstheticsPlus.qualityContained", container, "OnItemContained",
            { "Barotrauma.Item", "System.Boolean" }, Q.on_contained, after)
        Hook.Patch("ProstheticsPlus.qualityRemoved", container, "OnItemRemoved", { "Barotrauma.Item" },
            Q.on_removed, after)
        Hook.Patch("ProstheticsPlus.qualitySaveAndQuit", "Barotrauma.CampaignMode", "HandleSaveAndQuit",
            Q.on_save_and_quit, Hook.HookMethodType.Before)
        if Q.authoritative then
            Hook.Patch("ProstheticsPlus.qualityUse", Q.RANGED_WEAPON, "Use", Q.USE_TYPES, Q.on_use, after)
        end
        Hook.Add("item.created", "ProstheticsPlus.qualityItemCreated", Q.on_item_created)
        Hook.Add("think", "ProstheticsPlus.qualityThink", Q.update)
        Hook.Add("roundStart", "ProstheticsPlus.qualityRoundStart", Q.apply_all)
        Hook.Add("roundEnd", "ProstheticsPlus.qualityRoundEnd", Q.on_round_end)
    end)
    if not ok then
        Q.fail(err)
        return
    end
    if UAP.is_round_running() then Q.apply_all() end
    if Q.enabled then UAP.Log("arm quality on") end
end
