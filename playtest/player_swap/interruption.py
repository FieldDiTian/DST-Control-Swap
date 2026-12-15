"""Fault injection on the same isolated cluster as cross.py."""
import time
from cross import Crossing, M, C, contents
from local import close_observer


def immediate_logout(r):
    # Deterministically hit the six-frame window no matter how long a
    # native client takes to shut down. Use the real spawner and disk save.
    r.lua(C,'''
local p=SpawnPrefab("wilson")
local id="LOCAL_EARLY_LOGOUT"
p.userid=id
-- A scripted peer has no socket to receive the controller enable bit.
assert(not p.components.playercontroller)
p.components.playercontroller={Enable=function() end}
local x,_,z=q:get("LOCAL_PARTY_B").Transform:GetWorldPosition()
p.components.permanent_swap_route.trip={home="1",key="early",peer=id,back=true,x=x,z=z}
TheWorld.components.playerspawner:SpawnAtLocation(TheWorld,p,x+2,0,z,true)
TheWorld:PushEvent("ms_playerdisconnected",{player=p,wasExpected=true})
TheWorld:PushEvent("ms_playerdespawn",p)
p.components.playercontroller=nil
TheWorld:DoTaskInTime(1,function()
    assert(not p:IsValid(),"arrival tween replaced logout callback")
    local file=assert(TheNet:GetUserSessionFile(TheWorld.meta.session_identifier,id))
    TheNet:DeserializeUserSession(file,function(ok,str)
        assert(ok and str and str~="")
        local record,prefab=ParseUserSessionData(str)
        assert(prefab=="wilson" and record.data.permanent_swap_route.back)
        print("[Duo] PASS same-frame logout saved the survivor and removed the actor")
    end)
end)
''',"PASS same-frame")


def disconnect_peer(r):
    pos=r.invite(True)
    r.lua(C,'q:remove(q:get("LOCAL_PARTY_B"))',"peer offline")
    r.since(M,r"\[PermanentSwap\] home wilson cancelled",pos,60)
    r.lua(C,'q:restore()', "peer restored")
    r.check(True)
    print("PASS B left before A arrived, both original owners and stacks intact",flush=True)


def interrupt(r, after):
    # Stop the real client between the meeting and the handoff, or between
    # the handoff and its departure. No calls to the swap recovery handlers.
    pos=r.invite(not after)
    if after:
        r.relay(M,C,pos)
        r.since(C,r"\[PermanentSwap\] completed",pos)
    else:
        r.since(C,r"\[PermanentSwap\] arrived wilson meeting",pos)
    start=len(contents(r.logs[C]))
    close_observer(r.procs["A"])
    r.wait(C,"Serializing user:",35,start)
    time.sleep(1)
    events=contents(r.logs[C])[pos[C]:]
    assert ("[PermanentSwap] completed" in events)==after
    assert "[PermanentSwap] returning" not in events
    print("PASS disconnected at", "post-commit" if after else "pre-commit",flush=True)
    r.client("A",None)
    r.since(M,r"\[PermanentSwap\] home wilson "+("committed" if after else "cancelled"),pos,70)
    r.check(True)
    assert contents(r.logs[C])[pos[C]:].count("[PermanentSwap] completed")==int(after)
    print("PASS reconnected with no replay or extra stacks",flush=True)


def missing_second(r):
    # Simulate loss of the second connection between replacement callbacks.
    r.lua(C,'''
local tr=require("permanent_swap_transfer")
local original=tr.Replace
function tr.Replace(side,prefab)
    if side.id~="LOCAL_PARTY_B" then return original(side,prefab) end
    tr.Replace=original
    TheWorld:DoTaskInTime(.2,function() q:remove(side.old) end)
end
print("[Duo] armed second callback loss")
''',"armed second callback")
    pos=r.invite(True)
    r.since(C,r"\[Duo\] peer offline",pos)
    r.since(M,r"\[PermanentSwap\] home wilson cancelled",pos,65)
    r.lua(C,"q:restore()","peer restored")
    r.check(True)
    assert "[PermanentSwap] completed" not in contents(r.logs[C])[pos[C]:]
    print("PASS missing second replacement callback",flush=True)


def faults(r):
    immediate_logout(r)
    disconnect_peer(r)
    missing_second(r)
    interrupt(r,False)
    r.exchange(True)
    interrupt(r,True)
    r.alive()


if __name__=="__main__":
    with Crossing() as rig:
        rig.init()
        faults(rig)
