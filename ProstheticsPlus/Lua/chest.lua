-- Prosthetics Plus harness cap: the Integrated Safety Harness (chestimplant_safetyharness, Items/chest.xml) worn
-- together with a vanilla Safety Harness (safetyharness) gives 95% water-flow resistance from the two, not the
-- game's 100%. Loaded by Lua/Autorun/init.lua after Lua/core.lua (it uses UAP.identifier_of, UAP.to_array and
-- UAP.Log); its state is ProstheticsPlus.Chest. Not tested in game.
--
-- The game sums each worn Wearable's StatValues (Character.OnWearablesChanged, Character.cs:6597-6635: every slot
-- but Any and the hands) into the character's FlowResistance and clamps the total to 0-1 (Ragdoll.cs:1815), so the
-- implant's 0.60 and the harness's 0.9 make 1.5, clamped to 1. This file keeps the pair at C.STACK_CAP:
--   * A wearer is a character with the implant in its HealthInterface slot and a safetyharness in its OuterClothes
--     slot (the one slot of each in Human.xml; the harness's slots are "Any,OuterClothes", so one in the inventory
--     but not worn does not count). The two items' FlowResistance values are read from their prefabs' XML once
--     per identifier (the Wearable's StatValue elements, summed as Wearable.cs:514-529 sums them).
--   * While a character is a wearer, it carries C.STACK_CAP minus the two values (-0.55) as a talent-style stat
--     (Character.ChangeStat, Character.cs:6638-6648, the per-character sum GetStatValue reads, Character.cs:6569);
--     when it stops being one, that amount is given back, so the implant alone reads 0.60 again. Nothing else is
--     touched: the items keep their XML values, other sources of FlowResistance (talents, afflictions, other
--     items) still add, and a character without the implant is never changed. Nothing is saved: ChangeStat's
--     values are not CharacterInfo's saved stats and live only as long as the Character.
--   * Why not the implant's own Wearable.WearableStatValues (Wearable.cs:388): it is a Dictionary`2 of a type
--     LuaCs does not register (DefaultLuaRegistrar.cs:74-84 registers the game's assemblies' types only), and an
--     unregistered collection reaches Lua as a converted table (LuaUserDataService.cs:41-45; CreateEnumTable's
--     Dictionary`2 is how StatTypes reaches Lua as a table, LibShared.lua:32), so a write never reaches the
--     game. Registering the type would change that conversion for every mod (the same comment).
--   * When: an After-patch on Character.OnWearablesChanged (the game's recount after an equip or a drop,
--     Wearable.cs:603, 701, 760; Pickable.Drop takes the item out of the inventory first, Pickable.cs:333) marks
--     the character, and the next think looks at each marked character; round start (a loaded save's characters
--     already wear theirs) and a Lua reload mid-round mark every character. A think with nothing marked does
--     nothing. An After-patch on Character.ResetTalents (a talent respec clears those stats, Character.cs:6284)
--     forgets the amount it cleared and marks the character.
--   * Every process that runs Lua (single player, a multiplayer client, a server) does this for itself: it is
--     derived from the inventories each already has, and nothing is sent.
-- Round end, a Lua stop (cl_reloadlua, reloadlua) and turning off give every amount back. Without LuaCs the pair
-- gives the game's 100%. Every patch, hook and engine call is wrapped: a failure logs "chest cap off: <error>" once,
-- gives the amounts back and turns the feature off for the session.

local UAP = ProstheticsPlus
local C = UAP.Chest or {}
UAP.Chest = C

C.IMPLANT = "chestimplant_safetyharness"
C.HARNESS = "safetyharness"
-- The pair's FlowResistance from the two items together (the owner's choice).
C.STACK_CAP = 0.95
C.STAT = "FlowResistance"
C.CHARACTER = "Barotrauma.Character"
-- Below this, an amount is no change (float sums of the XML values).
C.EPSILON = 1e-6

function C.reset()
    C.applied = {} -- character ID -> { character, amount }: what ChangeStat added and is to give back
    C.dirty = {}   -- character ID -> character: looked at the next think
end

C.reset()
C.flows = {} -- identifier -> FlowResistance in its prefab's Wearable (XML, read once)

-- Gives every applied amount back (each on its own: one failure does not keep the others).
local function give_back_all()
    for _, entry in pairs(C.applied) do
        pcall(function()
            if entry.character.Removed ~= true then entry.character.ChangeStat(C.stat_type, -entry.amount) end
        end)
    end
    C.applied = {}
end

-- Turns the harness cap off for the session, logging the reason once; every amount is given back.
function C.fail(err)
    if C.enabled == false then return end
    C.enabled = false
    UAP.Log("chest cap off: " .. tostring(err))
    give_back_all()
    C.reset()
end

-- Reading the world -----------------------------------------------------------------------------------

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

-- The FlowResistance of `item`'s prefab Wearable: its StatValue elements of that stat type, summed; 0 without
-- one. Read once per identifier.
function C.flow_of(item)
    local id = UAP.identifier_of(item) or ""
    local flow = C.flows[id]
    if flow ~= nil then return flow end
    flow = 0
    local wearable = item.Prefab.ConfigElement.GetChildElement("Wearable")
    if wearable ~= nil then
        for _, stat in ipairs(child_elements(wearable, "StatValue")) do
            if string.lower(tostring(stat.GetAttributeString("stattype", ""))) == string.lower(C.STAT) then
                flow = flow + stat.GetAttributeFloat("value", 0)
            end
        end
    end
    C.flows[id] = flow
    return flow
end

-- The item in `character`'s limb slot `slot` (an InvSlotType name) when its identifier is `id`, or nil.
local function worn(character, slot, id)
    local inventory = character.Inventory
    if inventory == nil then return nil end
    local item = inventory.GetItemInLimbSlot(InvSlotType[slot])
    if item ~= nil and UAP.identifier_of(item) == id then return item end
    return nil
end

-- The amount `character` should carry: C.STACK_CAP less the two items' values while it wears both (never
-- above 0), else 0.
function C.wanted(character)
    if character.Removed == true then return 0 end
    local implant = worn(character, "HealthInterface", C.IMPLANT)
    if implant == nil then return 0 end
    local harness = worn(character, "OuterClothes", C.HARNESS)
    if harness == nil then return 0 end
    return math.min(0, C.STACK_CAP - (C.flow_of(implant) + C.flow_of(harness)))
end

-- Sets `character`'s carried amount to what it should be, by the difference.
local function settle(character)
    local id = character.ID
    local entry = C.applied[id]
    -- The game frees a removed character's ID at once and hands the lowest free one to the next spawn
    -- (Entity.cs:169-181, 337-341), and a body that despawns with its items worn gets no recount, so an entry
    -- can outlive its character: one whose character is gone belongs to nobody and is dropped unread.
    if entry ~= nil and entry.character.Removed == true and character.Removed ~= true then
        C.applied[id] = nil
        entry = nil
    end
    local have = entry and entry.amount or 0
    local want = C.wanted(character)
    if math.abs(want - have) < C.EPSILON then return end
    if character.Removed == true then
        C.applied[id] = nil
        return
    end
    character.ChangeStat(C.stat_type, want - have)
    if math.abs(want) < C.EPSILON then
        C.applied[id] = nil
    else
        C.applied[id] = { character = character, amount = want }
    end
end

local function is_running()
    if C.round_over then return false end
    local ok, started = pcall(function() return Game.RoundStarted end)
    return ok and started ~= false
end

local function guarded(fn, ...)
    if C.enabled ~= true then return end
    local ok, err = pcall(fn, ...)
    if not ok then C.fail(err) end
end

-- Patches and hooks ------------------------------------------------------------------------------------

-- After-patch on Character.OnWearablesChanged(): the character is looked at the next think. Returns nothing.
function C.on_wearables(instance)
    if C.enabled ~= true or instance == nil then return end
    guarded(function() C.dirty[instance.ID] = instance end)
end

-- After-patch on Character.ResetTalents(int): the game cleared the character's stats, this file's amount with
-- them, so it is forgotten and the character looked at again. Returns nothing.
function C.on_reset_talents(instance)
    if C.enabled ~= true or instance == nil then return end
    guarded(function()
        C.applied[instance.ID] = nil
        C.dirty[instance.ID] = instance
    end)
end

-- Every character, looked at the next think.
function C.mark_all()
    for _, character in ipairs(UAP.to_array(Character.CharacterList or {})) do C.dirty[character.ID] = character end
end

-- think: the marked characters, while a round runs; nothing while none is marked.
function C.update()
    if C.enabled ~= true or next(C.dirty) == nil or not is_running() then return end
    local dirty = C.dirty
    C.dirty = {}
    guarded(function()
        for _, character in pairs(dirty) do settle(character) end
    end)
end

-- Round start: every character, a loaded save's included.
function C.on_round_start()
    C.round_over = false
    guarded(C.mark_all)
end

-- Round end and a Lua stop: every amount given back, nothing remembered.
function C.on_round_end()
    C.round_over = true
    if C.enabled ~= true then return end
    give_back_all()
    C.reset()
end

-- Install --------------------------------------------------------------------------------------------

-- Registers the patches and hooks on every process; a failure turns the feature off.
function C.install()
    C.reset()
    C.enabled = true
    C.round_over = false
    local ok, err = pcall(function()
        C.stat_type = LuaUserData.CreateEnumTable("Barotrauma.StatTypes")[C.STAT]
        if C.stat_type == nil then error("StatTypes." .. C.STAT .. " is missing") end
        local after = Hook.HookMethodType.After
        Hook.Patch("ProstheticsPlus.chestWearables", C.CHARACTER, "OnWearablesChanged", C.on_wearables, after)
        Hook.Patch("ProstheticsPlus.chestResetTalents", C.CHARACTER, "ResetTalents", { "System.Int32" },
            C.on_reset_talents, after)
        Hook.Add("think", "ProstheticsPlus.chestThink", C.update)
        Hook.Add("roundStart", "ProstheticsPlus.chestRoundStart", C.on_round_start)
        Hook.Add("roundEnd", "ProstheticsPlus.chestRoundEnd", C.on_round_end)
        Hook.Add("stop", "ProstheticsPlus.chestStop", C.on_round_end)
        if is_running() then C.mark_all() end
    end)
    if not ok then
        C.fail(err)
        return
    end
    UAP.Log("chest cap on")
end
