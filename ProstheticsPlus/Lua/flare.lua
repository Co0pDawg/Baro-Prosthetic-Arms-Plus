-- Prosthetics Plus flare launcher: the Diver's Arm's mode 5 (diverarm_flarelauncher, Items/diverarm.xml) fires the
-- flares loaded in it. Loaded by Lua/Autorun/init.lua after Lua/autohand.lua (it uses UAP.identifier_of,
-- UAP.to_array, UAP.SIDES, UAP.is_round_running and AutoHand.is_own_tool); its state is ProstheticsPlus.Flare.
--
-- Why Lua: a RangedWeapon launches only a contained item with a Projectile component (RangedWeapon.cs:360-361) and
-- fires on the press; a flare has none, and a StatusEffect on contained items takes the whole stack
-- (Item.cs:2373-2391). So the launcher is a plain shootable Holdable (no RangedWeapon; its own Use does nothing,
-- Holdable.cs:1353), and this file, where the game is authoritative (single player, a server process), does the
-- firing with the real item: no flare is spawned or deleted. Not tested in game.
--   * Charge: each think, for each launcher in the hand of the Diver's Arm worn on that side (proven by identifier
--     and the worn side, AutoHand.is_own_tool, no tool index), while its holder can act (alive, AllowInput: not
--     stunned or incapacitated, Character.cs:885) and holds the aim key, the time the shoot key is held is counted
--     (Character.IsKeyDown, which on a server reads a remote player's input flags, Character.cs:2024-2025).
--   * Shot: on the release of the shoot key (also when the aim key is let go in the same frame). It takes one
--     item from the loaded stacks (the first slot's stack, then the second's: Inventory.GetItemAt gives a
--     stack's first item), drops it with Item.Drop (Item.cs:3892-3936: out of the launcher, its body on, a
--     network event to the clients), places it at the muzzle (F.TUNING.MUZZLE along the aim from the
--     launcher's centre) or, when a wall, a closed door, the level or a blocking item lies between the holder's
--     shoulder and the muzzle (or that check fails), at the holder (F.start_position), lights it (every LightComponent's IsOn = true,
--     LightComponent.cs:105-114; this also lights the EK electro flare, whose own switch is a tick box) and
--     gives it an impulse along the line from the holder to the cursor (Character.CursorWorldPosition, as
--     Throwable.cs:167 aims a throw): speed x body mass, as Throwable.cs:207 and Projectile.cs:638 scale theirs.
--     The speed grows linearly with the hold time from F.TUNING.TAP_SPEED (a tap: a short lob that lands a
--     little in front) to F.TUNING.FULL_SPEED at F.TUNING.CHARGE_TIME (the 40 mm grenade's launch speed,
--     weapons.xml:1002). For the flight the flare gets a projectile's water drag (Projectile.cs:74, 626) and
--     continuous collision (IsBullet, as Throwable.cs:212 and Projectile.cs:649), both put back once it slows
--     below F.TUNING.SETTLE_SPEED (as Throwable.cs:82-97) or after F.TUNING.FLIGHT_TIME. Shots are at least
--     F.TUNING.COOLDOWN apart. Nothing loaded: nothing happens (no sound: a sound would need a client-side effect).
--   * No shot: a charge ends without a shot when the launcher leaves the hand (a mode swap, the arm taken off, auto
--     hand's stow), the holder dies, is stunned or incapacitated, lets go of the aim key while still holding the
--     shoot key, or another character holds it; the shot is only ever on the release. No charge starts, and one
--     under way ends, while the game would refuse a held item's use (F.use_blocked): a ranged weapon in either
--     hand (as the vanilla flare's DisableWhenRangedWeaponEquipped, Holdable.cs:398-399, 1796-1803) or a selected
--     item that disables item use (a periscope: DisableItemUsageWhenSelected, Character.cs:2723-2735).
--   * A key reset reads as a release and fires, as a started vanilla throw completes: the cursor over a GUI
--     element, the chat box or console open, the pause menu (client Character.cs:297-306, PlayerInput.cs:19-43),
--     or on a server 0.5 s without an input packet from the player (server CharacterNetworking.cs:84-140).
-- Multiplayer: a client runs none of this. The server's drop and impulse reach the clients through the game's own
-- item sync (the drop's network event, then position updates, Item.cs:3896-3904, server Item.cs:386-395); the
-- light's IsOn reaches them through the server's 0.5 s delayed light event (server LightComponent.cs:12-43), so a
-- client can see the flare lit up to half a second late. Without LuaCs the launcher loads and unloads flares and
-- fires nothing.
-- Every hook body is guarded: a failure logs "flare launcher off: <error>" once and turns the feature off for the
-- session; flares still loaded stay in the launcher, and a flare in flight keeps flying with its drag put back.

local UAP = ProstheticsPlus
local F = UAP.Flare or {}
UAP.Flare = F

-- Tuning: speeds in metres per second (sim units; the impulse is speed x the flare's mass), times in seconds.
F.TUNING = {
    TAP_SPEED = 4.0,     -- a tap: a short lob (the vanilla flare throw is 6, throwforce 2 x 3, Throwable.cs:207)
    FULL_SPEED = 20.0,   -- full charge: the 40 mm grenade's launch impulse (weapons.xml:1002)
    CHARGE_TIME = 1.0,   -- hold time to reach FULL_SPEED, linear from TAP_SPEED
    COOLDOWN = 0.5,      -- least time between shots: about a vanilla throw's swing (Throwable.cs:146, 161)
    WATER_DRAG = 0.1,    -- the flare's water drag in flight: a projectile's (Projectile.cs:74)
    SETTLE_SPEED = 5.0,  -- below this the flight ends (Throwable.cs:30)
    FLIGHT_TIME = 10.0,  -- the flight ends after this long in any case
    MUZZLE = 0.45,       -- metres from the launcher's centre to its muzzle, along the aim (half its 91 px sprite)
}
F.LAUNCHER = "diverarm_flarelauncher"
F.ARM = "diverarmprosthetic"
-- What stops the flare's start, one cast each (as Projectile.cs:481-486 checks a gun's barrel; a closed door's
-- body is a CollisionWall, Door.cs:298). One cast per category: a combined Category is an enum bitwise or.
F.BLOCKING = { "CollisionWall", "CollisionLevel", "CollisionItemBlocking" }

-- MoonSharp has math.atan2; a Lua 5.3+ math.atan takes (y, x) instead (as Lua/armwheel.lua reads it).
local atan2 = math.atan2 or math.atan

function F.reset()
    F.launchers = {} -- launcher ID -> launcher item, every one known (created, or found at round start and load)
    F.charging = {}  -- launcher ID -> { character_id, held }: a shot being charged
    F.cooldown = {}  -- launcher ID -> seconds until it may fire again
    F.flying = {}    -- flare ID -> { item, time }: a launched flare until it settles
end

F.reset()

-- Puts a flying flare's water drag and collision back to its own.
local function land(rec)
    local item = rec.item
    if item.Removed == true then return end
    item.ResetWaterDragCoefficient()
    local body = item.body
    if body ~= nil then body.FarseerBody.IsBullet = false end
end

-- Turns the flare launcher off for the session, logging the reason once. Flares in flight get their own drag back
-- (best effort); nothing else is moved.
function F.fail(err)
    if F.enabled == false then return end
    F.enabled = false
    UAP.Log("flare launcher off: " .. tostring(err))
    for _, rec in pairs(F.flying) do pcall(land, rec) end
    F.reset()
end

local function guarded(fn, ...)
    if F.enabled ~= true then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then
        F.fail(result)
        return nil
    end
    return result
end

-- Reading the world -----------------------------------------------------------------------------------------

function F.is_launcher(item)
    return item ~= nil and UAP.identifier_of(item) == F.LAUNCHER
end

-- The character holding `launcher` in the hand of the Diver's Arm worn on that side, or nil (in the arm, in a
-- crate, on the floor, in a hand of another arm or of none). A crate's inventory has no GetItemInLimbSlot: the
-- read raises, and the launcher has no holder.
function F.holder(launcher)
    if launcher.Container ~= nil then return nil end
    local inventory = launcher.ParentInventory
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        local read, held = pcall(function() return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end)
        if not read then return nil end
        if held ~= nil and held.ID == launcher.ID then
            local arm = inventory.GetItemInLimbSlot(InvSlotType[side.prosthetic])
            if arm ~= nil and UAP.identifier_of(arm) == F.ARM and UAP.AutoHand.is_own_tool(arm, launcher) then
                return inventory.Owner
            end
            return nil
        end
    end
    return nil
end

-- True while `character` may fire: alive, not removed, not stunned or incapacitated (Character.AllowInput).
function F.can_act(character)
    return character.IsDead ~= true and character.Removed ~= true and character.AllowInput == true
end

local function disables_use(item)
    return item ~= nil and item.Prefab.DisableItemUsageWhenSelected == true
end

local function is_ranged_weapon(item)
    if item == nil then return false end
    for _, component in ipairs(UAP.to_array(item.Components)) do
        if string.lower(tostring(component.Name)) == "rangedweapon" then return true end
    end
    return false
end

-- True while the game would refuse `character` a held item's use: a selected item (or secondary one) that
-- disables item use (Character.cs:2723-2735), or a ranged weapon in either hand (Holdable.cs:1796-1803, which
-- the vanilla flare and glowstick follow, tools.xml:863).
function F.use_blocked(character)
    if disables_use(character.SelectedItem) or disables_use(character.SelectedSecondaryItem) then return true end
    local inventory = character.Inventory
    for _, side in ipairs(UAP.SIDES) do
        if is_ranged_weapon(inventory.GetItemInLimbSlot(InvSlotType[side.hand])) then return true end
    end
    return false
end

-- Where a shot starts: `muzzle` when nothing blocks the line from the holder's aim source (the shoulder,
-- AnimController.AimSourceSimPos, as RangedWeapon.cs:326 passes it) to it, else, or when the cast fails, the
-- holder's own position (where Item.Drop puts a thrown item, Item.cs:3922-3925).
function F.start_position(character, muzzle)
    local ok, clear = pcall(function()
        local source = character.AnimController.AimSourceSimPos
        for _, category in ipairs(F.BLOCKING) do
            if Submarine.PickBody(source, muzzle, nil, Physics[category]) ~= nil then return false end
        end
        return true
    end)
    if ok and clear == true then return muzzle end
    return character.SimPosition
end

-- The next loaded item: the first slot's stack first, then the second's. Nil when the launcher is empty.
function F.next_flare(launcher)
    local inventory = launcher.OwnInventory
    if inventory == nil then return nil end
    for i = 0, (tonumber(inventory.Capacity) or 0) - 1 do
        local item = inventory.GetItemAt(i)
        if item ~= nil then return item end
    end
    return nil
end

-- The launch speed for a hold of `held` seconds.
function F.speed(held)
    local t = F.TUNING
    local share = math.max(0, math.min(1, (tonumber(held) or 0) / t.CHARGE_TIME))
    return t.TAP_SPEED + (t.FULL_SPEED - t.TAP_SPEED) * share
end

-- Firing -------------------------------------------------------------------------------------------------

-- Every LightComponent of `item` on.
local function light(item)
    for _, component in ipairs(UAP.to_array(item.Components)) do
        if tostring(component.Name) == "LightComponent" and component.IsOn ~= true then component.IsOn = true end
    end
end

-- One shot: one item out of the launcher, placed at its muzzle, lit, launched along the aim at the speed for
-- `held` seconds of charge. Returns the item launched, or nil when nothing is loaded.
function F.fire(launcher, character, held)
    local flare = F.next_flare(launcher)
    if flare == nil then return nil end
    local from, to = character.WorldPosition, character.CursorWorldPosition
    local dx, dy = to.X - from.X, to.Y - from.Y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then dx, dy, length = 0, 1, 1 end -- the cursor on the character: straight up, as a throw
    dx, dy = dx / length, dy / length
    -- Item.Drop enables the body (Item.cs:3907-3910, Holdable.cs:622), puts the flare in the holder's submarine
    -- (Holdable.cs:634) and at the launcher (Item.cs:3930-3936), and takes it out of the launcher; the holder's
    -- own inventory never held it, so its RemoveItem does nothing (CharacterInventory.cs:394).
    flare.Drop(character, true, true, false)
    local centre = launcher.SimPosition
    local muzzle = Vector2(centre.X + dx * F.TUNING.MUZZLE, centre.Y + dy * F.TUNING.MUZZLE)
    flare.SetTransform(F.start_position(character, muzzle), atan2(dy, dx))
    light(flare)
    local body = flare.body
    if body ~= nil then
        local scale = F.speed(held) * body.Mass
        body.ApplyLinearImpulse(Vector2(dx * scale, dy * scale))
        flare.WaterDragCoefficient = F.TUNING.WATER_DRAG
        body.FarseerBody.IsBullet = true
        F.flying[flare.ID] = { item = flare, time = 0 }
    end
    F.cooldown[launcher.ID] = F.TUNING.COOLDOWN
    return flare
end

-- Hooks -----------------------------------------------------------------------------------------------

-- One launcher's charge for one frame of `delta` seconds.
local function step(launcher, delta)
    local id = launcher.ID
    if F.cooldown[id] ~= nil then
        F.cooldown[id] = F.cooldown[id] - delta
        if F.cooldown[id] <= 0 then F.cooldown[id] = nil end
    end
    local rec = F.charging[id]
    local character = F.holder(launcher)
    if character == nil or not F.can_act(character) or (rec ~= nil and rec.character_id ~= character.ID)
        or F.use_blocked(character) then
        F.charging[id] = nil
        return
    end
    local shoot = character.IsKeyDown(InputType.Shoot) == true
    local aim = character.IsKeyDown(InputType.Aim) == true
    if rec ~= nil and not shoot then
        -- the release fires, also when the aim key is let go in the same frame
        F.charging[id] = nil
        F.fire(launcher, character, rec.held)
    elseif not aim then
        F.charging[id] = nil
    elseif shoot then
        if rec ~= nil then
            rec.held = rec.held + delta
        elseif F.cooldown[id] == nil then
            F.charging[id] = { character_id = character.ID, held = 0 }
        end
    end
end

-- A flying flare: its flight ends once it is slow, picked up, removed, or after FLIGHT_TIME.
local function fly(id, rec, delta)
    local item = rec.item
    rec.time = rec.time + delta
    if item.Removed == true then
        F.flying[id] = nil
        return
    end
    local velocity = item.body.LinearVelocity
    local speed = math.sqrt(velocity.X * velocity.X + velocity.Y * velocity.Y)
    if speed < F.TUNING.SETTLE_SPEED or rec.time >= F.TUNING.FLIGHT_TIME or item.ParentInventory ~= nil then
        F.flying[id] = nil
        land(rec)
    end
end

-- think: the flights, then every known launcher's charge (a flare launched now is first looked at in the next
-- frame, after the physics step). Nothing while the game is paused.
function F.update(delta)
    if F.enabled ~= true then return end
    guarded(function()
        if Game.Paused == true then return end
        delta = tonumber(delta) or 0
        for id, rec in pairs(F.flying) do fly(id, rec, delta) end
        for id, launcher in pairs(F.launchers) do
            if launcher.Removed == true then
                F.launchers[id], F.charging[id], F.cooldown[id] = nil, nil, nil
            else
                step(launcher, delta)
            end
        end
    end)
end

-- item.created: a new launcher is known from now on.
function F.on_item_created(item)
    guarded(function()
        if F.is_launcher(item) then F.launchers[item.ID] = item end
    end)
end

-- Round start, and load while a round runs: every launcher in the world; nothing charging or flying.
function F.scan()
    guarded(function()
        F.reset()
        for _, item in ipairs(UAP.to_array(Item.ItemList)) do
            if F.is_launcher(item) then F.launchers[item.ID] = item end
        end
    end)
end

-- Round end: flights land, nothing is remembered.
function F.on_round_end()
    guarded(function()
        for _, rec in pairs(F.flying) do land(rec) end
        F.reset()
    end)
end

-- Install --------------------------------------------------------------------------------------------

-- Registers the hooks where `authoritative` (single player, a server process); a multiplayer client registers
-- nothing. A failure turns the feature off.
function F.install(authoritative)
    F.reset()
    F.enabled = true
    if authoritative ~= true then return end
    local ok, err = pcall(function()
        Hook.Add("think", "ProstheticsPlus.flareThink", F.update)
        Hook.Add("item.created", "ProstheticsPlus.flareItemCreated", F.on_item_created)
        Hook.Add("roundStart", "ProstheticsPlus.flareRoundStart", F.scan)
        Hook.Add("roundEnd", "ProstheticsPlus.flareRoundEnd", F.on_round_end)
    end)
    if not ok then
        F.fail(err)
        return
    end
    if UAP.is_round_running() then F.scan() end
    if F.enabled then UAP.Log("flare launcher on") end
end
