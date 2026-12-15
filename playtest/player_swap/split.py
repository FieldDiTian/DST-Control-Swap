"""Complementary local DST runs: TWO isolated clusters, ONE Steam identity.
A and B are real client processes. Each gets scripted peers inside its own
cluster. No cross-cluster player communication or Steam identity overrides.
"""
from pathlib import Path
import re
import time

from local import Rig, close_observer, contents

HERE = Path(__file__).parent


class Side(Rig):
    def init_party(self, key):
        self.key = key
        self.role = "willow" if key == "A" else "wilson"
        self.client(key, "wilson" if key=="A" else "willow")
        time.sleep(3)
        self.marker("Master", f'local real="{key}"\n'+(HERE/"party.lua").read_text(), "party ready")

    def action(self, source, expected):
        self.marker("Master", "local q=TheWorld.party\n"+source, expected)

    def press(self, key, shard="Master", accepting=False):
        start = len(contents(self.logs[shard]))
        self.marker(self.key, '''
require("permanent_swap_ui").Confirm({userid="LOCAL_PARTY_TARGET",name="Test player"})
local dialog=TheFrontEnd:GetActiveScreen()
assert(dialog.name=="PopupDialogScreen")
dialog.buttons[1].cb()
print("[Duo] requested TARGET")
'''.replace("TARGET", key), "requested "+key)
        if not accepting:
            self.wait(shard, r"\[Duo\] invited "+key, start=start)

    def pairs(self):
        self.action('q:all("ABCD",0)', "PASS roles ABCD")
        if self.key=="A":
            self.press("B")
        else:
            self.script("Master",'TheWorld.party:request("A","B")')
        self.action('''
q:request("C","D")
q:request("D","B")
assert(q.blocked==1 and q.completions==0)
q:request("D","C")
q:all("ABDC",2)
print("[Duo] PASS overlapping requests, D cannot take B")
''', "PASS overlapping")
        start = len(contents(self.logs["Master"]))
        if self.key=="B":
            self.press("A", accepting=True)
        else:
            self.script("Master",'TheWorld.party:request("B","A")')
        self.wait("Master", r"\[PermanentSwap\] completed", start=start)
        time.sleep(3.5)
        self.action('q:all("BADC",4)', "PASS roles BADC")
        self.verify_role("Master")
        if self.key=="A":
            for roles, count in [("DABC",6), ("BADC",8)]:
                self.press("C")
                start = len(contents(self.logs["Master"]))
                self.script("Master",'TheWorld.party:request("C","A")')
                self.wait("Master", r"\[PermanentSwap\] completed", start=start)
                time.sleep(3.5)
                self.action(f'q:all("{roles}",{count})',"PASS roles "+roles)
            self.verify_role("Master")

    def verify_role(self, shard, role=None):
        role = role or self.role
        willow = role == "willow"
        self.marker(self.key, '''
local p=ThePlayer
assert(p and p.HUD and p.components.playercontroller:IsEnabled())
local expected="ROLE"
assert(p.prefab==expected)
assert(TheWorld:HasTag("cave")==UNDERGROUND)
local inv=p.replica.inventory
local b=p.replica.builder
local w=expected=="willow"
local hand=inv:GetEquippedItem(EQUIPSLOTS.HANDS)
assert(hand.prefab==(w and "pickaxe" or "hammer"))
assert(inv:GetEquippedItem(EQUIPSLOTS.HEAD).prefab==(w and "tophat" or "strawhat"))
assert(inv:GetItemInSlot(w and 12 or 9).prefab==(w and "goldnugget" or "rocks"))
assert((not not b:IsBuildBuffered("firesuppressor"))==not w)
assert((not not b:IsBuildBuffered("treasurechest"))==w)
assert((not not b:KnowsRecipe("firesuppressor"))==not w)
assert((not not b:KnowsRecipe("treasurechest"))==w)
local skills=p.components.skilltreeupdater
assert((not not skills:IsActivated("willow_controlled_burn_1"))==w)
assert((not not skills:IsActivated("wilson_torch_1"))==not w)
assert(skills:GetSkillXP()==0)
print("[Duo] PASS client LOCATION "..p.prefab.." "..hand.prefab.." HUD input slot hat builds "..(w and "burn" or "torch").." xp=0")
'''.replace("ROLE",role).replace("LOCATION",shard).replace("UNDERGROUND",str(shard=="Caves").lower()),"PASS client "+shard)
        if willow:
            self.fixture(shard,"check_split","PASS server")
        elif shard=="Master":
            self.action('''
for _,p in ipairs(AllPlayers) do if p.userid==q.ids.B then q.users.B=p end end
q:check("B","A",false)
print("[Duo] PASS server Master wilson bag health")
''',"PASS server")

    def logout(self, shard):
        start = len(contents(self.logs[shard]))
        close_observer(self.procs[self.key])
        self.wait(shard, r"Serializing user:", 30, start)
        print(self.key,"disconnected, saved on",shard,flush=True)

    def login(self, shard):
        # Always enter via Master, including characters last saved in Caves.
        start = len(contents(self.logs[shard]))
        self.client(self.key, None, "Master")
        self.wait(shard, "Resuming user:", start=start)
        time.sleep(4)
        self.verify_role(shard)

    def cave_swap(self):
        self.marker("Caves", 'local real="A"\n'+(HERE/"party.lua").read_text(), "party ready")
        for role, first, second in [("wilson","A","B"), ("willow","B","A")]:
            start = len(contents(self.logs["Caves"]))
            self.press("E","Caves")
            self.script("Caves",'TheWorld.party:request("E","A")')
            self.wait("Caves", r"\[PermanentSwap\] completed",start=start)
            time.sleep(4)
            self.verify_role("Caves",role)
            self.marker("Caves", f'''
local q=TheWorld.party
q:check("A","{first}",true)
q:check("E","{second}",true)
print("[Duo] PASS underground pair A={role} both inventories")
''',"PASS underground pair")

    def descend(self):
        start=len(contents(self.logs["Caves"]))
        self.fixture("Master","travel","portal ")
        self.wait("Caves","Migrating prefab willow",70,start)
        time.sleep(4)
        self.verify_role("Caves")
        start = len(contents(self.logs["Master"]))
        self.action("""
q:check("B","A",true)
q:request("B","A")
print("[Duo] cross invitation sent")
""","cross invitation sent")
        self.wait("Master",r"\[Duo\] cross invite acknowledged",start=start)
        self.marker("Caves","""
local s=require("permanent_swap")
local p=AllPlayers[1]
assert(s.Cross.Busy(p))
s.Cancel(p)
assert(not s.Cross.Busy(p))
print("[Duo] PASS cross invite declined")
""","PASS cross invite declined")
        self.wait("Master",r"\[Duo\] cross invite cancelled",start=start)
        self.action("""
assert(not require("permanent_swap").Cross.Busy(q.users.B))
q:check("B","A",true)
print("[Duo] PASS split state unchanged")
""","PASS split state unchanged")

    def alive(self):
        assert self.procs[self.key].poll() is None
        for log in [*self.logs.values(), *self.run.glob("*-previous-*.log")]:
            assert not re.search(r"LUA ERROR|assertion failed|Invalid RPC sender list|\[PermanentSwap\] .*failed",contents(log)), log


def run(a,b):
    a.start()
    b.start(exclude=a.reserved)
    a.init_party("A")
    b.init_party("B")
    print("Two client processes, distinct worlds",a.procs["A"].pid,b.procs["B"].pid,flush=True)
    a.pairs()
    b.pairs()
    a.descend()
    b.verify_role("Master")
    a.action('q:depart("B")',"PASS scripted B session saved")
    b.logout("Master")
    a.verify_role("Caves")
    b.login("Master")
    a.action('q:restore("B","A")',"PASS scripted B loaded")
    a.verify_role("Caves")
    a.logout("Caves")
    b.verify_role("Master")
    a.action('q:check("B","A",false); print("[Duo] PASS B retained Wilson while A offline")',"PASS B retained")
    a.login("Caves")
    b.verify_role("Master")
    # Leave both swapped characters offline at once. Reverse the login order.
    a.logout("Caves")
    a.action('q:depart("B")',"PASS scripted B session saved")
    b.logout("Master")
    print("Both swapped users offline. Rejoining caves first.",flush=True)
    a.login("Caves")
    a.action('q:restore("B","A")',"PASS scripted B loaded")
    b.login("Master")
    a.verify_role("Caves")
    a.cave_swap()
    a.action('q:check("B","A",false); print("[Duo] PASS B retained Wilson after underground swaps")',"PASS B retained")
    b.verify_role("Master")
    a.alive()
    b.alive()
    print("PASS two independent clusters. Same-world surface peer scripted, cave client real.",flush=True)


if __name__=="__main__":
    with Side() as a, Side() as b:
        run(a,b)
