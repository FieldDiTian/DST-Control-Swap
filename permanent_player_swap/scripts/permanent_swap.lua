-- All handoffs (including cross-shard ones) commit on one server tick with
-- two local entities. A shard transfer alone never changes ownership.
local Swap = {}
local Transfer = require("permanent_swap_transfer")
local invitations, pending, cooldown = {}, {}, {}
function Swap.Connected(id) return TheNet:GetClientTableForUser(id) ~= nil end

local function playerFor(id)
    if type(id) ~= "string" or id == "" then return end
    for _, p in ipairs(AllPlayers) do
        if p.userid == id and p:IsValid() and Swap.Connected(id) then
            return p
        end
    end
end

local function both(pair, cn, en)
    for _, p in ipairs(pair) do Swap.Notice(p.id, cn, en) end
end

local function clear(pair)
    for _, p in ipairs(pair) do
        if invitations[p.id] == pair then invitations[p.id] = nil end
    end
    if pair.timer then pair.timer:Cancel(); pair.timer = nil end
end

local function available(p)
    local c = p.components
    return c.seamlessplayerswapper and c.skinner and c.health and c.inventory and c.skilltreeupdater
        and not IsEntityDeadOrGhost(p) and not p._despawning and not p.loadingprotection
        and not p:HasTag("wicker_control_swapped") and not p:HasTag("wicker_autonomous_survivor")
        and not p:HasTag("wereplayer") and not p:HasTag("playerghost")
        and not next(c.seamlessplayerswapper.main_data)
        and not (c.rider and c.rider:IsRiding()) and not p:GetCurrentPlatform()
        and not p.sg:HasStateTag("busy") and not p.sg:HasStateTag("sleeping")
        and not c.inventory:GetActiveItem() and not c.inventory:IsHeavyLifting()
        and not p:GetBufferedAction() and not p:IsInLimbo()
end

local function allowed(id, prefab)
    return not IsRestrictedCharacter(prefab) or TheInventory:CheckClientOwnership(id, prefab.."_none")
end

function Swap.Free(id)
    return not invitations[id] and not pending[id]
end

function Swap.Ready(p, id, target)
    return playerFor(id) == p and p ~= nil and Swap.Free(id)
        and p._PostActivateHandshakeState_Server == POSTACTIVATEHANDSHAKE.READY
        and available(p) and (not target or allowed(id, target))
end

Swap.Find = playerFor

local function finish(pair)
    for _, p in ipairs(pair) do pending[p.id] = nil end
    if pair.timer then pair.timer:Cancel(); pair.timer = nil end
end

local function abort(pair)
    finish(pair)
    for _, p in ipairs(pair) do
        if p.new and p.new:IsValid() and not p.new._despawning then
            Transfer.Recover(p, pending)
        end
    end
    both(pair, "交换未完成，控制权不变。", "Swap failed. You still control your original survivor.")
end

local function receive(self, old, p)
    local pair = p.pair
    local body = self.inst
    Transfer.Stage(p, body, old)
    if p.recovering then
        pending[p.id] = nil
        Transfer.Apply(p, p)
        Transfer.Save(p)
        return
    end
    if not pair[1].new or not pair[2].new then return end
    for i, side in ipairs(pair) do
        if not side.new:IsValid() or side.new._despawning or not Swap.Connected(side.id)
            or side.new.prefab ~= pair[3-i].record.prefab then
            abort(pair)
            return
        end
    end
    -- Neither recipient gets the other's inventory before both bodies exist.
    local ok, err = pcall(function()
        local first = Transfer.Apply(pair[1], pair[2])
        local second = Transfer.Apply(pair[2], pair[1])
        if first then first() end
        if second then second() end
    end)
    if not ok then
        print("[PermanentSwap] apply failed", err)
        abort(pair)
        return
    end
    finish(pair)
    for _, side in ipairs(pair) do Transfer.Save(side) end
    -- Cross-shard travelers already left their burst at the origin.
    if not pair.cross then Transfer.Shadow(pair[1].record) end
    Transfer.Shadow(pair[2].record)
    print("[PermanentSwap] completed", pair[1].new.prefab, pair[2].new.prefab)
    both(pair, "已交换控制权。进出洞穴或重登后仍然有效。",
        "Control swapped. You keep control after cave travel and reconnects.")
    for _, side in ipairs(pair) do
        local outfit = side.new.components.permanent_swap_outfit
        if outfit and outfit.missing then
            Swap.Notice(side.id, "游戏未授权部分皮肤。已保留原搭配，换给拥有该皮肤的玩家时会恢复。",
                "DST could not equip some cosmetics. They stay with this survivor for the next eligible player.")
        end
    end
end

function Swap.Install(self)
    local original = self.OnSeamlessCharacterSwap
    function self:OnSeamlessCharacterSwap(old)
        local p = pending[self.inst.userid]
        if p and old == p.old and not p.new then return receive(self, old, p) end
        return original(self, old)
    end
end

local function start(pair)
    local ok, err = pcall(function()
        for _, p in ipairs(pair) do Transfer.Capture(p) end
    end)
    if not ok then
        print("[PermanentSwap] capture failed", err)
        both(pair, "无法保存角色，已取消。", "Could not save both characters. Swap cancelled.")
        return
    end
    for _, p in ipairs(pair) do
        p.pair = pair
        pending[p.id] = p
    end
    pair.timer = TheWorld:DoTaskInTime(3, function() abort(pair) end)
    for i, p in ipairs(pair) do
        if pending[p.id] ~= p then break end
        p.incoming = pair[3-i].clothes
        local success, reason = pcall(Transfer.Replace, p, pair[3-i].record.prefab)
        if not success then
            print("[PermanentSwap] replacement failed", reason)
            if pending[p.id] == p then abort(pair) end
            break
        end
    end
end

function Swap.Handoff(guest, host)
    start({{id=guest.userid,old=guest}, {id=host.userid,old=host}, cross=true})
end

function Swap.Cancel(player)
    if Swap.Cross and Swap.Cross.Cancel(player) then return end
    local pair = player and invitations[player.userid]
    if pair then
        clear(pair)
        both(pair, "交换邀请已取消。", "Swap invitation cancelled.")
    elseif player then
        Swap.Notice(player.userid, "没有待处理的邀请。", "No pending swap.")
    end
end

function Swap.Request(player, id)
    local me = player and player.userid
    if not me or playerFor(me) ~= player or type(id) ~= "string" or #id > 128 then return end
    local other = playerFor(id)
    if id == "" or id == me then
        return Swap.Notice(me, "请选择另一名玩家。", "Select another player.")
    end
    if Swap.Cross then
        if Swap.Cross.Busy(player) then return Swap.Cross.Reply(player, id) end
        if other and Swap.Cross.Busy(other) then
            return Swap.Notice(me, "对方正在交换控制权。", "That player is already swapping.")
        end
    end
    if not other then
        if Swap.Cross and Swap.Free(me) and (cooldown[me] or 0) <= GetTime() then
            cooldown[me] = GetTime()+3
            return Swap.Cross.Invite(player, id)
        end
        return Swap.Notice(me, "请稍后再试。", "Try again shortly.")
    end
    local pair = invitations[me]
    local accepting = pair and pair[2].id == me and pair[1].id == id
    if pending[id] or pending[me] or ((pair or invitations[id]) and not accepting) then
        return Swap.Notice(me, "已有交换邀请，可用 /swapcancel 取消。", "Already in a swap. Use /swapcancel to cancel an invitation.")
    end
    if accepting then
        clear(pair)
        if pair[1].old ~= other or pair[2].old ~= player or GetTime() >= pair.expires then
            return both(pair, "邀请已失效。", "The invitation is no longer valid.")
        end
    end
    local function refuse(cn, en)
        if accepting then both(pair, cn, en) else Swap.Notice(me, cn, en) end
    end
    if player._PostActivateHandshakeState_Server ~= POSTACTIVATEHANDSHAKE.READY
        or other._PostActivateHandshakeState_Server ~= POSTACTIVATEHANDSHAKE.READY then
        return refuse("请等双方的技能树加载完毕后再试。", "Wait for both skill trees to finish loading.")
    end
    if not available(player) or not available(other) then
        return refuse("请双方复活、解除变身、下船下坐骑，放下重物和鼠标上的物品，等动作结束。",
            "Both players must be alive, untransformed, on foot and idle. Put down heavy loads and cursor items.")
    end
    if not allowed(me, other.prefab) or not allowed(id, player.prefab) then
        return refuse("双方都需要拥有即将接手的角色。", "Each player must own the survivor they will control.")
    end
    if accepting then return start(pair) end
    if (cooldown[me] or 0) > GetTime() then return Swap.Notice(me, "请稍后再试。", "Try again shortly.") end
    cooldown[me] = GetTime() + 3
    pair = {{id=me, old=player}, {id=id, old=other}, expires=GetTime()+30}
    invitations[me], invitations[id] = pair, pair
    pair.timer = TheWorld:DoTaskInTime(30, function()
        clear(pair)
        both(pair, "交换邀请已过期。", "Swap invitation expired.")
    end)
    local name = player:GetDisplayName()
    Swap.Notice(me, "已邀请 "..other:GetDisplayName().."，等待对方确认。用 /swapcancel 取消。",
        "Waiting for "..other:GetDisplayName().." to confirm. /swapcancel to cancel.")
    Swap.Notice(id, name.." 邀请你交换控制权。30 秒内在 Tab 玩家列表中对其选择「交换控制权」，或用 /swapcancel 拒绝。",
        name.." wants to swap control. Choose Swap control on them in Tab within 30s, or /swapcancel to decline.")
end

function Swap.World(world)
    if not world.ismastersim then return end
    local function leave(_, data)
        local player = data and (data.player or data)
        if not player or not player.userid then return end
        local id = player.userid
        if Swap.Cross then Swap.Cross.Leave(player) end
        cooldown[id] = nil
        if invitations[id] then Swap.Cancel(player) end
        local p = pending[id]
        if p and not p.recovering and (p.new == player or p.old == player) then abort(p.pair) end
    end
    for _, event in ipairs({"ms_playerdespawn", "ms_playerdespawnandmigrate", "ms_playerdespawnanddelete"}) do
        world:ListenForEvent(event, leave)
    end
end

return Swap
