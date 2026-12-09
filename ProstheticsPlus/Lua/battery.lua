-- Prosthetics Plus arm battery: one battery for every battery tool of an arm, and a use cost scaled by the arm's
-- quality. Loaded by Lua/Autorun/init.lua after Lua/quality.lua (it uses UAP.identifier_of, UAP.hand_item,
-- UAP.is_round_running, AutoHand.is_own_tool and Quality.arm_of); its state is ProstheticsPlus.Battery.
--
-- The arm's battery is the cell in the arm flashlight (Items/armlight.xml), a tool of every arm, found by its
-- identifier wherever it sits (the Diver's Arm's flare launcher comes after it). The arms'
-- other tools that take a cell (B.TOOLS: the Security Arm's stun baton and the Diver's Arm's sonar, each with the
-- vanilla one-slot ItemContainer of a mobilebattery) use that same cell by moving it:
--   * The reads (every process, public members only): B.of(arm) is the arm's battery wherever it is: the cell in
--     the arm's flashlight while the flashlight is inside the arm, else the cell in the arm's own battery tool
--     while that tool is out (in the hand the worn arm works, UAP.hand_item: no tool index, which a multiplayer
--     client never has, SwappableProsthetic.cs:121-125, 252). The beams (Lua/armlight.lua) and the coil-rifle mode
--     (Lua/quality.lua) read it, so they keep working while the cell is in the tool out.
--   * The moves (single player and a server process, while a round runs): every way a tool goes back into its arm
--     is a put into the arm's ItemContainer, and every way it comes out is a removal from it (SetMode for the mode
--     key, the tool wheel and Shift + mode key, SwappableProsthetic.cs:383-391; ResetMode for auto hand's stow, the
--     arm taken off or dropped and a restraint, :313-324, 413-459; auto hand's switch-back puts the tool in the hand
--     itself, Lua/autohand.lua). So the After-patches on ItemContainer.OnItemContained and OnItemRemoved see them
--     all:
--       - a battery tool out of its arm: the game puts it in the hand right after the removal (Inventory.PutItem,
--         Inventory.cs:673-700), so it is remembered, and at the next think, if it is in the hand the worn arm
--         works with an empty slot, the cell in the arm's flashlight inside the arm moves into it;
--       - a battery tool back into its arm (the mode left it): the cell in it moves to the arm's flashlight
--         (inside the arm, or in the arm's hand) when the flashlight's slot is free; otherwise it stays.
--     A move is the game's own put (ItemInventory.TryPutItem by index, no swap, no combine, with its network
--     event, so the game syncs it to clients): a put the game refuses moves nothing, and a cell is never
--     spawned, dropped or deleted. A tool that already holds a cell (a save made before this, or a cell the
--     player put in) keeps it and uses it: nothing goes into an occupied slot. Neither tool can break (no
--     damaged-by flag, ItemPrefab.cs:952-977; the sonar's damagedbymonsters is off, Items/diverarm.xml), and a tool
--     never leaves every inventory (it cannot be unheld), so a cell in a tool out stays in it. At round end the
--     tool stays in the hand across save and load (SwappableProsthetic.cs:205-219) and its cell stays in it.
--     Container puts while a map loads (ItemContainer.OnMapLoaded, before Game.RoundStarted) move nothing.
--   * The use cost (single player and a server process): a use that costs battery costs the arm's quality share
--     of the vanilla cost (B.QUALITY_COST by the arm's Item.Quality level: normal 100%, good 85%, excellent 70%,
--     masterwork 50%). The baton's hit drains through its vanilla StatusEffect in MeleeWeapon.HandleImpact
--     (MeleeWeapon.cs:431-560, -12.5 on its contained cell), the sonar's ping through Item.Use from its own update
--     (Sonar.cs:195-224, Item.cs:3730-3770, -1.0), so Before- and After-patches on those two methods read the
--     tool's cell before and after the call and give back (1 - share) of what the call took. Exact per use, and
--     neither the beams' drain (the arm light's think) nor a swapped cell is inside such a call. The coil-rifle
--     shot's cost is Lua's own (Lua/quality.lua), multiplied by B.share. A cell that did not lose charge in the
--     call, or that is at 0 after it, gets nothing back. The flashlight's own drain and the beams' are not scaled.
-- Without LuaCs each tool uses its own slot and the full cost. A multiplayer client registers nothing here: the
-- server moves the cells, sets their charge, and the game syncs both.
-- Every patch, hook and engine call is wrapped: a failure logs "arm battery off: <error>" once and turns the
-- feature off for the session (no moves, the full cost); a cell in a tool at that moment stays where it is.

local UAP = ProstheticsPlus
local B = UAP.Battery or {}
UAP.Battery = B

B.FLASHLIGHT = "armflashlight"
-- The arms' own tools that take a cell (Items/securityarm.xml, Items/diverarm.xml; tests/test_battery.py pins the
-- list against the item XML).
B.BATON = "securityarm_stunbaton"
B.SONAR = "diverarm_sonar"
B.TOOLS = { [B.BATON] = true, [B.SONAR] = true }
-- The share of a use's vanilla battery cost by the arm's quality level, 0 (normal) to 3 (masterwork).
B.QUALITY_COST = { 1.0, 0.85, 0.70, 0.50 }
B.CONTAINER = "Barotrauma.Items.Components.ItemContainer"
B.MELEE = "Barotrauma.Items.Components.MeleeWeapon"
B.USE_TYPES = { "System.Single", "Barotrauma.Character", "Barotrauma.Limb", "Barotrauma.Entity", "Barotrauma.Character" }

function B.reset()
    B.pending = {} -- tool ID -> { arm, tool }: a battery tool that left its arm, looked at the next think
    B.seen = {}    -- tool ID -> { cell, before }: a use in progress, between its Before- and After-patch
end

B.reset()

-- Turns the arm battery off for the session, logging the reason once. Nothing is moved.
function B.fail(err)
    if B.enabled == false then return end
    B.enabled = false
    UAP.Log("arm battery off: " .. tostring(err))
    B.reset()
end

-- Reading the world -----------------------------------------------------------------------------------

local function id_of(item)
    return UAP.identifier_of(item) or ""
end

-- The cell in a one-slot container (a flashlight, a battery tool), or nil.
function B.cell_in(item)
    if item == nil then return nil end
    local inventory = item.OwnInventory
    if inventory == nil then return nil end
    return inventory.GetItemAt(0)
end

-- The arm's own flashlight inside the arm, or nil.
local function stowed_flashlight(arm)
    local inventory = arm.OwnInventory
    if inventory == nil then return nil end
    for i = 0, (tonumber(inventory.Capacity) or 0) - 1 do
        local item = inventory.GetItemAt(i)
        if item ~= nil and id_of(item) == B.FLASHLIGHT and UAP.AutoHand.is_own_tool(arm, item) then return item end
    end
    return nil
end

-- The arm's own tool in the hand the worn arm works when its identifier is in `ids`, or nil.
local function held(arm, ids)
    local item = UAP.hand_item(arm)
    if item ~= nil and ids[id_of(item)] and UAP.AutoHand.is_own_tool(arm, item) then return item end
    return nil
end

-- The arm's own battery tool out of the arm, in the hand the worn arm works, or nil.
function B.tool_out(arm)
    return held(arm, B.TOOLS)
end

-- The arm's battery: the cell in the arm's flashlight while the flashlight is inside the arm, else the cell in the
-- arm's own battery tool out; nil otherwise (no flashlight, no cell, the flashlight in the hand).
function B.of(arm)
    if arm == nil then return nil end
    local cell = B.cell_in(stowed_flashlight(arm))
    if cell ~= nil then return cell end
    return B.cell_in(B.tool_out(arm))
end

-- The share of a use's vanilla cost the arm's quality level leaves: 1 for no arm and while this file is off.
function B.share(arm)
    if B.enabled ~= true or arm == nil then return 1.0 end
    local level = math.floor(tonumber(arm.Quality) or 0)
    level = math.max(0, math.min(#B.QUALITY_COST - 1, level))
    return B.QUALITY_COST[level + 1]
end

-- Moving ---------------------------------------------------------------------------------------------

-- Moves `cell` into the free slot of `container` with the game's put (the index overload of
-- ItemInventory.TryPutItem, Inventory.cs:606-670: no swap, no combine, its network event). True when it moved; a
-- refused put leaves the cell where it was.
local function move(cell, container)
    local inventory = container.OwnInventory
    if inventory == nil or inventory.GetItemAt(0) ~= nil then return false end
    return inventory.TryPutItem(cell, 0, false, false, nil, true, false, true, false, false) == true
end

-- A battery tool that left its arm: once it is in the hand the worn arm works with an empty slot, the cell in the
-- arm's flashlight inside the arm moves into it.
local function give(entry)
    local arm, tool = entry.arm, entry.tool
    if arm.Removed == true or tool.Removed == true then return end
    local out = B.tool_out(arm)
    if out == nil or out.ID ~= tool.ID or B.cell_in(tool) ~= nil then return end
    local cell = B.cell_in(stowed_flashlight(arm))
    if cell ~= nil then move(cell, tool) end
end

-- A battery tool back in its arm: its cell moves to the arm's flashlight (inside the arm, or in the arm's hand)
-- when the flashlight's slot is free.
local function take_back(arm, tool)
    local cell = B.cell_in(tool)
    if cell == nil then return end
    local flashlight = stowed_flashlight(arm) or held(arm, { [B.FLASHLIGHT] = true })
    if flashlight ~= nil then move(cell, flashlight) end
end

-- Patches and hooks ------------------------------------------------------------------------------------

local function guarded(fn, ...)
    if B.enabled ~= true then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then
        B.fail(result)
        return nil
    end
    return result
end

-- The arm a battery tool moved into or out of: `instance` is an arm's ItemContainer and `item` its own battery
-- tool, while a round runs. Else nil.
local function arm_move(instance, item)
    if item == nil or not B.TOOLS[id_of(item)] then return nil end
    local arm = instance.Item
    if arm == nil or not UAP.AutoHand.is_own_tool(arm, item) or not UAP.is_round_running() then return nil end
    return arm
end

-- After-patch on ItemContainer.OnItemContained(Item, bool): a battery tool back into its arm. Returns nothing.
function B.on_contained(instance, ptable)
    guarded(function()
        local item = ptable["containedItem"]
        local arm = arm_move(instance, item)
        if arm == nil then return end
        B.pending[item.ID] = nil
        take_back(arm, item)
    end)
end

-- After-patch on ItemContainer.OnItemRemoved(Item): a battery tool out of its arm, looked at the next think.
-- Returns nothing.
function B.on_removed(instance, ptable)
    guarded(function()
        local item = ptable["containedItem"]
        local arm = arm_move(instance, item)
        if arm ~= nil then B.pending[item.ID] = { arm = arm, tool = item } end
    end)
end

-- think: the battery tools that left their arms since the last frame; nothing while there are none.
function B.update()
    if B.enabled ~= true or next(B.pending) == nil then return end
    local pending = B.pending
    B.pending = {}
    guarded(function()
        for _, entry in pairs(pending) do give(entry) end
    end)
end

-- Before a use of a battery tool: its cell and that cell's charge.
local function watch(tool)
    local cell = B.cell_in(tool)
    if cell == nil then
        B.seen[tool.ID] = nil
        return
    end
    B.seen[tool.ID] = { cell = cell, before = tonumber(cell.Condition) or 0 }
end

-- After it: the same cell, charged and drained by the call, gets back (1 - share) of what the call took. A cell
-- at 0 after the call, or not drained by it, gets nothing.
local function refund(tool)
    local seen = B.seen[tool.ID]
    if seen == nil then return end
    B.seen[tool.ID] = nil
    local cell = B.cell_in(tool)
    if cell == nil or cell.ID ~= seen.cell.ID then return end
    local after = tonumber(cell.Condition) or 0
    if seen.before <= 0 or after <= 0 or after >= seen.before then return end
    local share = B.share(UAP.Quality.arm_of(tool))
    if share >= 1 then return end
    cell.Condition = after + (seen.before - after) * (1 - share)
end

-- Before- and After-patches on MeleeWeapon.HandleImpact(Fixture), by name (private, the only method of that
-- name): the baton's hit. Return nothing.
function B.before_hit(instance)
    if B.enabled ~= true then return end
    guarded(function()
        local tool = instance.Item
        if id_of(tool) == B.BATON then watch(tool) end
    end)
end

function B.after_hit(instance)
    if B.enabled ~= true or next(B.seen) == nil then return end
    guarded(function() refund(instance.Item) end)
end

-- Before- and After-patches on Item.Use(float, Character, Limb, Entity, Character): the sonar's ping. Every use of
-- every item comes here, so each returns on its first reads for any other item. Return nothing.
function B.before_use(instance)
    if B.enabled ~= true then return end
    guarded(function()
        if id_of(instance) == B.SONAR then watch(instance) end
    end)
end

function B.after_use(instance)
    if B.enabled ~= true or next(B.seen) == nil then return end
    guarded(function() refund(instance) end)
end

-- Round start and end: nothing is remembered across rounds.
function B.on_round_change()
    B.reset()
end

-- Install --------------------------------------------------------------------------------------------

-- Registers the patches and hooks where `authoritative` (single player, a server process); a multiplayer client
-- registers nothing (B.of still reads there). A failure turns the feature off.
function B.install(authoritative)
    B.reset()
    B.enabled = true
    B.authoritative = authoritative == true
    if not B.authoritative then return end
    local ok, err = pcall(function()
        if UAP.Quality == nil or type(UAP.Quality.arm_of) ~= "function" then
            error("the arm quality's arm_of (Lua/quality.lua) is missing")
        end
        local after, before = Hook.HookMethodType.After, Hook.HookMethodType.Before
        Hook.Patch("ProstheticsPlus.batteryContained", B.CONTAINER, "OnItemContained",
            { "Barotrauma.Item", "System.Boolean" }, B.on_contained, after)
        Hook.Patch("ProstheticsPlus.batteryRemoved", B.CONTAINER, "OnItemRemoved", { "Barotrauma.Item" },
            B.on_removed, after)
        Hook.Patch("ProstheticsPlus.batteryHitBefore", B.MELEE, "HandleImpact", B.before_hit, before)
        Hook.Patch("ProstheticsPlus.batteryHitAfter", B.MELEE, "HandleImpact", B.after_hit, after)
        Hook.Patch("ProstheticsPlus.batteryUseBefore", "Barotrauma.Item", "Use", B.USE_TYPES, B.before_use, before)
        Hook.Patch("ProstheticsPlus.batteryUseAfter", "Barotrauma.Item", "Use", B.USE_TYPES, B.after_use, after)
        Hook.Add("think", "ProstheticsPlus.batteryThink", B.update)
        Hook.Add("roundStart", "ProstheticsPlus.batteryRoundStart", B.on_round_change)
        Hook.Add("roundEnd", "ProstheticsPlus.batteryRoundEnd", B.on_round_change)
    end)
    if not ok then
        B.fail(err)
        return
    end
    UAP.Log("arm battery on")
end
