-- Prosthetics Plus upgrade step (core): finds arms of the package (UAP.ARMS) saved with fewer tools than
-- the mod gives them now and adds the missing ones to their own slots. Per arm, in mode order, `base` are
-- the tools the arm has had from its first version (never added: one missing is out of sight, and the arm
-- waits) and `added` the tools later versions gave it, which this step adds:
--   utility arms (both)  base screwdriver, wrench, welding tool   added plasma cutter, crowbar, flashlight
--   Medic Arm            base bone saw, syringe gun, pouch        added flashlight
--   Advanced Medic Arm   base bone saw, advanced syringe gun, pouch  added flashlight
--   Diver's Arm          base harpoon gun, knife, sonar           added flashlight, flare launcher
--   Security Arm         base stun baton                          added flashlight
--   the DLC's Flamer, HMG, Kinetic Hammer, Arm Blade and Propulsion arms (Items/descendantarms.xml)
--                        base the DLC arm's one tool               added flashlight
-- An arm saved before the mod was enabled holds only the three DLC tools and gets the plasma cutter,
-- the crowbar and the arm flashlight; a Diver's Arm saved before the flare launcher gets it as mode 5.
-- Each tool goes to its own slot (tool N in slot N), so the modes an old arm already has keep their
-- numbers. Loaded by Lua/Autorun/init.lua with dofile; adds to the ProstheticsPlus table. Nothing here
-- calls the game while loading.
--
-- Why Lua is needed: a saved arm has SpawnWithIdOnce satisfied, so the game never spawns the new
-- tools into it. A new arm gets all its tools from the XML and is left alone. A Security Arm's mounted
-- weapon (Lua/mount.lua) sits in the slot after its tools and is never counted as a tool here.
--
-- An arm's tools are the ones inside it plus the one its wearer holds in the arm's own hand: the
-- game keeps a tool in the hand across save and load (SwappableProsthetic.cs:205-219, the saved
-- Item.ProstheticSwappableIndex at Item.cs:358), so what an arm lacks is decided from both.

local UAP = ProstheticsPlus

UAP.ORIGINAL_TOOLS = { "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool" }
UAP.NEW_TOOLS = { "utilityarm_plasmacutter", "utilityarm_crowbar", "armflashlight" } -- modes 4, 5, 6
UAP.ALL_TOOLS = {
    "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool",
    "utilityarm_plasmacutter", "utilityarm_crowbar", "armflashlight",
}
-- Each arm the step serves: its base and added tools (see the top of this file). base followed by added is
-- the arm's ItemContainer spawnwithid (Items/*.xml; tests/test_tool_lists.py pins it).
local FLASHLIGHT = "armflashlight"
local MEDIC_BASE = { "medicarm_bonesaw", "medicarm_syringegun", "medicarm_pouch" }
local ADVANCED_BASE = { "medicarm_bonesaw", "medicarm_advancedsyringegun", "medicarm_pouch" }
UAP.ARMS = {
    utilityarmprosthetic = { base = UAP.ORIGINAL_TOOLS, added = UAP.NEW_TOOLS },
    utilityarmprosthetic_damaged = { base = UAP.ORIGINAL_TOOLS, added = UAP.NEW_TOOLS },
    medicarmprosthetic = { base = MEDIC_BASE, added = { FLASHLIGHT } },
    medicarmprosthetic_advanced = { base = ADVANCED_BASE, added = { FLASHLIGHT } },
    diverarmprosthetic = {
        base = { "diverarm_harpoongun", "diverarm_knife", "diverarm_sonar" },
        added = { FLASHLIGHT, "diverarm_flarelauncher" },
    },
    securityarmprosthetic = { base = { "securityarm_stunbaton" }, added = { FLASHLIGHT } },
    flamerarmprosthetic = { base = { "flamerarm_flamer" }, added = { FLASHLIGHT } },
    prosthetichmgarm = { base = { "prosthetichmgarm_hmg" }, added = { FLASHLIGHT } },
    kinetichammerprosthetic = { base = { "kinetichammer" }, added = { FLASHLIGHT } },
    armbladeprosthetic = { base = { "armblade_blade" }, added = { FLASHLIGHT } },
    prosthetic_propulsionarm = { base = { "prosthetic_propulsionarm_propulsionitem" }, added = { FLASHLIGHT } },
}
-- Built from each entry: tools (base then added, mode order), slot (tool identifier -> its slot, 1-based,
-- = its mode) and count (the number of tools).
UAP.ARM_IDS = {}
for identifier, kind in pairs(UAP.ARMS) do
    UAP.ARM_IDS[identifier] = true
    kind.identifier = identifier
    kind.tools, kind.slot = {}, {}
    for _, list in ipairs({ kind.base, kind.added }) do
        for _, tool in ipairs(list) do
            kind.tools[#kind.tools + 1] = tool
            kind.slot[tool] = #kind.tools
        end
    end
    kind.count = #kind.tools
end
UAP.TOOL_NAMES = {
    utilityarm_plasmacutter = "plasma cutter", utilityarm_crowbar = "crowbar", armflashlight = "flashlight",
    diverarm_flarelauncher = "flare launcher",
}
-- Each prosthetic arm slot and the hand it works (SwappableProsthetic.GetCorrespondingHandSlotTypes,
-- SwappableProsthetic.cs:524-530). Names index the InvSlotType table LuaCs provides.
UAP.SIDES = {
    { prosthetic = "LeftHandProsthetic", hand = "LeftHand" },
    { prosthetic = "RightHandProsthetic", hand = "RightHand" },
}
UAP.PASS_INTERVAL = 1.0 -- seconds between passes over the candidate arms
UAP.STABLE_TIME = 1.0 -- an arm must look the same for this long before tools are added
UAP.SPAWN_TIMEOUT = 10.0 -- seconds to wait for queued tools to land in the arm
UAP.EPSILON = 0.001
UAP.OUT_LINE = "a tool is out of the arm; it gets its new tools once all its tools are "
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

-- The child elements of a ContentXElement `element` named `name`, as an array. GetChildElements returns a LINQ
-- Where, neither an IList nor an IDictionary, so MoonSharp hands it over as its EnumerableWrapper: a userdata
-- that a generic `for` calls (__call) and that answers only Current, MoveNext and Reset, not GetEnumerator
-- (MoonSharp.Interpreter.dll: ClrToScriptConversions.ObjectToDynValue, EnumerableWrapper.Index and MetaIndex).
-- Tried in turn, each on a fresh call (a failed try may have used up the enumerator): a table; anything a
-- generic `for` can iterate (a function, a callable userdata); a value answering MoveNext and Current; a value
-- with GetEnumerator. Raises when none works.
function UAP.child_elements(element, name)
    local list = element.GetChildElements(name)
    if type(list) == "table" then return UAP.to_array(list) end
    local out = {}
    local iterated = pcall(function()
        for child in list do out[#out + 1] = child end
    end)
    if iterated then return out end
    list, out = element.GetChildElements(name), {}
    local stepped = pcall(function()
        while list.MoveNext() do out[#out + 1] = list.Current end
    end)
    if stepped then return out end
    local enumerator = element.GetChildElements(name).GetEnumerator()
    out = {}
    while enumerator.MoveNext() do out[#out + 1] = enumerator.Current end
    return out
end

function UAP.identifier_of(item)
    if item == nil then return nil end
    return try(function() return tostring(item.Prefab.Identifier) end)
end

-- The arm's entry in UAP.ARMS, or nil for any other item.
function UAP.kind_of(item)
    local identifier = UAP.identifier_of(item)
    if identifier == nil then return nil end
    return UAP.ARMS[identifier]
end

function UAP.is_arm(item)
    return UAP.kind_of(item) ~= nil
end

-- True when `item` is one of the tools of the arm kind `kind`.
local function is_tool_of(kind, item)
    local identifier = UAP.identifier_of(item)
    return kind ~= nil and identifier ~= nil and kind.slot[identifier] ~= nil
end

-- Shared by the weapon mount's and the arm quality's sale and deconstructor refusals (Lua/mount.lua,
-- Lua/quality.lua): public reads only, and each raises on an engine error (the callers decide).

-- True when the item has a component of that name (components come from the prefab).
function UAP.has_component(item, name)
    for _, component in ipairs(UAP.to_array(item.Components)) do
        if tostring(component.Name) == name then return true end
    end
    return false
end

-- Item identifier -> whether that item has a Deconstructor component, read once per identifier.
local deconstructor_ids = {}

-- True when `owner` (an Item) is a deconstructor. Reads one identifier (or takes `id`, the caller's read of
-- it), and that kind's components once.
function UAP.is_deconstructor(owner, id)
    id = id or tostring(owner.Prefab.Identifier)
    local deconstructor = deconstructor_ids[id]
    if deconstructor == nil then
        deconstructor = UAP.has_component(owner, "Deconstructor")
        deconstructor_ids[id] = deconstructor
    end
    return deconstructor
end

-- The item in the hand a worn prosthetic arm works, or nil (an arm in a crate has no IsInLimbSlot: it
-- raises, and gives nil here).
function UAP.hand_item(arm)
    local inventory = arm.ParentInventory
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        local read, worn = pcall(function() return inventory.IsInLimbSlot(arm, InvSlotType[side.prosthetic]) end)
        if not read then return nil end
        if worn == true then return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end
    end
    return nil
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
    UAP.state.arms[id] = { item = item, id = id, kind = UAP.kind_of(item) }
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
    return (UAP.identifier_of(rec.item) or "arm") .. " #" .. tostring(rec.id)
end

-- Logs `message` for an arm at most once.
local function note_once(rec, key, message)
    if rec[key] then return end
    rec[key] = true
    UAP.Log(arm_name(rec) .. ": " .. message)
end

-- "a", "a and b", "a, b and c".
local function tool_names(tools)
    local names = {}
    for i, tool in ipairs(tools) do names[i] = UAP.TOOL_NAMES[tool] or tool end
    if #names <= 2 then return table.concat(names, " and ") end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

-- True when `item` in a hand belongs to the prosthetic `arm` worn on that hand's side: one of the
-- tools auto hand lists for it (Lua/autohand.lua, AutoHand.ARM_TOOLS). The arm flashlight is a tool
-- of every arm of the package, so a medic arm's or the Diver's Arm's flashlight in its own hand is
-- that arm's, never the arm's on the other side.
local function owned_by(arm, item)
    if arm == nil or UAP.AutoHand == nil then return false end
    return try(function() return UAP.AutoHand.is_own_tool(arm, item) end) == true
end

-- Reading an arm --------------------------------------------------------------------------------------

-- The arm's inventory, its capacity, the identifier in each of its first `count` slots (its kind's tool
-- count by default: a Security Arm's mount slot comes after them; false for an empty slot) and the item
-- in each (false for an empty slot), or nil when the arm has no inventory yet.
function UAP.read_slots(item, count)
    local inventory = try(function() return item.OwnInventory end)
    if inventory == nil then return nil end
    local capacity = try(function() return inventory.Capacity end)
    if count == nil then
        local kind = UAP.kind_of(item)
        count = kind and kind.count or #UAP.ALL_TOOLS
    end
    local slots, items = {}, {}
    for i = 0, count - 1 do
        local contained = try(function() return inventory.GetItemAt(i) end)
        items[i + 1] = contained or false
        slots[i + 1] = (contained ~= nil and UAP.identifier_of(contained)) or false
    end
    return inventory, capacity, slots, items
end

-- True when `arm` holds a tool with `item`'s identifier inside its own container.
local function holds_inside(arm, item)
    local identifier = UAP.identifier_of(item)
    local _, _, slots = UAP.read_slots(arm)
    for _, tool in ipairs(slots or {}) do
        if tool == identifier then return true end
    end
    return false
end

-- Who wears an arm and which of its tools the wearer holds: { inventory, character, side, tool,
-- other, astray, mounted } (tool: the arm's tool in the arm's own hand; other: a tool of this arm's
-- kind in the opposite hand when the arm worn on that side, if any, is not one whose kind has that
-- tool and does not own it, so it can only be this arm's; astray: a tool of this arm's kind in the
-- opposite hand that the package arm worn there owns by identifier but already holds inside, so it
-- is not that arm's and may be this arm's: it is not counted, and the arm waits, see UAP.process;
-- mounted: the arm's own hand holds a weapon mounted on it, Lua/mount.lua), or nil when nobody
-- wears the arm. With two arms of one kind worn each one counts only the tool in its own hand. A
-- utility crowbar in the hand under a medic arm is still the utility arm's. A new tool
-- in the opposite hand happens when a bot equips it there: after the refresh the new tools' hands
-- are not restricted until the arm's slot changes (SwappableProsthetic.cs:64-80, 279-309), and on
-- load the arm's list holds only the tool in its own hand (SwappableProsthetic.cs:209-214).
function UAP.read_hand(item, kind)
    kind = kind or UAP.kind_of(item)
    local inventory = try(function() return item.ParentInventory end)
    if inventory == nil then return nil end
    for _, side in ipairs(UAP.SIDES) do
        local worn = try(function() return inventory.IsInLimbSlot(item, InvSlotType[side.prosthetic]) end)
        if worn == true then
            local held = try(function() return inventory.GetItemInLimbSlot(InvSlotType[side.hand]) end)
            local mounted = false
            if held ~= nil and not is_tool_of(kind, held) and UAP.Mount ~= nil and UAP.Mount.is_mounted ~= nil then
                mounted = try(function() return UAP.Mount.is_mounted(item, held) end) == true
            end
            if not is_tool_of(kind, held) then held = nil end
            local other, astray = nil, nil
            for _, other_side in ipairs(UAP.SIDES) do
                if other_side ~= side then
                    local other_arm = try(function() return inventory.GetItemInLimbSlot(InvSlotType[other_side.prosthetic]) end)
                    local in_hand = try(function() return inventory.GetItemInLimbSlot(InvSlotType[other_side.hand]) end)
                    local mine = is_tool_of(kind, in_hand)
                    if mine and not is_tool_of(UAP.kind_of(other_arm), in_hand) and not owned_by(other_arm, in_hand) then
                        other = in_hand
                    elseif mine and owned_by(other_arm, in_hand) and holds_inside(other_arm, in_hand) then
                        astray = in_hand
                    end
                end
            end
            return {
                inventory = inventory,
                character = try(function() return inventory.Owner end),
                side = side,
                tool = held,
                other = other,
                astray = astray,
                mounted = mounted,
            }
        end
    end
    return nil
end

-- What an arm of kind `kind` (UAP.ARMS; the utility arm's by default) calls for, from the identifiers
-- in its slots plus `held`, the identifier of the arm's tool in the arm's own hand (nil when that hand
-- holds none), and `other`, the identifier of its tool in the opposite hand (see read_hand; nil when
-- none):
--   "empty"        nothing anywhere yet (a new arm whose tools are still in the spawn queue);
--   "blocked"      the arm holds something that is not one of its tools, or a tool twice;
--   "out"          a base tool is neither in the arm nor in its hand;
--   "held"         nothing is missing and a tool is in a hand (an upgraded arm in use);
--   "full"         all its tools inside, in mode order;
--   "unordered"    the added tools inside and no tool in a hand, but not all tools in mode order
--                  (also when a base tool is lost);
--   "held_missing" an added tool is missing and a tool is in the arm's own hand (the second value
--                  lists what to add);
--   "missing"      an added tool is missing, none is in the arm's own hand and the base tools are all
--                  accounted for (inside, or one in the opposite hand); the second value lists what to
--                  add, in mode order (a utility arm's: plasma cutter, crowbar, flashlight).
function UAP.plan(slots, held, other, kind)
    kind = kind or UAP.ARMS.utilityarmprosthetic
    local have, any = {}, false
    for i = 1, kind.count do
        local tool = slots[i]
        if tool then
            if kind.slot[tool] == nil or have[tool] then return "blocked", tool end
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
    for _, tool in ipairs(kind.added) do
        if not have[tool] then missing[#missing + 1] = tool end
    end
    if #missing == 0 then
        if held ~= nil or other ~= nil then return "held" end
        for i, tool in ipairs(kind.tools) do
            if slots[i] ~= tool then return "unordered" end
        end
        return "full"
    end
    for _, tool in ipairs(kind.base) do
        if not have[tool] then return "out" end
    end
    if held ~= nil then return "held_missing", missing end
    return "missing", missing
end

local function signature(slots, held, other, count)
    local parts = {}
    for i = 1, count do parts[i] = slots[i] or "-" end
    parts[#parts + 1] = held or "-"
    parts[#parts + 1] = other or "-"
    return table.concat(parts, ",")
end

-- The tools in `tools` that are in none of the arm's slots (a queued tool lands in the first free
-- one, whichever that is).
local function not_arrived(tools, slots, count)
    local present = {}
    for i = 1, count do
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

-- True when the arm may own a tool this script cannot see, so adding a "missing" tool could make a
-- duplicate: its cached tool list (linkedItems) holds all its kind's tools (`kind`, UAP.ARMS: count),
-- or more live tools (not removed) than the arm's slots and the hands show (`slots`, `held`, `other` as
-- for UAP.plan). A list entry that is not one of the kind's tools by identifier (a Security Arm's
-- mounted weapon) is not counted; an entry whose identifier cannot be read is. The
-- list is built from the tools the arm had (SwappableProsthetic.cs:121, 203-252), so each live entry
-- is a tool that exists; one not seen is somewhere this script does not look (a bot can hold a new
-- tool in a hand that belongs to another prosthetic: new tools' hand slots are restricted only when
-- the arm's slot type changes, SwappableProsthetic.cs:64-80). A tool that left every inventory removes
-- itself (its OnNotContained Remove), and its removed entry does not count, so a lost tool is given
-- back (except from a full list, which always blocks). A list shorter than what is seen
-- (an old list before the refresh) never blocks. Holds for any list size: a five-tool arm (list 5,
-- five seen) gets the flashlight, a three-tool arm (list 3, three seen) its three tools, and a four- or
-- five-tool arm whose tool a bot holds out of sight gets nothing. A list rebuilt without the unseen
-- tool (after a load it holds only what the arm and its own hand had, SwappableProsthetic.cs:209-214)
-- looks like a missing tool; when that tool is in the opposite hand under a package arm that already
-- holds its own copy inside (read_hand's `astray`), UAP.process waits as it does for this test. Not
-- covered: a rebuilt list whose unseen tool is in that hand under a package arm whose own copy is out
-- or lost (it then counts as that arm's), or anywhere else this script does not look.
function UAP.may_own_unseen(item, slots, held, other, kind)
    kind = kind or UAP.ARMS.utilityarmprosthetic
    local linked = try(function()
        local found = UAP.swappable_of(item).linkedItems
        if type(found) ~= "table" then return nil end
        return found
    end)
    if linked == nil then return false end
    local list = {}
    for i = 1, #linked do
        local identifier = UAP.identifier_of(linked[i])
        if identifier == nil or kind.slot[identifier] ~= nil then list[#list + 1] = linked[i] end
    end
    if #list >= kind.count then return true end
    local live = 0
    for i = 1, #list do
        local entry = list[i]
        if try(function() return entry.Removed end) ~= true then live = live + 1 end
    end
    local seen = (held and 1 or 0) + (other and 1 or 0)
    for i = 1, kind.count do
        if slots[i] then seen = seen + 1 end
    end
    return live > seen
end

-- SwappableProsthetic builds its list of tools (linkedItems) once, at its first Update after the
-- arm has contents, and never again (SwappableProsthetic.cs:121,203). Clearing the private field
-- makes the next Update rebuild it from the arm's tools (and sync clients on a server). Returns true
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
-- Returns true when tools moved. Leaves the arm alone when it holds anything but its own tools (of
-- `kind`, UAP.ARMS; the utility arm's by default).
function UAP.put_in_order(inventory, items, kind)
    kind = kind or UAP.ARMS.utilityarmprosthetic
    local moves, seen = {}, {}
    for i = 1, kind.count do
        local item = items[i]
        if item then
            local tool = UAP.identifier_of(item)
            local want = tool and kind.slot[tool]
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
    -- Re-plan with the stowed tool inside, and with the arm's tool in the opposite hand (a bot's)
    -- still counted, as the first plan counted it: without it that tool would be queued again.
    local other = worn.other ~= nil and UAP.identifier_of(worn.other) or nil
    local inventory, _, slots = UAP.read_slots(rec.item)
    local plan, missing = UAP.plan(slots or {}, nil, other, rec.kind)
    if inventory == nil or plan ~= "missing" then
        UAP.give_back(rec)
        note_once(rec, "out_logged", UAP.OUT_LINE)
        return
    end
    UAP.queue_tools(rec, inventory, missing)
end

-- An arm with all its tools, a short cached list and one of its tools in its own hand: stow that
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
    if inventory ~= nil then UAP.put_in_order(inventory, items, rec.kind) end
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
    local count = rec.kind.count
    if rec.pending_since ~= nil then
        local missing = not_arrived(rec.added, slots, count)
        if #missing > 0 then
            if UAP.state.clock - rec.pending_since < UAP.SPAWN_TIMEOUT then return end
            local arrived = {}
            for _, tool in ipairs(rec.added) do
                if not_arrived({ tool }, slots, count)[1] == nil then arrived[#arrived + 1] = tool end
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
    if held ~= nil then return end -- refresh only once the arm's own hand is bare (not the other hand)
    UAP.put_in_order(inventory, items, rec.kind)
    finish(rec)
end

-- One look at one candidate arm.
function UAP.process(rec)
    local state = UAP.state
    if try(function() return rec.item.Removed end) ~= false then
        UAP.drop(rec)
        return
    end
    local kind = rec.kind
    if kind == nil then
        UAP.drop(rec)
        return
    end
    local inventory, capacity, slots, items = UAP.read_slots(rec.item, kind.count)
    if inventory == nil then return end
    if type(capacity) == "number" and capacity < kind.count then
        note_once(rec, "capacity_logged", "has " .. capacity .. " tool slots, not " .. kind.count
            .. "; another mod's version of the arm is active, so it is left as it is.")
        UAP.drop(rec)
        return
    end
    local worn = UAP.read_hand(rec.item, kind)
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

    local plan, detail = UAP.plan(slots, held, other, kind)
    if plan == "full" or plan == "unordered" then
        -- All its tools and no record of adding them: after a Lua reload between the tools landing
        -- and the next pass, the arm's cached tool list can still hold the old ones only. Refresh
        -- quietly.
        local moved = plan == "unordered" and UAP.put_in_order(inventory, items, kind)
        local count = UAP.linked_count(rec.item)
        if moved or (count ~= nil and count < kind.count) then UAP.refresh(rec.item) end
        UAP.drop(rec)
        return
    end
    if plan == "held" then
        -- All its tools are accounted for. When the cached list is still short (a Lua reload between
        -- the tools landing and the refresh) and the arm's own hand holds a tool, rebuild it as an
        -- upgrade with a tool out does (stow, put in order, refresh, hand back); otherwise done.
        local count = UAP.linked_count(rec.item)
        if held == nil or count == nil or count >= kind.count then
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
    -- A Security Arm's mounted weapon in its hand: the arm waits until it is back (as for a tool out).
    if worn ~= nil and worn.mounted and (plan == "missing" or plan == "held_missing" or plan == "held") then
        rec.signature = nil
        note_once(rec, "out_logged", UAP.OUT_LINE)
        return
    end
    if plan == "missing" or plan == "held_missing" or plan == "held" then
        local seen = signature(slots, held, other, kind.count)
        if rec.signature == seen and state.clock - rec.seen_at >= UAP.STABLE_TIME - UAP.EPSILON then
            rec.signature = nil
            -- A tool of this arm may be out of sight: queue nothing and wait for the next round, which
            -- never makes a duplicate and never refreshes a mode away (read_hand's `astray`).
            if (worn ~= nil and worn.astray ~= nil) or UAP.may_own_unseen(rec.item, slots, held, other, kind) then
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
