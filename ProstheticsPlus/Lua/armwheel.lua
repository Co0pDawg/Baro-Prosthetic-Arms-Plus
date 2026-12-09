-- ArmWheel: a tool wheel for prosthetic arms with several modes. It serves every item with a
-- SwappableProsthetic component worn in a hand-prosthetic slot of the local player's character, with
-- no item ids and no fixed mode counts: the modes are the bare hand (0) plus one per tool in the
-- arm's own tool list. A tap of the arm's mode key cycles as vanilla does (on release); holding the
-- key opens a wheel around the cursor, and releasing it picks the highlighted mode (nothing when the
-- cursor is back in the centre); the key hit while Shift is held puts the arm's tool away (the bare
-- hand, mode 0) at once. Client-side only.
--
-- This file is shared: each mod that wants the wheel ships an unchanged copy and runs it on clients
-- with dofile. Contract for those mods (kept by newer copies):
--   ArmWheel.VERSION   number. The newest copy wins: a copy whose VERSION is not higher than the
--                      installed one does nothing; a higher one replaces it (the hook and patch
--                      identifiers are fixed, and LuaCs replaces a hook or patch of the same
--                      identifier, LuaPatcherService.cs:683-722).
--   ArmWheel.active    true while this copy's hooks are installed and the wheel has not turned
--                      itself off; false on a dedicated server, after a failure and once a newer
--                      copy has replaced it.
--   ArmWheel.request_mode(arm_item, mode[, component]) -> boolean
--                      asks for mode `mode` (0 = bare hand, N = the arm's N-th tool) on an arm the
--                      local controlled character wears in a hand-prosthetic slot. Single player:
--                      sets it directly; multiplayer (a joined client and the host, whose game is a
--                      client of its own server, MainMenuScreen.cs:1162-1165): asks the server
--                      through the arm's own client event. `component`, when given, is the arm's
--                      SwappableProsthetic (else it is looked up in the arm's components). True when
--                      the request was made; false when the wheel is not active, the arm is not worn
--                      that way, the arm's mode is forced (ForceMode), the wearer is incapacitated or
--                      has locked hands (vanilla's own gates, SwappableProsthetic.cs:91-92), its tools
--                      are not known yet, or the mode is not a whole number in 0..tools or is the
--                      current one. Pause, menus, text boxes and the health window are the wheel's
--                      own concern, not checked here.
--   ArmWheel.release() (from version 2) frees what the copy holds (its cached sprites). A copy
--                      that replaces an older one sets the old one's `active` to false and calls its
--                      release() when it has one, before installing.
--   ArmWheel.add_light_provider(name, provider) -> boolean  (from version 3)
--                      registers a light provider under the string `name` (a later call with the
--                      same name replaces it); false, and nothing registered, unless `name` is a
--                      string and `provider` a table with the functions state and toggle:
--                        provider.state(arm_item) -> on[, hint]  asked each time the wheel opens on
--                          an arm: nil when this provider has no switchable light for that arm,
--                          else true or false (whether the light is on), and optionally a hint
--                          string, shown in the hub under the light slice in place of "release to
--                          select"; with a hint the slice is drawn dimmed (the light is switched but
--                          cannot shine, e.g. "no battery");
--                        provider.toggle(arm_item)  called when the light slice is picked.
--                      Providers are asked in name order and the first that answers gets the light
--                      slice, in single player and in multiplayer alike (a provider reaches its own
--                      server). An arm no provider answers for keeps the version-2 slice: its own
--                      LightComponents, flipped directly, single player only. A provider that
--                      raises is skipped with one log line ([ArmWheel] light provider <name> ...);
--                      the wheel stays on. Callable whether or not the wheel is active.
--   ArmWheel.light_providers  (from version 3) the registered providers by name. A copy that
--                      replaces an older one keeps the older one's providers.
--   Text keys (optional, in any mod's texts): armwheel.<arm identifier>.mode<N> labels mode N of that
--   arm (N = 0 for the bare hand); armwheel.hand labels every arm's bare hand; armwheel.light.on and
--   armwheel.light.off (from version 2) label the light slice. Without them the hub names a slice
--   after the tool, "Hand", "Light: on" or "Light: off". A slice shows only an icon; its name appears
--   in the hub while it is highlighted.
--
-- Version 4: Shift + an arm's mode key asks for the bare hand (mode 0, as request_mode) on the frame the
-- key is hit, with no tap and no wheel; without Shift the keys work as in version 3. Everything in the
-- version-3 contract is unchanged.
--
-- Version 3: light providers (ArmWheel.add_light_provider above), so a mod whose arms have no
-- LightComponents of their own, or that switches its light through its own server code, gets the
-- light slice in single player and multiplayer. Everything in the version-2 contract is unchanged.
--
-- Version 2: the look (a ring in the sonar display's own art, one icon per slice, the highlighted
-- name in the hub) and two fixes from the first in-game run of version 1:
--   * No icons ("attempt to index a nil value" in the icon draw): version 1 passed SpriteEffects.None,
--     and the global SpriteEffects is nil in game. LuaCs makes it with CreateStatic (LibClient.lua:25),
--     which returns nil for a type nobody registered, and its registrar skips every enum
--     (DefaultLuaRegistrar.cs:78). Sprite.Draw is now called with six arguments and the effects
--     argument left to its default; each slice falls back from the inventory icon to the sprite to
--     a neutral placeholder icon on its own.
--   * Long names (each tool's full item name): the version-1 lookup works against the installed game's
--     TextManager and LuaCs's MoonSharp. The game had been started before the mod's new texts were
--     copied in, and the Lua reruns at every round start while text files load only with the content
--     packages (TextFile.cs, LoadFile), so the keys were not loaded. The lookup is now one
--     TextManager.Get(key) whose Value is "" when no loaded text has the key (TagLString.cs:44-95),
--     which also keeps the English label for a player in another language (ContainsTag looked only
--     in the current language, TextManager.cs:217-225).
--
-- Game art (all referenced from the player's install by path, nothing shipped; loaded once, the
-- first time the wheel opens, with Sprite(file, origin) or Sprite(file, sourceRect, origin, 0),
-- Sprite.cs:194-202; a file that does not load gives a sprite without a texture, and that piece is
-- drawn with the game's primitives instead):
--   disc   Content/Items/Command/sonarBackground.png, whole texture (1024x1024, disc radius 492):
--          the sonar display's ScreenBackground (command.xml:39, drawn by Sonar.cs:892). The dark band
--          under the ring, and again, small, as the hub.
--   ring   Content/Items/Command/sonarOverlay.png, whole texture (1024x1024, pale line at radius
--          429, tick marks inside it): the sonar display's ScreenOverlay (command.xml:38, Sonar.cs:979).
--   line   Content/Items/Command/NavUI.png 181,141,109,4: the sonar's LineSprite (command.xml:45,
--          Sonar.cs DrawLineSprite). The dividers between slices.
--   glow   Content/UI/UIAtlasGeneral.png 508,898,121,120: GUIStyle.UIGlowSolidCircular
--          (style.xml:86). The soft dim behind the wheel, the green glow behind the highlighted
--          slice's icon, and the current-mode pip on the rim.
--   hands  Content/UI/InventoryUIAtlas.png 634,0,128,128 and 762,0,128,128: the left and right hand
--          inventory slot icons, InventorySlot.LeftHand / RightHand (style.xml:1810-1815). The bare
--          hand's slice, on the side the arm is worn.
--   light  Content/Items/InventoryIconAtlas.png 704,320,64,64: the flashlight's InventoryIcon
--          (Content/Items/Tools/tools.xml:786). The light slice, in GUIStyle.Green while the light is
--          on and dimmed while it is off or its provider gives a hint (it cannot shine).
--   placeholder  Content/UI/CommandUIAtlas.png 639,926,128,80: the bag slot icon, InventorySlot.Bag
--          (style.xml:1806-1808). A slice whose tool has no usable icon (or whose icons fail to draw).
--   icons  each tool's own InventoryIcon (client ItemPrefab.cs), else its Sprite; a sprite under 4 px
--          (a hidden tool's 1x1) counts as none.
-- Fonts and colours come from the game's GUI style (Content/UI/style.xml): the highlighted name in
-- GUIStyle.SubHeadingFont in GUIStyle.Green (Cancel in TextColorDim), the hint in SmallFont, the
-- dividers in TextColorNormal. The hub's text is fitted inside the hub (see hub_text): the name on one
-- line, else two, else in the small font, measured with the font's own MeasureString. Primitives
-- (GUI.DrawLine, in those colours) only where a sprite did not load.
--
-- Engine facts it relies on (Barotrauma 1.15.34.1 source):
--   * The arm cycles on the key-down edge of InputType.PreviousFireMode (left-hand arm) or
--     NextFireMode (right-hand arm) in SwappableProsthetic.UpdateLocalControls(Character, InvSlotType)
--     (client SwappableProsthetic.cs:88-135), after its gates: the wearer is the controlled
--     character, not incapacitated, hands not locked, ForceMode -1, tools known (:90-93), and no other
--     item taking the fire-mode keys (:78-86, :97-98). Next mode = (Mode + 1) mod (tools + 1).
--   * A Before-patch skips that method only on the frame this arm's key is hit and vanilla would
--     cycle; on every other frame vanilla runs. Skipping one frame only delays its tooltip refresh
--     (:105-122) by a frame, since the flag stays set.
--   * Shift is the game's own shift state, PlayerInput.IsShiftDown() (client PlayerInput.cs:462-465:
--     either Shift key held, read from the keyboard, not from a binding). The game binds Run to left
--     Shift by default (GameSettings.cs:326), so the mode key hit while running also asks for the bare
--     hand.
--   * Single player: the public CurrentMode setter calls SetMode (shared SwappableProsthetic.cs:37-47),
--     as vanilla does (:133). Multiplayer: vanilla sets the private requestedMode and raises the
--     component's client event (:126-130, written by ClientEventWrite :153-162). Item.CreateClientEvent
--     is generic, so this calls Networking.CreateEntityEvent(item, Item.ComponentStateEventData(
--     component, nil)) (LuaCs NetworkingService.cs:378-381, GameClient.cs:2867-2879; the data is what
--     CreateClientEvent builds, client Item.cs:2367-2386, and Item.ClientEventWrite reads, :2205-2215).
--   * Character.IsKeyHit / IsKeyDown read the player's own bindings (Character.cs:1955, 1997); menus
--     and text boxes reset them, which looks like a release, so "when not to act" is checked first.
--   * The wheel is drawn from an After-patch on GUI.Draw(Camera, SpriteBatch) (GUI.cs:279), inside the
--     screen's SpriteBatch.Begin with the default premultiplied alpha blending (GameScreen.cs:184), so
--     translucent colours are premultiplied here. GUI.Scale is the HUD scale (GUI.cs:99).
-- Every registration and engine call is wrapped: an error logs "[ArmWheel] tool wheel off: <error>"
-- once and the wheel stops acting for the session, so vanilla cycling is back.

local VERSION = 4

if type(ArmWheel) == "table" and type(ArmWheel.VERSION) == "number" and ArmWheel.VERSION >= VERSION then
    return
end

-- An older copy is being replaced: stop it and let it free what it holds. Its patches and think hook
-- are replaced by install below, under the same identifiers.
local previous = ArmWheel
if type(previous) == "table" then
    previous.active = false
    previous.press = nil
    if type(previous.release) == "function" then pcall(previous.release) end
end

local AW = { VERSION = VERSION, active = false, light_providers = {} }
if type(previous) == "table" and type(previous.light_providers) == "table" then
    AW.light_providers = previous.light_providers
end
ArmWheel = AW

AW.HOLD_TIME = 0.25 -- seconds; a shorter press is a tap
AW.HAND_LABEL = "Hand"
AW.CANCEL_LABEL = "Cancel"
AW.HINT_PICK = "release to select"
AW.HINT_KEEP = "release to keep mode"
AW.LIGHT_ON, AW.LIGHT_OFF = "Light: on", "Light: off"
AW.ELLIPSIS = "..."
AW.CHAR_WIDTH = 7 -- estimated pixels per character, when a font cannot measure
AW.MIN_ICON_SOURCE = 4 -- pixels; a smaller sprite is a placeholder, not an icon
AW.HOOK = "ArmWheel.think"
AW.PATCH_CONTROLS = "ArmWheel.updateLocalControls"
AW.PATCH_DRAW = "ArmWheel.guiDraw"
AW.SWAPPABLE = "Barotrauma.SwappableProsthetic"
AW.EVENT_DATA = "Barotrauma.Item+ComponentStateEventData"
AW.DIALOGS = "Barotrauma.ConversationAction"
AW.SPRITE = "Barotrauma.Sprite"
AW.RECTANGLE = "Microsoft.Xna.Framework.Rectangle"
-- Each hand-prosthetic slot, the mode key vanilla gives it (SwappableProsthetic.cs:14-16) and the hand
-- icon of its side.
AW.SIDES = {
    { slot = "LeftHandProsthetic", input = "PreviousFireMode", hand = "left_hand" },
    { slot = "RightHandProsthetic", input = "NextFireMode", hand = "right_hand" },
}

-- The wheel's layout at GUI scale 1, in pixels from its centre (the approved mockup: a ring about
-- 300 px across). tools/preview_wheel.ps1 draws the offline preview from the same numbers in its
-- $Layout table: the two tables must match (tests/test_medic_arm.py compares them).
AW.LAYOUT = {
    dim_radius = 190, -- the soft dim behind the wheel
    disc_radius = 150, -- the dark band's outer edge (sonarBackground's disc)
    line_radius = 136, -- the pale line (sonarOverlay's ring); its ticks run inside it
    slice_inner = 66, -- slices run from the hub ...
    slice_outer = 112, -- ... to inside the ticks
    icon_radius = 89, -- each slice's icon centre
    icon_size = 40, -- largest icon; smaller when the slices are narrow
    icon_share = 0.62, -- at most this share of a slice's width at icon_radius
    hub_radius = 62, -- the hub, which is also the dead zone: releasing there picks nothing
    pip_radius = 143, -- the current mode's marker, on the band
    pip_size = 12,
    glow_share = 1.5, -- the highlight glow, as a multiple of the icon size
    divider_width = 3,
    hub_inset = 4, -- the hub's text stays this far inside its rim
    text_gap = 2, -- between the hub's name and its hint
}
AW.DEAD_ZONE = AW.LAYOUT.hub_radius

-- The game's art (see the comment block at the top). `radius` is the radius in texture pixels that
-- the layout's radius of the same name maps to.
AW.ART = {
    disc = { file = "Content/Items/Command/sonarBackground.png", radius = 492 },
    ring = { file = "Content/Items/Command/sonarOverlay.png", radius = 429 },
    line = { file = "Content/Items/Command/NavUI.png", rect = { 181, 141, 109, 4 }, origin = { 0, 0.5 } },
    glow = { file = "Content/UI/UIAtlasGeneral.png", rect = { 508, 898, 121, 120 } },
    left_hand = { file = "Content/UI/InventoryUIAtlas.png", rect = { 634, 0, 128, 128 } },
    right_hand = { file = "Content/UI/InventoryUIAtlas.png", rect = { 762, 0, 128, 128 } },
    light = { file = "Content/Items/InventoryIconAtlas.png", rect = { 704, 320, 64, 64 } },
    placeholder = { file = "Content/UI/CommandUIAtlas.png", rect = { 639, 926, 128, 80 } },
}
-- Opacity of each translucent piece (premultiplied when drawn).
AW.ALPHA = { dim = 0.55, glow = 0.45, divider = 0.85, band = 0.8, idle = 0.85, light_off = 0.45 }
-- The GUI style's own fallbacks (GUIStyle.cs:83, 130, 133), used when the style cannot be read.
AW.FALLBACK_COLORS = {
    green = { 154, 213, 163, 255 },
    text = { 228, 217, 167, 255 },
    dim = { 153, 153, 153, 153 },
}

local atan2 = math.atan2 or math.atan -- Lua 5.2 / MoonSharp have atan2; 5.3+ take two arguments in atan

function AW.log(message)
    print("[ArmWheel] " .. message)
end

-- Turns the wheel off for the session, logging the reason once.
function AW.fail(err)
    AW.press = nil
    AW.active = false
    if AW.failed then return end
    AW.failed = true
    AW.log("tool wheel off: " .. tostring(err))
end

-- Logs a drawing problem once per key for the session; the wheel keeps working.
function AW.note(key, message)
    AW.noted = AW.noted or {}
    if AW.noted[key] then return end
    AW.noted[key] = true
    AW.log(message)
end

local function to_array(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function components_named(item, name)
    local out = {}
    for _, component in ipairs(to_array(item.Components)) do
        if tostring(component.Name) == name then out[#out + 1] = component end
    end
    return out
end

-- The item's SwappableProsthetic component, or nil. Looked up by Name: it lives in the Barotrauma
-- namespace, which GetComponentString does not search.
function AW.swappable_of(item)
    return components_named(item, "SwappableProsthetic")[1]
end

-- The arm's tools in mode order (linkedItems, SwappableProsthetic.cs:26; nil until known).
function AW.tools(component)
    return to_array(component.linkedItems)
end

-- The AW.SIDES entry of the hand-prosthetic slot `character` wears `item` in, or nil.
function AW.worn_side(item, character)
    local inventory = character.Inventory
    if inventory == nil then return nil end
    for _, side in ipairs(AW.SIDES) do
        if inventory.IsInLimbSlot(item, InvSlotType[side.slot]) == true then return side end
    end
    return nil
end

function AW.is_mp_client()
    return Game.IsMultiplayer == true
end

-- False when the wheel must leave the keys to vanilla: the game paused; anything for which the game
-- itself resets the character's keys (client Character.cs:297-309: Character.DisableControls, an
-- input-blocking menu, GUI.cs:228-236: the pause and settings menus, the console, the tab menu, the
-- social overlay, a paused game mode, the campaign interface or slideshow; or an event dialog,
-- ConversationAction.IsDialogOpen); a text box focused; the health window open; or the character
-- dead, unconscious or paralysed (IsIncapacitated, Character.cs:1131), stunned or with locked hands.
-- A reset key reads as released, so a press is checked here before its release counts.
function AW.can_act(character)
    if character == nil then return false end
    if Game.Paused == true or GUI.GUI.PauseMenuOpen == true or GUI.GUI.SettingsMenuOpen == true then
        return false
    end
    if GUI.GUI.InputBlockingMenuOpen == true or Character.DisableControls == true then return false end
    if AW.dialogs.IsDialogOpen == true then return false end
    local dispatcher = GUI.GUI.KeyboardDispatcher
    if dispatcher ~= nil and dispatcher.Subscriber ~= nil then return false end
    if CharacterHealth.OpenHealthWindow ~= nil then return false end
    if character.IsDead == true or character.IsIncapacitated == true or character.LockHands == true then
        return false
    end
    if (tonumber(character.Stun) or 0) > 0 then return false end
    return true
end

-- Vanilla's own gates on this arm, beyond the character's (client SwappableProsthetic.cs:92-98).
function AW.vanilla_gates(component)
    if (tonumber(component.ForceMode) or -1) > -1 then return false end
    if #AW.tools(component) == 0 then return false end
    if component.IsAnotherItemTakingFireModeInput() == true then return false end
    return true
end

-- Registers Item.ComponentStateEventData and builds one, so a failure shows before any key is taken.
local function prepare_event_data()
    if AW.event_data ~= nil then return end
    LuaUserData.RegisterType(AW.EVENT_DATA)
    local event_data = LuaUserData.CreateStatic(AW.EVENT_DATA, true)
    event_data(nil, nil)
    AW.event_data = event_data
end

local function raise_mode_event(arm, component, mode)
    prepare_event_data() -- normally done by install; here if the game turned multiplayer since
    component.requestedMode = mode
    Networking.CreateEntityEvent(arm, AW.event_data(component, nil))
end

local function try_request(arm, mode, component)
    local controlled = Character.Controlled
    if arm == nil or controlled == nil or AW.worn_side(arm, controlled) == nil then return false end
    if controlled.IsIncapacitated == true or controlled.LockHands == true then return false end
    component = component or AW.swappable_of(arm)
    if component == nil then return false end
    if (tonumber(component.ForceMode) or -1) > -1 then return false end
    local count = #AW.tools(component)
    if count == 0 or type(mode) ~= "number" or mode % 1 ~= 0 or mode < 0 or mode > count then return false end
    if mode == component.Mode then return false end
    if AW.is_mp_client() then
        raise_mode_event(arm, component, mode)
    else
        component.CurrentMode = mode
    end
    return true
end

-- Public: see the contract at the top. Errors turn the wheel off and return false.
function AW.request_mode(arm, mode, component)
    if AW.active ~= true then return false end
    local ok, result = pcall(try_request, arm, mode, component)
    if not ok then
        AW.fail(result)
        return false
    end
    return result
end

-- Public: see the contract at the top.
function AW.add_light_provider(name, provider)
    if type(name) ~= "string" or type(provider) ~= "table" then return false end
    if type(provider.state) ~= "function" or type(provider.toggle) ~= "function" then return false end
    AW.light_providers[name] = provider
    return true
end

-- The light slice's entry for an arm: from the first provider (in name order) that answers, else
-- from the arm's own LightComponents (single player only, as in version 2), else nil.
local function light_entry(arm)
    local names = {}
    for name in pairs(AW.light_providers) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local provider = AW.light_providers[name]
        local ok, on, hint = pcall(provider.state, arm)
        if not ok then
            AW.note("provider " .. name, "light provider " .. name .. " skipped: " .. tostring(on))
        elseif on ~= nil then
            if type(hint) ~= "string" or hint == "" then hint = nil end
            return { provider = provider, provider_name = name, on = on == true, hint = hint }
        end
    end
    local lights = components_named(arm, "LightComponent")
    if #lights > 0 and not AW.is_mp_client() then return { on = lights[1].IsOn == true } end
    return nil
end

-- Public: see the contract at the top. Removes each cached sprite (Sprite.Remove, Sprite.cs:244).
function AW.release()
    local art = AW.art
    AW.art = nil
    if type(art) ~= "table" then return end
    for _, sprite in pairs(art) do
        if sprite then pcall(sprite.Remove) end
    end
end

-- Before-patch body: takes this arm's key on the frame it is hit, when vanilla would cycle.
function AW.take_key(component, ptable)
    if AW.press ~= nil then return end
    local wearer = ptable["wearer"]
    local controlled = Character.Controlled
    if wearer == nil or controlled == nil or wearer.ID ~= controlled.ID then return end
    local side = AW.worn_side(component.Item, wearer)
    if side == nil or wearer.IsKeyHit(InputType[side.input]) ~= true then return end
    if not AW.can_act(wearer) or not AW.vanilla_gates(component) then return end
    -- Skip vanilla's cycle on this one frame: the press becomes a tap or a wheel in AW.update.
    ptable.PreventExecution = true
    -- With Shift: the bare hand now (nothing when already there) and no press, so the release neither
    -- cycles nor opens the wheel.
    if PlayerInput.IsShiftDown() == true then
        AW.request_mode(component.Item, 0, component)
        return
    end
    AW.press = {
        arm = component.Item,
        component = component,
        side = side,
        input = InputType[side.input],
        held = 0,
        open = false,
    }
end

-- Before-patch on SwappableProsthetic.UpdateLocalControls(Character, InvSlotType). Returns nothing.
function AW.on_update_controls(instance, ptable)
    if AW.active ~= true then return end
    local ok, err = pcall(AW.take_key, instance, ptable)
    if not ok then AW.fail(err) end
end

-- The text of a key, else nil. A missing key gives a LocalizedString whose Value is "" (it is never
-- shown raw or logged); a key only in English gives the English text in another language
-- (TagLString.cs:44-95).
local function text(key)
    local value = TextManager.Get(key).Value
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

-- A sprite that can stand for an item in a slice: present and not a placeholder.
local function usable(sprite)
    if sprite == nil then return false end
    local rect = sprite.SourceRect
    return math.max(rect.Width, rect.Height) >= AW.MIN_ICON_SOURCE
end

-- An item's icon candidates in fallback order: its inventory icon, then its sprite. A candidate that
-- cannot be read is left out; the draw moves on to the next one if a draw fails.
local function icons_of(item)
    local out = {}
    for _, member in ipairs({ "InventoryIcon", "Sprite" }) do
        local ok, sprite = pcall(function() return item.Prefab[member] end)
        if ok then
            local fine, is_usable = pcall(usable, sprite)
            if fine and is_usable then out[#out + 1] = sprite end
        end
    end
    return out
end

local function color(rgba, alpha)
    alpha = alpha or 1
    return Color(math.floor(rgba[1] * alpha + 0.5), math.floor(rgba[2] * alpha + 0.5),
        math.floor(rgba[3] * alpha + 0.5), math.floor(rgba[4] * alpha + 0.5))
end

-- A style colour as {r, g, b, a}, or the style's own fallback.
local function style_color(name, fallback)
    local ok, c = pcall(function()
        local value = GUI.Style[name].Value
        return { tonumber(value.R), tonumber(value.G), tonumber(value.B), tonumber(value.A) }
    end)
    if ok and c[1] and c[2] and c[3] and c[4] then return c end
    return fallback
end

local function style_font(name)
    local ok, font = pcall(function() return GUI.Style[name] end)
    if ok then return font end
    return nil
end

-- Loads the game's art once per session (AW.art[key] is the sprite, or false when it did not load).
local function load_art()
    if AW.art ~= nil then return AW.art end
    local art = {}
    local sprite_type = LuaUserData.CreateStatic(AW.SPRITE, true)
    local rectangle = LuaUserData.CreateStatic(AW.RECTANGLE, true)
    for key, spec in pairs(AW.ART) do
        local ok, sprite = pcall(function()
            local origin = spec.origin or { 0.5, 0.5 }
            local made
            if spec.rect then
                local r = spec.rect
                made = sprite_type(spec.file, rectangle(r[1], r[2], r[3], r[4]), Vector2(origin[1], origin[2]), 0)
            else
                made = sprite_type(spec.file, Vector2(origin[1], origin[2]))
            end
            if made ~= nil and made.Texture == nil then
                pcall(made.Remove)
                made = nil
            end
            return made
        end)
        if ok and sprite ~= nil then
            art[key] = sprite
        else
            art[key] = false
            AW.note("art " .. key, "game art " .. spec.file .. " did not load, drawing that part plainly"
                .. (ok and "" or (": " .. tostring(sprite))))
        end
    end
    AW.art = art
    return art
end

-- The wheel's slice (1-based) at offset (dx, dy) from its centre, with n slices, slice 1 at the top
-- and the rest clockwise; nil inside the dead zone (AW.DEAD_ZONE unless given). Screen y grows down.
function AW.sector_at(dx, dy, n, dead_zone)
    dead_zone = dead_zone or AW.DEAD_ZONE
    if dx * dx + dy * dy < dead_zone * dead_zone then return nil end
    local step = 2 * math.pi / n
    local angle = atan2(dx, -dy)
    if angle < 0 then angle = angle + 2 * math.pi end
    return math.floor((angle + step / 2) / step) % n + 1
end

-- The point at `radius` pixels and `angle` radians (clockwise from the top) from (x, y).
local function polar(x, y, radius, angle)
    return x + radius * math.sin(angle), y - radius * math.cos(angle)
end

-- Builds the wheel when it opens: the slices (bare hand, each tool in mode order, and the light
-- switch when a light provider answers for the arm, or the arm has lights of its own and the game is
-- not multiplayer), their labels, icons and places, and the style. Nothing is looked up again until
-- the next opening.
-- Every slice's icon list ends with the placeholder, so a slice never falls back to text.
function AW.open(press)
    local arm, component = press.arm, press.component
    local id = tostring(arm.Prefab.Identifier)
    local art = load_art()
    local function with_placeholder(icons)
        if art.placeholder then icons[#icons + 1] = art.placeholder end
        return icons
    end
    local entries = {
        {
            mode = 0,
            label = text(string.format("armwheel.%s.mode%d", id, 0)) or text("armwheel.hand") or AW.HAND_LABEL,
            icons = with_placeholder(art[press.side.hand] and { art[press.side.hand] } or {}),
        },
    }
    for n, tool in ipairs(AW.tools(component)) do
        entries[#entries + 1] = {
            mode = n,
            label = text(string.format("armwheel.%s.mode%d", id, n)) or tostring(tool.Name),
            icons = with_placeholder(icons_of(tool)),
        }
    end
    local light = light_entry(arm)
    if light ~= nil then
        local on = light.on
        entries[#entries + 1] = {
            light = true,
            on = on,
            hint = light.hint,
            provider = light.provider,
            provider_name = light.provider_name,
            label = on and (text("armwheel.light.on") or AW.LIGHT_ON) or (text("armwheel.light.off") or AW.LIGHT_OFF),
            icons = with_placeholder(art.light and { art.light } or {}),
        }
    end
    local scale = tonumber(GUI.GUI.Scale) or 1
    if scale <= 0 then scale = 1 end
    local L = AW.LAYOUT
    local mouse = PlayerInput.MousePosition
    local x, y = mouse.X, mouse.Y
    press.x, press.y, press.scale = x, y, scale
    press.dead_zone = L.hub_radius * scale
    press.current = component.Mode
    press.entries = entries
    local n = #entries
    local step = 2 * math.pi / n
    local slot = math.min(L.icon_size, L.icon_share * step * L.icon_radius, 0.8 * (L.slice_outer - L.slice_inner))
    press.slot = slot * scale
    for i, entry in ipairs(entries) do
        local angle = (i - 1) * step
        entry.angle = angle
        entry.cx, entry.cy = polar(x, y, L.icon_radius * scale, angle)
        entry.icon_at = 1
        if entry.mode ~= nil and entry.mode == press.current then press.current_entry = i end
    end
    press.view = {
        name_font = style_font("SubHeadingFont"),
        hint_font = style_font("SmallFont"),
        green = style_color("Green", AW.FALLBACK_COLORS.green),
        text = style_color("TextColorNormal", AW.FALLBACK_COLORS.text),
        dim = style_color("TextColorDim", AW.FALLBACK_COLORS.dim),
    }
    press.open = true
end

local function flip_lights(arm)
    local lights = components_named(arm, "LightComponent")
    if #lights == 0 then return end
    local on = lights[1].IsOn ~= true
    for _, light in ipairs(lights) do light.IsOn = on end
end

local function release(press)
    if press.open then
        local entry = press.highlighted and press.entries[press.highlighted]
        if entry == nil then return end
        if entry.light then
            if entry.provider ~= nil then
                local ok, err = pcall(entry.provider.toggle, press.arm)
                if not ok then
                    AW.note("provider " .. entry.provider_name .. " toggle",
                        "light provider " .. entry.provider_name .. " toggle failed: " .. tostring(err))
                end
            elseif not AW.is_mp_client() then
                flip_lights(press.arm)
            end
        else
            AW.request_mode(press.arm, entry.mode, press.component)
        end
        return
    end
    -- A tap: vanilla's next mode, with vanilla's gates checked again now.
    if not AW.vanilla_gates(press.component) then return end
    local count = #AW.tools(press.component)
    AW.request_mode(press.arm, (press.component.Mode + 1) % (count + 1), press.component)
end

-- One think step with a press in progress.
function AW.step(delta)
    local press = AW.press
    local controlled = Character.Controlled
    if not AW.can_act(controlled) or AW.worn_side(press.arm, controlled) ~= press.side then
        AW.press = nil -- cancelled: changes nothing
        return
    end
    local held = controlled.IsKeyDown(press.input) == true
    if held then
        press.held = press.held + delta
        if not press.open and press.held >= AW.HOLD_TIME then AW.open(press) end
    end
    if press.open then
        local mouse = PlayerInput.MousePosition
        press.highlighted = AW.sector_at(mouse.X - press.x, mouse.Y - press.y, #press.entries, press.dead_zone)
    end
    if held then return end
    AW.press = nil
    release(press)
end

-- think: follows the press. Does nothing (and reads nothing) without one.
function AW.update(delta)
    if AW.active ~= true or AW.press == nil then return end
    local ok, err = pcall(AW.step, tonumber(delta) or 1 / 60)
    if not ok then AW.fail(err) end
end

-- Drawing ------------------------------------------------------------------------------------------

-- Draws a piece of the game's art centred (or at its origin) on (x, y), `size` pixels across its
-- larger side, or `scale` when given. False when the art is missing or its draw failed (then it is
-- marked missing for the session and the caller draws a primitive).
local function draw_art(sb, key, x, y, tint, size, rotation, scale)
    local sprite = AW.art and AW.art[key]
    if not sprite then return false end
    local ok, err = pcall(function()
        local rect = sprite.SourceRect
        local s = scale
        if s == nil then
            s = size / math.max(rect.Width, rect.Height)
            s = Vector2(s, s)
        end
        sprite.Draw(sb, Vector2(x, y), tint, sprite.Origin, rotation or 0, s)
    end)
    if ok then return true end
    AW.art[key] = false
    AW.note("art " .. key, "game art " .. key .. " off: " .. tostring(err))
    return false
end

-- A circle of line segments: the fallback for the ring art.
local function circle(sb, x, y, radius, tint, width)
    local segments = 48
    local x0, y0 = polar(x, y, radius, 0)
    for k = 1, segments do
        local x1, y1 = polar(x, y, radius, k * 2 * math.pi / segments)
        GUI.GUI.DrawLine(sb, Vector2(x0, y0), Vector2(x1, y1), tint, 0, width)
        x0, y0 = x1, y1
    end
end

-- The size of `label` in `font` (GUIFont.MeasureString, GUIPrefab.cs), measured once per opening.
local function measure(press, font, label)
    press.sizes = press.sizes or {}
    local sizes = press.sizes[font or "default"] or {}
    press.sizes[font or "default"] = sizes
    local size = sizes[label]
    if size == nil then
        local ok, measured = pcall(function() return font.MeasureString(label) end)
        if ok and measured ~= nil and tonumber(measured.X) and tonumber(measured.Y) then
            size = { measured.X, measured.Y }
        else
            size = { #label * AW.CHAR_WIDTH * press.scale, 14 * press.scale }
        end
        sizes[label] = size
    end
    return size[1], size[2]
end

-- The width a text row spanning y0..y1 (offsets from the centre) may take inside a circle.
local function chord(radius, y0, y1)
    local edge = math.max(math.abs(y0), math.abs(y1))
    if edge >= radius then return 0 end
    return 2 * math.sqrt(radius * radius - edge * edge)
end

-- Ways to show `label`: one line, then each split into two lines at a space, most even first.
local function line_options(label)
    local out = { { label } }
    local splits = {}
    for i = 1, #label do
        if label:sub(i, i) == " " then
            splits[#splits + 1] = { label:sub(1, i - 1), label:sub(i + 1) }
        end
    end
    table.sort(splits, function(a, b)
        return math.max(#a[1], #a[2]) < math.max(#b[1], #b[2])
    end)
    for _, split in ipairs(splits) do out[#out + 1] = split end
    return out
end

-- Stacks the name rows over the hint rows, centred on the hub, and checks each row's width against
-- the hub's inner circle. Returns the rows with their offsets, or nil when one does not fit.
local function stack(press, rows, radius)
    local gap = AW.LAYOUT.text_gap * press.scale
    local total = 0
    for i, row in ipairs(rows) do
        row.w, row.h = measure(press, row.font, row.upper and string.upper(row.text) or row.text)
        total = total + row.h + ((i > 1 and rows[i - 1].block ~= row.block) and gap or 0)
    end
    local top = -total / 2
    for i, row in ipairs(rows) do
        if i > 1 and rows[i - 1].block ~= row.block then top = top + gap end
        row.y = top
        if row.w > chord(radius, top, top + row.h) then return nil end
        top = top + row.h
    end
    return rows
end

-- The hub's text for a name: the name in the heading font on one line, else on two, else in the
-- small font on one line, else on two, else cut short with an ellipsis; the hint (small font) on
-- one line, else on two, else left out. Every row fits the hub's inner circle at its height.
function AW.hub_text(press, name, hint)
    local view = press.view
    local radius = (AW.LAYOUT.hub_radius - AW.LAYOUT.hub_inset) * press.scale
    local fonts = { { font = view.name_font, upper = true }, { font = view.hint_font, upper = false } }
    local function rows_for(name_lines, style, hint_lines)
        local rows = {}
        for _, line in ipairs(name_lines) do
            rows[#rows + 1] = { text = line, font = style.font, upper = style.upper, block = "name" }
        end
        for _, line in ipairs(hint_lines or {}) do
            rows[#rows + 1] = { text = line, font = view.hint_font, upper = false, block = "hint" }
        end
        return rows
    end
    local hints = line_options(hint)
    hints[#hints + 1] = {}
    for _, hint_lines in ipairs(hints) do
        for _, style in ipairs(fonts) do
            for _, name_lines in ipairs(line_options(name)) do
                local rows = stack(press, rows_for(name_lines, style, hint_lines), radius)
                if rows then return rows end
            end
        end
    end
    local cut = name
    while #cut > 0 do
        cut = cut:sub(1, #cut - 1)
        local rows = stack(press, rows_for({ cut .. AW.ELLIPSIS }, fonts[2]), radius)
        if rows then return rows end
    end
    return {}
end

-- Draws one slice's icon, falling back along its candidates (the last is the placeholder); when
-- every one fails, a small ring of lines marks the slice.
local function draw_icon(sb, press, entry, tint)
    while entry.icons[entry.icon_at] ~= nil do
        local sprite = entry.icons[entry.icon_at]
        local ok, err = pcall(function()
            local rect = sprite.SourceRect
            local s = press.slot / math.max(rect.Width, rect.Height)
            sprite.Draw(sb, Vector2(entry.cx, entry.cy), tint, Vector2(rect.Width / 2, rect.Height / 2), 0, s)
        end)
        if ok then return end
        AW.note("icon " .. entry.label .. " " .. entry.icon_at, "icon of " .. entry.label .. " off: " .. tostring(err))
        entry.icon_at = entry.icon_at + 1
    end
    circle(sb, entry.cx, entry.cy, press.slot / 3, tint, 2 * press.scale)
end

function AW.draw(press, sb)
    local L, s, view = AW.LAYOUT, press.scale, press.view
    local x, y = press.x, press.y
    local entries, n = press.entries, #press.entries
    local white = Color(255, 255, 255, 255)
    local text_color = color(view.text)
    -- Dim, band and ring.
    draw_art(sb, "glow", x, y, color({ 0, 0, 0, 255 }, AW.ALPHA.dim), 2 * L.dim_radius * s)
    local disc = AW.ART.disc
    if not draw_art(sb, "disc", x, y, white, nil, 0, Vector2(L.disc_radius * s / disc.radius, L.disc_radius * s / disc.radius)) then
        circle(sb, x, y, (L.disc_radius + L.line_radius) / 2 * s, color({ 0, 0, 0, 255 }, AW.ALPHA.band),
            (L.disc_radius - L.line_radius) * s)
    end
    local highlighted = press.highlighted and entries[press.highlighted]
    if highlighted ~= nil then
        if not draw_art(sb, "glow", highlighted.cx, highlighted.cy, color(view.green, AW.ALPHA.glow), L.glow_share * press.slot) then
            circle(sb, highlighted.cx, highlighted.cy, press.slot * 0.6, color(view.green), 2 * s)
        end
    end
    local ring = AW.ART.ring
    if not draw_art(sb, "ring", x, y, white, nil, 0, Vector2(L.line_radius * s / ring.radius, L.line_radius * s / ring.radius)) then
        circle(sb, x, y, L.line_radius * s, text_color, 1.5 * s)
    end
    -- Dividers between slices.
    local step = 2 * math.pi / n
    local line = AW.ART.line
    local divider = color(view.text, AW.ALPHA.divider)
    for i = 1, n do
        local edge = (i - 1) * step + step / 2
        local x0, y0 = polar(x, y, L.slice_inner * s, edge)
        local length = (L.slice_outer - L.slice_inner) * s
        local stretch = Vector2(length / line.rect[3], L.divider_width * s / line.rect[4])
        if not draw_art(sb, "line", x0, y0, divider, nil, edge - math.pi / 2, stretch) then
            local x1, y1 = polar(x, y, L.slice_outer * s, edge)
            GUI.GUI.DrawLine(sb, Vector2(x0, y0), Vector2(x1, y1), divider, 0, L.divider_width * s)
        end
    end
    -- Hub.
    local hub = L.hub_radius * s / disc.radius
    if not draw_art(sb, "disc", x, y, white, nil, 0, Vector2(hub, hub)) then
        circle(sb, x, y, L.hub_radius * s, text_color, 1.5 * s)
    end
    -- Icons only: the light's in green while on and dimmed while off or unable to shine (a hint).
    for i, entry in ipairs(entries) do
        local tint
        if entry.light then
            tint = (entry.on and entry.hint == nil) and color(view.green) or color({ 255, 255, 255, 255 }, AW.ALPHA.light_off)
        else
            tint = (i == press.highlighted) and white or color({ 255, 255, 255, 255 }, AW.ALPHA.idle)
        end
        draw_icon(sb, press, entry, tint)
    end
    -- The current mode's pip on the band.
    local current = press.current_entry and entries[press.current_entry]
    if current ~= nil then
        local px, py = polar(x, y, L.pip_radius * s, current.angle)
        if not draw_art(sb, "glow", px, py, color(view.green), L.pip_size * s) then
            circle(sb, px, py, L.pip_size * s / 4, color(view.green), 2 * s)
        end
    end
    -- The hub's name and hint, fitted inside the hub (cached per slice and for the centre).
    local rows, name_color
    if highlighted ~= nil then
        highlighted.hub = highlighted.hub or AW.hub_text(press, highlighted.label, highlighted.hint or AW.HINT_PICK)
        rows, name_color = highlighted.hub, color(view.green)
    else
        press.cancel_hub = press.cancel_hub or AW.hub_text(press, AW.CANCEL_LABEL, AW.HINT_KEEP)
        rows, name_color = press.cancel_hub, color(view.dim)
    end
    local hint_color, clear = color(view.dim), color({ 0, 0, 0, 0 })
    for _, row in ipairs(rows) do
        -- The text's own background is a transparent colour, which DrawString skips (GUI.cs:1585-1595),
        -- so its argument types stay the ones version 1 used in game.
        GUI.GUI.DrawString(sb, Vector2(x - row.w / 2, y + row.y), row.text, row.block == "name" and name_color or hint_color,
            clear, 0, row.font, AW.upper_case.Inherit)
    end
end

-- After-patch on GUI.Draw(Camera, SpriteBatch): draws the wheel while it is open. Returns nothing.
function AW.on_draw(_, ptable)
    if AW.active ~= true then return end
    local press = AW.press
    if press == nil or not press.open then return end
    local ok, err = pcall(AW.draw, press, ptable["spriteBatch"])
    if not ok then AW.fail(err) end
end

-- Registers the types, patches and think hook on a client (single player or multiplayer: CLIENT is
-- true in both); a dedicated server registers nothing.
function AW.install()
    AW.active, AW.failed, AW.press, AW.event_data = false, false, nil, nil
    if CLIENT ~= true then
        AW.log("the tool wheel is client-side; nothing to do on a dedicated server")
        return
    end
    local ok, err = pcall(function()
        local descriptor = LuaUserData.RegisterType(AW.SWAPPABLE)
        LuaUserData.MakeFieldAccessible(descriptor, "linkedItems")
        LuaUserData.MakeFieldAccessible(descriptor, "requestedMode")
        LuaUserData.MakeMethodAccessible(descriptor, "IsAnotherItemTakingFireModeInput")
        AW.upper_case = LuaUserData.CreateEnumTable("Barotrauma.ForceUpperCase")
        LuaUserData.RegisterType(AW.DIALOGS)
        AW.dialogs = LuaUserData.CreateStatic(AW.DIALOGS)
        if AW.is_mp_client() then prepare_event_data() end
        local hook_type = Hook.HookMethodType
        Hook.Patch(AW.PATCH_CONTROLS, AW.SWAPPABLE, "UpdateLocalControls",
            { "Barotrauma.Character", "Barotrauma.InvSlotType" }, AW.on_update_controls, hook_type.Before)
        Hook.Patch(AW.PATCH_DRAW, "Barotrauma.GUI", "Draw",
            { "Barotrauma.Camera", "Microsoft.Xna.Framework.Graphics.SpriteBatch" }, AW.on_draw, hook_type.After)
        Hook.Add("think", AW.HOOK, AW.update)
    end)
    if not ok then
        AW.fail(err)
        return
    end
    AW.active = true
    AW.log("tool wheel on (v" .. AW.VERSION .. "): tap a prosthetic arm's mode key to cycle, hold it for a wheel,"
        .. " Shift + the key for the bare hand")
end

AW.install()
