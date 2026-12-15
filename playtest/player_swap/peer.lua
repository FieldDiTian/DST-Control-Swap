-- Offline server console fixture for Macs with only one Steam identity.
-- Only the peer's connection, replacement callback and disk sink are stand-ins.
-- The connected client, both character entities and both inventories are real.
assert(TheNet:IsDedicatedOfflineCluster() and #AllPlayers==1 and TheNet:GetServerName()=="SwapTest")
local Swap=require("permanent_swap")
local Transfer=require("permanent_swap_transfer")
local id="DUO_FIXTURE"
local qa={human=AllPlayers[1]}
TheWorld.duo=qa
local connected, replace, save, notice=Swap.Connected,Transfer.Replace,Transfer.Save,Swap.Notice
function Swap.Connected(user) return user==id or connected(user) end
function Swap.Notice(user,cn,en)
    print("[Duo] Notice "..en)
    if user~=id then notice(user,cn,en) end
end
function Transfer.Replace(p,prefab)
    print("[Duo] dispatch "..p.old.prefab.." -> "..prefab)
    if p.id~=id then return replace(p,prefab) end
    local new=SpawnPrefab(prefab)
    new.userid=id
    new._PostActivateHandshakeState_Server=POSTACTIVATEHANDSHAKE.READY
    p.old.userid=""
    qa.peer=new
    new.components.seamlessplayerswapper:OnSeamlessCharacterSwap(p.old)
    p.old:DoTaskInTime(0,function(old) old:Remove() end)
end
function Transfer.Save(p)
    if p.id ~= id then
        qa.human=p.new
        return save(p)
    end
    p.new.GetSaveRecord=p.getsave
    qa.record=deepcopy(p.new:GetSaveRecord())
end
local a=qa.human
local x,y,z=a.Transform:GetWorldPosition()
local b=SpawnPrefab("willow")
b.userid=id
b._PostActivateHandshakeState_Server=POSTACTIVATEHANDSHAKE.READY
b.name="Fixture"
b.Physics:Teleport(x+3,0,z)
qa.peer=b
local function gear(p,marker,slot,hp,hunger,hat)
    local inv=p.components.inventory
    p.components.health:SetCurrentHealth(hp)
    p.components.hunger:SetCurrent(hunger)
    local item=SpawnPrefab(marker)
    inv:GiveItem(item,slot)
    inv:Equip(SpawnPrefab(hat))
    local bag=SpawnPrefab("backpack")
    inv:Equip(bag)
    bag.components.container:GiveItem(SpawnPrefab(marker),3)
    return item
end
qa.rock=gear(a,"rocks",9,88,110,"strawhat")
qa.gold=gear(b,"goldnugget",12,71,94,"tophat")
a.components.inventory:Equip(SpawnPrefab("hammer"))
b.components.inventory:Equip(SpawnPrefab("pickaxe"))
b.components.builder:UnlockRecipe("treasurechest",true)
b.components.builder:SetBuildBuffered("treasurechest", true)
local skill=b.components.skilltreeupdater
skill.skilltree:AddSkillXP(3,b.prefab)
skill:ActivateSkill("willow_controlled_burn_1",nil,true)
assert(b:HasTag("controlled_burner"))
local recipe=GetValidRecipe("firesuppressor")
a.components.builder:UnlockRecipe(recipe.name,true)
for _,ing in ipairs(recipe.ingredients) do
    local item=SpawnPrefab(ing.type)
    item.components.stackable:SetStackSize(ing.amount)
    a.components.inventory:GiveItem(item)
end
function qa:built()
    assert(a.components.builder:IsBuildBuffered(recipe.name))
    for _,ing in ipairs(recipe.ingredients) do assert(not a.components.inventory:Has(ing.type,1)) end
    assert(not b.components.builder:IsBuildBuffered(recipe.name))
    assert(not b.components.builder:KnowsRecipe(recipe))
    print("[Duo] PASS materials consumed, only Wilson has the unplaced Flingomatic")
end
function qa:respond() Swap.Request(self.peer,self.human.userid) end
function qa:verify()
    local one,two=self.human,self.peer
    assert(one.prefab=="willow" and two.prefab=="wilson")
    assert(one.components.inventory:GetItemInSlot(12)==self.gold)
    assert(two.components.inventory:GetItemInSlot(9)==self.rock)
    assert(one.components.builder:IsBuildBuffered("treasurechest"))
    assert(not two.components.builder:IsBuildBuffered("treasurechest"))
    assert(one.components.health.currenthealth==71 and two.components.health.currenthealth==88)
    assert(one:HasTag("controlled_burner") and not two:HasTag("controlled_burner"))
    assert(one.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS).prefab=="pickaxe")
    assert(two.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS).prefab=="hammer")
    assert(not one.components.builder:IsBuildBuffered(recipe.name))
    assert(not one.components.builder:KnowsRecipe(recipe))
    assert((not not two.components.builder:IsBuildBuffered(recipe.name))==(not self.placed))
    assert(two.components.builder:KnowsRecipe(recipe))
    assert(not two.components.builder:KnowsRecipe("treasurechest"))
    assert((not not self.record.data.builder.buffered_builds.firesuppressor)==(not self.placed))
    assert(self.record.prefab=="wilson" and self.record.data.inventory.items[9].prefab=="rocks")
    assert(not next(one.components.seamlessplayerswapper.main_data))
    print("[Duo] PASS two bodies, same items, positions, health, buffered build")
end
print("[Duo] prepared "..tostring(#AllPlayers).." bodies")
