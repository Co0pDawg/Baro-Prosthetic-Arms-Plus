-- Unit tests for the medic arms' Lua (saw surgery and the shared tool wheel): one suite of
-- tests/run_tests.lua, run on a plain Lua interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/Autorun/init.lua (which loads Lua/saw.lua and, on a client, Lua/armwheel.lua,
-- and also the utility arm's upgrade step and auto hand: tests/lua/utility_arm.lua tests those)
-- against stub game globals. Here those two only register (they find no utility arm, so their thinks
-- return at once); hook_count and other_patch leave their hooks and patches out (UTILITY_PART).
-- The stubs model the members the scripts read, with the shapes
-- LuaCs/MoonSharp give them (the tool wheel's stubs are described above its tests):
--   * Game.Paused (LuaGame.cs:29) and GUI.GUI.PauseMenuOpen / SettingsMenuOpen (GUI.cs:202, 226;
--     LuaCs LibClient.lua:40-41 nests the game's GUI class as GUI.GUI) are booleans.
--   * CharacterHealth.OpenHealthWindow (static, client CharacterHealth.cs:143) is nil or a health
--     window; PlayerInput.PrimaryMouseButtonClicked() / DoubleClicked() (PlayerInput.cs:332, 416)
--     return booleans and count their calls. One input step is one think: click(double) makes a
--     step in which the primary button was released, with DoubleClicked() reporting `double`; as in
--     the game, DoubleClicked() says only that two clicks came within 0.4 s, not where the first
--     landed (PlayerInput.cs:514-554), so a test sets it independently of where the clicks were;
--     Inventory.SelectedSlot (Inventory.cs:478) is nil or a slot reference with IsSubSlot, Item,
--     ParentInventory.Owner and Slot.MouseOn() (Inventory.cs:78).
--   * Instance methods are called with "." (MoonSharp binds the instance), so the stubs are closures.
--   * An item has an ID, Prefab.Identifier (its tostring is the identifier) and IsStuckInHandSlot.
--   * The health window's OnItemDropped(item, ignoreMousePos) is a documented mirror of
--     CharacterHealth.cs:1915-1981 for an item with UseInHealthInterface and RequireAmputableLimb:
--     without ignoreMousePos and with the mouse outside the window it returns false and does nothing
--     (:1917-1922); a dead patient gets nothing (:1930); the limb is the first with HealthIndex equal
--     to the selected limb index (the highlighted one when ignoreMousePos is false and one is
--     highlighted, :1932-1938) that is amputable, not severed and not hidden by a prosthesis
--     (:1958-1961); with none it records the vanilla warning, NothingToAmputate when the selected
--     limb index has an amputable limb and RequiresLimbSelection otherwise (:1962-1969), else calls
--     item.ApplyTreatment(Character.Controlled, patient, limb) (:1972). Not mirrored: the hand count
--     check (:1940-1956) and the HumanAIController.ItemTaken call (:1924-1927).
--   * Hook.Add(event, name, fn) keeps one function per name and event, as LuaCs does.

local mod_dir = assert((...), "run through tests/run_tests.lua")
local init_path = mod_dir .. "/Lua/Autorun/init.lua"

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

local world

local function identifier(value)
    return setmetatable({}, { __tostring = function() return value end })
end

-- A character. Its key reads and hand-prosthetic slots are the tool wheel's stubs (see the wheel tests):
-- IsKeyHit / IsKeyDown read the shared world input, as any character's would on this client, and
-- Inventory.IsInLimbSlot(item, slot) is true when that slot holds the item.
local function new_character(id, name)
    local character = {
        ID = id, Name = name, IsDead = false, IsIncapacitated = false, LockHands = false, Stun = 0,
        limbs = {}, slots = {},
    }
    character.IsKeyHit = function(input) return world.hit[input] == true end
    character.IsKeyDown = function(input) return world.down[input] == true end
    character.Inventory = {
        IsInLimbSlot = function(item, slot) return character.slots[slot] == item end,
    }
    return character
end

local next_item_id = 100

local function new_item(id, stuck)
    next_item_id = next_item_id + 1
    return { ID = next_item_id, Prefab = { Identifier = identifier(id) }, IsStuckInHandSlot = stuck }
end

local function limb(index, flags)
    flags = flags or {}
    return {
        HealthIndex = index,
        IsAmputable = flags.amputable ~= false,
        IsSevered = flags.severed == true,
        HiddenByProsthesis = flags.hidden == true,
    }
end

local function new_health(patient)
    local health = { Character = patient, selected = -1, highlighted = -1, mouse_in_window = false }
    function health.OnItemDropped(item, ignore_mouse)
        world.dropped[#world.dropped + 1] = { item = item, ignore = ignore_mouse }
        if not ignore_mouse and not health.mouse_in_window then return false end
        if patient.IsDead then return true end
        local index = health.selected
        if not ignore_mouse and health.highlighted > -1 then index = health.highlighted end
        for _, candidate in ipairs(patient.limbs) do
            if candidate.HealthIndex == index and candidate.IsAmputable and not candidate.IsSevered
                and not candidate.HiddenByProsthesis then
                item.ApplyTreatment(Character.Controlled, patient, candidate)
                return true
            end
        end
        local amputable_here = false
        for _, candidate in ipairs(patient.limbs) do
            if candidate.HealthIndex == index and candidate.IsAmputable then amputable_here = true end
        end
        world.warnings[#world.warnings + 1] =
            amputable_here and "Warning.NothingToAmputate" or "Warning.RequiresLimbSelection"
        return true
    end
    return health
end

local function slot_for(item, owner, mouse_on)
    return {
        IsSubSlot = false,
        Item = item,
        ParentInventory = { Owner = owner },
        Slot = { MouseOn = function() return mouse_on ~= false end },
    }
end

-- The tool wheel's drawing stubs (see the wheel tests): a GUI style font measures 9 or 6 px per
-- character and 18 or 12 px high; a sprite of the game's art made with the Sprite constructor records
-- its file and source rectangle and has no texture when world.missing_art names its file; any
-- sprite's Draw records its arguments.
local function record_draw(sprite, ...)
    local args = { ... }
    if sprite.draw_error then error(sprite.draw_error, 0) end
    world.draws[#world.draws + 1] = {
        sprite = sprite, n = select("#", ...), batch = args[1], pos = args[2], tint = args[3], origin = args[4], rotation = args[5],
        scale = args[6],
    }
end

local function new_font(name, char_width)
    local font = { name = name }
    font.MeasureString = function(text) return { X = #text * char_width, Y = char_width * 2 } end
    return font
end

local function new_art_sprite(_, file, rect_or_origin, origin, rotation)
    local rect, relative = nil, rect_or_origin
    if origin ~= nil then rect, relative = rect_or_origin, origin end
    local sprite = { file = file, rect = rect, rotation = rotation, art = true }
    local w, h = 1024, 1024
    if rect then w, h = rect.Width, rect.Height end
    sprite.SourceRect = { Width = w, Height = h }
    sprite.Origin = { X = relative.X * w, Y = relative.Y * h }
    sprite.Texture = (not world.missing_art[file]) and "texture" or nil
    sprite.Draw = function(...) record_draw(sprite, ...) end
    sprite.Remove = function() world.art_removed = world.art_removed + 1 end
    world.art_made[#world.art_made + 1] = sprite
    return sprite
end

-- TextManager's lookup is case-insensitive (Identifier keys, TextPack.cs:110).
local function text_of(texts, key)
    for k, v in pairs(texts) do
        if string.lower(k) == string.lower(key) then return v end
    end
    return nil
end

local function reset_world(opts)
    opts = opts or {}
    world = {
        hooks = {},
        registered = {},
        logs = {},
        applied = {},
        dropped = {},
        warnings = {},
        input_calls = 0,
        clicked = false,
        double = false,
        -- tool wheel
        patches = {},
        accessible = {},
        hit = {},
        down = {},
        sets = {},
        vanilla_sets = {},
        vanilla_events = 0,
        events = {},
        drawn = {},
        lines = 0,
        rects = 0,
        icon_draws = 0,
        draws = {},
        art_made = {},
        art_removed = 0,
        missing_art = {},
        texts = {},
        fallback_texts = {},
        text_reads = 0,
        another_item = false,
        dialogs = { IsDialogOpen = false },
    }
    ArmWheel = nil
    -- The arm light (Lua/armlight.lua, tested in tests/lua/arm_light.lua) only registers here: no
    -- arm in these tests is in a ParentInventory, so its light provider answers nil for every arm.
    Item = { ItemList = {} }
    world.net = {}
    Vector2 = function(x, y) return { X = x, Y = y } end
    Color = function(r, g, b, a) return { R = r, G = g, B = b, A = a } end
    CLIENT = opts.client ~= false
    SERVER = not CLIENT
    Game = { Paused = false, IsMultiplayer = opts.multiplayer == true }
    GUI = {
        GUI = {
            PauseMenuOpen = false,
            SettingsMenuOpen = false,
            InputBlockingMenuOpen = false,
            KeyboardDispatcher = { Subscriber = nil },
            Scale = opts.gui_scale or 1,
            DrawLine = function() world.lines = world.lines + 1 end,
            DrawRectangle = function() world.rects = world.rects + 1 end,
            DrawString = function(_, pos, text, color, back, _, font)
                world.drawn[#world.drawn + 1] = { pos = pos, text = text, color = color, back = back, font = font }
            end,
        },
        Style = {
            SubHeadingFont = new_font("SubHeadingFont", 9),
            SmallFont = new_font("SmallFont", 6),
            Green = { Value = Color(154, 213, 163, 255) },
            TextColorNormal = { Value = Color(228, 217, 167, 255) },
            TextColorDim = { Value = Color(153, 153, 153, 153) },
        },
    }
    Hook = {
        Add = function(event, name, fn)
            if opts.hook_error then error(opts.hook_error) end
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(identifier, class, method, params, fn, kind)
            if opts.patch_error then error(opts.patch_error, 0) end
            world.patches[identifier] = { class = class, method = method, params = params, fn = fn, kind = kind }
        end,
        HookMethodType = { Before = "Before", After = "After" },
    }
    LuaUserData = {
        RegisterType = function(name)
            world.registered[#world.registered + 1] = name
            return { descriptor = name }
        end,
        MakeFieldAccessible = function(_, name) world.accessible[#world.accessible + 1] = name end,
        MakeMethodAccessible = function(_, name) world.accessible[#world.accessible + 1] = name end,
        MakePropertyAccessible = function(_, name) world.accessible[#world.accessible + 1] = name end,
        CreateEnumTable = function() return { Inherit = 0, No = 1, Yes = 2, FlowResistance = 3 } end,
        -- ConversationAction gives the dialog flag, Sprite and Rectangle their constructors; anything
        -- else is the callable event data type.
        CreateStatic = function(name)
            if name == "Barotrauma.ConversationAction" then return world.dialogs end
            if name == "Barotrauma.Sprite" then return setmetatable({}, { __call = new_art_sprite }) end
            if name == "Microsoft.Xna.Framework.Rectangle" then
                return setmetatable({}, {
                    __call = function(_, x, y, w, h) return { X = x, Y = y, Width = w, Height = h } end,
                })
            end
            return setmetatable({}, {
                __call = function(_, component, extra)
                    if opts.event_data_error then error(opts.event_data_error, 0) end
                    world.event_data_built = (world.event_data_built or 0) + 1
                    return { component = component, extra = extra }
                end,
            })
        end,
    }
    InputType = { PreviousFireMode = "PreviousFireMode", NextFireMode = "NextFireMode" }
    InvSlotType = { LeftHandProsthetic = 2048, RightHandProsthetic = 1024 }
    Networking = {
        CreateEntityEvent = function(entity, data)
            if world.event_error then error(world.event_error) end
            world.events[#world.events + 1] = { entity = entity, data = data }
        end,
        Receive = function(name, fn) world.net[name] = fn end,
    }
    TextManager = {
        ContainsTag = function(key) return text_of(world.texts, key) ~= nil end,
        Get = function(key)
            world.text_reads = world.text_reads + 1
            local own = text_of(world.texts, key)
            if own ~= nil then return { Value = own, Loaded = true } end
            local english = text_of(world.fallback_texts, key)
            if english ~= nil then return { Value = english, Loaded = false } end
            return { Value = "", Loaded = false }
        end,
    }
    -- SpriteEffects is left undefined: in game the LuaCs global is nil (LibClient.lua:25 makes it with
    -- CreateStatic, and the registrar never registers enums, DefaultLuaRegistrar.cs:78).
    SpriteEffects = nil
    PlayerInput = {
        MousePosition = { X = 500, Y = 400 },
        PrimaryMouseButtonClicked = function()
            world.input_calls = world.input_calls + 1
            return world.clicked
        end,
        DoubleClicked = function()
            world.input_calls = world.input_calls + 1
            return world.double
        end,
        -- Either Shift key held (client PlayerInput.cs:462-465); the tool wheel reads it.
        IsShiftDown = function() return world.shift == true end,
    }
    local player = new_character(1, "player")
    player.limbs = { limb(0, { amputable = false }), limb(3), limb(4) }
    local patient = new_character(2, "patient")
    patient.limbs = { limb(0, { amputable = false }), limb(3), limb(4) }
    world.player, world.patient = player, patient
    Character = { Controlled = player }
    world.saw = new_item("medicarm_bonesaw", true)
    world.saw.ApplyTreatment = function(user, target, chosen)
        world.applied[#world.applied + 1] = { user = user, target = target, limb = chosen }
    end
    local health = new_health(patient)
    health.selected = 3
    CharacterHealth = { OpenHealthWindow = health }
    Inventory = { SelectedSlot = slot_for(world.saw, player) }
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

local function load_mod()
    local chunk = assert(loadfile(init_path))
    chunk(mod_dir)
end

local function think(times)
    for _ = 1, times or 1 do
        for _, fn in pairs(world.hooks.think or {}) do fn(0.016) end
    end
end

-- One input step with a primary click; `double` is what DoubleClicked() reports in it.
local function click(double)
    world.clicked, world.double = true, double == true
    think()
    world.clicked, world.double = false, false
end

-- A genuine double-click where the mouse is: two clicks, the second a double-click.
local function double_click()
    click(false)
    click(true)
end

-- The utility arm's hooks and patches (upgrade step and auto hand), the arm light's hooks, the
-- weapon mount's hooks and patches (Lua/mount.lua), arm quality's (Lua/quality.lua), the arm in
-- front's (Lua/armdepth.lua), the flare launcher's (Lua/flare.lua) and the harness cap's (Lua/chest.lua),
-- registered by the same init.lua.
local UTILITY_PART = {
    ["ProstheticsPlus.think"] = true, ["ProstheticsPlus.itemCreated"] = true,
    ["ProstheticsPlus.roundStart"] = true, ["ProstheticsPlus.roundEnd"] = true,
    ["ProstheticsPlus.autoHandThink"] = true, ["ProstheticsPlus.autoHandRoundEnd"] = true,
    ["ProstheticsPlus.freeHands"] = true, ["ProstheticsPlus.picked"] = true,
    ["ProstheticsPlus.takeItem"] = true, ["ProstheticsPlus.putItem"] = true,
    ["ProstheticsPlus.armLightThink"] = true, ["ProstheticsPlus.armLightRoundEnd"] = true,
    ["ProstheticsPlus.armLightRoundStart"] = true,
    ["ProstheticsPlus.mountThink"] = true, ["ProstheticsPlus.mountItemCreated"] = true,
    ["ProstheticsPlus.mountRoundStart"] = true, ["ProstheticsPlus.mountCanPut"] = true,
    ["ProstheticsPlus.mountSellable"] = true,
    ["ProstheticsPlus.mountContained"] = true, ["ProstheticsPlus.mountRemoved"] = true,
    ["ProstheticsPlus.mountSetModeBefore"] = true, ["ProstheticsPlus.mountSetModeAfter"] = true,
    ["ProstheticsPlus.mountListBefore"] = true, ["ProstheticsPlus.mountListAfter"] = true,
    ["ProstheticsPlus.mountSlots"] = true,
    ["ProstheticsPlus.armDepthThink"] = true, ["ProstheticsPlus.armDepthRoundStart"] = true,
    ["ProstheticsPlus.armDepthRoundEnd"] = true, ["ProstheticsPlus.armDepthStop"] = true,
    ["ProstheticsPlus.armDepthHeld"] = true,
    ["ProstheticsPlus.qualityCanPut"] = true, ["ProstheticsPlus.qualitySellable"] = true,
    ["ProstheticsPlus.qualityContained"] = true, ["ProstheticsPlus.qualityRemoved"] = true,
    ["ProstheticsPlus.qualitySaveAndQuit"] = true, ["ProstheticsPlus.qualityUse"] = true,
    ["ProstheticsPlus.qualityItemCreated"] = true, ["ProstheticsPlus.qualityThink"] = true,
    ["ProstheticsPlus.qualityRoundStart"] = true, ["ProstheticsPlus.qualityRoundEnd"] = true,
    ["ProstheticsPlus.batteryContained"] = true, ["ProstheticsPlus.batteryRemoved"] = true,
    ["ProstheticsPlus.batteryHitBefore"] = true, ["ProstheticsPlus.batteryHitAfter"] = true,
    ["ProstheticsPlus.batteryUseBefore"] = true, ["ProstheticsPlus.batteryUseAfter"] = true,
    ["ProstheticsPlus.batteryThink"] = true, ["ProstheticsPlus.batteryRoundStart"] = true,
    ["ProstheticsPlus.batteryRoundEnd"] = true,
    ["ProstheticsPlus.flareThink"] = true, ["ProstheticsPlus.flareItemCreated"] = true,
    ["ProstheticsPlus.flareRoundStart"] = true, ["ProstheticsPlus.flareRoundEnd"] = true,
    ["ProstheticsPlus.chestThink"] = true, ["ProstheticsPlus.chestRoundStart"] = true,
    ["ProstheticsPlus.chestRoundEnd"] = true, ["ProstheticsPlus.chestStop"] = true,
    ["ProstheticsPlus.chestWearables"] = true, ["ProstheticsPlus.chestResetTalents"] = true,
}

local function hook_count(event)
    local n = 0
    for name in pairs(world.hooks[event] or {}) do
        if not UTILITY_PART[name] then n = n + 1 end
    end
    return n
end

-- The first registered patch identifier that is not the utility arm's, or nil.
local function other_patch()
    for identifier in pairs(world.patches) do
        if not UTILITY_PART[identifier] then return identifier end
    end
    return nil
end

local function logs_matching(pattern)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(pattern, 1, true) then n = n + 1 end
    end
    return n
end

local function test(name, fn)
    current = name
    reset_world()
    local ok, err = pcall(fn)
    print = real_print
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. name .. "] " .. tostring(err))
    end
end

-- Tests ---------------------------------------------------------------------------------------------

test("load on a client registers one think and says it is on", function()
    load_mod()
    -- The saw's think and the tool wheel's (armwheel.lua, tested below).
    eq("think hooks", hook_count("think"), 2)
    check("named hook", world.hooks.think["ProstheticsPlus.sawThink"] ~= nil)
    check("wheel hook", world.hooks.think["ArmWheel.think"] ~= nil)
    eq("on line", logs_matching("[ProstheticsPlus] arm saw surgery on (v1.0.0): "), 1)
    -- The weapon mount registers SwappableProsthetic at its install (Lua/mount.lua), and arm quality its
    -- three types (Lua/quality.lua), before the wheel does.
    eq("types registered", table.concat(world.registered, " "),
        "Barotrauma.SwappableProsthetic Barotrauma.RelatedItem Barotrauma.ContentXElement"
        .. " Barotrauma.Items.Components.RangedWeapon Barotrauma.Inventory+SlotReference Barotrauma.VisualSlot"
        .. " Barotrauma.SwappableProsthetic"
        .. " Barotrauma.ConversationAction")
    eq("one global table", type(ProstheticsPlus), "table")
end)

test("a double-click on the arm's saw applies it once to the selected limb", function()
    load_mod()
    double_click()
    eq("one application", #world.applied, 1)
    local call = world.applied[1] or {}
    check("user is the controlled character", call.user == world.player)
    check("patient is the window's character", call.target == world.patient)
    check("limb is the selected one", call.limb == world.patient.limbs[2])
    eq("selected limb, not the hovered one", (world.dropped[1] or {}).ignore, true)
    think(5)
    eq("still one after steps without a click", #world.applied, 1)
    double_click()
    eq("a second double-click applies again", #world.applied, 2)
    check("the saw is still the slot's item", Inventory.SelectedSlot.Item == world.saw)
    eq("still stuck in the hand", world.saw.IsStuckInHandSlot, true)
end)

test("a click elsewhere, then one click on the saw, applies nothing", function()
    load_mod()
    local on_saw = Inventory.SelectedSlot
    -- First click on a limb in the health window (no slot under the mouse).
    Inventory.SelectedSlot = nil
    click(false)
    -- Second click on the saw within the double-click time: the game reports a double-click.
    Inventory.SelectedSlot = on_saw
    click(true)
    eq("no application", #world.applied, 0)
    -- First click on another slot (the pouch of another arm), then the saw.
    Inventory.SelectedSlot = slot_for(new_item("medicarm_pouch", true), world.player)
    click(false)
    Inventory.SelectedSlot = on_saw
    click(true)
    eq("still none", #world.applied, 0)
    -- First click on another arm's saw, then this saw.
    Inventory.SelectedSlot = slot_for(new_item("medicarm_bonesaw", true), world.player)
    click(false)
    Inventory.SelectedSlot = on_saw
    click(true)
    eq("none across two saws", #world.applied, 0)
    eq("still on", ProstheticsPlus.Saw.enabled, true)
end)

test("two clicks on the saw across a change of patient apply nothing", function()
    load_mod()
    click(false)
    local other = new_character(3, "other patient")
    other.limbs = { limb(3) }
    local second = new_health(other)
    second.selected = 3
    CharacterHealth.OpenHealthWindow = second
    click(true)
    eq("no application for the first pair", #world.applied, 0)
    double_click()
    eq("a fresh double-click on the new patient applies", #world.applied, 1)
    check("to the new patient", (world.applied[1] or {}).target == other)
end)

test("a triple click applies once", function()
    load_mod()
    double_click()
    click(true)
    eq("one application", #world.applied, 1)
end)

test("closing the window between the clicks forgets the first", function()
    load_mod()
    local health = CharacterHealth.OpenHealthWindow
    click(false)
    CharacterHealth.OpenHealthWindow = nil
    think()
    CharacterHealth.OpenHealthWindow = health
    click(true)
    eq("no application", #world.applied, 0)
end)

test("surgery on yourself goes to your own selected limb", function()
    load_mod()
    local own = new_health(world.player)
    own.selected = 4
    CharacterHealth.OpenHealthWindow = own
    double_click()
    eq("one application", #world.applied, 1)
    check("patient is the player", (world.applied[1] or {}).target == world.player)
    check("limb 4", (world.applied[1] or {}).limb == world.player.limbs[3])
end)

test("nothing without the arm's saw in the hand", function()
    load_mod()
    -- Another mode: the pouch is the arm's tool in the hand.
    Inventory.SelectedSlot = slot_for(new_item("medicarm_pouch", true), world.player)
    double_click()
    -- The saw stowed inside the arm (not stuck in a hand).
    Inventory.SelectedSlot = slot_for(new_item("medicarm_bonesaw", false), world.player)
    double_click()
    -- A vanilla saw in the hand: vanilla handles that one.
    Inventory.SelectedSlot = slot_for(new_item("bonesaw", false), world.player)
    double_click()
    -- No slot under the mouse, or a sub-inventory slot.
    Inventory.SelectedSlot = nil
    double_click()
    local sub = slot_for(world.saw, world.player)
    sub.IsSubSlot = true
    Inventory.SelectedSlot = sub
    double_click()
    eq("no applications", #world.applied, 0)
    eq("nothing dropped on the window", #world.dropped, 0)
    eq("still on", ProstheticsPlus.Saw.enabled, true)
end)

test("nothing with the health window closed, and no input read", function()
    load_mod()
    CharacterHealth.OpenHealthWindow = nil
    double_click()
    think(3)
    eq("no applications", #world.applied, 0)
    eq("no input read", world.input_calls, 0)
    eq("no off line", logs_matching("off"), 0)
    eq("still on", ProstheticsPlus.Saw.enabled, true)
end)

test("nothing for a single click, or a double-click off the slot", function()
    load_mod()
    click(false)
    think(30)
    click(false)
    eq("two single clicks far apart", #world.applied, 0)
    Inventory.SelectedSlot = slot_for(world.saw, world.player, false)
    double_click()
    eq("no applications", #world.applied, 0)
end)

test("nothing with no limb or an invalid limb selected", function()
    load_mod()
    local health = CharacterHealth.OpenHealthWindow
    local limbs = world.patient.limbs
    health.selected = -1
    double_click()
    health.selected = 0 -- not amputable
    double_click()
    limbs[2].IsSevered = true
    health.selected = 3
    double_click()
    limbs[2].IsSevered, limbs[2].HiddenByProsthesis = false, true
    double_click()
    eq("no applications", #world.applied, 0)
    eq("no limb selected", world.warnings[1], "Warning.RequiresLimbSelection")
    eq("torso, not amputable", world.warnings[2], "Warning.RequiresLimbSelection")
    eq("severed limb", world.warnings[3], "Warning.NothingToAmputate")
    eq("limb hidden by a prosthesis", world.warnings[4], "Warning.NothingToAmputate")
    eq("four warnings", #world.warnings, 4)
end)

test("never for a character other than the controlled one", function()
    load_mod()
    Inventory.SelectedSlot = slot_for(world.saw, world.patient)
    double_click()
    Inventory.SelectedSlot = slot_for(world.saw, world.player)
    Character.Controlled = nil
    double_click()
    eq("still on without a controlled character", ProstheticsPlus.Saw.enabled, true)
    Character.Controlled = new_character(9, "someone else")
    double_click()
    eq("no applications", #world.applied, 0)
    eq("no off line", logs_matching("off"), 0)
end)

test("nothing for a double-click on an empty hand slot", function()
    load_mod()
    Inventory.SelectedSlot = slot_for(nil, world.player)
    double_click()
    eq("no applications", #world.applied, 0)
    eq("nothing dropped on the window", #world.dropped, 0)
    eq("still on", ProstheticsPlus.Saw.enabled, true)
    eq("no off line", logs_matching("off"), 0)
end)

test("nothing while paused or with the pause or settings menu open", function()
    load_mod()
    Game.Paused = true
    double_click()
    Game.Paused = false
    GUI.GUI.PauseMenuOpen = true
    double_click()
    GUI.GUI.PauseMenuOpen = false
    GUI.GUI.SettingsMenuOpen = true
    double_click()
    eq("no applications", #world.applied, 0)
    eq("no input read", world.input_calls, 0)
    eq("still on", ProstheticsPlus.Saw.enabled, true)
    eq("no off line", logs_matching("off"), 0)
    -- A click on the saw just before pausing does not pair with one just after.
    GUI.GUI.SettingsMenuOpen = false
    click(false)
    Game.Paused = true
    think()
    Game.Paused = false
    click(true)
    eq("no pair across a pause", #world.applied, 0)
    double_click()
    eq("applies once unpaused", #world.applied, 1)
end)

test("a throwing engine call turns the feature off with one log line", function()
    load_mod()
    Inventory.SelectedSlot = setmetatable({}, { __index = function() error("Cannot access field") end })
    click(false)
    eq("off line", logs_matching("[ProstheticsPlus] arm saw surgery off: "), 1)
    eq("off", ProstheticsPlus.Saw.enabled, false)
    Inventory.SelectedSlot = slot_for(world.saw, world.player)
    local calls = world.input_calls
    double_click()
    think(3)
    eq("nothing after it is off", #world.applied, 0)
    eq("no more input read", world.input_calls, calls)
    eq("still one log line", logs_matching("off"), 1)
end)

test("a failing registration turns it off at load", function()
    reset_world({ hook_error = "no such hook" })
    -- The upgrade step's own Hook.Add calls are not wrapped and raise last, after saw and wheel.
    pcall(load_mod)
    eq("no hooks", hook_count("think"), 0)
    eq("off line", logs_matching("[ProstheticsPlus] arm saw surgery off: "), 1)
    eq("no on line", logs_matching("surgery on"), 0)
end)

test("a dedicated server registers nothing", function()
    reset_world({ client = false })
    load_mod()
    eq("no hooks", hook_count("think"), 0)
    -- Only the weapon mount and arm quality register types there: their private members, made reachable at
    -- install.
    eq("no type but the weapon mount's and arm quality's", table.concat(world.registered, " "),
        "Barotrauma.SwappableProsthetic Barotrauma.RelatedItem Barotrauma.ContentXElement Barotrauma.Items.Components.RangedWeapon")
    eq("no on line", logs_matching("surgery on"), 0)
end)

test("a Lua reload does not double-register", function()
    load_mod()
    load_mod()
    eq("one think hook each for the saw and the wheel", hook_count("think"), 2)
    double_click()
    eq("one application per double-click", #world.applied, 1)
end)

-- Tool wheel (Lua/armwheel.lua) ---------------------------------------------------------------------
-- Stubs, with the shapes LuaCs/MoonSharp give them:
--   * Hook.Patch(identifier, class, method, parameterTypes, fn, kind) keeps one patch per identifier,
--     as LuaCs replaces a patch of the same identifier (LuaPatcherService.cs:683-722).
--   * An arm is an item whose Components list holds a SwappableProsthetic stub: Name, Mode, ForceMode,
--     linkedItems (its tools in mode order), requestedMode, Item and IsAnotherItemTakingFireModeInput().
--     Writing CurrentMode records the request and sets Mode, as SetMode does when the hand is free
--     (SwappableProsthetic.cs:37-47, 355-407); writing any other field stores it. An arm may carry
--     LightComponent stubs (Name, IsOn).
--   * A character wears an arm when character.slots[InvSlotType.LeftHandProsthetic or
--     RightHandProsthetic] holds it (Inventory.IsInLimbSlot). Key reads go through the shared world.hit
--     (one frame) and world.down (while held), indexed by InputType value.
--   * One frame (frame()) runs what one game update does for the wheel: for each worn arm with tools
--     (SwappableProsthetic.Update calls UpdateLocalControls only then, SwappableProsthetic.cs:121-139,
--     197), the wheel's Before-patch and then, unless it set PreventExecution, vanilla_controls; then
--     every think hook; then the wheel's After-patch on GUI.Draw; then the key-hit edges clear.
--   * vanilla_controls is a documented mirror of client SwappableProsthetic.cs:88-135: it returns
--     unless the wearer is the controlled character, not incapacitated, hands not locked, ForceMode -1
--     and tools known; with no other item taking the keys, the left arm's PreviousFireMode hit or the
--     right arm's NextFireMode hit makes the next mode (Mode + 1) mod (tools + 1); a multiplayer client
--     then sets requestedMode and counts one client event (world.vanilla_events), anything else sets
--     Mode (world.vanilla_sets). Not mirrored: the hotkey tooltip refresh (:105-122).
--   * Networking.CreateEntityEvent(entity, data) records the event; Item.ComponentStateEventData is the
--     callable LuaUserData.CreateStatic returns ({component, extra}).
--   * TextManager.Get(key) returns what the game's returns, as checked against the installed
--     Barotrauma.dll and LuaCs's MoonSharp: a LocalizedString whose Value is the text and Loaded true
--     when a loaded text has the key (case-insensitive), "" and false when none has it, and the
--     English text with Loaded false when only the English fallback has it (TagLString.cs:44-95).
--     It counts its calls.
--   * GUI.GUI.DrawString / DrawLine / DrawRectangle record what is drawn; GUI.GUI.Scale is the HUD
--     scale; GUI.Style holds the fonts and colours (GUIColor.Value is a Color). Sprite and Rectangle
--     come from LuaUserData.CreateStatic, as in game; the global SpriteEffects is nil, as in game.
--   * A tool's Prefab has InventoryIcon and Sprite stubs: SourceRect, Origin and Draw, which records
--     its arguments (world.draws) and counts icon draws.

local WHEEL_PATH = mod_dir .. "/Lua/armwheel.lua"
local SLOTS = { left = 2048, right = 1024 }
local KEYS = { left = "PreviousFireMode", right = "NextFireMode" }
local DT = 0.05
local ART = {
    disc = "Content/Items/Command/sonarBackground.png",
    ring = "Content/Items/Command/sonarOverlay.png",
    line = "Content/Items/Command/NavUI.png",
    ui = "Content/UI/UIAtlasGeneral.png",
    hands = "Content/UI/InventoryUIAtlas.png",
    icons = "Content/Items/InventoryIconAtlas.png",
    bag = "Content/UI/CommandUIAtlas.png",
}

local function new_sprite(w, h)
    local sprite = { SourceRect = { Width = w or 64, Height = h or 32 }, Origin = { X = 32, Y = 16 } }
    sprite.Draw = function(...)
        if world.icon_error then error(world.icon_error) end
        record_draw(sprite, ...)
        world.icon_draws = world.icon_draws + 1
    end
    return sprite
end

local function new_arm(id, tool_names, opts)
    opts = opts or {}
    local arm = new_item(id, false)
    arm.Prefab.InventoryIcon = new_sprite()
    local tools = {}
    for i, name in ipairs(tool_names) do
        local tool = new_item(name, false)
        tool.Name = name
        tool.Prefab.InventoryIcon = new_sprite()
        tool.Prefab.Sprite = new_sprite(112, 32)
        tools[i] = tool
    end
    local fields = {
        Name = "SwappableProsthetic", Mode = 0, ForceMode = -1, linkedItems = tools, requestedMode = 0,
        Item = arm,
    }
    fields.IsAnotherItemTakingFireModeInput = function() return world.another_item end
    local component = setmetatable({}, {
        __index = fields,
        __newindex = function(_, key, value)
            if key == "CurrentMode" then
                world.sets[#world.sets + 1] = { arm = arm, mode = value }
                fields.Mode = value
            else
                fields[key] = value
            end
        end,
    })
    arm.Components = { { Name = "Holdable" }, component }
    if opts.lights then
        arm.lights = { { Name = "LightComponent", IsOn = false }, { Name = "LightComponent", IsOn = false } }
        arm.Components[#arm.Components + 1] = arm.lights[1]
        arm.Components[#arm.Components + 1] = arm.lights[2]
    end
    arm.component = component
    arm.fields = fields
    arm.tools = tools
    return arm
end

local function wear(character, arm, side)
    character.slots[SLOTS[side]] = arm
end

local function vanilla_controls(component, wearer, side)
    local controlled = Character.Controlled
    if wearer == nil or controlled == nil or wearer.ID ~= controlled.ID then return end
    if wearer.IsIncapacitated or wearer.LockHands then return end
    if component.ForceMode > -1 or component.linkedItems == nil then return end
    local next_mode = component.Mode
    if not component.IsAnotherItemTakingFireModeInput() and wearer.IsKeyHit(KEYS[side]) then
        next_mode = next_mode + 1
    end
    next_mode = next_mode % (#component.linkedItems + 1)
    if next_mode == component.Mode then return end
    if Game.IsMultiplayer then
        component.requestedMode = next_mode
        world.vanilla_events = world.vanilla_events + 1
    else
        world.vanilla_sets[#world.vanilla_sets + 1] = { arm = component.Item, mode = next_mode }
        component.Item.fields.Mode = next_mode
    end
end

local function frame(delta)
    local characters = { world.player, world.patient }
    for _, extra in ipairs(world.characters or {}) do characters[#characters + 1] = extra end
    for _, character in ipairs(characters) do
        for _, side in ipairs({ "left", "right" }) do
            local arm = character.slots[SLOTS[side]]
            if arm ~= nil and #arm.component.linkedItems > 0 then
                local ptable = { wearer = character, currSlotType = side }
                local patch = world.patches["ArmWheel.updateLocalControls"]
                if patch then patch.fn(arm.component, ptable) end
                if ptable.PreventExecution == true then
                    world.prevented[#world.prevented + 1] = character
                else
                    vanilla_controls(arm.component, character, side)
                end
            end
        end
    end
    for _, fn in pairs(world.hooks.think or {}) do fn(delta or DT) end
    local draw = world.patches["ArmWheel.guiDraw"]
    if draw then draw.fn(nil, { cam = "camera", spriteBatch = "spriteBatch" }) end
    world.hit = {}
end

local function prevented_for(character)
    local n = 0
    for _, who in ipairs(world.prevented) do
        if who == character then n = n + 1 end
    end
    return n
end

local function press(side)
    world.down[KEYS[side]] = true
    world.hit[KEYS[side]] = true
    frame()
end

local function hold(seconds)
    local t = 0
    while t < seconds - 1e-9 do
        frame()
        t = t + DT
    end
end

local function release(side)
    world.down[KEYS[side]] = false
    frame()
end

local function tap(side)
    press(side)
    release(side)
end

local function mouse(x, y)
    PlayerInput.MousePosition = { X = x, Y = y }
end

-- Moves the cursor to the middle of slice k (0-based, clockwise from the top) of n, 80 px out from
-- where the wheel opened (500, 400).
local function aim(k, n)
    local angle = k * 2 * math.pi / n
    mouse(500 + 80 * math.sin(angle), 400 - 80 * math.cos(angle))
end

-- Opens the wheel on `side`: press, then hold past the threshold. Clears what was drawn before.
local function open_wheel(side)
    mouse(500, 400)
    press(side)
    hold(0.3)
    world.drawn, world.draws, world.lines, world.rects = {}, {}, 0, 0
    frame()
end

local function drawn_texts()
    local out = {}
    for _, entry in ipairs(world.drawn) do out[#out + 1] = entry.text end
    return table.concat(out, "|")
end

-- The open wheel's slice labels in order.
local function labels()
    local out = {}
    for _, entry in ipairs((ArmWheel.press or {}).entries or {}) do out[#out + 1] = entry.label end
    return table.concat(out, "|")
end

local function modes_set()
    local out = {}
    for _, entry in ipairs(world.sets) do out[#out + 1] = tostring(entry.mode) end
    return table.concat(out, ",")
end

-- The Draw calls of sprites of one art file (or, with `rect_x`, one source rectangle in it).
local function art_draws(file, rect_x)
    local out = {}
    for _, draw in ipairs(world.draws) do
        local sprite = draw.sprite
        if sprite.art and sprite.file == file and (rect_x == nil or (sprite.rect and sprite.rect.X == rect_x)) then
            out[#out + 1] = draw
        end
    end
    return out
end

-- The Draw calls of the tools' (not the game's UI) sprites.
local function icon_draws()
    local out = {}
    for _, draw in ipairs(world.draws) do
        if not draw.sprite.art then out[#out + 1] = draw end
    end
    return out
end

local function drawn_with(text)
    for _, entry in ipairs(world.drawn) do
        if entry.text == text then return entry end
    end
    return nil
end

local MEDIC_TOOLS = { "Medic Arm (Bone Saw)", "Medic Arm (Syringe Gun)", "Medic Arm (Medicine Pouch)" }
-- The wheel's labels for that arm when the mod's own text keys are not loaded (the stubs load none).
local MEDIC_LABELS = "Hand|" .. table.concat(MEDIC_TOOLS, "|")

-- A client in single player with the mod loaded, the health window closed and a three-tool arm on
-- the player's left arm.
local function wheel_world(opts)
    opts = opts or {}
    reset_world(opts)
    load_mod()
    CharacterHealth.OpenHealthWindow = nil
    world.prevented = {}
    world.arm = new_arm(opts.id or "medicarmprosthetic", opts.tools or MEDIC_TOOLS, opts)
    wear(world.player, world.arm, "left")
    world.logs = {}
    return world.arm
end

-- Loads armwheel.lua again, with its VERSION changed to `version` when given.
local function load_wheel(version)
    local file = assert(io.open(WHEEL_PATH, "rb"))
    local source = file:read("*a")
    file:close()
    if version then
        local replaced, count = source:gsub("local VERSION = 4\n", "local VERSION = " .. version .. "\n")
        assert(count == 1, "VERSION line not found")
        source = replaced
    end
    assert(load(source, "armwheel.lua"))()
end

test("the tool wheel loads on a client: patches, think, opened members, on line", function()
    load_mod()
    local controls = world.patches["ArmWheel.updateLocalControls"] or {}
    eq("controls class", controls.class, "Barotrauma.SwappableProsthetic")
    eq("controls method", controls.method, "UpdateLocalControls")
    eq("controls params", table.concat(controls.params or {}, ","), "Barotrauma.Character,Barotrauma.InvSlotType")
    eq("controls kind", controls.kind, "Before")
    local draw = world.patches["ArmWheel.guiDraw"] or {}
    eq("draw class", draw.class, "Barotrauma.GUI")
    eq("draw method", draw.method, "Draw")
    eq("draw params", table.concat(draw.params or {}, ","),
        "Barotrauma.Camera,Microsoft.Xna.Framework.Graphics.SpriteBatch")
    eq("draw kind", draw.kind, "After")
    check("think", world.hooks.think["ArmWheel.think"] ~= nil)
    -- The weapon mount's three members and arm quality's two private setters (opened at their installs),
    -- then the wheel's.
    eq("opened", table.concat(world.accessible, ","), "linkedItems,lastSlotType,RestrictLinkedItemHandSlots,"
        .. "MaxChargeTime,WeaponDamageModifier,linkedItems,requestedMode,IsAnotherItemTakingFireModeInput")
    eq("active", ArmWheel.active, true)
    eq("version 4", ArmWheel.VERSION, 4)
    eq("on line", logs_matching("[ArmWheel] tool wheel on (v4): "), 1)
    eq("it names the keys", logs_matching("hold it for a wheel, Shift + the key for the bare hand"), 1)
    eq("no art loaded at start", #world.art_made, 0)
end)

test("a tap cycles once to vanilla's next mode, on release", function()
    local arm = wheel_world()
    press("left")
    eq("nothing on key-down", #world.sets, 0)
    eq("vanilla skipped on key-down", #world.vanilla_sets, 0)
    release("left")
    eq("mode 1 on release", modes_set(), "1")
    eq("once", #world.sets, 1)
    check("for this arm", (world.sets[1] or {}).arm == arm)
    hold(0.5)
    eq("still once", #world.sets, 1)
    tap("left")
    tap("left")
    tap("left")
    eq("1, 2, 3, then back to the hand", modes_set(), "1,2,3,0")
    eq("vanilla never cycled as well", #world.vanilla_sets, 0)
    eq("a tap draws nothing and loads no art", #world.art_made + #world.drawn + #world.draws, 0)
end)

test("holding opens the wheel and nothing cycles", function()
    local arm = wheel_world()
    press("left")
    hold(0.15)
    eq("not open before the threshold", ArmWheel.press.open, false)
    eq("nothing drawn yet", #world.drawn + #world.draws, 0)
    hold(0.15)
    eq("open after it", ArmWheel.press.open, true)
    world.drawn, world.draws = {}, {}
    frame()
    -- The Medic Arm's own text keys are not loaded here, so the tools show their names.
    eq("one slice per mode", labels(), MEDIC_LABELS)
    eq("a hand icon and three tool icons", #icon_draws() + #art_draws(ART.hands), 4)
    eq("the ring's art drawn: band, ring, hub", #art_draws(ART.disc) + #art_draws(ART.ring), 3)
    eq("one divider per slice", #art_draws(ART.line), 4)
    eq("no mode set while held", #world.sets, 0)
    eq("vanilla did not cycle", #world.vanilla_sets, 0)
    eq("still mode 0", arm.component.Mode, 0)
end)

test("releasing on a slice requests that mode once, in single player", function()
    local arm = wheel_world()
    open_wheel("left")
    aim(2, 4)
    frame()
    eq("syringe gun highlighted", ArmWheel.press.highlighted, 3)
    release("left")
    eq("mode 2", modes_set(), "2")
    hold(0.5)
    eq("once", #world.sets, 1)
    eq("Mode", arm.component.Mode, 2)
    eq("no network event in single player", #world.events, 0)
    world.drawn, world.draws = {}, {}
    frame()
    eq("nothing drawn once closed", #world.drawn + #world.draws, 0)
end)

test("releasing in the centre changes nothing", function()
    wheel_world()
    open_wheel("left")
    aim(1, 4)
    frame()
    mouse(530, 380) -- back inside the hub (radius 46)
    frame()
    eq("nothing highlighted", ArmWheel.press.highlighted, nil)
    release("left")
    eq("no mode", #world.sets, 0)
    eq("no vanilla cycle", #world.vanilla_sets, 0)
    open_wheel("left") -- never moved the cursor
    release("left")
    eq("still none", #world.sets, 0)
    -- From a tool: a cancelled wheel must not put the tool away.
    local arm = wheel_world()
    arm.fields.Mode = 2
    open_wheel("left")
    aim(3, 4)
    frame()
    mouse(495, 405)
    release("left")
    eq("from mode 2: no request", #world.sets, 0)
    eq("from mode 2: still mode 2", arm.component.Mode, 2)
    open_wheel("left")
    release("left")
    eq("from mode 2, never moved: no request", #world.sets, 0)
    eq("from mode 2, never moved: still mode 2", arm.component.Mode, 2)
end)

test("the left key drives the left arm and the right key the right arm", function()
    local left = wheel_world()
    local right = new_arm("utilityarmprosthetic", { "Welder", "Cutter", "Wrench" })
    wear(world.player, right, "right")
    tap("right")
    eq("right arm to 1", right.component.Mode, 1)
    eq("left arm untouched", left.component.Mode, 0)
    tap("left")
    eq("left arm to 1", left.component.Mode, 1)
    eq("right arm still 1", right.component.Mode, 1)
    open_wheel("right")
    aim(3, 4)
    release("right")
    eq("right arm picked 3", right.component.Mode, 3)
    eq("left arm still 1", left.component.Mode, 1)
    eq("three requests", #world.sets, 3)
    -- An arm on the left ignores the right key, and the other way round.
    world.sets = {}
    local solo = wheel_world()
    tap("right")
    eq("right key, left arm: nothing", solo.component.Mode, 0)
    eq("no request", #world.sets, 0)
end)

test("an arm of any mod with a SwappableProsthetic works, any number of modes", function()
    local arm = wheel_world({ id = "somemod_customarm", tools = { "Claw", "Drill" } })
    tap("left")
    eq("tap", arm.component.Mode, 1)
    open_wheel("left")
    eq("hand and two tools", labels(), "Hand|Claw|Drill")
    aim(2, 3)
    release("left")
    eq("picked the drill", arm.component.Mode, 2)
end)

-- The Diver's Arm (Items/diverarm.xml), its first three tools (the bare hand makes four modes here), with its wheel
-- keys from the real Texts/English.xml.
test("the Diver's Arm's first three tools: the wheel lays out four modes and picks each", function()
    local names = { "Diver's Arm (Harpoon Gun)", "Diver's Arm (Diving Knife)", "Diver's Arm (Sonar)" }
    local arm = wheel_world({ id = "diverarmprosthetic", tools = names })
    open_wheel("left")
    eq("no keys: the tools' names", labels(), "Hand|" .. table.concat(names, "|"))
    release("left")
    local file = assert(io.open(mod_dir .. "/Texts/English.xml", "rb"))
    local texts = file:read("*a")
    file:close()
    for mode = 1, 3 do
        local key = "armwheel.diverarmprosthetic.mode" .. mode
        world.texts[key] = texts:match("<" .. key .. ">([^<]*)</" .. key .. ">")
    end
    open_wheel("left")
    eq("four slices, short names", labels(), "Hand|Harpoon Gun|Diving Knife|Sonar")
    release("left")
    for k = 3, 0, -1 do
        open_wheel("left")
        aim(k, 4)
        frame()
        release("left")
        eq("slice " .. k .. " picks mode " .. k, arm.component.Mode, k)
    end
end)

test("two to ten slices: each icon sits in its own slice and fits it", function()
    for count = 1, 8 do
        local names = {}
        for i = 1, count do names[i] = "Tool " .. i end
        local arm = wheel_world({ id = "ekmod_bigarm", tools = names, lights = count == 8 })
        local n = count + 1 + (count == 8 and 1 or 0)
        open_wheel("left")
        local entries = ArmWheel.press.entries
        eq(count .. " tools: slices", #entries, n)
        local step = 2 * math.pi / n
        local L = ArmWheel.LAYOUT
        check(count .. " tools: icon fits its slice", ArmWheel.press.slot <= L.icon_share * step * L.icon_radius + 1e-9)
        check(count .. " tools: icon fits between hub and ticks",
            ArmWheel.press.slot <= L.slice_outer - L.slice_inner)
        for i, entry in ipairs(entries) do
            eq(count .. " tools: icon " .. i .. " in its slice",
                ArmWheel.sector_at(entry.cx - 500, entry.cy - 400, n, ArmWheel.press.dead_zone), i)
        end
        for _, draw in ipairs(icon_draws()) do
            local rect = draw.sprite.SourceRect
            check(count .. " tools: drawn at the slot size",
                math.abs(math.max(rect.Width, rect.Height) * draw.scale - ArmWheel.press.slot) < 1e-6)
        end
        release("left")
        local order = {}
        for k = 1, count do order[#order + 1] = k end
        order[#order + 1] = 0
        for _, k in ipairs(order) do
            open_wheel("left")
            aim(k, n)
            release("left")
            eq(count .. " tools: picked mode " .. k, arm.component.Mode, k)
        end
        eq(count .. " tools: one request each", #world.sets, count + 1)
    end
end)

test("labels come from the arm's text keys, else the tool's name and Hand", function()
    wheel_world({ id = "somemod_customarm", tools = { "Claw", "Drill" } })
    world.texts["armwheel.somemod_customarm.mode1"] = "Big Claw"
    open_wheel("left")
    eq("key present, key absent", labels(), "Hand|Big Claw|Drill")
    local reads = world.text_reads
    hold(0.5)
    eq("looked up once, when the wheel opened", world.text_reads, reads)
    release("left")
    world.texts["armwheel.hand"] = "Fist"
    open_wheel("left")
    eq("armwheel.hand", labels(), "Fist|Big Claw|Drill")
    release("left")
    world.texts["ArmWheel.SomeMod_CustomArm.Mode0"] = "Grabber"
    open_wheel("left")
    eq("the arm's own mode 0 key wins, in any case", labels(), "Grabber|Big Claw|Drill")
    release("left")
end)

test("labels: the real return shapes of TextManager.Get", function()
    local arm = wheel_world()
    -- A missing key: Value "" and Loaded false, never the key itself.
    open_wheel("left")
    eq("no keys: the tools' names", labels(), MEDIC_LABELS)
    release("left")
    -- The Medic Arm's own keys, as in Texts/English.xml.
    world.texts["armwheel.medicarmprosthetic.mode1"] = "Bone Saw"
    world.texts["armwheel.medicarmprosthetic.mode2"] = "Syringe Gun"
    world.texts["armwheel.medicarmprosthetic.mode3"] = "Medicine Pouch"
    open_wheel("left")
    eq("short names", labels(), "Hand|Bone Saw|Syringe Gun|Medicine Pouch")
    release("left")
    -- Another language, with only the mod's English texts: Loaded is false but Value is English.
    world.fallback_texts, world.texts = world.texts, {}
    open_wheel("left")
    eq("the English fallback is used", labels(), "Hand|Bone Saw|Syringe Gun|Medicine Pouch")
    release("left")
    check("arm", arm ~= nil)
end)

test("the icon draw needs no SpriteEffects and passes six arguments", function()
    wheel_world()
    eq("SpriteEffects is nil, as in game", SpriteEffects, nil)
    open_wheel("left")
    eq("no icon problem logged", logs_matching("off:"), 0)
    eq("four icons", #icon_draws() + #art_draws(ART.hands), 4)
    for _, draw in ipairs(world.draws) do
        eq("six arguments (batch, position, colour, origin, rotation, scale)", draw.n, 6)
        eq("drawn on the frame's sprite batch", draw.batch, "spriteBatch")
    end
    eq("still on", ArmWheel.active, true)
end)

test("an icon falls back from the inventory icon to the sprite to the placeholder, slice by slice", function()
    local arm = wheel_world()
    arm.tools[1].Prefab.InventoryIcon = nil -- the saw: no inventory icon
    arm.tools[2].Prefab.InventoryIcon.draw_error = "ISpriteBatch" -- the gun: its icon throws
    arm.tools[3].Prefab.InventoryIcon = nil -- the pouch: no icon and a 1x1 sprite
    arm.tools[3].Prefab.Sprite = new_sprite(1, 1)
    open_wheel("left")
    local used = {}
    for _, draw in ipairs(icon_draws()) do used[draw.sprite] = true end
    check("the saw's sprite", used[arm.tools[1].Prefab.Sprite] == true)
    check("the gun's sprite after its icon failed", used[arm.tools[2].Prefab.Sprite] == true)
    eq("the gun's icon failed once and is not tried again", logs_matching("icon of Medic Arm (Syringe Gun) off"), 1)
    eq("the pouch: the placeholder icon, no text", #art_draws(ART.bag), 1)
    eq("no text in any slice", drawn_texts(), "Cancel|release to|keep mode")
    eq("the hand keeps its icon", #art_draws(ART.hands), 1)
    world.draws = {}
    frame()
    eq("the next frame: hand, saw sprite, gun sprite, placeholder",
        #icon_draws() + #art_draws(ART.hands) + #art_draws(ART.bag), 4)
    eq("still one problem line", logs_matching("off:"), 1)
    aim(1, 4)
    release("left")
    eq("picks", modes_set(), "1")
    eq("wheel still on", ArmWheel.active, true)
end)

test("the game's art: loaded once by path, cached, nothing while closed", function()
    wheel_world()
    eq("nothing before the first opening", #world.art_made, 0)
    open_wheel("left")
    local made = {}
    for _, sprite in ipairs(world.art_made) do
        local rect = sprite.rect and string.format("%d,%d,%d,%d", sprite.rect.X, sprite.rect.Y, sprite.rect.Width,
            sprite.rect.Height) or "whole"
        made[#made + 1] = sprite.file .. " " .. rect
    end
    table.sort(made)
    eq("the sprites", table.concat(made, "; "), table.concat({
        ART.line .. " 181,141,109,4",
        ART.disc .. " whole",
        ART.ring .. " whole",
        ART.icons .. " 704,320,64,64",
        ART.bag .. " 639,926,128,80",
        ART.hands .. " 634,0,128,128",
        ART.hands .. " 762,0,128,128",
        ART.ui .. " 508,898,121,120",
    }, "; "))
    release("left")
    open_wheel("left")
    release("left")
    eq("not loaded again", #world.art_made, 8)
    world.draws, world.drawn = {}, {}
    hold(0.5)
    eq("nothing drawn while closed", #world.draws + #world.drawn, 0)
end)

test("the hand slice shows the worn side's hand slot icon", function()
    wheel_world()
    open_wheel("left")
    eq("left", art_draws(ART.hands, 634)[1] ~= nil and art_draws(ART.hands, 762)[1] == nil, true)
    release("left")
    world.player.slots = {}
    wear(world.player, world.arm, "right")
    open_wheel("right")
    eq("right", art_draws(ART.hands, 762)[1] ~= nil and art_draws(ART.hands, 634)[1] == nil, true)
end)

test("the ring scales with the GUI scale, and so do the hub and the dead zone", function()
    for _, scale in ipairs({ 1, 2 }) do
        wheel_world({ gui_scale = scale })
        open_wheel("left")
        local disc = art_draws(ART.disc)
        local band, hub = disc[1] or {}, disc[2] or {}
        local L = ArmWheel.LAYOUT
        eq(scale .. ": band scale", band.scale and band.scale.X, L.disc_radius * scale / 492)
        eq(scale .. ": hub scale", hub.scale and hub.scale.X, L.hub_radius * scale / 492)
        local ring = art_draws(ART.ring)[1] or {}
        eq(scale .. ": ring scale", ring.scale and ring.scale.X, L.line_radius * scale / 429)
        eq(scale .. ": centred where the cursor was", band.pos and (band.pos.X .. "," .. band.pos.Y), "500,400")
        eq(scale .. ": dead zone", ArmWheel.press.dead_zone, L.hub_radius * scale)
        mouse(570, 400) -- 70 px out: on a slice at scale 1, inside the hub (92 px) at scale 2
        frame()
        eq(scale .. ": highlight", ArmWheel.press.highlighted, scale == 1 and 2 or nil)
        release("left")
    end
end)

-- The size the stub fonts give a drawn hub row (SubHeadingFont writes upper case).
local function row_size(entry)
    local name = entry.font and entry.font.name
    local width = name == "SubHeadingFont" and 9 or 6
    return #entry.text * width, width * 2
end

-- True when every string drawn this frame lies inside the hub's inner circle: no text in the slices.
local function all_text_in_hub()
    local L = ArmWheel.LAYOUT
    local s = ArmWheel.press.scale
    local radius = (L.hub_radius - L.hub_inset) * s
    for _, entry in ipairs(world.drawn) do
        local w, h = row_size(entry)
        local x0, y0 = entry.pos.X - ArmWheel.press.x, entry.pos.Y - ArmWheel.press.y
        for _, corner in ipairs({ { x0, y0 }, { x0 + w, y0 }, { x0, y0 + h }, { x0 + w, y0 + h } }) do
            if corner[1] * corner[1] + corner[2] * corner[2] > radius * radius + 1e-6 then return false, entry.text end
        end
        if math.abs(x0 + w / 2) > 1e-6 then return false, entry.text .. " (not centred)" end
    end
    return #world.drawn > 0, "nothing drawn"
end

test("the hub: Cancel in the centre, the highlighted name in the heading font, a short hint", function()
    local arm = wheel_world()
    arm.fields.Mode = 2
    world.texts["armwheel.medicarmprosthetic.mode1"] = "Bone Saw"
    open_wheel("left")
    local cancel = drawn_with("Cancel")
    check("Cancel in the centre", cancel ~= nil)
    eq("in the heading font", cancel and cancel.font and cancel.font.name, "SubHeadingFont")
    eq("in the dim text colour", cancel and cancel.color.R, 153)
    eq("its own background transparent (DrawString skips it), as a Color", cancel and cancel.back and cancel.back.A, 0)
    -- "release to keep mode" (120 px in the stub's small font) is wider than the hub at its height: two rows.
    eq("the fixed hint, wrapped to fit", drawn_texts(), "Cancel|release to|keep mode")
    local keep = drawn_with("keep mode")
    eq("hint in the small font", keep and keep.font and keep.font.name, "SmallFont")
    check("inside the hub", all_text_in_hub())
    aim(1, 4)
    frame()
    world.drawn = {}
    frame()
    eq("the highlighted name and the pick hint only", drawn_texts(), "Bone Saw|release to select")
    local name = drawn_with("Bone Saw")
    eq("in the game's green", name and (name.color.R .. "," .. name.color.G .. "," .. name.color.B), "154,213,163")
    eq("in the heading font, on one line", name and name.font.name, "SubHeadingFont")
    eq("centred (measured by the font: 9 px per upper-case character)", name and name.pos.X, 500 - #"Bone Saw" * 9 / 2)
    local ok, what = all_text_in_hub()
    check("inside the hub", ok, what)
    eq("no plates: nothing drawn with DrawRectangle", world.rects, 0)
end)

test("a long name fits inside the hub at 2, 4 and 9 slices", function()
    for _, count in ipairs({ 1, 3, 8 }) do
        local names = { "Advanced Syringe Gun" }
        for i = 2, count do names[i] = "Tool " .. i end
        wheel_world({ id = "ekmod_longarm", tools = names })
        local n = count + 1
        open_wheel("left")
        aim(1, n)
        frame()
        world.drawn = {}
        frame()
        eq(n .. " slices: two rows in the heading font, then the hint", drawn_texts(),
            "Advanced|Syringe Gun|release to select")
        eq(n .. " slices: heading font", (drawn_with("Syringe Gun") or { font = {} }).font.name, "SubHeadingFont")
        local ok, what = all_text_in_hub()
        check(n .. " slices: every row inside the hub", ok, what)
        release("left")
    end
end)

test("a name too long for two heading rows moves to the small font, then is cut short", function()
    wheel_world({ id = "ekmod_longarm", tools = { "Extraordinarily Long Tool Name", "Supercalifragilisticexpialidocious" } })
    open_wheel("left")
    aim(1, 3)
    frame()
    world.drawn = {}
    frame()
    local first = world.drawn[1] or { font = {} }
    eq("small font", first.font.name, "SmallFont")
    local ok, what = all_text_in_hub()
    check("inside the hub", ok, what)
    aim(2, 3)
    frame()
    world.drawn = {}
    frame()
    local cut = world.drawn[1] or { text = "" }
    check("one unbreakable long word is cut short with an ellipsis", cut.text:sub(-3) == "...")
    ok, what = all_text_in_hub()
    check("inside the hub", ok, what)
end)

test("no text inside the slices: a hub at 2, 4 and 10 slices, a light and a tool with no icon", function()
    for _, count in ipairs({ 1, 3, 8 }) do
        local names = {}
        for i = 1, count do names[i] = "Tool " .. i end
        local arm = wheel_world({ id = "ekmod_bigarm", tools = names, lights = count == 8 })
        arm.tools[1].Prefab.InventoryIcon, arm.tools[1].Prefab.Sprite = nil, nil
        open_wheel("left")
        for k = 0, #ArmWheel.press.entries - 1 do
            aim(k, #ArmWheel.press.entries)
            frame()
            world.drawn = {}
            frame()
            local ok, what = all_text_in_hub()
            check(count .. " tools, slice " .. k .. ": text only in the hub", ok, what)
        end
        mouse(500, 400)
        frame()
        world.drawn, world.draws = {}, {}
        frame()
        check(count .. " tools, centre: text only in the hub", (all_text_in_hub()))
        eq(count .. " tools: the toolless slice shows the placeholder", #art_draws(ART.bag), 1)
        release("left")
    end
end)

test("the current mode is marked on the rim and the highlighted slice glows", function()
    local arm = wheel_world()
    arm.fields.Mode = 2
    open_wheel("left")
    aim(1, 4)
    frame()
    world.draws = {}
    frame()
    local glows = art_draws(ART.ui)
    -- dim, highlight, pip
    eq("three glows", #glows, 3)
    local L = ArmWheel.LAYOUT
    local pip = glows[3] or { pos = { X = 0, Y = 0 } }
    local px, py = 500 + L.pip_radius * math.sin(math.pi), 400 - L.pip_radius * math.cos(math.pi)
    check("the pip at mode 2's angle (the bottom of a four-slice wheel)",
        math.abs(pip.pos.X - px) < 1e-6 and math.abs(pip.pos.Y - py) < 1e-6)
    eq("the pip in the game's green", pip.tint and pip.tint.G, 213)
    local glow = glows[2] or { pos = {} }
    local entry = ArmWheel.press.entries[2]
    check("the highlight glow behind the bone saw's icon", glow.pos.X == entry.cx and glow.pos.Y == entry.cy)
end)

test("art that does not load is drawn plainly; the wheel works", function()
    wheel_world()
    for _, file in pairs(ART) do world.missing_art[file] = true end
    open_wheel("left")
    eq("a line for each piece that did not load", logs_matching("did not load, drawing that part plainly"), 8)
    eq("no art drawn", #world.draws - #icon_draws(), 0)
    check("band, ring, hub and the hand's ring drawn with lines", world.lines >= 4 * 48 + 4)
    eq("no text in the hand's slice: only the hub's", drawn_texts(), "Cancel|release to|keep mode")
    eq("the textureless sprites were removed", world.art_removed, 8)
    aim(2, 4)
    release("left")
    eq("picks", modes_set(), "2")
    eq("still on", ArmWheel.active, true)
end)

test("art whose draw throws is drawn plainly from then on", function()
    wheel_world()
    open_wheel("left")
    release("left")
    for _, sprite in ipairs(world.art_made) do
        if sprite.file == ART.ring then sprite.draw_error = "no texture" end
    end
    open_wheel("left")
    eq("one line", logs_matching("game art ring off: no texture"), 1)
    world.draws, world.lines = {}, 0
    frame()
    eq("not drawn again", #art_draws(ART.ring), 0)
    check("a circle instead", world.lines >= 48)
    eq("still on", ArmWheel.active, true)
end)

local NOT_TO_ACT = {
    { "paused", function() Game.Paused = true end, true },
    { "pause menu", function() GUI.GUI.PauseMenuOpen = true end, true },
    { "settings menu", function() GUI.GUI.SettingsMenuOpen = true end, true },
    { "text box focused", function() GUI.GUI.KeyboardDispatcher.Subscriber = {} end, true },
    { "health window", function() CharacterHealth.OpenHealthWindow = new_health(world.patient) end, true },
    { "stunned", function() world.player.Stun = 2 end, true },
    -- In game a dead character is also incapacitated; IsDead alone tests the wheel's own check, and the
    -- mirror (gated on IsIncapacitated only) then cycles.
    { "dead", function() world.player.IsDead = true end, true },
    -- The game resets the keys for these (client Character.cs:297-309); the mirror does not.
    { "console or other input-blocking menu", function() GUI.GUI.InputBlockingMenuOpen = true end, true },
    { "controls disabled", function() Character.DisableControls = true end, true },
    { "event dialog", function() world.dialogs.IsDialogOpen = true end, true },
    { "unconscious", function() world.player.IsIncapacitated = true end, false },
    { "hands locked", function() world.player.LockHands = true end, false },
}

test("when not to act: the wheel leaves the key to vanilla", function()
    for _, case in ipairs(NOT_TO_ACT) do
        local name, apply, vanilla_cycles = case[1], case[2], case[3]
        local arm = wheel_world()
        apply()
        press("left")
        eq(name .. ": no press", ArmWheel.press, nil)
        hold(0.5)
        release("left")
        eq(name .. ": the wheel set nothing", #world.sets, 0)
        eq(name .. ": nothing drawn", #world.drawn + #world.draws, 0)
        eq(name .. ": vanilla as without the wheel", #world.vanilla_sets, vanilla_cycles and 1 or 0)
        eq(name .. ": still on", ArmWheel.active, true)
        eq(name .. ": vanilla never skipped", prevented_for(world.player), 0)
        check(name .. ": arm", arm ~= nil)
    end
end)

test("when not to act: no controlled character, a bot or another player's arm", function()
    wheel_world()
    Character.Controlled = nil
    tap("left")
    eq("no controlled character: nothing", #world.sets + #world.vanilla_sets, 0)
    eq("no press", ArmWheel.press, nil)
    eq("no controlled character: still on", ArmWheel.active, true)
    local arm = wheel_world()
    world.player.slots = {}
    local other = new_character(7, "bot")
    world.characters = { other }
    wear(other, arm, "left")
    tap("left")
    open_wheel("left")
    release("left")
    eq("another character's arm: nothing", #world.sets + #world.vanilla_sets, 0)
    eq("never a press", ArmWheel.press, nil)
    eq("vanilla never skipped for it", prevented_for(other), 0)
    eq("still on", ArmWheel.active, true)
    eq("request_mode refuses it", ArmWheel.request_mode(arm, 1), false)
    world.characters = nil
end)

test("a condition arising during a press cancels it", function()
    for _, case in ipairs(NOT_TO_ACT) do
        local name, apply = case[1], case[2]
        wheel_world()
        press("left")
        apply()
        -- Menus and text boxes reset the keys: the key looks released.
        world.down = {}
        frame()
        eq(name .. ": short press cancelled", #world.sets, 0)
        eq(name .. ": no press left", ArmWheel.press, nil)
        wheel_world()
        open_wheel("left")
        aim(1, 4)
        frame()
        apply()
        release("left")
        eq(name .. ": open wheel cancelled, no pick", #world.sets, 0)
    end
    -- Taking the arm off during a press cancels it too.
    wheel_world()
    press("left")
    world.player.slots = {}
    release("left")
    eq("arm taken off: nothing", #world.sets, 0)
end)

test("vanilla's own gates: forced mode or another item on the keys", function()
    local arm = wheel_world()
    arm.fields.ForceMode = 1
    tap("left")
    eq("forced mode: no press", ArmWheel.press, nil)
    eq("forced mode: nothing", #world.sets + #world.vanilla_sets, 0)
    arm.fields.ForceMode = -1
    world.another_item = true
    open_wheel("left")
    release("left")
    eq("another item on the keys: nothing", #world.sets + #world.vanilla_sets, 0)
    eq("nothing drawn", #world.drawn + #world.draws, 0)
end)

test("the light slice flips the arm's lights in single player", function()
    local arm = wheel_world({ lights = true })
    open_wheel("left")
    eq("light slice last", labels(), MEDIC_LABELS .. "|Light: off")
    local icon = art_draws(ART.icons, 704)[1] or {}
    check("the flashlight's icon, dimmed while off", icon.tint ~= nil and icon.tint.A < 255 and icon.tint.R == icon.tint.G)
    check("its name not in its slice", drawn_with("Light: off") == nil)
    aim(4, 5)
    frame()
    check("its name in the hub when highlighted", drawn_with("Light: off") ~= nil)
    aim(4, 5)
    release("left")
    eq("both lights on", tostring(arm.lights[1].IsOn) .. tostring(arm.lights[2].IsOn), "truetrue")
    eq("no mode change", #world.sets, 0)
    world.texts["armwheel.light.on"] = "Lamp lit"
    open_wheel("left")
    eq("shows on, from its text key", labels(), MEDIC_LABELS .. "|Lamp lit")
    icon = art_draws(ART.icons, 704)[1] or {}
    eq("in the game's green while on", icon.tint and (icon.tint.R .. "," .. icon.tint.G .. "," .. icon.tint.B), "154,213,163")
    aim(4, 5)
    release("left")
    eq("both off", tostring(arm.lights[1].IsOn) .. tostring(arm.lights[2].IsOn), "falsefalse")
    -- No light slice for an arm without lights.
    wheel_world()
    open_wheel("left")
    eq("no lights, no slice", labels(), MEDIC_LABELS)
end)

-- Light providers (version 3) ------------------------------------------------------------------------

-- Version 2, byte for byte (tests/lua/armwheel_v2.lua: armwheel.lua at version 2).
local WHEEL_V2_PATH = mod_dir .. "/../tests/lua/armwheel_v2.lua"

local function load_wheel_v2()
    assert(loadfile(WHEEL_V2_PATH))()
end

-- A provider that answers for `arm` only, with on/hint from `state`, and records its toggles.
local function test_provider(arm, state)
    local provider = { toggles = 0, asked = 0 }
    provider.state = function(item)
        provider.asked = provider.asked + 1
        if item ~= arm then return nil end
        return state.on, state.hint
    end
    provider.toggle = function(item)
        check("toggled for its arm", item == arm)
        provider.toggles = provider.toggles + 1
        state.on = not state.on
    end
    return provider
end

test("a light provider gets the slice and the toggle, and the arm's own lights are left alone", function()
    local arm = wheel_world({ lights = true })
    local state = { on = false }
    local provider = test_provider(arm, state)
    eq("registered", ArmWheel.add_light_provider("test", provider), true)
    open_wheel("left")
    eq("light slice last", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("the provider toggled", provider.toggles, 1)
    eq("the arm's own lights untouched", tostring(arm.lights[1].IsOn) .. tostring(arm.lights[2].IsOn), "falsefalse")
    eq("no mode change", #world.sets, 0)
    open_wheel("left")
    eq("now on", labels(), MEDIC_LABELS .. "|Light: on")
    local icon = art_draws(ART.icons, 704)[1] or {}
    eq("in the game's green while on", icon.tint and (icon.tint.R .. "," .. icon.tint.G .. "," .. icon.tint.B), "154,213,163")
    release("left")
end)

test("a provider's hint dims the slice and replaces the pick hint in the hub", function()
    local arm = wheel_world()
    ArmWheel.add_light_provider("test", test_provider(arm, { on = true, hint = "no battery" }))
    open_wheel("left")
    eq("on, with its slice", labels(), MEDIC_LABELS .. "|Light: on")
    local icon = art_draws(ART.icons, 704)[1] or {}
    check("dimmed although on", icon.tint ~= nil and icon.tint.A < 255 and icon.tint.R == icon.tint.G)
    aim(4, 5)
    world.drawn = {}
    frame()
    eq("the hint in the hub", drawn_texts(), "Light: on|no battery")
    release("left")
end)

test("a provider gets the slice on a multiplayer client too; own lights still do not", function()
    local arm = wheel_world({ lights = true, multiplayer = true })
    local provider = test_provider(arm, { on = false })
    ArmWheel.add_light_provider("test", provider)
    open_wheel("left")
    eq("light slice in multiplayer", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("the provider toggled", provider.toggles, 1)
    eq("no mode event", #world.events, 0)
    ArmWheel.light_providers.test = nil
    open_wheel("left")
    eq("no provider: no slice in multiplayer, as in version 2", labels(), MEDIC_LABELS)
    release("left")
    eq("lights untouched", arm.lights[1].IsOn, false)
end)

test("a provider that answers nil leaves an arm-owned light its version-2 slice", function()
    local arm = wheel_world({ lights = true })
    local provider = test_provider({}, { on = true })
    ArmWheel.add_light_provider("test", provider)
    open_wheel("left")
    eq("the arm's own light slice", labels(), MEDIC_LABELS .. "|Light: off")
    check("the provider was asked", provider.asked > 0)
    aim(4, 5)
    release("left")
    eq("both lights on", tostring(arm.lights[1].IsOn) .. tostring(arm.lights[2].IsOn), "truetrue")
    eq("the provider not toggled", provider.toggles, 0)
end)

test("providers are asked in name order and the first that answers wins", function()
    local arm = wheel_world()
    local late = test_provider(arm, { on = true })
    local early = test_provider(arm, { on = false })
    ArmWheel.add_light_provider("zeta", late)
    ArmWheel.add_light_provider("alpha", early)
    open_wheel("left")
    eq("alpha's state", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("alpha toggled", early.toggles, 1)
    eq("zeta not", late.toggles, 0)
end)

test("a raising provider is skipped with one line; the wheel stays on", function()
    local arm = wheel_world()
    ArmWheel.add_light_provider("broken", { state = function() error("state boom", 0) end, toggle = function() end })
    ArmWheel.add_light_provider("good", test_provider(arm, { on = false }))
    open_wheel("left")
    eq("the good provider's slice", labels(), MEDIC_LABELS .. "|Light: off")
    release("left")
    open_wheel("left")
    release("left")
    eq("one line", logs_matching("[ArmWheel] light provider broken skipped: state boom"), 1)
    eq("still on", ArmWheel.active, true)
    ArmWheel.light_providers.good = { state = function() return false end, toggle = function() error("toggle boom", 0) end }
    open_wheel("left")
    aim(4, 5)
    release("left")
    eq("a toggle error: one line", logs_matching("[ArmWheel] light provider good toggle failed: toggle boom"), 1)
    eq("still on after it", ArmWheel.active, true)
end)

test("add_light_provider refuses what is not a name and a provider with both functions", function()
    wheel_world()
    eq("no name", ArmWheel.add_light_provider(nil, { state = print, toggle = print }), false)
    eq("no table", ArmWheel.add_light_provider("x", print), false)
    eq("no toggle", ArmWheel.add_light_provider("x", { state = print }), false)
    eq("no state", ArmWheel.add_light_provider("x", { toggle = print }), false)
    eq("nothing registered", ArmWheel.light_providers.x, nil)
end)

test("load order: version 2 loaded after version 4 steps aside; the provider stays", function()
    local arm = wheel_world()
    local v4 = ArmWheel
    local provider = test_provider(arm, { on = false })
    ArmWheel.add_light_provider("test", provider)
    load_wheel_v2()
    check("still version 4", ArmWheel == v4 and ArmWheel.VERSION == 4)
    open_wheel("left")
    eq("the provider's slice", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("toggled", provider.toggles, 1)
end)

test("load order: version 4 loaded after version 2 replaces it; a provider then works", function()
    reset_world()
    CharacterHealth.OpenHealthWindow = nil
    world.prevented = {}
    load_wheel_v2() -- another mod's copy, loaded first
    local v2 = ArmWheel
    eq("version 2 first", v2.VERSION, 2)
    eq("version 2 has no providers", v2.add_light_provider, nil)
    world.arm = new_arm("medicarmprosthetic", MEDIC_TOOLS, { lights = true })
    wear(world.player, world.arm, "left")
    load_mod() -- this mod: version 4 replaces it, then the arm light registers its provider
    check("replaced", ArmWheel ~= v2 and ArmWheel.VERSION == 4)
    eq("the old copy is off", v2.active, false)
    check("the arm light's provider registered", ArmWheel.light_providers.ProstheticsPlus ~= nil)
    local provider = test_provider(world.arm, { on = false })
    ArmWheel.add_light_provider("a-test", provider)
    open_wheel("left")
    eq("the provider's slice", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("toggled", provider.toggles, 1)
    eq("the arm's own lights untouched", world.arm.lights[1].IsOn, false)
end)

test("an arm-owned light still gets its slice and flip after version 2 is replaced", function()
    reset_world()
    CharacterHealth.OpenHealthWindow = nil
    world.prevented = {}
    load_wheel_v2()
    load_mod()
    world.arm = new_arm("ekmod_bigarm", MEDIC_TOOLS, { lights = true })
    wear(world.player, world.arm, "left")
    open_wheel("left")
    eq("its own light slice", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("both lights on", tostring(world.arm.lights[1].IsOn) .. tostring(world.arm.lights[2].IsOn), "truetrue")
end)

-- Version 3, byte for byte (tests/lua/armwheel_v3.lua: armwheel.lua at version 3).
local WHEEL_V3_PATH = mod_dir .. "/../tests/lua/armwheel_v3.lua"

local function load_wheel_v3()
    assert(loadfile(WHEEL_V3_PATH))()
end

test("load order: version 3 loaded after version 4 steps aside; the providers and Shift stay", function()
    local arm = wheel_world()
    local v4 = ArmWheel
    local patches = {}
    for id, patch in pairs(world.patches) do patches[id] = patch.fn end
    local wheel_think = world.hooks.think["ArmWheel.think"]
    local provider = test_provider(arm, { on = false })
    ArmWheel.add_light_provider("test", provider)
    load_wheel_v3()
    check("still version 4", ArmWheel == v4 and ArmWheel.VERSION == 4)
    eq("still active", v4.active, true)
    for id, fn in pairs(patches) do check("patch " .. id .. " kept", world.patches[id].fn == fn) end
    check("think kept", world.hooks.think["ArmWheel.think"] == wheel_think)
    eq("no second on line", logs_matching("tool wheel on"), 0)
    check("the provider kept", ArmWheel.light_providers.test == provider)
    arm.fields.Mode = 2
    world.shift = true
    press("left")
    eq("Shift still gives the bare hand", modes_set(), "0")
    release("left")
    world.shift = false
    open_wheel("left")
    eq("the provider's slice", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("toggled", provider.toggles, 1)
end)

test("load order: version 4 loaded after version 3 replaces it; the providers carry over", function()
    reset_world()
    CharacterHealth.OpenHealthWindow = nil
    world.prevented = {}
    load_wheel_v3() -- another mod's copy, loaded first
    local v3 = ArmWheel
    eq("version 3 first", v3.VERSION, 3)
    world.arm = new_arm("medicarmprosthetic", MEDIC_TOOLS)
    wear(world.player, world.arm, "left")
    local provider = test_provider(world.arm, { on = false })
    eq("version 3 takes a provider", v3.add_light_provider("other-mod", provider), true)
    local old_controls = world.patches["ArmWheel.updateLocalControls"].fn
    local old_draw = world.patches["ArmWheel.guiDraw"].fn
    local old_think = world.hooks.think["ArmWheel.think"]
    press("left") -- the old copy holds a press when the new one arrives
    check("the old copy took the press", v3.press ~= nil)
    load_mod() -- this mod: version 4 replaces it, then the arm light registers its provider
    check("replaced", ArmWheel ~= v3 and ArmWheel.VERSION == 4)
    eq("the old copy is off", v3.active, false)
    eq("its press dropped", v3.press, nil)
    check("controls patch replaced", world.patches["ArmWheel.updateLocalControls"].fn ~= old_controls)
    check("draw patch replaced", world.patches["ArmWheel.guiDraw"].fn ~= old_draw)
    check("think replaced", world.hooks.think["ArmWheel.think"] ~= old_think)
    eq("on line", logs_matching("[ArmWheel] tool wheel on (v4): "), 1)
    check("the old copy's providers kept", ArmWheel.light_providers == v3.light_providers
        and ArmWheel.light_providers["other-mod"] == provider)
    release("left")
    eq("the dropped press set nothing", #world.sets, 0)
    world.arm.fields.Mode = 3
    world.shift = true
    press("left")
    eq("Shift gives the bare hand through the new copy", modes_set(), "0")
    release("left")
    world.shift = false
    open_wheel("left")
    eq("the provider's slice", labels(), MEDIC_LABELS .. "|Light: off")
    aim(4, 5)
    release("left")
    eq("toggled", provider.toggles, 1)
end)

-- Shift + the mode key (version 4) --------------------------------------------------------------------

test("Shift + the mode key puts the tool away at once: no tap, no wheel", function()
    local arm = wheel_world()
    arm.fields.Mode = 2
    world.shift = true
    press("left")
    eq("the bare hand on the key-down frame", modes_set(), "0")
    check("for this arm", (world.sets[1] or {}).arm == arm)
    eq("vanilla skipped on that frame", #world.vanilla_sets, 0)
    eq("skipped once", prevented_for(world.player), 1)
    eq("no press", ArmWheel.press, nil)
    hold(0.5)
    eq("holding opens no wheel", #world.art_made + #world.drawn + #world.draws, 0)
    world.shift = false
    release("left")
    eq("the release neither cycles nor picks", modes_set(), "0")
    eq("vanilla never cycled", #world.vanilla_sets, 0)
    tap("left")
    eq("without Shift a tap cycles as in version 3", modes_set(), "0,1")
end)

test("Shift on the right arm's key, and Shift pressed only after the key went down", function()
    local arm = wheel_world()
    world.player.slots = {}
    wear(world.player, arm, "right")
    arm.fields.Mode = 3
    world.shift = true
    press("right")
    eq("the right arm's key: the bare hand", modes_set(), "0")
    world.shift = false
    release("right")
    press("right")
    world.shift = true -- too late: the press has started
    hold(0.1)
    release("right")
    eq("a tap, as in version 3", modes_set(), "0,1")
    world.shift = false
end)

test("Shift at the bare hand changes nothing; vanilla's cycle is still skipped", function()
    local arm = wheel_world()
    world.shift = true
    press("left")
    eq("no request", #world.sets, 0)
    eq("vanilla skipped", #world.vanilla_sets, 0)
    eq("skipped once", prevented_for(world.player), 1)
    eq("no press", ArmWheel.press, nil)
    release("left")
    eq("still nothing", #world.sets + #world.vanilla_sets, 0)
    eq("still the bare hand", arm.component.Mode, 0)
end)

test("Shift + the mode key keeps version 3's gates", function()
    local arm = wheel_world()
    arm.fields.Mode = 2
    world.shift = true
    CharacterHealth.OpenHealthWindow = new_health(world.patient)
    press("left")
    release("left")
    eq("health window open: the wheel sets nothing", #world.sets, 0)
    eq("and leaves the key to vanilla", #world.vanilla_sets, 1)
    CharacterHealth.OpenHealthWindow = nil
    world.player.IsIncapacitated = true
    tap("left")
    eq("incapacitated: nothing", #world.sets, 0)
    world.player.IsIncapacitated = false
    arm.fields.ForceMode = 1
    tap("left")
    eq("forced mode: nothing", #world.sets, 0)
    arm.fields.ForceMode = -1
    world.another_item = true
    tap("left")
    eq("another item takes the keys: nothing", #world.sets, 0)
    world.another_item = false
    Character.Controlled = world.patient
    tap("left")
    eq("not the controlled character's arm: nothing", #world.sets, 0)
    Character.Controlled = world.player
    tap("left")
    eq("then the bare hand", modes_set(), "0")
    world.shift = false
end)

test("Shift + the mode key on a multiplayer client asks the server for the bare hand", function()
    local arm = wheel_world({ multiplayer = true })
    arm.fields.Mode = 2
    arm.fields.requestedMode = 2
    world.shift = true
    press("left")
    eq("requestedMode", arm.component.requestedMode, 0)
    eq("one event", #world.events, 1)
    check("on the arm", (world.events[1] or {}).entity == arm)
    eq("CurrentMode not used", #world.sets, 0)
    eq("no vanilla event", world.vanilla_events, 0)
    release("left")
    eq("still one event", #world.events, 1)
    world.shift = false
end)

test("a multiplayer client: no light slice; the request goes through the arm's event", function()
    local arm = wheel_world({ lights = true, multiplayer = true })
    open_wheel("left")
    eq("no light slice", labels(), MEDIC_LABELS)
    aim(3, 4)
    release("left")
    eq("requestedMode", arm.component.requestedMode, 3)
    eq("one event", #world.events, 1)
    local event = world.events[1] or {}
    check("on the arm", event.entity == arm)
    check("component state data for the SwappableProsthetic", (event.data or {}).component == arm.component)
    eq("no extra data", (event.data or {}).extra, nil)
    eq("CurrentMode not used", #world.sets, 0)
    eq("Mode waits for the server", arm.component.Mode, 0)
    eq("type registered for the data", world.registered[#world.registered], "Barotrauma.Item+ComponentStateEventData")
    tap("left")
    eq("a tap asks the server too", arm.component.requestedMode, 1)
    eq("two events", #world.events, 2)
    eq("lights untouched", arm.lights[1].IsOn, false)
end)

test("a throwing event call turns the wheel off once; vanilla cycles again", function()
    local arm = wheel_world({ multiplayer = true })
    world.event_error = "no such overload"
    tap("left")
    eq("off line", logs_matching("[ArmWheel] tool wheel off: "), 1)
    check("with the error", logs_matching("no such overload") == 1)
    eq("off", ArmWheel.active, false)
    tap("left")
    eq("vanilla cycles", world.vanilla_events, 1)
    open_wheel("left")
    release("left")
    eq("no wheel", #world.drawn + #world.draws, 0)
    eq("vanilla again", world.vanilla_events, 2)
    eq("still one off line", logs_matching("tool wheel off"), 1)
    eq("request_mode refuses when off", ArmWheel.request_mode(arm, 1), false)
end)

test("an engine error during a press turns the wheel off and gives the key back", function()
    wheel_world()
    press("left")
    world.player.IsKeyDown = function() error("Cannot access field") end
    frame()
    eq("off line", logs_matching("[ArmWheel] tool wheel off: "), 1)
    eq("press dropped", ArmWheel.press, nil)
    world.player.IsKeyDown = function(input) return world.down[input] == true end
    tap("left")
    eq("vanilla cycles", #world.vanilla_sets, 1)
    eq("the wheel set nothing", #world.sets, 0)
end)

test("request_mode: the safety checks", function()
    local arm = wheel_world()
    eq("in range", ArmWheel.request_mode(arm, 2), true)
    eq("applied", arm.component.Mode, 2)
    eq("the current mode", ArmWheel.request_mode(arm, 2), false)
    eq("0 is the hand", ArmWheel.request_mode(arm, 0), true)
    for _, bad in ipairs({ 4, -1, 1.5, "1" }) do
        eq("out of range " .. tostring(bad), ArmWheel.request_mode(arm, bad), false)
    end
    eq("nil arm", ArmWheel.request_mode(nil, 1), false)
    eq("two requests made", #world.sets, 2)
    world.player.slots = {}
    eq("carried, not worn", ArmWheel.request_mode(arm, 1), false)
    local other = new_character(8, "crew")
    wear(other, arm, "right")
    eq("another character's arm", ArmWheel.request_mode(arm, 1), false)
    wear(world.player, arm, "right")
    arm.fields.linkedItems = nil
    eq("tools not known yet", ArmWheel.request_mode(arm, 1), false)
    eq("still two", #world.sets, 2)
end)

test("version guard: same version does nothing, higher replaces, lower is ignored", function()
    wheel_world()
    local first = ArmWheel
    local patch = world.patches["ArmWheel.updateLocalControls"].fn
    local registered = #world.registered
    load_wheel()
    check("same version: same table", ArmWheel == first)
    check("same version: same patch", world.patches["ArmWheel.updateLocalControls"].fn == patch)
    eq("same version: nothing registered", #world.registered, registered)
    eq("same version: no second on line", logs_matching("tool wheel on"), 0)
    load_wheel(5)
    check("higher: a new table", ArmWheel ~= first)
    eq("higher: its version", ArmWheel.VERSION, 5)
    check("higher: replaced the patch", world.patches["ArmWheel.updateLocalControls"].fn ~= patch)
    eq("higher: on line", logs_matching("[ArmWheel] tool wheel on (v5): "), 1)
    eq("higher: the old copy is off", first.active, false)
    check("higher: keeps the light providers", ArmWheel.light_providers == first.light_providers)
    local second = ArmWheel
    load_wheel()
    check("lower: ignored", ArmWheel == second)
    eq("lower: still 5", ArmWheel.VERSION, 5)
    tap("left")
    eq("the newer copy works", modes_set(), "1")
end)

test("a version-1 copy loaded after version 4 steps aside", function()
    wheel_world()
    local v4 = ArmWheel
    local patches = {}
    for id, patch in pairs(world.patches) do patches[id] = patch.fn end
    local think = world.hooks.think["ArmWheel.think"]
    load_wheel(1)
    check("still version 4", ArmWheel == v4 and ArmWheel.VERSION == 4)
    for id, fn in pairs(patches) do check("patch " .. id .. " kept", world.patches[id].fn == fn) end
    check("draw patch kept", world.patches["ArmWheel.guiDraw"].fn == patches["ArmWheel.guiDraw"])
    check("think kept", world.hooks.think["ArmWheel.think"] == think)
    eq("no second on line", logs_matching("tool wheel on"), 0)
    open_wheel("left")
    eq("version 4 draws its art", #art_draws(ART.ring), 1)
    aim(1, 4)
    release("left")
    eq("and picks", modes_set(), "1")
end)

test("version 4 loaded after a version-1 copy replaces it cleanly", function()
    reset_world()
    CharacterHealth.OpenHealthWindow = nil
    world.prevented = {}
    load_wheel(1) -- an older copy from another mod, loaded first
    local v1 = ArmWheel
    v1.release = nil -- version 1 has no release()
    local old_draw = world.patches["ArmWheel.guiDraw"].fn
    local old_controls = world.patches["ArmWheel.updateLocalControls"].fn
    local old_think = world.hooks.think["ArmWheel.think"]
    world.arm = new_arm("medicarmprosthetic", MEDIC_TOOLS)
    wear(world.player, world.arm, "left")
    press("left") -- the old copy holds a press when the new one arrives
    check("the old copy took the press", v1.press ~= nil)
    load_wheel()
    check("replaced", ArmWheel ~= v1 and ArmWheel.VERSION == 4)
    eq("the old copy is off", v1.active, false)
    eq("its press dropped", v1.press, nil)
    check("draw patch replaced", world.patches["ArmWheel.guiDraw"].fn ~= old_draw)
    check("controls patch replaced", world.patches["ArmWheel.updateLocalControls"].fn ~= old_controls)
    check("think replaced", world.hooks.think["ArmWheel.think"] ~= old_think)
    eq("on line", logs_matching("[ArmWheel] tool wheel on (v4): "), 1)
    release("left")
    open_wheel("left")
    eq("the new copy draws", #art_draws(ART.ring), 1)
    aim(2, 4)
    release("left")
    eq("one pick by the new copy, none by the old", modes_set(), "2")
end)

test("a newer copy releases the sprites the copy it replaces holds", function()
    wheel_world()
    open_wheel("left")
    release("left")
    eq("eight sprites cached", #world.art_made, 8)
    local old = ArmWheel
    load_wheel(5)
    eq("all eight removed", world.art_removed, 8)
    eq("the old cache is gone", old.art, nil)
    open_wheel("left")
    eq("the new copy loads its own", #world.art_made, 16)
    release("left")
    ArmWheel.release()
    eq("release() removes them", world.art_removed, 16)
    ArmWheel.release()
    eq("a second release() does nothing", world.art_removed, 16)
end)

test("a dedicated server registers nothing for the wheel", function()
    reset_world({ client = false })
    load_mod()
    eq("init does not load it", ArmWheel, nil)
    load_wheel()
    eq("loaded directly: no patches", other_patch(), nil)
    eq("no hooks", hook_count("think"), 0)
    eq("no type but the weapon mount's and arm quality's", table.concat(world.registered, " "),
        "Barotrauma.SwappableProsthetic Barotrauma.RelatedItem Barotrauma.ContentXElement Barotrauma.Items.Components.RangedWeapon")
    eq("inactive", ArmWheel.active, false)
    eq("request refused", ArmWheel.request_mode(new_item("x", false), 1), false)
end)

test("a throwing patch registration turns the wheel off and leaves vanilla cycling", function()
    reset_world({ patch_error = "method not found" })
    load_mod()
    eq("off line", logs_matching("[ArmWheel] tool wheel off: method not found"), 1)
    eq("no on line", logs_matching("tool wheel on"), 0)
    eq("inactive", ArmWheel.active, false)
    eq("the saw is unaffected", ProstheticsPlus.Saw.enabled, true)
    CharacterHealth.OpenHealthWindow = nil
    local arm = new_arm("medicarmprosthetic", MEDIC_TOOLS)
    wear(world.player, arm, "left")
    tap("left")
    eq("vanilla cycles", #world.vanilla_sets, 1)
    eq("on key-down, as vanilla", arm.component.Mode, 1)
end)

test("multiplayer: the event data is built at load, so a failure takes no key", function()
    wheel_world({ multiplayer = true })
    eq("built once at load", world.event_data_built, 1)
    wheel_world()
    eq("single player: not registered", world.event_data_built, nil)
    for _, name in ipairs(world.registered) do
        check("single player: no event data type", name ~= "Barotrauma.Item+ComponentStateEventData")
    end
    reset_world({ multiplayer = true, event_data_error = "no constructor" })
    load_mod()
    eq("off at load", logs_matching("[ArmWheel] tool wheel off: no constructor"), 1)
    CharacterHealth.OpenHealthWindow = nil
    local arm = new_arm("medicarmprosthetic", MEDIC_TOOLS)
    wear(world.player, arm, "left")
    eq("inactive", ArmWheel.active, false)
    tap("left")
    eq("the first tap cycles as vanilla", world.vanilla_events, 1)
    eq("no wheel request", #world.events, 0)
    check("arm", arm ~= nil)
end)

test("a tap uses the press's own component", function()
    local arm = wheel_world()
    press("left")
    arm.Components = "a list that did not reach Lua as a table"
    release("left")
    eq("still cycles", modes_set(), "1")
    open_wheel("left")
    aim(2, 4)
    release("left")
    eq("a pick too", modes_set(), "1,2")
end)

test("a second arm's key while a press is pending goes to vanilla", function()
    local left = wheel_world()
    local right = new_arm("utilityarmprosthetic", { "Welder", "Cutter" })
    wear(world.player, right, "right")
    press("left")
    tap("right")
    eq("right arm cycled by vanilla", right.component.Mode, 1)
    eq("on the right arm", (world.vanilla_sets[1] or {}).arm, right)
    eq("the wheel did not take it", prevented_for(world.player), 1)
    release("left")
    eq("the pending left tap still lands", modes_set(), "1")
    eq("left arm", left.component.Mode, 1)
end)

test("a tap checks vanilla's gates again on release", function()
    wheel_world()
    press("left")
    world.another_item = true -- e.g. a sprayer aimed meanwhile
    release("left")
    eq("no request", #world.sets, 0)
end)

test("request_mode: forced mode, incapacitated or locked hands are refused", function()
    local arm = wheel_world()
    arm.fields.ForceMode = 2
    eq("forced mode", ArmWheel.request_mode(arm, 1), false)
    arm.fields.ForceMode = -1
    world.player.IsIncapacitated = true
    eq("incapacitated", ArmWheel.request_mode(arm, 1), false)
    world.player.IsIncapacitated = false
    world.player.LockHands = true
    eq("hands locked", ArmWheel.request_mode(arm, 1), false)
    world.player.LockHands = false
    eq("nothing requested", #world.sets, 0)
    eq("then allowed", ArmWheel.request_mode(arm, 1, arm.component), true)
end)

test("request_mode: false when inactive; an error turns the wheel off", function()
    local arm = wheel_world()
    ArmWheel.fail("test")
    world.logs = {}
    eq("inactive", ArmWheel.request_mode(arm, 1), false)
    eq("nothing requested", #world.sets, 0)
    arm = wheel_world()
    world.player.Inventory = { IsInLimbSlot = function() error("Cannot access field", 0) end }
    eq("error: false", ArmWheel.request_mode(arm, 1), false)
    eq("error: off", ArmWheel.active, false)
    eq("error: one off line", logs_matching("[ArmWheel] tool wheel off: Cannot access field"), 1)
end)

test("an error in the patch or the draw turns the wheel off once", function()
    wheel_world()
    local thrown = false
    local key_hit = world.player.IsKeyHit
    world.player.IsKeyHit = function(input)
        if not thrown then
            thrown = true
            error("patch boom", 0)
        end
        return key_hit(input)
    end
    press("left")
    hold(0.3)
    release("left")
    eq("patch: one off line", logs_matching("[ArmWheel] tool wheel off: patch boom"), 1)
    eq("patch: off", ArmWheel.active, false)
    wheel_world()
    GUI.GUI.DrawString = function() error("draw boom", 0) end
    open_wheel("left")
    hold(0.3)
    eq("draw: one off line", logs_matching("[ArmWheel] tool wheel off: draw boom"), 1)
    eq("draw: off", ArmWheel.active, false)
    release("left")
    eq("draw: nothing picked", #world.sets, 0)
end)

test("the shared wheel file names no Medic Arm id", function()
    local file = assert(io.open(WHEEL_PATH, "rb"))
    local source = file:read("*a"):lower()
    file:close()
    eq("no medicarm", source:find("medicarm", 1, true), nil)
    eq("no medic arm", source:find("medic arm", 1, true), nil)
end)

test("the saw still works with the wheel loaded, and the wheel not then", function()
    load_mod()
    local arm = new_arm("medicarmprosthetic", MEDIC_TOOLS)
    wear(world.player, arm, "left")
    double_click()
    eq("saw applied", #world.applied, 1)
    tap("left")
    eq("health window open: vanilla cycles, the wheel does not", #world.vanilla_sets, 1)
    eq("no wheel request", #world.sets, 0)
end)

print = real_print
return passed, failed
