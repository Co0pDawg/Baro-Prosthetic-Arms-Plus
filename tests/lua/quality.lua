-- Unit tests for arm quality (Lua/quality.lua): one suite of tests/run_tests.lua, run on a plain Lua
-- interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua, Lua/autohand.lua and Lua/quality.lua (init.lua's wiring is
-- tests/lua/bundle.lua's) against stub game globals, with the shapes LuaCs/MoonSharp give them:
--   * An item has ID, Prefab (Identifier, and ConfigElement for the guns: GetChildElement("RangedWeapon")
--     with GetAttributeFloat / GetAttributeBool over the installed game's values), Removed, Quality,
--     ParentInventory, Container, ProstheticSwappableIndex, Components and OwnInventory. Quality reads 0 and
--     ignores writes on an item without a Quality component (Item.cs:1074-1087). Every Quality write the
--     scripts make is logged (world.ops).
--   * The harpoon gun tool has two slots (spears, gun slot) and its ItemContainer's AllSubContainableItems:
--     the gun slot's RelatedItem, which lists and excludes harpoongun and harpooncoilrifle (Items/diverarm.xml).
--     The game's CanBePutInSlot for the gun slot is RelatedItem.MatchesItem (the exclusion first,
--     RelatedItem.cs:172-194), then the patches.
--   * Its RangedWeapon: WeaponDamageModifier and MaxChargeTime have private setters, so a write raises until
--     LuaUserData.MakePropertyAccessible names them; MakePropertyAccessible raises on the name in
--     world.missing, and a write to the name in world.write_fails raises, as on a member that cannot be set.
--   * The game's moves: put(owner, item, slot) asks CanBePutInSlot (then every After-patch), takes the item
--     out of where it was (its old container's OnItemRemoved After-patches fire, the slot already empty,
--     ItemInventory.cs:169-173) and fires OnItemContained's After-patches. A patch on a bool method is run as
--     LuaCs runs it (LuaPatcherService.cs:550-580): no returned value keeps the result.
--   * A character's inventory has IsInLimbSlot and GetItemInLimbSlot by InvSlotType number; a crate's has
--     neither (reading one raises).
--   * The console command (LuaGame.cs): Game.AddCommand(name, help, fn, getValidArgs) records it,
--     Game.RemoveCommand(name) drops it, Game.AssignOnClientRequestExecute(name, fn) records the client-request
--     handler (it exists only where SERVER is true), Game.Server.SendConsoleMessage(text, client) records the
--     reply (world.console_fails makes it raise). Character.CharacterList is world.characters; reading
--     Character.Controlled raises where world.no_controlled is set (a dedicated server has none).

local mod_dir = assert((...), "run through tests/run_tests.lua")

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

local SLOT = { None = 0, RightHand = 2, LeftHand = 4, RightHandProsthetic = 1024, LeftHandProsthetic = 2048 }
local SLOT_NAME = {}
for name, value in pairs(SLOT) do SLOT_NAME[value] = name end

-- The installed game's RangedWeapon values (weapons.xml harpoongun :161, harpooncoilrifle :1846-1890); the
-- arm's gun is a variant of harpoongun and keeps its RangedWeapon. tests/test_quality.py pins these.
local GUN_XML = { reload = 1.75, launchimpulse = 20.0, spread = 1, unskilledspread = 10 }
local COIL_XML = {
    launchimpulse = 30.0, maxchargetime = 0.25, reload = 1.5, weapondamagemodifier = 1.25, spread = 0.2,
    unskilledspread = 5, holdtrigger = true,
}
-- What the gun's RangedWeapon holds with nothing stored: the XML values, the C# defaults for the rest.
local GUN_DEFAULTS = {
    LaunchImpulse = 20.0, MaxChargeTime = 0.0, Reload = 1.75, WeaponDamageModifier = 1.0, Spread = 1,
    UnskilledSpread = 10, HoldTrigger = false,
}
local COIL_VALUES = {
    LaunchImpulse = 30.0, MaxChargeTime = 0.25, Reload = 1.5, WeaponDamageModifier = 1.25, Spread = 0.2,
    UnskilledSpread = 5, HoldTrigger = true,
}
local PRIVATE = { WeaponDamageModifier = true, MaxChargeTime = true }
local STAT_NAMES = {
    "LaunchImpulse", "MaxChargeTime", "Reload", "WeaponDamageModifier", "Spread", "UnskilledSpread", "HoldTrigger",
}

local world
local next_id
local raws = {}

local function copy(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function log(op) world.ops[#world.ops + 1] = op end

-- The coil-rifle's RangedWeapon StatusEffects (weapons.xml): the shot's explosion on itself, then the battery
-- cost on its contained battery ("12 usages with normal battery").
local COIL_EFFECTS = {
    { type = "OnUse", target = "This" },
    { type = "OnUse", target = "Contained", Condition = -8.3 },
}
local COIL_COST = -8.3

local function effect_element(attributes)
    return {
        GetAttributeString = function(key, default)
            local value = attributes[key]
            if value == nil then return default end
            return value
        end,
        GetAttributeFloat = function(key, default)
            local value = attributes[key]
            if value == nil then return default end
            return value
        end,
    }
end

-- A real userdata (type() says so) with the metatable `mt`: a closed file handle given its own metatable.
local function userdata_with(mt)
    local handle = assert(io.open(mod_dir .. "/Lua/core.lua", "r"))
    handle:close()
    debug.setmetatable(handle, mt)
    return handle
end

-- How MoonSharp hands over an IEnumerable that is no IList (ContentXElement.GetChildElements' LINQ Where):
-- its EnumerableWrapper, one enumerator a generic `for` steps through (__call) and that answers only Current,
-- MoveNext and Reset (MoonSharp.Interpreter.dll: EnumerableWrapper.Index, MetaIndex). Reading any other member
-- (GetEnumerator) raises.
local function enumerable_wrapper(list)
    local i = 0
    return userdata_with({
        __call = function()
            i = i + 1
            return list[i]
        end,
        __index = function(_, key)
            if key == "MoveNext" then
                return function()
                    i = i + 1
                    return list[i] ~= nil
                end
            end
            if key == "Current" then return list[i] end
            error("cannot access field " .. tostring(key) .. " of userdata<MoonSharp.Interpreter.Interop.EnumerableWrapper>")
        end,
    })
end

local function config_element(attributes, effects, shape)
    local element = {
        GetChildElements = function(name)
            if world.children_fail then error("cannot read the child elements") end
            local out = {}
            if name == "StatusEffect" then
                for i, effect in ipairs(effects or {}) do out[i] = effect_element(effect) end
            end
            if shape == "wrapper" then return enumerable_wrapper(out) end
            return out
        end,
        GetAttributeFloat = function(key, default)
            local value = attributes[key]
            if value == nil then return default end
            return value
        end,
        GetAttributeBool = function(key, default)
            local value = attributes[key]
            if value == nil then return default end
            return value
        end,
    }
    return { GetChildElement = function(name) if name == "RangedWeapon" then return element end end }
end

local function new_item(id, label, opts)
    opts = opts or {}
    next_id = next_id + 1
    local raw = {
        ID = next_id, Removed = false, ProstheticSwappableIndex = -1, label = label or id, components = {},
        quality = opts.quality or 0, has_quality = opts.has_quality ~= false,
        Prefab = { Identifier = id, ConfigElement = opts.xml and config_element(opts.xml, opts.effects, opts.shape)
            or nil },
    }
    local item = setmetatable({}, {
        __index = function(_, key)
            if key == "Components" then return copy(raw.components) end
            if key == "Quality" then return raw.has_quality and raw.quality or 0 end
            return raw[key]
        end,
        __newindex = function(_, key, value)
            if key == "Quality" then
                log("quality " .. raw.label .. "=" .. tostring(value))
                if raw.has_quality then raw.quality = value end
                return
            end
            raw[key] = value
        end,
    })
    raws[item] = raw
    world.items[#world.items + 1] = item
    return item
end

local function raw(item) return raws[item] end

-- An item inventory: a member it lacks, such as GetItemInLimbSlot, raises when read.
local function new_item_inventory(capacity, owner, fields)
    local inventory = fields or {}
    inventory.Capacity, inventory.Owner, inventory.slots = capacity, owner, {}
    inventory.GetItemAt = function(index) return inventory.slots[index + 1] end
    return setmetatable(inventory, { __index = function(_, key)
        error("cannot access field " .. tostring(key) .. " of userdata<Barotrauma.ItemInventory>")
    end })
end

local function give_inventory(item, capacity, container)
    container = container or {}
    container.Name, container.Item = "ItemContainer", item
    raw(item).OwnInventory = new_item_inventory(capacity, item, { Container = container })
    raw(item).components[#raw(item).components + 1] = container
    return container
end

local function place(owner, item, slot)
    local inventory = raw(owner).OwnInventory
    inventory.slots[slot] = item
    raw(item).ParentInventory = inventory
    raw(item).Container = owner
end

local function new_related(identifiers, excluded)
    return { JoinedIdentifiers = identifiers, JoinedExcludedIdentifiers = excluded or "" }
end

-- The gun's RangedWeapon: a private setter raises until made reachable.
local function new_ranged_weapon(item, values)
    local fields = {}
    for name, value in pairs(values) do fields[name] = value end
    raw(item).weapon = fields
    raw(item).components[#raw(item).components + 1] = setmetatable({}, {
        __index = function(_, key)
            if key == "Name" then return "RangedWeapon" end
            if key == "Item" then return item end
            if world.read_fails == key then error("cannot read " .. key) end
            return fields[key]
        end,
        __newindex = function(_, key, value)
            if world.write_fails == key then error("cannot set " .. key) end
            if PRIVATE[key] and not world.accessible[key] then
                error("cannot access private setter of " .. key .. " of userdata<RangedWeapon>")
            end
            log("set " .. raw(item).label .. "." .. key .. "=" .. tostring(value))
            fields[key] = value
        end,
    })
end

local function new_harpoon(id, label, quality, shape)
    local coil = id == "harpooncoilrifle"
    local gun = new_item(id, label, { quality = quality, xml = coil and COIL_XML or GUN_XML,
        effects = coil and COIL_EFFECTS or nil, shape = shape })
    give_inventory(gun, 2, { AllSubContainableItems = { new_related("flashlight") } })
    return gun
end

local function new_spear(label)
    return new_item("spear", label, { has_quality = false })
end

-- The Diver's Arm gun tool: spears (slot 0) and gun slot (slot 1).
local function new_gun(label)
    local gun = new_item("diverarm_harpoongun", label, { xml = GUN_XML })
    local container = give_inventory(gun, 2, {
        AllSubContainableItems = {
            new_related("harpoongun,harpooncoilrifle", "harpoongun,harpooncoilrifle"),
        },
    })
    raw(gun).gun_related = container.AllSubContainableItems[1]
    new_ranged_weapon(gun, GUN_DEFAULTS)
    return gun
end

local ARM_TOOLS = {
    diverarmprosthetic = { "diverarm_harpoongun", "diverarm_knife", "diverarm_sonar", "armflashlight" },
    securityarmprosthetic = { "securityarm_stunbaton", "armflashlight" },
    medicarmprosthetic = { "medicarm_bonesaw", "medicarm_syringegun", "medicarm_pouch", "armflashlight" },
    utilityarmprosthetic = {
        "utilityarm_screwdriver", "utilityarm_wrench", "utilityarm_weldingtool", "utilityarm_plasmacutter",
        "utilityarm_crowbar", "armflashlight",
    },
}
-- Tools whose prefab keeps no Quality component (Items/*.xml: none of their vanilla counterparts has stats).
local NO_QUALITY = {
    armflashlight = true, diverarm_sonar = true, medicarm_bonesaw = true, medicarm_syringegun = true,
    medicarm_pouch = true, utilityarm_screwdriver = true, utilityarm_wrench = true,
}

-- An arm of `id` with its own tools in its slots, plus `extra` free slots (the Security Arm's mount slot).
local function new_arm(id, label, quality, extra)
    label = label or id
    local arm = new_item(id, label, { quality = quality })
    local tools = ARM_TOOLS[id]
    give_inventory(arm, #tools + (extra or 0), { DrawInventory = false })
    local r = raw(arm)
    r.tools = {}
    for i, tool_id in ipairs(tools) do
        local tool
        if tool_id == "diverarm_harpoongun" then
            tool = new_gun(label .. ".gun")
        elseif tool_id == "armflashlight" then
            -- the arm's one battery, full (Items/armlight.xml: the flashlight's one slot)
            tool = new_item(tool_id, label .. "." .. tool_id, { has_quality = false })
            give_inventory(tool, 1)
            local battery = new_item("batterycell", label .. ".battery", { has_quality = false })
            raw(battery).Condition = 100
            place(tool, battery, 1)
            r.battery = battery
        else
            tool = new_item(tool_id, label .. "." .. tool_id, { has_quality = not NO_QUALITY[tool_id] })
        end
        place(arm, tool, i)
        r.tools[tool_id] = tool
    end
    return arm
end

local function tool(arm, id) return raw(arm).tools[id] end
local function battery(arm) return raw(arm).battery end

local function new_character()
    next_id = next_id + 1
    local limbs = {}
    local inventory = { limbs = limbs }
    inventory.IsInLimbSlot = function(item, slot) return item ~= nil and limbs[SLOT_NAME[slot]] == item end
    inventory.GetItemInLimbSlot = function(slot) return limbs[SLOT_NAME[slot]] end
    return { ID = next_id, Inventory = inventory }
end

local function new_crate(label)
    local crate = new_item("metalcrate", label or "crate", { has_quality = false })
    give_inventory(crate, 10, { DrawInventory = true })
    return crate
end

local function new_deconstructor()
    local deconstructor = new_item("deconstructor", "deconstructor", { has_quality = false })
    raw(deconstructor).components[#raw(deconstructor).components + 1] = { Name = "Deconstructor" }
    give_inventory(deconstructor, 5, { DrawInventory = true })
    return deconstructor
end

-- The game's moves ------------------------------------------------------------------------------------

local function patches(method, kind)
    local out = {}
    for _, entry in ipairs(world.patch_list) do
        if entry.key == method and entry.kind == kind then out[#out + 1] = entry.fn end
    end
    return out
end

-- A bool method's After-patches as LuaCs runs them: a returned value replaces the result.
local function bool_patch(method, instance, ptable)
    local result = ptable.OriginalReturnValue
    for _, fn in ipairs(patches(method, "After")) do
        ptable.OriginalReturnValue = result
        local results = table.pack(fn(instance, ptable))
        if results.n > 0 then
            check(method .. " patch never returns an explicit nil", results[1] ~= nil)
            result = results[1]
        end
    end
    return result
end

local function fire_patches(method, instance, ptable)
    for _, fn in ipairs(patches(method, "After")) do fn(instance, ptable) end
end

local function detach(item)
    local inventory = raw(item).ParentInventory
    if inventory == nil then return end
    raw(item).ParentInventory = nil
    raw(item).Container = nil
    local limbs = rawget(inventory, "limbs")
    if limbs ~= nil then
        for name, held in pairs(limbs) do
            if held == item then limbs[name] = nil end
        end
        return
    end
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == item then inventory.slots[i] = nil end
    end
    fire_patches("Barotrauma.Items.Components.ItemContainer.OnItemRemoved", inventory.Container,
        { containedItem = item })
end

local function matches(related, item)
    local id = tostring(raw(item).Prefab.Identifier)
    for excluded in related.JoinedExcludedIdentifiers:gmatch("[^,]+") do
        if excluded == id then return false end
    end
    for listed in related.JoinedIdentifiers:gmatch("[^,]+") do
        if listed == id then return true end
    end
    return false
end

-- The game's own answer for a put into `owner`'s slot (1-based): an empty slot, and for the gun tool's gun
-- slot the slot's RelatedItem.
local function game_can_put(owner, item, slot)
    local inventory = raw(owner).OwnInventory
    if slot < 1 or slot > inventory.Capacity then return false end
    if inventory.slots[slot] ~= nil then return false end
    if raw(owner).Prefab.Identifier == "diverarm_harpoongun" and slot == 2 then
        return matches(raw(owner).gun_related, item)
    end
    return true
end

local function can_put(owner, item, slot)
    return bool_patch("Barotrauma.ItemInventory.CanBePutInSlot", raw(owner).OwnInventory,
        { item = item, i = slot - 1, ignoreCondition = false, allowReplacingIntactLimb = false,
          OriginalReturnValue = game_can_put(owner, item, slot) })
end

-- ItemInventory.TryPutItem into `owner`'s slot (1-based).
local function put(owner, item, slot)
    if not can_put(owner, item, slot) then return false end
    detach(item)
    place(owner, item, slot)
    fire_patches("Barotrauma.Items.Components.ItemContainer.OnItemContained", raw(owner).OwnInventory.Container,
        { containedItem = item, triggerOnInsertedEffects = true })
    return true
end

-- The first free slot of a crate or deconstructor.
local function put_in(target, item)
    local inventory = raw(target).OwnInventory
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == nil then return put(target, item, i) end
    end
    return false
end

local function to_hand(character, hand, item)
    detach(item)
    character.Inventory.limbs[hand] = item
    raw(item).ParentInventory = character.Inventory
end

local function wear(character, arm, side)
    detach(arm)
    character.Inventory.limbs[side .. "HandProsthetic"] = arm
    raw(arm).ParentInventory = character.Inventory
end

-- An arm's tool out into its hand as a mode (SwappableProsthetic.SetMode): marked with its index.
local function draw(character, arm, id, side)
    local t = tool(arm, id)
    local inventory = raw(arm).OwnInventory
    for i = 1, inventory.Capacity do
        if inventory.slots[i] == t then raw(t).ProstheticSwappableIndex = i - 1 end
    end
    to_hand(character, (side or "Left") .. "Hand", t)
    return t
end

-- The same on a multiplayer client, which never sets the tool index (only SwappableProsthetic's
-- InitializeLinkedItems does, from FindLinkedItems, which Update skips on a client): it stays -1.
local function client_draw(character, arm, id, side)
    local t = draw(character, arm, id, side)
    raw(t).ProstheticSwappableIndex = -1
    return t
end

-- CargoManager.IsItemSellable: sellable to the game (every item here), then the patches.
local function sellable(item)
    return bool_patch("Barotrauma.CargoManager.IsItemSellable", { Name = "CargoManager" },
        { item = item, confirmedItems = {}, OriginalReturnValue = true })
end

local function hooks(event) return world.hooks[event] or {} end

local function fire(event, ...)
    for _, fn in pairs(hooks(event)) do fn(...) end
end

local function think() fire("think", 0.05) end

-- Loading ---------------------------------------------------------------------------------------------

local function install_stubs()
    next_id = 100
    raws = {}
    world = {
        hooks = {}, patch_list = {}, patch_ids = {}, items = {}, logs = {}, ops = {}, accessible = {},
        registered = {}, round_started = true,
    }
    world.commands, world.client_commands, world.console, world.characters = {}, {}, {}, {}
    Game = setmetatable({
        Paused = false, IsMultiplayer = false,
        AddCommand = function(name, help, fn, valid)
            assert(world.commands[name] == nil, "a command added twice")
            world.commands[name] = { help = help, fn = fn, valid = valid }
        end,
        RemoveCommand = function(name) world.commands[name] = nil end,
        AssignOnClientRequestExecute = function(name, fn)
            assert(SERVER == true, "AssignOnClientRequestExecute exists only on a server")
            assert(world.commands[name] ~= nil, "AssignOnClientRequestExecute failed: no command " .. name)
            world.client_commands[name] = fn
        end,
        Server = {
            SendConsoleMessage = function(text, client)
                if world.console_fails then error("no server") end
                world.console[#world.console + 1] = { text = text, client = client }
            end,
        },
    }, {
        __index = function(_, key) if key == "RoundStarted" then return world.round_started end end,
    })
    SERVER = world.server == true
    Character = setmetatable({}, { __index = function(_, key)
        if key == "CharacterList" then return copy(world.characters) end
        if key == "Controlled" then
            if world.no_controlled then error("Controlled is client-side") end
            return world.controlled
        end
    end })
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(id, class, method, params, fn, kind)
            if type(params) == "function" and kind == nil then
                params, fn, kind = nil, params, fn -- by name only
            end
            assert(params == nil or type(params) == "table", "parameter types are a table")
            assert(type(fn) == "function" and kind ~= nil, "Hook.Patch(id, class, method[, params], fn, kind)")
            local key = class .. "." .. method
            if world.patch_fails == key then error("method '" .. method .. "' not found") end
            world.patch_ids[#world.patch_ids + 1] = id
            world.patch_list[#world.patch_list + 1] = { id = id, key = key, kind = kind, fn = fn, params = params }
        end,
    }
    LuaUserData = {
        RegisterType = function(name)
            if world.register_fails == name then error("type not found: " .. name) end
            world.registered[#world.registered + 1] = name
            return { name = name }
        end,
        MakePropertyAccessible = function(_, name)
            if world.missing == name then
                error("tried to make property '" .. name .. "' accessible, but the property doesn't exist.", 0)
            end
            world.accessible[name] = true
        end,
    }
    Item = setmetatable({}, { __index = function(_, key)
        if key == "ItemList" then
            if world.itemlist_fails then error("no item list") end
            return copy(world.items)
        end
    end })
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

-- Loads core, auto hand and arm quality into a fresh ProstheticsPlus and installs arm quality.
local function load_quality()
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "autohand.lua", "quality.lua", "armlight.lua", "battery.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    ProstheticsPlus.Quality.install(world.authoritative ~= false)
    return ProstheticsPlus.Quality
end

local function logs_matching(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

local function ops() return table.concat(world.ops, "; ") end

local function ops_matching(fragment)
    local n = 0
    for _, op in ipairs(world.ops) do
        if op:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

-- The gun's RangedWeapon values equal `want`, one check per value.
local function stats_are(label, gun, want)
    for _, name in ipairs(STAT_NAMES) do
        eq(label .. ": " .. name, raw(gun).weapon[name], want[name])
    end
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- A Diver's Arm of quality `quality` worn on the left, with its knife drawn into the hand.
local function diver_world(quality)
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", quality or 2)
    wear(player, arm, "Left")
    local Q = load_quality()
    return Q, arm, player
end

-- Install ----------------------------------------------------------------------------------------------

test("install: the guards first, then the members, the patches and hooks, one on line", function()
    install_stubs()
    load_quality()
    eq("patches in order", table.concat(world.patch_ids, ","), "ProstheticsPlus.qualityCanPut,ProstheticsPlus.qualitySellable,"
        .. "ProstheticsPlus.qualityContained,ProstheticsPlus.qualityRemoved,ProstheticsPlus.qualitySaveAndQuit,"
        .. "ProstheticsPlus.qualityUse")
    local by_id = {}
    for _, entry in ipairs(world.patch_list) do by_id[entry.id] = entry end
    eq("CanBePutInSlot by its four parameters", table.concat(by_id["ProstheticsPlus.qualityCanPut"].params, ","),
        "Barotrauma.Item,System.Int32,System.Boolean,System.Boolean")
    eq("IsItemSellable by name", by_id["ProstheticsPlus.qualitySellable"].params, nil)
    eq("OnItemContained by its two parameters", table.concat(by_id["ProstheticsPlus.qualityContained"].params, ","),
        "Barotrauma.Item,System.Boolean")
    eq("OnItemRemoved by its one parameter", table.concat(by_id["ProstheticsPlus.qualityRemoved"].params, ","),
        "Barotrauma.Item")
    local save = by_id["ProstheticsPlus.qualitySaveAndQuit"]
    eq("HandleSaveAndQuit on CampaignMode, by name", save.key .. ":" .. tostring(save.params),
        "Barotrauma.CampaignMode.HandleSaveAndQuit:nil")
    eq("HandleSaveAndQuit is a Before-patch", save.kind, "Before")
    eq("RangedWeapon.Use by its two parameters", by_id["ProstheticsPlus.qualityUse"].key .. "("
        .. table.concat(by_id["ProstheticsPlus.qualityUse"].params, ",") .. ")",
        "Barotrauma.Items.Components.RangedWeapon.Use(System.Single,Barotrauma.Character)")
    for _, entry in ipairs(world.patch_list) do
        if entry ~= save then eq(entry.id .. " is an After-patch", entry.kind, "After") end
    end
    for _, event in ipairs({ "think", "item.created", "roundStart", "roundEnd" }) do
        local names = {}
        for name in pairs(hooks(event)) do names[#names + 1] = name end
        eq(event .. " hook", table.concat(names, ","), ({
            think = "ProstheticsPlus.qualityThink", ["item.created"] = "ProstheticsPlus.qualityItemCreated",
            roundStart = "ProstheticsPlus.qualityRoundStart", roundEnd = "ProstheticsPlus.qualityRoundEnd",
        })[event])
    end
    eq("the two private setters made reachable", tostring(world.accessible.MaxChargeTime) .. ","
        .. tostring(world.accessible.WeaponDamageModifier), "true,true")
    eq("one on line", logs_matching("[ProstheticsPlus] arm quality on"), 1)
    eq("no off line", logs_matching("arm quality off"), 0)
end)

-- UAP.child_elements (Lua/core.lua) ------------------------------------------------------------------------

test("child elements: a table, an iterator, MoonSharp's enumerable wrapper, MoveNext/Current, GetEnumerator",
    function()
    install_stubs()
    load_quality()
    local UAP = ProstheticsPlus
    local function element_of(make)
        local calls = 0
        return {
            GetChildElements = function(name)
                calls = calls + 1
                eq("the name is passed", name, "StatusEffect")
                return make()
            end,
        }, function() return calls end
    end
    local function names(list) return table.concat(list, ",") end
    local list = { "a", "b", "c" }
    local raises = function(_, key) error("cannot access field " .. tostring(key) .. " of userdata") end
    -- a table (a CLR list, LuaCs's table copy)
    local element = element_of(function() return list end)
    eq("a table", names(UAP.child_elements(element, "StatusEffect")), "a,b,c")
    -- an iterator function
    element = element_of(function()
        local i = 0
        return function()
            i = i + 1
            return list[i]
        end
    end)
    eq("an iterator function", names(UAP.child_elements(element, "StatusEffect")), "a,b,c")
    -- MoonSharp's EnumerableWrapper: a callable userdata with MoveNext and Current and no GetEnumerator
    local wrapper = enumerable_wrapper(list)
    eq("the wrapper is a userdata", type(wrapper), "userdata")
    check("the wrapper has no GetEnumerator", not pcall(function() return wrapper.GetEnumerator end))
    local calls
    element, calls = element_of(function() return enumerable_wrapper(list) end)
    eq("the enumerable wrapper, by its __call", names(UAP.child_elements(element, "StatusEffect")), "a,b,c")
    eq("read once", calls(), 1)
    -- a userdata that answers MoveNext and Current but cannot be called
    element, calls = element_of(function()
        local i = 0
        return userdata_with({ __index = function(_, key)
            if key == "MoveNext" then
                return function()
                    i = i + 1
                    return list[i] ~= nil
                end
            end
            if key == "Current" then return list[i] end
            raises(nil, key)
        end })
    end)
    eq("MoveNext and Current", names(UAP.child_elements(element, "StatusEffect")), "a,b,c")
    eq("read again for the second try", calls(), 2)
    -- a userdata with GetEnumerator only, whose enumerator's Current follows MoveNext as a CLR IEnumerator's does
    element, calls = element_of(function()
        return userdata_with({ __index = function(_, key)
            if key ~= "GetEnumerator" then raises(nil, key) end
            return function()
                local i = 0
                return setmetatable({
                    MoveNext = function()
                        i = i + 1
                        return list[i] ~= nil
                    end,
                }, { __index = function(_, field) if field == "Current" then return list[i] end end })
            end
        end })
    end)
    eq("GetEnumerator's enumerator", names(UAP.child_elements(element, "StatusEffect")), "a,b,c")
    eq("read a third time for the last try", calls(), 3)
    -- nothing that works raises
    element = element_of(function() return userdata_with({ __index = raises }) end)
    check("none of the four: raises", not pcall(UAP.child_elements, element, "StatusEffect"))
end)

-- Hand-down --------------------------------------------------------------------------------------------

test("at load during a round, every tool in the arm and the tool in its hand take the arm's level", function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 2)
    wear(player, arm, "Left")
    local knife = draw(player, arm, "diverarm_knife")
    load_quality()
    eq("the knife in the hand", raw(knife).quality, 2)
    eq("the gun in the arm", raw(tool(arm, "diverarm_harpoongun")).quality, 2)
    eq("the sonar has no Quality component: no level", raw(tool(arm, "diverarm_sonar")).quality, 0)
    check("the knife written once", ops_matching("quality D.diverarm_knife=2") == 1, ops())
end)

test("each arm hands its own level to its own tools only", function()
    install_stubs()
    local medic = new_arm("medicarmprosthetic", "M", 1)
    local utility = new_arm("utilityarmprosthetic", "U", 3)
    local security = new_arm("securityarmprosthetic", "S", 2, 1)
    local stray = new_item("divingknife", "stray knife", { quality = 0 })
    place(new_crate(), stray, 1)
    load_quality()
    eq("the utility arm's welder", raw(tool(utility, "utilityarm_weldingtool")).quality, 3)
    eq("the utility arm's plasma cutter", raw(tool(utility, "utilityarm_plasmacutter")).quality, 3)
    eq("the utility arm's crowbar", raw(tool(utility, "utilityarm_crowbar")).quality, 3)
    eq("the Security Arm's baton", raw(tool(security, "securityarm_stunbaton")).quality, 2)
    eq("the medic arm's saw has no Quality component", raw(tool(medic, "medicarm_bonesaw")).quality, 0)
    eq("a knife that is no tool: untouched", raw(stray).quality, 0)
    eq("no write to it", ops_matching("stray knife"), 0)
end)

test("a weapon mounted on the Security Arm keeps its own quality, in the arm or in the hand", function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("securityarmprosthetic", "S", 3, 2)
    wear(player, arm, "Right")
    local revolver = new_item("revolver", "revolver", { quality = 1 })
    place(arm, revolver, 3)
    raw(revolver).ProstheticSwappableIndex = 2
    local other = new_arm("securityarmprosthetic", "S2", 3, 1)
    local knife = new_item("divingknife", "mounted knife", { quality = 0 })
    wear(player, other, "Left")
    place(other, knife, 3)
    raw(knife).ProstheticSwappableIndex = 2
    to_hand(player, "LeftHand", knife)
    local Q = load_quality()
    eq("the revolver in the mount slot", raw(revolver).quality, 1)
    eq("the knife out in the hand as a mode", raw(knife).quality, 0)
    eq("no write to either", ops_matching("revolver") + ops_matching("mounted knife"), 0)
    eq("the baton still takes the level", raw(tool(arm, "securityarm_stunbaton")).quality, 3)
    -- the same when they are put back and at round start
    put(arm, new_item("stungun", "stungun", { quality = 2 }), 4)
    fire("roundStart")
    Q.hand_down(arm)
    Q.hand_down(other)
    eq("still no write to a mounted weapon", ops_matching("revolver") + ops_matching("mounted knife")
        + ops_matching("stungun"), 0)
end)

test("a tool put into its arm takes the arm's level; a foreign item put there does not", function()
    local _, arm = diver_world(3)
    local container = raw(arm).OwnInventory
    local knife = tool(arm, "diverarm_knife")
    container.slots[2] = nil
    raw(knife).ParentInventory, raw(knife).Container, raw(knife).quality = nil, nil, 0
    check("the knife goes back in", put(arm, knife, 2))
    eq("it takes the arm's level", raw(knife).quality, 3)
    local foreign = new_item("divingknife", "foreign", { quality = 1 })
    raw(arm).OwnInventory.Capacity = 5
    put(arm, foreign, 5)
    eq("a foreign knife keeps its own", raw(foreign).quality, 1)
end)

test("an arm or tool created later gets its level at the next think, once the game has set it", function()
    local _, arm = diver_world(1)
    local player = new_character()
    local new = new_arm("diverarmprosthetic", "N", 0)
    fire("item.created", new)
    raw(new).quality = 3 -- the fabricator's level, set after the constructor (EntitySpawner)
    eq("nothing yet", raw(tool(new, "diverarm_knife")).quality, 0)
    think()
    eq("its knife after one think", raw(tool(new, "diverarm_knife")).quality, 3)
    eq("its gun", raw(tool(new, "diverarm_harpoongun")).quality, 3)
    -- a tool created into a worn arm's hand (a client receiving it) finds its arm through the hand
    wear(player, arm, "Right")
    local knife = draw(player, arm, "diverarm_knife", "Right")
    raw(knife).quality = 0
    fire("item.created", knife)
    think()
    eq("the knife in the hand takes the arm's level", raw(knife).quality, 1)
    -- a removed item is skipped
    local gone = new_arm("diverarmprosthetic", "G", 2)
    fire("item.created", gone)
    raw(gone).Removed = true
    think()
    eq("a removed arm: nothing", raw(tool(gone, "diverarm_knife")).quality, 0)
end)

test("round start hands every arm's level down again", function()
    local _, arm = diver_world(2)
    raw(arm).quality = 3
    fire("roundStart")
    eq("the knife", raw(tool(arm, "diverarm_knife")).quality, 3)
    eq("the gun", raw(tool(arm, "diverarm_harpoongun")).quality, 3)
end)

-- The gun slot ------------------------------------------------------------------------------------------

test("the gun slot is closed without Lua and opened by it", function()
    install_stubs()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local gun = tool(arm, "diverarm_harpoongun")
    local harpoon = new_harpoon("harpoongun", "H", 2)
    eq("the game refuses a gun before Lua runs", game_can_put(gun, harpoon, 2), false)
    local Q = load_quality()
    eq("Q.GUN_SLOT is 1", Q.GUN_SLOT, 1)
    eq("the exclusion is lifted", raw(gun).gun_related.JoinedExcludedIdentifiers, "")
    eq("its items unchanged", raw(gun).gun_related.JoinedIdentifiers, "harpoongun,harpooncoilrifle")
    check("a harpoon gun goes in", put(gun, harpoon, 2))
    local other = new_item("revolver", "R")
    eq("anything else is still refused by the game", game_can_put(gun, other, 2) and true or false, false)
    eq("no third slot", game_can_put(gun, harpoon, 3), false)
    -- a new gun tool's slot opens at item.created, before the next think
    local new = new_gun("new")
    fire("item.created", new)
    eq("a new gun's slot opens at once", raw(new).gun_related.JoinedExcludedIdentifiers, "")
end)

test("the three slot states: empty, a harpoon gun, a coil-rifle, and back to the gun's own values", function()
    local _, arm = diver_world(1)
    local gun = tool(arm, "diverarm_harpoongun")
    eq("empty: the arm's level", raw(gun).quality, 1)
    stats_are("empty", gun, GUN_DEFAULTS)
    local harpoon = new_harpoon("harpoongun", "H", 3)
    check("the harpoon gun goes in", put(gun, harpoon, 2))
    eq("harpoon gun: its level", raw(gun).quality, 3)
    stats_are("harpoon gun", gun, GUN_DEFAULTS)
    eq("harpoon gun: no value written", ops_matching("set "), 0)
    check("it comes out", put(new_crate(), harpoon, 1))
    eq("out: the arm's level again", raw(gun).quality, 1)
    local coil = new_harpoon("harpooncoilrifle", "C", 2)
    check("the coil-rifle goes in", put(gun, coil, 2))
    eq("coil-rifle: its level", raw(gun).quality, 2)
    stats_are("coil-rifle", gun, COIL_VALUES)
    check("it comes out", put(new_crate(), coil, 1))
    eq("out: the arm's level", raw(gun).quality, 1)
    stats_are("out: exactly the gun's own values", gun, GUN_DEFAULTS)
    eq("the stored guns themselves untouched", ops_matching("quality H=") + ops_matching("quality C="), 0)
end)

test("a gun stored while the tool is in the hand finds the arm through the hand on unload", function()
    local _, arm, player = diver_world(2)
    local gun = draw(player, arm, "diverarm_harpoongun")
    local coil = new_harpoon("harpooncoilrifle", "C", 0)
    check("in", put(gun, coil, 2))
    eq("coil level 0", raw(gun).quality, 0)
    check("out", put(new_crate(), coil, 1))
    eq("the arm's level via the hand", raw(gun).quality, 2)
    stats_are("own values", gun, GUN_DEFAULTS)
end)

-- A multiplayer client: the tool in the hand has no tool index ----------------------------------------------

test("client: the tool in the hand, with no tool index, takes the arm's level at load, creation and round start",
    function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 2)
    wear(player, arm, "Left")
    local knife = client_draw(player, arm, "diverarm_knife")
    eq("no index, as on a client", raw(knife).ProstheticSwappableIndex, -1)
    local Q = load_quality()
    eq("at load", raw(knife).quality, 2)
    check("it is one of the arm's tools", #Q.tools_of(arm) == 4, tostring(#Q.tools_of(arm)))
    eq("its arm, found through the hand", Q.arm_of(knife), arm)
    raw(knife).quality = 0
    fire("item.created", knife)
    think()
    eq("created into the hand (synced to a client)", raw(knife).quality, 2)
    raw(arm).quality = 3
    fire("roundStart")
    eq("at round start", raw(knife).quality, 3)
end)

test("client: a stored gun taken out of the gun in the hand gives the gun the arm's level and its own values",
    function()
    local _, arm, player = diver_world(1)
    local gun = client_draw(player, arm, "diverarm_harpoongun")
    local coil = new_harpoon("harpooncoilrifle", "C", 3)
    check("in", put(gun, coil, 2))
    eq("the coil-rifle's level", raw(gun).quality, 3)
    stats_are("the coil-rifle's values", gun, COIL_VALUES)
    check("out", put(new_crate(), coil, 1))
    eq("the arm's level, found through the hand", raw(gun).quality, 1)
    stats_are("its own values", gun, GUN_DEFAULTS)
end)

test("client: the gun in the hand holding a stored gun still guards the worn arm from sale and deconstruction",
    function()
    local Q, arm, player = diver_world(1)
    local gun = client_draw(player, arm, "diverarm_harpoongun")
    eq("without a stored gun: not held", Q.arm_holds_gun(arm), false)
    check("in", put(gun, new_harpoon("harpoongun", "H", 1), 2))
    eq("held", Q.arm_holds_gun(arm), true)
    eq("not sold", sellable(arm), false)
    eq("not deconstructed", put_in(new_deconstructor(), arm), false)
end)

test("client: a weapon mounted on a Security Arm and held, with no tool index, keeps its own quality", function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("securityarmprosthetic", "S", 3, 1)
    wear(player, arm, "Right")
    local revolver = new_item("revolver", "revolver", { quality = 1 })
    place(arm, revolver, 3)
    to_hand(player, "RightHand", revolver)
    eq("no index", raw(revolver).ProstheticSwappableIndex, -1)
    local Q = load_quality()
    eq("at load", raw(revolver).quality, 1)
    eq("no arm of its own", Q.arm_of(revolver), nil)
    fire("item.created", revolver)
    think()
    fire("roundStart")
    Q.hand_down(arm)
    eq("no write to it", ops_matching("revolver"), 0)
    eq("the baton still takes the level", raw(tool(arm, "securityarm_stunbaton")).quality, 3)
end)

test("a stored gun's spears stay in it (the magazine choice: nothing is moved)", function()
    local _, arm = diver_world(1)
    local gun = tool(arm, "diverarm_harpoongun")
    local spear = new_spear("own spear")
    place(gun, spear, 1)
    local harpoon = new_harpoon("harpoongun", "H", 1)
    local loaded = new_spear("stored spear")
    place(harpoon, loaded, 1)
    check("in", put(gun, harpoon, 2))
    eq("the stored gun keeps its spear", raw(harpoon).OwnInventory.slots[1], loaded)
    eq("the gun keeps its own spear", raw(gun).OwnInventory.slots[1], spear)
    fire("roundStart")
    fire("roundEnd")
    eq("still after round start and end", raw(harpoon).OwnInventory.slots[1], loaded)
end)

test("round end gives the gun its own values back before the save; round start applies the coil again", function()
    local _, arm = diver_world(1)
    local gun = tool(arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    fire("roundEnd")
    stats_are("after round end", gun, GUN_DEFAULTS)
    fire("roundStart")
    stats_are("after round start", gun, COIL_VALUES)
    eq("its level", raw(gun).quality, 2)
end)

test("single-player Save & Quit (no round end) gives every gun its own values back before the save", function()
    local _, arm = diver_world(1)
    local gun = tool(arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    stats_are("before", gun, COIL_VALUES)
    local before = patches("Barotrauma.CampaignMode.HandleSaveAndQuit", "Before")
    eq("one Before-patch", #before, 1)
    local results = table.pack(before[1]({ Name = "CampaignMode" }, {}))
    eq("it returns nothing", results.n, 0)
    stats_are("after Save & Quit", gun, GUN_DEFAULTS)
    eq("the stored gun stays", raw(gun).OwnInventory.slots[2] ~= nil, true)
    think()
    stats_are("a think before the save does not put the coil values back", gun, GUN_DEFAULTS)
end)

-- Coil power: the arm's flashlight battery ------------------------------------------------------------------

local function weapon_of(gun)
    for _, component in ipairs(raw(gun).components) do
        if component.Name == "RangedWeapon" then return component end
    end
end

-- RangedWeapon.Use as the game runs it: `fired` is what Use returned, then the After-patches.
local function use(gun, fired)
    return bool_patch("Barotrauma.Items.Components.RangedWeapon.Use", weapon_of(gun),
        { deltaTime = 0.016, character = {}, OriginalReturnValue = fired })
end

-- A Diver's Arm worn on the left with its gun out in the hand and a coil-rifle of quality 3 stored.
local function coil_world(authoritative)
    install_stubs()
    world.authoritative = authoritative
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    wear(player, arm, "Left")
    local Q = load_quality()
    local gun = draw(player, arm, "diverarm_harpoongun")
    local coil = new_harpoon("harpooncoilrifle", "C", 3)
    check("in", put(gun, coil, 2))
    return Q, arm, gun, coil, player
end

test("coil power: the coil values and look need charge in the arm's flashlight battery", function()
    local _, arm, gun = coil_world()
    local cell = battery(arm)
    stats_are("charged", gun, COIL_VALUES)
    detach(cell)
    think()
    stats_are("no battery: the gun's own values and look", gun, GUN_DEFAULTS)
    eq("no battery: still the coil-rifle's level", raw(gun).quality, 3)
    raw(cell).Condition = 0
    place(tool(arm, "armflashlight"), cell, 1)
    think()
    stats_are("an empty battery: its own", gun, GUN_DEFAULTS)
    raw(cell).Condition = 100
    think()
    stats_are("a charged battery again: the coil values", gun, COIL_VALUES)
    eq("the look flag follows", raw(gun).weapon.HoldTrigger, true)
    local writes = ops_matching("set ")
    think()
    eq("an unchanged battery: no write on the next think", ops_matching("set "), writes)
end)

test("coil power: a gun asleep when the coil values arrive is woken, so it can charge", function()
    local _, arm, gun = coil_world()
    local cell = battery(arm)
    detach(cell)
    think()
    raw(gun).weapon.IsActive = false -- the game: reloaded with MaxChargeTime 0
    place(tool(arm, "armflashlight"), cell, 1)
    think()
    stats_are("the coil values", gun, COIL_VALUES)
    eq("woken", raw(gun).weapon.IsActive, true)
    raw(gun).weapon.IsActive = false
    think()
    eq("nothing changed: left alone", raw(gun).weapon.IsActive, false)
end)

test("install mid-round (a Lua reload) with a coil-rifle stored and the gun out leaves the gun awake", function()
    for _, already in ipairs({ false, true }) do
        local label = already and "coil values already on (an earlier version's): " or "own values: "
        install_stubs()
        local player = new_character()
        local arm = new_arm("diverarmprosthetic", "D", 1)
        wear(player, arm, "Left")
        local gun = draw(player, arm, "diverarm_harpoongun")
        place(gun, new_harpoon("harpooncoilrifle", "C", 3), 2)
        if already then
            for name, value in pairs(COIL_VALUES) do raw(gun).weapon[name] = value end
            world.accessible.WeaponDamageModifier, world.accessible.MaxChargeTime = true, true
        end
        raw(gun).weapon.IsActive = false -- asleep: reloaded once with MaxChargeTime 0
        local Q = load_quality()
        eq(label .. "on", Q.enabled, true)
        stats_are(label .. "the coil values", gun, COIL_VALUES)
        eq(label .. "awake", raw(gun).weapon.IsActive, true)
    end
end)

test("coil power: a wake that cannot be set is logged once and the rest goes on", function()
    local Q, arm, gun = coil_world()
    local cell = battery(arm)
    world.write_fails = "IsActive"
    detach(cell)
    think()
    raw(gun).weapon.IsActive = false
    place(tool(arm, "armflashlight"), cell, 1)
    think()
    stats_are("the coil values all the same", gun, COIL_VALUES)
    eq("one line", logs_matching("arm quality: cannot wake the harpoon gun ("), 1)
    detach(cell)
    think()
    raw(gun).weapon.IsActive = false
    place(tool(arm, "armflashlight"), cell, 1)
    think()
    eq("still one line", logs_matching("cannot wake"), 1)
    eq("still on", Q.enabled, true)
end)

test("charge loop: a charge time drop while the gun holds charge waits until the charge is spent", function()
    local Q, arm, gun = coil_world()
    local weapon = raw(gun).weapon
    weapon.CurrentChargeTime = 0.1 -- winding up (or down): the charge sound is playing
    raw(battery(arm)).Condition = 0
    think()
    eq("MaxChargeTime held at the coil-rifle's", weapon.MaxChargeTime, 0.25)
    eq("the rest are the gun's own", weapon.Reload, GUN_DEFAULTS.Reload)
    eq("the look off", weapon.HoldTrigger, false)
    eq("held", Q.held[gun.ID], gun)
    think()
    eq("still held while charged", weapon.MaxChargeTime, 0.25)
    weapon.CurrentChargeTime = 0 -- wound down: the game's update faded the sound
    think()
    stats_are("released: the gun's own values", gun, GUN_DEFAULTS)
    eq("no longer held", Q.held[gun.ID], nil)
    local writes = ops_matching("set ")
    think()
    eq("nothing more", ops_matching("set "), writes)
end)

test("charge loop: the coil-rifle taken out mid-charge holds the drop too, and it is released later", function()
    local Q, _, gun, coil = coil_world()
    local weapon = raw(gun).weapon
    weapon.CurrentChargeTime = 0.2
    check("out", put(new_crate(), coil, 1))
    eq("held", weapon.MaxChargeTime, 0.25)
    eq("no coil-rifle tracked", next(Q.coil_guns), nil)
    weapon.CurrentChargeTime = 0
    think()
    stats_are("released", gun, GUN_DEFAULTS)
end)

test("charge loop: power back before the release cancels it; round end and a failure drop at once", function()
    local Q, arm, gun = coil_world()
    local weapon = raw(gun).weapon
    weapon.CurrentChargeTime = 0.1
    raw(battery(arm)).Condition = 0
    think()
    eq("held", Q.held[gun.ID], gun)
    raw(battery(arm)).Condition = 100
    think()
    eq("power back: no longer held", Q.held[gun.ID], nil)
    weapon.CurrentChargeTime = 0
    think()
    stats_are("the coil values stay", gun, COIL_VALUES)
    weapon.CurrentChargeTime = 0.1
    fire("roundEnd")
    stats_are("round end: own values at once (MaxChargeTime is saved)", gun, GUN_DEFAULTS)
    fire("roundStart")
    stats_are("round start: coil values", gun, COIL_VALUES)
    raw(battery(arm)).Condition = 0
    think()
    eq("held again", weapon.MaxChargeTime, 0.25)
    Q.fail("test")
    stats_are("a failure: own values at once", gun, GUN_DEFAULTS)
end)

test("charge loop: a charge that cannot be read counts as none", function()
    local _, arm, gun = coil_world()
    raw(gun).weapon.CurrentChargeTime = 0.1
    world.read_fails = "CurrentChargeTime"
    raw(battery(arm)).Condition = 0
    think()
    stats_are("dropped at once", gun, GUN_DEFAULTS)
end)

test("coil shot: the cost is read through MoonSharp's enumerable wrapper (no GetEnumerator)", function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    wear(player, arm, "Left")
    local Q = load_quality()
    local gun = draw(player, arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpooncoilrifle", "C", 3, "wrapper"), 2))
    eq("the patch returns nothing", use(gun, true), true)
    check("the prefab's cost", math.abs(raw(battery(arm)).Condition - (100 + COIL_COST)) < 1e-9,
        tostring(raw(battery(arm)).Condition))
    eq("still on", Q.enabled, true)
    eq("no fallback line", logs_matching("shot cost"), 0)
end)

test("coil shot: a cost that cannot be read keeps the module on, takes the vanilla cost and logs once", function()
    for _, why in ipairs({ "raises", "none" }) do
        install_stubs()
        local player = new_character()
        local arm = new_arm("diverarmprosthetic", "D", 1)
        wear(player, arm, "Left")
        local Q = load_quality()
        eq(why .. ": the fallback is the vanilla cost", Q.COIL_COST, COIL_COST)
        local gun = draw(player, arm, "diverarm_harpoongun")
        local coil = new_harpoon("harpooncoilrifle", "C", 3)
        if why == "raises" then
            world.children_fail = true
        else
            raw(coil).Prefab.ConfigElement = config_element(COIL_XML, { { type = "OnUse", target = "This" } })
        end
        check(why .. ": in", put(gun, coil, 2))
        use(gun, true)
        check(why .. ": the vanilla cost", math.abs(raw(battery(arm)).Condition - (100 + COIL_COST)) < 1e-9,
            tostring(raw(battery(arm)).Condition))
        eq(why .. ": still on", Q.enabled, true)
        eq(why .. ": no off line", logs_matching("arm quality off"), 0)
        eq(why .. ": one line", logs_matching("arm quality: cannot read the harpooncoilrifle's shot cost"), 1)
        use(gun, true)
        check(why .. ": again", math.abs(raw(battery(arm)).Condition - (100 + 2 * COIL_COST)) < 1e-9,
            tostring(raw(battery(arm)).Condition))
        eq(why .. ": still one line", logs_matching("shot cost"), 1)
        stats_are(why .. ": the coil values stay", gun, COIL_VALUES)
        local crate = new_crate()
        check(why .. ": the coil-rifle still comes out", put(crate, coil, 1))
        check(why .. ": and goes back in", put(gun, coil, 2))
    end
end)

test("with the module off a stored gun still comes out (into a crate or a hand); none goes in", function()
    local Q, _, gun, coil, player = coil_world()
    Q.fail("test")
    raw(gun).gun_related.JoinedExcludedIdentifiers = "" -- as if left open: only the patch refuses
    check("out into a crate", put(new_crate(), coil, 1))
    eq("the gun's slot is empty", raw(gun).OwnInventory.slots[2], nil)
    eq("the coil-rifle back in is refused", put(gun, coil, 2), false)
    eq("a Harpoon Gun too", put(gun, new_harpoon("harpoongun", "H", 1), 2), false)
    place(gun, coil, 2)
    to_hand(player, "RightHand", coil) -- a hand is a CharacterInventory, which the ItemInventory patch never sees
    eq("out into a hand", player.Inventory.limbs.RightHand, coil)
    eq("the slot empty again", raw(gun).OwnInventory.slots[2], nil)
    stats_are("the gun keeps its own values", gun, GUN_DEFAULTS)
end)

test("coil power: no flashlight in the arm (flashlight mode, or none) is no battery", function()
    local _, arm, gun, _, player = coil_world()
    local light = tool(arm, "armflashlight")
    put(arm, gun, 1)
    draw(player, arm, "armflashlight")
    think()
    stats_are("the flashlight out in the hand: own values", gun, GUN_DEFAULTS)
    put(arm, light, 4)
    think()
    stats_are("back in the arm: coil values", gun, COIL_VALUES)
    detach(light)
    think()
    stats_are("no flashlight at all: own values", gun, GUN_DEFAULTS)
end)

test("coil power: a stored Harpoon Gun needs no battery", function()
    local _, arm, player = diver_world(1)
    detach(battery(arm))
    local gun = draw(player, arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpoongun", "H", 2), 2))
    eq("its level", raw(gun).quality, 2)
    stats_are("its own values", gun, GUN_DEFAULTS)
    eq("nothing written to the values", ops_matching("set "), 0)
end)

test("coil shot: each real shot takes the coil-rifle's prefab cost from the arm's battery, once", function()
    local _, arm, gun = coil_world()
    local cell = battery(arm)
    eq("the patch returns nothing (the result stays)", use(gun, true), true)
    check("one shot: 100 + the prefab's " .. COIL_COST, math.abs(raw(cell).Condition - (100 + COIL_COST)) < 1e-9,
        tostring(raw(cell).Condition))
    eq("a Use that did not fire (reload, charge, aim)", use(gun, false), false)
    check("no cost for it", math.abs(raw(cell).Condition - (100 + COIL_COST)) < 1e-9, tostring(raw(cell).Condition))
    local shots = 1
    while raw(cell).Condition > 0 and shots < 50 do
        use(gun, true)
        shots = shots + 1
    end
    eq("13 shots empty a full battery (12 full ones and the last 0.4)", shots, 13)
    eq("not below empty", raw(cell).Condition, 0)
    stats_are("the shot that empties it turns the coil values off at once", gun, GUN_DEFAULTS)
    use(gun, true)
    eq("a plain shot costs nothing", raw(cell).Condition, 0)
end)

test("coil shot: with the arm battery on, a shot costs the arm's quality share of the prefab cost", function()
    local shares = { 1.0, 0.85, 0.70, 0.50 } -- normal, good, excellent, masterwork (Lua/battery.lua)
    for level = 0, 3 do
        local _, arm, gun = coil_world()
        raw(arm).quality = level
        ProstheticsPlus.Battery.install(true)
        use(gun, true)
        check("level " .. level .. ": 100 + " .. COIL_COST .. " x " .. shares[level + 1],
            math.abs(raw(battery(arm)).Condition - (100 + COIL_COST * shares[level + 1])) < 1e-9,
            tostring(raw(battery(arm)).Condition))
    end
    local _, arm, gun = coil_world()
    raw(arm).quality = 3
    raw(gun).quality = 0
    ProstheticsPlus.Battery.install(true)
    ProstheticsPlus.Battery.fail("test")
    use(gun, true)
    check("the arm battery off: the full cost", math.abs(raw(battery(arm)).Condition - (100 + COIL_COST)) < 1e-9,
        tostring(raw(battery(arm)).Condition))
end)

test("coil shot: the cost is read from the coil-rifle prefab's XML, not fixed", function()
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    wear(player, arm, "Left")
    load_quality()
    local gun = draw(player, arm, "diverarm_harpoongun")
    local coil = new_harpoon("harpooncoilrifle", "C", 3)
    raw(coil).Prefab.ConfigElement = config_element(COIL_XML, { { type = "onuse", target = "Contained", Condition = -20 } })
    check("in", put(gun, coil, 2))
    use(gun, true)
    eq("the prefab's -20", raw(battery(arm)).Condition, 80)
end)

test("coil shot: no cost for a gun without coil values or another ranged weapon", function()
    local _, arm, player = diver_world(1)
    local gun = draw(player, arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpoongun", "H", 2), 2))
    use(gun, true)
    eq("a stored Harpoon Gun: no cost", raw(battery(arm)).Condition, 100)
    local rifle = new_gun("loose")
    raw(rifle).Prefab = { Identifier = "harpoongun" }
    use(rifle, true)
    eq("another gun: no cost", raw(battery(arm)).Condition, 100)
end)

test("coil shot: a multiplayer client registers no shot cost and follows the battery the server syncs", function()
    local Q, arm, gun = coil_world(false)
    eq("not authoritative", Q.authoritative, false)
    eq("no Use patch", #patches("Barotrauma.Items.Components.RangedWeapon.Use", "After"), 0)
    stats_are("charged: coil values", gun, COIL_VALUES)
    raw(battery(arm)).Condition = 0 -- the server's drain, synced
    think()
    stats_are("emptied by the server: own values", gun, GUN_DEFAULTS)
end)

test("a gun saved holding coil values loads back to its own values from the prefab, not from itself", function()
    install_stubs()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local gun = tool(arm, "diverarm_harpoongun")
    for name, value in pairs(COIL_VALUES) do raw(gun).weapon[name] = value end
    world.accessible.WeaponDamageModifier, world.accessible.MaxChargeTime = true, true
    load_quality()
    stats_are("the prefab's values, read from its XML", gun, GUN_DEFAULTS)
end)

test("a coil value that cannot be made reachable is logged once and left as it is", function()
    install_stubs()
    world.missing = "MaxChargeTime"
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local gun = tool(arm, "diverarm_harpoongun")
    local Q = load_quality()
    eq("still on", Q.enabled, true)
    eq("one line", logs_matching("cannot set the harpoon gun's MaxChargeTime"), 1)
    local coil = new_harpoon("harpooncoilrifle", "C", 2)
    check("in", put(gun, coil, 2))
    eq("MaxChargeTime left at the gun's", raw(gun).weapon.MaxChargeTime, 0.0)
    eq("WeaponDamageModifier set", raw(gun).weapon.WeaponDamageModifier, 1.25)
    eq("HoldTrigger set (the look)", raw(gun).weapon.HoldTrigger, true)
    eq("its level", raw(gun).quality, 2)
    check("out", put(new_crate(), coil, 1))
    stats_are("out", gun, GUN_DEFAULTS)
    eq("still one line", logs_matching("cannot set"), 1)
end)

test("a coil value whose write raises is logged once, left as it is, and the rest still apply", function()
    install_stubs()
    world.write_fails = "Spread"
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local gun = tool(arm, "diverarm_harpoongun")
    local Q = load_quality()
    local coil = new_harpoon("harpooncoilrifle", "C", 3)
    check("in", put(gun, coil, 2))
    eq("Spread left at the gun's", raw(gun).weapon.Spread, 1)
    eq("Reload set", raw(gun).weapon.Reload, 1.5)
    eq("one line", logs_matching("cannot set the harpoon gun's Spread"), 1)
    eq("still on", Q.enabled, true)
    check("out", put(new_crate(), coil, 1))
    check("back in", put(gun, coil, 2))
    eq("still one line", logs_matching("cannot set"), 1)
end)

-- Guards ------------------------------------------------------------------------------------------------

-- A Diver's Arm in a crate whose gun holds `stored` (nil: nothing).
local function stored_world(stored_id)
    install_stubs()
    local crate = new_crate()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    place(crate, arm, 1)
    local gun = tool(arm, "diverarm_harpoongun")
    local Q = load_quality()
    local stored
    if stored_id then
        stored = new_harpoon(stored_id, "stored", 2)
        check("stored", put(gun, stored, 2))
    end
    return Q, arm, gun, stored
end

test("sale: without a stored gun the arm sells as before", function()
    local _, arm, gun = stored_world(nil)
    eq("the arm", sellable(arm), true)
    eq("its gun (the game decides)", sellable(gun), true)
    eq("a harpoon gun in a crate", sellable(new_harpoon("harpoongun", "loose", 0)), true)
end)

test("sale: with a stored gun the arm, its gun and the stored gun are kept off the sell list", function()
    for _, id in ipairs({ "harpoongun", "harpooncoilrifle" }) do
        local _, arm, gun, stored = stored_world(id)
        eq(id .. ": the arm", sellable(arm), false)
        eq(id .. ": its gun", sellable(gun), false)
        eq(id .. ": the stored gun", sellable(stored), false)
    end
end)

test("sale: the gun out in the hand still guards the worn arm", function()
    local _, arm, player = diver_world(1)
    local gun = draw(player, arm, "diverarm_harpoongun")
    check("in", put(gun, new_harpoon("harpoongun", "H", 1), 2))
    eq("the arm", sellable(arm), false)
end)

test("deconstruct: an arm whose gun holds a gun is refused; without one it goes in", function()
    local _, arm = stored_world("harpooncoilrifle")
    local deconstructor = new_deconstructor()
    eq("refused", put_in(deconstructor, arm), false)
    local _, empty = stored_world(nil)
    deconstructor = new_deconstructor()
    eq("an arm with an empty slot goes in", put_in(deconstructor, empty), true)
    -- and a gun cannot be stored once it is inside
    local gun = tool(empty, "diverarm_harpoongun")
    eq("no gun into the slot of a gun inside a deconstructor", put(gun, new_harpoon("harpoongun", "H", 1), 2), false)
end)

test("the guards stay when the module fails at install", function()
    install_stubs()
    world.patch_fails = "Barotrauma.Items.Components.ItemContainer.OnItemContained"
    local crate = new_crate()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    place(crate, arm, 1)
    local gun = tool(arm, "diverarm_harpoongun")
    -- a coil-rifle stored in an earlier session
    local coil = new_harpoon("harpooncoilrifle", "C", 2)
    place(gun, coil, 2)
    local Q = load_quality()
    eq("off", Q.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm quality off: "), 1)
    eq("no on line", logs_matching("arm quality on"), 0)
    eq("the guards were registered first", table.concat(world.patch_ids, ","),
        "ProstheticsPlus.qualityCanPut,ProstheticsPlus.qualitySellable")
    eq("the slot stays closed", raw(gun).gun_related.JoinedExcludedIdentifiers, "harpoongun,harpooncoilrifle")
    eq("the arm is not sold", sellable(arm), false)
    eq("the stored gun is not sold", sellable(coil), false)
    eq("the arm is not deconstructed", put_in(new_deconstructor(), arm), false)
end)

test("the guards stay when the module fails later; the slots close and the guns get their own values", function()
    local Q, arm = diver_world(1)
    local gun = tool(arm, "diverarm_harpoongun")
    local coil = new_harpoon("harpooncoilrifle", "C", 2)
    check("in", put(gun, coil, 2))
    -- a tool whose RangedWeapon cannot be found makes the next apply raise
    local broken = new_gun("broken")
    raw(broken).components = { raw(broken).components[1] }
    raw(arm).OwnInventory.Capacity = 5
    place(arm, broken, 5)
    fire("roundStart")
    eq("off", Q.enabled, false)
    eq("one off line", logs_matching("arm quality off"), 1)
    eq("the gun slot closed again", raw(gun).gun_related.JoinedExcludedIdentifiers, "harpoongun,harpooncoilrifle")
    stats_are("the gun's own values", gun, GUN_DEFAULTS)
    eq("the arm is not sold", sellable(arm), false)
    eq("the coil-rifle is not sold", sellable(coil), false)
    -- with the module off, the slot refuses a gun even if it were left open
    raw(gun).gun_related.JoinedExcludedIdentifiers = ""
    check("out", put(new_crate(), coil, 1))
    eq("a gun into the slot is refused while off", put(gun, coil, 2), false)
    eq("the patches do nothing while off", raw(gun).quality, 2)
end)

-- The flare launcher: its coil-rifle look and its loaded guard ------------------------------------------------

-- The Diver's Arm flare launcher (Items/diverarm.xml): two slots, and a Holdable whose SwingWhenUsing (the look's
-- conditional) starts false, as the game loads it (IsPropertySaveable.No); every write to it is logged.
local function new_launcher(label)
    local launcher = new_item("diverarm_flarelauncher", label, { has_quality = false })
    give_inventory(launcher, 2)
    local fields = { SwingWhenUsing = false }
    raw(launcher).holdable = fields
    raw(launcher).components[#raw(launcher).components + 1] = setmetatable({}, {
        __index = function(_, key)
            if key == "Name" then return "Holdable" end
            return fields[key]
        end,
        __newindex = function(_, key, value)
            log("set " .. raw(launcher).label .. "." .. key .. "=" .. tostring(value))
            fields[key] = value
        end,
    })
    return launcher
end

-- Gives `arm` (a Diver's Arm) its flare launcher in a sixth slot, as the upgrade step does (Lua/core.lua).
local function add_launcher(arm)
    local launcher = new_launcher(raw(arm).label .. ".launcher")
    local inventory = raw(arm).OwnInventory
    inventory.Capacity = inventory.Capacity + 1
    place(arm, launcher, inventory.Capacity)
    raw(arm).tools.diverarm_flarelauncher = launcher
    return launcher
end

local function look(launcher) return raw(launcher).holdable.SwingWhenUsing end

local function new_flare(label) return new_item("flare", label or "flare", { has_quality = false }) end

-- A Diver's Arm with its launcher, worn on the left, its gun out in the hand.
local function launcher_world()
    install_stubs()
    local player = new_character()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local launcher = add_launcher(arm)
    wear(player, arm, "Left")
    local Q = load_quality()
    local gun = draw(player, arm, "diverarm_harpoongun")
    return Q, arm, launcher, gun, player
end

test("launcher look: plain by default; on with the gun's coil values, off when the battery empties or it comes out",
    function()
    local _, arm, launcher, gun = launcher_world()
    eq("plain at load", look(launcher), false)
    check("a harpoon gun in", put(gun, new_harpoon("harpoongun", "H", 1), 2))
    eq("a stored Harpoon Gun: plain", look(launcher), false)
    check("it comes out", put(new_crate(), raw(gun).OwnInventory.slots[2], 1))
    local coil = new_harpoon("harpooncoilrifle", "C", 2)
    check("a coil-rifle in", put(gun, coil, 2))
    eq("a coil-rifle and a charged battery: the coil look", look(launcher), true)
    eq("the gun's own look flag agrees", raw(gun).weapon.HoldTrigger, true)
    raw(battery(arm)).Condition = 0
    think()
    eq("the battery empty: plain", look(launcher), false)
    raw(battery(arm)).Condition = 100
    think()
    eq("charged again: the coil look", look(launcher), true)
    local writes = ops_matching("set D.launcher.")
    think()
    eq("no write while nothing changes", ops_matching("set D.launcher."), writes)
    check("the coil-rifle comes out", put(new_crate(), coil, 1))
    eq("out: plain", look(launcher), false)
end)

test("launcher look: the launcher in the hand follows the gun in the arm; no tool index is read", function()
    local _, arm, launcher, gun, player = launcher_world()
    check("a coil-rifle in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    check("the gun back in the arm", put(arm, gun, 1))
    client_draw(player, arm, "diverarm_flarelauncher")
    eq("in the hand, no index", raw(launcher).ProstheticSwappableIndex, -1)
    eq("still the coil look", look(launcher), true)
    raw(battery(arm)).Condition = 0
    think()
    eq("the battery empty: the launcher in the hand goes plain", look(launcher), false)
    raw(battery(arm)).Condition = 100
    think()
    eq("charged: the coil look again", look(launcher), true)
end)

test("launcher look: another arm's launcher is unaffected", function()
    local _, _, launcher, gun = launcher_world()
    local other = new_arm("diverarmprosthetic", "O", 1)
    local theirs = add_launcher(other)
    place(new_crate(), other, 1)
    fire("roundStart")
    check("a coil-rifle in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    eq("this arm's launcher: the coil look", look(launcher), true)
    eq("the other arm's: plain", look(theirs), false)
    eq("never written", ops_matching("set O.launcher."), 0)
end)

test("launcher look: worked out again at round start and load, plain at round end and save, a new launcher too",
    function()
    local _, arm, launcher, gun = launcher_world()
    check("a coil-rifle in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    fire("roundEnd")
    eq("round end: plain", look(launcher), false)
    fire("roundStart")
    eq("round start: the coil look again", look(launcher), true)
    patches("Barotrauma.CampaignMode.HandleSaveAndQuit", "Before")[1]({ Name = "CampaignMode" }, {})
    eq("Save & Quit: plain", look(launcher), false)
    -- a stale flag (nothing powers it) is put right at round start
    check("out", put(new_crate(), raw(gun).OwnInventory.slots[2], 1))
    raw(launcher).holdable.SwingWhenUsing = true
    fire("roundStart")
    eq("round start: a stale coil look goes", look(launcher), false)
    -- a launcher created into the arm later (the upgrade step) takes the look at the next think
    check("a coil-rifle in again", put(gun, new_harpoon("harpooncoilrifle", "C2", 2), 2))
    local new = new_launcher("new")
    raw(arm).OwnInventory.Capacity = raw(arm).OwnInventory.Capacity + 1
    place(arm, new, raw(arm).OwnInventory.Capacity)
    fire("item.created", new)
    eq("nothing before the think", look(new), false)
    think()
    eq("the coil look after it", look(new), true)
    -- at load during a round, with the launcher in the hand
    install_stubs()
    local player = new_character()
    arm = new_arm("diverarmprosthetic", "L", 1)
    launcher = add_launcher(arm)
    wear(player, arm, "Left")
    place(tool(arm, "diverarm_harpoongun"), new_harpoon("harpooncoilrifle", "C", 2), 2)
    client_draw(player, arm, "diverarm_flarelauncher")
    load_quality()
    eq("load: the coil look on the launcher in the hand", look(launcher), true)
end)

test("ejected gun at load: a tracked gun whose slot is empty comes up plain with arm quality and no stale coil state",
    function()
    for _, in_hand in ipairs({ false, true }) do
        local where = in_hand and "in the hand: " or "in the arm: "
        local Q, arm, launcher, gun = launcher_world()
        if not in_hand then check(where .. "back in arm", put(arm, gun, 1)) end
        local coil = new_harpoon("harpooncoilrifle", "C", 3)
        check(where .. "coil in", put(gun, coil, 2))
        eq(where .. "tracked in coil_guns", Q.coil_guns[gun.ID], gun)
        eq(where .. "tracked in powered", Q.powered[gun.ID], true)
        Q.held[gun.ID] = gun
        eq(where .. "coil quality", raw(gun).quality, 3)
        eq(where .. "launcher coil look", look(launcher), true)
        -- stored gun ejected before load (no OnItemRemoved), leaving stale coil stats, quality and tracking
        raw(gun).OwnInventory.slots[2] = nil
        raw(coil).ParentInventory, raw(coil).Container = nil, nil
        eq(where .. "still tracked before load", Q.coil_guns[gun.ID], gun)
        eq(where .. "still powered before load", Q.powered[gun.ID], true)
        -- direct apply_gun path (e.g. item.created/think) clears coil state without relying on Q.reset
        Q.apply_gun(gun)
        stats_are(where .. "apply_gun: own values and plain look", gun, GUN_DEFAULTS)
        eq(where .. "apply_gun: arm quality", raw(gun).quality, 1)
        eq(where .. "apply_gun: launcher plain", look(launcher), false)
        eq(where .. "apply_gun: coil_guns cleared", Q.coil_guns[gun.ID], nil)
        eq(where .. "apply_gun: powered cleared", Q.powered[gun.ID], nil)
        eq(where .. "apply_gun: held cleared", Q.held[gun.ID], nil)
        -- roundStart / load path (Q.apply_all) with stale stats, quality and tracking also clears everything
        for name, value in pairs(COIL_VALUES) do raw(gun).weapon[name] = value end
        raw(gun).quality = 3
        raw(launcher).holdable.SwingWhenUsing = true
        Q.coil_guns[gun.ID], Q.powered[gun.ID], Q.held[gun.ID] = gun, true, gun
        fire("roundStart")
        stats_are(where .. "roundStart: own values and plain look", gun, GUN_DEFAULTS)
        eq(where .. "roundStart: arm quality", raw(gun).quality, 1)
        eq(where .. "roundStart: launcher plain", look(launcher), false)
        eq(where .. "roundStart: coil_guns empty", next(Q.coil_guns), nil)
        eq(where .. "roundStart: powered empty", next(Q.powered), nil)
        eq(where .. "roundStart: held empty", next(Q.held), nil)
    end
end)

test("launcher look: a module failure puts every launcher back to plain", function()
    local Q, _, launcher, gun = launcher_world()
    check("a coil-rifle in", put(gun, new_harpoon("harpooncoilrifle", "C", 2), 2))
    eq("the coil look", look(launcher), true)
    Q.fail("test")
    eq("off: plain", look(launcher), false)
    stats_are("the gun's own values too", gun, GUN_DEFAULTS)
end)

test("a failure gives a powered coil gun its own values and look and the launcher the plain look first", function()
    for _, broken in ipairs({ "nothing", "item list", "slot" }) do
        local Q, arm, launcher, gun = launcher_world()
        local coil = new_harpoon("harpooncoilrifle", "C", 2)
        check(broken .. ": in", put(gun, coil, 2))
        stats_are(broken .. ": powered", gun, COIL_VALUES)
        eq(broken .. ": the coil look", look(launcher), true)
        if broken == "item list" then world.itemlist_fails = true end
        if broken == "slot" then raw(gun).OwnInventory.Container.AllSubContainableItems = nil end
        Q.fail("test")
        stats_are(broken .. ": the gun's own values and look", gun, GUN_DEFAULTS)
        eq(broken .. ": the launcher plain", look(launcher), false)
        if broken ~= "slot" then
            eq(broken .. ": the slot closed", raw(gun).gun_related.JoinedExcludedIdentifiers,
                "harpoongun,harpooncoilrifle")
        end
        eq(broken .. ": one off line", logs_matching("arm quality off"), 1)
        eq(broken .. ": the coil-rifle stays stored", raw(gun).OwnInventory.slots[2], coil)
        eq(broken .. ": its arm", Q.arm_of(gun), arm)
    end
end)

test("launcher guard: loaded, the arm is not sold or deconstructed, in the arm or in the hand; empty it is", function()
    for _, in_hand in ipairs({ false, true }) do
        local where = in_hand and "in the hand: " or "in the arm: "
        install_stubs()
        local player = new_character()
        local arm = new_arm("diverarmprosthetic", "D", 1)
        local launcher = add_launcher(arm)
        wear(player, arm, "Left")
        load_quality()
        if in_hand then client_draw(player, arm, "diverarm_flarelauncher") end
        eq(where .. "empty: the arm sells", sellable(arm), true)
        eq(where .. "empty: the arm goes into a deconstructor", can_put(new_deconstructor(), arm, 1), true)
        local flare = new_flare()
        check(where .. "a flare loaded", put(launcher, flare, 2))
        eq(where .. "loaded: the arm is not sold", sellable(arm), false)
        eq(where .. "loaded: nor the launcher", sellable(launcher), false)
        eq(where .. "loaded: nor the flare inside", sellable(flare), false)
        eq(where .. "loaded: the arm is not deconstructed", put_in(new_deconstructor(), arm), false)
        check(where .. "the flare taken out", put(new_crate(), flare, 1))
        eq(where .. "the flare out sells", sellable(flare), true)
        eq(where .. "emptied: the arm sells again", sellable(arm), true)
        eq(where .. "emptied: the launcher too", sellable(launcher), true)
    end
end)

test("launcher guard: the stored-gun guard is unchanged beside it, and both stay on when the module fails", function()
    install_stubs()
    world.patch_fails = "Barotrauma.Items.Components.ItemContainer.OnItemContained"
    local crate = new_crate()
    local arm = new_arm("diverarmprosthetic", "D", 1)
    local launcher = add_launcher(arm)
    place(crate, arm, 1)
    local flare = new_flare()
    place(launcher, flare, 1) -- loaded in an earlier session
    local Q = load_quality()
    eq("off", Q.enabled, false)
    eq("the arm is not sold", sellable(arm), false)
    eq("the flare is not sold", sellable(flare), false)
    eq("the arm is not deconstructed", put_in(new_deconstructor(), arm), false)
    eq("no gun stored: not held", Q.arm_holds_gun(arm), false)
    eq("the flares are", Q.arm_holds_flares(arm), true)
    -- a later failure: still on
    local Q2, arm2, launcher2 = launcher_world()
    check("a flare loaded", put(launcher2, new_flare(), 1))
    Q2.fail("test")
    eq("off later: the arm is not sold", sellable(arm2), false)
    eq("off later: not deconstructed", put_in(new_deconstructor(), arm2), false)
end)

test("launcher guard: a check that raises on the launcher refuses", function()
    local Q, arm, launcher = launcher_world()
    raw(launcher).OwnInventory = setmetatable({}, { __index = function() error("broken launcher") end })
    eq("the sale refused", sellable(arm), false)
    eq("off", Q.enabled, false)
    eq("the deconstructor put refused", put_in(new_deconstructor(), arm), false)
end)

-- The console command ---------------------------------------------------------------------------------

-- A world with a Diver's Arm of quality 0 on the left of "Test Diver" (the controlled character) and a Security
-- Arm on the right, an arm-less "Second" and "Third" wearing a utility arm of another mod's make (no Quality).
local function command_world(opts)
    opts = opts or {}
    install_stubs()
    world.server = opts.server
    SERVER = opts.server == true
    local ann = new_character()
    ann.Name = "Test Diver"
    local diver = new_arm("diverarmprosthetic", "D", 0)
    wear(ann, diver, "Left")
    local security = new_arm("securityarmprosthetic", "S", 0)
    wear(ann, security, "Right")
    local knife = draw(ann, diver, "diverarm_knife")
    local bob = new_character()
    bob.Name = "Second"
    local cy = new_character()
    cy.Name = "Third"
    local plain = new_item("utilityarmprosthetic", "U", { has_quality = false })
    raw(plain).Name = "Utility Arm"
    give_inventory(plain, 6, { DrawInventory = false })
    wear(cy, plain, "Left")
    world.characters = { ann, bob, cy }
    world.controlled = ann
    world.authoritative = opts.authoritative
    local Q = load_quality()
    return Q, ann, diver, security, knife, bob, cy, plain
end

local function run(args)
    world.logs = {}
    world.commands.pp_armquality.fn(args)
    return world.logs[#world.logs]
end

test("command: registered once where authoritative, with its help and argument list; never on a client", function()
    local Q = command_world()
    local command = world.commands.pp_armquality
    check("registered", command ~= nil)
    check("help names the form", command.help:find("pp_armquality <0-3|normal|good|excellent|masterwork>"
        .. " [character name]", 1, true) == 1, command.help)
    check("help says every client sees it from the next round", command.help:find("every client, yours included,"
        .. " sees the new level only once the items are sent again, from the next round or load", 1, true) ~= nil)
    eq("argument list", table.concat(command.valid()[1], ","), "0,1,2,3,normal,good,excellent,masterwork")
    eq("no client handler in single player", world.client_commands.pp_armquality, nil)
    eq("no failure line", logs_matching("no pp_armquality command"), 0)
    Q.install(true) -- a Lua reload: removed, then added again
    check("still once", world.commands.pp_armquality ~= nil)
    command_world({ authoritative = false })
    eq("a multiplayer client registers none (the game relays it to the server)", world.commands.pp_armquality, nil)
    command_world({ server = true })
    check("a server assigns the client-request handler", world.client_commands.pp_armquality ~= nil)
end)

test("command: the level is a number 0-3 or a level name in any case", function()
    local Q = command_world()
    for text, want in pairs({ ["0"] = 0, ["1"] = 1, ["2"] = 2, ["3"] = 3, normal = 0, Good = 1, EXCELLENT = 2,
        masterwork = 3 }) do
        eq("level " .. text, Q.parse_level(text), want)
    end
    for _, text in ipairs({ "4", "-1", "1.5", "great", "", "x2" }) do eq("no level: " .. text, Q.parse_level(text), nil) end
    eq("no level: none", Q.parse_level(nil), nil)
    check("a bad level gives the usage", run({ "great" }):find("usage: pp_armquality <0-3|", 1, true) ~= nil)
    check("no level gives the usage", run({}):find("usage: pp_armquality", 1, true) ~= nil)
    eq("nothing changed", raw(world.controlled.Inventory.limbs.LeftHandProsthetic).quality, 0)
end)

test("command: sets the worn arms' quality and hands it down to their tools, yours without a name", function()
    local _, _, diver, security, knife = command_world()
    local reply = run({ "excellent" })
    eq("the Diver's Arm", raw(diver).quality, 2)
    eq("the Security Arm", raw(security).quality, 2)
    eq("the knife in the hand", raw(knife).quality, 2)
    eq("the gun in the arm", raw(tool(diver, "diverarm_harpoongun")).quality, 2)
    eq("the baton in the arm", raw(tool(security, "securityarm_stunbaton")).quality, 2)
    check("reply", reply == "[ProstheticsPlus] pp_armquality: 2 of Test Diver's arms set to excellent", reply)
    run({ "0" })
    eq("back to normal", raw(diver).quality, 0)
    eq("the knife too", raw(knife).quality, 0)
end)

test("command: a name of several words, any case; an unknown name or a character with no arm changes nothing",
    function()
    local _, _, diver = command_world()
    world.controlled = nil
    check("by name", run({ "3", "test", "DIVER" }):find("1 of", 1, true) == nil)
    eq("masterwork", raw(diver).quality, 3)
    check("unknown", run({ "1", "Nobody" }):find('no character named "Nobody"', 1, true) ~= nil)
    check("no arm", run({ "1", "Second" }):find("Second wears no Prosthetics Plus arm", 1, true) ~= nil)
    eq("unchanged", raw(diver).quality, 3)
    check("no character of yours", run({ "1" }):find("no character of yours; name one", 1, true) ~= nil)
    check("an arm without a quality level is named", run({ "2", "Third" }):find("0 of Third's arms set to excellent;"
        .. " without a quality level: Utility Arm", 1, true) ~= nil, world.logs[#world.logs])
end)

test("command: another arm prosthetic worn (the DLC's harpoon arm) is never set", function()
    local _, _, diver, _, _, bob = command_world()
    local dlc = new_item("prostheticharpoongun", "DLC", { quality = 1 })
    raw(dlc).Name = "Harpoon Gun Arm"
    wear(bob, dlc, "Left")
    check("alone: no arm of the mod", run({ "3", "Second" }):find("Second wears no Prosthetics Plus arm", 1, true)
        ~= nil, world.logs[#world.logs])
    eq("its quality unchanged", raw(dlc).quality, 1)
    world.controlled.Inventory.limbs.RightHandProsthetic = dlc
    local reply = run({ "3" })
    check("beside a Diver's Arm only that one is set", reply:find("1 of Test Diver's arms set to masterwork", 1, true)
        ~= nil, reply)
    eq("the Diver's Arm set", raw(diver).quality, 3)
    eq("the DLC arm still unchanged", raw(dlc).quality, 1)
end)

test("command: on a dedicated server's own console a name is needed; a client's request targets its character",
    function()
    local _, ann, diver = command_world({ server = true })
    Game.IsMultiplayer = true
    world.no_controlled = true
    check("own console without a name", run({ "2" }):find("no character of yours", 1, true) ~= nil)
    check("own console with a name", run({ "good", "Test", "Diver" }):find("1 of", 1, true) == nil)
    eq("good", raw(diver).quality, 1)
    local client = { Name = "client", Character = ann }
    world.client_commands.pp_armquality(client, { X = 0, Y = 0 }, { "masterwork" })
    eq("the requester's own arms", raw(diver).quality, 3)
    eq("one reply to that client", #world.console, 1)
    eq("to that client", world.console[1].client, client)
    check("the reply says when clients see it", world.console[1].text:find("2 of Test Diver's arms set to masterwork"
        .. " (every client, yours included, sees it from the next round or load)", 1, true) ~= nil,
        world.console[1].text)
    world.client_commands.pp_armquality({ Name = "spectator" }, { X = 0, Y = 0 }, { "1" })
    check("no character: told so", world.console[2].text:find("no character of yours", 1, true) ~= nil)
    world.console_fails = true
    world.logs = {}
    world.client_commands.pp_armquality(client, { X = 0, Y = 0 }, { "1" })
    eq("a reply that cannot be sent is logged", logs_matching("[ProstheticsPlus] pp_armquality: 2 of Test Diver's"), 1)
end)

test("command: with arm quality off it changes nothing", function()
    local Q, _, diver = command_world()
    Q.fail("test")
    check("says so", run({ "3" }):find("arm quality is off; nothing changed", 1, true) ~= nil)
    eq("unchanged", raw(diver).quality, 0)
end)

test("a guard check that raises refuses the put or sale it looks at", function()
    local Q, arm = stored_world("harpoongun")
    raw(arm).OwnInventory = setmetatable({}, { __index = function() error("broken inventory") end })
    eq("the sale refused", sellable(arm), false)
    eq("off", Q.enabled, false)
    eq("the deconstructor put refused", put_in(new_deconstructor(), arm), false)
end)

for _, t in ipairs(tests) do
    current = t.name
    local ok, err = pcall(t.fn)
    print = real_print
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. current .. "] " .. tostring(err))
    end
end

return passed, failed
