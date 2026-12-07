-- Prosthetic Arms Plus upgrade step (core): finds utility arms that were saved before the mod was
-- enabled (they hold only the three DLC tools) and adds the plasma cutter and crowbar to their two new
-- slots. Loaded by Lua/Autorun/init.lua with dofile; adds to the ProstheticArmsPlus table. Nothing
-- here calls the game while loading.
--
-- Why Lua is needed: a saved arm has SpawnWithIdOnce satisfied, so the game never spawns the two
-- new tools into it. A new arm gets all five from the XML and is left alone.
--
-- An arm's tools are the ones inside it plus the one its wearer holds in the arm's own hand: the
-- game keeps a tool in the hand across save and load (SwappableProsthetic.cs:205-219, the saved
-- Item.ProstheticSwappableIndex at Item.cs:358), so what an arm lacks is decided from both.

local UAP = ProstheticArmsPlus

UAP.ARM_IDS = { utilityarmprosthetic = true, utilityarmprosthetic_damaged = true }
UAP.ORIGINAL_TOOLS = { "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool" }
UAP.NEW_TOOLS = { "utilityarm_plasmacutter", "utilityarm_crowbar" } -- mode 4, mode 5
UAP.ALL_TOOLS = {
    "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool",
    "utilityarm_plasmacutter", "utilityarm_crowbar",
}
UAP.TOOL_SLOT = {} -- tool identifier -> its slot (1-based) = its mode
for slot, tool in ipairs(UAP.ALL_TOOLS) do UAP.TOOL_SLOT[tool] = slot end
UAP.TOOL_NAMES = { utilityarm_plasmacutter = "plasma cutter", utilityarm_crowbar = "crowbar" }
-- Each prosthetic arm slot and the hand it works (SwappableProsthetic.GetCorrespondingHandSlotTypes,
-- SwappableProsthetic.cs:524-530). Names index the InvSlotType table LuaCs provides.
UAP.SIDES = {
    { prosthetic = "LeftHandProsthetic", hand = "LeftHand" },
    { prosthetic = "RightHandProsthetic", hand = "RightHand" },
}
UAP.SLOT_COUNT = 5
UAP.PASS_INTERVAL = 1.0 -- seconds between passes over the candidate arms
UAP.STABLE_TIME = 1.0 -- an arm must look the same for this long before tools are added
UAP.SPAWN_TIMEOUT = 10.0 -- seconds to wait for queued tools to land in the arm
UAP.EPSILON = 0.001
UAP.OUT_LINE = "a tool is out of the arm; it gets the plasma cutter and crowbar once all its tools are "
    .. "back (switch to the bare hand or take the arm off)."

-- Helpers -----------------------------------------------------------------------------------------

-- The value of fn(), or nil when it raises.
local function try(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

-- A CLR list as a Lua array. LuaCs hands lists to Lua as 1-based table copies
-- (LuaUserDataService.cs:42-44); anything else gives an empty array.
function UAP.to_array(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do out[i] = list[i] end
    return out
end

function UAP.identifier_of(item)
    if item == nil then return nil end
    return try(function() return tostring(item.Prefab.Identifier) end)
end

function UAP.is_arm(item)
    local identifier = UAP.identifier_of(item)
    return identifier ~= nil and UAP.ARM_IDS[identifier] == true
end

-- True for one of the five tools a utility arm holds.
function UAP.is_tool(item)
    local identifier = UAP.identifier_of(item)
    return identifier ~= nil and UAP.TOOL_SLOT[identifier] ~= nil
end

-- Wraps a hook callback so an error is logged instead of breaking the hook.
function UAP.guarded(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then UAP.Log(name .. " failed: " .. tostring(err)) end
    end
end

-- State ---------------------------------------------------------------------------------------------

-- arms: candidate records by item ID. clock: seconds of think time seen while there were candidates.
function UAP.reset_state()
    UAP.state = {
        arms = {},
        clock = 0,
        timer = 0,
        round_over = false,
        refresh_failure_logged = false,
        order_failure_logged = false,
    }
end

function UAP.candidate_count()
    local count = 0
    for _ in pairs(UAP.state.arms) do count = count + 1 end
    return count
end

-- False between roundEnd and the next roundStart, and while Game.RoundStarted is false (LuaGame.cs).
function UAP.is_round_running()
    if UAP.state.round_over then return false end
    return try(function() return Game.RoundStarted end) ~= false
end

function UAP.add_candidate(item)
    if not UAP.is_arm(item) then return false end
    local id = try(function() return item.ID end)
    if id == nil or UAP.state.arms[id] ~= nil then return false end
    UAP.state.arms[id] = { item = item, id = id }
    return true
end

-- Forgets an arm. A tool this script stowed for the upgrade goes back to its hand first, so dropping
-- a record never leaves the wearer in the bare hand they did not choose.
function UAP.drop(rec)
    if UAP.state.arms[rec.id] == nil then return end
    UAP.state.arms[rec.id] = nil
    UAP.give_back(rec)
end

-- One scan of the item list: at round start, and at script load while a round runs.
function UAP.scan()
    for _, item in ipairs(UAP.to_array(try(function() return Item.ItemList end))) do
        UAP.add_candidate(item)
    end
end

local function arm_name(rec)
    return (UAP.identifier_of(rec.item) or "utility arm") .. " #" .. tostring(rec.id)
end

-- Logs `message` for an arm at most once.
local function note_once(rec, key, message)
    if rec[key] then return end
    rec[key] = true
    UAP.Log(arm_name(rec) .. ": " .. message)
end

local function tool_names(tools)
    local names = {}
    for i, tool in ipairs(tools) do names[i] = UAP.TOOL_NAMES[tool] or tool end
    return table.concat(names, " and ")
end

-- Reading an arm --------------------------------------------------------------------------------------

-- The arm's inventory, its capacity, the identifier in each of the first SLOT_COUNT slots (false for
-- an empty slot) and the item in each (false for an empty slot), or nil when the arm has no
-- inventory yet.
function UAP.read_slots(item)
    local inventory = try(function() return item.OwnInventory end)
    if inventory == nil then return nil end
    local capacity = try(function() return inventory.Capacity end)
    local slots, items = {}, {}
    for i = 0, UAP.SLOT_COUNT - 1 do
        local contained = try(function() return inventory.GetItemAt(i) end)
        items[i + 1] = contained or false
        slots[i + 1] = (contained ~= nil and UAP.identifier_of(contained)) or false
    end
    return inventory, capacity, slots, items
end

-- Who wears an arm and which of its tools the wearer holds: { inventory, character, side, tool,
-- other } (tool: the arm's tool in the arm's own hand; other: a utility-arm tool in the opposite
-- hand when no utility arm is worn on that side, so it can only be this arm's), or nil when nobody
-- wears the arm. With two utility arms worn each one counts only the tool in its own hand. A new tool
-- in the opposite hand happens when a bot equips it there: after the refresh the new tools' hands
-- are not restricted until the arm's slot changes (SwappableProsthetic.cs:64-80, 279-309), and on
-- load the arm's list holds only the tool in its own hand (SwappableProsthetic.cs:209-214).
function UAP.read_hand(item)
    local inventory = try(function() return item.ParentInventory end)
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        local worn = try(function() return inventory.IsInLimbSlot(item, InvSlotType[side.prosthetic]) end)
        if worn == true then
            local held = try(function() return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end)
            if not UAP.is_tool(held) then held = nil end
            local other = nil
            for _, other_side in ipairs(UAP.SIDES) do
                if other_side ~= side then
                    local other_arm = try(function() return inventory.GetItemInLimbSlot(InvSlotType[other_side.prosthetic]) end)
                    local in_hand = try(function() return inventory.GetItemInLimbSlot(InvSlotType[other_side.hand]) end)
                    if not UAP.is_arm(other_arm) and UAP.is_tool(in_hand) then other = in_hand end
                end
            end
            return {
                inventory = inventory,
                character = try(function() return inventory.Owner end),
                side = side,
                tool = held,
                other = other,
            }
        end
    end
    return nil
end

-- What an arm calls for, from the identifiers in its slots plus `held`, the identifier of the arm's
-- tool in the arm's own hand (nil when that hand holds none), and `other`, the identifier of its tool
-- in the opposite hand (see read_hand; nil when none):
--   "empty"        nothing anywhere yet (a new arm whose tools are still in the spawn queue);
--   "blocked"      the arm holds something that is not one of its tools, or a tool twice;
--   "out"          a DLC tool is neither in the arm nor in its hand;
--   "held"         nothing is missing and a tool is in a hand (an upgraded arm in use);
--   "full"         all five tools inside, in mode order;
--   "unordered"    all five tools inside, out of mode order;
--   "held_missing" a new tool is missing and a tool is in the hand (the second value lists what to add);
--   "missing"      a new tool is missing and the others are all inside (the second value lists what
--                  to add, plasma cutter before crowbar).
function UAP.plan(slots, held, other)
    local have, any = {}, false
    for i = 1, UAP.SLOT_COUNT do
        local tool = slots[i]
        if tool then
            if UAP.TOOL_SLOT[tool] == nil or have[tool] then return "blocked", tool end
            have[tool] = true
            any = true
        end
    end
    for _, tool in ipairs({ held or false, other or false }) do
        if tool then
            if have[tool] then return "blocked", tool end
            have[tool] = true
            any = true
        end
    end
    if not any then return "empty" end
    local missing = {}
    for _, tool in ipairs(UAP.NEW_TOOLS) do
        if not have[tool] then missing[#missing + 1] = tool end
    end
    if #missing == 0 then
        if held ~= nil or other ~= nil then return "held" end
        for i, tool in ipairs(UAP.ALL_TOOLS) do
            if slots[i] ~= tool then return "unordered" end
        end
        return "full"
    end
    for _, tool in ipairs(UAP.ORIGINAL_TOOLS) do
        if not have[tool] then return "out" end
    end
    if held ~= nil then return "held_missing", missing end
    return "missing", missing
end

local function signature(slots, held, other)
    local parts = {}
    for i = 1, UAP.SLOT_COUNT do parts[i] = slots[i] or "-" end
    parts[#parts + 1] = held or "-"
    parts[#parts + 1] = other or "-"
    return table.concat(parts, ",")
end

-- The tools in `tools` that are in none of the arm's slots (a queued tool lands in the first free
-- one, whichever that is).
local function not_arrived(tools, slots)
    local present = {}
    for i = 1, UAP.SLOT_COUNT do
        if slots[i] then present[slots[i]] = true end
    end
    local out = {}
    for _, tool in ipairs(tools) do
        if not present[tool] then out[#out + 1] = tool end
    end
    return out
end

-- Changing an arm ---------------------------------------------------------------------------------------

function UAP.find_prefab(identifier)
    local prefab = try(function() return ItemPrefab.GetItemPrefab(identifier) end)
    if prefab == nil then prefab = try(function() return ItemPrefab.Prefabs[identifier] end) end
    return prefab
end

-- Queues the missing tools into the arm. Every argument of
-- EntitySpawner.AddItemToSpawnQueue(ItemPrefab, Inventory, float? condition, int? quality,
-- Action<Item> onSpawned, bool spawnIfInventoryFull, bool ignoreLimbSlots, InvSlotType slot)
-- is passed (EntitySpawner.cs:319). spawnIfInventoryFull is false, as the game's own container
-- spawn uses (ItemContainer.cs:1278), so a full arm gets nothing rather than a tool on the floor.
-- A tool lands in the first free slot (EntitySpawner.cs:68-100), so the slots are put in mode order
-- after landing (UAP.put_in_order).
function UAP.queue_tools(rec, inventory, missing)
    local spawner = try(function() return Entity.Spawner end)
    if spawner == nil then
        note_once(rec, "spawner_logged", "the game's item spawner is not available; it is left as it is.")
        UAP.drop(rec)
        return
    end
    local prefabs = {}
    for i, tool in ipairs(missing) do
        prefabs[i] = UAP.find_prefab(tool)
        if prefabs[i] == nil then
            note_once(rec, "prefab_logged", "item " .. tool .. " not found; the arm is left as it is.")
            UAP.drop(rec)
            return
        end
    end
    for i, tool in ipairs(missing) do
        local ok, err = pcall(function()
            spawner.AddItemToSpawnQueue(prefabs[i], inventory, nil, nil, nil, false, false, InvSlotType.None)
        end)
        if not ok then
            note_once(rec, "queue_logged", "could not add " .. tool .. ": " .. tostring(err))
            UAP.drop(rec)
            return
        end
    end
    rec.added = missing
    rec.pending_since = UAP.state.clock
end

-- The arm's SwappableProsthetic component, with the internal type registered (LuaUserData.RegisterType,
-- which also makes its public members such as AttemptToFreeHands callable) and its private
-- linkedItems field made reachable (MakeFieldAccessible). The component is looked up by Name:
-- GetComponentString only searches Barotrauma.Items.Components, and SwappableProsthetic lives in the
-- Barotrauma namespace. Raises when something is missing. Lua/autohand.lua uses it too.
function UAP.swappable_of(item)
    if not UAP.linked_items_accessible then
        local descriptor = LuaUserData.RegisterType("Barotrauma.SwappableProsthetic")
        LuaUserData.MakeFieldAccessible(descriptor, "linkedItems")
        UAP.linked_items_accessible = true
    end
    for _, candidate in ipairs(UAP.to_array(item.Components)) do
        if tostring(candidate.Name) == "SwappableProsthetic" then return candidate end
    end
    error("the arm has no SwappableProsthetic component")
end

-- How many tools the arm's cached tool list holds, or nil when it cannot be read or is not built yet
-- (the arm then builds it from its container by itself).
function UAP.linked_count(item)
    return try(function()
        local list = UAP.swappable_of(item).linkedItems
        if type(list) ~= "table" then return nil end
        return #list
    end)
end

-- SwappableProsthetic builds its list of tools (linkedItems) once, at its first Update after the
-- arm has contents, and never again (SwappableProsthetic.cs:121,203). Clearing the private field
-- makes the next Update rebuild it from the five tools (and sync clients on a server). Returns true
-- when the field was set.
function UAP.refresh(item)
    local ok, err = pcall(function() UAP.swappable_of(item).linkedItems = nil end)
    if ok then return true end
    if not UAP.state.refresh_failure_logged then
        UAP.state.refresh_failure_logged = true
        UAP.Log("could not refresh an arm's tool list (" .. tostring(err)
            .. "); the new modes will appear after the next save and reload.")
    end
    return false
end

-- Puts the arm's tools in mode order (tool N in slot N), which is the order the arm rebuilds its tool
-- list in after the refresh and after a save and load. A mode switch between queueing and landing
-- can free an early slot first (the think hook runs after the frame's item updates and the spawner
-- flushes in the next frame: MapEntity.cs:731-753, GameMain.cs:999,1044). The arm's container
-- refuses swaps (allowswappingcontaineditems="false", Inventory.cs:789) and a full arm has no free
-- slot to move through, so each misplaced tool is taken off its slot with ForceRemoveFromSlot and
-- then put on its own with ForceToSlot (Inventory.cs:1129-1147; neither moves it out of the arm's
-- inventory), and CreateNetworkEvent syncs clients (Inventory.cs:1028). `items` is from read_slots.
-- Returns true when tools moved. Leaves the arm alone when it holds anything but its own tools.
function UAP.put_in_order(inventory, items)
    local moves, seen = {}, {}
    for i = 1, UAP.SLOT_COUNT do
        local item = items[i]
        if item then
            local tool = UAP.identifier_of(item)
            local want = tool and UAP.TOOL_SLOT[tool]
            if want == nil or seen[tool] then return false end
            seen[tool] = true
            if want ~= i then moves[#moves + 1] = { item = item, from = i, to = want } end
        end
    end
    if #moves == 0 then return false end
    local ok, err = pcall(function()
        for _, move in ipairs(moves) do inventory.ForceRemoveFromSlot(move.item, move.from - 1) end
        for _, move in ipairs(moves) do inventory.ForceToSlot(move.item, move.to - 1) end
        inventory.CreateNetworkEvent()
    end)
    if ok then return true end
    if not UAP.state.order_failure_logged then
        UAP.state.order_failure_logged = true
        UAP.Log("could not put an arm's tools in mode order (" .. tostring(err) .. ").")
    end
    return false
end

-- Puts the tools stowed for an upgrade (Lua/autohand.lua) back in their hands, if their arms are
-- still worn in mode 0 with free hands.
function UAP.give_back(rec)
    local entries = rec.restore
    rec.restore = nil
    if entries == nil or UAP.AutoHand == nil then return end
    for _, entry in ipairs(entries) do UAP.AutoHand.switch_back(entry) end
end

-- An old arm whose wearer holds one of its tools: stow that arm's tool (no other prosthetic's),
-- queue the new tools in the same pass, and keep what was stowed so the refresh can hand it back
-- (UAP.drop -> UAP.give_back). Tried once per arm; when the stow does not free this arm, it waits
-- for the bare hand as before.
local function upgrade_held(rec, worn)
    local stowed = nil
    if not rec.stow_tried and UAP.AutoHand ~= nil and worn.character ~= nil then
        rec.stow_tried = true
        stowed = UAP.AutoHand.stow(worn.character, rec.item, function(entry) return entry.arm_id == rec.id end)
    end
    local mine = false
    for _, entry in ipairs(stowed or {}) do
        if entry.arm_id == rec.id then mine = true end
    end
    rec.restore = stowed
    if not mine then
        UAP.give_back(rec)
        note_once(rec, "out_logged", UAP.OUT_LINE)
        return
    end
    local inventory, _, slots = UAP.read_slots(rec.item)
    local plan, missing = UAP.plan(slots or {}, nil)
    if inventory == nil or plan ~= "missing" then
        UAP.give_back(rec)
        note_once(rec, "out_logged", UAP.OUT_LINE)
        return
    end
    UAP.queue_tools(rec, inventory, missing)
end

-- An arm with all five tools, a short cached list and one of its tools in its own hand: stow that
-- tool, put the tools in mode order, refresh and hand the tool back (UAP.drop -> UAP.give_back), so
-- the wearer keeps the mode they chose. When the stow does not free the arm, it stays a candidate
-- and is refreshed quietly once its tools are all inside (the "full" / "unordered" branch).
local function refresh_held(rec, worn)
    local stowed = nil
    if not rec.stow_tried and UAP.AutoHand ~= nil and worn.character ~= nil then
        rec.stow_tried = true
        stowed = UAP.AutoHand.stow(worn.character, rec.item, function(entry) return entry.arm_id == rec.id end)
    end
    local mine = false
    for _, entry in ipairs(stowed or {}) do
        if entry.arm_id == rec.id then mine = true end
    end
    rec.restore = stowed
    if not mine then
        UAP.give_back(rec)
        return
    end
    local inventory, _, _, items = UAP.read_slots(rec.item)
    if inventory ~= nil then UAP.put_in_order(inventory, items) end
    UAP.refresh(rec.item)
    UAP.drop(rec)
end

local function finish(rec)
    local refreshed = UAP.refresh(rec.item)
    local outcome = refreshed and "the new modes are ready." or "the new modes appear after the next save and reload."
    UAP.Log(arm_name(rec) .. ": added " .. tool_names(rec.added) .. "; " .. outcome)
    UAP.drop(rec)
end

-- Waits for the queued tools, then (once every tool is inside the arm) puts them in order and
-- refreshes. A tool still missing at the timeout is named; an arm that got at least one tool is
-- still refreshed.
local function finish_added(rec, inventory, slots, items, held)
    if rec.pending_since ~= nil then
        local missing = not_arrived(rec.added, slots)
        if #missing > 0 then
            if UAP.state.clock - rec.pending_since < UAP.SPAWN_TIMEOUT then return end
            local arrived = {}
            for _, tool in ipairs(rec.added) do
                if not_arrived({ tool }, slots)[1] == nil then arrived[#arrived + 1] = tool end
            end
            if #arrived == 0 then
                note_once(rec, "timeout_logged", "the added " .. tool_names(missing)
                    .. " did not arrive; it is left as it is.")
                UAP.drop(rec)
                return
            end
            note_once(rec, "timeout_logged", "the " .. tool_names(arrived) .. " arrived but the "
                .. tool_names(missing) .. " did not; its tool list is refreshed without it.")
            rec.added = arrived
        end
        rec.pending_since = nil
    end
    if held ~= nil then return end -- refresh only while all its tools are inside the arm
    UAP.put_in_order(inventory, items)
    finish(rec)
end

-- One look at one candidate arm.
function UAP.process(rec)
    local state = UAP.state
    if try(function() return rec.item.Removed end) ~= false then
        UAP.drop(rec)
        return
    end
    local inventory, capacity, slots, items = UAP.read_slots(rec.item)
    if inventory == nil then return end
    if type(capacity) == "number" and capacity < UAP.SLOT_COUNT then
        note_once(rec, "capacity_logged", "has " .. capacity .. " tool slots, not " .. UAP.SLOT_COUNT
            .. "; another mod's version of the utility arm is active, so it is left as it is.")
        UAP.drop(rec)
        return
    end
    local worn = UAP.read_hand(rec.item)
    local held = worn ~= nil and worn.tool ~= nil and UAP.identifier_of(worn.tool) or nil
    local other = worn ~= nil and worn.other ~= nil and UAP.identifier_of(worn.other) or nil

    -- The wearer took the arm off or chose a mode while the upgrade ran: keep what they chose.
    if rec.restore ~= nil and (worn == nil or held ~= nil) then
        local kept = {}
        for _, entry in ipairs(rec.restore) do
            if entry.arm_id ~= rec.id then kept[#kept + 1] = entry end
        end
        rec.restore = kept
    end

    if rec.added ~= nil then
        finish_added(rec, inventory, slots, items, held)
        return
    end

    local plan, detail = UAP.plan(slots, held, other)
    if plan == "full" or plan == "unordered" then
        -- All five tools and no record of adding them: after a Lua reload between the tools landing
        -- and the next pass, the arm's cached tool list can still hold the old three. Refresh quietly.
        local moved = plan == "unordered" and UAP.put_in_order(inventory, items)
        local count = UAP.linked_count(rec.item)
        if moved or (count ~= nil and count < UAP.SLOT_COUNT) then UAP.refresh(rec.item) end
        UAP.drop(rec)
        return
    end
    if plan == "held" then
        -- All five tools are accounted for. When the cached list is still short (a Lua reload between
        -- the tools landing and the refresh) and the arm's own hand holds a tool, rebuild it as an
        -- upgrade with a tool out does (stow, put in order, refresh, hand back); otherwise done.
        local count = UAP.linked_count(rec.item)
        if held == nil or count == nil or count >= UAP.SLOT_COUNT then
            UAP.drop(rec)
            return
        end
    end
    if plan == "blocked" then
        note_once(rec, "blocked_logged", "an unexpected item (" .. tostring(detail)
            .. ") is in the arm; it is left as it is.")
        UAP.drop(rec)
        return
    end
    if plan == "missing" or plan == "held_missing" or plan == "held" then
        local seen = signature(slots, held, other)
        if rec.signature == seen and state.clock - rec.seen_at >= UAP.STABLE_TIME - UAP.EPSILON then
            rec.signature = nil
            local count = UAP.linked_count(rec.item)
            if count ~= nil and count >= UAP.SLOT_COUNT then
                -- Its tool list already holds five: the "missing" tool is somewhere this script does not
                -- look (a bot can hold a new tool in the other hand, because new tools' hand slots are
                -- restricted only when the arm's slot type changes, SwappableProsthetic.cs:64-80).
                -- Adding one would make a duplicate.
                UAP.drop(rec)
                return
            end
            if plan == "held" then
                refresh_held(rec, worn)
            elseif plan == "held_missing" then
                upgrade_held(rec, worn)
            else
                UAP.queue_tools(rec, inventory, detail)
            end
        elseif rec.signature ~= seen then
            rec.signature = seen
            rec.seen_at = state.clock
        end
        return
    end
    rec.signature = nil
    if plan == "out" then note_once(rec, "out_logged", UAP.OUT_LINE) end
end

-- Hooks ------------------------------------------------------------------------------------------------

-- think: one pass about once a second, and nothing at all while there are no candidates. LuaCs always
-- passes the frame's delta time (HarmonyEventPatchesService.cs:55).
function UAP.update(delta)
    local state = UAP.state
    if next(state.arms) == nil then return end
    state.clock = state.clock + delta
    state.timer = state.timer - delta
    if state.timer > 0 then return end
    state.timer = UAP.PASS_INTERVAL
    if not UAP.is_round_running() then return end
    local ids = {}
    for id in pairs(state.arms) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local rec = state.arms[id]
        if rec ~= nil then UAP.process(rec) end
    end
end

-- item.created fires in the Item constructor, before the arm's tools exist, so the arm is only
-- remembered here; the next passes look inside it.
function UAP.on_item_created(item)
    if UAP.state.round_over then return end
    UAP.add_candidate(item)
end

function UAP.on_round_start()
    UAP.reset_state()
    UAP.scan()
end

function UAP.on_round_end()
    UAP.reset_state()
    UAP.state.round_over = true
end
