local qa=TheWorld.duo
local a,b=qa.human:GetPosition(),qa.peer:GetPosition()
local fx={statue_transition_2=0,shadow_glob_fx=0,shadow_despawn=0}
local before={}
for _,v in pairs(Ents) do if fx[v.prefab] then before[v]=true end end
qa:respond()
-- Construction can move either survivor. Check the positions immediately
-- before and after this handoff, rather than the initial spawn coordinates.
assert(qa.human:GetPosition():DistSq(b)<.01)
assert(qa.peer:GetPosition():DistSq(a)<.01)
print("[Duo] PASS both current positions")
for _,v in pairs(Ents) do
    if fx[v.prefab] and not before[v] then
        local pt=v:GetPosition()
        if pt:DistSq(a)<.1 then fx[v.prefab]=fx[v.prefab]+1 end
        if pt:DistSq(b)<.1 then fx[v.prefab]=fx[v.prefab]+2 end
    end
end
for name,n in pairs(fx) do assert(n==3,name) end
print("[Duo] PASS shadow effects at both positions")
