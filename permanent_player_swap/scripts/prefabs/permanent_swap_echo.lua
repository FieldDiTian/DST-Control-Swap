-- A stationary, non-interactive drawing of the survivor. Never a player,
-- inventory, follower or saved world object.
local common = require("prefabs/player_common_extensions")

local function create()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddDynamicShadow()
    inst.entity:AddNetwork()
    inst.Transform:SetFourFaced()
    inst.DynamicShadow:SetSize(2, 1)
    inst.AnimState:SetBank("wilson")
    inst.AnimState:SetBuild("wilson")
    inst.AnimState:PlayAnimation("idle_loop", true)
    common.SetupBaseSymbolVisibility(inst)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    inst.persists = false
    inst:AddComponent("skinner"):SetupNonPlayerData()
    inst:DoTaskInTime(55, inst.Remove)
    return inst
end

return Prefab("permanent_swap_echo", create)
