-- Prosthetic Arms Plus: the arms, their tools, the arm flashlight, the tools' beams and the texts are
-- XML. This one start-up file loads five Lua features; without LuaCs the rest of the mod works (the
-- flashlight mode too; the beams stay off):
--   * the upgrade step (Lua/core.lua): utility arms saved with fewer tools get the missing ones (the
--     plasma cutter, crowbar and flashlight; new arms get all six tools from the XML);
--   * auto hand (Lua/autohand.lua): picking up something that needs the hand of one of the package's
--     arms stows the arm's tool, and the tool comes back when that hand is free;
--   * saw surgery (Lua/saw.lua): with the health window open, a double-click on a medic arm's saw in
--     its hand slot applies it like a vanilla bone saw;
--   * the tool wheel (Lua/armwheel.lua, shared unchanged with other arm mods, global ArmWheel): hold
--     an arm's mode key to pick a mode;
--   * the arm light (Lua/armlight.lua): the wheel's light slice switches the beam on the arm's tool in
--     hand, fed by the battery in the arm's flashlight.
--
-- Lua/Autorun (STANDARDS.md): runs only while the mod is enabled. CLIENT is true in single player and
-- on a multiplayer client, false on a dedicated server; a hosted game is a multiplayer client of its
-- own server process (MainMenuScreen.cs:1162-1165), so the host gets both columns below.
--
--   feature                          single player  joined client  dedicated server  host
--   upgrade step (think, hooks)      yes            no             yes               server process
--   auto hand pickup patch + think   yes            no             yes               server process
--   auto hand inventory-move patch   yes            yes (inert)    yes (inert)       both processes
--   saw surgery                      yes            yes            no                game (client)
--   tool wheel                       yes            yes            no                game (client)
--   arm light: beams, drain, switch  yes            no             yes (net message) server process
--   arm light: wheel slice           yes (direct)   yes (message)  no                game (client)
--
-- Order: the four scripts only define functions while they load (core, auto hand, saw, arm light;
-- nothing calls the game). Then the features register: auto hand before the upgrade step, as before,
-- then saw surgery, the tool wheel and the arm light (after the wheel, whose light provider it
-- registers), whose installs are wrapped and never raise, and only then the multiplayer-client return
-- and the upgrade step's own hooks. Those Hook.Add calls are not wrapped,
-- so a failure there can no longer keep the client-side features from loading, which it could not
-- when they were separate mods; and a joined client must reach the saw and the wheel before the return.

ProstheticArmsPlus = {}
ProstheticArmsPlus.Path = ...
ProstheticArmsPlus.VERSION = "1.0.0"

function ProstheticArmsPlus.Log(message)
    print("[ProstheticArmsPlus] " .. message)
end

local PAP = ProstheticArmsPlus

dofile(PAP.Path .. "/Lua/core.lua")
dofile(PAP.Path .. "/Lua/autohand.lua")
dofile(PAP.Path .. "/Lua/saw.lua")
dofile(PAP.Path .. "/Lua/armlight.lua")

PAP.reset_state()

-- Auto hand's inventory-move patch is registered on a client too, where those moves are decided (it
-- acts only in single player for now; see Lua/autohand.lua); its pickup patch and think only where the
-- game is authoritative.
local is_mp_client = CLIENT and Game.IsMultiplayer
PAP.AutoHand.install(is_mp_client == true)

-- Saw surgery: client-side (single player or a multiplayer client); a dedicated server registers
-- nothing. The saw acts only with the health window open, the wheel never then.
PAP.Saw.install(CLIENT == true)

-- armwheel.lua installs itself (or steps aside for a copy of the same or a newer version from another
-- mod) and wraps every engine call.
if CLIENT == true then
    dofile(PAP.Path .. "/Lua/armwheel.lua")
end

-- The arm light: its think and switch where the game is authoritative (single player, a server
-- process), its wheel slice on a client (single player, a multiplayer client).
PAP.ArmLight.install(is_mp_client ~= true, CLIENT == true)

if is_mp_client then
    PAP.Log("loaded (v" .. PAP.VERSION .. ", multiplayer client): the server upgrades the arms.")
    return
end

-- Hook.Add replaces a hook with the same name, so a Lua reload does not add a second copy.
Hook.Add("think", "ProstheticArmsPlus.think", PAP.guarded("think", PAP.update))
Hook.Add("item.created", "ProstheticArmsPlus.itemCreated", PAP.guarded("item.created", PAP.on_item_created))
Hook.Add("roundStart", "ProstheticArmsPlus.roundStart", PAP.guarded("roundStart", PAP.on_round_start))
Hook.Add("roundEnd", "ProstheticArmsPlus.roundEnd", PAP.guarded("roundEnd", PAP.on_round_end))

-- After cl_reloadlua / reloadlua mid-round, pick up the arms that already exist.
if PAP.is_round_running() then PAP.scan() end

PAP.Log("loaded (v" .. PAP.VERSION .. ")")
