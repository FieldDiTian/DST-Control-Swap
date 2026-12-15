-- Move the inviter's survivor to the other shard and back using normal DST
-- migration. Exactly one server owns the two live players at the handoff.
-- Invitations are volatile. Only a return address travels with the survivor.
local Cross = {}
local Transfer = require("permanent_swap_transfer")
local Visual = require("permanent_swap_visual")
local swap, send
local slots, serial = {}, 0

local function shard() return tostring(TheShard:GetShardId()) end
local function session() return TheWorld.meta.session_identifier end
local function route(p) return p.components.permanent_swap_route end

local function transferable(p)
    local c = p.components
    -- DST drops these on despawn, including from equipped bags.
    local function unsafe(item)
        if item:HasTag("irreplaceable") then return true end
        local bag = item.components.container
        for _, child in pairs(bag and bag.slots or {}) do
            if unsafe(child) then return true end
        end
        return false
    end
    for _, item in pairs(c.inventory.itemslots) do if unsafe(item) then return false end end
    for _, item in pairs(c.inventory.equipslots) do if unsafe(item) then return false end end
    return not (GetGameModeProperty("drop_everything_on_despawn") or TUNING.DROP_EVERYTHING_ON_DESPAWN)
end

local function eligible(p, id, target)
    return swap.Ready(p, id, target) and route(p) and transferable(p)
end

local function control(p, enabled)
    local c = p.components
    if c.playercontroller and not p._despawning then c.playercontroller:Enable(enabled) end
    if not enabled then
        c.inventory:CloseAllChestContainers()
        c.locomotor:Stop()
    end
end

local function free(t)
    if slots[t.me] ~= t then return end
    slots[t.me] = nil
    if t.timer then t.timer:Cancel() end
    if t.locked and t.actor:IsValid() then
        t.actor:RemoveEventCallback("attacked", t.onhit)
        control(t.actor, true)
    end
end

local function cancel(t, tellPeer)
    if slots[t.me] ~= t then return end
    free(t)
    if tellPeer and t.remote then send(t.remote, "cancel", t.key, t.me, t.other) end
    if swap.Connected(t.me) then
        swap.Notice(t.me, "跨洞穴交换已取消或超时，控制权不变。", "Cross-shard swap cancelled or timed out. Control is unchanged.")
    end
end

local function deadline(t, seconds)
    if t.timer then t.timer:Cancel() end
    t.expires = GetTime() + seconds
    t.timer = TheWorld:DoTaskInTime(seconds, function() cancel(t, true) end)
end

local function reserve(p, other, key, phase, remote)
    local t = {actor=p, me=p.userid, other=other, key=key, phase=phase,
        remote=remote, prefab=p.prefab}
    slots[t.me] = t
    deadline(t, phase=="asking" and 6 or 30)
    return t
end

function Cross.Busy(p)
    return slots[p.userid] ~= nil or (route(p) and route(p).trip ~= nil)
end

function Cross.Cancel(p)
    local t = p and slots[p.userid]
    if not t or t.actor ~= p then return false end
    cancel(t, true)
    return true
end

function Cross.Leave(p)
    Cross.Cancel(p)
    local r = route(p)
    local t = r and r.trip and slots[r.trip.peer]
    if t and t.guest==p then cancel(t, true) end
end

function Cross.Invite(p, id)
    if not eligible(p, p.userid) then
        return swap.Notice(p.userid, "请先停在陆地上，放下禁止跨洞穴的物品。", "Stand idle on land and put down irreplaceable items first.")
    end
    serial = serial + 1
    local key = table.concat({session(), p.GUID, serial, math.random(1000000000)}, "-")
    local t = reserve(p, id, key, "asking")
    for world, info in pairs(Shard_GetConnectedShards()) do
        if info.ready and tostring(world) ~= shard() then
            send(tostring(world), "ask", key, t.me, id, p.prefab, p:GetDisplayName())
        end
    end
end

-- Only a request from the authenticated recipient's own client can accept.
function Cross.Reply(p, id)
    local t = slots[p.userid]
    if not t or t.actor ~= p or t.other ~= id or t.phase ~= "invited" then
        return swap.Notice(p.userid, "已有交换邀请或正在迁移。", "A swap or migration is already in progress.")
    end
    if GetTime() >= t.expires or p.prefab ~= t.prefab or not eligible(p, t.me, t.target)
        or not Shard_IsWorldAvailable(t.remote) then return cancel(t, true) end
    t.phase = "waiting"
    deadline(t, 45)
    SerializeUserSession(p)
    local x, _, z = p.Transform:GetWorldPosition()
    t.locked = true
    t.onhit = function() cancel(t, true) end
    p:ListenForEvent("attacked", t.onhit)
    control(p, false)
    send(t.remote, "go", t.key, t.me, t.other, p.prefab, x, z)
    swap.Notice(t.me, "正在等待对方抵达。可用 /swapcancel 取消。", "Waiting for the traveler. Use /swapcancel to cancel.")
end

function Cross.Migrate(p, world, x, z)
    Visual.Depart(p, world, x, z)
end

function Cross.Receive(sender, op, key, from, to, arg, x, z)
    sender = tostring(sender)
    if not TheWorld or not TheWorld.ismastersim or sender==shard() or from==to then return end
    local t = slots[to]
    if op=="ask" then
        local p = swap.Find(to)
        if not p then return end
        if t or Cross.Busy(p) or not eligible(p, to, arg) then
            return send(sender, "cancel", key, to, from)
        end
        t = reserve(p, from, key, "invited", sender)
        t.target = arg
        send(sender, "ack", key, to, from, p.prefab)
        swap.Notice(to, x.." 邀请你跨洞穴交换控制权。30 秒内用 Tab 或 /swaplist 选中对方并确认。",
            x.." requests a cross-shard control swap. Confirm via Tab or /swaplist within 30s.")
        return
    end
    if not t or t.key~=key or t.other~=from or (t.remote and t.remote~=sender) then return end
    if op=="cancel" then return cancel(t, false) end
    if GetTime() >= t.expires then return cancel(t, true) end
    if op=="ack" and t.phase=="asking" then
        t.remote, t.phase, t.target = sender, "sent", arg
        deadline(t, 30)
        swap.Notice(to, "已发出跨洞穴邀请，等待对方确认。", "Waiting for the other shard's player to confirm.")
    elseif op=="go" and t.phase=="sent" and t.remote==sender and t.target==arg then
        local p = t.actor
        if not eligible(p, to, arg) or p.prefab~=t.prefab or not Shard_IsWorldAvailable(sender) then
            return cancel(t, true)
        end
        local ox, _, oz = p.Transform:GetWorldPosition()
        local trip = {key=key, home=shard(), session=session(), destination=sender, traveler=to,
            peer=from, x=ox, z=oz, rotation=p.Transform:GetRotation()}
        route(p).trip = trip
        free(t)
        SerializeUserSession(p)
        print("[PermanentSwap] outbound", shard(), sender)
        Visual.LeaveEcho(p, trip)
        Transfer.Shadow(trip)
        Cross.Migrate(p, sender, x, z)
    end
end

-- The first load at the meeting point consumes the one-time invitation.
-- A second load, a restarted server, a different owner, or a cancelled
-- invitation can only return this same character. Never replay a handoff.
local function arrive(p)
    local r = route(p)
    local trip = r and r.trip
    if not trip or p.is_snapshot_user_session or not p.userid or p.userid=="" then return end
    local id = p.userid
    if trip.home == shard() then
        r.trip = nil
        if session()==trip.session and TheWorld.Map:IsPassableAtPoint(trip.x,0,trip.z) then
            p.Physics:Teleport(trip.x,0,trip.z)
            p.Transform:SetRotation(trip.rotation)
        end
        Visual.Home(p,trip)
        SerializeUserSession(p)
        print("[PermanentSwap] home", p.prefab, id==trip.traveler and "cancelled" or "committed")
        return
    end
    local t = slots[trip.peer]
    if not trip.back and trip.destination==shard() and id==trip.traveler and t
        and t.key==trip.key and t.remote==trip.home and t.other==id and t.phase=="waiting" then
        t.guest, t.phase = p, "arrived"
    else
        t = nil
    end
    trip.back = true
    Visual.Hide(p)
    SerializeUserSession(p)
    print("[PermanentSwap] arrived", p.prefab, t and "meeting" or "return")
    local since = GetTime()
    local task, locked
    task = p:DoPeriodicTask(.15, function()
        if p._despawning or p.userid~=id or r.trip~=trip then task:Cancel(); return end
        if t and (slots[t.me]~=t or GetTime() >= t.expires) then
            cancel(t, false)
            t = nil
        end
        local elapsed = GetTime()-since
        local ready = p._PostActivateHandshakeState_Server==POSTACTIVATEHANDSHAKE.READY
        -- Wait out vanilla's arrival tween and the client skill handshake.
        if elapsed>50 then
            task:Cancel()
            if t then cancel(t, false) end
            if locked then control(p, true) end
            Visual.Reveal(p)
            swap.Notice(id, "返回暂时不可用。请在原世界恢复后重新登录。", "Return unavailable. Reconnect when the original shard is back.")
            return
        end
        if ready and elapsed>=.9 and elapsed<1.2 and not locked and not p.loadingprotection and eligible(p,id) then
            control(p, false)
            locked = true
        end
        if not ready or elapsed<1.2 or p.loadingprotection then return end
        if t then
            local host = t.actor
            if p.prefab~=t.target or not eligible(p,id,t.prefab)
                or not eligible(host,t.me,t.target) or host.prefab~=t.prefab
                or not Shard_IsWorldAvailable(trip.home) then
                cancel(t, false)
                t = nil
            else
                -- Only this call may change owners. Consume the reservation
                -- before dispatch. The return flag follows the donor record.
                free(t)
                t = nil
                if locked then control(p,true); locked = false end
                SerializeUserSession(host)
                SerializeUserSession(p)
                swap.Handoff(p, host)
                -- On an early failure p can still be live. The next tick
                -- returns it. A successful replacement has its own task.
                return
            end
        end
        if Shard_IsWorldAvailable(trip.home) and eligible(p,id) then
            task:Cancel()
            print("[PermanentSwap] returning", p.prefab)
            Cross.Migrate(p,trip.home,trip.x,trip.z)
        elseif locked then
            -- A shard outage must never leave somebody immobile in combat.
            control(p,true)
            locked = false
        end
    end)
end

function Cross.Install(env, server)
    swap = server
    swap.Cross = Cross
    local ns = "permanent_player_swap"
    env.AddShardModRPCHandler(ns,"route",Cross.Receive)
    send = function(dest,...)
        env.SendModRPCToShard(env.GetShardModRPC(ns,"route"),dest,...)
    end
    env.AddPlayerPostInit(function(p)
        if TheWorld.ismastersim then p:AddComponent("permanent_swap_route") end
    end)
    env.AddPrefabPostInit("world", function(world)
        if not world.ismastersim then return end
        slots = {}
        world:ListenForEvent("ms_playerjoined", function(_,p) arrive(p) end)
        world:ListenForEvent("ms_playerleft", function(_,p) Cross.Leave(p) end)
    end)
end

return Cross
