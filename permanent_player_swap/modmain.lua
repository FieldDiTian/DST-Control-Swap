PrefabFiles = {"permanent_swap_echo"}
local Swap = require("permanent_swap")
local ui = require("permanent_swap_ui")
ui.Install(env, Swap)
require("permanent_swap_cross").Install(env, Swap)
require("permanent_swap_visual").Install(env)
AddPlayerPostInit(function(player)
    if GLOBAL.TheWorld.ismastersim then player:AddComponent("permanent_swap_outfit") end
end)
-- An explicit wardrobe edit supersedes a previously unavailable slot.
AddComponentPostInit("wardrobe", function(wardrobe)
    local apply = wardrobe.ApplySkins
    function wardrobe:ApplySkins(player, diff)
        local outfit = player.components.permanent_swap_outfit
        if outfit and outfit.missing then
            for slot in GLOBAL.pairs(diff) do outfit.missing[slot] = nil end
        end
        return apply(self, player, diff)
    end
end)
AddComponentPostInit("skilltreeupdater", require("permanent_swap_skills").Install)
AddComponentPostInit("playerhearing", ui.GuardHearing)
AddComponentPostInit("seamlessplayerswapper", Swap.Install)
AddPrefabPostInit("world", Swap.World)
