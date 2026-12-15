local n=0
for _,p in ipairs(AllPlayers) do
    if p.userid and p.userid~="" and not p.userid:find("^LOCAL_PARTY_") then
        n=n+1
        assert(p.prefab=="willow" and p:HasTag("controlled_burner"))
        assert(not next(p.components.seamlessplayerswapper.main_data))
        local bag=p.components.inventory:GetEquippedItem(EQUIPSLOTS.BODY)
        assert(bag.components.container:GetItemInSlot(3).prefab=="goldnugget")
        assert(p.components.health.currenthealth==71)
    end
end
assert(n==1)
print("[Duo] PASS server willow bag health skill")
