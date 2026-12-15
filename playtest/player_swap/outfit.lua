-- Use the installed game's real Skinner:OnLoad in a standalone interpreter.
-- Simulate just entitlement answers, animation output and engine dispatch.
-- No game process, inventory or account state is changed.
local dir=assert(arg[1],"pass the extracted scripts directory")
package.path="permanent_player_swap/scripts/?.lua;"..package.path
dofile(dir.."/class.lua")
local Skinner=dofile(dir.."/components/skinner.lua")
local Outfit=require("components/permanent_swap_outfit")
local Transfer=require("permanent_swap_transfer")
function deepcopy(t)
    if type(t)~="table" then return t end
    local r={}
    for k,v in pairs(t) do r[k]=deepcopy(v) end
    return r
end
function InGamePlay() return true end
local allowed, visual, sent
TheInventory={CheckClientOwnership=function(_,user,name)
    assert(user=="recipient")
    return allowed[name]
end}
TheNet={SpawnSeamlessPlayerReplacement=function(_,user,prefab,base,body,hand,legs,feet)
    assert(user=="recipient" and prefab=="willow")
    sent={base=base,body=body,hand=hand,legs=legs,feet=feet}
end}
function SetSkinsOnAnim(_,prefab,base,clothes)
    assert(prefab=="willow")
    visual=deepcopy(clothes)
    visual.base=base
end
Prefabs={}
local function wear(base,color)
    Prefabs[base]={skins={normal_skin=base}}
    return {base=base,body="body_"..color,hand="hand_"..color,legs="legs_"..color,feet="feet_"..color}
end
local donor=wear("willow_formal","red")
local original=wear("willow_survivor","blue")
local default=wear("willow_none","")
default.body,default.hand,default.legs,default.feet="","","",""
local function match(actual,expected)
    for slot,name in pairs(expected) do assert(actual[slot]==name,slot.." mismatch") end
end
local function check(title, expected, recovering, outgoing)
    local target=recovering and original or donor
    local function noop() end
    local body={userid="recipient",prefab="willow",components={},Network={SetPlayerSkin=noop},
        Physics={Teleport=noop},Transform={SetRotation=noop},PushEvent=noop}
    local c=body.components
    c.skinner=Skinner(body)
    c.permanent_swap_outfit=Outfit(body)
    function body:SetPersistData(data) c.skinner:OnLoad(data.skinner) end
    local p={id="recipient",record={prefab=outgoing or "willow",data={}},new=body,clothes=original,
        incoming=donor,recovering=recovering,old={IsValid=function() return false end}}
    Transfer.Replace(p,"willow")
    match(sent,expected)
    Transfer.Apply(p,recovering and p or {old=p.old,record={prefab="willow",data={}},clothes=donor})
    match(visual,expected)
    match(c.skinner:GetClothing(),expected)
    match(c.permanent_swap_outfit:Read(),target)
    local saved,missing=deepcopy(c.skinner:OnSave()),c.permanent_swap_outfit:OnSave()
    c.skinner=Skinner(body)
    c.permanent_swap_outfit=Outfit(body)
    if missing then c.permanent_swap_outfit:OnLoad(missing) end
    c.skinner:OnLoad(saved)
    match(visual,expected)
    match(c.permanent_swap_outfit:Read(),target)
    print("PASS "..title.." including save and reload")
    return c.permanent_swap_outfit:Read()
end
allowed={}
for _,name in pairs(original) do allowed[name]=true end
check("recovery uses original outfit",original,true)
check("same prefab, unavailable slots remain remembered",default)
allowed[donor.base],allowed[donor.feet]=true,true
local partial=deepcopy(default)
partial.base,partial.feet=donor.base,donor.feet
donor=check("partial ownership",partial)
for _,name in pairs(donor) do allowed[name]=true end
check("eligible controller gets all five slots",donor)
original=wear("wilson_formal","green")
check("Wilson to Willow uses Willow's outfit",donor,false,"wilson")
