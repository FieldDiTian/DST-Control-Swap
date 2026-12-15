-- One real client and three scripted *server* actors. Injected from stdin
-- in a disposable offline world only, never installed in the mod.
assert(TheNet:IsDedicatedOfflineCluster() and TheNet:GetServerName()=="SwapTest")
assert(#AllPlayers==1 and (real=="A" or real=="B"))
local Swap=require("permanent_swap")
local Transfer=require("permanent_swap_transfer")
local actual=AllPlayers[1]
local q={real=real,users={},ids={},roles={},items={},saved={},completions=0,blocked=0}
TheWorld.party=q
local fetch,replace,save,notify=Swap.Connected,Transfer.Replace,Transfer.Save,Swap.Notice
local who={}
local names={A="wilson",B="willow",C="wickerbottom",D="winona"}
local specs={
    wilson={"rocks","hammer","strawhat",88,9},
    willow={"goldnugget","pickaxe","tophat",71,12},
    wickerbottom={"flint","axe","footballhat",92,10},
    winona={"cutgrass","shovel","beefalohat",97,11},
}
local function simulated(id) return who[id] and who[id]~=real end
function Swap.Connected(id)
    return simulated(id) or fetch(id)
end
function Swap.Notice(id,cn,en)
    if en:find("wants to swap control",1,true) then
        print("[Duo] invited "..who[id])
    end
    if en:find("Already in a swap",1,true) then q.blocked=q.blocked+1 end
    if en:find("Waiting for the other shard",1,true) then print("[Duo] cross invite acknowledged") end
    if en:find("Cross-shard swap cancelled",1,true) then print("[Duo] cross invite cancelled") end
    if not simulated(id) then notify(id,cn,en) end
end
function Transfer.Replace(p,prefab)
    if not simulated(p.id) then return replace(p,prefab) end
    local body=SpawnPrefab(prefab)
    body.userid=p.id
    p.old.userid=""
    body.components.seamlessplayerswapper:OnSeamlessCharacterSwap(p.old)
    p.old:DoTaskInTime(0,function(old) old:Remove() end)
end
local function ready(p)
    assert(simulated(p.userid))
    p._PostActivateHandshakeState_Server=POSTACTIVATEHANDSHAKE.READY
    -- Scripted peers have no client socket. Apply the server skill effects
    -- without sending a packet to an unregistered network receiver.
    local s=p.components.skilltreeupdater
    local activate=s.ActivateSkill
    s.ActivateSkill=function(self,skill,prefab) return activate(self,skill,prefab,true) end
    s:SendFromSkillTreeBlob(p)
    s.ActivateSkill=activate
end
function Transfer.Save(p)
    q.users[who[p.id]]=p.new
    q.completions=q.completions+1
    if simulated(p.id) then
        p.new.GetSaveRecord=p.getsave
        ready(p.new)
    else
        save(p)
    end
end
local function prepare(p,key)
    local s=specs[p.prefab]
    local inv=p.components.inventory
    local item=SpawnPrefab(s[1])
    inv:GiveItem(item,s[5])
    q.items[p.prefab]=item
    p.components.health:SetCurrentHealth(s[4])
    inv:Equip(SpawnPrefab(s[2]))
    inv:Equip(SpawnPrefab(s[3]))
    local pack=SpawnPrefab("backpack")
    inv:Equip(pack)
    pack.components.container:GiveItem(SpawnPrefab(s[1]),3)
    if key=="A" or key=="B" then
        local recipe=key=="A" and "firesuppressor" or "treasurechest"
        p.components.builder:UnlockRecipe(recipe,true)
        p.components.builder:SetBuildBuffered(recipe,true)
    end
    if (key=="A" or key=="B") and simulated(p.userid) then
        local s=p.components.skilltreeupdater
        s.skilltree:AddSkillXP(3,p.prefab)
        s:ActivateSkill(key=="A" and "wilson_torch_1" or "willow_controlled_burn_1",nil,true)
    end
end

local x,_,z=actual.Transform:GetWorldPosition()
local cave=TheWorld:HasTag("cave")
-- After the reconnect tests, A already owns Willow. Preserve her existing
-- state and add a fresh Wilson (E) to exercise a swap inside the caves.
for i,key in ipairs(cave and {"A","E"} or {"A","B","C","D"}) do
    local initial=cave and (key=="A" and "B" or "A") or key
    local p
    if key==real then
        p=actual
        assert(p.prefab==names[initial])
    else
        p=SpawnPrefab(names[initial])
        p.userid="LOCAL_PARTY_"..key
        p._PostActivateHandshakeState_Server=POSTACTIVATEHANDSHAKE.READY
        p.Physics:Teleport(x+3*(i-1),0,z+3)
    end
    q.users[key]=p
    q.ids[key]=p.userid
    who[p.userid]=key
    if cave and key==real then
        q.items[p.prefab]=p.components.inventory:GetItemInSlot(specs[p.prefab][5])
    else
        prepare(p,initial)
    end
end

function q:request(a,b)
    Swap.Request(self.users[a],self.ids[b])
end
function q:check(key,initial,live)
    local p=self.users[key]
    local role=names[initial]
    assert(p:IsValid() and p.userid==self.ids[key] and p.prefab==role,key.." incorrect survivor")
    local s=specs[role]
    local inv=p.components.inventory
    local item=inv:GetItemInSlot(s[5])
    assert(item and item.prefab==s[1] and (not live or self.items[role]==item),key.." incorrect item")
    assert(inv:GetEquippedItem(EQUIPSLOTS.HANDS).prefab==s[2],key.." hand")
    assert(inv:GetEquippedItem(EQUIPSLOTS.HEAD).prefab==s[3],key.." head")
    local bag=inv:GetEquippedItem(EQUIPSLOTS.BODY)
    assert(bag and bag.components.container:GetItemInSlot(3).prefab==s[1],key.." pack")
    assert(p.components.health.currenthealth==s[4],key.." health")
    local skills=p.components.skilltreeupdater
    local torch=initial=="A" and (real=="B" or cave)
    local burn=initial=="B" and real=="A"
    assert((not not skills:IsActivated("wilson_torch_1"))==torch,key.." torch")
    assert((not not skills:IsActivated("willow_controlled_burn_1"))==burn,key.." burn")
    assert(not next(p.components.seamlessplayerswapper.main_data))
    for _,r in ipairs({"firesuppressor","treasurechest"}) do
        local want=(r=="firesuppressor" and initial=="A") or (r=="treasurechest" and initial=="B")
        assert((not not p.components.builder:IsBuildBuffered(r))==want,key.." "..r)
        if initial=="A" or initial=="B" then
            assert((not not p.components.builder:KnowsRecipe(r))==want,key.." recipe "..r)
        end
    end
end
function q:all(expected,n)
    assert(self.completions==n,"unexpected replacements "..self.completions)
    for i,k in ipairs({"A","B","C","D"}) do self:check(k,expected:sub(i,i),true) end
    print("[Duo] PASS roles "..expected.." saves="..n)
end
function q:depart(key)
    assert(key~=real)
    local p=self.users[key]
    TheWorld:PushEvent("ms_playerdisconnected",{player=p,wasExpected=true})
    p:OnDespawn()
    SerializeUserSession(p)
    p:Remove()
    assert(not p:IsValid())
    print("[Duo] PASS scripted "..key.." session saved and actor removed")
end
function q:restore(key,initial)
    assert(key~=real and not self.users[key]:IsValid())
    RestoreSnapshotUserSession(TheWorld.meta.session_identifier,self.ids[key])
    for _,p in ipairs(AllPlayers) do
        if p.userid==self.ids[key] then
            p.is_snapshot_user_session=nil
            self.users[key]=p
            ready(p)
        end
    end
    self:check(key,initial,false)
    print("[Duo] PASS scripted "..key.." loaded by DST from disk")
end
print("[Duo] party ready real="..real)
