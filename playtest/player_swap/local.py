"""macOS DST offline integration rig, only ever touches its own fresh save."""
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import ExitStack

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from launch import (PROJECT, DEDICATED, GAME, installed_game, dedicated_bundle,
                    free_port, observer_profile, close_observer, stop_server, command, contents)

MOD = PROJECT / "permanent_player_swap"
NAME = "SwapTest"


class Rig(ExitStack):
    def start(self, exclude=()):
        self.run = Path(tempfile.mkdtemp(prefix="dst-duo-", dir="/tmp"))
        print(self.run, flush=True)
        self.app = installed_game()
        self.dedicated = dedicated_bundle(self.app, self.run)
        self.root = self.run / "state" / "DoNotStarveTogether" / NAME
        self.root.mkdir(parents=True)
        self.procs, self.logs = {}, {}
        self.ports = {"Master": free_port(exclude)}
        port = self.ports["Master"]
        self.ports["Caves"] = free_port(set(exclude).union(range(port, port+3)), use_requested=False)
        self.reserved = {p+i for p in self.ports.values() for i in range(3)}
        # Only the client-facing ports need to be in DST's small LAN range.
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            linkport = sock.getsockname()[1]
        self.reserved.add(linkport)
        for app in [self.dedicated, self.app]:
            link = app / "Contents/mods" / MOD.name
            if link.is_symlink() and link.resolve() == MOD:
                continue
            link.symlink_to(MOD, target_is_directory=True)
            self.callback(lambda link=link: link.unlink() if link.is_symlink() and link.resolve() == MOD else None)
        (self.root / "cluster.ini").write_text(f"""[GAMEPLAY]
game_mode = survival
max_players = 4
pause_when_empty = false
[NETWORK]
cluster_name = {NAME}
lan_only_cluster = true
offline_cluster = true
[SHARD]
shard_enabled = true
bind_ip = 127.0.0.1
master_ip = 127.0.0.1
master_port = {linkport}
cluster_key = {secrets.token_hex(24)}
[MISC]
console_enabled = true
""")
        for shard, port in self.ports.items():
            folder = self.root / shard
            folder.mkdir()
            role = "is_master = true" if shard == "Master" else "is_master = false\nname = Caves\nid = 246810"
            (folder / "server.ini").write_text(f"""[NETWORK]
server_port = {port}
[SHARD]
{role}
[STEAM]
master_server_port = {port+1}
authentication_port = {port+2}
""")
            (folder / "modoverrides.lua").write_text("return { permanent_player_swap={ enabled=true } }")
            preset = "SURVIVAL_TOGETHER" if shard == "Master" else "DST_CAVE"
            (folder / "worldgenoverride.lua").write_text(
                'return {override_enabled=true, preset="'+preset+'", overrides={resettime="none",'
                ' day="onlyday", hounds="never", wildfires="never"}}')
        self.servers()
        return self

    def servers(self):
        for shard in self.ports:
            ugc = self.run / ("ugc-"+shard)
            ugc.mkdir(exist_ok=True)
            self.launch(shard, self.dedicated / "Contents/MacOS" / DEDICATED,
                        ["-skip_update_server_mods", "-persistent_storage_root", str(self.run / "state"),
                         "-cluster", NAME, "-shard", shard, "-ugc_directory", str(ugc)],
                        self.root / shard / "server_log.txt", stop_server)
        self.wait("Master", r"World .*\(Caves\) is now connected", 195)
        print("Linked", self.ports, flush=True)

    def launch(self, key, binary, args, log, stop):
        if log.exists():
            log.rename(self.run / f"{key}-previous-{time.time_ns()}.log")
        output = self.enter_context((self.run / (key+".stdout")).open("a"))
        env = dict(os.environ)
        if binary.name == GAME:
            env.update(SteamAppId="322330", SteamGameId="322330")
        proc = subprocess.Popen([str(binary), "-offline", "-conf_dir", "DoNotStarveTogether", *args],
                 cwd=binary.parent, stdin=subprocess.PIPE, stdout=output, stderr=output,
                 text=True, env=env, start_new_session=True)
        self.procs[key], self.logs[key] = proc, log
        self.callback(stop, proc)

    def client(self, key, character, shard="Master", extra=()):
        parent = self.run / key
        parent.mkdir(exist_ok=True)
        profile = observer_profile(parent)
        self.launch(key, self.app / "Contents/MacOS" / GAME,
            ["-persistent_storage_root", str(profile), "-console", *extra, "+connect", f"127.0.0.1:{self.ports[shard]}"],
            profile / "DoNotStarveTogether/client_log.txt", close_observer)
        self.wait(key, r"ReceiveResumeNotification", 90)
        self.script(key, '''
local selected
local task
task=TheWorld:DoPeriodicTask(.2,function()
    if ThePlayer and ThePlayer.HUD then
        task:Cancel()
        print("[Duo] Joined " .. ThePlayer.prefab)
        return
    end
    local s=TheFrontEnd:GetActiveScreen()
    if not selected and s and s.name=="LobbyScreen" and s.panel then
        assert("CHARACTER"~="", "unexpected character select during reconnect")
        local picker=s.panel.character_scroll_list
        if picker then
            -- Grid focus can follow the mouse in the other client window.
            -- Invoke the same portrait and selection handlers as a button click.
            assert(table.contains(picker.characters,"CHARACTER"))
            picker.selectedportrait:SetPortrait("CHARACTER")
            picker.OnPortraitSelected("CHARACTER")
        elseif s.panel.loadout and s.panel.loadout.currentcharacter=="CHARACTER" then
            selected=true
            s.next_button:onclick()
        end
    end
end)
'''.replace("CHARACTER", character or ""))
        print(key, self.wait(key, r"\[Duo\] Joined \w+", 40)[0], flush=True)

    def script(self, key, source):
        proc = self.procs[key]
        command(proc, 'DUO_SCRIPT=""')
        for i in range(0, len(source), 280):
            command(proc, 'DUO_SCRIPT=DUO_SCRIPT..' + json.dumps(source[i:i+280]))
        command(proc, 'assert(loadstring(DUO_SCRIPT))(); DUO_SCRIPT=nil')

    def wait(self, key, pattern, timeout=20, start=0):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            log = contents(self.logs[key])[start:]
            if 'ID_DST_INCOMING_CONNECTIONS_DISABLED' in log or 'ID_DST_LOGGED_IN_SOMEWHERE_ELSE' in log:
                raise ConnectionError("Client connection rejected. See "+str(self.logs[key]))
            if self.procs[key].poll() is not None or re.search(r"LUA ERROR|\[string .+\]:\d+: assertion failed", log):
                raise RuntimeError(key+" failed, see "+str(self.logs[key]))
            match = re.search(pattern, "\n".join(line for line in log.splitlines()
                                                   if "RemoteCommandInput" not in line), re.M)
            if match:
                return match
            time.sleep(.25)
        raise TimeoutError((key, pattern, self.logs[key]))

    def marker(self, key, source, expected, timeout=15):
        start = len(contents(self.logs[key]))
        self.script(key, source)
        line = self.wait(key, r"\[Duo\] " + expected + ".*", timeout, start)[0]
        print(key, line, flush=True)

    def fixture(self, key, name, marker):
        self.marker(key, Path(__file__).with_name(name+".lua").read_text(), marker)

    def verify(self, shard="Master", prefab="willow"):
        self.fixture("A", "client", "PASS client "+prefab)
        if prefab == "willow":
            self.fixture(shard, "check", "PASS world")

    def confirm(self):
        self.marker("A", """
require("permanent_swap_ui").Confirm({userid="DUO_FIXTURE",name="Fixture"})
local d=TheFrontEnd:GetActiveScreen()
assert(d.name=="PopupDialogScreen")
d.buttons[1].cb()
print("[Duo] confirmed")
""", "confirmed")

    def change(self, back=False):
        start = len(contents(self.logs["Master"]))
        if back:
            self.script("Master","TheWorld.duo:respond()")
            self.wait("Master", r"\[Duo\] Notice Waiting", start=start)
            self.confirm()
        else:
            self.confirm()
            self.wait("Master", r"\[Duo\] Notice Waiting", start=start)
            self.fixture("Master", "accept", "PASS shadow")
        self.wait("Master", r"\[PermanentSwap\] completed", start=start)
        time.sleep(2)
        self.verify(prefab="wilson" if back else "willow")
        if not back:
            self.marker("Master", "TheWorld.duo:verify()", "PASS two bodies")

    def travel(self, source, dest):
        start = len(contents(self.logs[dest]))
        self.fixture(source, "travel", "portal ")
        self.wait(dest, "Migrating prefab willow", 70, start)
        time.sleep(4)
        self.verify(dest)

    def reconnect(self, reboot=False):
        start = len(contents(self.logs["Master"]))
        close_observer(self.procs["A"])
        self.wait("Master", "Serializing user:", 30, start)
        if reboot:
            for shard in self.ports:
                stop_server(self.procs[shard])
            self.servers()
        self.client("A", None)
        time.sleep(3)
        self.verify()


def test(r):
    r.start()
    r.client("A", "wilson")
    time.sleep(3)
    r.fixture("Master", "peer", "prepared 2 bodies")
    time.sleep(1)
    r.script("A", 'ThePlayer.replica.builder:BufferBuild("firesuppressor")')
    time.sleep(1)
    r.marker("Master", "TheWorld.duo:built()", "PASS materials")
    r.verify(prefab="wilson")
    r.change()
    r.change(back=True)
    r.fixture("A", "place", "requested placement")
    r.marker("Master", """
local q=TheWorld.duo
local p=q.human
local task
task=TheWorld:DoPeriodicTask(.25,function()
    local count=0
    for _,v in pairs(Ents) do
        if v.prefab=="firesuppressor" and v:IsNear(p,12) then count=count+1 end
    end
    if count==1 and not p.components.builder:IsBuildBuffered("firesuppressor") then
        task:Cancel()
        q.placed=true
        assert(not q.peer.components.builder:IsBuildBuffered("firesuppressor"))
        print("[Duo] PASS one Flingomatic placed and both buffers empty")
    end
end)
""", "PASS one Flingomatic")
    # The fixture has no client handshake. Run the server's stored selection
    # step before reusing the second survivor in another transaction.
    r.script("Master", "local p=TheWorld.duo.peer; p.components.skilltreeupdater:SendFromSkillTreeBlob(p)")
    time.sleep(3)
    r.change()
    r.marker("Master", """
local q=TheWorld.duo
local p=q.peer
TheWorld:PushEvent("ms_playerdisconnected",{player=p,wasExpected=true})
p:OnDespawn()
p:Remove()
assert(#AllPlayers==1 and q.human.prefab=="willow")
print("[Duo] PASS peer left")
""", "PASS peer left")
    r.verify()
    r.travel("Master", "Caves")
    r.travel("Caves", "Master")
    r.reconnect()
    r.reconnect(reboot=True)
    for path in list(r.logs.values()) + list(r.run.glob("*-previous-*.log")):
        if re.search(r"LUA ERROR|assertion failed|\[PermanentSwap\] .*failed", contents(path)):
            raise RuntimeError(f"Check {path}")
    print("PASS offline real client + scripted peer, round trip, reconnect and restart")


if __name__ == "__main__":
    with Rig() as rig:
        test(rig)
