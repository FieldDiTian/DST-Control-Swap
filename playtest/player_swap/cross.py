"""Cross-shard integration on an isolated offline Master and Caves."""
import re
import time
from pathlib import Path
from split import Side, contents

M, C = "Master", "Caves"


class Crossing(Side):
    def init(self):
        self.start()
        self.key = "A"
        self.client("A","wilson")
        time.sleep(3)
        uid = re.search(r"User ID\s+(\S+)\s+assigned ownership",contents(self.logs[M]))[1]
        assert re.fullmatch(r"OU_\d+",uid)
        self.fixture_source='local humanid="'+uid+'"\n'+Path(__file__).with_suffix('.lua').read_text()
        for shard in [M,C]:
            self.marker(shard,self.fixture_source,"harness ready")
            self.lua(shard,'q:seed()', "seeded")
        time.sleep(2)
        for shard in [M,C]:
            self.lua(shard,'q:baseline()', "baseline ready")
        self.check(True)

    def lua(self,shard,src,mark):
        self.marker(shard,"local q=TheWorld.qa\n"+src,mark)

    def offsets(self):
        return {s:len(contents(self.logs[s])) for s in [M,C]}

    def since(self,s,pattern,pos,timeout=35):
        line=self.wait(s,pattern.replace(" ", r"\s+"),timeout,pos[s])[0]
        print(s,line,flush=True)

    def relay(self,src,dest,pos):
        self.since(src,r"\[Duo\] peer transit",pos)
        data=re.findall(r"\[Peer\] ([0-9a-f]+)",contents(self.logs[src])[pos[src]:])
        assert data
        self.lua(dest,'q:load("'+''.join(data)+'")',"peer arrived")

    def check(self,original):
        time.sleep(2)
        for shard,role,human in [(M,'wilson',original),(C,'willow',not original)]:
            self.lua(shard,'q:check('+str(human).lower()+',"'+role+'")','PASS ')
        self.marker('A','''
local p=ThePlayer
assert(p.prefab=="ROLE" and p.HUD and p.components.playercontroller:IsEnabled())
assert(p.entity:IsVisible() and p.HUD.controls:IsVisible() and not p:HasTag("permanent_swap_transit"))
assert(TheWorld:HasTag("cave")==CAVE)
local willow=p.prefab=="willow"
local inv=p.replica.inventory
assert(inv:GetEquippedItem(EQUIPSLOTS.HANDS).prefab==(willow and "pickaxe" or "hammer"))
assert((not not p.replica.builder:IsBuildBuffered("firesuppressor"))==not willow)
assert((not not p.components.skilltreeupdater:IsActivated("willow_controlled_burn_1"))==willow)
print("[Duo] PASS client HUD, hand, skills and buffer "..p.prefab)
'''.replace("ROLE","wilson" if original else "willow").replace("CAVE",str(not original).lower()),"PASS client")

    def observe(self):
        # A sees a nearby stock survivor while the mod replaces its drawing.
        self.lua(M,'''
local visual=require("permanent_swap_visual")
local x,_,z=q:get(q.id).Transform:GetWorldPosition()
local p=SpawnPrefab("willow")
q.observer=p
p.userid="LOCAL_OBSERVER"
p.Physics:Teleport(x+3,0,z)
for _,item in ipairs({"strawhat","pickaxe","backpack"}) do
    p.components.inventory:Equip(SpawnPrefab(item))
end
visual.LeaveEcho(p,{key="observer"})
visual.Hide(p)
print("[Duo] observer ready")
''','observer ready')
        time.sleep(1)
        self.marker("A",'''
local actor,echo
for _,e in pairs(Ents) do
    if e:HasTag("permanent_swap_transit") then actor=e end
    if e.prefab=="permanent_swap_echo" then assert(not echo); echo=e end
end
assert(actor and not actor.entity:IsVisible())
assert(echo and echo.entity:IsVisible() and not echo:HasTag("player"))
assert(echo.AnimState:GetBuild()==actor.AnimState:GetBuild())
for _,sym in ipairs({"swap_object","swap_hat","swap_body"}) do
    local build,name=actor.AnimState:GetSymbolOverride(sym)
    local other,id=echo.AnimState:GetSymbolOverride(sym)
    assert(build and name and build==other and name==id,sym)
end
print("[Duo] PASS observer sees one equipped stand-in and hidden transit actor")
''',"PASS observer")
        self.lua(M,'''
require("permanent_swap_visual").Home(q.observer,{key="observer"})
q.observer:Remove()
local p=q:get(q.id)
local item=p.components.inventory:GetEquippedItem(EQUIPSLOTS.BODY).components.container:GetItemInSlot(3)
item:AddTag("irreplaceable")
local s=require("permanent_swap")
s.Request(p,"LOCAL_PARTY_B")
assert(not s.Cross.Busy(p))
item:RemoveTag("irreplaceable")
print("[Duo] PASS blocked nested irreplaceable item before migration")
''',"PASS blocked")
        self.check(True)

    def select_peer(self):
        self.marker('A',"""
require("usercommands").RunUserCommand("swaplist",{},ThePlayer,false)
local task
task=ThePlayer:DoPeriodicTask(.1,function()
    local list=TheFrontEnd:GetActiveScreen()
    if list and list.name=="TextListPopup" then
        task:Cancel()
        local rows=list.scroll_list:GetListWidgets()
        assert(#list.scroll_list.items==1)
        rows[1].btn:onclick()
        local dialog=TheFrontEnd:GetActiveScreen()
        assert(dialog.name=="PopupDialogScreen")
        dialog.buttons[1].cb()
        print("[Duo] PASS swaplist selection and confirmation")
    end
end)
""", "PASS swaplist")

    def invite(self,real,origin=M):
        time.sleep(1.3)
        dest=C if origin==M else M
        pos=self.offsets()
        if real:
            self.select_peer()
        else:
            self.script(origin,'TheWorld.qa:request()')
        self.since(dest,r"\[Duo\] got invitation",pos,8)
        self.since(origin,r"\[Duo\] invitation delivered",pos,8)
        if real:
            self.script(dest,'TheWorld.qa:request()')
        else:
            self.select_peer()
        self.since(origin,r"\[PermanentSwap\] outbound",pos,8)
        self.lua(origin,'q:echo()', 'PASS stationary')
        return pos

    def exchange(self,real,origin=M):
        dest=C if origin==M else M
        pos=self.invite(real,origin)
        if not real:
            self.relay(origin,dest,pos)
        self.since(dest,r"\[PermanentSwap\] arrived .* meeting",pos)
        self.since(dest,r"\[PermanentSwap\] completed",pos)
        if real:
            self.relay(dest,origin,pos)
        self.since(origin,r"\[PermanentSwap\] home .* committed",pos)
        self.check((origin==M)!=real)


if __name__=="__main__":
    with Crossing() as rig:
        rig.init()
        rig.observe()
        for origin in (M,C):
            rig.exchange(origin==M,origin)
            rig.exchange(origin!=M,origin)
        rig.alive()
        print("PASS cross-shard swaps in both roles and directions",flush=True)
