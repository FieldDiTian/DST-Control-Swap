"""Regression test for a real client's Tab screen during a server-side handoff."""
import time

from split import Side, contents

OPEN = """
local p = ThePlayer
local hud = p.HUD
assert(TheFrontEnd:GetActiveScreen()==hud)
hud:ShowPlayerStatusScreen()
local tab=TheFrontEnd:GetActiveScreen()
assert(tab==hud.playerstatusscreen and tab.shown)
local old={player=p,hud=hud,tab=tab}
TheWorld.popupcheck=old
if "MODE"~="list" then
    for _,row in ipairs(tab.player_widgets) do
        if row.userid==p.userid and row:IsVisible() then
            assert(row.viewprofile:IsVisible())
            row.viewprofile:onclick()
            break
        end
    end
    local info=TheFrontEnd:GetActiveScreen()
    assert(info==hud.playerinfoscreen and info.skilltree and info.owner==p)
    assert(info.currentcharacter==p.prefab and info.inst:IsValid())
    if "MODE"=="avatar" then
        info.root.tabs.playerAvatarPopup:onclick()
        assert(info.playeravatar)
    end
    old.info=info
end
print("[Duo] opened MODE "..p.prefab.." via Tab")
"""
CHECK = """
local old=TheWorld.popupcheck
local p=ThePlayer
assert(p~=old.player and p.prefab=="NEWROLE")
local stale,offset=false,false
for _,screen in ipairs(TheFrontEnd.screenstack) do
    if screen==old.tab or screen==old.info or screen==old.hud then stale=true end
end
for _,entry in ipairs(TheCamera.screenoffsetstack) do
    if entry.ref==old.info then offset=true end
end
local live=old.info~=nil and old.info.inst:IsValid()
local input=p.components.playercontroller:IsEnabled()
local active=TheFrontEnd:GetActiveScreen()==p.HUD
print("[Duo] state "..p.prefab.." stale="..tostring(stale).." live="..tostring(live).." camera="..tostring(offset).." HUD="..tostring(active).." input="..tostring(input))
assert(not stale and not offset and not live and input and active)
"""

def test(side):
    side.start()
    side.init_party("B")
    for mode, role in [("skills","wilson"), ("avatar","willow"), ("list","wilson"), ("skills","willow")]:
        side.press("A")
        side.marker("B", OPEN.replace("MODE",mode), "opened "+mode)
        time.sleep(.7)
        start = len(contents(side.logs["Master"]))
        side.script("Master",'TheWorld.party:request("A","B")')
        side.wait("Master", r"\[PermanentSwap\] completed", start=start)
        time.sleep(3.5)
        side.marker("B", CHECK.replace("NEWROLE", role)+"""
print("[Duo] PASS HUD restored")
""", "PASS HUD restored")
        side.marker("B", OPEN.replace("MODE","skills")+"""
local info=TheFrontEnd:GetActiveScreen()
info:OnControl(CONTROL_CANCEL,false)
assert(TheFrontEnd:GetActiveScreen()==ThePlayer.HUD)
TheWorld.popupcheck=nil
print("[Duo] PASS new skill tree opened and closed "..ThePlayer.prefab)
""", "PASS new skill tree")
    side.alive()


if __name__=="__main__":
    with Side() as side:
        test(side)
