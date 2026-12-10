-- Prosthetics Plus auto hand: when the wearer of one of the package's arms (AH.ARM_TOOLS: the
-- utility arms, the medic arms, the Diver's Arm, the Security Arm and the five DLC weapon arms of
-- Items/descendantarms.xml) picks something up that needs the arm's hand
-- while one of the arm's tools is in it, the tool is stowed so the pickup works, and it goes back to
-- the hand once that hand is free again. Loaded by Lua/Autorun/init.lua after Lua/core.lua (it uses
-- UAP.ALL_TOOLS, UAP.identifier_of, UAP.to_array, UAP.swappable_of and UAP.SIDES); its state is
-- ProstheticsPlus.AutoHand.
--
-- Why it is needed: the arm makes its tool impossible to unhold (SwappableProsthetic.cs:260), so
-- CharacterInventory.TryPutItem will not move it out of the way (CharacterInventory.cs:599-617), and
-- a pickup from the world never asks the arm to let go (Pickable.OnPicked, Pickable.cs:153-206).
-- Each arm whose tool blocks is asked on its own: its SwappableProsthetic.AttemptToFreeHands(item,
-- true) stows the tool through ResetMode (SwappableProsthetic.cs:313-324, 413-443). The inventory-wide
-- CharacterInventory.AttemptToFreeHandsFor(item, true) is not used, because it asks every worn item
-- (CharacterInventory.cs:333-343) and would also stow a crude arm blade or the other arm. A tool is
-- never dropped or removed: it deletes itself one second after leaving every inventory.
--
-- Patch A (single player and server): after a failed Pickable.OnPicked by a player, stow and retry
--   once; a retry that still fails puts the tools straight back. An item already in the picker's
--   inventory (another mod's After-patch retried the pickup first) is left alone.
-- Patch B (single player only; registered on a multiplayer client too, but it does nothing in
--   multiplayer): before an unforced AttemptToFreeHandsFor for the local player's own character, the
--   arms whose tool holds a hand the item needs stow it.
-- Patch C (single player only; registered wherever Patch B is, and like it inert in multiplayer):
--   a put into the local player's own hands that never asks the arms to let go: the quick-use take
--   from a container or another character (double-click; client CharacterInventory.cs:1064-1090 ->
--   TryPutItemWithAutoEquipCheck, shared :433), and a drop on a hand slot that does not hold the tool
--   (client Inventory.cs:1476-1483 asks the arms only for the slot dropped on; the index TryPutItem,
--   shared :689-739, then refuses while the other hand holds a stuck tool). After such a put fails
--   only because arm tools hold the hands the item needs, those tools are stowed and the put is
--   retried once, the way Patch A retries; a retry that still fails puts the tools straight back.
--   Never when the item has a free Any slot it may go in, fits in the held tool, is a restraint or an
--   arm's own tool, or for a bot or another character. A floor pickup stays Patch A's.
-- These client-side patches act in single player only: see the comment above AH.force_free_hands.
-- Switch back (single player and server): a throttled think puts each stowed tool back once its
--   hand is free, unless the wearer chose a mode, took the arm off, died, or the round ended.
-- Every patch registration and engine call is wrapped: a failure logs "auto hand off: <error>" once
-- and turns the feature off for the session. The upgrade step in core.lua does not depend on it.

local UAP = ProstheticsPlus
local AH = UAP.AutoHand or {}
UAP.AutoHand = AH

-- The arms auto hand serves, by identifier, each with its own tools (its ItemContainer's spawnwithid in
-- Items/*.xml). Add an arm here to give it auto hand. The upgrade step in core.lua keeps its own
-- per-arm lists (UAP.ARMS). An arm's tool in its hand is recognised by its identifier,
-- not by the game's marks, which say that some prosthetic's tool is held but not whose:
-- Item.ProstheticSwappableIndex is set on every tool an arm links and never cleared by the game
-- (SwappableProsthetic.cs:248-253, Item.cs:358; Lua/mount.lua clears it on an unmounted weapon), and
-- IsStuckInHandSlot is any held item that cannot be unheld (Item.cs:1312), an arm blade's blade too.
-- The advanced arm's scanner is a component of the arm, never in a hand, so it is no tool here. Every
-- arm has the shared armflashlight (Items/armlight.xml), so that identifier is a tool of each of
-- them; the Diver's Arm's flare launcher comes after it. A weapon mounted on a Security Arm
-- (Lua/mount.lua) is that arm's tool too, though not listed here: AH.is_arm_tool asks the mount.
AH.ARM_TOOLS = {
    utilityarmprosthetic = UAP.ALL_TOOLS,
    utilityarmprosthetic_damaged = UAP.ALL_TOOLS,
    medicarmprosthetic = { "medicarm_bonesaw", "medicarm_syringegun", "medicarm_pouch", "armflashlight" },
    medicarmprosthetic_advanced = {
        "medicarm_bonesaw", "medicarm_advancedsyringegun", "medicarm_pouch", "armflashlight",
    },
    diverarmprosthetic = {
        "diverarm_harpoongun", "diverarm_knife", "diverarm_sonar", "armflashlight", "diverarm_flarelauncher",
    },
    securityarmprosthetic = { "securityarm_stunbaton", "armflashlight" },
    flamerarmprosthetic = { "flamerarm_flamer", "armflashlight" },
    prosthetichmgarm = { "prosthetichmgarm_hmg", "armflashlight" },
    kinetichammerprosthetic = { "kinetichammer", "armflashlight" },
    armbladeprosthetic = { "armblade_blade", "armflashlight" },
    prosthetic_propulsionarm = { "prosthetic_propulsionarm_propulsionitem", "armflashlight" },
}
AH.CHECK_INTERVAL = 0.25 -- seconds between switch-back checks
AH.PUT_TRIES = 3 -- failed attempts to put a tool back before the switch-back is given up
-- InvSlotType flag values (CharacterInventory.cs:13-17), for slot lists that reach Lua as numbers.
AH.HAND_FLAGS = { RightHand = 2, LeftHand = 4 }

-- The tool identifiers of an arm auto hand serves, or nil for any other item.
function AH.tools_of(arm)
    local identifier = UAP.identifier_of(arm)
    if identifier == nil then return nil end
    return AH.ARM_TOOLS[identifier]
end

-- True when `item` is one of `arm`'s own tools.
function AH.is_own_tool(arm, item)
    local tools = AH.tools_of(arm)
    local identifier = UAP.identifier_of(item)
    if tools == nil or identifier == nil then return false end
    for _, tool in ipairs(tools) do
        if tool == identifier then return true end
    end
    return false
end

-- True when `item` is one of `arm`'s tools: its own, or the weapon mounted on it (Mount.is_mounted,
-- false while the mount is off or not loaded). Auto hand stows and returns a mounted weapon as it does
-- the arm's own tools, always into and out of its own arm.
function AH.is_arm_tool(arm, item)
    if AH.is_own_tool(arm, item) then return true end
    local mount = UAP.Mount
    return mount ~= nil and mount.is_mounted ~= nil and mount.is_mounted(arm, item) == true
end

function AH.reset()
    AH.pending = {} -- switch-backs by arm ID
    AH.timer = 0
end

-- Turns auto hand off for the session, logging the reason once.
function AH.fail(err)
    AH.busy = false
    AH.pending = {}
    if AH.enabled == false then return end
    AH.enabled = false
    UAP.Log("auto hand off: " .. tostring(err))
end

-- True when an InvSlotType value includes the named hand. Enum values may reach Lua as numbers (LuaCs
-- does not register enum types: DefaultLuaRegistrar.cs:78) or as userdata whose text is the flag
-- names ("RightHand, LeftHand"); both are handled, without bitwise operators.
function AH.slot_has_hand(slot, hand)
    if type(slot) == "number" then
        return math.floor(slot / AH.HAND_FLAGS[hand]) % 2 == 1
    end
    for name in string.gmatch(tostring(slot), "%a+") do
        if name == hand then return true end
    end
    return false
end

local function needs_hand(slots, hand)
    for _, slot in ipairs(slots) do
        if AH.slot_has_hand(slot, hand) then return true end
    end
    return false
end

-- Handcuffs and other restraints keep their vanilla handling (the arm yields to them by itself,
-- SwappableProsthetic.cs:320).
local function is_hand_locker(item)
    return string.find(string.lower(tostring(item.Tags)), "handlocker", 1, true) ~= nil
end

-- The slots an item can be equipped in, from each of its components that has AllowedSlots
-- (Pickable.AllowedSlots, Pickable.cs:37; Item.AllowedSlots is a HashSet, which does not reach Lua
-- as a table). Components without the property raise on the read and are skipped.
local function item_slots(item)
    local slots = {}
    for _, component in ipairs(UAP.to_array(item.Components)) do
        local ok, list = pcall(function() return component.AllowedSlots end)
        if ok then
            for _, slot in ipairs(UAP.to_array(list)) do slots[#slots + 1] = slot end
        end
    end
    return slots
end

-- The arms of AH.ARM_TOOLS a character wears, one entry per arm: { character, character_id, arm,
-- arm_id, side, tool } where tool is one of that arm's tools (AH.is_arm_tool) in the arm's own hand, or nil.
function AH.worn_arms(character)
    local inventory = character.Inventory
    local out = {}
    for _, side in ipairs(UAP.SIDES) do
        local arm = inventory.GetItemInLimbSlot(InvSlotType[side.prosthetic])
        if arm ~= nil and AH.tools_of(arm) ~= nil then
            local tool = inventory.GetItemInLimbSlot(InvSlotType[side.hand])
            if not AH.is_arm_tool(arm, tool) then tool = nil end
            out[#out + 1] = {
                character = character,
                character_id = character.ID,
                arm = arm,
                arm_id = arm.ID,
                side = side,
                tool = tool,
            }
        end
    end
    return out
end

-- A filter for AH.stow: the arms whose tool is in a hand that `slots` can use.
local function blocks(slots)
    return function(entry) return needs_hand(slots, entry.side.hand) end
end

-- The hands to free for a pickup, one set per hand entry of the item's slots, in their order: a
-- one-handed item (RightHand,LeftHand) gives {RightHand} then {LeftHand}, so one arm is tried first;
-- a two-handed one (RightHand+LeftHand) gives {RightHand, LeftHand}.
local function hand_sets(slots)
    local sets, seen = {}, {}
    for _, slot in ipairs(slots) do
        local hands, key = {}, ""
        for _, side in ipairs(UAP.SIDES) do
            if AH.slot_has_hand(slot, side.hand) then
                hands[side.hand] = true
                key = key .. side.hand
            end
        end
        if key ~= "" and not seen[key] then
            seen[key] = true
            sets[#sets + 1] = hands
        end
    end
    return sets
end

-- True when the item can go into the tool itself (an oxygen tank into the cutter, a fuel tank into the
-- welder, syringes into either medic arm's gun, medicine into the pouch, spears into the Diver's
-- Arm's harpoon gun, a battery into its sonar or into any arm's flashlight). Dropped on the tool's
-- hand slot, vanilla then puts it into the tool still in that hand (Inventory.cs:633-643 ->
-- Item.Combine -> ItemContainer.Combine, ItemContainer.cs:857-876) or swaps it with the one inside
-- (Inventory.cs:650-658), so that tool must stay in the hand. CanBeContained(Item) asks whether any
-- slot's Containable takes the item, excluded tags first (ItemContainer.cs:568-572,
-- RelatedItem.cs:172-194), not whether a slot is free: so the pouch (chem,medical minus tool,weapon)
-- takes medicine but not a bone saw, and the advanced gun's two slots share one Containable.
local function fits_in_tool(tool, item)
    local inventory = tool.OwnInventory
    if inventory == nil then return false end
    return inventory.Container.CanBeContained(item) == true
end

-- Makes each of the character's worn arms (AH.worn_arms) that has its tool out and that `wants(entry)`
-- picks stow it, by calling that arm's own SwappableProsthetic.AttemptToFreeHands(item, true): a
-- public override (SwappableProsthetic.cs:313-324) that Lua can call once UAP.swappable_of has
-- registered the internal type; forced, it runs ResetMode and never reads `item`. Other prosthetics
-- and the arms not picked keep their tools. Returns an entry (see worn_arms) for each tool now back
-- inside its arm, or nil when an engine call failed (the tools already stowed are then put back).
-- Works while auto hand is off too, because the upgrade step in core.lua uses it.
function AH.stow(character, item, wants)
    local stowed = {}
    local ok, err = pcall(function()
        for _, entry in ipairs(AH.worn_arms(character)) do
            if entry.tool ~= nil and wants(entry) then
                UAP.swappable_of(entry.arm).AttemptToFreeHands(item, true)
                if entry.arm.OwnInventory.Contains(entry.tool) then stowed[#stowed + 1] = entry end
            end
        end
    end)
    if ok then return stowed end
    for _, entry in ipairs(stowed) do pcall(AH.try_switch_back, entry) end
    AH.fail(err)
    return nil
end

-- One switch-back attempt: "done" (the tool is back in the hand), "wait" (the hand is busy, or
-- putting the tool back failed fewer than PUT_TRIES times), or "forget" (the wearer died or left,
-- took the arm off, chose a mode, the tool is no longer inside the arm, it could not be put back,
-- or, for a stow made for a player's pickup, the player no longer controls that character). Mode 0
-- is read from the hand: the arm's Update keeps its mode equal to the tool in that hand
-- (SwappableProsthetic.cs:162-195). The tool goes back with the index overload of
-- CharacterInventory.TryPutItem (CharacterInventory.cs:689-739), which puts it in exactly the arm's
-- hand; the arm's next Update then adopts the mode and syncs clients (SwappableProsthetic.cs:188-193).
function AH.try_switch_back(entry)
    local character = entry.character
    if character.Removed == true or character.IsDead == true then return "forget" end
    if entry.for_player and character.IsPlayer ~= true then return "forget" end
    local inventory = character.Inventory
    local arm = inventory.GetItemInLimbSlot(InvSlotType[entry.side.prosthetic])
    if arm == nil or arm.ID ~= entry.arm_id then return "forget" end
    local in_hand = inventory.GetItemInLimbSlot(InvSlotType[entry.side.hand])
    if in_hand ~= nil and AH.is_arm_tool(arm, in_hand) then return "forget" end
    if not entry.arm.OwnInventory.Contains(entry.tool) then return "forget" end
    -- A weapon unmounted meanwhile is forgotten; while the mount is off, a weapon mounted on the arm is
    -- still one of its modes (the game keeps it listed), so its entry is kept.
    local mount = UAP.Mount
    if not AH.is_arm_tool(arm, entry.tool) and not (mount ~= nil and mount.enabled == false) then
        return "forget"
    end
    if in_hand ~= nil then return "wait" end
    local index = inventory.FindLimbSlot(InvSlotType[entry.side.hand])
    local function put_back()
        return inventory.TryPutItem(entry.tool, index, false, false, character, true, false, true, false, false)
    end
    -- The arm's own move: taking a mounted weapon out of the arm this way is not an unmount.
    local put
    if mount ~= nil and mount.arm_move ~= nil then put = mount.arm_move(arm, put_back) else put = put_back() end
    if put == true then return "done" end
    entry.put_tries = (entry.put_tries or 0) + 1
    if entry.put_tries < AH.PUT_TRIES then return "wait" end
    UAP.Log("auto hand: could not put the " .. tostring(UAP.identifier_of(entry.tool))
        .. " back in the hand; pick its mode to get it out.")
    return "forget"
end

-- Puts a stowed tool back now when its hand is free, or once it is (while auto hand is on).
function AH.switch_back(entry)
    local ok, result = pcall(AH.try_switch_back, entry)
    if not ok then
        AH.fail(result)
        return
    end
    if result == "wait" then AH.remember(entry) end
end

-- Watches a stowed tool for the switch-back, where the game is authoritative.
function AH.remember(entry)
    if AH.authoritative then AH.pending[entry.arm_id] = entry end
end

-- think: checks the pending switch-backs about four times a second; nothing while there are none.
function AH.update(delta)
    if AH.enabled ~= true or next(AH.pending) == nil then return end
    AH.timer = AH.timer - delta
    if AH.timer > 0 then return end
    AH.timer = AH.CHECK_INTERVAL
    local ok, err = pcall(function()
        local ids = {}
        for id in pairs(AH.pending) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            if AH.try_switch_back(AH.pending[id]) ~= "wait" then AH.pending[id] = nil end
        end
    end)
    if not ok then AH.fail(err) end
end

-- Patch A ------------------------------------------------------------------------------------------

-- Retries a pickup that failed only because an arm's tool holds a hand the item needs. Returns the
-- retry's result, or nil when it did not act.
function AH.retry_pick(instance, ptable)
    if ptable.OriginalReturnValue ~= false then return nil end
    local picker = ptable["picker"]
    if picker == nil or picker.IsPlayer ~= true then return nil end -- players only: not bots, not pets
    local item = instance.Item
    if is_hand_locker(item) then return nil end
    -- Already the picker's: another mod's After-patch on OnPicked ran first and its own retry put the
    -- item in the picker's inventory, while OriginalReturnValue is still false. A successful OnPicked
    -- leaves the item there (Pickable.cs:173-176, TryPutItemWithAutoEquipCheck), hand slot or not, so
    -- nothing is stowed for it. Compared by ID, as everywhere in this file.
    local parent = item.ParentInventory
    if parent ~= nil and parent.Owner ~= nil and parent.Owner.ID == picker.ID then return nil end
    -- Free one set of hands at a time (see hand_sets) and retry after each set that stowed a tool.
    local stowed = {}
    for _, hands in ipairs(hand_sets(UAP.to_array(instance.AllowedSlots))) do
        local more = AH.stow(picker, item, function(entry) return hands[entry.side.hand] == true end)
        if more == nil then break end -- the stow failed (auto hand is now off)
        if #more > 0 then
            for _, entry in ipairs(more) do
                entry.for_player = true
                stowed[#stowed + 1] = entry
            end
            AH.busy = true -- the retry runs this patch again
            local done, result = pcall(function()
                return instance.OnPicked(picker, ptable["pickDroppedStack"], ptable["playSound"])
            end)
            AH.busy = false
            if done and result == true then
                for _, entry in ipairs(stowed) do AH.remember(entry) end
                return true
            end
            if not done then
                for _, entry in ipairs(stowed) do AH.switch_back(entry) end
                error(result, 0)
            end
        end
    end
    if #stowed == 0 then return nil end
    for _, entry in ipairs(stowed) do AH.switch_back(entry) end
    return false
end

-- After-patch on Pickable.OnPicked(Character, bool, bool). It returns a value only when it retried:
-- any returned value, even nil, replaces the original result (LuaPatcherService.cs:550-580).
function AH.on_picked(instance, ptable)
    if AH.enabled ~= true or AH.busy then return end
    local ok, result = pcall(AH.retry_pick, instance, ptable)
    if not ok then
        AH.fail(result)
        return
    end
    if result ~= nil then return result end
end

-- Patch B ------------------------------------------------------------------------------------------

-- Callers of AttemptToFreeHandsFor (CharacterInventory.cs:333): the drag onto an occupied hand slot
-- (client Inventory.cs:1476-1480) and the quick-use equip after a failed first try (client
-- CharacterInventory.cs:1015-1019) pass force=false; the AI passes force=true (AIController.cs:411,
-- AIObjectiveCombat.cs:1082); a server replays a client's inventory state with force=false (server
-- Inventory.cs:127-136), where the sender is not known and drag-and-drop give lets other players
-- write to the inventory. So only a call for the local player's own character is forced, never for a
-- bot or another character, never for handcuffs, and never in multiplayer: a client-only stow would
-- be refused by the server (its unforced replay keeps a stuck tool, server Inventory.cs:127-143),
-- while the client's ResetMode has already set its Mode to 0 with no event to correct it
-- (SwappableProsthetic.cs:413-443 sends events only on a server; a client never recomputes the mode,
-- :163), leaving the client's mode out of step.
function AH.force_free_hands(instance, ptable)
    if ptable["force"] == true or Game.IsMultiplayer then return end
    local controlled = Character.Controlled
    local owner = instance.Owner
    if controlled == nil or owner == nil or controlled.ID ~= owner.ID then return end
    local item = ptable["itemToEquip"]
    if item == nil or is_hand_locker(item) then return end
    local needs = blocks(item_slots(item))
    -- Never for the arm's own tool itself. Vanilla does not start a drag or double-click on an item
    -- stuck in a hand slot (client Inventory.cs:703-707), so this cannot happen today; and saw
    -- surgery's double-click (Lua/saw.lua) calls CharacterHealth.OnItemDropped, which moves nothing
    -- (client CharacterHealth.cs:1915-1982).
    local stowed = AH.stow(controlled, item, function(entry)
        return needs(entry) and entry.tool.ID ~= item.ID and not fits_in_tool(entry.tool, item)
    end)
    for _, entry in ipairs(stowed or {}) do
        entry.for_player = true
        AH.remember(entry)
    end
end

-- Before-patch on CharacterInventory.AttemptToFreeHandsFor(Item, bool). Returns nothing.
function AH.on_free_hands(instance, ptable)
    if AH.enabled ~= true or AH.busy then return end
    local ok, err = pcall(AH.force_free_hands, instance, ptable)
    if not ok then AH.fail(err) end
end

-- Patch C ------------------------------------------------------------------------------------------

-- True when a slot list has an Any entry (InvSlotType.Any is 1, CharacterInventory.cs:15; as a
-- number or as flag-name text, see AH.slot_has_hand).
local function allows_any(slots)
    for _, slot in ipairs(slots) do
        if slot == 1 or tostring(slot) == "Any" then return true end
    end
    return false
end

-- The local player's own character when Patch C may act on its inventory `instance` for `item`, and
-- the item's slots (item_slots); nil otherwise: in multiplayer (see AH.force_free_hands), for a bot or
-- another character, a locked inventory on either side, an item that is stuck in a hand, a restraint,
-- not interactable or one of the worn arms' own tools (the switch-back and the arm's own mode change
-- put those), or an item that may go in an Any slot that is free (the game uses that first,
-- CharacterInventory.cs:566-576; CanBePutInSlot keeps a crate out of it, :360-364).
local function own_put(instance, item)
    if Game.IsMultiplayer then return nil end
    local controlled = Character.Controlled
    local owner = instance.Owner
    if controlled == nil or owner == nil or controlled.ID ~= owner.ID then return nil end
    if item == nil or instance.Locked == true or item.IsStuckInHandSlot == true or is_hand_locker(item) then return nil end
    local parent = item.ParentInventory
    if parent ~= nil and parent.Locked == true then return nil end
    if item.IsInteractable(controlled, false) ~= true then return nil end
    for _, entry in ipairs(AH.worn_arms(controlled)) do
        if AH.is_arm_tool(entry.arm, item) then return nil end
    end
    local slots = item_slots(item)
    if allows_any(slots) and instance.IsAnySlotAvailable(item) == true then return nil end
    return controlled, slots
end

-- The worn arms (AH.worn_arms entries) whose tools hold the hands a put of `item` needs, or nil when
-- something else refused it. The hand sets of `slots` (hand_sets) are read in order, with `hand`
-- given only those that include it (a drop on that hand's slot). A set qualifies when each of its
-- hands is free or holds a tool of the arm worn on that side, one the item does not fit in
-- (fits_in_tool), and at least one holds such a tool; the first that qualifies is returned. nil when
-- none does, or when one set's hands are all free: the game would have used them, so the put failed
-- for another reason (for a one-handed item, the other hand was free).
local function arms_in_the_way(character, item, slots, hand)
    local inventory = character.Inventory
    local by_hand = {}
    for _, entry in ipairs(AH.worn_arms(character)) do by_hand[entry.side.hand] = entry end
    local found = nil
    for _, hands in ipairs(hand_sets(slots)) do
        if hand == nil or hands[hand] then
            local tools, usable = {}, true
            for _, side in ipairs(UAP.SIDES) do
                local held = hands[side.hand] and inventory.GetItemInLimbSlot(InvSlotType[side.hand]) or nil
                if held ~= nil then
                    local entry = by_hand[side.hand]
                    if entry == nil or entry.tool == nil or entry.tool.ID ~= held.ID or fits_in_tool(held, item) then
                        usable = false
                    else
                        tools[#tools + 1] = entry
                    end
                end
            end
            if usable and #tools == 0 then return nil end
            if usable and found == nil then found = tools end
        end
    end
    return found
end

-- Stows the tools in the way of a failed put of `item` (arms_in_the_way) and runs `retry(stowed)` once,
-- under AH.busy (the retry runs Patch C again). A retry that succeeds keeps each tool for the
-- switch-back; one that fails or raises puts them straight back. Returns the retry's result, or nil
-- when nothing was stowed.
local function stow_and_retry(character, item, slots, hand, retry)
    local tools = arms_in_the_way(character, item, slots, hand)
    if tools == nil then return nil end
    local wanted = {}
    for _, entry in ipairs(tools) do wanted[entry.arm_id] = true end
    local stowed = AH.stow(character, item, function(entry) return wanted[entry.arm_id] == true end)
    if stowed == nil or #stowed == 0 then return nil end
    for _, entry in ipairs(stowed) do entry.for_player = true end
    AH.busy = true
    local done, result = pcall(retry, stowed)
    AH.busy = false
    if done and result == true then
        for _, entry in ipairs(stowed) do AH.remember(entry) end
        return true
    end
    for _, entry in ipairs(stowed) do AH.switch_back(entry) end
    if not done then error(result, 0) end
    return false
end

-- A failed TryPutItemWithAutoEquipCheck(item, user, allowedSlots, createNetworkEvent): the quick-use
-- take from a container or from another character. The retry puts the item into the stowed tool's
-- hand with the index TryPutItem (no swap, no combine), which for a two-handed item fills both hands
-- (CharacterInventory.cs:717-738); `allowedSlots` reaches Lua as a table only when it is a list (a
-- Pickable's), else the item's own slots stand in (Item.AllowedSlots is their union, Item.cs:1113-1140).
function AH.retry_take(instance, ptable)
    local item = ptable["item"]
    -- A floor pickup (Pickable.OnPicked, Pickable.cs:174) comes from no inventory: Patch A's.
    if item == nil or item.ParentInventory == nil then return nil end
    local character, item_slot_list = own_put(instance, item)
    if character == nil then return nil end
    local read, slots = pcall(function() return ptable["allowedSlots"] end)
    slots = (read and type(slots) == "table") and UAP.to_array(slots) or item_slot_list
    local user = ptable["user"] or character
    local network = ptable["createNetworkEvent"] ~= false
    return stow_and_retry(character, item, slots, nil, function(stowed)
        local index = instance.FindLimbSlot(InvSlotType[stowed[1].side.hand])
        return instance.TryPutItem(item, index, false, false, user, network, false, true, false, false)
    end)
end

-- A failed TryPutItem(item, index, ...) into one of the hand slots: a drag dropped there, or the
-- quick-use equip's first loop (client CharacterInventory.cs:1006-1014). The retry repeats the call.
function AH.retry_put(instance, ptable)
    local item = ptable["item"]
    local character, slots = own_put(instance, item)
    if character == nil then return nil end
    local index = ptable["index"]
    local hand = nil
    for _, side in ipairs(UAP.SIDES) do
        if instance.FindLimbSlot(InvSlotType[side.hand]) == index then hand = side.hand end
    end
    if hand == nil then return nil end
    return stow_and_retry(character, item, slots, hand, function()
        return instance.TryPutItem(item, index, ptable["allowSwapping"] == true, ptable["allowCombine"] == true,
            ptable["user"] or character, ptable["createNetworkEvent"] ~= false, ptable["ignoreCondition"] == true,
            ptable["triggerOnInsertedEffects"] ~= false, ptable["ignoreStuckInHand"] == true,
            ptable["allowReplacingIntactLimb"] == true)
    end)
end

-- Runs a Patch C body after a failed put, and only then: these puts run very often (every drag, the
-- quick-use equip loop, bots). True when its retry succeeded.
local function after_put(body, instance, ptable)
    if ptable.OriginalReturnValue ~= false or AH.enabled ~= true or AH.busy then return false end
    local ok, result = pcall(body, instance, ptable)
    if not ok then
        AH.fail(result)
        return false
    end
    return result == true
end

-- After-patch on CharacterInventory.TryPutItemWithAutoEquipCheck, by name (the only method of that
-- name; its IEnumerable<InvSlotType> parameter cannot be named to LuaCs). It returns a value only when
-- its retry succeeded: any returned value, even nil, replaces the original result
-- (LuaPatcherService.cs:550-580).
function AH.on_take(instance, ptable)
    if after_put(AH.retry_take, instance, ptable) then return true end
end

-- After-patch on the index overload CharacterInventory.TryPutItem(Item, int, bool, bool, Character,
-- bool, bool, bool, bool, bool). Returns a value as AH.on_take does.
function AH.on_put(instance, ptable)
    if after_put(AH.retry_put, instance, ptable) then return true end
end

AH.PUT_PARAMS = {
    "Barotrauma.Item", "System.Int32", "System.Boolean", "System.Boolean", "Barotrauma.Character",
    "System.Boolean", "System.Boolean", "System.Boolean", "System.Boolean", "System.Boolean",
}

-- Install ------------------------------------------------------------------------------------------

-- Registers the patches and hooks. Patches B and C are registered everywhere (they act only in single player),
-- Patch A and the switch-back think only where the game is authoritative (not on a multiplayer
-- client: there Holdable.OnPicked returns before the pickup, Holdable.cs:1057-1072, and the server
-- moves the items).
function AH.install(is_mp_client)
    AH.reset()
    AH.enabled = true
    AH.busy = false
    AH.authoritative = not is_mp_client
    local ok, err = pcall(function()
        local hook_type = Hook.HookMethodType
        Hook.Patch("ProstheticsPlus.freeHands", "Barotrauma.CharacterInventory", "AttemptToFreeHandsFor",
            { "Barotrauma.Item", "System.Boolean" }, AH.on_free_hands, hook_type.Before)
        Hook.Patch("ProstheticsPlus.takeItem", "Barotrauma.CharacterInventory", "TryPutItemWithAutoEquipCheck",
            AH.on_take, hook_type.After)
        Hook.Patch("ProstheticsPlus.putItem", "Barotrauma.CharacterInventory", "TryPutItem", AH.PUT_PARAMS,
            AH.on_put, hook_type.After)
        if is_mp_client then return end
        Hook.Patch("ProstheticsPlus.picked", "Barotrauma.Items.Components.Pickable", "OnPicked",
            { "Barotrauma.Character", "System.Boolean", "System.Boolean" }, AH.on_picked, hook_type.After)
        -- Own hook names: Hook.Add replaces a hook of the same name, which would drop core's.
        Hook.Add("think", "ProstheticsPlus.autoHandThink", AH.update)
        Hook.Add("roundEnd", "ProstheticsPlus.autoHandRoundEnd", AH.reset)
    end)
    if not ok then AH.fail(err) end
    if AH.enabled then
        UAP.Log("auto hand on" .. (is_mp_client and " (multiplayer client: the server handles pickups)" or ""))
    else
        UAP.Log("auto hand off")
    end
end
