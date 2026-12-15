-- Standalone Lua 5.1 exercise of the server's authorization and pairing logic.
package.path="permanent_player_swap/scripts/?.lua;"..package.path
local transfer = require("permanent_swap_transfer")
local swap = require("permanent_swap")
local t, tasks, saved, staged, recovered, effects, calls=0,{},{},{},0,0,0
local function noop() end
local function off() return false end
local function on() return true end
function GetTime() return t end
function IsEntityDeadOrGhost(p) return p.dead end
function IsRestrictedCharacter(prefab) return prefab=="restricted" end
POSTACTIVATEHANDSHAKE={READY=3}
TheNet={GetClientTableForUser=on}
TheInventory={CheckClientOwnership=off}
TheWorld={ismastersim=true}
function TheWorld:DoTaskInTime(delay,fn)
    local task={at=t+delay,fn=fn,Cancel=function(self) self.fn=nil end}
    table.insert(tasks,task)
    return task
end
local function advance(dt)
    t=t+dt
    for _,task in ipairs(tasks) do
        if task.fn and task.at<=t then
            local fn=task.fn
            task.fn=nil
            fn()
        end
    end
end
function TheWorld:ListenForEvent(name,fn) self[name]=fn end
swap.World(TheWorld)
swap.Notice=noop
local function player(id)
    local p={userid=id,prefab="wilson",_PostActivateHandshakeState_Server=3,sg={HasStateTag=off},
        IsValid=on,GetDisplayName=function() return id end,GetCurrentPlatform=off,
        HasTag=off,GetBufferedAction=off,IsInLimbo=off,
        components={inventory={GetActiveItem=off,IsHeavyLifting=off},health={},skilltreeupdater={},skinner={}}}
    p.components.seamlessplayerswapper={main_data={},inst=p,OnSeamlessCharacterSwap=function() calls=calls+1 end}
    swap.Install(p.components.seamlessplayerswapper)
    return p
end
function transfer.Capture(p) p.record={prefab=p.old.prefab} end
function transfer.Replace(p,prefab) staged[p.id]={old=p.old,prefab=prefab} end
function transfer.Stage(p,body) p.new=body end
function transfer.Apply(p,donor) assert(p.id~=donor.id) end
function transfer.Save(p) saved[p.id]=p.new.prefab end
function transfer.Shadow() effects=effects+1 end
function transfer.Recover() recovered=recovered+1 end
local function arrive(id)
    local slot=assert(staged[id])
    local new=player(id)
    new.prefab=slot.prefab
    new.components.seamlessplayerswapper:OnSeamlessCharacterSwap(slot.old)
    staged[id]=nil
    return new
end
local a,b,c=player("a"),player("b"),player("c")
b.prefab="willow"
AllPlayers={a,b,c}
local function request(p,q) swap.Request(p,q.userid) end
local tests=0
local function ok(value,why) assert(value,why); tests=tests+1; print("PASS "..why) end
request(a,a); request(a,player("offline")); request(player("a"),b)
ok(not next(tasks),"self, offline and stale caller")
request(a,b); request(a,b); request(c,b); request(b,c)
ok(not next(staged),"one-sided, repeated and third-party requests")
swap.Cancel(b); advance(4)
request(b,a); ok(not next(staged),"recipient cancellation invalidates consent")
swap.Cancel(b); advance(4)
request(a,b); advance(31); request(b,a)
ok(not next(staged),"invitation expiry")
swap.Cancel(b); advance(4)
request(a,b); TheWorld:ms_playerdespawnandmigrate({player=a}); request(b,a)
ok(not next(staged),"migration cancels outstanding invitations")
swap.Cancel(b); advance(4)
request(a,b); TheWorld:ms_playerdespawn(b); request(b,a)
ok(not next(staged),"logout cancels outstanding invitations")
swap.Cancel(b); advance(4)
request(a,b); b.dead=true; request(b,a); b.dead=nil
ok(not next(staged),"death before confirmation")
advance(4); request(a,b); b._PostActivateHandshakeState_Server=1; request(b,a)
ok(not next(staged),"unfinished skill handshake")
b._PostActivateHandshakeState_Server=3; advance(4)
b.prefab="restricted"; request(a,b); request(b,a)
ok(not next(staged),"unowned character")
b.prefab="willow"; b.components.seamlessplayerswapper.main_data.prefab="wilson"
request(a,b); request(b,a); ok(not next(staged),"temporary transformations")
b.components.seamlessplayerswapper.main_data={}
advance(4); request(a,b); request(b,a); arrive("b")
ok(not next(saved) and effects==0,"no early inventory commit or effects")
advance(4)
ok(not next(saved) and recovered==1,"missing callback rolls back only staged body")
staged={}; request(a,b); request(b,a)
arrive("b"); arrive("a")
ok(saved.a=="willow" and saved.b=="wilson" and effects==2,"both callbacks in reverse order")
TheWorld:ms_playerdespawn(a); TheWorld:ms_playerdespawnandmigrate({player=b}); advance(40)
ok(recovered==1 and saved.a=="willow","no reversal after committed swap")
a.components.seamlessplayerswapper:OnSeamlessCharacterSwap(b)
ok(calls==1,"unrelated vanilla transformation passes through")

-- Each request after a successful swap must refer to the replacement,
-- including when that player picks a different partner.
AllPlayers={player("A"),player("B"),player("C"),player("D")}
local expected={"wilson","willow","wickerbottom","winona"}
for i,p in ipairs(AllPlayers) do p.prefab=expected[i] end
local function agree(i,j)
    local p,q=AllPlayers[i],AllPlayers[j]
    request(p,q)
    request(q,p)
    assert(staged[p.userid] and staged[q.userid])
    expected[i],expected[j]=expected[j],expected[i]
end
local function deliver(i)
    AllPlayers[i]=arrive(AllPlayers[i].userid)
end
local function verify()
    for i,p in ipairs(AllPlayers) do
        assert(p.prefab==expected[i])
        assert(not saved[p.userid] or saved[p.userid]==expected[i])
    end
    return not next(staged)
end
for i=1,3 do
    for j=i+1,4 do
        advance(4)
        saved={}
        agree(i,j)
        deliver(j)
        deliver(i)
        ok(verify() and saved[AllPlayers[i].userid] and saved[AllPlayers[j].userid],
            "four players, pair "..AllPlayers[i].userid..AllPlayers[j].userid)
    end
end
advance(4)
saved={}
agree(1,2)
agree(3,4)
deliver(1)
deliver(4)
ok(not next(saved),"interleaved AB and CD wait for their own partners")
deliver(3)
ok(saved.C and saved.D and not saved.A and not saved.B,"CD commits independently of AB")
deliver(2)
ok(verify() and saved.A and saved.B,"AB commits without changing CD")
print(tests.." checks passed")
