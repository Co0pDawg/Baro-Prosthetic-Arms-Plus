-- Prosthetics Plus arm in front: a character wearing an arm prosthetic has its left arm drawn in front of
-- the body while it faces right, and its right arm while it faces left. Loaded by Lua/Autorun/init.lua
-- after Lua/core.lua
-- (it uses UAP.SIDES and UAP.to_array); its state is ProstheticsPlus.ArmDepth. Client only: draw depth
-- is drawing state, nothing is sent or synced, and each player sees it only with the mod and LuaCs on
-- their own game.
--
-- Why: the game gives the right arm's limbs (arm, forearm, hand) draw depths in front of the torso and
-- head and the left arm's behind them (Content/Characters/Human/Ragdolls/HumanDefaultRagdoll.xml; a
-- lower depth is drawn in front, the characters being drawn BackToFront, GameScreen.cs:459-463). A turn
-- (Ragdoll.Flip, shared Ragdoll.cs:1104-1119) mirrors the sprites and leaves the depths alone, so the
-- right arm is in front and a left prosthetic behind the body whichever way the character faces.
--
-- What it does, for human characters wearing anything in a hand-prosthetic slot (any prosthetic: this
-- package's, the DLC's, another mod's), each frame on the think hook:
--   * facing right (AnimController.Dir equal to SWAP_DIR, 1): each pair LeftArm/RightArm,
--     LeftForearm/RightForearm, LeftHand/RightHand has its two depths exchanged, so the left arm takes the
--     right arm's depths and is in front; facing left, the game's own depths, the right arm in front.
--     The owner ran the opposite direction in game (2026-12-07) and chose this one; SWAP_DIR = -1 turns
--     it back. Values are only ever exchanged, never written as numbers: the game sets them per
--     character (client Ragdoll.cs:446-485, 0.1 plus 0.001 per other character, plus the limb's rank
--     times 0.00001), and an exchange back gives them back exactly. A limb's base sprite and each of
--     its exclusive conditional sprites are written together, the set SetupDrawOrder writes (:461-469;
--     Limb.ActiveSprite returns an active exclusive conditional sprite, client Limb.cs:163-186). Each
--     limb owns its sprites (Limb.cs:301): the shared ragdoll parameters are not touched. Wearables
--     that inherit their limb's depth (every arm sprite of this package) and limb lights
--     (Limb.cs:706-710) follow by themselves.
--   * Whether a pair is exchanged is read from the game itself, never remembered: the game ranks every
--     limb by its Limb.DefaultSpriteDepth (set once from the ragdoll XML, Limb.cs:411) and gives the
--     lower one the lower depth, so a pair whose depths are in the opposite order to its defaults is
--     exchanged. Exchanging is therefore never done twice or undone twice; a rewrite of every depth by
--     the game (SetupDrawOrder, on limb creation, reset, add, remove and recreate: shared Ragdoll.cs:599,
--     639, 706, 739) puts the game's order back and is exchanged again in the same frame; a Lua reload
--     finds the state as it was left; the ladder offset (Ragdoll.Draw :579-595) moves all limbs alike.
--   * Timing: turns happen in the game update (Screen.Selected.Update, GameMain.cs:999), think runs
--     after it (CoroutineManager.Update :1044, LuaCs HarmonyEventPatchesService.cs:56) and the frame is
--     drawn after both (GameMain.Draw :1103-1129), so a turn is never drawn with the old order.
--   * Held items: the game draws a held item against the arm of its hand slot and then against the head
--     (client Item.cs:492-541, the local function GetHeldItemDepth): a right-hand item always in front
--     of the head, a left-hand item always behind it. With the arms exchanged that puts a tool in the
--     left hand, now the front arm's, behind its own arm, and one in the right hand, now the back arm's,
--     in front of the body. An After-patch on that function, which is compiled as
--     Item.<Draw>g__GetHeldItemDepth|50_3 (static, parameters limb, holdable, depth, read from the game's
--     Barotrauma.dll), gives an item of a character whose arms are exchanged the game's right-hand rule
--     when it is in the front arm's hand (both hands: the front one) and its left-hand rule otherwise,
--     with the same steps as the game. The front arm is read from the depths, not from the facing. For
--     anyone else
--     it returns nothing, so the game's value stands. A game update renames that function: the patch
--     then fails to register and the feature turns off with its line.
-- Cost: think scans the character list every SCAN_INTERVAL seconds for new wearers; each frame it reads
-- each wearer's slots and facing and, while its arms are exchanged, one pair of depths (all three pairs
-- only when something changed). The held-item patch runs once per held item drawn and returns on a
-- table check unless a tracked character's arms are exchanged.
--
-- Every hook, patch and engine call is wrapped: a failure logs "[ProstheticsPlus] arm depth off:
-- <error>" once, gives every tracked character its game order back where it can and stops; the other
-- features do not depend on it.

local UAP = ProstheticsPlus
local AD = UAP.ArmDepth or {}
UAP.ArmDepth = AD

AD.PAIRS = {
    { left = "LeftArm", right = "RightArm" },
    { left = "LeftForearm", right = "RightForearm" },
    { left = "LeftHand", right = "RightHand" },
}
-- The facing (AnimController.Dir) in which the arms are exchanged: 1 facing right (the left arm in front),
-- -1 facing left (the right arm stays in front facing right). The one place the direction is set.
AD.SWAP_DIR = 1
AD.SCAN_INTERVAL = 0.5 -- seconds between looks at the character list for new wearers
AD.LIMB_STEP = 0.000001 -- the game's limbDepthOffset for held items (client Item.cs:505)
AD.HELD_CLASS = "Barotrauma.Item"
AD.HELD_METHOD = "<Draw>g__GetHeldItemDepth|50_3"
AD.HELD_TYPES = { "Barotrauma.LimbType", "Barotrauma.Items.Components.Holdable", "System.Single" }

function AD.reset()
    AD.records = {} -- character ID -> { character, id, want }
    AD.timer = 0
end

-- Turns the feature off for the session, logging the reason once. Every tracked character gets the
-- game's order back, one at a time, best effort.
function AD.fail(err)
    if AD.enabled == false then return end
    AD.enabled = false
    UAP.Log("arm depth off: " .. tostring(err))
    for _, rec in pairs(AD.records or {}) do pcall(AD.restore, rec.character) end
    AD.records = {}
end

-- Reading the world -----------------------------------------------------------------------------------

-- True for a human character with an item in a hand-prosthetic slot.
function AD.wears_arm(character)
    if character.IsHuman ~= true then return false end
    local inventory = character.Inventory
    if inventory == nil then return false end
    for _, side in ipairs(UAP.SIDES) do
        if inventory.GetItemInLimbSlot(InvSlotType[side.prosthetic]) ~= nil then return true end
    end
    return false
end

-- The two limbs of a pair, severed ones included (so a severed limb gets its depth back too), or nil.
local function pair_limbs(anim, pair)
    local left = anim.GetLimb(LimbType[pair.left], false)
    local right = anim.GetLimb(LimbType[pair.right], false)
    if left == nil or right == nil then return nil end
    return { left = left, right = right }
end

-- The character's three pairs, or nil when one of the six limbs is missing (it is then left alone).
local function arm_limbs(character)
    local anim = character.AnimController
    if anim == nil then return nil end
    local out = {}
    for i, pair in ipairs(AD.PAIRS) do
        out[i] = pair_limbs(anim, pair)
        if out[i] == nil then return nil end
    end
    return out
end

-- "game" when the pair's base sprites are in the game's order, "swapped" when exchanged, nil when that
-- cannot be told (a sprite missing, equal defaults or equal depths). Human limbs have no deformable
-- sprite, so Limb.Sprite is the base sprite (GetActiveSprite, client Limb.cs:188-190).
function AD.pair_state(pair)
    local left, right = pair.left.Sprite, pair.right.Sprite
    if left == nil or right == nil then return nil end
    local game = pair.right.DefaultSpriteDepth - pair.left.DefaultSpriteDepth
    local now = right.Depth - left.Depth
    if game == 0 or now == 0 then return nil end
    if (game > 0) == (now > 0) then return "game" end
    return "swapped"
end

-- The sprites the game gives a limb's depth: the base sprite and each exclusive conditional sprite.
local function sprites_of(limb)
    local out = { limb.Sprite }
    for _, conditional in ipairs(UAP.to_array(limb.ConditionalSprites)) do
        if conditional.Exclusive == true then out[#out + 1] = conditional.ActiveSprite end
    end
    return out
end

local function exchange(pair)
    local left, right = pair.left.Sprite.Depth, pair.right.Sprite.Depth
    for _, sprite in ipairs(sprites_of(pair.left)) do sprite.Depth = right end
    for _, sprite in ipairs(sprites_of(pair.right)) do sprite.Depth = left end
end

-- Writing ---------------------------------------------------------------------------------------------

-- Puts each pair of the character's arms in `want` ("game" or "swapped"). Returns how many pairs were
-- exchanged.
function AD.set(character, want)
    local limbs = arm_limbs(character)
    if limbs == nil then return 0 end
    local changed = 0
    for _, pair in ipairs(limbs) do
        local state = AD.pair_state(pair)
        if state ~= nil and state ~= want then
            exchange(pair)
            changed = changed + 1
        end
    end
    return changed
end

function AD.restore(character)
    if character.Removed == true then return 0 end
    return AD.set(character, "game")
end

-- At load: every human not wearing an arm prosthetic gets the game's order back, for one left exchanged
-- by an earlier copy of this script (vanilla never exchanges, so nobody else is written). Wearers are
-- left to the first think, which sets them by their facing.
function AD.restore_all()
    for _, character in ipairs(UAP.to_array(Character.CharacterList or {})) do
        if character.IsHuman == true and not AD.wears_arm(character) then AD.restore(character) end
    end
end

-- One frame for one tracked wearer. Facing away from SWAP_DIR and already in the game's order: nothing
-- read; facing SWAP_DIR and already exchanged: the upper-arm pair is read to catch a rewrite by the game,
-- and all three pairs are set only when it shows one (a rewrite always writes every limb).
local function follow(rec)
    local character = rec.character
    local want = character.AnimController.Dir * AD.SWAP_DIR > 0 and "swapped" or "game"
    if want == rec.want then
        if want == "game" then return end
        local upper = pair_limbs(character.AnimController, AD.PAIRS[1])
        if upper ~= nil and AD.pair_state(upper) == "swapped" then return end
    end
    AD.set(character, want)
    rec.want = want
end

local function step(delta)
    AD.timer = AD.timer - (tonumber(delta) or 0)
    if AD.timer <= 0 then
        AD.timer = AD.SCAN_INTERVAL
        for _, character in ipairs(UAP.to_array(Character.CharacterList or {})) do
            local id = character.ID
            if AD.records[id] == nil and character.Removed ~= true and AD.wears_arm(character) then
                AD.records[id] = { character = character, id = id }
            end
        end
    end
    for id, rec in pairs(AD.records) do
        local character = rec.character
        if character.Removed == true then
            AD.records[id] = nil -- removed with its limbs: nothing to give back
        elseif not AD.wears_arm(character) then
            AD.records[id] = nil
            AD.restore(character)
        else
            follow(rec)
        end
    end
end

-- Hooks and the patch ---------------------------------------------------------------------------------

-- think (client): once a frame. Idle (no wearer) it only counts down to the next scan.
function AD.update(delta)
    if AD.enabled ~= true then return end
    local ok, err = pcall(step, delta)
    if not ok then AD.fail(err) end
end

-- Round start and end, and LuaCs stopping (cl_reloadlua): every tracked character gets the game's order
-- back and is forgotten; the next scan finds the wearers again.
function AD.on_round_change()
    if AD.enabled ~= true then return end
    -- One at a time, so a character that raises does not leave the ones after it exchanged.
    local failed
    for _, rec in pairs(AD.records) do
        local ok, err = pcall(AD.restore, rec.character)
        if not ok and failed == nil then failed = err end
    end
    AD.reset()
    if failed ~= nil then AD.fail(failed) end
end

local function same(a, b)
    return a ~= nil and b ~= nil and a.ID == b.ID
end

-- The depth the game would give an item held against `arm` if `arm` were the front arm (`front`, the
-- game's right-hand rule) or the back one (its left-hand rule), step by step as client Item.cs:503-540
-- does: the arm's depth and the ladder offset, nudged behind the front arm or in front of the back one;
-- kept behind (front) or in front of (back) everything worn on that arm; then kept in front of (front)
-- or behind (back) the head.
function AD.held_depth(anim, arm, front)
    local step_size = AD.LIMB_STEP
    local offset = anim.GetDepthOffset()
    local base = arm.ActiveSprite.Depth
    local depth = base + offset + step_size * 2 * (front and 1 or -1)
    for _, wearable in ipairs(UAP.to_array(arm.WearingItems)) do
        if wearable.IsActive == true and wearable.Sprite ~= nil then
            local worn = wearable.InheritLimbDepth == true and (base + wearable.RelativeDepth) or wearable.Sprite.Depth
            if front then depth = math.max(worn + step_size, depth) else depth = math.min(worn - step_size, depth) end
        end
    end
    local head = anim.GetLimb(LimbType.Head)
    if head ~= nil and head.Sprite ~= nil then
        local head_depth = head.Sprite.Depth + offset
        if front then depth = math.min(head_depth - step_size, depth) else depth = math.max(head_depth + step_size, depth) end
    end
    return depth
end

-- The held item's depth when its holder is tracked and its upper arms are exchanged now, else nil.
local function held(ptable)
    local holdable = ptable["holdable"]
    local picker = holdable.Picker
    if picker == nil or AD.records[picker.ID] == nil then return nil end
    local anim = picker.AnimController
    local left, right = anim.GetLimb(LimbType.LeftArm), anim.GetLimb(LimbType.RightArm)
    if left == nil or right == nil or left.ActiveSprite == nil or right.ActiveSprite == nil then return nil end
    if AD.pair_state({ left = left, right = right }) ~= "swapped" then return nil end
    local front_left = left.Sprite.Depth < right.Sprite.Depth
    local item, inventory = holdable.Item, picker.Inventory
    local in_left = same(inventory.GetItemInLimbSlot(InvSlotType.LeftHand), item)
    local in_right = same(inventory.GetItemInLimbSlot(InvSlotType.RightHand), item)
    local use_left
    if in_left and in_right then
        use_left = front_left -- two-handed: held by the front arm's hand, between the arms
    elseif in_left or in_right then
        use_left = in_left
    else
        return nil
    end
    return AD.held_depth(anim, use_left and left or right, use_left == front_left)
end

-- After-patch on Item.GetHeldItemDepth(LimbType limb, Holdable holdable, float depth). Returns the new
-- depth only for a holder whose arms are exchanged; otherwise nothing, so the game's value stands (any
-- returned value, nil included, would replace it: LuaPatcherService.cs:550-580).
function AD.on_held_depth(_, ptable)
    if AD.enabled ~= true or next(AD.records) == nil then return end
    local ok, result = pcall(held, ptable)
    if not ok then
        AD.fail(result)
        return
    end
    if result ~= nil then return result end
end

-- Install ----------------------------------------------------------------------------------------------

-- Registers the think, the round and stop hooks and the held-item patch on a client (single player, a
-- multiplayer client, a host's own game); nothing without one. A failure turns the feature off.
function AD.install(client)
    AD.reset()
    if client ~= true then
        AD.enabled = false
        return
    end
    AD.enabled = true
    local ok, err = pcall(function()
        Hook.Patch("ProstheticsPlus.armDepthHeld", AD.HELD_CLASS, AD.HELD_METHOD, AD.HELD_TYPES, AD.on_held_depth,
            Hook.HookMethodType.After)
        Hook.Add("think", "ProstheticsPlus.armDepthThink", AD.update)
        Hook.Add("roundStart", "ProstheticsPlus.armDepthRoundStart", AD.on_round_change)
        Hook.Add("roundEnd", "ProstheticsPlus.armDepthRoundEnd", AD.on_round_change)
        Hook.Add("stop", "ProstheticsPlus.armDepthStop", AD.on_round_change)
        AD.restore_all()
    end)
    if not ok then
        AD.fail(err)
        return
    end
    UAP.Log("arm depth on")
end
