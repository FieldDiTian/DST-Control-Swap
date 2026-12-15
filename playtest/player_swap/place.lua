local p=ThePlayer
local recipe=GetValidRecipe("firesuppressor")
assert(p.prefab=="wilson" and p.replica.builder:IsBuildBuffered(recipe.name))
for r=2,8 do
    for i=0,15 do
        local angle=i*PI/8
        local pt=p:GetPosition()+Vector3(math.cos(angle)*r,0,math.sin(angle)*r)
        if TheWorld.Map:CanDeployRecipeAtPoint(pt,recipe,0,p) then
            p.replica.builder:MakeRecipeAtPoint(recipe,pt,0)
            print("[Duo] requested placement")
            return
        end
    end
end
error("no build site")
