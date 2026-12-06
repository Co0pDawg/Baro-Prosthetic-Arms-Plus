-- Utility Arm Plus: adds the plasma cutter and crowbar to utility arms that existed before the mod
-- was enabled, and switches an arm to the bare hand when its wearer picks up something that needs
-- that hand. New arms get all five tools from the XML; this script only upgrades saved ones.
--
-- Lua/Autorun (STANDARDS.md): runs only while the mod is enabled. Spawning happens where the game
-- is authoritative: in single player (CLIENT true, SERVER false) and on a server. A multiplayer
-- client only registers the auto hand inventory-move patch (inert in multiplayer) and says so. This file
-- registers hooks; the logic is in Lua/core.lua (upgrade) and Lua/autohand.lua (auto hand).

UtilityArmPlus = {}
UtilityArmPlus.Path = ...
UtilityArmPlus.VERSION = "1.0.0"

function UtilityArmPlus.Log(message)
    print("[UtilityArmPlus] " .. message)
end

local UAP = UtilityArmPlus

-- Both files only define functions; nothing calls the game while they load.
dofile(UAP.Path .. "/Lua/core.lua")
dofile(UAP.Path .. "/Lua/autohand.lua")

UAP.reset_state()

-- Auto hand goes in before the multiplayer-client return: its inventory-move patch is registered on
-- a client too, where those moves are decided (it acts only in single player for now; see
-- Lua/autohand.lua). The upgrade step stays behind the return.
local is_mp_client = CLIENT and Game.IsMultiplayer
UAP.AutoHand.install(is_mp_client == true)

if is_mp_client then
    UAP.Log("loaded (v" .. UAP.VERSION .. ", multiplayer client): the server upgrades the arms.")
    return
end

-- Hook.Add replaces a hook with the same name, so a Lua reload does not add a second copy.
Hook.Add("think", "UtilityArmPlus.think", UAP.guarded("think", UAP.update))
Hook.Add("item.created", "UtilityArmPlus.itemCreated", UAP.guarded("item.created", UAP.on_item_created))
Hook.Add("roundStart", "UtilityArmPlus.roundStart", UAP.guarded("roundStart", UAP.on_round_start))
Hook.Add("roundEnd", "UtilityArmPlus.roundEnd", UAP.guarded("roundEnd", UAP.on_round_end))

-- After cl_reloadlua / reloadlua mid-round, pick up the arms that already exist.
if UAP.is_round_running() then UAP.scan() end

UAP.Log("loaded (v" .. UAP.VERSION .. ")")
