-- Prosthetics Plus weapon mount: the Security Arm's third container slot (Items/securityarm.xml) takes one
-- one-handed weapon from a fixed list and makes it the arm's last mode. Loaded by Lua/Autorun/init.lua after
-- Lua/autohand.lua (it uses UAP.identifier_of, UAP.to_array, UAP.swappable_of, UAP.SIDES and
-- AutoHand.is_own_tool); its state is ProstheticsPlus.Mount.
--
-- Without this file the arm's container is closed (drawinventory and allowdraganddrop false in the XML), so
-- nothing can be mounted. With it:
--   * Reachable (every process): each Security Arm's ItemContainer gets DrawInventory and AllowDragAndDrop
--     true at runtime (both public, never saved: IsPropertySaveable.No, ItemContainer.cs:114-126), at
--     item.created and round start. DrawInventory lets a client open the arm's slots (client
--     Inventory.cs:777, 1173); AllowDragAndDrop lets a weapon dropped on a slot or on the arm go in
--     (client Inventory.cs:1469, ItemContainer.Combine :857). Neither stops taking an item out, so on a
--     client the two built-in slots are hidden: an After-patch on Inventory.CreateSlots (client
--     Inventory.cs:495, not overridden by ItemInventory) sets VisualSlot.Disabled on them, and a disabled
--     slot is neither drawn nor hovered (:594, 644). Only the mount slot shows.
--   * One weapon at a time, and no deconstructing (every process): an After-patch on
--     ItemInventory.CanBePutInSlot refuses a weapon for a Security Arm while another weapon of that arm is
--     out in its hand, so the weapon in the hand always has its slot to go back to; it also refuses a
--     Security Arm that holds a weapon going into a deconstructor (which destroys contents,
--     Deconstructor.cs:351-355) and a weapon going into a Security Arm inside one. Both TryPutItem paths
--     reach this call (Inventory.cs:643; FindAllowedSlot), the server applying a client's moves too
--     (server Inventory.cs:234). TryPutItem cannot be patched instead: its main overload takes an
--     IEnumerable<InvSlotType>, an interface LuaCs cannot name (PluginManagementService.GetType skips
--     interfaces), so it is ambiguous by name. The patch returns on its first reads for any other put.
--   * No selling (every process): an After-patch on CargoManager.IsItemSellable (the only method of that
--     name, CargoManager.cs:507) refuses a Security Arm that holds a weapon; the game would sell it, as
--     the weapon is marked DisallowSelling (:544), and the sale removes the weapon with the arm. It also
--     refuses any item inside a Security Arm, at any depth (its Item.Container chain): the game refuses
--     items in a container whose DrawInventory is false (:528-538), and the open arm would otherwise let
--     the batteries in its built-in tools, the mounted weapon and its ammo be sold.
--   * Mount (single player and server): an After-patch on ItemContainer.OnItemContained (called by every
--     put into an ItemInventory, ItemInventory.cs:92-121) sees a weapon go into a Security Arm. If the arm
--     does not list it yet, its tool list (SwappableProsthetic.linkedItems) is cleared, as UAP.refresh does,
--     and the arm's next Update rebuilds it from the container in slot order, so the weapon comes after the
--     two built-in tools (SwappableProsthetic.cs:121-135, 203-256) and the game marks it as a tool
--     (ProstheticSwappableIndex, CanBeUnheld false, DisallowSelling true) and syncs clients. Once the list is
--     rebuilt, the think hook applies the hand-slot restriction the game applies only when the arm's slot
--     type changes (the private RestrictLinkedItemHandSlots(lastSlotType), :64-80, 279-309).
--   * Unmount (single player and server): an After-patch on ItemContainer.OnItemRemoved
--     (ItemInventory.cs:169-173) sees a weapon leave a Security Arm. In the same call, before the arm's next
--     Update can pull a listed weapon back (it does every tick on an unworn arm, :141-160, 413-443, or
--     re-lists a held one with an index, :209-217): ProstheticSwappableIndex = -1, CanBeUnheld = true and
--     DisallowSelling = false first (public writes, so a failure after them leaves a plain weapon), then
--     its allowed slots are restored (RestrictLinkedItemHandSlots(None) while it is still listed), and
--     then the list is cleared.
--   * The arm's own moves are not unmounts: a mode switch takes the weapon out of the container into the
--     hand (SetMode, :355-407). Before- and After-patches on SwappableProsthetic.SetMode mark the arm as
--     moving, and auto hand's switch-back marks its put with Mount.arm_move; a removal while the arm is
--     moving keeps the weapon listed.
--   * A multiplayer client: the server's new list arrives in SwappableProsthetic.ClientEventRead, which sets
--     CanBeUnheld false and DisallowSelling on every listed item (client SwappableProsthetic.cs:166-180);
--     Before- and After-patches on it clear those marks on a weapon that left the list and restore its
--     allowed slots, so a client does not keep an unmounted weapon stuck in a hand.
-- The private members this file uses (SwappableProsthetic.linkedItems, lastSlotType and
-- RestrictLinkedItemHandSlots) are made reachable at install, before any patch is registered, so a missing
-- one turns the mount off at load: no mounting patch or hook (OnItemContained, OnItemRemoved, SetMode,
-- ClientEventRead, CreateSlots, think, item.created, roundStart) is registered and no container is opened.
-- The two refusal patches (CanBePutInSlot, IsItemSellable), which read public members only, are still
-- registered then, for a weapon mounted in an earlier session.
-- Every patch, hook and engine call is wrapped: a failure logs "mount off: <reason>" once, closes every
-- Security Arm's container again and stops the mount; the mount moves no item. A weapon already mounted
-- stays a mode. What stays on is the sale and deconstructor refusals, on public reads only (an arm's
-- container contents, the hand the worn arm works, Item.Container, ProstheticSwappableIndex): a mounted
-- weapon is marked DisallowSelling, so without them the game would sell or deconstruct its arm with it.
-- A refusal check that raises while it looks at a Security Arm or a deconstructor put refuses.
-- Known gap: when the first failure happens during an unmount from an unworn arm, the weapon's marks are
-- cleared but the arm's list is not, so the game's ResetMode (SwappableProsthetic.cs:413-428) pulls the
-- weapon back into the closed arm (the one-weapon rule that could refuse it is off with the mount). It
-- stays listed, a mode once the arm is worn, and cannot be sold or deconstructed.

local UAP = ProstheticsPlus
local M = UAP.Mount or {}
UAP.Mount = M

M.ARM_ID = "securityarmprosthetic"
M.BUILT_IN_SLOTS = 2 -- the arm's own tools' slots, before the mount slot
M.SLOT_TYPES = { "Barotrauma.Item", "System.Int32", "System.Boolean", "System.Boolean" }

function M.reset()
    M.moving = {}   -- arm ID -> moves of the arm's own in progress (SetMode, auto hand's switch-back)
    M.restrict = {} -- arm ID -> arm whose hand-slot restriction is applied once its list is rebuilt
    M.before = {}   -- multiplayer client: arm ID -> the list before a ClientEventRead
end

-- Turns the mount off for the session, logging the reason once. Every Security Arm's container is closed
-- again, best effort, one arm at a time; nothing is moved, so a mounted weapon stays a mode. The sale and
-- deconstructor refusals stay on (M.on_can_put, M.on_sellable).
function M.fail(err)
    if M.enabled == false then return end
    M.enabled = false
    UAP.Log("mount off: " .. tostring(err))
    M.reset()
    local ok, items = pcall(function() return UAP.to_array(Item.ItemList) end)
    if not ok then return end
    for _, item in ipairs(items) do
        pcall(function() if M.is_security_arm(item) then M.set_open(item, false) end end)
    end
end

-- Reading the world -----------------------------------------------------------------------------------

function M.is_security_arm(item)
    return item ~= nil and UAP.identifier_of(item) == M.ARM_ID
end

-- The same for an item known to be an Item, read directly (no closure): the patches' first check.
local function is_arm_item(item)
    return item ~= nil and tostring(item.Prefab.Identifier) == M.ARM_ID
end

local function has_component(item, name)
    for _, component in ipairs(UAP.to_array(item.Components)) do
        if tostring(component.Name) == name then return true end
    end
    return false
end

-- True for an item in or from a Security Arm that is not one of the arm's own two tools: a weapon.
local function is_weapon(arm, item)
    return item ~= nil and not UAP.AutoHand.is_own_tool(arm, item)
end

-- Makes the private members this file uses reachable: the fields linkedItems and lastSlotType and the
-- method RestrictLinkedItemHandSlots (LuaUserData.MakeFieldAccessible / MakeMethodAccessible). Raises
-- when one is missing (LuaUserDataService.cs:206-208). Called once, by M.install.
local function make_accessible()
    local descriptor = LuaUserData.RegisterType("Barotrauma.SwappableProsthetic")
    LuaUserData.MakeFieldAccessible(descriptor, "linkedItems")
    LuaUserData.MakeFieldAccessible(descriptor, "lastSlotType")
    LuaUserData.MakeMethodAccessible(descriptor, "RestrictLinkedItemHandSlots")
end

-- The arm's SwappableProsthetic, its private members reachable since M.install.
function M.swappable_of(arm)
    return UAP.swappable_of(arm)
end

-- The arm's tool list as an array, or nil while it is not built (null).
function M.linked(arm)
    local list = M.swappable_of(arm).linkedItems
    if type(list) ~= "table" then return nil end
    return list
end

local function listed(list, item)
    for i = 1, #(list or {}) do
        if list[i].ID == item.ID then return true end
    end
    return false
end

-- True when `item` is the weapon mounted on `arm` (listed as one of its tools). False while the mount is
-- off, so the other modules then treat the weapon as a foreign item; a list that cannot be read turns the
-- mount off and gives false.
function M.is_mounted(arm, item)
    if M.enabled ~= true or not M.is_security_arm(arm) or not is_weapon(arm, item) then return false end
    local ok, list = pcall(M.linked, arm)
    if not ok then
        M.fail(list)
        return false
    end
    return listed(list, item)
end

-- The item in the hand the worn arm works, or nil (an arm in a crate has no IsInLimbSlot: it raises).
local function hand_item(arm)
    local inventory = arm.ParentInventory
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        local read, worn = pcall(function() return inventory.IsInLimbSlot(arm, InvSlotType[side.prosthetic]) end)
        if not read then return nil end
        if worn == true then return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end
    end
    return nil
end

-- True when the hand the worn arm works holds a weapon of the arm's other than `item`, marked with a tool
-- index (public reads only).
local function held_weapon(arm, item)
    local held = hand_item(arm)
    return held ~= nil and held.ID ~= item.ID and is_weapon(arm, held) and held.ProstheticSwappableIndex >= 0
end

-- True when a weapon of `arm` other than `item` is out of the arm (in its hand as the current mode).
function M.weapon_out(arm, item)
    local list = M.linked(arm)
    if list == nil then
        -- Not built yet (after a load): the game will list a held tool from its saved index (:209-217).
        return held_weapon(arm, item)
    end
    local inventory = arm.OwnInventory
    for i = 1, #list do
        local tool = list[i]
        if tool.ID ~= item.ID and is_weapon(arm, tool) and tool.Removed ~= true and not inventory.Contains(tool) then
            return true
        end
    end
    return false
end

-- True when a Security Arm holds a weapon: one in its container (listed yet or not) or out in its hand.
-- The hand is judged by the arm's list while the mount is on, and by the marked weapon in the hand the
-- worn arm works (public reads only) once it is off.
function M.holds_weapon(arm)
    local inventory = arm.OwnInventory
    for i = 0, inventory.Capacity - 1 do
        if is_weapon(arm, inventory.GetItemAt(i)) then return true end
    end
    if M.enabled ~= true then return held_weapon(arm, arm) end
    return M.weapon_out(arm, arm)
end

local function in_deconstructor(item)
    local parent = item.Container
    return parent ~= nil and has_component(parent, "Deconstructor")
end

-- True when `item` is inside a Security Arm, at any depth (its Item.Container chain).
local function in_security_arm(item)
    local parent = item.Container
    while parent ~= nil do
        if is_arm_item(parent) then return true end
        parent = parent.Container
    end
    return false
end

-- Writing -------------------------------------------------------------------------------------------

function M.set_open(arm, open)
    local container = arm.OwnInventory.Container
    container.DrawInventory = open
    container.AllowDragAndDrop = open
end

local function clear_marks(weapon)
    weapon.ProstheticSwappableIndex = -1
    for _, component in ipairs(UAP.to_array(weapon.Components)) do
        -- Holdable and its subclasses (MeleeWeapon, RangedWeapon) have CanBeUnheld; others raise on the read.
        local has, value = pcall(function() return component.CanBeUnheld end)
        if has and value == false then component.CanBeUnheld = true end
    end
    weapon.DisallowSelling = false
end

-- A weapon went into a Security Arm: list it now (the next arm Update rebuilds the list).
function M.mount(arm, weapon)
    if listed(M.linked(arm), weapon) then return end -- back from the hand: still a mode
    M.swappable_of(arm).linkedItems = nil
    M.restrict[arm.ID] = arm
end

-- A weapon left a Security Arm by the player's hand (not by the arm): every mark the arm put on it is
-- cleared before the list is, so a rebuilt list cannot take it back. A marked weapon's marks are cleared
-- first, before anything that can raise, so a failure after them leaves a plain weapon.
function M.unmount(arm, weapon)
    local marked = weapon.ProstheticSwappableIndex >= 0
    if marked then clear_marks(weapon) end
    local swappable = M.swappable_of(arm)
    local list = M.linked(arm)
    local is_listed = listed(list, weapon)
    if not is_listed and not marked then return end
    if is_listed then
        -- Restores every listed tool's own slots, the weapon's too; the built-in tools are restricted again
        -- once the list is rebuilt (M.update).
        swappable.RestrictLinkedItemHandSlots(InvSlotType.None)
        if not marked then clear_marks(weapon) end
    end
    swappable.linkedItems = nil
    M.restrict[arm.ID] = arm
end

-- Runs fn() as a move of the arm's own: a weapon it takes out of its container is not unmounted.
function M.arm_move(arm, fn)
    local id = arm.ID
    M.moving[id] = (M.moving[id] or 0) + 1
    local ok, result = pcall(fn)
    M.moving[id] = (M.moving[id] or 1) - 1
    if M.moving[id] <= 0 then M.moving[id] = nil end
    if not ok then error(result, 0) end
    return result
end

-- Patches and hooks ------------------------------------------------------------------------------------

-- Runs fn(...) guarded: an error turns the mount off.
local function guarded(fn, ...)
    if M.enabled ~= true then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then
        M.fail(result)
        return nil
    end
    return result
end

local function contained(instance, ptable)
    local arm = instance.Item
    if not is_arm_item(arm) then return end
    local item = ptable["containedItem"]
    if not is_weapon(arm, item) then return end
    M.mount(arm, item)
end

local function removed(instance, ptable)
    local arm = instance.Item
    if not is_arm_item(arm) then return end
    local item = ptable["containedItem"]
    if not is_weapon(arm, item) then return end
    if (M.moving[arm.ID] or 0) > 0 then return end -- the arm put it in its hand as a mode
    M.unmount(arm, item)
end

-- Item identifier -> whether that item has a Deconstructor component (components come from the prefab).
local deconstructor_ids = {}

-- What a put goes into: "arm" (a Security Arm), "deconstructor", or nil for anything else. Reads one
-- identifier, the owner's, and that kind's components once.
local function put_target(instance)
    local owner = instance.Owner -- an ItemInventory's owner is always an Item
    local id = tostring(owner.Prefab.Identifier)
    if id == M.ARM_ID then return "arm", owner end
    local deconstructor = deconstructor_ids[id]
    if deconstructor == nil then
        deconstructor = has_component(owner, "Deconstructor")
        deconstructor_ids[id] = deconstructor
    end
    if deconstructor then return "deconstructor", owner end
    return nil
end

-- Returns false to refuse the put, nothing otherwise. The deconstructor rules read public members only and
-- hold while the mount is off; the one-weapon rule reads the arm's list and is off with the mount.
local function can_put(target, owner, item)
    if target == "deconstructor" then
        if is_arm_item(item) and M.holds_weapon(item) then return false end
        return
    end
    if not is_weapon(owner, item) then return end
    if in_deconstructor(owner) then return false end
    if M.enabled == true and M.weapon_out(owner, item) then return false end
end

-- After-patch on ItemContainer.OnItemContained(Item, bool). Returns nothing.
function M.on_contained(instance, ptable)
    guarded(contained, instance, ptable)
end

-- After-patch on ItemContainer.OnItemRemoved(Item). Returns nothing.
function M.on_removed(instance, ptable)
    guarded(removed, instance, ptable)
end

-- After-patch on ItemInventory.CanBePutInSlot(Item, int, bool, bool), called for every slot check of
-- every container (bots scanning containers too), so it returns at once unless the game would allow the
-- put, then on the owner's identifier. Runs while the mount is off too (its deconstructor rules). An error
-- turns the mount off; one raised by a check of a put into a Security Arm or a deconstructor refuses that
-- put. Returns false only to refuse, else nothing: any returned value, nil included, replaces the result
-- (LuaPatcherService.cs:550-580).
function M.on_can_put(instance, ptable)
    if ptable.OriginalReturnValue ~= true then return end
    local known, target, owner = pcall(put_target, instance)
    if not known then
        M.fail(target)
        return
    end
    if target == nil then return end
    local ok, result = pcall(can_put, target, owner, ptable["item"])
    if not ok then
        M.fail(result)
        return false
    end
    if result == false then return false end
end

-- After-patch on CargoManager.IsItemSellable(Item, IEnumerable<SoldEntity>): returns false only to keep a
-- Security Arm that holds a weapon, or any item inside a Security Arm, off the sell list, else nothing.
-- Runs while the mount is off too, on public reads only. An error turns the mount off; one raised while
-- checking a Security Arm refuses its sale.
function M.on_sellable(_, ptable)
    local item = ptable["item"]
    if ptable.OriginalReturnValue ~= true or item == nil then return end
    local known, is_arm = pcall(is_arm_item, item)
    if not known then
        M.fail(is_arm)
        return
    end
    if is_arm then
        local ok, holds = pcall(M.holds_weapon, item)
        if not ok then
            M.fail(holds)
            return false
        end
        if holds then return false end
        return
    end
    local ok, inside = pcall(in_security_arm, item)
    if not ok then
        M.fail(inside)
        return
    end
    if inside then return false end
end

-- Before- and After-patches on SwappableProsthetic.SetMode(Character, int, bool). Return nothing.
function M.before_set_mode(instance)
    guarded(function()
        local arm = instance.Item
        if M.is_security_arm(arm) then M.moving[arm.ID] = (M.moving[arm.ID] or 0) + 1 end
    end)
end

function M.after_set_mode(instance)
    guarded(function()
        local arm = instance.Item
        if not M.is_security_arm(arm) or M.moving[arm.ID] == nil then return end
        M.moving[arm.ID] = M.moving[arm.ID] - 1
        if M.moving[arm.ID] <= 0 then M.moving[arm.ID] = nil end
    end)
end

-- think (single player and server): applies the hand-slot restriction to each rebuilt list, and forgets
-- a move left marked by a SetMode that raised.
function M.update()
    if M.enabled ~= true then return end
    if next(M.moving) ~= nil then M.moving = {} end
    if next(M.restrict) == nil then return end
    guarded(function()
        for id, arm in pairs(M.restrict) do
            if arm.Removed == true then
                M.restrict[id] = nil
            elseif M.linked(arm) ~= nil then
                local swappable = M.swappable_of(arm)
                swappable.RestrictLinkedItemHandSlots(swappable.lastSlotType)
                M.restrict[id] = nil
            end
        end
    end)
end

-- Client: hides the two built-in slots of a Security Arm's inventory each time its slots are made.
function M.on_create_slots(instance)
    if M.enabled ~= true or not M.is_security_arm(instance.Owner) then return end -- a character's too
    guarded(function()
        local slots = instance.visualSlots
        if type(slots) ~= "table" or #slots <= M.BUILT_IN_SLOTS then
            error("a Security Arm's inventory slots are not as expected (" .. type(slots) .. ")")
        end
        for i = 1, M.BUILT_IN_SLOTS do slots[i].Disabled = true end
    end)
end

-- Multiplayer client: before the server's list replaces the arm's, every listed tool gets its own slots
-- back; after it, the new list is restricted again and a weapon no longer listed loses the arm's marks.
function M.before_list(instance)
    guarded(function()
        local arm = instance.Item
        if not M.is_security_arm(arm) then return end
        local list = M.linked(arm)
        M.before[arm.ID] = list
        if list ~= nil then instance.RestrictLinkedItemHandSlots(InvSlotType.None) end
    end)
end

function M.after_list(instance)
    guarded(function()
        local arm = instance.Item
        if not M.is_security_arm(arm) then return end
        local old = M.before[arm.ID] or {}
        M.before[arm.ID] = nil
        local list = M.linked(arm)
        instance.RestrictLinkedItemHandSlots(instance.lastSlotType)
        for i = 1, #old do
            if is_weapon(arm, old[i]) and not listed(list, old[i]) then clear_marks(old[i]) end
        end
    end)
end

function M.on_item_created(item)
    guarded(function() if M.is_security_arm(item) then M.set_open(item, true) end end)
end

-- Opens every Security Arm (round start, and at load while a round runs).
function M.open_all()
    guarded(function()
        for _, item in ipairs(UAP.to_array(Item.ItemList)) do
            if M.is_security_arm(item) then M.set_open(item, true) end
        end
    end)
end

-- Install --------------------------------------------------------------------------------------------

-- Makes the private members reachable, then registers the patches and hooks: the put rules and the sale
-- rule everywhere, the logic where the game is authoritative (single player, a server process), the slot
-- hiding on a client, the list patch on a multiplayer client, and the opening everywhere. A missing private
-- member turns the mount off before any patch is registered: none of the mounting patches and hooks is
-- registered and no container is opened, but the two refusal patches (CanBePutInSlot, IsItemSellable),
-- which read public members only, still are, so their refusals hold for a weapon mounted in an earlier
-- session. CargoManager.IsItemSellable and ClientEventRead are the only methods of their names, so they are
-- named without parameter types (ClientEventRead's IReadMessage is an interface, which LuaCs cannot
-- resolve as a parameter type).
function M.install(authoritative, client)
    M.reset()
    M.enabled = true
    local reachable, missing = pcall(make_accessible)
    if not reachable then M.fail(missing) end
    local ok, err = pcall(function()
        local after = Hook.HookMethodType.After
        Hook.Patch("ProstheticsPlus.mountCanPut", "Barotrauma.ItemInventory", "CanBePutInSlot", M.SLOT_TYPES,
            M.on_can_put, after)
        Hook.Patch("ProstheticsPlus.mountSellable", "Barotrauma.CargoManager", "IsItemSellable", M.on_sellable, after)
    end)
    if not ok then
        M.fail(err)
        return
    end
    if M.enabled ~= true then return end
    ok, err = pcall(function()
        local after, before = Hook.HookMethodType.After, Hook.HookMethodType.Before
        local container = "Barotrauma.Items.Components.ItemContainer"
        local swappable = "Barotrauma.SwappableProsthetic"
        if authoritative then
            Hook.Patch("ProstheticsPlus.mountContained", container, "OnItemContained",
                { "Barotrauma.Item", "System.Boolean" }, M.on_contained, after)
            Hook.Patch("ProstheticsPlus.mountRemoved", container, "OnItemRemoved", { "Barotrauma.Item" },
                M.on_removed, after)
            local set_mode = { "Barotrauma.Character", "System.Int32", "System.Boolean" }
            Hook.Patch("ProstheticsPlus.mountSetModeBefore", swappable, "SetMode", set_mode, M.before_set_mode, before)
            Hook.Patch("ProstheticsPlus.mountSetModeAfter", swappable, "SetMode", set_mode, M.after_set_mode, after)
            Hook.Add("think", "ProstheticsPlus.mountThink", M.update)
        elseif client then
            Hook.Patch("ProstheticsPlus.mountListBefore", swappable, "ClientEventRead", M.before_list, before)
            Hook.Patch("ProstheticsPlus.mountListAfter", swappable, "ClientEventRead", M.after_list, after)
        end
        if client then
            Hook.Patch("ProstheticsPlus.mountSlots", "Barotrauma.Inventory", "CreateSlots", {}, M.on_create_slots, after)
        end
        Hook.Add("item.created", "ProstheticsPlus.mountItemCreated", M.on_item_created)
        Hook.Add("roundStart", "ProstheticsPlus.mountRoundStart", M.open_all)
    end)
    if not ok then
        M.fail(err)
        return
    end
    if UAP.is_round_running() then M.open_all() end
    if M.enabled then UAP.Log("weapon mount on") end
end
