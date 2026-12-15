local found=0
for _,p in ipairs(AllPlayers) do
    if p.userid and p.userid~="" and p.userid~="DUO_FIXTURE" then
        found=found+1
        local inv=p.components.inventory
        assert(p.prefab=="willow" and not next(p.components.seamlessplayerswapper.main_data))
        assert(inv:GetItemInSlot(12).prefab=="goldnugget" and not inv:GetItemInSlot(9))
        assert(inv:GetEquippedItem(EQUIPSLOTS.HEAD).prefab=="tophat")
        local bag=inv:GetEquippedItem(EQUIPSLOTS.BODY)
        assert(bag.prefab=="backpack" and bag.components.container:GetItemInSlot(3).prefab=="goldnugget")
        assert(p.components.builder:IsBuildBuffered("treasurechest"))
        assert(not p.components.builder:IsBuildBuffered("firesuppressor"))
        assert(not p.components.builder:KnowsRecipe("firesuppressor"))
        assert(p.components.skilltreeupdater:IsActivated("willow_controlled_burn_1"))
        assert(p:HasTag("controlled_burner"))
        assert(not p.components.health:IsDead())
        print("[Duo] PASS "..TheWorld.prefab.." willow gold backpack hat build hp="..p.components.health.currenthealth)
    end
end
assert(found==1)
