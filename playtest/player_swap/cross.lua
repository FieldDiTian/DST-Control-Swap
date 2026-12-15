-- Disposable offline cluster only. One real player. B is a stock player
-- entity without a socket. Only B's network boundary is simulated.
assert(TheNet:IsDedicatedOfflineCluster() and TheNet:GetServerName()=="SwapTest")
local swap=require("permanent_swap")
local cross=require("permanent_swap_cross")
local transfer=require("permanent_swap_transfer")
local visual=require("permanent_swap_visual")
local fake="LOCAL_PARTY_B"
local q={id=humanid}
TheWorld.qa=q
local connected,notify,replace,save,migrate=swap.Connected,swap.Notice,transfer.Replace,transfer.Save,cross.Migrate
function q:get(id)
    for _,p in ipairs(AllPlayers) do if p.userid==id then return p end end
end
function swap.Connected(id)
    if id==fake then return q:get(id)~=nil end
    return connected(id)
end
function swap.Notice(id,cn,en)
    if id~=fake then notify(id,cn,en) end
    if en:find("requests a cross",1,true) then print("[Duo] got invitation") end
    if en:find("Waiting for the other shard",1,true) then print("[Duo] invitation delivered") end
    if en:find("cancelled",1,true) then print("[Duo] cancelled") end
    if en:find("irreplaceable",1,true) then print("[Duo] blocked item") end
end
local function ready(p)
    assert(p.userid==fake)
    p._PostActivateHandshakeState_Server=POSTACTIVATEHANDSHAKE.READY
    local s=p.components.skilltreeupdater
    local activate=s.ActivateSkill
    s.ActivateSkill=function(self,skill,prefab) return activate(self,skill,prefab,true) end
    s:SendFromSkillTreeBlob(p)
    s.ActivateSkill=activate
end
function transfer.Replace(p,prefab)
    if p.id~=fake then return replace(p,prefab) end
    local body=SpawnPrefab(prefab)
    body.userid=fake
    p.old.userid=""
    body.components.seamlessplayerswapper:OnSeamlessCharacterSwap(p.old)
    p.old:DoTaskInTime(0,function(old) old:Remove() end)
end
function transfer.Save(p)
    if p.id==fake then ready(p.new) end
    save(p)
end

function q:remove(p)
    assert(p.userid==fake)
    TheWorld:PushEvent("ms_playerdisconnected",{player=p,wasExpected=true})
    p:OnDespawn()
    SerializeUserSession(p)
    p:Remove()
    print("[Duo] peer offline")
end
function q:restore()
    assert(not self:get(fake))
    RestoreSnapshotUserSession(TheWorld.meta.session_identifier,fake)
    local p=assert(self:get(fake))
    p.is_snapshot_user_session=nil
    ready(p)
    print("[Duo] peer restored")
end

-- Relay only the scripted peer's actual DST save using the test runner.
-- No serialization overrides, no simulated transport for the real client.
function cross.Migrate(p,dest,x,z)
    if p.userid~=fake then return migrate(p,dest,x,z) end
    p:OnDespawn({worldid=dest,x=x,y=0,z=z})
    p.Physics:Teleport(x,0,z)
    SerializeUserSession(p)
    p:Remove()
    local file=TheNet:GetUserSessionFile(TheWorld.meta.session_identifier,fake)
    TheNet:DeserializeUserSession(file,function(ok,str)
        assert(ok and str and str~="")
        local hex=str:gsub(".",function(c) return string.format("%02x",c:byte()) end)
        for i=1,#hex,400 do print("[Peer] "..hex:sub(i,i+399)) end
        print("[Duo] peer transit "..dest)
    end)
end
function q:load(hex)
    assert(not self:get(fake))
    local str=hex:gsub("..",function(n) return string.char(tonumber(n,16)) end)
    local record,prefab=ParseUserSessionData(str)
    local p=SpawnPrefab(prefab)
    p.userid=fake
    p:SetPersistData(record.data)
    local trip=p.components.permanent_swap_route.trip
    if trip and trip.home~=tostring(TheShard:GetShardId()) then visual.Hide(p) end
    p.Physics:Teleport(record.x,0,record.z)
    ready(p)
    print("[Duo] peer arrived")
end

-- This cluster is offline. Exercise missing cosmetic slots through real
-- player saves without granting any items or changing the ownership API.
local function outfit(w)
    local name=w and "willow_formal" or "wilson_survivor"
    return {base=name,body="body_"..name,
        hand=w and "hand_beltedgloves_brown_beaver" or "hand_beltedgloves_navy_ocean",
        legs=w and "legs_checkered_pleats_blue_cornflower" or "legs_checkered_pleats_green_laurel",
        feet=w and "feet_ankleboot_black_jet" or "feet_ankleboot_brown_beaver"}
end
function q:request()
    swap.Request(assert(self:get(fake)),self.id)
end

local function setup(p)
    local w=p.prefab=="willow"
    p.components.permanent_swap_outfit:Remember(outfit(w))
    local inv=p.components.inventory
    inv:Equip(SpawnPrefab(w and "pickaxe" or "hammer"))
    inv:Equip(SpawnPrefab(w and "tophat" or "strawhat"))
    local pack=SpawnPrefab("backpack")
    inv:Equip(pack)
    local function marker(count)
        local item=SpawnPrefab(w and "purplegem" or "yellowgem")
        item.components.stackable:SetStackSize(count)
        return item
    end
    inv:GiveItem(marker(w and 7 or 11),10)
    pack.components.container:GiveItem(marker(w and 12 or 16),3)
    local recipe=w and "treasurechest" or "firesuppressor"
    p.components.builder:UnlockRecipe(recipe,true)
    p.components.builder:SetBuildBuffered(recipe,true)
    if w then
        local s=p.components.skilltreeupdater
        s.skilltree:AddSkillXP(3,p.prefab)
        s:ActivateSkill("willow_controlled_burn_1",nil,true)
        p:AddTag("permanent_swap_skills")
    end
    print("[Duo] seeded "..p.prefab)
end
-- Record positions once after the initial spawn animation and portal
-- collision have settled. Never move the baseline after the first check.
function q:baseline()
    assert(not self.x and #AllPlayers==1)
    self.x,self.y,self.z=AllPlayers[1].Transform:GetWorldPosition()
    print("[Duo] baseline ready")
end
function q:seed()
    if TheWorld:HasTag("cave") then
        local p=SpawnPrefab("willow")
        p.userid=fake
        ready(p)
        local exit
        for _,portal in pairs(ShardPortals) do
            if portal.prefab=="cave_exit" then exit=portal; break end
        end
        assert(exit,"no cave exit")
        local x,_,z=exit.Transform:GetWorldPosition()
        local offset=assert(FindWalkableOffset(Vector3(x,0,z),0,(exit:GetPhysicsRadius() or 1)+1.5,16,false,true))
        p.Physics:Teleport(x+offset.x,0,z+offset.z)
        setup(p)
    else
        setup(assert(self:get(self.id)))
    end
end
function q:check(real,prefab)
    local p=assert(self:get(real and self.id or fake))
    assert(#AllPlayers==1 and p.prefab==prefab,"wrong owner or extra player")
    assert(not cross.Busy(p),"route still present")
    assert(p.entity:IsVisible() and not p:HasTag("permanent_swap_transit"),"player still hidden")
    local x,_,z=p.Transform:GetWorldPosition()
    assert((x-self.x)^2+(z-self.z)^2<2,string.format("wrong place (%.2f,%.2f) expected (%.2f,%.2f)",x,z,self.x,self.z))
    local inv=p.components.inventory
    local w=prefab=="willow"
    local saved=p.components.permanent_swap_outfit:Read()
    for slot,name in pairs(outfit(w)) do assert(saved[slot]==name,"lost "..slot) end
    local gem=w and "purplegem" or "yellowgem"
    local item=inv:GetItemInSlot(10)
    assert(item.prefab==gem and item.components.stackable:StackSize()==(w and 7 or 11))
    local bag=inv:GetEquippedItem(EQUIPSLOTS.BODY)
    local inside=bag.components.container:GetItemInSlot(3)
    assert(inside.prefab==gem and inside.components.stackable:StackSize()==(w and 12 or 16))
    assert(inv:GetEquippedItem(EQUIPSLOTS.HANDS).prefab==(w and "pickaxe" or "hammer"))
    assert(inv:GetEquippedItem(EQUIPSLOTS.HEAD).prefab==(w and "tophat" or "strawhat"))
    for _,recipe in ipairs({"firesuppressor","treasurechest"}) do
        local want=(recipe=="treasurechest")==w
        assert((not not p.components.builder:IsBuildBuffered(recipe))==want)
        assert((not not p.components.builder:KnowsRecipe(recipe))==want)
    end
    assert((not not p.components.skilltreeupdater:IsActivated("willow_controlled_burn_1"))==w)
    local count=0
    for _,v in pairs(Ents) do
        assert(v.prefab~="permanent_swap_echo","stale echo")
        if v.prefab=="purplegem" or v.prefab=="yellowgem" then
            local n=v.components.stackable:StackSize()
            if n==7 or n==11 or n==12 or n==16 then
                assert(v==item or v==inside,"extra marker anywhere on shard")
                count=count+1
            end
        end
    end
    assert(count==2)
    print("[Duo] PASS "..(real and "client " or "peer ")..prefab.." visible outfit position hand hat builds skill and unique gems "..(w and "7+12" or "11+16"))
end

function q:echo()
    local echo
    for _,v in pairs(Ents) do
        if v.prefab=="permanent_swap_echo" then assert(not echo); echo=v end
    end
    assert(echo and not echo.persists and not echo.components.inventory and not echo:HasTag("player"))
    assert(echo.entity:IsVisible() and echo:HasTag("NOCLICK"))
    local x,_,z=echo.Transform:GetWorldPosition()
    assert((x-self.x)^2+(z-self.z)^2<2)
    for _,sym in ipairs({"swap_object","swap_hat","swap_body"}) do
        assert(echo.AnimState:GetSymbolOverride(sym),sym)
    end
    print("[Duo] PASS stationary equipped echo without inventory")
end
print("[Duo] harness ready")
