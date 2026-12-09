-- Prosthetics Plus arm quality: each arm's quality level goes to its built-in tools, and the Diver's Arm harpoon
-- gun's gun slot (Items/diverarm.xml) gives the gun the stored Harpoon Gun's or Harpoon Coil-Rifle's quality and,
-- for the coil-rifle, its firing values. Loaded by Lua/Autorun/init.lua after Lua/mount.lua (it uses
-- UAP.identifier_of, UAP.to_array, UAP.child_elements, UAP.hand_item, UAP.is_deconstructor and
-- AutoHand.ARM_TOOLS / is_own_tool, and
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
--     HoldTrigger also switches on the coil-rifle look (the gun's DecorativeSprites' conditional) and the
--     coil-rifle shot sounds (its RangedWeapon OnUse StatusEffects; MaxChargeTime enables the ChargeSound).
--     A drop of MaxChargeTime while the gun holds charge (CurrentChargeTime above 0: winding up or down) waits
--     until the charge is spent, checked each think (Q.held): with MaxChargeTime 0 and its reload done,
--     RangedWeapon.Update returns before the client's charge-sound fade (RangedWeapon.cs:184-187, client
--     RangedWeapon.cs:151-164), which would leave the charge loop playing. Round end, Save & Quit and a
--     failure drop it at once (it is saved). Spear capacity stays the gun's. WeaponDamageModifier and MaxChargeTime are saved with the item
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
--     times the arm's quality share (Battery.share: 100% normal to 50% masterwork, Lua/battery.lua). A cost
--     that cannot be read is Q.COIL_COST (the vanilla -8.3), logged once; it never turns this file off.
--     A shot that empties the battery turns the coil values off for the next shot.
--   * The flare launcher's look (every process): the launcher (diverarm_flarelauncher) shows the gun's coil-rifle
--     look while the same arm's gun has the coil values on: its DecorativeSprites test its Holdable's
--     SwingWhenUsing (Items/diverarm.xml), set here wherever the gun's values are set (Q.apply_gun) and when a
--     launcher is handed its arm's level. The property moves nothing (the launcher has no swingamount), is not
--     saved and is never sent, so it loads false and is worked out again at load and round start; round end and
--     a failure put it back to false (the plain look). The arm's launcher is found by identifier, in the arm or
--     in its hand (Q.tools_of), never by tool index.
--   * No selling, no deconstructing (every process, public reads only, on while the rest is off): an After-patch
--     on CargoManager.IsItemSellable refuses a Diver's Arm whose gun holds a stored gun or whose flare launcher
--     holds anything (in the arm or in its hand), that gun, the stored gun inside it, a launcher holding anything
--     and the items inside it (the sale would remove a tool, which deletes what it holds); an After-patch on
--     ItemInventory.CanBePutInSlot refuses such an arm going into a deconstructor (which removes the arm's
--     contents, removecontaineditemsondeconstruct), a gun going into the gun slot of a harpoon gun tool inside a
--     deconstructor, and, while this file is off, any gun going into the gun slot. A check that raises while it
--     looks at a Diver's Arm or a gun put refuses.
--   * The console command pp_armquality <0-3|normal|good|excellent|masterwork> [character name] (where the game
--     is authoritative: single player, a server process; Game.AddCommand, and on a server
--     Game.AssignOnClientRequestExecute): sets Item.Quality on the package arms the named character wears (the
--     controlled character in single player, the requesting client's own character on a server) and hands it
--     down. A multiplayer client registers nothing, so the game relays the command to the server
--     (DebugConsole.ExecuteCommand), which checks the client's permission (DebugConsole.ExecuteClientCommand:
--     the host passes, any other client needs the console permission and this command, givecommandperm). The
--     change is the server's alone: the game sends an item's quality only in its spawn data (above), so every
--     client, the requester's and the host's own game included, sees the new level only once the items are sent
--     again, from the next round or load of a campaign. LuaCs's Game.AddCommand drops its isCheat argument
--     (LuaGame.cs:429-447), so the command never needs cheats on. Not tested in game.
-- Every patch, hook and engine call is wrapped: a failure logs "arm quality off: <reason>" once, gives every gun
-- (the ones this file tracks, then every one in the item list) its own firing values and look and every launcher
-- the plain look back, then closes every gun slot again (best effort, each on its own) and stops the rest. Tools
-- keep the quality they have. The two refusal patches are registered first, so they stay on: a gun stored in a
-- slot still comes out, and none goes in.

local UAP = ProstheticsPlus
local Q = UAP.Quality or {}
UAP.Quality = Q

Q.ARM_ID = "diverarmprosthetic"
Q.GUN = "diverarm_harpoongun"
Q.GUN_SLOT = 2 -- after the spears (0) and the flashlight (1)
Q.COIL = "harpooncoilrifle"
Q.STORED = { harpoongun = true, harpooncoilrifle = true }
Q.CLOSED = "harpoongun,harpooncoilrifle" -- the slot's excludeditems in Items/diverarm.xml
Q.LAUNCHER = "diverarm_flarelauncher"
Q.LOOK = "SwingWhenUsing" -- the launcher's Holdable property its coil-rifle look tests (Items/diverarm.xml)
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
-- The coil-rifle's battery Condition change per shot (weapons.xml harpooncoilrifle, its OnUse StatusEffect on
-- the contained battery), used when its prefab's XML cannot be read; tests/test_quality.py pins it.
Q.COIL_COST = -8.3

function Q.reset()
    Q.pending = {}   -- item ID -> item created this frame, handed its quality at the next think
    Q.coil_guns = {} -- gun ID -> gun holding a coil-rifle, checked for power each think
    Q.powered = {}   -- gun ID -> true while the gun has the coil-rifle's values
    Q.held = {}      -- gun ID -> gun whose MaxChargeTime drop waits for its charge to be spent, checked each think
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

local function is_launcher(item)
    return item ~= nil and id_of(item) == Q.LAUNCHER
end

-- Every gun gets its own values and look back at once (no drop held) and every launcher the plain look, then
-- every gun slot is closed again; each on its own, best effort. `tracked` (gun ID -> gun) are the guns this file
-- tracked, restored even when the item list cannot be read, with their arms' launchers.
local function close_all(tracked)
    local guns, launchers = {}, {}
    for id, gun in pairs(tracked) do
        guns[id] = gun
        pcall(function()
            local arm = Q.arm_of(gun)
            if arm == nil then return end
            for _, tool in ipairs(Q.tools_of(arm)) do
                if is_launcher(tool) then launchers[#launchers + 1] = tool end
            end
        end)
    end
    local listed, items = pcall(function() return UAP.to_array(Item.ItemList) end)
    for _, item in ipairs(listed and items or {}) do
        pcall(function()
            if is_gun(item) then
                guns[item.ID] = item
            elseif is_launcher(item) then
                launchers[#launchers + 1] = item
            end
        end)
    end
    for _, gun in pairs(guns) do pcall(Q.set_stats, gun, nil, true) end
    for _, launcher in ipairs(launchers) do pcall(Q.set_look, launcher, false) end
    for _, gun in pairs(guns) do pcall(Q.set_open, gun, false) end
end

-- Turns the module off for the session, logging the reason once, and leaves the guns and launchers as the game
-- has them without it. The refusals stay on.
function Q.fail(err)
    if Q.enabled == false then return end
    Q.enabled = false
    UAP.Log("arm quality off: " .. tostring(err))
    local tracked = {}
    for _, list in ipairs({ Q.coil_guns or {}, Q.held or {} }) do
        for id, gun in pairs(list) do tracked[id] = gun end
    end
    Q.reset()
    close_all(tracked)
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

-- True when `launcher` holds any item.
function Q.loaded(launcher)
    local inventory = launcher.OwnInventory
    for i = 0, inventory.Capacity - 1 do
        if inventory.GetItemAt(i) ~= nil then return true end
    end
    return false
end

-- True when `arm` (a Diver's Arm) has its flare launcher, in it or in its hand, holding anything.
function Q.arm_holds_flares(arm)
    local inventory = arm.OwnInventory
    for i = 0, inventory.Capacity - 1 do
        local tool = inventory.GetItemAt(i)
        if is_launcher(tool) and Q.loaded(tool) then return true end
    end
    local held = UAP.hand_item(arm)
    return is_launcher(held) and Q.loaded(held)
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

local function read_shot_cost(item, id)
    local element = item.Prefab.ConfigElement.GetChildElement("RangedWeapon")
    if element == nil then error("the " .. id .. " prefab has no RangedWeapon") end
    for _, effect in ipairs(UAP.child_elements(element, "StatusEffect")) do
        local kind = string.lower(tostring(effect.GetAttributeString("type", "")))
        local target = string.lower(tostring(effect.GetAttributeString("target", "")))
        local change = effect.GetAttributeFloat("Condition", 0)
        if kind == "onuse" and target:find("contained", 1, true) ~= nil and change < 0 then return change end
    end
    error("the " .. id .. " prefab has no OnUse battery cost")
end

-- The battery Condition change of one shot of a prefab's RangedWeapon: its OnUse StatusEffect on a contained
-- item with a Condition (the coil-rifle's battery, weapons.xml), read once per identifier. A cost that cannot be
-- read is Q.COIL_COST, logged once.
function Q.shot_cost(item)
    local id = id_of(item)
    local cost = Q.costs[id]
    if cost ~= nil then return cost end
    local ok, read = pcall(read_shot_cost, item, id)
    if ok then
        cost = read
    else
        cost = Q.COIL_COST
        UAP.Log("arm quality: cannot read the " .. id .. "'s shot cost (" .. tostring(read) .. "); it takes "
            .. cost .. " per shot")
    end
    Q.costs[id] = cost
    return cost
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

-- True while `weapon` holds charge (winding up or down); a charge that cannot be read counts as none.
local function charging(weapon)
    local ok, charge = pcall(function() return weapon.CurrentChargeTime end)
    return ok and (tonumber(charge) or 0) > 0
end

-- Wakes `weapon` (IsActive); a wake that cannot be set is logged once and not tried again.
local function wake(weapon)
    if Q.unsettable.IsActive then return end
    local ok, err = pcall(function()
        if weapon.IsActive ~= true then weapon.IsActive = true end
    end)
    if not ok then
        Q.unsettable.IsActive = true
        UAP.Log("arm quality: cannot wake the harpoon gun (" .. tostring(err) .. "); it fires once put away and"
            .. " taken out again")
    end
end

-- The gun's RangedWeapon takes `coil`'s values, or its own with `coil` nil. A value that cannot be set is
-- logged once and left as it is. A lower MaxChargeTime waits while the weapon holds charge (Q.held, released
-- by the think once the charge is spent), unless `now` (round end, Save & Quit, a failure). The weapon is woken
-- after a change and whenever it is given a charge time: a RangedWeapon with MaxChargeTime 0 puts itself to
-- sleep once reloaded (RangedWeapon.cs:183-187) and only Equip or a finished charge wakes it (:174, :252), but
-- a sleeping weapon never charges (Use returns at :250 before :252), so a gun given the coil-rifle's charge time
-- while out (or given it asleep by an earlier version, then reloaded) would never fire until put away and taken
-- out again. Awake with MaxChargeTime 0, it goes back to sleep by itself on its next update.
function Q.set_stats(tool, coil, now)
    local weapon = component_of(tool, "RangedWeapon")
    local values = Q.values_of(coil or tool)
    local changed = false
    Q.held[tool.ID] = nil
    for _, stat in ipairs(Q.STATS) do
        if not Q.unsettable[stat.prop] then
            local value = values[stat.prop]
            local ok, err = pcall(function()
                local current = weapon[stat.prop]
                if current == value then return end
                if stat.prop == "MaxChargeTime" and not now and (tonumber(value) or 0) < (tonumber(current) or 0)
                    and charging(weapon) then
                    Q.held[tool.ID] = tool
                    return
                end
                weapon[stat.prop] = value
                changed = true
            end)
            if not ok then
                Q.unsettable[stat.prop] = true
                UAP.Log("arm quality: cannot set the harpoon gun's " .. stat.prop .. " (" .. tostring(err)
                    .. "); it keeps its value")
            end
        end
    end
    if changed or (tonumber(values.MaxChargeTime) or 0) > 0 then wake(weapon) end
end

-- The launcher's coil-rifle look on (`on` true) or off: its Holdable's Q.LOOK.
-- A look that cannot be set is logged once and left plain: a cosmetic never turns the module off.
function Q.set_look(launcher, on)
    if Q.unsettable[Q.LOOK] then return end
    local ok, err = pcall(function()
        local holdable = component_of(launcher, "Holdable")
        if holdable[Q.LOOK] ~= on then holdable[Q.LOOK] = on end
    end)
    if not ok then
        Q.unsettable[Q.LOOK] = true
        UAP.Log("arm quality: cannot set the flare launcher's look (" .. tostring(err) .. "); it keeps the plain look")
    end
end

-- True while `arm` has a gun, in it or in its hand, with the coil values on.
local function coil_look(arm)
    for _, tool in ipairs(Q.tools_of(arm)) do
        if is_gun(tool) and Q.powered[tool.ID] == true then return true end
    end
    return false
end

-- Each launcher of `arm`, in it or in its hand, shows the coil-rifle look when `on`, else the plain one.
local function set_launcher_look(arm, on)
    for _, tool in ipairs(Q.tools_of(arm)) do
        if is_launcher(tool) then Q.set_look(tool, on) end
    end
end

-- The gun's quality from its gun slot (or its arm, `arm` or found, when the slot is empty), and its values:
-- the stored coil-rifle's while the arm's battery has charge, else its own; the arm's launcher follows the look.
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
    if arm ~= nil then set_launcher_look(arm, powered) end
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

-- One tool of `arm` takes the arm's quality (the gun: see Q.apply_gun; the launcher also takes the look of the
-- arm's gun).
function Q.hand_down_tool(arm, tool)
    if is_gun(tool) then
        Q.apply_gun(tool, arm)
    else
        set_quality(tool, arm.Quality)
        if is_launcher(tool) then Q.set_look(tool, coil_look(arm)) end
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
        if id_of(item) == Q.ARM_ID and (Q.arm_holds_gun(item) or Q.arm_holds_flares(item)) then return false end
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

-- True when `item` must not be sold: a Diver's Arm whose gun holds a stored gun or whose launcher holds
-- anything, such a gun, the gun stored in it, such a launcher, or an item inside a launcher.
local function keep(item)
    local id = id_of(item)
    if id == Q.ARM_ID then return Q.arm_holds_gun(item) or Q.arm_holds_flares(item) end
    if id == Q.GUN then return Q.stored(item) ~= nil end
    if id == Q.LAUNCHER then return Q.loaded(item) end
    local parent = item.Container
    if Q.STORED[id] and parent ~= nil and is_gun(parent) then return true end
    return is_launcher(parent)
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

-- Each gun whose MaxChargeTime drop was held is evaluated again once its charge is spent.
local function release_held()
    for id, gun in pairs(Q.held) do
        if gun.Removed == true then
            Q.held[id] = nil
        elseif not charging(component_of(gun, "RangedWeapon")) then
            Q.apply_gun(gun)
        end
    end
end

-- think: the items created since the last frame, the power of each gun holding a coil-rifle, then the guns
-- whose charge time drop is held.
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
    if Q.enabled == true and next(Q.held) ~= nil then guarded(release_held) end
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

-- Round end, before the campaign saves: every gun gets its own values back at once (the saved two among them)
-- and every launcher the plain look.
function Q.on_round_end()
    guarded(function()
        Q.reset()
        for _, item in ipairs(UAP.to_array(Item.ItemList)) do
            if is_gun(item) then
                Q.set_stats(item, nil, true)
            elseif is_launcher(item) then
                Q.set_look(item, false)
            end
        end
    end)
end

-- Before-patch on CampaignMode.HandleSaveAndQuit(), by name (no parameters, no overload): single-player Save &
-- Quit saves without ending the round, so every gun gets its own values back here, as at round end. Returns
-- nothing.
function Q.on_save_and_quit()
    Q.on_round_end()
end

-- The console command ---------------------------------------------------------------------------------

Q.COMMAND = "pp_armquality"
Q.LEVEL_NAMES = { "normal", "good", "excellent", "masterwork" } -- quality levels 0-3 (Quality.MaxQuality is 3)
Q.COMMAND_HELP = "pp_armquality <0-3|normal|good|excellent|masterwork> [character name]: sets the quality level of"
    .. " the Prosthetics Plus arms a character wears, and so of their built-in tools (yours without a name). In"
    .. " multiplayer it runs on the server, for the host or a client given the command; every client, yours"
    .. " included, sees the new level only once the items are sent again, from the next round or load of a"
    .. " campaign (the game sends an item's quality only when it spawns)."

-- The level `text` names (a number 0-3 or a level name, any case), or nil.
function Q.parse_level(text)
    if text == nil then return nil end
    local s = string.lower(tostring(text))
    local n = tonumber(s)
    if n ~= nil then
        if n == math.floor(n) and n >= 0 and n < #Q.LEVEL_NAMES then return n end
        return nil
    end
    for i, name in ipairs(Q.LEVEL_NAMES) do
        if name == s then return i - 1 end
    end
    return nil
end

-- The package arms `character` wears, left then right.
function Q.worn_arms(character)
    local out = {}
    local inventory = character.Inventory
    if inventory == nil then return out end
    for _, side in ipairs(UAP.SIDES) do
        local arm = inventory.GetItemInLimbSlot(InvSlotType[side.prosthetic])
        if Q.is_arm(arm) then out[#out + 1] = arm end
    end
    return out
end

-- The character named `name` (any case), or nil.
function Q.find_character(name)
    local wanted = string.lower(name)
    for _, character in ipairs(UAP.to_array(Character.CharacterList)) do
        if character.Removed ~= true and string.lower(tostring(character.Name)) == wanted then return character end
    end
    return nil
end

-- Runs pp_armquality with `args` (its words after the name; a name may be several words) for the character
-- `default` when no name is given. Sets the Quality of each package arm the character wears and hands it down
-- to the arm's tools (Q.hand_down). Returns the reply.
function Q.run_command(args, default)
    args = UAP.to_array(args)
    local usage = "usage: " .. Q.COMMAND .. " <0-3|normal|good|excellent|masterwork> [character name]"
    if Q.enabled ~= true then return Q.COMMAND .. ": arm quality is off; nothing changed" end
    local level = Q.parse_level(args[1])
    if level == nil then return usage end
    local character, name
    if #args >= 2 then
        name = table.concat(args, " ", 2)
        character = Q.find_character(name)
        if character == nil then return Q.COMMAND .. ": no character named \"" .. name .. "\"" end
    else
        character = default
        if character == nil then return Q.COMMAND .. ": no character of yours; name one. " .. usage end
    end
    name = tostring(character.Name)
    local arms = Q.worn_arms(character)
    if #arms == 0 then return Q.COMMAND .. ": " .. name .. " wears no Prosthetics Plus arm" end
    local set, kept = 0, {}
    local ok, err = pcall(function()
        for _, arm in ipairs(arms) do
            arm.Quality = level
            -- Item.Quality ignores a write to an item without a Quality component (Item.cs:1074-1087)
            if arm.Quality == level then
                set = set + 1
                Q.hand_down(arm)
            else
                kept[#kept + 1] = tostring(arm.Name)
            end
        end
    end)
    if not ok then
        Q.fail(err)
        return Q.COMMAND .. ": failed, arm quality is off: " .. tostring(err)
    end
    local reply = Q.COMMAND .. ": " .. set .. " of " .. name .. "'s arms set to " .. Q.LEVEL_NAMES[level + 1]
    if #kept > 0 then reply = reply .. "; without a quality level: " .. table.concat(kept, ", ") end
    if set > 0 and Game.IsMultiplayer == true then
        reply = reply .. " (every client, yours included, sees it from the next round or load)"
    end
    return reply
end

-- The character a local console means without a name: the one controlled (single player); a dedicated server
-- has none.
local function controlled()
    local ok, character = pcall(function() return Character.Controlled end)
    if ok then return character end
    return nil
end

-- A client's request (the server checks its permission first, DebugConsole.ExecuteClientCommand): the reply
-- goes to that client's console.
function Q.on_client_command(client, _, args)
    local ok, reply = pcall(Q.run_command, args, client.Character)
    if not ok then reply = Q.COMMAND .. ": failed: " .. tostring(reply) end
    local sent = pcall(function() Game.Server.SendConsoleMessage(reply, client) end)
    if not sent then UAP.Log(reply) end
end

-- The local console (single player, a dedicated server's own console).
function Q.on_command(args)
    local ok, reply = pcall(Q.run_command, args, controlled())
    if not ok then reply = Q.COMMAND .. ": failed: " .. tostring(reply) end
    UAP.Log(reply)
end

-- Registers the command where the game is authoritative; a multiplayer client relays an unknown command to
-- the server (DebugConsole.ExecuteCommand). The game's permission check covers a client's request: the host
-- passes, any other client needs the console permission and this command (givecommandperm). A failure here
-- logs one line and leaves the rest of arm quality on.
local function add_command()
    local ok, err = pcall(function()
        Game.RemoveCommand(Q.COMMAND) -- a Lua reload adds it once
        Game.AddCommand(Q.COMMAND, Q.COMMAND_HELP, Q.on_command, function()
            return { { "0", "1", "2", "3", "normal", "good", "excellent", "masterwork" } }
        end)
        if SERVER == true then Game.AssignOnClientRequestExecute(Q.COMMAND, Q.on_client_command) end
    end)
    if not ok then UAP.Log("arm quality: no " .. Q.COMMAND .. " command (" .. tostring(err) .. ")") end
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
-- reachable and registers the rest on every process, and the shot's cost and the console command where
-- `authoritative` (single player, a server process).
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
    if Q.authoritative then add_command() end
    if UAP.is_round_running() then Q.apply_all() end
    if Q.enabled then UAP.Log("arm quality on") end
end
