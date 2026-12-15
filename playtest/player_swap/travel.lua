local p=TheWorld.party and TheWorld.party.users[TheWorld.party.real] or AllPlayers[1]
assert(p and p.prefab=="willow" and p.userid~="DUO_FIXTURE")
local target
for _,v in ipairs(ShardPortals) do
    if v.prefab=="cave_entrance" or v.prefab=="cave_exit" or v.prefab=="cave_entrance_open" then
        target=v
        break
    end
end
assert(target)
local x,y,z=target.Transform:GetWorldPosition()
p.Physics:Teleport(x+.75,0,z)
if target.prefab=="cave_entrance" then target.components.workable:WorkedBy(p,100) end
p:DoTaskInTime(1,function()
    for _,v in ipairs(ShardPortals) do
        if v:IsNear(p,5) and v.components.worldmigrator:IsActive() then
            print("[Duo] portal "..v.prefab)
            p.components.locomotor:PushAction(BufferedAction(p,v,ACTIONS.MIGRATE),true)
            return
        end
    end
    print("[Duo] no active nearby portal")
end)
