local p=ThePlayer
assert(p and p.HUD and p.components.playercontroller:IsEnabled())
local b=p.replica.builder
local inv=p.replica.inventory
local hand=inv:GetEquippedItem(EQUIPSLOTS.HANDS)
local s=p.components.skilltreeupdater
local burned=s:IsActivated("willow_controlled_burn_1")
print("[Duo] replica "..p.prefab.." "..tostring(hand and hand.prefab).." fire="..tostring(b:IsBuildBuffered("firesuppressor")).." recipe="..tostring(b:KnowsRecipe("firesuppressor")).." skill="..tostring(burned).." xp="..s:GetSkillXP())
if p.prefab=="willow" then
    assert(not b:IsBuildBuffered("firesuppressor") and not b:KnowsRecipe("firesuppressor"))
    assert(b:IsBuildBuffered("treasurechest") and b:KnowsRecipe("treasurechest"))
    assert(hand.prefab=="pickaxe")
    assert(inv:GetItemInSlot(12).prefab=="goldnugget")
    assert(burned and p:HasTag("controlled_burner"))
    assert(s:GetAvailableSkillPoints()>=0)
    assert(s:GetSkillXP()==0)
    assert(not TheSkillTree.activatedskills_backup.willow.willow_controlled_burn_1)
else
    assert(p.prefab=="wilson" and hand.prefab=="hammer" and not burned)
    assert(b:IsBuildBuffered("firesuppressor") and b:KnowsRecipe("firesuppressor"))
    assert(not b:IsBuildBuffered("treasurechest") and not b:KnowsRecipe("treasurechest"))
end
print("[Duo] PASS client "..p.prefab)
