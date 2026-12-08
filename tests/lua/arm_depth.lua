-- Unit tests for the arm in front (Lua/armdepth.lua): one suite of tests/run_tests.lua, run on a plain Lua
-- interpreter from the repo root:
--   lua tests/run_tests.lua            (Lua 5.2+; written to 5.2 semantics like the mod)
-- Loads the real Lua/core.lua and Lua/armdepth.lua (init.lua's wiring is tests/lua/bundle.lua's) against
-- stub game globals with the shapes LuaCs/MoonSharp give them, and a stand-in of the game's own depth
-- writes:
--   * A character has ID, IsHuman, Removed, Inventory (GetItemInLimbSlot by InvSlotType number) and an
--     AnimController with Dir (-1 facing left), GetLimb(type, excludeSevered) and GetDepthOffset(). Its
--     limbs are the human ragdoll's fifteen, with the installed HumanDefaultRagdoll.xml depths as their
--     DefaultSpriteDepth. A limb has Sprite, ConditionalSprites (a fresh table copy, as LuaCs gives a
--     List), WearingItems, DefaultSpriteDepth and ActiveSprite (an active exclusive conditional sprite's,
--     else the base sprite, client Limb.cs:163-186). Reading any other member of a character, a limb,
--     an animation controller or a sprite raises, as MoonSharp does on userdata.
--   * A sprite's Depth clamps to 0.001-0.999 (Sprite.cs:75-79); every write the script makes is counted.
--   * setup_draw_order is Ragdoll.SetupDrawOrder (client Ragdoll.cs:446-485): 0.1 plus 0.001 per other
--     character, plus 0.00001 per rank of DefaultSpriteDepth, on each limb's base sprite and its exclusive
--     conditional sprites. game_held is the game's GetHeldItemDepth (client Item.cs:501-541), used to show
--     the patch keeps the game's value for everyone it does not mean to change.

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

local function near(name, got, want)
    check(name, type(got) == "number" and math.abs(got - want) < 1e-12, "got " .. tostring(got) .. ", want " .. tostring(want))
end

-- Stub world ----------------------------------------------------------------------------------------

-- The facing in which the arms are exchanged (AD.SWAP_DIR: facing right, the left arm in front) and the
-- one in which the game's order stays (facing left, the right arm in front). A character starts facing
-- GAME. The test "the exchange direction" pins both with literal values.
local SWAP, GAME = 1, -1

local SLOT = { None = 0, RightHand = 2, LeftHand = 4, RightHandProsthetic = 1024, LeftHandProsthetic = 2048 }
-- The human ragdoll's limbs in the XML's order (limb IDs 0-14) and their sprite depths
-- (Content/Characters/Human/Ragdolls/HumanDefaultRagdoll.xml).
local LIMBS = {
    { "Torso", 0.06 }, { "Head", 0.05 }, { "RightArm", 0.02 }, { "RightHand", 0.015 }, { "LeftArm", 0.14 },
    { "LeftHand", 0.16 }, { "LeftThigh", 0.13 }, { "LeftLeg", 0.131 }, { "LeftFoot", 0.132 },
    { "RightThigh", 0.12 }, { "RightLeg", 0.121 }, { "RightFoot", 0.122 }, { "Waist", 0.121 },
    { "LeftForearm", 0.15 }, { "RightForearm", 0.01 },
}
local ARM_LIMBS = { "LeftArm", "RightArm", "LeftForearm", "RightForearm", "LeftHand", "RightHand" }
local MIRROR = {
    LeftArm = "RightArm", RightArm = "LeftArm", LeftForearm = "RightForearm", RightForearm = "LeftForearm",
    LeftHand = "RightHand", RightHand = "LeftHand",
}

local world
local next_id

-- A table whose missing members raise, as a userdata's do in MoonSharp.
local function strict(t, label)
    return setmetatable(t, {
        __index = function(_, key) error("Cannot access field " .. tostring(key) .. " of " .. label, 2) end,
    })
end

local function new_sprite(depth)
    local raw = { depth = depth }
    return setmetatable({}, {
        __index = function(_, key)
            if key == "Depth" then return raw.depth end
            error("Cannot access field " .. tostring(key) .. " of Sprite", 2)
        end,
        __newindex = function(_, key, value)
            if key ~= "Depth" then error("Cannot set field " .. tostring(key) .. " of Sprite", 2) end
            world.writes = world.writes + 1
            raw.depth = math.min(0.999, math.max(0.001, value))
        end,
    })
end

-- A sprite's depth set by the stand-in game (not counted as the script's write).
local function game_write(sprite, depth)
    local writes = world.writes
    sprite.Depth = depth
    world.writes = writes
end

local function new_limb(name, default)
    local fields = {
        type = name, DefaultSpriteDepth = default, Sprite = new_sprite(default), WearingItems = {},
        IsSevered = false, conditionals = {},
    }
    return setmetatable({}, {
        __index = function(_, key)
            if key == "ActiveSprite" then
                for _, cs in ipairs(fields.conditionals) do
                    if cs.Exclusive and cs.IsActive then return cs.ActiveSprite end
                end
                return fields.Sprite
            elseif key == "ConditionalSprites" then
                local copy = {}
                for i, cs in ipairs(fields.conditionals) do copy[i] = cs end
                return copy
            elseif fields[key] ~= nil and key ~= "conditionals" then
                return fields[key]
            end
            error("Cannot access field " .. tostring(key) .. " of Limb", 2)
        end,
        __newindex = function(_, key) error("Cannot set field " .. tostring(key) .. " of Limb", 2) end,
        fields = fields,
    })
end

local function limb_fields(limb) return getmetatable(limb).fields end

local function new_character(opts)
    opts = opts or {}
    next_id = next_id + 1
    local limbs, by_type = {}, {}
    for i, entry in ipairs(LIMBS) do
        limbs[i] = new_limb(entry[1], entry[2])
        by_type[entry[1]] = limbs[i]
    end
    local slots = {}
    local anim = strict({
        Dir = opts.dir or GAME,
        GetLimb = function(limb_type, exclude_severed)
            local limb = by_type[limb_type]
            if limb == nil then return nil end
            if exclude_severed ~= false and limb_fields(limb).IsSevered then return nil end
            return limb
        end,
        GetDepthOffset = function() return world.depth_offset end,
    }, "AnimController")
    local character = strict({
        ID = next_id, IsHuman = opts.human ~= false, Removed = false,
        Inventory = strict({ GetItemInLimbSlot = function(slot) return slots[slot] end }, "CharacterInventory"),
        AnimController = anim,
    }, "Character")
    world.characters[#world.characters + 1] = character
    world.parts[character] = { limbs = limbs, by_type = by_type, slots = slots }
    return character
end

local function parts(character) return world.parts[character] end
local function limb(character, name) return parts(character).by_type[name] end
local function depth(character, name) return limb(character, name).Sprite.Depth end

-- Ragdoll.SetupDrawOrder for one character.
local function setup_draw_order(character)
    local start = 0.1
    for _, other in ipairs(world.characters) do
        if other ~= character then start = start + 0.001 end
    end
    local limbs = parts(character).limbs
    local sorted = {}
    for i, l in ipairs(limbs) do sorted[i] = { limb = l, index = i } end
    table.sort(sorted, function(a, b)
        local da, db = a.limb.DefaultSpriteDepth, b.limb.DefaultSpriteDepth
        if da ~= db then return da < db end
        return a.index < b.index -- OrderBy is stable
    end)
    for rank, entry in ipairs(sorted) do
        local fields = limb_fields(entry.limb)
        local value = start + (rank - 1) * 0.00001
        game_write(fields.Sprite, value)
        for _, cs in ipairs(fields.conditionals) do
            if cs.Exclusive then game_write(cs.ActiveSprite, value) end
        end
    end
end

-- Every limb's depth by name.
local function snapshot(character)
    local out = {}
    for _, entry in ipairs(LIMBS) do out[entry[1]] = depth(character, entry[1]) end
    return out
end

local function put_on(character, side)
    parts(character).slots[SLOT[side .. "HandProsthetic"]] = strict({ ID = 9000 + character.ID }, "Item")
end

local function take_off(character, side)
    parts(character).slots[SLOT[side .. "HandProsthetic"]] = nil
end

local function hold(character, item, slot)
    parts(character).slots[SLOT[slot]] = item
end

local function new_holdable(character)
    next_id = next_id + 1
    local item = strict({ ID = next_id }, "Item")
    return strict({ Picker = character, Item = item }, "Holdable"), item
end

local stub_globals = { "CLIENT", "SERVER", "Game", "Hook", "InvSlotType", "LimbType", "Character" }

local function install_stubs()
    next_id = 0
    world = {
        hooks = {}, patches = {}, logs = {}, characters = {}, parts = {},
        writes = 0, depth_offset = 0,
    }
    CLIENT = true
    SERVER = false
    Game = { IsMultiplayer = false, RoundStarted = true }
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Add = function(event, name, fn)
            world.hooks[event] = world.hooks[event] or {}
            world.hooks[event][name] = fn
        end,
        Patch = function(id, class, method, params, fn, kind)
            if world.patch_throws then
                error("method '" .. method .. "(" .. table.concat(params, ", ") .. ")' not found in class '" .. class .. "'", 0)
            end
            world.patches[#world.patches + 1] = { id = id, class = class, method = method, params = params, fn = fn, kind = kind }
        end,
    }
    InvSlotType = {}
    for name, value in pairs(SLOT) do InvSlotType[name] = value end
    LimbType = {}
    for _, entry in ipairs(LIMBS) do LimbType[entry[1]] = entry[1] end
    Character = setmetatable({}, {
        __index = function(_, key)
            if key == "CharacterList" then
                local copy = {}
                for i, c in ipairs(world.characters) do copy[i] = c end
                return copy
            end
        end,
    })
    print = function(message) world.logs[#world.logs + 1] = tostring(message) end
end

-- Loads core and the arm in front into a fresh ProstheticsPlus and installs it (`client` defaults to true).
local function load_depth(client)
    ProstheticsPlus = { Path = mod_dir, VERSION = "test" }
    function ProstheticsPlus.Log(message) print("[ProstheticsPlus] " .. message) end
    for _, file in ipairs({ "core.lua", "armdepth.lua" }) do
        assert(loadfile(mod_dir .. "/Lua/" .. file))()
    end
    ProstheticsPlus.reset_state()
    ProstheticsPlus.ArmDepth.install(client ~= false)
    return ProstheticsPlus.ArmDepth
end

local function think(frames, delta)
    for _ = 1, frames or 1 do
        for _, fn in pairs(world.hooks.think or {}) do fn(delta or 0.6) end
    end
end

local function fire(event)
    for _, fn in pairs(world.hooks[event] or {}) do fn() end
end

local function logs_matching(fragment)
    local n = 0
    for _, line in ipairs(world.logs) do
        if line:find(fragment, 1, true) then n = n + 1 end
    end
    return n
end

-- True when every limb of `character` has the depth `want` gives it, with the arm pairs of `want`
-- exchanged when `swapped`.
local function check_depths(name, character, want, swapped)
    local got = snapshot(character)
    for _, entry in ipairs(LIMBS) do
        local limb_name = entry[1]
        local source = (swapped and MIRROR[limb_name]) or limb_name
        eq(name .. ": " .. limb_name, got[limb_name], want[source])
    end
end

-- A world with `n` human characters, every one with the game's depths set.
local function people(n)
    local out = {}
    for i = 1, n do out[i] = new_character() end
    for _, c in ipairs(out) do setup_draw_order(c) end
    return out
end

-- The game's GetHeldItemDepth (client Item.cs:501-541) for an item in `slot` ("RightHand"/"LeftHand").
local function game_held(character, slot)
    local step = 0.000001
    local anim = character.AnimController
    local offset = world.depth_offset
    local arm = limb(character, slot == "RightHand" and "RightArm" or "LeftArm")
    local right = slot == "RightHand"
    local d = arm.ActiveSprite.Depth + offset + step * 2 * (right and 1 or -1)
    for _, w in ipairs(limb_fields(arm).WearingItems) do
        if w.IsActive then
            local wd = w.InheritLimbDepth and (arm.ActiveSprite.Depth + w.RelativeDepth) or w.Sprite.Depth
            d = right and math.max(wd + step, d) or math.min(wd - step, d)
        end
    end
    local head = anim.GetLimb("Head")
    local hd = head.Sprite.Depth + offset
    return right and math.min(hd - step, d) or math.max(hd + step, d)
end

local function held_patch()
    for _, p in ipairs(world.patches) do
        if p.id == "ProstheticsPlus.armDepthHeld" then return p end
    end
    return nil
end

-- Calls the held-item patch as LuaCs does (no instance: the function is static); returns how many
-- values it returned (none keeps the game's value) and the first.
local function patched_depth(holdable, slot)
    local fn = held_patch().fn
    local ptable = { limb = slot, holdable = holdable, depth = 0.5, OriginalReturnValue = 0.5 }
    return select("#", fn(nil, ptable)), (fn(nil, ptable))
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- Install ----------------------------------------------------------------------------------------------

test("install on a client: one on line, the hooks and the held-item patch", function()
    install_stubs()
    local AD = load_depth()
    eq("on", AD.enabled, true)
    eq("one on line", logs_matching("[ProstheticsPlus] arm depth on"), 1)
    eq("no off line", logs_matching("arm depth off"), 0)
    check("think", world.hooks.think["ProstheticsPlus.armDepthThink"] ~= nil)
    check("round start", world.hooks.roundStart["ProstheticsPlus.armDepthRoundStart"] ~= nil)
    check("round end", world.hooks.roundEnd["ProstheticsPlus.armDepthRoundEnd"] ~= nil)
    check("stop (Lua reload)", world.hooks.stop["ProstheticsPlus.armDepthStop"] ~= nil)
    eq("one patch", #world.patches, 1)
    local p = held_patch()
    eq("class", p.class, "Barotrauma.Item")
    eq("the compiled name of Item.Draw's local function", p.method, "<Draw>g__GetHeldItemDepth|50_3")
    eq("by its three parameter types", table.concat(p.params, ","),
        "Barotrauma.LimbType,Barotrauma.Items.Components.Holdable,System.Single")
    eq("after", p.kind, "After")
end)

test("nothing is registered where there is no client", function()
    install_stubs()
    CLIENT, SERVER = false, true
    local AD = load_depth(false)
    eq("off", AD.enabled, false)
    eq("no hook", next(world.hooks), nil)
    eq("no patch", #world.patches, 0)
    eq("no line", #world.logs, 0)
end)

test("a refused patch (a renamed function after a game update) turns it off with one line", function()
    install_stubs()
    world.patch_throws = true
    local AD = load_depth()
    eq("off", AD.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm depth off: method '<Draw>g__GetHeldItemDepth|50_3"), 1)
    eq("no on line", logs_matching("arm depth on"), 0)
    local c = people(1)[1]
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    local before = snapshot(c)
    think(3)
    check_depths("untouched", c, before, false)
end)

-- The swap ----------------------------------------------------------------------------------------------

test("facing right with an arm prosthetic each arm pair is exchanged; facing left the game's", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Left")
    think()
    check_depths("facing left", c, game, false)
    eq("no write facing left", world.writes, 0)
    c.AnimController.Dir = SWAP
    think()
    check_depths("facing right", c, game, true)
    check("the left upper arm is in front of the torso", depth(c, "LeftArm") < depth(c, "Torso"))
    check("the left forearm and hand too", depth(c, "LeftForearm") < depth(c, "Head") and depth(c, "LeftHand") < depth(c, "Head"))
    check("the right arm behind the torso", depth(c, "RightArm") > depth(c, "Torso"))
    c.AnimController.Dir = GAME
    think()
    check_depths("facing left again", c, game, false)
end)

test("the exchange direction: facing right (Dir 1) the left arm in front, facing left (Dir -1) the right", function()
    install_stubs()
    local AD = load_depth()
    eq("AD.SWAP_DIR", AD.SWAP_DIR, 1)
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Left")
    c.AnimController.Dir = 1
    think()
    check_depths("facing right: exchanged", c, game, true)
    check("facing right: the left arm in front of the torso", depth(c, "LeftArm") < depth(c, "Torso"))
    check("facing right: the right arm behind it", depth(c, "RightArm") > depth(c, "Torso"))
    c.AnimController.Dir = -1
    think()
    check_depths("facing left: the game's", c, game, false)
    check("facing left: the right arm in front of the torso", depth(c, "RightArm") < depth(c, "Torso"))
    check("facing left: the left arm behind it", depth(c, "LeftArm") > depth(c, "Torso"))
end)

test("the right arm prosthetic too, and both", function()
    for _, sides in ipairs({ { "Right" }, { "Left", "Right" } }) do
        install_stubs()
        load_depth()
        local c = people(1)[1]
        local game = snapshot(c)
        for _, side in ipairs(sides) do put_on(c, side) end
        c.AnimController.Dir = SWAP
        think()
        check_depths(table.concat(sides, "+"), c, game, true)
    end
end)

test("no arm prosthetic, or not human: never touched", function()
    install_stubs()
    load_depth()
    local bare, creature = people(1)[1], new_character({ human = false })
    setup_draw_order(creature)
    put_on(creature, "Left")
    local bare_game, creature_game = snapshot(bare), snapshot(creature)
    bare.AnimController.Dir, creature.AnimController.Dir = SWAP, SWAP
    think(3)
    check_depths("no prosthetic", bare, bare_game, false)
    check_depths("not human", creature, creature_game, false)
    eq("no write", world.writes, 0)
end)

test("values are exchanged, not written: each character keeps its own start depth", function()
    install_stubs()
    load_depth()
    local cs = people(3) -- start depths 0.102 each, then a fourth character changes only its own
    local late = new_character()
    setup_draw_order(late) -- 0.103
    for _, c in ipairs({ cs[1], late }) do
        put_on(c, "Left")
        c.AnimController.Dir = SWAP
    end
    local game_first, game_late = snapshot(cs[1]), snapshot(late)
    check("different starts", game_first.Torso ~= game_late.Torso)
    think()
    check_depths("first", cs[1], game_first, true)
    check_depths("late", late, game_late, true)
    -- The set of depths is the same (the ladder offset reads only its min and max, Ragdoll.cs:655-666).
    local got, want = {}, {}
    for _, entry in ipairs(LIMBS) do
        got[#got + 1] = depth(late, entry[1])
        want[#want + 1] = game_late[entry[1]]
    end
    table.sort(got)
    table.sort(want)
    eq("same multiset", table.concat(got, ","), table.concat(want, ","))
end)

test("exclusive conditional sprites are exchanged with the base sprite; others are left alone", function()
    install_stubs()
    load_depth()
    local c = new_character()
    local arm = limb_fields(limb(c, "LeftArm"))
    local active = { Exclusive = true, IsActive = true, ActiveSprite = new_sprite(0.5) }
    local inactive = { Exclusive = true, IsActive = false, ActiveSprite = new_sprite(0.5) }
    local extra = { Exclusive = false, IsActive = true, ActiveSprite = new_sprite(0.3) }
    arm.conditionals = { active, inactive, extra }
    local right = limb_fields(limb(c, "RightArm"))
    local right_cs = { Exclusive = true, IsActive = false, ActiveSprite = new_sprite(0.5) }
    right.conditionals = { right_cs }
    setup_draw_order(c)
    local game = snapshot(c)
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    think()
    eq("base", depth(c, "LeftArm"), game.RightArm)
    eq("active exclusive", active.ActiveSprite.Depth, game.RightArm)
    eq("inactive exclusive", inactive.ActiveSprite.Depth, game.RightArm)
    eq("non-exclusive untouched", extra.ActiveSprite.Depth, 0.3)
    eq("ActiveSprite reads the exchanged depth", limb(c, "LeftArm").ActiveSprite.Depth, game.RightArm)
    eq("the right arm's conditional", right_cs.ActiveSprite.Depth, game.LeftArm)
    c.AnimController.Dir = GAME
    think()
    eq("back: base", depth(c, "LeftArm"), game.LeftArm)
    eq("back: active exclusive", active.ActiveSprite.Depth, game.LeftArm)
    eq("back: the right arm's conditional", right_cs.ActiveSprite.Depth, game.RightArm)
end)

test("idempotent across frames: exchanged once, then left alone", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    think()
    local writes = world.writes
    eq("six sprites written once", writes, 6)
    think(20)
    check_depths("still exchanged once", c, game, true)
    eq("no more writes", world.writes, writes)
    -- A second copy of the script (a Lua reload) finds the state as it was and does not exchange again.
    load_depth()
    think(5)
    check_depths("after a reload", c, game, true)
    eq("no write after the reload", world.writes, writes)
    c.AnimController.Dir = GAME
    think()
    check_depths("the reloaded copy gives the game's back", c, game, false)
end)

test("a rewrite by the game is found and exchanged again, once, with the new values", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    think()
    people(1) -- another character arrives; then the game rewrites this one's depths (a limb re-added)
    setup_draw_order(c)
    local rewritten = snapshot(c)
    think()
    check_depths("exchanged again", c, rewritten, true)
    local writes = world.writes
    think(5)
    eq("not doubled", world.writes, writes)
    check_depths("still once", c, rewritten, true)
    -- The ladder offset's add and subtract can leave the last bits changed (Ragdoll.cs:579-595): no
    -- rewrite is seen and nothing is exchanged back.
    for _, entry in ipairs(LIMBS) do
        local sprite = limb(c, entry[1]).Sprite
        game_write(sprite, sprite.Depth + 1e-9)
    end
    local drifted = snapshot(c)
    think(3)
    eq("no write for a drift", world.writes, writes)
    for _, name in ipairs(ARM_LIMBS) do eq("drift kept: " .. name, depth(c, name), drifted[name]) end
end)

test("taking the prosthetic off gives the game's depths back; putting it on while facing right exchanges", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Right")
    c.AnimController.Dir = SWAP
    think()
    check_depths("on", c, game, true)
    take_off(c, "Right")
    think(1, 0.01)
    check_depths("off at once", c, game, false)
    think(3)
    check_depths("stays off", c, game, false)
    put_on(c, "Left")
    think(1, 0.01)
    check_depths("not yet: the next scan finds it", c, game, false)
    think(1, 0.6)
    check_depths("found within one scan", c, game, true)
end)

test("taking the prosthetic off with that side's forearm and hand severed gives every pair the game's order", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    think()
    check_depths("on", c, game, true)
    limb_fields(limb(c, "LeftForearm")).IsSevered = true
    limb_fields(limb(c, "LeftHand")).IsSevered = true
    eq("the game's GetLimb leaves out a severed limb", c.AnimController.GetLimb("LeftHand"), nil)
    take_off(c, "Left")
    think(1, 0.01)
    check_depths("off: the severed forearm and hand given back too", c, game, false)
end)

test("two characters are independent", function()
    install_stubs()
    load_depth()
    local list = people(2)
    local a, b = list[1], list[2]
    local game_a, game_b = snapshot(a), snapshot(b)
    put_on(a, "Left")
    put_on(b, "Right")
    a.AnimController.Dir = SWAP
    think()
    check_depths("a left", a, game_a, true)
    check_depths("b right", b, game_b, false)
    a.AnimController.Dir, b.AnimController.Dir = GAME, SWAP
    think()
    check_depths("a right", a, game_a, false)
    check_depths("b left", b, game_b, true)
    take_off(a, "Left")
    a.AnimController.Dir = SWAP
    think()
    check_depths("a off", a, game_a, false)
    check_depths("b still left", b, game_b, true)
end)

test("a removed character is forgotten without a write; round end and a Lua stop give the game's back", function()
    install_stubs()
    local AD = load_depth()
    local list = people(2)
    local a, b = list[1], list[2]
    local game_b = snapshot(b)
    for _, c in ipairs(list) do
        put_on(c, "Left")
        c.AnimController.Dir = SWAP
    end
    think()
    rawset(a, "Removed", true)
    local writes = world.writes
    think(3)
    eq("no write for the removed character", world.writes, writes)
    eq("forgotten", AD.records[a.ID], nil)
    check_depths("b still exchanged", b, game_b, true)
    fire("roundEnd")
    check_depths("round end", b, game_b, false)
    eq("round end forgets", next(AD.records), nil)
    think()
    check_depths("next frame: found and exchanged again", b, game_b, true)
    fire("stop")
    check_depths("a Lua stop", b, game_b, false)
    fire("roundStart")
    eq("round start forgets", next(AD.records), nil)
end)

test("restoring a removed character writes nothing: direct, and at round end", function()
    install_stubs()
    local AD = load_depth()
    local list = people(2)
    local a, b = list[1], list[2]
    local game_a, game_b = snapshot(a), snapshot(b)
    for _, c in ipairs(list) do
        put_on(c, "Left")
        c.AnimController.Dir = SWAP
    end
    think()
    rawset(a, "Removed", true) -- removed after this frame's think, before the next
    local writes = world.writes
    eq("restore returns no pair", AD.restore(a), 0)
    eq("no write", world.writes, writes)
    fire("roundEnd")
    eq("round end writes only b's six sprites", world.writes, writes + 6)
    check_depths("a left as it was", a, game_a, true)
    check_depths("b given back", b, game_b, false)
end)

test("a load gives the game's order back to a human left exchanged by an earlier copy", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local game = snapshot(c)
    put_on(c, "Left")
    c.AnimController.Dir = SWAP
    think()
    check_depths("exchanged", c, game, true)
    take_off(c, "Left") -- taken off while no copy of the script ran (between a stop and a reload)
    load_depth()
    check_depths("given back at load", c, game, false)
    eq("on", ProstheticsPlus.ArmDepth.enabled, true)
end)

test("a failing engine call turns it off once and gives every tracked character the game's order", function()
    install_stubs()
    local AD = load_depth()
    local a, b = people(2)[1], people(1)[1]
    local game_a, game_b = snapshot(a), snapshot(b)
    for _, c in ipairs({ a, b }) do
        put_on(c, "Left")
        c.AnimController.Dir = SWAP
    end
    think()
    check_depths("a exchanged", a, game_a, true)
    check_depths("b exchanged", b, game_b, true)
    -- b's controller loses Dir: reading it now raises, as a member LuaCs does not expose would.
    local anim = b.AnimController
    rawset(b, "AnimController", strict({ GetLimb = anim.GetLimb, GetDepthOffset = anim.GetDepthOffset }, "AnimController"))
    think()
    eq("off", AD.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm depth off: "), 1)
    check_depths("a restored", a, game_a, false)
    check_depths("b restored", b, game_b, false)
    local writes = world.writes
    a.AnimController.Dir = SWAP
    think(3)
    eq("nothing after", world.writes, writes)
    eq("still one line", logs_matching("arm depth off"), 1)
    local holdable = new_holdable(a)
    eq("the patch returns nothing when off", select("#", held_patch().fn(nil, { holdable = holdable })), 0)
end)

test("a restore that raises at round end: the others given back, all forgotten, off with one line", function()
    install_stubs()
    local AD = load_depth()
    local list = people(3)
    local games = {}
    for i, c in ipairs(list) do
        games[i] = snapshot(c)
        put_on(c, "Left")
        c.AnimController.Dir = SWAP
    end
    think()
    for i, c in ipairs(list) do check_depths("exchanged " .. i, c, games[i], true) end
    -- The second character's controller loses GetLimb: its restore raises.
    local broken = list[2]
    rawset(broken, "AnimController", strict({ Dir = SWAP, GetDepthOffset = broken.AnimController.GetDepthOffset },
        "AnimController"))
    fire("roundEnd")
    check_depths("the first given back", list[1], games[1], false)
    check_depths("the third given back", list[3], games[3], false)
    eq("all forgotten", next(AD.records), nil)
    eq("off", AD.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm depth off: "), 1)
end)

-- Held items ------------------------------------------------------------------------------------------

-- One wearer of a left prosthetic facing `dir` (default SWAP, right), its arms set by a think, with an item in
-- each of `slots` ("LeftHand", "RightHand").
local function holding(slots, dir)
    install_stubs()
    load_depth()
    local c = people(1)[1]
    put_on(c, "Left")
    c.AnimController.Dir = dir or SWAP
    local holdable, item = new_holdable(c)
    for _, slot in ipairs(slots) do hold(c, item, slot) end
    think()
    return c, holdable
end

test("held items: the game's value stands for a holder whose arms are not exchanged", function()
    install_stubs()
    load_depth()
    local c = people(1)[1]
    local holdable, item = new_holdable(c)
    hold(c, item, "RightHand")
    eq("nobody tracked", patched_depth(holdable, "RightHand"), 0)
    put_on(c, "Left")
    think()
    eq("tracked, facing left", patched_depth(holdable, "RightHand"), 0)
    local other = people(1)[1]
    local other_holdable, other_item = new_holdable(other)
    hold(other, other_item, "LeftHand")
    other.AnimController.Dir = SWAP
    c.AnimController.Dir = SWAP
    think()
    eq("a holder without a prosthetic, facing right", patched_depth(other_holdable, "LeftHand"), 0)
end)

test("held items: in the front arm's (left) hand in front of the body, behind its own upper arm", function()
    local c, holdable = holding({ "LeftHand" })
    local n, d = patched_depth(holdable, "LeftHand")
    eq("one value", n, 1)
    near("the game's right-hand rule on the left arm", d, depth(c, "LeftArm") + 2e-6)
    check("in front of the head and torso", d < depth(c, "Head") and d < depth(c, "Torso"))
    check("behind the upper arm, its forearm and hand", d > depth(c, "LeftArm") and d > depth(c, "LeftForearm")
        and d > depth(c, "LeftHand"))
    check("the game's own would be behind the head", game_held(c, "LeftHand") > depth(c, "Head"))
end)

test("held items: in the back arm's (right) hand behind the body, in front of its own upper arm", function()
    local c, holdable = holding({ "RightHand" })
    local n, d = patched_depth(holdable, "RightHand")
    eq("one value", n, 1)
    near("the game's left-hand rule on the right arm", d, depth(c, "RightArm") - 2e-6)
    check("behind the head and torso", d > depth(c, "Head") and d > depth(c, "Torso"))
    check("in front of the upper arm", d < depth(c, "RightArm"))
    check("the game's own would be in front of the head", game_held(c, "RightHand") < depth(c, "Head"))
end)

test("held items: two-handed (both slots) is held by the front arm's hand, between the arms", function()
    local c, holdable = holding({ "LeftHand", "RightHand" })
    local n, d = patched_depth(holdable, "RightHand")
    eq("one value", n, 1)
    near("the right-hand rule on the left arm", d, depth(c, "LeftArm") + 2e-6)
    check("in front of the body", d < depth(c, "Torso"))
    check("behind the front arm", d > depth(c, "LeftArm"))
    check("in front of the back arm", d < depth(c, "RightArm"))
end)

-- A worn sprite inheriting the arm's depth, and one switched off (IsActive false) that must be skipped.
local function worn_sprites()
    return {
        { IsActive = true, InheritLimbDepth = true, RelativeDepth = 0.000005, Sprite = new_sprite(0.5) },
        { IsActive = false, InheritLimbDepth = false, RelativeDepth = 0, Sprite = new_sprite(0.9) },
    }
end

test("held items: each rule is the game's own on the mirrored arm, worn sprites and ladder offset included", function()
    for _, offset in ipairs({ 0, 0.001 }) do
        for _, case in ipairs({
            { slot = "LeftHand", arm = "LeftArm", mirror_slot = "RightHand", mirror_arm = "RightArm" },
            { slot = "RightHand", arm = "RightArm", mirror_slot = "LeftHand", mirror_arm = "LeftArm" },
        }) do
            local c, holdable = holding({ case.slot })
            limb_fields(limb(c, case.arm)).WearingItems = worn_sprites()
            world.depth_offset = offset
            local _, d = patched_depth(holdable, case.slot)
            -- The mirror image: a character with no prosthetic (not tracked) holding in the other hand, as the
            -- game draws it. Both are measured from their own torso, which a swap leaves alone.
            local mirror = people(1)[1]
            limb_fields(limb(mirror, case.mirror_arm)).WearingItems = worn_sprites()
            local _, mirror_item = new_holdable(mirror)
            hold(mirror, mirror_item, case.mirror_slot)
            near(case.slot .. ", offset " .. offset .. ": the game's " .. case.mirror_slot .. " value, mirrored",
                d - depth(c, "Torso"), game_held(mirror, case.mirror_slot) - depth(mirror, "Torso"))
        end
    end
    local c, holdable = holding({ "LeftHand" })
    limb_fields(limb(c, "LeftArm")).WearingItems = worn_sprites()
    local _, d = patched_depth(holdable, "LeftHand")
    near("behind the worn sprite (the switched-off one skipped)", d, depth(c, "LeftArm") + 0.000005 + 1e-6)
end)

test("held items: a held-item read that raises turns it off with one line and returns nothing", function()
    local c = holding({ "LeftHand" })
    local AD = ProstheticsPlus.ArmDepth
    check("tracked", AD.records[c.ID] ~= nil)
    local broken = strict({}, "Holdable") -- reading Picker raises
    local ptable = { limb = "LeftHand", holdable = broken, depth = 0.5, OriginalReturnValue = 0.5 }
    eq("nothing returned", select("#", held_patch().fn(nil, ptable)), 0)
    eq("off", AD.enabled, false)
    eq("one off line", logs_matching("[ProstheticsPlus] arm depth off: "), 1)
end)

test("held items: a rewrite before the next think leaves the game's value (state read at draw)", function()
    local c, holdable = holding({ "LeftHand" })
    setup_draw_order(c)
    eq("nothing returned", patched_depth(holdable, "LeftHand"), 0)
end)

-- Runner ----------------------------------------------------------------------------------------------

for _, t in ipairs(tests) do
    current = t.name
    local ok, err = xpcall(t.fn, debug.traceback)
    print = real_print
    if not ok then
        failed = failed + 1
        real_print("ERROR [" .. current .. "] " .. tostring(err))
    end
end

for _, name in ipairs(stub_globals) do _G[name] = nil end
ProstheticsPlus = nil
return passed, failed
